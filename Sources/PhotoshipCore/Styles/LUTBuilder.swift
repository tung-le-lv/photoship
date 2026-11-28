import Foundation
import simd

/// The per-color part of a style (research R6, stage 1), evaluated on gamma-encoded RGB in 0...1.
///
/// Adjustments run in a fixed order: white balance → exposure → contrast → tone curve → black lift
/// → highlight roll-off → channel mix → saturation and vibrance → split toning → haze. The result is baked
/// into a 3D LUT so rendering cost doesn't depend on how many adjustments a style uses.
public struct ColorPipeline: Sendable {
    let kind: StyleKind
    let temperature: Double
    let tint: Double
    let exposureGain: Double
    let contrast: Double
    let curve: MonotoneCurve?
    let blackLift: Double
    let highlightRolloff: Double
    let mix: simd_double3x3?
    let saturation: Double
    let vibrance: Double
    let split: (shadow: SIMD3<Double>, shadowAmount: Double, highlight: SIMD3<Double>, highlightAmount: Double, balance: Double)?
    let haze: (color: SIMD3<Double>, amount: Double)?

    static let luma = SIMD3<Double>(0.2126, 0.7152, 0.0722)

    public init(_ definition: StyleDefinition) {
        let a = definition.adjustments ?? ColorAdjustments()
        kind = definition.kind
        temperature = (a.temperature ?? 0) / 100
        tint = (a.tint ?? 0) / 100
        exposureGain = pow(2, a.exposure ?? 0)
        contrast = (a.contrast ?? 0) / 100
        curve = a.toneCurve.map { MonotoneCurve(points: $0.map { ($0[0], $0[1]) }) }
        blackLift = a.blackLift ?? 0
        highlightRolloff = a.highlightRolloff ?? 0
        if let m = a.channelMix, m.count == 9 {
            // simd matrices are column-major; the file is row-major.
            mix = simd_double3x3(rows: [SIMD3(m[0], m[1], m[2]), SIMD3(m[3], m[4], m[5]), SIMD3(m[6], m[7], m[8])])
        } else {
            mix = nil
        }
        saturation = (a.saturation ?? 0) / 100
        vibrance = (a.vibrance ?? 0) / 100
        if let s = a.splitTone, (s.shadowAmount ?? 0) > 0 || (s.highlightAmount ?? 0) > 0 {
            split = (Self.hueColor(s.shadowHue ?? 0), s.shadowAmount ?? 0, Self.hueColor(s.highlightHue ?? 0), s.highlightAmount ?? 0, s.balance ?? 0)
        } else {
            split = nil
        }
        if let h = a.haze, h.amount > 0 {
            // A light, slightly desaturated haze color, warmer or cooler by `warmth`.
            let w = h.warmth ?? 0
            haze = (Self.clamp(SIMD3(0.88 + 0.06 * w, 0.88, 0.88 - 0.06 * w)), h.amount)
        } else {
            haze = nil
        }
    }

    public func apply(_ input: SIMD3<Double>) -> SIMD3<Double> {
        var c = input

        // 1–2. White balance and exposure in linear light.
        if temperature != 0 || tint != 0 || exposureGain != 1 {
            var lin = Self.toLinear(c)
            lin *= SIMD3(1 + 0.12 * temperature, 1 - 0.08 * tint, 1 - 0.12 * temperature) * exposureGain
            c = Self.toGamma(lin)
        }

        // 3. Contrast: blend toward an S-curve (positive) or toward mid-gray (negative).
        if contrast > 0 {
            let s = c * c * (3 - 2 * c)
            c = c + (s - c) * contrast
        } else if contrast < 0 {
            c = 0.5 + (c - 0.5) * (1 + contrast * 0.6)
        }

        // 4. Tone curve on luminance (keeps hue).
        if let curve {
            let y = simd_dot(Self.clamp(c), Self.luma)
            c += curve.value(at: y) - y
        }

        // 5. Black lift (faded blacks).
        if blackLift > 0 { c = blackLift + Self.clamp(c) * (1 - blackLift) }

        // 6. Highlight roll-off: compress values above the knee.
        if highlightRolloff > 0 {
            let knee = 1 - 0.4 * highlightRolloff
            c = SIMD3(rolloff(c.x, knee), rolloff(c.y, knee), rolloff(c.z, knee))
        }

        // 7. Channel mix (monochrome uses the first row as luminance weights).
        switch kind {
        case .monochrome:
            let weights = mix.map { SIMD3($0[0][0], $0[1][0], $0[2][0]) } ?? Self.luma
            let y = simd_dot(c, weights)
            c = SIMD3(repeating: y)
        case .color:
            if let mix { c = mix * c }
        }

        // 8. Saturation and vibrance (color only). Vibrance boosts muted colors more.
        if kind == .color, saturation != 0 || vibrance != 0 {
            let y = simd_dot(c, Self.luma)
            let chroma = (c.max() - c.min())
            let factor = (1 + saturation) * (1 + vibrance * (1 - min(1, chroma)))
            c = y + (c - y) * max(0, factor)
        }

        // 9. Split toning: tint shadows and highlights, keeping luminance.
        if let split {
            let y = min(max(simd_dot(Self.clamp(c), Self.luma) - split.balance * 0.25, 0), 1)
            let shadowWeight = split.shadowAmount * (1 - y) * (1 - y)
            let highlightWeight = split.highlightAmount * y * y
            c += (split.shadow - simd_dot(split.shadow, Self.luma)) * shadowWeight * 0.6
            c += (split.highlight - simd_dot(split.highlight, Self.luma)) * highlightWeight * 0.6
        }

        // 10. Haze: pull toward the haze color, more in shadows and midtones (research R3).
        if let haze {
            let y = simd_dot(Self.clamp(c), Self.luma)
            c += (haze.color - c) * haze.amount * (1 - 0.6 * y)
        }

        return Self.clamp(c)
    }

    private func rolloff(_ x: Double, _ knee: Double) -> Double {
        guard x > knee else { return x }
        let t = min(1, (x - knee) / (1 - knee))
        return knee + (1 - knee) * (t - 0.25 * highlightRolloff * t * t)
    }

    // MARK: Color helpers

    static func clamp(_ c: SIMD3<Double>) -> SIMD3<Double> {
        simd_clamp(c, SIMD3(repeating: 0), SIMD3(repeating: 1))
    }

    /// The sRGB / Display P3 transfer function.
    static func toLinear(_ c: SIMD3<Double>) -> SIMD3<Double> {
        SIMD3(toLinear(c.x), toLinear(c.y), toLinear(c.z))
    }

    static func toGamma(_ c: SIMD3<Double>) -> SIMD3<Double> {
        SIMD3(toGamma(c.x), toGamma(c.y), toGamma(c.z))
    }

    static func toLinear(_ v: Double) -> Double {
        let v = min(max(v, 0), 1)
        return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }

    static func toGamma(_ v: Double) -> Double {
        let v = min(max(v, 0), 1)
        return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
    }

    /// Fully saturated color for a hue in degrees.
    static func hueColor(_ degrees: Double) -> SIMD3<Double> {
        let h = (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 60
        let x = 1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)
        switch Int(h) {
        case 0: return SIMD3(1, x, 0)
        case 1: return SIMD3(x, 1, 0)
        case 2: return SIMD3(0, 1, x)
        case 3: return SIMD3(0, x, 1)
        case 4: return SIMD3(x, 0, 1)
        default: return SIMD3(1, 0, x)
        }
    }
}

/// Monotone cubic (Fritsch–Carlson) interpolation through the tone-curve points.
struct MonotoneCurve: Sendable {
    let xs: [Double]
    let ys: [Double]
    let tangents: [Double]

    init(points: [(Double, Double)]) {
        xs = points.map(\.0)
        ys = points.map(\.1)
        let n = xs.count
        var secants = [Double](repeating: 0, count: max(0, n - 1))
        for i in 0..<max(0, n - 1) { secants[i] = (ys[i + 1] - ys[i]) / (xs[i + 1] - xs[i]) }
        var m = [Double](repeating: 0, count: n)
        if n >= 2 {
            m[0] = secants[0]
            m[n - 1] = secants[n - 2]
            for i in 1..<(n - 1) { m[i] = secants[i - 1] * secants[i] <= 0 ? 0 : (secants[i - 1] + secants[i]) / 2 }
            for i in 0..<(n - 1) where secants[i] == 0 {
                m[i] = 0
                m[i + 1] = 0
            }
            for i in 0..<(n - 1) where secants[i] != 0 {
                let a = m[i] / secants[i], b = m[i + 1] / secants[i]
                let s = a * a + b * b
                if s > 9 {
                    let t = 3 / s.squareRoot()
                    m[i] = t * a * secants[i]
                    m[i + 1] = t * b * secants[i]
                }
            }
        }
        tangents = m
    }

    func value(at x: Double) -> Double {
        guard let first = xs.first, let last = xs.last else { return x }
        if x <= first { return ys[0] + (x - first) * (tangents.first ?? 1) }
        if x >= last { return ys[ys.count - 1] + (x - last) * (tangents.last ?? 1) }
        var i = 0
        while i < xs.count - 2 && x > xs[i + 1] { i += 1 }
        let h = xs[i + 1] - xs[i]
        let t = (x - xs[i]) / h
        let t2 = t * t, t3 = t2 * t
        return (2 * t3 - 3 * t2 + 1) * ys[i] + (t3 - 2 * t2 + t) * h * tangents[i]
            + (-2 * t3 + 3 * t2) * ys[i + 1] + (t3 - t2) * h * tangents[i + 1]
    }
}

/// Bakes a style's color pipeline into cube data for CIColorCubeWithColorSpace.
public enum LUTBuilder {
    public static let dimension = 64

    /// RGBA Float32 cube, red varying fastest, then green, then blue.
    public static func cubeData(for definition: StyleDefinition, dimension n: Int = LUTBuilder.dimension) -> Data {
        let pipeline = ColorPipeline(definition)
        var values = [Float](repeating: 1, count: n * n * n * 4)
        let scale = 1 / Double(n - 1)
        values.withUnsafeMutableBufferPointer { buffer in
            // Each iteration writes a disjoint slice of the buffer.
            let base = UnsafeSendablePointer(pointer: buffer.baseAddress!)
            DispatchQueue.concurrentPerform(iterations: n) { b in
                let base = base.pointer
                for g in 0..<n {
                    for r in 0..<n {
                        let out = pipeline.apply(SIMD3(Double(r) * scale, Double(g) * scale, Double(b) * scale))
                        let i = ((b * n + g) * n + r) * 4
                        base[i] = Float(out.x)
                        base[i + 1] = Float(out.y)
                        base[i + 2] = Float(out.z)
                        base[i + 3] = 1
                    }
                }
            }
        }
        return values.withUnsafeBufferPointer { Data(buffer: $0) }
    }
}

/// Wraps a pointer for concurrent writes to disjoint indices.
struct UnsafeSendablePointer<T>: @unchecked Sendable {
    let pointer: UnsafeMutablePointer<T>
}
