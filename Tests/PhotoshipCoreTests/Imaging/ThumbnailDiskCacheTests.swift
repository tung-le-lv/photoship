import CoreGraphics
import Foundation
import Testing
@testable import PhotoshipCore

@Suite struct ThumbnailDiskCacheTests {
    @Test func keyChangesWithSizeOrModificationDate() {
        let date = Date(timeIntervalSince1970: 1000)
        let base = ThumbnailDiskCache.key(path: "/a.jpg", fileSize: 10, modifiedAt: date, maxPixelSize: 256)
        #expect(base == ThumbnailDiskCache.key(path: "/a.jpg", fileSize: 10, modifiedAt: date, maxPixelSize: 256))
        #expect(base != ThumbnailDiskCache.key(path: "/a.jpg", fileSize: 11, modifiedAt: date, maxPixelSize: 256))
        #expect(base != ThumbnailDiskCache.key(path: "/a.jpg", fileSize: 10, modifiedAt: date.addingTimeInterval(1), maxPixelSize: 256))
        #expect(base != ThumbnailDiskCache.key(path: "/a.jpg", fileSize: 10, modifiedAt: date, maxPixelSize: 512))
        #expect(base.count == 64)
    }

    @Test func filesAreShardedByKeyPrefix() throws {
        let dir = TempDir("thumbs")
        let cache = ThumbnailDiskCache(root: dir.url)
        let image = try Fixtures.image("charts/gray-ramp.png")
        let key = ThumbnailDiskCache.key(path: "/x", fileSize: 1, modifiedAt: Date(), maxPixelSize: 64)
        cache.store(image, forKey: key)
        let url = cache.fileURL(forKey: key)
        #expect(url.deletingLastPathComponent().lastPathComponent == String(key.prefix(2)))
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(cache.image(forKey: key)?.width == image.width)
    }

    @Test func secondRequestIsServedFromDiskWithoutDecoding() async throws {
        let dir = TempDir("thumbs")
        let folder = Fixtures.url("charts")
        let file = try #require(try FolderScanner.scan(folder).first { $0.name == "scene-landscape.jpg" })
        let photo = PhotoMetadataReader.makePhoto(file, in: folder)

        let first = ThumbnailService(diskCache: ThumbnailDiskCache(root: dir.url))
        let a = await first.thumbnail(for: photo, in: folder, maxPixelSize: 128)
        #expect(a != nil)
        #expect(first.decodeCount == 1)

        // A fresh service (empty memory cache) must hit the disk cache.
        let second = ThumbnailService(diskCache: ThumbnailDiskCache(root: dir.url))
        let b = await second.thumbnail(for: photo, in: folder, maxPixelSize: 128)
        #expect(b?.width == a?.width)
        #expect(second.decodeCount == 0)
    }

    @Test func unreadablePhotoGivesNil() async {
        let folder = Fixtures.url("folder-sample")
        let photo = Photo(fileID: 1, fileName: "broken.jpg", format: .jpeg, fileSize: 24, modifiedAt: Date())
        let service = ThumbnailService(diskCache: ThumbnailDiskCache(root: TempDir("thumbs").url))
        #expect(await service.thumbnail(for: photo, in: folder, maxPixelSize: 128) == nil)
    }

    @Test func evictsLeastRecentlyUsedAtCap() throws {
        let dir = TempDir("thumbs")
        let image = try Fixtures.image("charts/color-chart.png")
        let writer = ThumbnailDiskCache(root: dir.url)
        let keys = (0..<4).map { ThumbnailDiskCache.key(path: "/p\($0)", fileSize: 1, modifiedAt: Date(), maxPixelSize: 64) }
        for (i, key) in keys.enumerated() {
            writer.store(image, forKey: key)
            // Distinct, increasing "last used" times.
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: Double(i - 10))],
                                                  ofItemAtPath: writer.fileURL(forKey: key).path)
        }
        let one = writer.totalSize() / 4
        let capped = ThumbnailDiskCache(root: dir.url, sizeLimit: one * 2 + one / 2)
        capped.enforceLimit()
        #expect(!FileManager.default.fileExists(atPath: capped.fileURL(forKey: keys[0]).path))
        #expect(!FileManager.default.fileExists(atPath: capped.fileURL(forKey: keys[1]).path))
        #expect(FileManager.default.fileExists(atPath: capped.fileURL(forKey: keys[2]).path))
        #expect(FileManager.default.fileExists(atPath: capped.fileURL(forKey: keys[3]).path))
        #expect(capped.totalSize() <= capped.sizeLimit)
    }

    @Test func pixelSizeIsCappedAt512() {
        #expect(ThumbnailService.pixelSize(forTilePoints: 128, scale: 2) == 256)
        #expect(ThumbnailService.pixelSize(forTilePoints: 256, scale: 2) == 512)
        #expect(ThumbnailService.pixelSize(forTilePoints: 256, scale: 3) == 512)
    }
}
