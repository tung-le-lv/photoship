import CoreGraphics
import CoreImage
import Foundation
import Testing
@testable import PhotoshipCore

/// Shared helpers for style rendering tests.
enum StyleTestSupport {
    /// A catalog whose LUT cache holds every style, so tests don't rebuild evicted LUTs
    /// (building is slow in debug builds). The app keeps the 16-LUT limit.
    static let catalog = StyleCatalog(directory: StyleCatalog.bundledDirectory!, lutCache: LUTCache(capacity: 128))
    static let renderer = StyleRenderer(catalog: catalog)
    /// Every bundled style, so new styles are covered automatically.
    static let styleIDs = StyleCatalog.bundled.styles.map(\.id)
    /// References are stored at 256 px on the long edge to keep the repository small.
    static let referenceSize = 256

    static func fixture(_ name: String, maxPixelSize: Int) throws -> CGImage {
        try ImageLoader.downsampled(url: Fixtures.url("charts/\(name)"), maxPixelSize: maxPixelSize)
    }

    static func assignment(_ styleID: StyleID, strength: Int = 100) -> StyleAssignment {
        StyleAssignment(photoID: "fixture", styleID: styleID, strength: strength, updatedAt: Date(timeIntervalSince1970: 0))
    }

    static func render(_ image: CGImage, _ styleID: StyleID, strength: Int = 100) throws -> CGImage {
        try #require(renderer.render(image, assignment: assignment(styleID, strength: strength), colorSpace: RenderContext.sRGB))
    }
}

@Suite struct StyleRendererTests {
    @Test(arguments: StyleTestSupport.styleIDs, Fixtures.chartNames)
    func matchesReferenceImage(_ styleID: String, _ fixture: String) throws {
        let input = try StyleTestSupport.fixture(fixture, maxPixelSize: StyleTestSupport.referenceSize)
        let output = try StyleTestSupport.render(input, styleID)
        let name = (fixture as NSString).deletingPathExtension
        try ImageComparison.expectMatchesReference(output, "\(styleID)/\(name)")
    }

    @Test(arguments: StyleTestSupport.styleIDs)
    func renderingIsDeterministic(_ styleID: String) throws {
        let input = try StyleTestSupport.fixture("scene-landscape.jpg", maxPixelSize: 512)
        let a = try StyleTestSupport.render(input, styleID)
        let b = try StyleTestSupport.render(input, styleID)
        let stats = ImageComparison.compare(a, b)
        #expect(stats.max == 0, "\(styleID): \(stats)")
    }

    @Test(arguments: StyleTestSupport.styleIDs)
    func strengthZeroIsPixelIdenticalToInput(_ styleID: String) throws {
        let input = try StyleTestSupport.fixture("color-chart.png", maxPixelSize: 512)
        let output = try StyleTestSupport.render(input, styleID, strength: 0)
        #expect(ImageComparison.compare(input, output).max == 0)
        // The CIImage path returns the input itself.
        let ci = CIImage(cgImage: input)
        #expect(StyleTestSupport.renderer.render(ci, assignment: StyleTestSupport.assignment(styleID, strength: 0)) === ci)
    }

    @Test func everyStyleChangesTheImage() throws {
        let input = try StyleTestSupport.fixture("scene-landscape.jpg", maxPixelSize: 256)
        for styleID in StyleTestSupport.styleIDs {
            let stats = ImageComparison.compare(input, try StyleTestSupport.render(input, styleID))
            #expect(stats.mean > 2, "\(styleID) barely changes the image: \(stats)")
        }
    }

    @Test func unknownStyleRendersAsOriginal() throws {
        let input = try StyleTestSupport.fixture("gray-ramp.png", maxPixelSize: 256)
        let output = try StyleTestSupport.render(input, "no-such-style")
        #expect(ImageComparison.compare(input, output).max == 0)
    }

    /// Grain and vignette scale with the image, so a 2x render downscaled matches a 1x render.
    @Test(arguments: StyleTestSupport.styleIDs)
    func effectsAreResolutionIndependent(_ styleID: String) throws {
        let small = try StyleTestSupport.fixture("scene-landscape.jpg", maxPixelSize: 512)
        let large = try StyleTestSupport.fixture("scene-landscape.jpg", maxPixelSize: 1024)
        let renderedSmall = try StyleTestSupport.render(small, styleID)
        let renderedLarge = try StyleTestSupport.render(large, styleID)
        // Compare against the unstyled downscale difference, so only the style's contribution counts.
        let baseline = ImageComparison.compare(small, large)
        let stats = ImageComparison.compare(renderedSmall, renderedLarge)
        #expect(stats.mean <= baseline.mean + 0.5, "\(styleID): styled \(stats) vs unstyled \(baseline)")
    }
}
