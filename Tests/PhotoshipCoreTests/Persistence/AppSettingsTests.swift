import Foundation
import Testing
@testable import PhotoshipCore

@Suite struct AppSettingsTests {
    private func recent(_ id: String) -> RecentFolder {
        // Millisecond-precision date: app data stores dates as ISO 8601 with milliseconds.
        RecentFolder(folderID: id, displayName: id, bookmark: Data(id.utf8), lastOpenedAt: Date(timeIntervalSince1970: 1_700_000_000.25))
    }

    @Test func recentFoldersAreMostRecentFirstCappedAndDeduplicated() {
        var settings = AppSettings()
        for i in 0..<12 { settings.recordOpen(recent("f\(i)")) }
        #expect(settings.recentFolders.count == 10)
        #expect(settings.recentFolders.first?.folderID == "f11")
        #expect(settings.recentFolders.last?.folderID == "f2")

        settings.recordOpen(recent("f5"))
        #expect(settings.recentFolders.count == 10)
        #expect(settings.recentFolders.first?.folderID == "f5")
        #expect(settings.recentFolders.filter { $0.folderID == "f5" }.count == 1)
    }

    @Test func lastFolderIDIsUpdatedOnOpen() {
        var settings = AppSettings()
        settings.recordOpen(recent("a"))
        settings.recordOpen(recent("b"))
        #expect(settings.lastFolderID == "b")
        #expect(settings.lastFolder?.folderID == "b")
        settings.removeRecent("b")
        #expect(settings.lastFolderID == nil)
    }

    @Test func settingsRoundTrip() throws {
        let dir = TempDir("settings")
        let store = AppDataStore(root: dir.url)
        var settings = AppSettings()
        settings.recordOpen(recent("a"))
        settings.exportDefaults = ExportSettings(jpegQuality: 75, removeLocation: true)
        try store.save(settings, to: AppSettings.relativePath)
        #expect(store.load(AppSettings.self, from: AppSettings.relativePath).value == settings)
    }

    @Test func bookmarkResolvesUntilTargetIsDeleted() throws {
        let dir = TempDir("settings")
        let folder = dir.file("Photos")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let bookmark = try BookmarkStore.makeBookmark(for: folder)
        let resolved = try #require(BookmarkStore.resolve(bookmark))
        #expect(resolved.url.resolvingSymlinksInPath().path == folder.resolvingSymlinksInPath().path)

        try FileManager.default.removeItem(at: folder)
        #expect(BookmarkStore.resolve(bookmark) == nil)
    }
}
