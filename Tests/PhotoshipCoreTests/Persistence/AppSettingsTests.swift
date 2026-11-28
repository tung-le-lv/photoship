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

    // MARK: Feature 002: collapsed genres and favorites

    @Test func collapsedGenresToggleAndRoundTrip() throws {
        var settings = AppSettings()
        #expect(settings.collapsedGenres.isEmpty)
        settings.toggleCollapsed("food")
        settings.toggleCollapsed("wedding")
        settings.toggleCollapsed("food")
        #expect(settings.collapsedGenres == ["wedding"])
        let store = AppDataStore(root: TempDir("settings").url)
        try store.save(settings, to: AppSettings.relativePath)
        #expect(store.load(AppSettings.self, from: AppSettings.relativePath).value.isCollapsed("wedding"))
    }

    @Test func collapsedGenresIgnoreDuplicatesAndOldFilesDecode() throws {
        let dir = TempDir("settings")
        let store = AppDataStore(root: dir.url)
        let old = #"{"schemaVersion": 1, "recentFolders": []}"#
        try Data(old.utf8).write(to: store.url(for: AppSettings.relativePath))
        let (settings, outcome) = store.load(AppSettings.self, from: AppSettings.relativePath)
        #expect(outcome == .loaded)
        #expect(settings.collapsedGenres.isEmpty)
        #expect(settings.favoriteStyleIDs == nil)
        var dup = AppSettings()
        dup.collapsedGenreIDs = ["food", "food", "unknown"]
        #expect(dup.collapsedGenres == ["food", "unknown"])
    }

    @Test func favoritesDefaultToOriginalEightInOldShortcutOrder() {
        let settings = AppSettings()
        #expect(settings.favoriteStyleIDs == nil)
        #expect(settings.resolvedFavorites == ["vivid", "nostalgic", "natural", "soft-portrait", "cool-matte", "golden-hour", "monochrome", "sepia"])
        #expect(settings.shortcutFavorites(in: .bundled) == settings.resolvedFavorites)
    }

    @Test func favoritesAddRemoveAndMove() {
        var settings = AppSettings()
        settings.toggleFavorite("misty-morning")
        #expect(settings.favoriteStyleIDs?.count == 9)
        #expect(settings.resolvedFavorites.last == "misty-morning")
        settings.toggleFavorite("vivid")
        #expect(!settings.isFavorite("vivid"))
        settings.toggleFavorite("noir-film")
        settings.moveFavorites(fromOffsets: [settings.resolvedFavorites.count - 1], toOffset: 0)
        #expect(settings.resolvedFavorites.first == "noir-film")
        #expect(Set(settings.resolvedFavorites).count == settings.resolvedFavorites.count)
    }

    @Test func unknownFavoritesAreKeptButSkippedForShortcuts() throws {
        var settings = AppSettings()
        settings.favoriteStyleIDs = ["retired-style", "noir-film", "vivid"] + (0..<10).map { _ in "blue-hour" }
        #expect(settings.knownFavorites(in: .bundled) == ["noir-film", "vivid", "blue-hour"])
        #expect(settings.resolvedFavorites.first == "retired-style")
        settings.favoriteStyleIDs = StyleCatalog.bundled.styles.prefix(12).map(\.id)
        #expect(settings.shortcutFavorites(in: .bundled).count == 9)
        let store = AppDataStore(root: TempDir("settings").url)
        try store.save(settings, to: AppSettings.relativePath)
        #expect(store.load(AppSettings.self, from: AppSettings.relativePath).value.favoriteStyleIDs == settings.favoriteStyleIDs)
    }
}
