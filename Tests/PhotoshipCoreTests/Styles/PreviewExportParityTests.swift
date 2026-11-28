import CoreGraphics
import Foundation
import Testing
@testable import PhotoshipCore

/// SC-008: the preview path and the full export path produce the same look.
@Suite struct PreviewExportParityTests {
    static let previewSize = 512

    /// Preview path: downsample the source, then style (what the viewer does).
    static func previewRender(_ fixture: String, _ styleID: String, strength: Int = 100) throws -> CGImage {
        let preview = try ImageLoader.downsampled(url: Fixtures.url(fixture), maxPixelSize: previewSize)
        return try StyleTestSupport.render(preview, styleID, strength: strength)
    }

    /// Export path: full resolution through ExportService, read back and downscaled to preview size.
    static func exportRender(_ fixture: String, _ styleID: String, strength: Int = 100) throws -> CGImage {
        let dir = TempDir("parity")
        let url = try ExportService.exportOne(
            source: Fixtures.url(fixture), assignment: StyleAssignment(photoID: "x", styleID: styleID, strength: strength),
            settings: ExportSettings(jpegQuality: 100), destination: dir.url, renderer: StyleTestSupport.renderer)
        return try ImageLoader.downsampled(url: url, maxPixelSize: previewSize)
    }

    /// The difference between the two paths for the unstyled image (resampling order and JPEG).
    static func baseline(_ fixture: String) throws -> ImageComparison.Stats {
        let preview = try ImageLoader.downsampled(url: Fixtures.url(fixture), maxPixelSize: previewSize)
        let dir = TempDir("parity")
        let full = try ImageLoader.fullResolution(url: Fixtures.url(fixture))
        let url = dir.file("plain.png")
        try ImageComparison.writePNG(full, to: url)
        return ImageComparison.compare(preview, try ImageLoader.downsampled(url: url, maxPixelSize: previewSize))
    }

    @Test(arguments: StyleTestSupport.styleIDs)
    func exportMatchesPreview(_ styleID: String) throws {
        let fixture = "charts/scene-landscape.jpg"
        let preview = try Self.previewRender(fixture, styleID)
        let exported = try Self.exportRender(fixture, styleID)
        let stats = ImageComparison.compare(preview, exported)
        let base = try Self.baseline(fixture)
        // The style itself must add no more than the R11 tolerance on top of resampling noise.
        #expect(stats.mean <= base.mean + 0.5, "\(styleID): \(stats), unstyled baseline \(base)")
    }
}
