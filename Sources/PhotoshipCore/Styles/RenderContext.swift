import CoreImage
import Foundation
import Metal

/// The single shared Core Image context used for thumbnails, previews and export (research R6).
public final class RenderContext: @unchecked Sendable {
    public static let shared = RenderContext()

    public let ciContext: CIContext
    public let workingColorSpace: CGColorSpace
    public static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
    public static let displayP3 = CGColorSpace(name: CGColorSpace.displayP3)!

    public init() {
        let working = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
        workingColorSpace = working
        let options: [CIContextOption: Any] = [
            .workingColorSpace: working,
            .workingFormat: CIFormat.RGBAh,
            .cacheIntermediates: true,
            .name: "photoship",
        ]
        if let device = MTLCreateSystemDefaultDevice() {
            ciContext = CIContext(mtlDevice: device, options: options)
        } else {
            ciContext = CIContext(options: options)
        }
    }

    /// Renders to an 8-bit CGImage in the given color space (sRGB by default).
    public func cgImage(_ image: CIImage, colorSpace: CGColorSpace = RenderContext.sRGB) -> CGImage? {
        let extent = image.extent.integral
        guard !extent.isInfinite, !extent.isEmpty else { return nil }
        return ciContext.createCGImage(image, from: extent, format: .RGBA8, colorSpace: colorSpace)
    }
}
