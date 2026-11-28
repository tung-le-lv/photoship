import Foundation
import Testing
@testable import PhotoshipCore

/// The viewer's Info panel: camera, exposure and location read on demand.
@Suite struct PhotoDetailsTests {
    @Test func readsCameraExposureAndLocation() throws {
        let details = try #require(PhotoDetails.read(Fixtures.url("metadata/exif-full.jpg")))
        #expect(details.cameraName == "Photoship Test TestCam X1")
        #expect(details.lensModel == "Test Lens 16-300mm")
        #expect(details.aperture == 2.8)
        #expect(details.exposureSummary == "ƒ/2.8   1/250")
        // 21.9426° W is stored as a positive value with a "W" reference.
        #expect(try #require(details.longitude) < 0)
        #expect(details.coordinateText == "64.1466° N, 21.9426° W")
    }

    @Test func photoWithoutExifHasNoDetails() throws {
        let details = try #require(PhotoDetails.read(Fixtures.url("metadata/no-date.png")))
        #expect(details.cameraName == nil && details.exposureSummary == nil && details.coordinateText == nil)
    }

    @Test func formatsLikeAPhotoLibrary() {
        let phone = PhotoDetails(cameraMake: "Apple", cameraModel: "iPhone 15 Pro Max", aperture: 1.78,
                                 exposureTime: 1.0 / 5814, focalLength: 6.765, iso: 80)
        #expect(phone.cameraName == "Apple iPhone 15 Pro Max")
        #expect(phone.exposureSummary == "ƒ/1.78   1/5814   6.765mm   ISO80")
        // A model that already names the maker isn't doubled.
        #expect(PhotoDetails(cameraMake: "Canon", cameraModel: "Canon EOS R5").cameraName == "Canon EOS R5")
        #expect(PhotoDetails.shutterSpeed(2) == "2s")
        #expect(PhotoDetails.shutterSpeed(0.3) == "0.3s")
        #expect(PhotoDetails.shutterSpeed(0.5) == "1/2")
        #expect(PhotoDetails.megapixels(width: 3213, height: 5712) == "18.4MP")
        #expect(PhotoDetails.utcOffsetText(7 * 3600) == "GMT+07:00")
        #expect(PhotoDetails.utcOffsetText(-(3 * 3600 + 1800)) == "GMT-03:30")
    }
}
