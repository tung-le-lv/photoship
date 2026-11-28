import Foundation
import ImageIO

/// Everything the viewer's Info panel shows about one photo. Read on demand from the file's
/// header when the panel opens (never during scanning), so it adds nothing to folder load time.
public struct PhotoDetails: Sendable, Equatable {
    public var cameraMake: String?
    public var cameraModel: String?
    public var lensModel: String?
    /// f-number, e.g. 1.78.
    public var aperture: Double?
    /// Seconds, e.g. 1/5814.
    public var exposureTime: Double?
    /// Millimetres (actual, not 35 mm equivalent).
    public var focalLength: Double?
    public var iso: Int?
    public var latitude: Double?
    public var longitude: Double?

    public init(cameraMake: String? = nil, cameraModel: String? = nil, lensModel: String? = nil, aperture: Double? = nil,
                exposureTime: Double? = nil, focalLength: Double? = nil, iso: Int? = nil,
                latitude: Double? = nil, longitude: Double? = nil) {
        self.cameraMake = cameraMake
        self.cameraModel = cameraModel
        self.lensModel = lensModel
        self.aperture = aperture
        self.exposureTime = exposureTime
        self.focalLength = focalLength
        self.iso = iso
        self.latitude = latitude
        self.longitude = longitude
    }

    /// Reads the camera, exposure and GPS properties; nil when the header can't be read.
    public static func read(_ url: URL) -> PhotoDetails? {
        guard let props = try? ImageLoader.properties(url: url) else { return nil }
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let aux = props[kCGImagePropertyExifAuxDictionary] as? [CFString: Any] ?? [:]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any] ?? [:]
        func number(_ value: Any?) -> Double? { (value as? NSNumber)?.doubleValue }
        func text(_ value: Any?) -> String? {
            guard let string = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !string.isEmpty else { return nil }
            return string
        }
        var details = PhotoDetails()
        details.cameraMake = text(tiff[kCGImagePropertyTIFFMake])
        details.cameraModel = text(tiff[kCGImagePropertyTIFFModel])
        details.lensModel = text(exif[kCGImagePropertyExifLensModel]) ?? text(aux[kCGImagePropertyExifAuxLensModel])
        details.aperture = number(exif[kCGImagePropertyExifFNumber])
        details.exposureTime = number(exif[kCGImagePropertyExifExposureTime])
        details.focalLength = number(exif[kCGImagePropertyExifFocalLength])
        details.iso = (exif[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber])?.first?.intValue
        if let lat = number(gps[kCGImagePropertyGPSLatitude]), let lon = number(gps[kCGImagePropertyGPSLongitude]) {
            details.latitude = (gps[kCGImagePropertyGPSLatitudeRef] as? String)?.uppercased() == "S" ? -lat : lat
            details.longitude = (gps[kCGImagePropertyGPSLongitudeRef] as? String)?.uppercased() == "W" ? -lon : lon
        }
        return details
    }

    // MARK: Display text

    /// "Apple iPhone 15 Pro Max": the make is dropped when the model already starts with it.
    public var cameraName: String? {
        switch (cameraMake, cameraModel) {
        case let (make?, model?):
            return model.lowercased().hasPrefix(make.lowercased()) ? model : "\(make) \(model)"
        case let (make, model):
            return model ?? make
        }
    }

    /// "ƒ/1.78  1/5814  6.765mm  ISO80", leaving out what the file doesn't record.
    public var exposureSummary: String? {
        var parts: [String] = []
        if let aperture { parts.append("ƒ/\(Self.trimmed(aperture, decimals: 2))") }
        if let exposureTime, let shutter = Self.shutterSpeed(exposureTime) { parts.append(shutter) }
        if let focalLength { parts.append("\(Self.trimmed(focalLength, decimals: 3))mm") }
        if let iso { parts.append("ISO\(iso)") }
        return parts.isEmpty ? nil : parts.joined(separator: "   ")
    }

    /// "10.7769° N, 106.7009° E".
    public var coordinateText: String? {
        guard let latitude, let longitude else { return nil }
        let lat = "\(Self.trimmed(abs(latitude), decimals: 4))° \(latitude < 0 ? "S" : "N")"
        let lon = "\(Self.trimmed(abs(longitude), decimals: 4))° \(longitude < 0 ? "W" : "E")"
        return "\(lat), \(lon)"
    }

    /// "1/5814" below a second, "0.8s" or "2s" otherwise.
    public static func shutterSpeed(_ seconds: Double) -> String? {
        guard seconds > 0, seconds.isFinite else { return nil }
        if seconds < 1 {
            let denominator = (1 / seconds).rounded()
            // 1/0.3 s style values (e.g. 0.3) read better as decimals.
            if seconds >= 0.25, abs(1 / denominator - seconds) > 0.01 { return "\(trimmed(seconds, decimals: 1))s" }
            return "1/\(Int(denominator))"
        }
        return "\(trimmed(seconds, decimals: 1))s"
    }

    /// "18.4MP" from pixel dimensions.
    public static func megapixels(width: Int, height: Int) -> String? {
        guard width > 0, height > 0 else { return nil }
        let mp = Double(width) * Double(height) / 1_000_000
        return "\(trimmed(mp, decimals: 1))MP"
    }

    /// "GMT+07:00" for a UTC offset in seconds.
    public static func utcOffsetText(_ seconds: Int) -> String {
        let sign = seconds < 0 ? "-" : "+"
        let minutes = abs(seconds) / 60
        let h = minutes / 60, m = minutes % 60
        return "GMT\(sign)\(h < 10 ? "0" : "")\(h):\(m < 10 ? "0" : "")\(m)"
    }

    /// Rounds to at most `decimals` places and drops trailing zeros: 2.80 → "2.8", 80.0 → "80".
    static func trimmed(_ value: Double, decimals: Int) -> String {
        var text = String(format: "%.\(decimals)f", value)
        if text.contains(".") {
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
        }
        return text
    }
}
