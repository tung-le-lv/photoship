import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// On-disk JPEG thumbnail cache (contracts/app-data.md#thumbnail-cache, research R5).
public final class ThumbnailDiskCache: @unchecked Sendable {
    public let root: URL
    public let sizeLimit: Int64
    private let fm = FileManager.default

    public init(root: URL = AppDataStore.defaultCachesRoot().appendingPathComponent("thumbnails"),
                sizeLimit: Int64 = 2 * 1024 * 1024 * 1024) {
        self.root = root
        self.sizeLimit = sizeLimit
    }

    /// SHA-256 of "<absolute path>|<fileSize>|<modifiedAt epoch ms>|<maxPixelSize>".
    public static func key(path: String, fileSize: Int64, modifiedAt: Date, maxPixelSize: Int) -> String {
        let millis = Int64((modifiedAt.timeIntervalSince1970 * 1000).rounded())
        let digest = SHA256.hash(data: Data("\(path)|\(fileSize)|\(millis)|\(maxPixelSize)".utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public func fileURL(forKey key: String) -> URL {
        root.appendingPathComponent(String(key.prefix(2)), isDirectory: true)
            .appendingPathComponent(key + ".jpg", isDirectory: false)
    }

    /// Returns the cached image and marks it as recently used.
    public func image(forKey key: String) -> CGImage? {
        let url = fileURL(forKey: key)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else {
            return nil
        }
        try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        return image
    }

    public func store(_ image: CGImage, forKey key: String) {
        let url = fileURL(forKey: key)
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let temp = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).tmp")
            guard let dest = CGImageDestinationCreateWithURL(temp as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return }
            CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
            guard CGImageDestinationFinalize(dest) else { try? fm.removeItem(at: temp); return }
            _ = try? fm.replaceItemAt(url, withItemAt: temp)
            if fm.fileExists(atPath: temp.path) { try? fm.removeItem(at: temp) }
        } catch {
            Log.imaging.error("thumbnail cache write failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Total bytes currently cached.
    public func totalSize() -> Int64 {
        entries().reduce(0) { $0 + $1.size }
    }

    /// Deletes least recently used files until the cache is within `sizeLimit`.
    public func enforceLimit() {
        var files = entries()
        var total = files.reduce(0) { $0 + $1.size }
        guard total > sizeLimit else { return }
        files.sort { $0.used < $1.used }
        for file in files where total > sizeLimit {
            if (try? fm.removeItem(at: file.url)) != nil { total -= file.size }
        }
    }

    public func removeAll() {
        try? fm.removeItem(at: root)
    }

    private func entries() -> [(url: URL, size: Int64, used: Date)] {
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]) else {
            return []
        }
        var result: [(URL, Int64, Date)] = []
        for case let url as URL in enumerator where url.pathExtension == "jpg" {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            result.append((url, Int64(values?.fileSize ?? 0), values?.contentModificationDate ?? .distantPast))
        }
        return result
    }
}
