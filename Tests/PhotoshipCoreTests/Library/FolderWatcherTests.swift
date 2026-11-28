import Foundation
import Testing
@testable import PhotoshipCore

/// Collects watcher events for tests.
private final class EventLog: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [FolderWatcher.Event] = []
    func append(_ e: FolderWatcher.Event) { lock.withLock { events.append(e) } }
    var all: [FolderWatcher.Event] { lock.withLock { events } }

    /// Waits up to `timeout` for an event matching `predicate`.
    func wait(timeout: Duration = .seconds(5), _ predicate: (FolderWatcher.Event) -> Bool) async -> FolderWatcher.Event? {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if let match = all.first(where: predicate) { return match }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }
}

@Suite(.serialized) struct FolderWatcherTests {
    private func diff(_ event: FolderWatcher.Event) -> FolderDiff? {
        if case .changed(let diff, _) = event { return diff }
        return nil
    }

    @Test func diffMatchesRenamesByFileID() {
        let d = Date()
        let old = [ScannedFile(name: "a.jpg", fileID: 1, fileSize: 1, modifiedAt: d, format: .jpeg),
                   ScannedFile(name: "b.jpg", fileID: 2, fileSize: 1, modifiedAt: d, format: .jpeg),
                   ScannedFile(name: "c.jpg", fileID: 3, fileSize: 1, modifiedAt: d, format: .jpeg)]
        let new = [ScannedFile(name: "a2.jpg", fileID: 1, fileSize: 1, modifiedAt: d, format: .jpeg),
                   ScannedFile(name: "c.jpg", fileID: 3, fileSize: 2, modifiedAt: d, format: .jpeg),
                   ScannedFile(name: "d.jpg", fileID: 4, fileSize: 1, modifiedAt: d, format: .jpeg)]
        let diff = FolderDiff.compute(old: old, new: new)
        #expect(diff.renamed.map { "\($0.from)>\($0.to)" } == ["a.jpg>a2.jpg"])
        #expect(diff.removed == ["b.jpg"])
        #expect(diff.inserted.map(\.name) == ["d.jpg"])
        #expect(diff.modified.map(\.name) == ["c.jpg"])
    }

    @Test func detectsAddRemoveAndRenameWithinFiveSeconds() async throws {
        let dir = TempDir("watch")
        let fm = FileManager.default
        try fm.copyItem(at: Fixtures.url("formats/sample.jpg"), to: dir.file("one.jpg"))
        try fm.copyItem(at: Fixtures.url("formats/sample.png"), to: dir.file("two.png"))
        let log = EventLog()
        let watcher = FolderWatcher(url: dir.url, initialFiles: try FolderScanner.scan(dir.url), latency: 0.2, debounce: 0.2) { log.append($0) }
        watcher.start()
        defer { watcher.stop() }
        try await Task.sleep(for: .milliseconds(300))

        // Add
        try fm.copyItem(at: Fixtures.url("formats/sample.heic"), to: dir.file("three.heic"))
        let added = await log.wait { diff($0)?.inserted.contains { $0.name == "three.heic" } == true }
        #expect(added != nil, "insert not reported within 5 s")

        // Rename (reported as a rename, not remove + add)
        try fm.moveItem(at: dir.file("one.jpg"), to: dir.file("uno.jpg"))
        let renamed = await log.wait { diff($0)?.renamed.contains { $0.from == "one.jpg" && $0.to == "uno.jpg" } == true }
        #expect(renamed != nil, "rename not reported within 5 s")
        if let renamed, let d = diff(renamed) {
            #expect(!d.removed.contains("one.jpg"))
            #expect(!d.inserted.contains { $0.name == "uno.jpg" })
        }

        // Remove
        try fm.removeItem(at: dir.file("two.png"))
        let removed = await log.wait { diff($0)?.removed.contains("two.png") == true }
        #expect(removed != nil, "removal not reported within 5 s")
    }

    @Test func reportsRootGoneAndBack() async throws {
        let dir = TempDir("watch")
        let folder = dir.file("Card")
        let parked = dir.file("Parked")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let log = EventLog()
        let watcher = FolderWatcher(url: folder, initialFiles: [], latency: 0.2, debounce: 0.2) { log.append($0) }
        watcher.start()
        defer { watcher.stop() }
        try await Task.sleep(for: .milliseconds(300))

        try FileManager.default.moveItem(at: folder, to: parked)
        let gone = await log.wait { if case .rootGone = $0 { return true }; return false }
        #expect(gone != nil)

        try FileManager.default.moveItem(at: parked, to: folder)
        let back = await log.wait(timeout: .seconds(6)) { if case .rootBack = $0 { return true }; return false }
        #expect(back != nil)
    }
}
