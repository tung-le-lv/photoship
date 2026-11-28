import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// The one renderer used unchanged for thumbnails, previews and export (Constitution IV, research R6).
public final class StyleRenderer: Sendable {
    public let catalog: StyleCatalog
    public let context: RenderContext

    public init(catalog: StyleCatalog = .bundled, context: RenderContext = .shared) {
        self.catalog = catalog
        self.context = context
    }

    /// Applies the assignment's style at its strength. Returns the input unchanged when there is no
    /// assignment, the strength is 0, or the style ID is unknown (FR-016).
    public func render(_ image: CIImage, assignment: StyleAssignment?) -> CIImage {
        guard let assignment, assignment.strength > 0, let style = catalog.style(assignment.styleID) else {
            return image
        }
        let extent = image.extent
        guard !extent.isInfinite, !extent.isEmpty else { return image }

        // Stage 1: color and tone via the baked LUT, in gamma-encoded Display P3.
        var styled = image.applyingFilter("CIColorCubeWithColorSpace", parameters: [
            "inputCubeDimension": LUTBuilder.dimension,
            "inputCubeData": style.lut,
            "inputColorSpace": RenderContext.displayP3,
        ])

        // Stage 2: spatial effects, sized relative to the image so preview and export match.
        if let glow = style.definition.effects?.glow, glow.amount > 0 {
            styled = Self.addGlow(to: styled, extent: extent, glow: glow)
        }
        if let grain = style.definition.effects?.grain, grain.amount > 0 {
            styled = Self.addGrain(to: styled, extent: extent, grain: grain)
        }
        if let vignette = style.definition.effects?.vignette, vignette.amount > 0 {
            let halfDiagonal = (extent.width * extent.width + extent.height * extent.height).squareRoot() / 2
            styled = styled.applyingFilter("CIVignetteEffect", parameters: [
                kCIInputCenterKey: CIVector(x: extent.midX, y: extent.midY),
                kCIInputRadiusKey: (vignette.radius ?? 0.75) * halfDiagonal,
                kCIInputIntensityKey: vignette.amount,
                "inputFalloff": 0.6,
            ])
        }
        styled = styled.cropped(to: extent)

        // Strength: linear mix between original and styled.
        if assignment.strength < 100 {
            styled = image.applyingFilter("CIDissolveTransition", parameters: [
                kCIInputTargetImageKey: styled,
                kCIInputTimeKey: Double(assignment.strength) / 100,
            ]).cropped(to: extent)
        }
        return styled
    }

    /// Renders a CGImage through the style (thumbnails and previews).
    public func render(_ image: CGImage, assignment: StyleAssignment?, colorSpace: CGColorSpace? = nil) -> CGImage? {
        guard let assignment, assignment.strength > 0, catalog.contains(assignment.styleID) else { return image }
        let input = CIImage(cgImage: image)
        let output = render(input, assignment: assignment)
        let space = colorSpace ?? image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? RenderContext.sRGB
        return context.cgImage(output, colorSpace: space)
    }

    /// Soft light around highlights (research R3): isolate values above `threshold`, blur them by
    /// `radius × 3%` of the short edge, and screen them back over the image scaled by `amount`.
    static func addGlow(to image: CIImage, extent: CGRect, glow: Glow) -> CIImage {
        let threshold = min(glow.threshold ?? 0.7, 0.98)
        let k = 1 / (1 - threshold)
        let sigma = max(1, min(extent.width, extent.height) * 0.03 * (glow.radius ?? 0.5))
        let highlights = image
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: k, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: k, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: k, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputBiasVector": CIVector(x: -threshold * k, y: -threshold * k, z: -threshold * k, w: 0),
            ])
            .applyingFilter("CIColorClamp")
            .clampedToExtent()
            .applyingGaussianBlur(sigma: sigma)
            .cropped(to: extent)
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: glow.amount, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: glow.amount, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: glow.amount, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            ])
        // Screen blend: black adds nothing, bright light lifts without clipping; alpha stays opaque.
        return highlights.applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: image])
    }

    /// Seeded luminance grain. The noise texture is scaled with the image's short edge, so a
    /// downscaled export shows the same grain pattern as the preview.
    static func addGrain(to image: CIImage, extent: CGRect, grain: Grain) -> CIImage {
        let shortEdge = min(extent.width, extent.height)
        let grainPixels = max(1, shortEdge * (0.0008 + 0.0024 * (grain.size ?? 0.5)))
        let seed = Double(grain.seed ?? 0)
        guard let random = CIFilter.randomGenerator().outputImage else { return image }
        let k = 0.16 * grain.amount
        let noise = random
            .transformed(by: CGAffineTransform(translationX: seed * 97, y: seed * 61))
            .transformed(by: CGAffineTransform(scaleX: grainPixels, y: grainPixels))
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: k, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: k, y: 0, z: 0, w: 0),
                "inputBVector": CIVector(x: k, y: 0, z: 0, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: -k / 2, y: -k / 2, z: -k / 2, w: 0),
            ])
            .cropped(to: extent)
        return noise.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: image])
    }
}
