import Foundation
import ImageIO

/// Builds the CGImageDestination properties for an export (contracts/export-output.md#metadata).
public enum ExportMetadata {
    public static func properties(source: [CFString: Any], width: Int, height: Int, settings: ExportSettings) -> [CFString: Any] {
        var out: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: settings.compressionQuality,
            kCGImageDestinationEmbedThumbnail: true,
            // Pixels are already rotated upright.
            kCGImagePropertyOrientation: 1,
        ]
        var exif = source[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        exif.removeValue(forKey: kCGImagePropertyExifMakerNote)
        exif[kCGImagePropertyExifPixelXDimension] = width
        exif[kCGImagePropertyExifPixelYDimension] = height
        out[kCGImagePropertyExifDictionary] = exif

        var tiff = source[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        tiff[kCGImagePropertyTIFFOrientation] = 1
        tiff[kCGImagePropertyTIFFSoftware] = "Photoship \(Photoship.version)"
        out[kCGImagePropertyTIFFDictionary] = tiff

        // ImageIO reports lens details (LensModel, LensInfo, serial numbers) in {ExifAux}.
        if let aux = source[kCGImagePropertyExifAuxDictionary] {
            out[kCGImagePropertyExifAuxDictionary] = aux
        }
        if let iptc = source[kCGImagePropertyIPTCDictionary] {
            out[kCGImagePropertyIPTCDictionary] = iptc
        }
        if !settings.removeLocation, let gps = source[kCGImagePropertyGPSDictionary] {
            out[kCGImagePropertyGPSDictionary] = gps
        }
        // Maker dictionaries ({MakerApple}, {MakerCanon}, ...) are deliberately not copied: they
        // describe the unstyled image.
        return out
    }
}
