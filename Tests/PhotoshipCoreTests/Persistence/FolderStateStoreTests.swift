import Foundation
import Testing
@testable import PhotoshipCore

@Suite struct FolderStateStoreTests {
    @Test func folderIDSurvivesRename() throws {
        let dir = TempDir("state")
        let original = dir.file("Trip")
        try FileManager.default.createDirectory(at: original, withIntermediateDirectories: true)
        let before = FolderIdentity.folderID(for: original)
        let renamed = dir.file("Trip 2025")
        try FileManager.default.moveItem(at: original, to: renamed)
        #expect(FolderIdentity.folderID(for: renamed) == before)
        #expect(before.count == 64)
        let other = dir.file("Other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        #expect(FolderIdentity.folderID(for: other) != before)
    }

    @Test func indexEntryIsReusedOnlyWhenSizeAndDateMatch() {
        let date = Date(timeIntervalSince1970: 1_700_000_000.123)
        let photo = Photo(fileID: 7, fileName: "a.jpg", format: .jpeg, fileSize: 100, modifiedAt: date,
                          pixelWidth: 10, pixelHeight: 20, loadState: .ready)
        let entry = IndexedPhoto(photo)
        #expect(entry.matches(ScannedFile(name: "a.jpg", fileID: 7, fileSize: 100, modifiedAt: date, format: .jpeg)))
        #expect(!entry.matches(ScannedFile(name: "a.jpg", fileID: 7, fileSize: 101, modifiedAt: date, format: .jpeg)))
        #expect(!entry.matches(ScannedFile(name: "a.jpg", fileID: 7, fileSize: 100, modifiedAt: date.addingTimeInterval(0.5), format: .jpeg)))
    }

    @Test func indexAndPreferencesRoundTripWithMillisecondDates() throws {
        let dir = TempDir("state")
        let dataStore = AppDataStore(root: dir.url)
        let date = Date(timeIntervalSince1970: 1_700_000_000.456)
        let store = FolderStateStore(folderID: "abc", dataStore: dataStore)
        store.replaceIndex(with: [Photo(fileID: 1, fileName: "a.jpg", format: .jpeg, fileSize: 5, modifiedAt: date,
                                        captureDate: date, pixelWidth: 4, pixelHeight: 3, loadState: .ready)])
        store.setSortOrder(.fileName)
        store.setThumbnailSize(.large)
        store.flush()

        let reloaded = FolderStateStore(folderID: "abc", dataStore: dataStore)
        #expect(reloaded.sortOrder == .fileName)
        #expect(reloaded.thumbnailSize == .large)
        let entry = try #require(reloaded.indexedPhoto(named: "a.jpg"))
        #expect(entry.matches(ScannedFile(name: "a.jpg", fileID: 1, fileSize: 5, modifiedAt: date, format: .jpeg)))
        #expect(entry.photo(named: "a.jpg").loadState == .ready)
    }

    @Test func unknownKeysAndAssignmentsArePreserved() throws {
        let dir = TempDir("state")
        let dataStore = AppDataStore(root: dir.url)
        let json = """
        {"schemaVersion": 1, "folderID": "abc", "sortOrder": "captureDateDescending", "thumbnailSize": "small",
         "photos": {}, "assignments": {"a.jpg": {"styleID": "vivid", "strength": 70, "updatedAt": "2026-11-28T10:20:00Z"}},
         "futureFeature": {"enabled": true, "list": [1, 2]}}
        """
        try FileManager.default.createDirectory(at: dir.file("folders"), withIntermediateDirectories: true)
        try Data(json.utf8).write(to: dataStore.url(for: "folders/abc.json"))

        let store = FolderStateStore(folderID: "abc", dataStore: dataStore)
        store.setThumbnailSize(.medium)
        store.flush()

        let saved = dataStore.load(FolderStateFile.self, from: "folders/abc.json").value
        #expect(saved.thumbnailSize == .medium)
        #expect(saved.sortOrder == .captureDateDescending)
        #expect(saved.assignments["a.jpg"]?.styleID == "vivid")
        #expect(saved.extra["futureFeature"] == .object(["enabled": .bool(true), "list": .array([.number(1), .number(2)])]))
    }
}
