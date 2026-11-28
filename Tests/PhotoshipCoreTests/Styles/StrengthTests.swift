import CoreGraphics
import Foundation
import Testing
@testable import PhotoshipCore

/// FR-016: strength mixes linearly between the original and the full style.
@Suite struct StrengthTests {
    private func linear(_ v: UInt8) -> Double {
        let c = Double(v) / 255
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    private func gamma(_ v: Double) -> Double {
        (v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055) * 255
    }

    @Test(arguments: ["vivid", "sepia", "cool-matte"])
    func halfStrengthIsTheMidpointInLinearLight(_ styleID: String) throws {
        let input = try StyleTestSupport.fixture("color-chart.png", maxPixelSize: 256)
        let none = ImageComparison.rgba8(try StyleTestSupport.render(input, styleID, strength: 0)).pixels
        let full = ImageComparison.rgba8(try StyleTestSupport.render(input, styleID, strength: 100)).pixels
        let half = ImageComparison.rgba8(try StyleTestSupport.render(input, styleID, strength: 50)).pixels
        var worst = 0.0, total = 0.0, count = 0.0
        for i in stride(from: 0, to: half.count, by: 4) {
            // Pixels the full style pushes outside sRGB are clipped at 0/255 in the 8-bit output,
            // so their midpoint isn't observable there; compare only unclipped pixels.
            if (0..<3).contains(where: { full[i + $0] == 0 || full[i + $0] == 255 }) { continue }
            for c in 0..<3 {
                let expected = gamma((linear(none[i + c]) + linear(full[i + c])) / 2)
                let diff = abs(expected - Double(half[i + c]))
                worst = max(worst, diff)
                total += diff
                count += 1
            }
        }
        #expect(count > 1000, "too few unclipped pixels")
        #expect(total / count <= 0.75, "\(styleID): mean \(total / count)")
        #expect(worst <= 3, "\(styleID): max \(worst)")
    }

    @Test(arguments: StyleTestSupport.styleIDs)
    func effectGrowsMonotonicallyWithStrength(_ styleID: String) throws {
        let input = try StyleTestSupport.fixture("gray-ramp.png", maxPixelSize: 256)
        let distances = try [0, 25, 50, 75, 100].map { strength in
            ImageComparison.compare(input, try StyleTestSupport.render(input, styleID, strength: strength)).mean
        }
        #expect(distances[0] == 0)
        for i in 1..<distances.count {
            #expect(distances[i] >= distances[i - 1] - 0.05, "\(styleID): \(distances)")
        }
        #expect(distances[4] > distances[1])
    }

    @Test func exportAtStrengthFortyMatchesPreview() throws {
        let fixture = "charts/scene-landscape.jpg"
        let preview = try PreviewExportParityTests.previewRender(fixture, "vivid", strength: 40)
        let exported = try PreviewExportParityTests.exportRender(fixture, "vivid", strength: 40)
        let base = try PreviewExportParityTests.baseline(fixture)
        let stats = ImageComparison.compare(preview, exported)
        #expect(stats.mean <= base.mean + 0.5, "\(stats) vs baseline \(base)")
        // And it really is a partial style, not 0 or 100.
        let full = try PreviewExportParityTests.previewRender(fixture, "vivid", strength: 100)
        #expect(ImageComparison.compare(preview, full).mean > 1)
    }
}
