import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import PhotoshipCore

/// Thread-safe holder for the latest job update.
final class JobBox: @unchecked Sendable {
    private let lock = NSLock()
    private var job: ExportJob?
    private var states: [ExportJobState] = []
    func update(_ job: ExportJob) { lock.withLock { self.job = job; states.append(job.state) } }
    var latest: ExportJob? { lock.withLock { job } }
    var seenStates: [ExportJobState] { lock.withLock { states } }
}

enum ExportTestSupport {
    /// A 16-bit-per-channel PNG gradient (no fixture file needed).
    static func writeSixteenBitPNG(to url: URL, width: Int, height: Int) throws {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 16, bytesPerRow: 0,
                                             space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let gradient = try #require(CGGradient(colorsSpace: space, colors: [CGColor(red: 0.1, green: 0.3, blue: 0.6, alpha: 1),
                                                                            CGColor(red: 0.9, green: 0.7, blue: 0.4, alpha: 1)] as CFArray,
                                               locations: nil))
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
        let image = try #require(context.makeImage())
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
    }

    static let renderer = StyleTestSupport.renderer

    /// Copies fixtures into a fresh source folder and returns Photos for them.
    static func sourceFolder(_ dir: TempDir, files: [(fixture: String, name: String)]) throws -> (URL, [Photo]) {
        let folder = dir.file("source")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in files {
            try FileManager.default.copyItem(at: Fixtures.url(file.fixture), to: folder.appendingPathComponent(file.name))
        }
        let scanned = try FolderScanner.scan(folder)
        let photos = scanned.map { PhotoMetadataReader.makePhoto($0, in: folder) }
            .sorted { $0.fileName.localizedStandardCompare($1.fileName) == .orderedAscending }
        return (folder, photos)
    }

    static func destination(_ dir: TempDir) throws -> URL {
        let url = dir.file("out")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func assignments(_ photos: [Photo], style: String = "nostalgic") -> [PhotoID: StyleAssignment] {
        Dictionary(uniqueKeysWithValues: photos.map { ($0.fileName, StyleAssignment(photoID: $0.fileName, styleID: style)) })
    }

    static func tempFiles(in url: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).filter { $0.hasPrefix(".photoship-") }
    }
}

@Suite(.serialized) struct ExportServiceTests {
    @Test func completedJobExportsEveryStyledPhoto() async throws {
        let dir = TempDir("export")
        let (folder, photos) = try ExportTestSupport.sourceFolder(dir, files: [
            ("formats/sample.jpg", "one.jpg"), ("formats/sample.png", "two.png"), ("formats/sample.heic", "three.heic"),
        ])
        let dest = try ExportTestSupport.destination(dir)
        let job = ExportJob.make(photos: photos, assignments: ExportTestSupport.assignments(photos), catalog: .bundled,
                                 settings: ExportSettings(), destination: dest, sourceFolder: folder)
        let box = JobBox()
        let result = await ExportService(renderer: ExportTestSupport.renderer).run(job) { box.update($0) }
        #expect(result.state == .completed)
        #expect(result.exportedCount == 3)
        #expect(result.completedCount == 3 && result.totalCount == 3)
        #expect(box.seenStates.first == .running)
        #expect(box.seenStates.last == .completed)
        let names = try FileManager.default.contentsOfDirectory(atPath: dest.path).sorted()
        // Each export keeps its source's format.
        #expect(names == ["one-nostalgic.jpg", "three-nostalgic.heic", "two-nostalgic.png"])
    }

    @Test func cancelKeepsFinishedFilesAndLeavesNoTempFiles() async throws {
        let dir = TempDir("export")
        let files = (0..<24).map { (fixture: "charts/scene-landscape.jpg", name: String(format: "p%02d.jpg", $0)) }
        let (folder, photos) = try ExportTestSupport.sourceFolder(dir, files: files)
        let dest = try ExportTestSupport.destination(dir)
        let job = ExportJob.make(photos: photos, assignments: ExportTestSupport.assignments(photos), catalog: .bundled,
                                 settings: ExportSettings(), destination: dest, sourceFolder: folder)
        let box = JobBox()
        let service = ExportService(renderer: ExportTestSupport.renderer, maxConcurrent: 2)
        let task = Task { await service.run(job) { box.update($0) } }
        while (box.latest?.completedCount ?? 0) < 2 { try await Task.sleep(for: .milliseconds(5)) }
        task.cancel()
        let result = await task.value

        #expect(result.state == .cancelled)
        #expect(box.seenStates.contains(.cancelling))
        #expect(result.exportedCount >= 2 && result.exportedCount < 24)
        #expect(result.skippedItems.allSatisfy { $0.state == .skipped(.cancelled) })
        #expect(result.completedCount == result.totalCount)
        #expect(ExportTestSupport.tempFiles(in: dest).isEmpty)
        // Every finished file is a complete, decodable JPEG.
        let exported = try FileManager.default.contentsOfDirectory(atPath: dest.path)
        #expect(exported.count == result.exportedCount)
        for name in exported {
            #expect(throws: Never.self) { _ = try ImageLoader.downsampled(url: dest.appendingPathComponent(name), maxPixelSize: 64) }
        }
    }

    @Test func unwritableDestinationFailsTheJob() async throws {
        let dir = TempDir("export")
        let (folder, photos) = try ExportTestSupport.sourceFolder(dir, files: [("formats/sample.jpg", "a.jpg"), ("formats/sample.png", "b.png")])
        let dest = try ExportTestSupport.destination(dir)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dest.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dest.path) }
        let job = ExportJob.make(photos: photos, assignments: ExportTestSupport.assignments(photos), catalog: .bundled,
                                 settings: ExportSettings(), destination: dest, sourceFolder: folder)
        let result = await ExportService(renderer: ExportTestSupport.renderer, maxConcurrent: 1).run(job)
        #expect(result.state == .failed)
        #expect(result.fatalFailure == .destinationUnwritable)
        #expect(result.exportedCount == 0)
        #expect(result.failedItems.count == 2)
    }

    @Test func noStyleAndUnreadableAreSkipped() throws {
        let dir = TempDir("export")
        let (folder, photos) = try ExportTestSupport.sourceFolder(dir, files: [
            ("formats/sample.jpg", "styled.jpg"), ("formats/sample.png", "plain.png"),
            ("folder-sample/broken.jpg", "broken.jpg"), ("formats/sample.tiff", "retired.tiff"),
        ])
        var assignments = ExportTestSupport.assignments(photos.filter { $0.fileName != "plain.png" })
        assignments["retired.tiff"] = StyleAssignment(photoID: "retired.tiff", styleID: "no-longer-exists")
        let job = ExportJob.make(photos: photos, assignments: assignments, catalog: .bundled, settings: ExportSettings(),
                                 destination: dir.url, sourceFolder: folder)
        let states = Dictionary(uniqueKeysWithValues: job.items.map { ($0.photoID, $0.state) })
        #expect(states["styled.jpg"] == .queued)
        #expect(states["plain.png"] == .skipped(.noStyle))
        #expect(states["retired.tiff"] == .skipped(.noStyle))
        #expect(states["broken.jpg"] == .skipped(.unreadableSource))
        #expect(job.totalCount == 1)
    }

    @Test func itemsSnapshotAssignmentsAtCreation() throws {
        let dir = TempDir("export")
        let (folder, photos) = try ExportTestSupport.sourceFolder(dir, files: [("formats/sample.jpg", "a.jpg")])
        var assignments = ExportTestSupport.assignments(photos, style: "vivid")
        let job = ExportJob.make(photos: photos, assignments: assignments, catalog: .bundled, settings: ExportSettings(),
                                 destination: dir.url, sourceFolder: folder)
        assignments["a.jpg"] = StyleAssignment(photoID: "a.jpg", styleID: "sepia", strength: 10)
        #expect(job.items[0].assignment?.styleID == "vivid")
        #expect(job.items[0].assignment?.strength == 100)
    }

    @Test func leftoverTempFilesAreCleanedAtStart() async throws {
        let dir = TempDir("export")
        let (folder, photos) = try ExportTestSupport.sourceFolder(dir, files: [("formats/sample.jpg", "a.jpg")])
        let dest = try ExportTestSupport.destination(dir)
        let stale = dest.appendingPathComponent(".photoship-crashed.tmp")
        try Data("partial".utf8).write(to: stale)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -4000)], ofItemAtPath: stale.path)
        let job = ExportJob.make(photos: photos, assignments: ExportTestSupport.assignments(photos), catalog: .bundled,
                                 settings: ExportSettings(), destination: dest, sourceFolder: folder)
        _ = await ExportService(renderer: ExportTestSupport.renderer).run(job)
        #expect(!FileManager.default.fileExists(atPath: stale.path))
    }

    // MARK: Style grid window: one photo, many styles

    @Test func variantsExportOneFilePerStyle() async throws {
        let dir = TempDir("export")
        let (folder, photos) = try ExportTestSupport.sourceFolder(dir, files: [("charts/scene-landscape.jpg", "IMG_0042.jpg")])
        let dest = try ExportTestSupport.destination(dir)
        let job = ExportJob.makeVariants(photo: photos[0], styleIDs: ["blue-hour", "noir-film", "blue-hour", "no-such-style", "vivid"],
                                         catalog: ExportTestSupport.renderer.catalog, settings: ExportSettings(),
                                         destination: dest, sourceFolder: folder)
        #expect(job.items.count == 3)   // duplicates and unknown styles dropped
        #expect(Set(job.items.map(\.id)).count == 3)
        let result = await ExportService(renderer: ExportTestSupport.renderer).run(job)
        #expect(result.state == .completed)
        let names = try FileManager.default.contentsOfDirectory(atPath: dest.path).sorted()
        #expect(names == ["IMG_0042-blue-hour.jpg", "IMG_0042-noir-film.jpg", "IMG_0042-vivid.jpg"])
    }

    @Test func variantsOfAnUnreadablePhotoAreSkipped() throws {
        let dir = TempDir("export")
        var photo = Photo(fileID: 1, fileName: "broken.jpg", format: .jpeg, fileSize: 1, modifiedAt: Date())
        photo.loadState = .unreadable
        let job = ExportJob.makeVariants(photo: photo, styleIDs: ["vivid", "sepia"], catalog: ExportTestSupport.renderer.catalog,
                                         settings: ExportSettings(), destination: dir.url, sourceFolder: dir.url)
        #expect(job.totalCount == 0)
        #expect(job.items.allSatisfy { $0.state == .skipped(.unreadableSource) })
    }
}
