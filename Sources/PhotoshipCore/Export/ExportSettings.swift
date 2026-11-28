import Foundation

/// The user's export choices, persisted as the defaults for next time
/// (data-model.md ExportSettings, AppSettings.exportDefaults).
///
/// There is deliberately no quality setting: exports always keep full resolution, the source's
/// format, color space and bit depth, and lossy formats are written at maximum quality
/// (ExportFormat). Files saved by older builds may still contain `jpegQuality`; it is ignored.
public struct ExportSettings: Codable, Sendable, Equatable {
    /// ImageIO lossy compression quality for JPEG and HEIC exports: always the maximum.
    public static let compressionQuality = 1.0

    /// Security-scoped bookmark of the destination folder (data-model.md ExportSettings.destination).
    public var destinationBookmark: Data?
    /// Remove the GPS dictionary from exports (data-model.md ExportSettings.removeLocation).
    public var removeLocation: Bool

    public init(destinationBookmark: Data? = nil, removeLocation: Bool = false) {
        self.destinationBookmark = destinationBookmark
        self.removeLocation = removeLocation
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        destinationBookmark = try c.decodeIfPresent(Data.self, forKey: .destinationBookmark)
        removeLocation = try c.decodeIfPresent(Bool.self, forKey: .removeLocation) ?? false
    }
}
