import Foundation
import ImageIO

// Core value types. Field meanings and constraints are defined in
// specs/001-photo-style-viewer/data-model.md.

/// SHA-256 hex of "<volumeUUID>:<folder fileID>" (data-model.md PhotoFolder.id).
public typealias FolderID = String
/// The file name, unique within its folder (data-model.md Photo.id).
public typealias PhotoID = String
/// Lowercase kebab-case style identifier (data-model.md Style.id). "original" is reserved.
public typealias StyleID = String

/// data-model.md PhotoFolder.sortOrder
public enum PhotoSortOrder: String, Codable, Sendable, CaseIterable {
    case captureDateAscending
    case captureDateDescending
    case fileName

    public var displayName: String {
        switch self {
        case .captureDateAscending: "Capture Date (Oldest First)"
        case .captureDateDescending: "Capture Date (Newest First)"
        case .fileName: "File Name"
        }
    }
}

/// data-model.md PhotoFolder.thumbnailSize
public enum ThumbnailSize: String, Codable, Sendable, CaseIterable {
    case small, medium, large

    /// Tile edge in points.
    public var points: Double {
        switch self {
        case .small: 128
        case .medium: 192
        case .large: 256
        }
    }

    public var displayName: String { rawValue.capitalized }
}

/// data-model.md PhotoFolder.availability
public enum FolderAvailability: String, Codable, Sendable {
    case scanning, available, accessDenied, missing
}

/// data-model.md Photo.format
public enum PhotoFormat: String, Codable, Sendable, CaseIterable {
    case jpeg, png, heic, tiff
}

/// data-model.md Photo.loadState
public enum PhotoLoadState: String, Codable, Sendable {
    case pending, ready, thumbnailReady, unreadable
}

/// One supported image file directly inside a folder (data-model.md Photo).
public struct Photo: Sendable, Hashable, Identifiable {
    public var id: PhotoID { fileName }
    public var fileID: UInt64
    public var fileName: String
    public var format: PhotoFormat
    public var fileSize: Int64
    public var modifiedAt: Date
    public var captureDate: Date?
    public var pixelWidth: Int
    public var pixelHeight: Int
    /// Raw EXIF orientation value (1...8).
    public var orientation: UInt32
    public var colorSpaceName: String?
    public var cameraModel: String?
    public var loadState: PhotoLoadState

    /// data-model.md Photo.sortDate: capture date, falling back to modification date.
    public var sortDate: Date { captureDate ?? modifiedAt }

    public init(
        fileID: UInt64, fileName: String, format: PhotoFormat, fileSize: Int64, modifiedAt: Date,
        captureDate: Date? = nil, pixelWidth: Int = 0, pixelHeight: Int = 0, orientation: UInt32 = 1,
        colorSpaceName: String? = nil, cameraModel: String? = nil, loadState: PhotoLoadState = .pending
    ) {
        self.fileID = fileID
        self.fileName = fileName
        self.format = format
        self.fileSize = fileSize
        self.modifiedAt = modifiedAt
        self.captureDate = captureDate
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.orientation = orientation
        self.colorSpaceName = colorSpaceName
        self.cameraModel = cameraModel
        self.loadState = loadState
    }

    public func url(in folder: URL) -> URL {
        folder.appendingPathComponent(fileName, isDirectory: false)
    }
}

/// A folder the user has opened (data-model.md PhotoFolder).
public struct PhotoFolder: Sendable {
    public var id: FolderID
    public var url: URL
    public var displayName: String
    public var sortOrder: PhotoSortOrder
    public var thumbnailSize: ThumbnailSize
    public var photos: [Photo]
    public var availability: FolderAvailability
    public var lastOpenedAt: Date

    public init(
        id: FolderID, url: URL, sortOrder: PhotoSortOrder = .captureDateAscending,
        thumbnailSize: ThumbnailSize = .medium, photos: [Photo] = [],
        availability: FolderAvailability = .scanning, lastOpenedAt: Date = Date()
    ) {
        self.id = id
        self.url = url
        self.displayName = url.lastPathComponent
        self.sortOrder = sortOrder
        self.thumbnailSize = thumbnailSize
        self.photos = photos
        self.availability = availability
        self.lastOpenedAt = lastOpenedAt
    }
}
