import Foundation
import Testing
@testable import PhotoshipCore

@Suite struct PhotoMetadataReaderTests {
    private func localDate(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int, _ s: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s))!
    }

    @Test func prefersExifDateTimeOriginal() throws {
        let meta = try #require(PhotoMetadataReader.read(Fixtures.url("metadata/exif-full.jpg")))
        #expect(meta.captureDate == localDate(2024, 6, 1, 12, 30, 45))
        #expect(meta.cameraModel == "TestCam X1")
        #expect(meta.pixelWidth == 640 && meta.pixelHeight == 427)
    }

    @Test func fallsBackToTiffDateTime() throws {
        let meta = try #require(PhotoMetadataReader.read(Fixtures.url("metadata/tiff-date-only.jpg")))
        #expect(meta.captureDate == localDate(2023, 2, 3, 4, 5, 6))
    }

    @Test func noDateGivesNil() throws {
        let meta = try #require(PhotoMetadataReader.read(Fixtures.url("metadata/no-date.png")))
        #expect(meta.captureDate == nil)
        #expect(meta.cameraModel == nil)
    }

    @Test func dimensionsAreReportedAfterOrientation() throws {
        let meta = try #require(PhotoMetadataReader.read(Fixtures.url("metadata/orientation-6.jpg")))
        #expect(meta.orientation == 6)
        #expect(meta.pixelWidth == 200)
        #expect(meta.pixelHeight == 300)
    }

    @Test func colorSpaceNameIsRead() throws {
        let p3 = try #require(PhotoMetadataReader.read(Fixtures.url("formats/display-p3.jpg")))
        #expect(p3.colorSpaceName == "Display P3")
    }

    @Test func offsetTimeIsHonored() {
        let date = PhotoMetadataReader.parseExifDate("2024:01:01 00:00:00", offset: "+02:00")
        #expect(date == Date(timeIntervalSince1970: 1_704_060_000))
    }

    @Test func corruptFileIsUnreadable() throws {
        #expect(PhotoMetadataReader.read(Fixtures.url("folder-sample/broken.jpg")) == nil)
        let file = ScannedFile(name: "broken.jpg", fileID: 1, fileSize: 10, modifiedAt: Date(), format: .jpeg)
        let photo = PhotoMetadataReader.makePhoto(file, in: Fixtures.url("folder-sample"))
        #expect(photo.loadState == .unreadable)
    }

    @Test func batchReadsEveryFile() async throws {
        let folder = Fixtures.url("folder-sample")
        let files = try FolderScanner.scan(folder)
        let photos = await PhotoMetadataReader.makePhotos(files, in: folder)
        #expect(photos.count == files.count)
        #expect(photos.filter { $0.loadState == .ready }.count == 4)
    }

    // MARK: Feature 003: capture offsets (data-model.md Photo.captureUTCOffset)

    @Test func readsCaptureOffsetAndLocalDay() throws {
        let meta = try #require(PhotoMetadataReader.read(Fixtures.url("metadata/offset-tokyo.jpg")))
        #expect(meta.captureUTCOffset == 32_400)
        let file = ScannedFile(name: "offset-tokyo.jpg", fileID: 1, fileSize: 1, modifiedAt: Date(), format: .jpeg)
        let photo = PhotoMetadataReader.makePhoto(file, in: Fixtures.url("metadata"))
        #expect(photo.captureUTCOffset == 32_400)
        // 23:30 in Tokyo on 1 June, whatever this Mac's time zone is.
        let day = photo.localDay(default: TimeZone(identifier: "America/Los_Angeles")!)
        #expect(day.year == 2024 && day.month == 6 && day.day == 1)
    }

    @Test func filesWithoutOffsetHaveNone() throws {
        #expect(try #require(PhotoMetadataReader.read(Fixtures.url("metadata/exif-full.jpg"))).captureUTCOffset == nil)
        #expect(try #require(PhotoMetadataReader.read(Fixtures.url("metadata/no-date.png"))).captureUTCOffset == nil)
    }
}
