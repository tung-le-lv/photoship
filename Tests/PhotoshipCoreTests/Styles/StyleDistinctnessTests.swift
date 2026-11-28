import Accelerate
import CoreGraphics
import Foundation
import Testing
@testable import PhotoshipCore

/// SC-004: every style looks visibly different from Original and from every other style.
@Suite struct StyleDistinctnessTests {
    static let minimumMeanDifference = 3.0

    @Test func everyPairDiffersVisibly() throws {
        let input = try StyleTestSupport.fixture("scene-landscape.jpg", maxPixelSize: 256)
        let ids = StyleTestSupport.styleIDs
        // RGB channels as floats (alpha dropped), so pairs compare with vectorised math.
        func rgb(_ image: CGImage) -> [Float] {
            let px = ImageComparison.rgba8(image).pixels
            var out = [Float](repeating: 0, count: px.count / 4 * 3)
            for i in 0..<(px.count / 4) {
                out[i * 3] = Float(px[i * 4]); out[i * 3 + 1] = Float(px[i * 4 + 1]); out[i * 3 + 2] = Float(px[i * 4 + 2])
            }
            return out
        }
        var rendered: [(String, [Float])] = [("original", rgb(input))]
        for id in ids {
            rendered.append((id, rgb(try StyleTestSupport.render(input, id))))
        }
        var failures: [String] = []
        var difference = [Float](repeating: 0, count: rendered[0].1.count)
        for i in 0..<rendered.count {
            for j in (i + 1)..<rendered.count {
                vDSP.subtract(rendered[i].1, rendered[j].1, result: &difference)
                let mean = Double(vDSP.meanMagnitude(difference))
                if mean < Self.minimumMeanDifference {
                    failures.append(String(format: "%@ ~ %@ (%.2f)", rendered[i].0, rendered[j].0, mean))
                }
            }
        }
        #expect(failures.isEmpty, "too similar: \(failures.joined(separator: ", "))")
    }
}
