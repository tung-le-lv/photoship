import Foundation

/// A recently opened folder (data-model.md RecentFolder).
public struct RecentFolder: Codable, Sendable, Equatable, Identifiable {
    public var id: FolderID { folderID }
    public var folderID: FolderID
    public var displayName: String
    /// Security-scoped bookmark data.
    public var bookmark: Data
    public var lastOpenedAt: Date

    public init(folderID: FolderID, displayName: String, bookmark: Data, lastOpenedAt: Date = Date()) {
        self.folderID = folderID
        self.displayName = displayName
        self.bookmark = bookmark
        self.lastOpenedAt = lastOpenedAt
    }
}

/// settings.json (data-model.md AppSettings, contracts/app-data.md#settingsjson).
public struct AppSettings: VersionedFile, Equatable {
    public static let currentSchemaVersion = 1
    public static let maxRecentFolders = 10
    public static let relativePath = "settings.json"
    public static func makeDefault() -> AppSettings { AppSettings() }

    public var schemaVersion: Int = AppSettings.currentSchemaVersion
    public var lastFolderID: FolderID?
    /// Most recent first, at most 10, unique by folder ID.
    public var recentFolders: [RecentFolder] = []
    public var exportDefaults: ExportSettings?
    /// User-ordered favorite styles; nil = never set (data-model.md AppSettings.favoriteStyleIDs).
    public var favoriteStyleIDs: [StyleID]?
    /// Collapsed genre sections in the style panel (data-model.md AppSettings.collapsedGenreIDs).
    /// Optional so files written before this key existed still decode.
    public var collapsedGenreIDs: [GenreID]?

    public init() {}

    /// Records that a folder was opened: moves it to the front, dedupes, caps at 10,
    /// and makes it the folder reopened on launch.
    public mutating func recordOpen(_ folder: RecentFolder) {
        recentFolders.removeAll { $0.folderID == folder.folderID }
        recentFolders.insert(folder, at: 0)
        if recentFolders.count > Self.maxRecentFolders {
            recentFolders.removeLast(recentFolders.count - Self.maxRecentFolders)
        }
        lastFolderID = folder.folderID
    }

    public mutating func removeRecent(_ folderID: FolderID) {
        recentFolders.removeAll { $0.folderID == folderID }
        if lastFolderID == folderID { lastFolderID = nil }
    }

    public mutating func clearRecents() {
        recentFolders = []
    }

    // MARK: Panel preferences (feature 002, contracts/settings-additions.md)

    public var collapsedGenres: Set<GenreID> { Set(collapsedGenreIDs ?? []) }

    public func isCollapsed(_ genre: GenreID) -> Bool { collapsedGenres.contains(genre) }

    public mutating func toggleCollapsed(_ genre: GenreID) {
        var set = collapsedGenres
        if set.contains(genre) { set.remove(genre) } else { set.insert(genre) }
        collapsedGenreIDs = set.sorted()
    }

    // MARK: Favorites (FR-011 to FR-014)

    /// Feature 001's styles in their old ⌃1…⌃8 order (FR-014).
    public static let defaultFavorites: [StyleID] = [
        "vivid", "nostalgic", "natural", "soft-portrait", "cool-matte", "golden-hour", "monochrome", "sepia",
    ]

    /// The favorites in order, applying the default when never set.
    public var resolvedFavorites: [StyleID] { favoriteStyleIDs ?? Self.defaultFavorites }

    public func isFavorite(_ id: StyleID) -> Bool { resolvedFavorites.contains(id) }

    /// Adds to the end, or removes. The first edit writes the full list.
    public mutating func toggleFavorite(_ id: StyleID) {
        var list = resolvedFavorites
        if let index = list.firstIndex(of: id) { list.remove(at: index) } else { list.append(id) }
        favoriteStyleIDs = list
    }

    /// Moves favorites (offsets refer to `resolvedFavorites`).
    public mutating func moveFavorites(fromOffsets source: IndexSet, toOffset destination: Int) {
        var list = resolvedFavorites
        let moving = source.sorted().map { list[$0] }
        for index in source.sorted(by: >) { list.remove(at: index) }
        let insertAt = destination - source.filter { $0 < destination }.count
        list.insert(contentsOf: moving, at: max(0, min(insertAt, list.count)))
        favoriteStyleIDs = list
    }

    /// The favorites that exist in the catalog, in order (unknown ids are kept but skipped).
    public func knownFavorites(in catalog: StyleCatalog) -> [StyleID] {
        var seen = Set<StyleID>()
        return resolvedFavorites.filter { catalog.contains($0) && seen.insert($0).inserted }
    }

    /// The styles on ⌃1…⌃9 (FR-013).
    public func shortcutFavorites(in catalog: StyleCatalog) -> [StyleID] {
        Array(knownFavorites(in: catalog).prefix(9))
    }

    public var lastFolder: RecentFolder? {
        guard let lastFolderID else { return nil }
        return recentFolders.first { $0.folderID == lastFolderID }
    }
}
