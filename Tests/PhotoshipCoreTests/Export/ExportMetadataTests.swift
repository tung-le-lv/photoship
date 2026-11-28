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

    @Test func wideGamutSourceKeepsItsColorSpaceAtFullResolution() throws {
        let (url, _dir) = try export("formats/display-p3.jpg")
        _ = _dir
        let props = try properties(url)
        #expect(props[kCGImagePropertyPixelWidth] as? Int == 320)
        #expect(props[kCGImagePropertyPixelHeight] as? Int == 240)
        let profile = props[kCGImagePropertyProfileName] as? String
        #expect(profile?.contains("P3") == true, "profile: \(profile ?? "none")")
    }

    @Test func lossyFormatsAreWrittenAtMaximumQuality() {
        for format in [ExportFormat.jpeg, .heic] {
            let props = ExportMetadata.properties(source: [:], width: 1, height: 1, settings: ExportSettings(), format: format)
            #expect(props[kCGImageDestinationLossyCompressionQuality] as? Double == 1.0)
        }
        let tiff = ExportMetadata.properties(source: [:], width: 1, height: 1, settings: ExportSettings(), format: .tiff)
        #expect(tiff[kCGImageDestinationLossyCompressionQuality] == nil)
        #expect((tiff[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFCompression] as? Int == 5)
    }

    @Test func exportsKeepTheSourceFormat() throws {
        for (fixture, ext, type) in [("formats/sample.jpg", "jpg", "public.jpeg"), ("formats/sample.heic", "heic", "public.heic"),
                                     ("formats/sample.png", "png", "public.png"), ("formats/sample.tiff", "tiff", "public.tiff")] {
            let (url, _dir) = try export(fixture)
            _ = _dir
            #expect(url.pathExtension == ext)
            #expect(ImageLoader.typeIdentifier(url: url) == type)
            let props = try properties(url)
            #expect(props[kCGImagePropertyPixelWidth] as? Int == 640, "\(fixture)")
        }
    }

    @Test func pngExportIsLosslessAgainstTheRenderer() throws {
        // PNG stays PNG, so the file holds exactly the rendered pixels.
        let (url, _dir) = try export("formats/sample.png", style: "sepia")
        _ = _dir
        let source = try ImageLoader.fullResolution(url: Fixtures.url("formats/sample.png"))
        let expected = try #require(ExportTestSupport.renderer.render(source, assignment: StyleAssignment(photoID: "x", styleID: "sepia")))
        let written = try ImageLoader.fullResolution(url: url)
        let stats = ImageComparison.compare(expected, written)
        #expect(stats.max <= 1, "\(stats)")
    }

    @Test func sixteenBitSourceKeepsSixteenBits() throws {
        let dir = TempDir("deep")
        let source = dir.file("deep.png")
        try ExportTestSupport.writeSixteenBitPNG(to: source, width: 64, height: 48)
        let url = try ExportService.exportOne(source: source, assignment: StyleAssignment(photoID: "deep.png", styleID: "vivid"),
                                              settings: ExportSettings(), destination: dir.url, renderer: ExportTestSupport.renderer)
        #expect(try properties(url)[kCGImagePropertyDepth] as? Int == 16)
    }

    @Test func oldSettingsWithAQualityValueStillLoad() throws {
        let json = #"{"jpegQuality": 60, "removeLocation": true}"#.data(using: .utf8)!
        let settings = try JSONDecoder().decode(ExportSettings.self, from: json)
        #expect(settings.removeLocation)
    }

    @Test func formatFollowsTheSourceType() {
        #expect(ExportFormat.matching(sourceType: "public.jpeg") == .jpeg)
        #expect(ExportFormat.matching(sourceType: "public.heic") == .heic)
        #expect(ExportFormat.matching(sourceType: "public.png") == .png)
        #expect(ExportFormat.matching(sourceType: "public.tiff") == .tiff)
        #expect(ExportFormat.matching(sourceType: nil) == .tiff)
    }
}
