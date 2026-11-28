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

    public var lastFolder: RecentFolder? {
        guard let lastFolderID else { return nil }
        return recentFolders.first { $0.folderID == lastFolderID }
    }
}
