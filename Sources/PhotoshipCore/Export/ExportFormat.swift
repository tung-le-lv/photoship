import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The file format of an export. Exports keep the source's own format so that styling never
/// costs quality: JPEG and HEIC are re-encoded at maximum quality, PNG and TIFF stay lossless.
public enum ExportFormat: String, Sendable, CaseIterable {
    case jpeg, heic, png, tiff

    /// The format matching a source file's actual type (read from its header, not its name).
    /// Unknown types export as TIFF, which is lossless.
    public static func matching(sourceType: String?) -> ExportFormat {
        guard let identifier = sourceType, let type = UTType(identifier) else { return .tiff }
        if type.conforms(to: .jpeg) { return .jpeg }
        if type.conforms(to: .heic) || type.conforms(to: .heif) { return .heic }
        if type.conforms(to: .png) { return .png }
        return .tiff
    }

    public var utType: UTType {
        switch self {
        case .jpeg: .jpeg
        case .heic: .heic
        case .png: .png
        case .tiff: .tiff
        }
    }

    public var fileExtension: String {
        switch self {
        case .jpeg: "jpg"
        case .heic: "heic"
        case .png: "png"
        case .tiff: "tiff"
        }
    }

    /// JPEG and HEIC compress lossily; they are always written at maximum quality.
    public var isLossy: Bool { self == .jpeg || self == .heic }

    /// JPEG holds 8 bits per channel; the others keep 16-bit (or 10-bit HEIC) depth.
    public var supportsDeepColor: Bool { self != .jpeg }
}
