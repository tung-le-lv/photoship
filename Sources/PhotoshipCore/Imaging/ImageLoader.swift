import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ImageLoaderError: Error, Equatable, Sendable {
    case missing
    case unreadable
}

/// All decoding goes through ImageIO (research R4). Sources are opened read-only (Constitution II).
public enum ImageLoader {
    /// Decodes a downsampled image whose longest edge is at most `maxPixelSize`, with the
    /// orientation applied and the embedded color profile kept.
    ///
    /// - Small sizes (≤ 256 px) prefer an embedded thumbnail when it is large enough.
    /// - A request just above a power-of-two reduction of the source (within 5%) is snapped down
    ///   to it, so JPEG can decode at reduced scale instead of decoding full size and resampling
    ///   (e.g. a 3024 px preview of a 6000 px photo becomes 3000 px: ~40 ms instead of ~200 ms).
    public static func downsampled(url: URL, maxPixelSize: Int) throws -> CGImage {
        let source = try makeSource(url)
        let edge = try longestEdge(source)
        let target = snappedSize(longestEdge: edge, requested: max(1, maxPixelSize))
        var options: [CFString: Any] = [
            kCGImageSourceThumbnailMaxPixelSize: target,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        // Camera RAW: use the full-size JPEG preview the camera embeds (instant) rather than
        // developing the RAW (about a second per photo), unless it's much smaller than asked for.
        if isRAW(source) {
            options[kCGImageSourceCreateThumbnailFromImageIfAbsent] = true
            if let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
               max(image.width, image.height) >= min(target, edge, 1600) {
                return image
            }
            options.removeValue(forKey: kCGImageSourceCreateThumbnailFromImageIfAbsent)
        }
        if target <= 256 {
            options[kCGImageSourceCreateThumbnailFromImageIfAbsent] = true
            if let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
               max(image.width, image.height) >= min(target, edge) {
                return image
            }
        }
        options[kCGImageSourceCreateThumbnailFromImageAlways] = true
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ImageLoaderError.unreadable
        }
        return image
    }

    /// Snaps `requested` down to `longestEdge / 2^k` when that is within 5% below it.
    static func snappedSize(longestEdge: Int, requested: Int) -> Int {
        guard requested < longestEdge else { return requested }
        for divisor in [2, 4, 8] {
            let reduced = longestEdge / divisor
            if reduced < requested, Double(reduced) >= Double(requested) * 0.95 { return reduced }
        }
        return requested
    }

    /// Decodes the full-resolution image with orientation applied.
    public static func fullResolution(url: URL) throws -> CGImage {
        let source = try makeSource(url)
        let edge = try longestEdge(source)
        let options: [CFString: Any] = [
            kCGImageSourceThumbnailMaxPixelSize: edge,
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ImageLoaderError.unreadable
        }
        return image
    }

    /// The file's actual type (e.g. "public.heic"), from its header rather than its name.
    public static func typeIdentifier(url: URL) -> String? {
        guard let source = try? makeSource(url) else { return nil }
        return CGImageSourceGetType(source) as String?
    }

    /// Header-only properties (no pixel decode).
    public static func properties(url: URL) throws -> [CFString: Any] {
        let source = try makeSource(url)
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any] else {
            throw ImageLoaderError.unreadable
        }
        return props
    }

    public static func loadDownsampled(url: URL, maxPixelSize: Int) async throws -> CGImage {
        try await Task.detached(priority: .userInitiated) {
            try downsampled(url: url, maxPixelSize: maxPixelSize)
        }.value
    }

    public static func loadFullResolution(url: URL) async throws -> CGImage {
        try await Task.detached(priority: .userInitiated) {
            try fullResolution(url: url)
        }.value
    }

    // MARK: Private

    static func makeSource(_ url: URL) throws -> CGImageSource {
        guard FileManager.default.fileExists(atPath: url.path) else { throw ImageLoaderError.missing }
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
              CGImageSourceGetType(source) != nil,
              CGImageSourceGetCount(source) > 0 else {
            throw ImageLoaderError.unreadable
        }
        return source
    }

    static func isRAW(_ source: CGImageSource) -> Bool {
        guard let identifier = CGImageSourceGetType(source) as String?, let type = UTType(identifier) else { return false }
        return type.conforms(to: .rawImage)
    }

    private static func longestEdge(_ source: CGImageSource) throws -> Int {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else {
            throw ImageLoaderError.unreadable
        }
        return max(w, h)
    }
}
