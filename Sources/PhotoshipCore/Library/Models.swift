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
        case .captureDateAscending: "Date (Oldest First)"
        case .captureDateDescending: "Date (Newest First)"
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

/// Timeline zoom level (specs/003-timeline-gallery/data-model.md ZoomLevel), from the largest
/// thumbnails grouped by day down to the smallest grouped by year. Declaration order is the zoom
/// order: pinching or ⌘− moves one case down, ⌘= one case up.
public enum ZoomLevel: String, Codable, Sendable, CaseIterable {
    case large, medium, small, week, month, year

    public enum Grouping: String, Sendable, CaseIterable { case day, week, month, year }

    /// Target row height in points.
    public var rowHeight: Double {
        switch self {
        case .large: 280
        case .medium: 180
        case .small: 110
        case .week: 84
        case .month: 64
        case .year: 44
        }
    }

    /// Gap between thumbnails in points.
    public var gap: Double {
        switch self {
        case .large: 4
        case .medium: 3
        case .small, .week: 2
        case .month, .year: 1
        }
    }

    public var grouping: Grouping {
        switch self {
        case .large, .medium, .small: .day
        case .week: .week
        case .month: .month
        case .year: .year
        }
    }

    /// The level that groups by `grouping`; day grouping keeps `daySize` (a day level).
    public static func level(for grouping: Grouping, daySize: ZoomLevel = .medium) -> ZoomLevel {
        switch grouping {
        case .day: daySize.grouping == .day ? daySize : .medium
        case .week: .week
        case .month: .month
        case .year: .year
        }
    }

    public var displayName: String { rawValue.capitalized }

    /// One level larger (zoom in), or nil at Large.
    public var zoomedIn: ZoomLevel? {
        let all = Self.allCases, index = all.firstIndex(of: self)!
        return index > 0 ? all[index - 1] : nil
    }

    /// One level smaller (zoom out), or nil at Year.
    public var zoomedOut: ZoomLevel? {
        let all = Self.allCases, index = all.firstIndex(of: self)!
        return index + 1 < all.count ? all[index + 1] : nil
    }

    /// Feature 001's thumbnail sizes map onto the day levels.
    public init(_ size: ThumbnailSize) {
        switch size {
        case .large: self = .large
        case .medium: self = .medium
        case .small: self = .small
        }
    }

    /// The closest feature 001 size (written for older builds).
    public var thumbnailSize: ThumbnailSize {
        switch self {
        case .large: .large
        case .medium: .medium
        case .small, .week, .month, .year: .small
        }
    }
}

/// data-model.md PhotoFolder.availability
public enum FolderAvailability: String, Codable, Sendable {
    case scanning, available, accessDenied, missing
}

/// data-model.md Photo.format
public enum PhotoFormat: String, Codable, Sendable, CaseIterable {
    /// `raw`: camera RAW (Fujifilm RAF, DNG, CR3, NEF, ARW, …), shown on its own only when the
    /// shot has no JPEG/HEIC; otherwise it's a companion of that file (Photo.companions).
    case jpeg, png, heic, tiff, raw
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
    /// UTC offset (seconds) the photo was taken in, from EXIF OffsetTime(Original)
    /// (specs/003-timeline-gallery/data-model.md Photo.captureUTCOffset).
    public var captureUTCOffset: Int?
    public var pixelWidth: Int
    public var pixelHeight: Int
    /// Raw EXIF orientation value (1...8).
    public var orientation: UInt32
    public var colorSpaceName: String?
    public var cameraModel: String?
    public var loadState: PhotoLoadState
    /// Other files of the same shot, e.g. "DSCF0001.RAF" for "DSCF0001.JPG". They move to the
    /// Trash together with the photo. Derived from each scan, not stored in the index.
    public var companions: [String] = []

    /// True when the shot has a RAW file (on its own or alongside a JPEG/HEIC).
    public var hasRAW: Bool { format == .raw || !companions.isEmpty }

    /// data-model.md Photo.sortDate: capture date, falling back to modification date.
    public var sortDate: Date { captureDate ?? modifiedAt }

    /// The time zone the photo's day is judged in: its capture offset, else the Mac's.
    public func localTimeZone(default fallback: TimeZone = .current) -> TimeZone {
        (captureDate != nil ? captureUTCOffset.flatMap { TimeZone(secondsFromGMT: $0) } : nil) ?? fallback
    }

    /// Calendar day of `sortDate` in the photo's local time zone (data-model.md Photo rule).
    public func localDay(default fallback: TimeZone = .current) -> DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = localTimeZone(default: fallback)
        return calendar.dateComponents([.year, .month, .day], from: sortDate)
    }

    /// Calendar month of `sortDate` in the photo's local time zone.
    public func localMonth(default fallback: TimeZone = .current) -> DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = localTimeZone(default: fallback)
        return calendar.dateComponents([.year, .month], from: sortDate)
    }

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
    /// data-model.md PhotoFolder.zoomLevel
    public var zoomLevel: ZoomLevel
    public var photos: [Photo]
    public var availability: FolderAvailability
    public var lastOpenedAt: Date

    public init(
        id: FolderID, url: URL, sortOrder: PhotoSortOrder = .captureDateDescending,
        thumbnailSize: ThumbnailSize = .medium, zoomLevel: ZoomLevel = .medium, photos: [Photo] = [],
        availability: FolderAvailability = .scanning, lastOpenedAt: Date = Date()
    ) {
        self.id = id
        self.url = url
        self.displayName = url.lastPathComponent
        self.sortOrder = sortOrder
        self.thumbnailSize = thumbnailSize
        self.zoomLevel = zoomLevel
        self.photos = photos
        self.availability = availability
        self.lastOpenedAt = lastOpenedAt
    }
}
