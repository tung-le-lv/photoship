import CoreGraphics
import Foundation
import Testing
@testable import PhotoshipCore

@Suite struct ImageLoaderTests {
    @Test func orientationSixDecodesUprightWithSwappedDimensions() throws {
        let url = Fixtures.url("metadata/orientation-6.jpg")
        let image = try ImageLoader.fullResolution(url: url)
        #expect(image.width == 200)
        #expect(image.height == 300)
        // Stored pixels: red top half, blue bottom. Orientation 6 rotates 90° clockwise,
        // so the red half ends up on the right.
        let px = ImageComparison.rgba8(image)
        func pixel(_ x: Int, _ y: Int) -> (Int, Int, Int) {
            let i = (y * px.width + x) * 4
            return (Int(px.pixels[i]), Int(px.pixels[i + 1]), Int(px.pixels[i + 2]))
        }
        let right = pixel(180, 150), left = pixel(20, 150)
        #expect(right.0 > 200 && right.2 < 60, "right side should be red, got \(right)")
        #expect(left.2 > 200 && left.0 < 60, "left side should be blue, got \(left)")
    }

    @Test func downsampledRespectsMaxPixelSize() throws {
        let image = try ImageLoader.downsampled(url: Fixtures.url("charts/scene-landscape.jpg"), maxPixelSize: 256)
        #expect(max(image.width, image.height) <= 256)
        #expect(max(image.width, image.height) >= 250)
    }

    @Test(arguments: ["formats/sample.jpg", "formats/sample.png", "formats/sample.heic", "formats/sample.tiff"])
    func decodesEverySupportedFormat(_ path: String) throws {
        let image = try ImageLoader.downsampled(url: Fixtures.url(path), maxPixelSize: 200)
        #expect(image.width == 200)
    }

    @Test func displayP3ColorSpaceIsKept() throws {
        let image = try ImageLoader.downsampled(url: Fixtures.url("formats/display-p3.jpg"), maxPixelSize: 100)
        let name = image.colorSpace?.name as String?
        #expect(name == (CGColorSpace.displayP3 as String))
    }

    @Test func corruptFileThrowsUnreadable() {
        #expect(throws: ImageLoaderError.unreadable) {
            try ImageLoader.downsampled(url: Fixtures.url("folder-sample/broken.jpg"), maxPixelSize: 100)
        }
    }

    @Test func missingFileThrowsMissing() {
        #expect(throws: ImageLoaderError.missing) {
            try ImageLoader.fullResolution(url: Fixtures.url("does-not-exist.jpg"))
        }
    }
}
