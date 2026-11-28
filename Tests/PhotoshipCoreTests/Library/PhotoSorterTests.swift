import Foundation
import Testing
@testable import PhotoshipCore

@Suite struct PhotoSorterTests {
    private func photo(_ name: String, capture: TimeInterval?, modified: TimeInterval = 0) -> Photo {
        Photo(fileID: 0, fileName: name, format: .jpeg, fileSize: 1,
              modifiedAt: Date(timeIntervalSince1970: modified),
              captureDate: capture.map { Date(timeIntervalSince1970: $0) })
    }

    @Test func captureDateAscending() {
        let photos = [photo("b", capture: 30), photo("a", capture: 10), photo("c", capture: 20)]
        #expect(PhotoSorter.sorted(photos, by: .captureDateAscending).map(\.fileName) == ["a", "c", "b"])
    }

    @Test func captureDateDescending() {
        let photos = [photo("b", capture: 30), photo("a", capture: 10), photo("c", capture: 20)]
        #expect(PhotoSorter.sorted(photos, by: .captureDateDescending).map(\.fileName) == ["b", "c", "a"])
    }

    @Test func fileNameUsesFinderOrder() {
        let photos = [photo("IMG_10", capture: 1), photo("img_2", capture: 2), photo("IMG_1", capture: 3)]
        #expect(PhotoSorter.sorted(photos, by: .fileName).map(\.fileName) == ["IMG_1", "img_2", "IMG_10"])
    }

    @Test func missingCaptureDateFallsBackToModifiedDate() {
        let photos = [photo("late", capture: 100), photo("nodate", capture: nil, modified: 50)]
        #expect(PhotoSorter.sorted(photos, by: .captureDateAscending).map(\.fileName) == ["nodate", "late"])
    }

    @Test func tiesBreakByFileNameStably() {
        let photos = [photo("c", capture: 5), photo("a", capture: 5), photo("b", capture: 5)]
        let once = PhotoSorter.sorted(photos, by: .captureDateAscending).map(\.fileName)
        let twice = PhotoSorter.sorted(photos.reversed(), by: .captureDateAscending).map(\.fileName)
        #expect(once == ["a", "b", "c"])
        #expect(once == twice)
    }
}
