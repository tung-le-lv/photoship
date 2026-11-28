import CryptoKit
import Foundation

/// Stable folder identity (data-model.md PhotoFolder.id): SHA-256 hex of
/// "<volumeUUID>:<folder fileID>", which survives renames and moves within a volume.
public enum FolderIdentity {
    public static func folderID(for url: URL) -> FolderID {
        let values = try? url.resourceValues(forKeys: [.volumeUUIDStringKey, .fileIdentifierKey])
        let seed: String
        if let volume = values?.volumeUUIDString, let fileID = values?.fileIdentifier {
            seed = "\(volume):\(fileID)"
        } else {
            seed = "path:\(url.standardizedFileURL.path)"
        }
        return SHA256.hash(data: Data(seed.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// One photo's cached header metadata (contracts/app-data.md#foldersfolderidjson).
public struct IndexedPhoto: Codable, Sendable, Equatable {
    public var fileID: UInt64
    public var fileSize: Int64
    public var modifiedAt: Date
    public var format: PhotoFormat
    public var captureDate: Date?
    /// Optional key (specs/003 contracts/folder-state-additions.md).
    public var captureUTCOffset: Int?
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var orientation: UInt32
    public var cameraModel: String?
    public var colorSpaceName: String?
    public var unreadable: Bool?

    public init(_ photo: Photo) {
        fileID = photo.fileID
        fileSize = photo.fileSize
        modifiedAt = photo.modifiedAt
        format = photo.format
        captureDate = photo.captureDate
        captureUTCOffset = photo.captureUTCOffset
        pixelWidth = photo.pixelWidth
        pixelHeight = photo.pixelHeight
        orientation = photo.orientation
        cameraModel = photo.cameraModel
        colorSpaceName = photo.colorSpaceName
        unreadable = photo.loadState == .unreadable ? true : nil
    }

    /// The index entry is reused only when size and modification date still match.
    public func matches(_ file: ScannedFile) -> Bool {
        fileSize == file.fileSize && abs(modifiedAt.timeIntervalSince(file.modifiedAt)) < 0.001
    }

    public func photo(named name: String) -> Photo {
        var photo = Photo(fileID: fileID, fileName: name, format: format, fileSize: fileSize, modifiedAt: modifiedAt,
                          captureDate: captureDate, pixelWidth: pixelWidth, pixelHeight: pixelHeight, orientation: orientation,
                          colorSpaceName: colorSpaceName, cameraModel: cameraModel,
                          loadState: unreadable == true ? .unreadable : .ready)
        photo.captureUTCOffset = captureUTCOffset
        return photo
    }
}

/// folders/<folderID>.json. Unknown top-level keys are preserved across load and save.
public struct FolderStateFile: VersionedFile, Equatable {
    public static let currentSchemaVersion = 1
    public static func makeDefault() -> FolderStateFile { FolderStateFile(folderID: "") }

    public var schemaVersion: Int = FolderStateFile.currentSchemaVersion
    public var folderID: FolderID
    /// New folders default to newest first (specs/003 data-model.md PhotoFolder.sortOrder).
    public var sortOrder: PhotoSortOrder = .captureDateDescending
    /// Still written for older builds; derived from `zoomLevel`.
    public var thumbnailSize: ThumbnailSize = .medium
    /// specs/003 data-model.md PhotoFolder.zoomLevel
    public var zoomLevel: ZoomLevel = .medium
    public var photos: [String: IndexedPhoto] = [:]
    public var assignments: [String: AssignmentRecord] = [:]
    public var extra: [String: JSONValue] = [:]

    public init(folderID: FolderID) { self.folderID = folderID }

    private static let knownKeys: Set<String> = ["schemaVersion", "folderID", "sortOrder", "thumbnailSize", "zoomLevel", "photos", "assignments"]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        schemaVersion = try c.decode(Int.self, forKey: AnyCodingKey("schemaVersion"))
        folderID = try c.decodeIfPresent(String.self, forKey: AnyCodingKey("folderID")) ?? ""
        // Saved sort orders are kept; only state without one defaults to newest first.
        sortOrder = (try? c.decodeIfPresent(PhotoSortOrder.self, forKey: AnyCodingKey("sortOrder"))) ?? .captureDateDescending
        thumbnailSize = (try? c.decodeIfPresent(ThumbnailSize.self, forKey: AnyCodingKey("thumbnailSize"))) ?? .medium
        // Migrates from feature 001's thumbnail size when absent.
        let savedZoom = try? c.decodeIfPresent(ZoomLevel.self, forKey: AnyCodingKey("zoomLevel"))
        zoomLevel = savedZoom ?? ZoomLevel(thumbnailSize)
        // Files from before the timeline (no zoomLevel key) stored "oldest first" only because it
        // was feature 001's default, so they move to the newest-first default. Orders saved by
        // this version (which always writes zoomLevel) are the user's choice and are kept.
        if savedZoom == nil, sortOrder == .captureDateAscending { sortOrder = .captureDateDescending }
        photos = try c.decodeIfPresent([String: IndexedPhoto].self, forKey: AnyCodingKey("photos")) ?? [:]
        assignments = try c.decodeIfPresent([String: AssignmentRecord].self, forKey: AnyCodingKey("assignments")) ?? [:]
        for key in c.allKeys where !Self.knownKeys.contains(key.stringValue) {
            extra[key.stringValue] = try c.decode(JSONValue.self, forKey: key)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyCodingKey.self)
        try c.encode(schemaVersion, forKey: AnyCodingKey("schemaVersion"))
        try c.encode(folderID, forKey: AnyCodingKey("folderID"))
        try c.encode(sortOrder, forKey: AnyCodingKey("sortOrder"))
        try c.encode(zoomLevel.thumbnailSize, forKey: AnyCodingKey("thumbnailSize"))
        try c.encode(zoomLevel, forKey: AnyCodingKey("zoomLevel"))
        try c.encode(photos, forKey: AnyCodingKey("photos"))
        try c.encode(assignments, forKey: AnyCodingKey("assignments"))
        for (key, value) in extra where !Self.knownKeys.contains(key) {
            try c.encode(value, forKey: AnyCodingKey(key))
        }
    }
}

/// Per-folder persisted state: the metadata index, view preferences and style assignments.
public final class FolderStateStore: @unchecked Sendable {
    public let folderID: FolderID
    private let dataStore: AppDataStore
    private let lock = NSLock()
    private var file: FolderStateFile

    public var relativePath: String { "folders/\(folderID).json" }

    public init(folderID: FolderID, dataStore: AppDataStore) {
        self.folderID = folderID
        self.dataStore = dataStore
        var loaded = dataStore.load(FolderStateFile.self, from: "folders/\(folderID).json").value
        loaded.folderID = folderID
        file = loaded
    }

    public var snapshot: FolderStateFile { lock.withLock { file } }

    // MARK: Metadata index

    public func indexedPhoto(named name: String) -> IndexedPhoto? { lock.withLock { file.photos[name] } }

    public var indexedPhotos: [String: IndexedPhoto] { lock.withLock { file.photos } }

    /// Replaces the index with the given photos (photos not listed are dropped).
    public func replaceIndex(with photos: [Photo]) {
        mutate { file in
            file.photos = Dictionary(uniqueKeysWithValues: photos.filter { $0.loadState != .pending }.map { ($0.fileName, IndexedPhoto($0)) })
        }
    }

    public func updateIndex(_ photos: [Photo]) {
        mutate { file in
            for photo in photos where photo.loadState != .pending { file.photos[photo.fileName] = IndexedPhoto(photo) }
        }
    }

    public func removeFromIndex(_ names: [String]) {
        mutate { file in names.forEach { file.photos.removeValue(forKey: $0) } }
    }

    // MARK: View preferences

    public var sortOrder: PhotoSortOrder { lock.withLock { file.sortOrder } }
    public var thumbnailSize: ThumbnailSize { lock.withLock { file.zoomLevel.thumbnailSize } }
    public var zoomLevel: ZoomLevel { lock.withLock { file.zoomLevel } }

    public func setSortOrder(_ order: PhotoSortOrder) { mutate { $0.sortOrder = order } }
    public func setThumbnailSize(_ size: ThumbnailSize) { setZoomLevel(ZoomLevel(size)) }
    public func setZoomLevel(_ level: ZoomLevel) {
        mutate { $0.zoomLevel = level; $0.thumbnailSize = level.thumbnailSize }
    }

    // MARK: Style assignments (data-model.md StyleAssignment)

    public func assignment(for photoID: PhotoID) -> StyleAssignment? {
        lock.withLock { file.assignments[photoID].map { Self.assignment($0, photoID) } }
    }

    public var allAssignments: [PhotoID: StyleAssignment] {
        lock.withLock {
            Dictionary(uniqueKeysWithValues: file.assignments.map { ($0.key, Self.assignment($0.value, $0.key)) })
        }
    }

    /// Applying replaces any existing assignment (at most one per photo).
    public func setAssignment(_ assignment: StyleAssignment) {
        mutate { $0.assignments[assignment.photoID] = AssignmentRecord(styleID: assignment.styleID, strength: assignment.strength, updatedAt: assignment.updatedAt) }
    }

    /// Sets or removes many assignments in one write.
    public func setAssignments(_ changes: [PhotoID: StyleAssignment?]) {
        mutate { file in
            for (photoID, assignment) in changes {
                if let assignment {
                    file.assignments[photoID] = AssignmentRecord(styleID: assignment.styleID, strength: assignment.strength, updatedAt: assignment.updatedAt)
                } else {
                    file.assignments.removeValue(forKey: photoID)
                }
            }
        }
    }

    public func removeAssignment(for photoID: PhotoID) {
        mutate { _ = $0.assignments.removeValue(forKey: photoID) }
    }

    /// Moves assignments (and index entries) to new names after renames.
    public func applyRenames(_ renames: [(from: String, to: String)]) {
        guard !renames.isEmpty else { return }
        mutate { file in
            for rename in renames {
                if let record = file.assignments.removeValue(forKey: rename.from) { file.assignments[rename.to] = record }
                if let entry = file.photos.removeValue(forKey: rename.from) { file.photos[rename.to] = entry }
            }
        }
    }

    /// Drops assignments for photos that no longer exist (after a successful scan).
    public func pruneAssignments(keeping names: Set<String>) {
        mutate { file in file.assignments = file.assignments.filter { names.contains($0.key) } }
    }

    // MARK: Saving

    public func flush() {
        let current = snapshot
        try? dataStore.save(current, to: relativePath)
    }

    private func mutate(_ body: (inout FolderStateFile) -> Void) {
        let updated: FolderStateFile = lock.withLock {
            body(&file)
            return file
        }
        dataStore.scheduleSave(updated, to: relativePath)
    }

    private static func assignment(_ record: AssignmentRecord, _ photoID: PhotoID) -> StyleAssignment {
        StyleAssignment(photoID: photoID, styleID: record.styleID, strength: record.strength, updatedAt: record.updatedAt)
    }
}
