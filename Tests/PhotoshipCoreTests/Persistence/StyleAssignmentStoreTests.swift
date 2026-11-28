import Foundation
import Testing
@testable import PhotoshipCore

@Suite(.serialized) struct StyleAssignmentStoreTests {
    private func assignment(_ photo: String, _ style: String, _ strength: Int = 100) -> StyleAssignment {
        StyleAssignment(photoID: photo, styleID: style, strength: strength, updatedAt: Date(timeIntervalSince1970: 1_700_000_000.5))
    }

    @Test func applyReplacesAndRemoveDeletes() {
        let store = FolderStateStore(folderID: "f", dataStore: AppDataStore(root: TempDir("assign").url))
        store.setAssignment(assignment("a.jpg", "vivid"))
        store.setAssignment(assignment("a.jpg", "sepia", 40))
        #expect(store.allAssignments.count == 1)
        #expect(store.assignment(for: "a.jpg")?.styleID == "sepia")
        #expect(store.assignment(for: "a.jpg")?.strength == 40)
        store.removeAssignment(for: "a.jpg")
        #expect(store.assignment(for: "a.jpg") == nil)
    }

    @Test func strengthIsClampedToRange() {
        #expect(StyleAssignment(photoID: "a", styleID: "vivid", strength: 140).strength == 100)
        #expect(StyleAssignment(photoID: "a", styleID: "vivid", strength: -5).strength == 0)
    }

    @Test func assignmentsRoundTripAcrossReloads() {
        let dir = TempDir("assign")
        let dataStore = AppDataStore(root: dir.url)
        let store = FolderStateStore(folderID: "f", dataStore: dataStore)
        store.setAssignments(["a.jpg": assignment("a.jpg", "vivid", 70), "b.jpg": assignment("b.jpg", "nostalgic")])
        store.flush()
        let reloaded = FolderStateStore(folderID: "f", dataStore: dataStore)
        #expect(reloaded.allAssignments == ["a.jpg": assignment("a.jpg", "vivid", 70), "b.jpg": assignment("b.jpg", "nostalgic")])
    }

    @Test func unknownStyleIDIsPreservedOnDisk() {
        let dir = TempDir("assign")
        let dataStore = AppDataStore(root: dir.url)
        let store = FolderStateStore(folderID: "f", dataStore: dataStore)
        store.setAssignment(assignment("a.jpg", "retired-style"))
        store.setAssignment(assignment("b.jpg", "vivid"))
        store.flush()
        let reloaded = FolderStateStore(folderID: "f", dataStore: dataStore)
        #expect(reloaded.assignment(for: "a.jpg")?.styleID == "retired-style")
        #expect(!StyleCatalog.bundled.contains("retired-style"))
    }

    private func waitFor(_ session: FolderSession, timeout: Duration = .seconds(6), _ predicate: @escaping @Sendable (FolderSession.Snapshot) -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if predicate(await session.currentSnapshot) { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    @Test func renameWhileOpenCarriesAssignment() async throws {
        let dir = TempDir("assign")
        let folder = dir.file("photos")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: Fixtures.url("formats/sample.jpg"), to: folder.appendingPathComponent("one.jpg"))
        let session = FolderSession(url: folder, dataStore: AppDataStore(root: dir.file("support")))
        await session.open()
        session.store.setAssignment(assignment("one.jpg", "vivid", 60))

        try FileManager.default.moveItem(at: folder.appendingPathComponent("one.jpg"), to: folder.appendingPathComponent("uno.jpg"))
        #expect(await waitFor(session) { $0.photos.map(\.fileName) == ["uno.jpg"] })
        #expect(session.store.assignment(for: "uno.jpg")?.styleID == "vivid")
        #expect(session.store.assignment(for: "uno.jpg")?.strength == 60)
        #expect(session.store.assignment(for: "one.jpg") == nil)
        await session.close()
    }

    @Test func renameWhileClosedCarriesAssignmentByFileID() async throws {
        let dir = TempDir("assign")
        let folder = dir.file("photos")
        let dataStore = AppDataStore(root: dir.file("support"))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: Fixtures.url("formats/sample.jpg"), to: folder.appendingPathComponent("one.jpg"))
        let first = FolderSession(url: folder, dataStore: dataStore)
        await first.open()
        first.store.setAssignment(assignment("one.jpg", "sepia"))
        await first.close()

        try FileManager.default.moveItem(at: folder.appendingPathComponent("one.jpg"), to: folder.appendingPathComponent("renamed.jpg"))
        let second = FolderSession(url: folder, dataStore: dataStore)
        await second.open()
        #expect(second.store.assignment(for: "renamed.jpg")?.styleID == "sepia")
        #expect(second.store.assignment(for: "one.jpg") == nil)
        await second.close()
    }

    @Test func deletedPhotoAssignmentIsRemovedAfterScan() async throws {
        let dir = TempDir("assign")
        let folder = dir.file("photos")
        let dataStore = AppDataStore(root: dir.file("support"))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: Fixtures.url("formats/sample.jpg"), to: folder.appendingPathComponent("gone.jpg"))
        try FileManager.default.copyItem(at: Fixtures.url("formats/sample.png"), to: folder.appendingPathComponent("kept.png"))
        let first = FolderSession(url: folder, dataStore: dataStore)
        await first.open()
        first.store.setAssignments(["gone.jpg": assignment("gone.jpg", "vivid"), "kept.png": assignment("kept.png", "natural")])
        await first.close()

        try FileManager.default.removeItem(at: folder.appendingPathComponent("gone.jpg"))
        let second = FolderSession(url: folder, dataStore: dataStore)
        await second.open()
        #expect(second.store.assignment(for: "gone.jpg") == nil)
        #expect(second.store.assignment(for: "kept.png")?.styleID == "natural")
        await second.close()
    }

    @Test func sessionOpensSampleFolderSortedWithUnreadableTile() async throws {
        let dir = TempDir("assign")
        let folder = try dir.copyFixtureFolder("folder-sample")
        let session = FolderSession(url: folder, dataStore: AppDataStore(root: dir.file("support")))
        await session.open()
        let snapshot = await session.currentSnapshot
        #expect(snapshot.availability == .available)
        // New folders default to newest first (feature 003): undated files (modified just now)
        // come first, then a (Jan 3), d (Jan 2), b (Jan 1).
        #expect(snapshot.sortOrder == .captureDateDescending)
        #expect(Array(snapshot.photos.map(\.fileName).suffix(3)) == ["a.jpg", "d.tiff", "b.heic"])
        await session.setSortOrder(.captureDateAscending)
        #expect(Array(await session.currentSnapshot.photos.map(\.fileName).prefix(3)) == ["b.heic", "d.tiff", "a.jpg"])
        #expect(snapshot.photos.first { $0.fileName == "broken.jpg" }?.loadState == .unreadable)
        await session.close()
    }
}
