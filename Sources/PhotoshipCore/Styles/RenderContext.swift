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

    /// Renders to a CGImage in the given color space (sRGB by default): 8 bits per channel, or
    /// 16 with `deep` (exports of 10/12/16-bit sources keep their depth).
    public func cgImage(_ image: CIImage, colorSpace: CGColorSpace = RenderContext.sRGB, deep: Bool = false) -> CGImage? {
        let extent = image.extent.integral
        guard !extent.isInfinite, !extent.isEmpty else { return nil }
        return ciContext.createCGImage(image, from: extent, format: deep ? .RGBA16 : .RGBA8, colorSpace: colorSpace)
    }
}
