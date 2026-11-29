import CoreServices
import Foundation

/// The difference between two scans of a folder. Renames are matched by file ID.
public struct FolderDiff: Sendable, Equatable {
    public var inserted: [ScannedFile] = []
    public var removed: [String] = []
    public var renamed: [Rename] = []
    /// Same name, but size or modification date changed.
    public var modified: [ScannedFile] = []

    public struct Rename: Sendable, Equatable {
        public var from: String
        public var to: String
        public var file: ScannedFile
    }

    public var isEmpty: Bool { inserted.isEmpty && removed.isEmpty && renamed.isEmpty && modified.isEmpty }

    public static func compute(old: [ScannedFile], new: [ScannedFile]) -> FolderDiff {
        let oldByName = Dictionary(old.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        let newByName = Dictionary(new.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        var diff = FolderDiff()
        var removedByID: [UInt64: String] = [:]
        var removedNames: [String] = []
        for file in old where newByName[file.name] == nil {
            removedNames.append(file.name)
            if file.fileID != 0 { removedByID[file.fileID] = file.name }
        }
        var renamedFrom = Set<String>()
        for file in new {
            if let previous = oldByName[file.name] {
                if previous.fileSize != file.fileSize || abs(previous.modifiedAt.timeIntervalSince(file.modifiedAt)) >= 0.001
                    || previous.companions != file.companions {
                    diff.modified.append(file)
                }
            } else if file.fileID != 0, let from = removedByID[file.fileID], !renamedFrom.contains(from) {
                diff.renamed.append(Rename(from: from, to: file.name, file: file))
                renamedFrom.insert(from)
            } else {
                diff.inserted.append(file)
            }
        }
        diff.removed = removedNames.filter { !renamedFrom.contains($0) }
        return diff
    }
}

/// Watches one folder with FSEvents and reports debounced, diffed changes (research R10).
public final class FolderWatcher: @unchecked Sendable {
    public enum Event: Sendable {
        case changed(FolderDiff, files: [ScannedFile])
        case rootGone
        case rootBack(files: [ScannedFile])
    }

    public let url: URL
    private let latency: TimeInterval
    private let debounce: TimeInterval
    private let handler: @Sendable (Event) -> Void
    private let queue = DispatchQueue(label: "app.photoship.folderwatcher", qos: .utility)
    private var stream: FSEventStreamRef?
    // Accessed only on `queue`.
    private var files: [ScannedFile]
    private var isGone = false
    private var rescanScheduled = false
    private var pollTimer: DispatchSourceTimer?
    private var stopped = false

    public init(url: URL, initialFiles: [ScannedFile], latency: TimeInterval = 0.5, debounce: TimeInterval = 0.3,
                startsGone: Bool = false, handler: @escaping @Sendable (Event) -> Void) {
        self.url = url.resolvingSymlinksInPath()
        self.files = initialFiles
        self.latency = latency
        self.debounce = debounce
        self.isGone = startsGone
        self.handler = handler
    }

    deinit { stopStream() }

    /// Starts watching. A catch-up rescan runs right away, so changes made between the initial
    /// scan and the stream starting are not missed.
    public func start() {
        queue.sync {
            stopped = false
            startStream()
            if isGone { startPolling() } else { scheduleRescan() }
        }
    }

    public func stop() {
        queue.sync {
            stopped = true
            pollTimer?.cancel()
            pollTimer = nil
            stopStream()
        }
    }

    // MARK: FSEvents

    private func startStream() {
        guard stream == nil else { return }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, _, flags, _ in
            guard let info else { return }
            let watcher = Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue()
            var rootChanged = false
            for i in 0..<count where flags[i] & UInt32(kFSEventStreamEventFlagRootChanged) != 0 {
                rootChanged = true
            }
            watcher.eventsArrived(rootChanged: rootChanged)
        }
        let flags = UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagNoDefer)
        guard let created = FSEventStreamCreate(kCFAllocatorDefault, callback, &context, [url.path] as CFArray,
                                                FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency, flags) else {
            Log.library.error("FSEventStreamCreate failed for \(self.url.path, privacy: .private)")
            return
        }
        FSEventStreamSetDispatchQueue(created, queue)
        FSEventStreamStart(created)
        stream = created
    }

    private func stopStream() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    /// Called on `queue` by FSEvents.
    private func eventsArrived(rootChanged: Bool) {
        if rootChanged {
            // The folder itself moved, was deleted or its volume went away; re-create the stream
            // so a returning folder is watched again.
            stopStream()
            startStream()
        }
        scheduleRescan()
    }

    private func scheduleRescan() {
        guard !rescanScheduled, !stopped else { return }
        rescanScheduled = true
        queue.asyncAfter(deadline: .now() + debounce) { [self] in
            rescanScheduled = false
            rescan()
        }
    }

    private func rescan() {
        guard !stopped else { return }
        do {
            let newFiles = try FolderScanner.scan(url)
            if isGone {
                isGone = false
                pollTimer?.cancel()
                pollTimer = nil
                files = newFiles
                stopStream()
                startStream()
                handler(.rootBack(files: newFiles))
                return
            }
            let diff = FolderDiff.compute(old: files, new: newFiles)
            files = newFiles
            if !diff.isEmpty { handler(.changed(diff, files: newFiles)) }
        } catch {
            if !isGone {
                isGone = true
                handler(.rootGone)
                startPolling()
            }
        }
    }

    /// While the folder is unavailable, check every 2 s whether it came back.
    private func startPolling() {
        guard pollTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 2, repeating: 2)
        timer.setEventHandler { [weak self] in self?.rescan() }
        timer.resume()
        pollTimer = timer
    }
}
