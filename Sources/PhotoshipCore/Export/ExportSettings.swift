import Foundation

/// The user's export choices, persisted as the defaults for next time
/// (data-model.md ExportSettings, AppSettings.exportDefaults).
public struct ExportSettings: Codable, Sendable, Equatable {
    public static let qualityRange = 50...100
    public static let defaultQuality = 90

    /// Security-scoped bookmark of the destination folder (data-model.md ExportSettings.destination).
    public var destinationBookmark: Data?
    /// 50...100 (data-model.md ExportSettings.jpegQuality).
    public var jpegQuality: Int {
        didSet { jpegQuality = Self.clampQuality(jpegQuality) }
    }
    /// Remove the GPS dictionary from exports (data-model.md ExportSettings.removeLocation).
    public var removeLocation: Bool

    public init(destinationBookmark: Data? = nil, jpegQuality: Int = ExportSettings.defaultQuality, removeLocation: Bool = false) {
        self.destinationBookmark = destinationBookmark
        self.jpegQuality = Self.clampQuality(jpegQuality)
        self.removeLocation = removeLocation
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        destinationBookmark = try c.decodeIfPresent(Data.self, forKey: .destinationBookmark)
        jpegQuality = Self.clampQuality(try c.decodeIfPresent(Int.self, forKey: .jpegQuality) ?? Self.defaultQuality)
        removeLocation = try c.decodeIfPresent(Bool.self, forKey: .removeLocation) ?? false
    }

    static func clampQuality(_ value: Int) -> Int {
        min(max(value, qualityRange.lowerBound), qualityRange.upperBound)
    }

    /// ImageIO lossy compression quality (0...1).
    public var compressionQuality: Double { Double(jpegQuality) / 100 }
}
