import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Why an item wasn't exported (data-model.md ExportItem reasons).
public enum ExportFailure: String, Error, Sendable, Equatable {
    case noStyle, unreadableSource, sourceMissing, destinationUnwritable, diskFull, cancelled

    public var message: String {
        switch self {
        case .noStyle: "No style applied"
        case .unreadableSource: "Photo couldn’t be read"
        case .sourceMissing: "Photo no longer exists"
        case .destinationUnwritable: "Destination isn’t writable"
        case .diskFull: "Destination is full"
        case .cancelled: "Export was cancelled"
        }
    }

    /// Failures that stop the whole job.
    var isFatal: Bool { self == .destinationUnwritable || self == .diskFull }
}

/// data-model.md ExportItem.state
public enum ExportItemState: Sendable, Equatable {
    case queued, rendering, writing
    case exported(URL)
    case failed(ExportFailure)
    case skipped(ExportFailure)

    public var isFinished: Bool {
        switch self {
        case .queued, .rendering, .writing: false
        default: true
        }
    }
}

/// data-model.md ExportItem
public struct ExportItem: Sendable, Identifiable, Equatable {
    /// Unique per photo and style, so one photo can be exported in several styles.
    public var id: String { assignment.map { "\(photoID)#\($0.styleID)" } ?? photoID }
    public var photoID: PhotoID
    /// Snapshot taken when the job is created; later edits don't affect the export.
    public var assignment: StyleAssignment?
    public var state: ExportItemState
}

/// data-model.md ExportJob.state
public enum ExportJobState: String, Sendable, Equatable {
    case ready, running, cancelling, completed, cancelled, failed

    public var isTerminal: Bool { self == .completed || self == .cancelled || self == .failed }
}

/// data-model.md ExportJob
public struct ExportJob: Sendable, Identifiable {
    public let id = UUID()
    public var settings: ExportSettings
    public var destination: URL
    public var sourceFolder: URL
    public var items: [ExportItem]
    public var state: ExportJobState = .ready
    public var startedAt: Date?
    public var finishedAt: Date?
    /// Items to export (those queued at creation).
    public private(set) var totalCount: Int
    /// Queued items finished so far (exported, failed or skipped).
    public var completedCount = 0
    /// The failure that stopped the job, if any.
    public var fatalFailure: ExportFailure?

    public init(settings: ExportSettings, destination: URL, sourceFolder: URL, items: [ExportItem]) {
        self.settings = settings
        self.destination = destination
        self.sourceFolder = sourceFolder
        self.items = items
        totalCount = items.filter { $0.state == .queued }.count
    }

    /// Builds a job from the selected photos in grid order. Photos without a (known) style and
    /// unreadable photos are skipped up front.
    /// One photo in several styles (the style grid window): one item per known style, in the
    /// given order. Each export gets its own name (`<base>-<styleID>.<ext>`).
    public static func makeVariants(photo: Photo, styleIDs: [StyleID], strength: Int = StyleAssignment.defaultStrength,
                                    catalog: StyleCatalog, settings: ExportSettings,
                                    destination: URL, sourceFolder: URL) -> ExportJob {
        var seen = Set<StyleID>()
        let items = styleIDs.filter { catalog.contains($0) && seen.insert($0).inserted }.map { styleID in
            ExportItem(photoID: photo.fileName,
                       assignment: StyleAssignment(photoID: photo.fileName, styleID: styleID, strength: strength),
                       state: photo.loadState == .unreadable ? .skipped(.unreadableSource) : .queued)
        }
        return ExportJob(settings: settings, destination: destination, sourceFolder: sourceFolder, items: items)
    }

    public static func make(photos: [Photo], assignments: [PhotoID: StyleAssignment], catalog: StyleCatalog,
                            settings: ExportSettings, destination: URL, sourceFolder: URL) -> ExportJob {
        let items = photos.map { photo -> ExportItem in
            let assignment = assignments[photo.fileName]
            let state: ExportItemState
            if photo.loadState == .unreadable {
                state = .skipped(.unreadableSource)
            } else if let assignment, catalog.contains(assignment.styleID) {
                state = .queued
            } else {
                state = .skipped(.noStyle)
            }
            return ExportItem(photoID: photo.fileName, assignment: assignment, state: state)
        }
        return ExportJob(settings: settings, destination: destination, sourceFolder: sourceFolder, items: items)
    }

    public var exportedCount: Int { items.filter { if case .exported = $0.state { true } else { false } }.count }
    public var failedItems: [ExportItem] { items.filter { if case .failed = $0.state { true } else { false } } }
    public var skippedItems: [ExportItem] { items.filter { if case .skipped = $0.state { true } else { false } } }
}

/// Writes styled copies (research R12): full resolution through the shared renderer, in the
/// source's format, color space and bit depth at maximum quality (ExportFormat),
/// temp file + no-overwrite rename, bounded parallelism, cancellation without partial files.
public final class ExportService: Sendable {
    public let renderer: StyleRenderer
    public let maxConcurrent: Int

    public init(renderer: StyleRenderer, maxConcurrent: Int = min(4, ProcessInfo.processInfo.activeProcessorCount)) {
        self.renderer = renderer
        self.maxConcurrent = max(1, maxConcurrent)
    }

    /// Runs the job. Cancel the calling task to cancel the export: in-flight items stop before
    /// committing, finished files are kept, and no temp files remain.
    public func run(_ input: ExportJob, onUpdate: @escaping @Sendable (ExportJob) -> Void = { _ in }) async -> ExportJob {
        var job = input
        job.state = .running
        job.startedAt = Date()
        ExportNaming.cleanLeftovers(in: job.destination)
        onUpdate(job)

        let queued = job.items.indices.filter { job.items[$0].state == .queued }
        let settings = job.settings, destination = job.destination, folder = job.sourceFolder
        let renderer = self.renderer
        var nextIndex = 0
        var stopLaunching = false

        await withTaskGroup(of: (Int, ExportItemState).self) { group in
            func launchNext() {
                guard !stopLaunching, nextIndex < queued.count else { return }
                let index = queued[nextIndex]
                nextIndex += 1
                let item = job.items[index]
                job.items[index].state = .rendering
                group.addTask(priority: .utility) {
                    let source = folder.appendingPathComponent(item.photoID)
                    do {
                        let url = try Self.exportOne(source: source, assignment: item.assignment!, settings: settings,
                                                     destination: destination, renderer: renderer)
                        return (index, .exported(url))
                    } catch let failure as ExportFailure {
                        return (index, failure == .cancelled ? .skipped(.cancelled) : .failed(failure))
                    } catch {
                        return (index, .failed(.unreadableSource))
                    }
                }
            }
            for _ in 0..<maxConcurrent { launchNext() }
            for await (index, state) in group {
                job.items[index].state = state
                job.completedCount += 1
                if case .failed(let failure) = state, failure.isFatal, job.fatalFailure == nil {
                    job.fatalFailure = failure
                    stopLaunching = true
                }
                if Task.isCancelled, job.state == .running {
                    job.state = .cancelling
                    stopLaunching = true
                }
                onUpdate(job)
                launchNext()
            }
        }

        // Items never started.
        let leftover: ExportFailure? = job.fatalFailure ?? (job.state == .cancelling || Task.isCancelled ? .cancelled : nil)
        for index in queued where job.items[index].state == .queued || job.items[index].state == .rendering {
            job.items[index].state = leftover == .cancelled ? .skipped(.cancelled) : .failed(leftover ?? .cancelled)
            job.completedCount += 1
        }
        if job.fatalFailure != nil {
            job.state = .failed
        } else if job.state == .cancelling || Task.isCancelled {
            job.state = .cancelled
        } else {
            job.state = .completed
        }
        job.finishedAt = Date()
        onUpdate(job)
        return job
    }

    /// Exports one photo and returns the committed file URL.
    public static func exportOne(source: URL, assignment: StyleAssignment, settings: ExportSettings,
                                 destination: URL, renderer: StyleRenderer) throws(ExportFailure) -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: source.path) else { throw .sourceMissing }
        guard Self.isWritableDirectory(destination) else { throw .destinationUnwritable }
        if Task.isCancelled { throw .cancelled }

        let (encoded, format): (URL, ExportFormat) = try autoreleasepool { () throws(ExportFailure) -> (URL, ExportFormat) in
            let properties = (try? ImageLoader.properties(url: source)) ?? [:]
            let image: CGImage
            do { image = try ImageLoader.fullResolution(url: source) } catch {
                throw (error as? ImageLoaderError) == .missing ? .sourceMissing : .unreadableSource
            }
            // Never reduce quality: keep the source's format, color space (Display P3 stays P3)
            // and bit depth, at full resolution.
            var format = ExportFormat.matching(sourceType: ImageLoader.typeIdentifier(url: source))
            let styled = renderer.render(CIImage(cgImage: image), assignment: assignment)
            guard let output = renderer.context.cgImage(styled, colorSpace: Self.outputColorSpace(for: image),
                                                        deep: format.supportsDeepColor && image.bitsPerComponent > 8)
            else { throw .unreadableSource }
            if Task.isCancelled { throw .cancelled }

            let temp = ExportNaming.tempURL(in: destination)
            var dest = CGImageDestinationCreateWithURL(temp as CFURL, format.utType.identifier as CFString, 1, nil)
            if dest == nil, format == .heic {
                // No HEIC encoder on this Mac: TIFF keeps every bit instead.
                format = .tiff
                dest = CGImageDestinationCreateWithURL(temp as CFURL, format.utType.identifier as CFString, 1, nil)
            }
            guard let dest else { throw .destinationUnwritable }
            let props = ExportMetadata.properties(source: properties, width: output.width, height: output.height,
                                                  settings: settings, format: format)
            CGImageDestinationAddImage(dest, output, props as CFDictionary)
            guard CGImageDestinationFinalize(dest) else {
                try? fm.removeItem(at: temp)
                throw Self.hasSpace(destination, forBytes: Int64(output.width * output.height)) ? .destinationUnwritable : .diskFull
            }
            return (temp, format)
        }
        if Task.isCancelled {
            try? fm.removeItem(at: encoded)
            throw .cancelled
        }
        do {
            return try ExportNaming.commit(temp: encoded, directory: destination,
                                           base: ExportNaming.baseName(source.lastPathComponent), styleID: assignment.styleID,
                                           fileExtension: format.fileExtension)
        } catch {
            try? fm.removeItem(at: encoded)
            throw .destinationUnwritable
        }
    }

    /// The source's own RGB color space (so wide-gamut photos stay wide-gamut); sRGB for gray or
    /// unusual sources, since a style can add color.
    static func outputColorSpace(for image: CGImage) -> CGColorSpace {
        guard let space = image.colorSpace, space.model == .rgb, space.name != nil else { return RenderContext.sRGB }
        return space
    }

    static func isWritableDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
            && FileManager.default.isWritableFile(atPath: url.path)
    }

    static func hasSpace(_ url: URL, forBytes bytes: Int64) -> Bool {
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let available = values?.volumeAvailableCapacityForImportantUsage else { return true }
        return available > bytes
    }
}
