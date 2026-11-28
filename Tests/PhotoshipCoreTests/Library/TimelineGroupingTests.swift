import Foundation
import Testing
@testable import PhotoshipCore

/// specs/003 FR-001 to FR-003, FR-007 (data-model.md DateSection).
@Suite struct TimelineGroupingTests {
    static let utc = TimeZone(secondsFromGMT: 0)!
    static let locale = Locale(identifier: "en_GB")
    static let now = Date(timeIntervalSince1970: 1_717_200_000)   // 1 Jun 2024

    static func photo(_ name: String, _ iso: String?, offset: Int? = nil, modified: String = "2020-01-01T00:00:00Z") -> Photo {
        let f = ISO8601DateFormatter()
        var p = Photo(fileID: 0, fileName: name, format: .jpeg, fileSize: 1, modifiedAt: f.date(from: modified)!,
                      captureDate: iso.flatMap { f.date(from: $0) }, loadState: .ready)
        p.captureUTCOffset = offset
        return p
    }

    static func sections(_ photos: [Photo], _ order: PhotoSortOrder = .captureDateDescending, zoom: ZoomLevel = .medium) -> [DateSection] {
        TimelineGrouping.sections(photos: PhotoSorter.sorted(photos, by: order), sortOrder: order, zoom: zoom,
                                  fallbackTimeZone: utc, now: now, locale: locale)
    }

    static let sample = [
        photo("a.jpg", "2024-06-01T10:00:00Z"), photo("b.jpg", "2024-06-01T18:00:00Z"),
        photo("c.jpg", "2024-05-30T09:00:00Z"), photo("d.jpg", "2023-12-24T12:00:00Z"),
    ]

    @Test func daySectionsNewestFirst() {
        let s = Self.sections(Self.sample)
        #expect(s.map(\.id) == ["day:2024-06-01", "day:2024-05-30", "day:2023-12-24"])
        #expect(s[0].photoIDs == ["b.jpg", "a.jpg"])
        #expect(s.allSatisfy { $0.kind == .day })
    }

    @Test func oldestFirstReversesSectionsAndPhotos() {
        let s = Self.sections(Self.sample, .captureDateAscending)
        #expect(s.map(\.id) == ["day:2023-12-24", "day:2024-05-30", "day:2024-06-01"])
        #expect(s[2].photoIDs == ["a.jpg", "b.jpg"])
    }

    @Test func monthLevelGroupsByMonth() {
        let s = Self.sections(Self.sample, zoom: .month)
        #expect(s.map(\.id) == ["month:2024-06", "month:2024-05", "month:2023-12"])
        #expect(s.allSatisfy { $0.kind == .month && $0.date?.day == nil })
        #expect(s[0].title == "June 2024")
    }

    @Test func weekLevelGroupsByLocaleWeek() {
        // en_GB weeks start on Monday: Sat 1 Jun and Thu 30 May 2024 share the week of Mon 27 May.
        let s = Self.sections(Self.sample, zoom: .week)
        #expect(s.map(\.id) == ["week:2024-05-27", "week:2023-12-18"])
        #expect(s[0].photoIDs == ["b.jpg", "a.jpg", "c.jpg"])
        #expect(s.allSatisfy { $0.kind == .week })
        #expect(s[0].title.contains("27 May") && s[0].title.contains("2 Jun") && !s[0].title.contains("2024"))
        #expect(s[1].title.contains("2023"))
    }

    @Test func weekStartFollowsLocale() {
        // en_US weeks start on Sunday: Sat 1 Jun 2024 is in the week of Sun 26 May.
        let s = TimelineGrouping.sections(photos: [Self.photo("a.jpg", "2024-06-01T10:00:00Z")], sortOrder: .captureDateDescending,
                                          zoom: .week, fallbackTimeZone: Self.utc, now: Self.now, locale: Locale(identifier: "en_US"))
        #expect(s.map(\.id) == ["week:2024-05-26"])
    }

    @Test func weekSpanningNewYearKeepsOneSection() {
        // Mon 30 Dec 2024 to Sun 5 Jan 2025 is one week.
        let photos = [Self.photo("a.jpg", "2024-12-31T12:00:00Z"), Self.photo("b.jpg", "2025-01-02T12:00:00Z")]
        let s = Self.sections(photos, zoom: .week)
        #expect(s.map(\.id) == ["week:2024-12-30"])
        #expect(s[0].photoIDs == ["b.jpg", "a.jpg"])
    }

    @Test func yearLevelGroupsByYear() {
        let s = Self.sections(Self.sample, zoom: .year)
        #expect(s.map(\.id) == ["year:2024", "year:2023"])
        #expect(s.map(\.title) == ["2024", "2023"])
        #expect(s.allSatisfy { $0.kind == .year && $0.date?.month == nil })
        #expect(s[0].photoIDs == ["b.jpg", "a.jpg", "c.jpg"])
    }

    @Test func zoomStepsThroughEveryLevelInOrder() {
        var levels: [ZoomLevel] = [.large]
        while let next = levels.last!.zoomedOut { levels.append(next) }
        #expect(levels == [.large, .medium, .small, .week, .month, .year])
        #expect(ZoomLevel.year.zoomedIn == .month && ZoomLevel.large.zoomedIn == nil)
        #expect(ZoomLevel.level(for: .day, daySize: .small) == .small)
        #expect(ZoomLevel.level(for: .day, daySize: .week) == .medium)
        #expect(ZoomLevel.level(for: .year) == .year)
    }

    @Test func fileNameSortIsOneSectionWithoutHeading() {
        let s = Self.sections(Self.sample, .fileName)
        #expect(s.count == 1)
        #expect(s[0].id == "all" && s[0].kind == .all && s[0].title.isEmpty)
        #expect(s[0].photoIDs == ["a.jpg", "b.jpg", "c.jpg", "d.jpg"])
    }

    @Test func photosLandOnTheirLocalCaptureDay() {
        // 23:30 on 1 June in Tokyo is 14:30 UTC; 23:30 on 1 June in New York is 03:30 UTC on 2 June.
        let tokyo = Self.photo("tokyo.jpg", "2024-06-01T14:30:00Z", offset: 9 * 3600)
        let newYork = Self.photo("ny.jpg", "2024-06-02T03:30:00Z", offset: -4 * 3600)
        let s = Self.sections([tokyo, newYork])
        #expect(s.map(\.id) == ["day:2024-06-01"])
        #expect(Set(s[0].photoIDs) == ["tokyo.jpg", "ny.jpg"])
    }

    @Test func undatedAndUnreadableUseModificationDay() {
        var broken = Self.photo("broken.jpg", nil, modified: "2024-05-30T08:00:00Z")
        broken.loadState = .unreadable
        let undated = Self.photo("plain.png", nil, modified: "2024-05-30T20:00:00Z")
        let s = Self.sections(Self.sample + [broken, undated])
        let may30 = s.first { $0.id == "day:2024-05-30" }
        #expect(Set(may30?.photoIDs ?? []) == ["c.jpg", "broken.jpg", "plain.png"])
    }

    @Test func flatteningEqualsTheSortedPhotos() {
        let photos = (0..<200).map { i in
            Self.photo("p\(i).jpg", ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: 1_600_000_000 + Double(i * 7919 % 200) * 50_000)))
        }
        for order in [PhotoSortOrder.captureDateDescending, .captureDateAscending] {
            let sorted = PhotoSorter.sorted(photos, by: order).map(\.fileName)
            #expect(Self.sections(photos, order).flatMap(\.photoIDs) == sorted)
        }
    }

    @Test func dayTitlesIncludeTheYearOnlyWhenNotCurrent() {
        let s = Self.sections(Self.sample)
        #expect(s[0].title.contains("Sat") && s[0].title.contains("1") && s[0].title.contains("Jun"))
        #expect(!s[0].title.contains("2024"))
        #expect(s[2].title.contains("2023"))
    }
}
