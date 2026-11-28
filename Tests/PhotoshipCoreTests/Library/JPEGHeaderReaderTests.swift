import Foundation
import Testing
@testable import PhotoshipCore

/// The fast JPEG header reader must agree with ImageIO on every field it returns.
@Suite struct JPEGHeaderReaderTests {
    static let jpegFixtures = [
        "metadata/exif-full.jpg", "metadata/orientation-6.jpg", "metadata/tiff-date-only.jpg",
        "formats/sample.jpg", "formats/display-p3.jpg", "charts/scene-landscape.jpg",
        "charts/scene-portrait.jpg", "folder-sample/a.jpg", "metadata/offset-tokyo.jpg",
    ]

    @Test(arguments: jpegFixtures)
    func matchesImageIO(_ fixture: String) throws {
        let url = Fixtures.url(fixture)
        let fast = try #require(JPEGHeaderReader.read(url), "fast reader declined \(fixture)")
        let reference = try #require(PhotoMetadataReader.readWithImageIO(url))
        #expect(fast == reference, "fast \(fast) vs ImageIO \(reference)")
    }

    @Test func declinesNonJPEGAndCorruptData() {
        #expect(JPEGHeaderReader.read(Fixtures.url("formats/sample.png")) == nil)
        #expect(JPEGHeaderReader.read(Fixtures.url("folder-sample/broken.jpg")) == nil)
        #expect(JPEGHeaderReader.parse(Data([0xFF, 0xD8, 0xFF, 0xE1, 0x00])) == nil)
        #expect(JPEGHeaderReader.parse(Data([0xFF, 0xD8, 0xFF, 0xDA, 0x00, 0x02])) == nil)
    }

    @Test func snapsJustAbovePowerOfTwoReductions() {
        #expect(ImageLoader.snappedSize(longestEdge: 6000, requested: 3024) == 3000)
        #expect(ImageLoader.snappedSize(longestEdge: 6000, requested: 2880) == 2880)
        #expect(ImageLoader.snappedSize(longestEdge: 6000, requested: 1520) == 1500)
        #expect(ImageLoader.snappedSize(longestEdge: 6000, requested: 3500) == 3500)
        #expect(ImageLoader.snappedSize(longestEdge: 1000, requested: 2000) == 2000)
    }
}

/// Runs only where the benchmark folder has been generated (photoship-bench --generate).
@Suite struct JPEGHeaderReaderBenchFolderTests {
    static let folder = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Caches/photoship-bench/folder-1000")

    @Test(.enabled(if: FileManager.default.fileExists(atPath: folder.path)))
    func matchesImageIOOnBenchmarkPhotos() throws {
        let names = try FileManager.default.contentsOfDirectory(atPath: Self.folder.path).filter { $0.hasSuffix(".jpg") }.sorted().prefix(60)
        for name in names {
            let url = Self.folder.appendingPathComponent(name)
            let fast = try #require(JPEGHeaderReader.read(url), "declined \(name)")
            #expect(fast == PhotoMetadataReader.readWithImageIO(url), "\(name)")
        }
    }
}
