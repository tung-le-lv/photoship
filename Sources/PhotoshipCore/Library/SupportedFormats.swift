import Foundation
import UniformTypeIdentifiers

/// Which files count as photos (FR-002, data-model.md Photo.format validation).
public enum SupportedFormats {
    /// Human-readable list for the empty state.
    public static let displayList = "JPEG, PNG, HEIC/HEIF, TIFF and camera RAW"

    /// Returns the photo format for a file, or nil if it is not a supported photo.
    /// Decided by UTType conformance, not by extension alone; hidden files are rejected.
    public static func format(fileName: String, contentType: UTType?) -> PhotoFormat? {
        guard !fileName.hasPrefix(".") else { return nil }
        guard let type = contentType ?? UTType(filenameExtension: (fileName as NSString).pathExtension) else {
            return nil
        }
        if type.conforms(to: .jpeg) { return .jpeg }
        if type.conforms(to: .png) { return .png }
        if type.conforms(to: .heic) || type.conforms(to: .heif) { return .heic }
        // RAW before TIFF: several RAW types (DNG, NEF, …) also conform to TIFF.
        if type.conforms(to: .rawImage) { return .raw }
        if type.conforms(to: .tiff) { return .tiff }
        return nil
    }
}
