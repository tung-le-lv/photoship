import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

/// Fixture locations. Fixtures are read from the source tree so reference images can be updated.
enum Fixtures {
    static let root: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // Support
        .deletingLastPathComponent() // PhotoshipCoreTests
        .appendingPathComponent("Fixtures", isDirectory: true)

    static func url(_ relative: String) -> URL { root.appendingPathComponent(relative) }

    static func image(_ relative: String) throws -> CGImage {
        let url = url(relative)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw FixtureError.unreadable(relative)
        }
        return image
    }

    static let chartNames = ["color-chart.png", "gray-ramp.png", "skin-tones.png", "scene-landscape.jpg", "scene-portrait.jpg"]

    enum FixtureError: Error { case unreadable(String) }
}

/// A temporary directory removed when the value is deinitialised.
final class TempDir {
    let url: URL

    init(_ label: String = "test") {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("photoship-\(label)-\(UUID().uuidString)", isDirectory: true)
            .resolvingSymlinksInPath()
        try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        // Restore permissions changed by tests before removing.
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        try? FileManager.default.removeItem(at: url)
    }

    func file(_ name: String) -> URL { url.appendingPathComponent(name) }

    /// Copies a fixture folder's contents (including hidden files) into this directory.
    func copyFixtureFolder(_ relative: String) throws -> URL {
        let dest = url.appendingPathComponent((relative as NSString).lastPathComponent)
        try FileManager.default.copyItem(at: Fixtures.url(relative), to: dest)
        return dest
    }
}

/// 8-bit sRGB image comparison with the research R11 tolerance (mean <= 0.5, max <= 3).
enum ImageComparison {
    struct Stats: CustomStringConvertible {
        let mean: Double
        let max: Int
        var description: String { String(format: "mean %.3f, max %d", mean, max) }
        func within(mean meanLimit: Double = 0.5, max maxLimit: Int = 3) -> Bool { mean <= meanLimit && max <= maxLimit }
    }

    static let referencesRoot = Fixtures.url("references")
    static var updating: Bool { ProcessInfo.processInfo.environment["PHOTOSHIP_UPDATE_REFERENCES"] == "1" }

    /// Draws `image` into an 8-bit sRGB RGBA buffer, optionally resized (high-quality interpolation).
    static func rgba8(_ image: CGImage, width: Int? = nil, height: Int? = nil) -> (pixels: [UInt8], width: Int, height: Int) {
        let w = width ?? image.width, h = height ?? image.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        pixels.withUnsafeMutableBytes { buffer in
            let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return (pixels, w, h)
    }

    /// Compares RGB channels; `b` is resized to `a`'s size if needed.
    static func compare(_ a: CGImage, _ b: CGImage) -> Stats {
        let pa = rgba8(a)
        let pb = rgba8(b, width: pa.width, height: pa.height)
        var total = 0, maxDiff = 0, count = 0
        for i in stride(from: 0, to: pa.pixels.count, by: 4) {
            for c in 0..<3 {
                let d = abs(Int(pa.pixels[i + c]) - Int(pb.pixels[i + c]))
                total += d
                maxDiff = max(maxDiff, d)
                count += 1
            }
        }
        return Stats(mean: Double(total) / Double(max(count, 1)), max: maxDiff)
    }

    /// Resizes an image to the given size (used for downscaling comparisons).
    static func resized(_ image: CGImage, width: Int, height: Int) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }

    static func writePNG(_ image: CGImage, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw Fixtures.FixtureError.unreadable(url.path) }
    }

    /// Compares against `references/<name>.png`, or rewrites it when PHOTOSHIP_UPDATE_REFERENCES=1.
    static func expectMatchesReference(_ image: CGImage, _ name: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let url = referencesRoot.appendingPathComponent(name + ".png")
        if updating {
            try writePNG(image, to: url)
            return
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            Issue.record("Missing reference \(name).png. Run with PHOTOSHIP_UPDATE_REFERENCES=1.", sourceLocation: sourceLocation)
            return
        }
        let reference = try Fixtures.image("references/\(name).png")
        #expect(reference.width == image.width && reference.height == image.height,
                "size \(image.width)x\(image.height) vs reference \(reference.width)x\(reference.height)",
                sourceLocation: sourceLocation)
        let stats = compare(reference, image)
        #expect(stats.within(), "\(name): \(stats)", sourceLocation: sourceLocation)
    }
}
