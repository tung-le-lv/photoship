import CoreGraphics
import CoreImage
import Foundation
import Testing
@testable import PhotoshipCore

/// FR-006: haze (per-pixel, baked into the LUT) and glow (spatial, size-relative).
@Suite struct EffectsTests {
    private func catalog(_ definition: StyleDefinition) -> StyleRenderer {
        StyleRenderer(catalog: StyleCatalog(definitions: [definition]))
    }

    private func render(_ renderer: StyleRenderer, _ id: String, _ image: CGImage) throws -> CGImage {
        try #require(renderer.render(image, assignment: StyleAssignment(photoID: "x", styleID: id), colorSpace: RenderContext.sRGB))
    }

    /// Mean 8-bit luminance-ish value of a horizontal band of the gray ramp's smooth half.
    private func band(_ image: CGImage, x0: Double, x1: Double) -> Double {
        let px = ImageComparison.rgba8(image)
        var total = 0.0, count = 0.0
        for y in 0..<(px.height / 2) {
            for x in Int(Double(px.width) * x0)..<Int(Double(px.width) * x1) {
                let i = (y * px.width + x) * 4
                total += (Double(px.pixels[i]) + Double(px.pixels[i + 1]) + Double(px.pixels[i + 2])) / 3
                count += 1
            }
        }
        return total / count
    }

    @Test func hazeLiftsShadowsMoreThanHighlights() throws {
        let ramp = try StyleTestSupport.fixture("gray-ramp.png", maxPixelSize: 512)
        let renderer = catalog(StyleDefinition(id: "haze", name: "Haze", description: "Test.", sortIndex: 0,
                                               adjustments: ColorAdjustments(haze: Haze(amount: 0.5))))
        let out = try render(renderer, "haze", ramp)
        let shadowLift = band(out, x0: 0.05, x1: 0.15) - band(ramp, x0: 0.05, x1: 0.15)
        let highlightLift = band(out, x0: 0.85, x1: 0.95) - band(ramp, x0: 0.85, x1: 0.95)
        #expect(shadowLift > 30, "shadow lift \(shadowLift)")
        #expect(shadowLift > highlightLift + 20, "shadows \(shadowLift) vs highlights \(highlightLift)")
    }

    @Test func hazeWarmthShiftsColor() throws {
        func cast(_ warmth: Double) throws -> Double {
            let pipeline = ColorPipeline(StyleDefinition(id: "h", name: "H", description: "Test.", sortIndex: 0,
                                                         adjustments: ColorAdjustments(haze: Haze(amount: 0.6, warmth: warmth))))
            let out = pipeline.apply(SIMD3(0.2, 0.2, 0.2))
            return out.x - out.z
        }
        #expect(try cast(1) > 0.02)
        #expect(try cast(-1) < -0.02)
        #expect(abs(try cast(0)) < 0.02)
    }

    @Test func glowBrightensAroundHighlightsOnly() throws {
        // A dark square with one bright disc in the middle.
        let size = 512
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(gray: 0.15, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fillEllipse(in: CGRect(x: 236, y: 236, width: 40, height: 40))
        let input = ctx.makeImage()!
        let renderer = catalog(StyleDefinition(id: "glow", name: "Glow", description: "Test.", sortIndex: 0,
                                               effects: SpatialEffects(glow: Glow(amount: 0.8, radius: 0.5, threshold: 0.6))))
        let out = ImageComparison.rgba8(try render(renderer, "glow", input))
        let base = ImageComparison.rgba8(input)
        func value(_ p: [UInt8], _ x: Int, _ y: Int) -> Int { Int(p[(y * size + x) * 4]) }
        // Just outside the disc gets brighter; far corners stay put.
        #expect(value(out.pixels, 256, 290) > value(base.pixels, 256, 290) + 8)
        #expect(abs(value(out.pixels, 20, 20) - value(base.pixels, 20, 20)) <= 2)
    }

    @Test(arguments: StyleTestSupport.styleIDs.filter { StyleCatalog.bundled.style($0)?.definition.effects?.glow != nil })
    func glowIsResolutionIndependent(_ styleID: String) throws {
        let small = try StyleTestSupport.fixture("scene-landscape.jpg", maxPixelSize: 512)
        let large = try StyleTestSupport.fixture("scene-landscape.jpg", maxPixelSize: 1024)
        let baseline = ImageComparison.compare(small, large)
        let stats = ImageComparison.compare(try StyleTestSupport.render(small, styleID), try StyleTestSupport.render(large, styleID))
        #expect(stats.mean <= baseline.mean + 0.5, "\(styleID): \(stats) vs \(baseline)")
    }
}
