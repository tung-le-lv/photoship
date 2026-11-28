import Foundation
import ImageIO
import Testing
@testable import PhotoshipCore

@Suite struct ExportMetadataTests {
    private func export(_ fixture: String, settings: ExportSettings = ExportSettings(), style: String = "vivid") throws -> (URL, TempDir) {
        let dir = TempDir("meta")
        let url = try ExportService.exportOne(source: Fixtures.url(fixture), assignment: StyleAssignment(photoID: "x", styleID: style),
                                              settings: settings, destination: dir.url, renderer: ExportTestSupport.renderer)
        return (url, dir)
    }

    private func properties(_ url: URL) throws -> [CFString: Any] {
        try ImageLoader.properties(url: url)
    }

    @Test func copiesExifTiffIptcAndGPSAndSetsSoftware() throws {
        let (url, _dir) = try export("metadata/exif-full.jpg")
        _ = _dir
        let props = try properties(url)
        let exif = try #require(props[kCGImagePropertyExifDictionary] as? [CFString: Any])
        let tiff = try #require(props[kCGImagePropertyTIFFDictionary] as? [CFString: Any])
        #expect(exif[kCGImagePropertyExifDateTimeOriginal] as? String == "2024:06:01 12:30:45")
        #expect(exif[kCGImagePropertyExifFNumber] as? Double == 2.8)
        #expect(tiff[kCGImagePropertyTIFFModel] as? String == "TestCam X1")
        #expect(tiff[kCGImagePropertyTIFFSoftware] as? String == "Photoship \(Photoship.version)")
        let iptc = props[kCGImagePropertyIPTCDictionary] as? [CFString: Any]
        #expect(iptc?[kCGImagePropertyIPTCCaptionAbstract] as? String == "Fixture caption")
        #expect(props[kCGImagePropertyGPSDictionary] != nil)
        // Lens details live in {ExifAux} and must survive too.
        let aux = props[kCGImagePropertyExifAuxDictionary] as? [CFString: Any]
        #expect(aux?[kCGImagePropertyExifAuxLensModel] as? String == "Test Lens 16-300mm")
    }

    @Test func exportKeepsEveryLocationFieldOfTheSource() throws {
        let source = try ImageLoader.properties(url: Fixtures.url("metadata/exif-full.jpg"))
        let (url, _dir) = try export("metadata/exif-full.jpg")
        _ = _dir
        let sourceGPS = try #require(source[kCGImagePropertyGPSDictionary] as? [CFString: Any])
        let exportedGPS = try #require(try properties(url)[kCGImagePropertyGPSDictionary] as? [CFString: Any])
        for (key, value) in sourceGPS {
            #expect("\(exportedGPS[key] ?? "missing")" == "\(value)", "GPS \(key)")
        }
    }

    @Test func removeLocationDropsGPS() throws {
        let (url, _dir) = try export("metadata/exif-full.jpg", settings: ExportSettings(removeLocation: true))
        _ = _dir
        let props = try properties(url)
        #expect(props[kCGImagePropertyGPSDictionary] == nil)
        #expect((props[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal] != nil)
    }

    @Test func orientedSourceExportsUprightWithOrientationOne() throws {
        let (url, _dir) = try export("metadata/orientation-6.jpg", style: "natural")
        _ = _dir
        let props = try properties(url)
        #expect((props[kCGImagePropertyOrientation] as? Int ?? 1) == 1)
        #expect(props[kCGImagePropertyPixelWidth] as? Int == 200)
        #expect(props[kCGImagePropertyPixelHeight] as? Int == 300)
    }

    @Test func fullResolutionWithEmbeddedSRGBProfile() throws {
        let (url, _dir) = try export("formats/display-p3.jpg")
        _ = _dir
        let props = try properties(url)
        #expect(props[kCGImagePropertyPixelWidth] as? Int == 320)
        #expect(props[kCGImagePropertyPixelHeight] as? Int == 240)
        let profile = props[kCGImagePropertyProfileName] as? String
        #expect(profile?.contains("sRGB") == true, "profile: \(profile ?? "none")")
    }

    @Test func qualityAffectsFileSize() throws {
        let (low, _d1) = try export("charts/scene-landscape.jpg", settings: ExportSettings(jpegQuality: 50))
        let (high, _d2) = try export("charts/scene-landscape.jpg", settings: ExportSettings(jpegQuality: 100))
        _ = (_d1, _d2)
        let lowSize = try FileManager.default.attributesOfItem(atPath: low.path)[.size] as! Int
        let highSize = try FileManager.default.attributesOfItem(atPath: high.path)[.size] as! Int
        #expect(lowSize < highSize)
    }

    @Test func qualityIsClampedToRange() {
        #expect(ExportSettings(jpegQuality: 10).jpegQuality == 50)
        #expect(ExportSettings(jpegQuality: 120).jpegQuality == 100)
    }
}
