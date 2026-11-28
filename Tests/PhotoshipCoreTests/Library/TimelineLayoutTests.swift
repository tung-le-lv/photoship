import CoreGraphics
import Foundation
import Testing
@testable import PhotoshipCore

/// specs/003 contracts/timeline-layout.md, rule by rule.
@Suite struct TimelineLayoutTests {
    static func layout(_ aspects: [[Double]], width: CGFloat = 1000, zoom: ZoomLevel = .medium, headers: Bool = true) -> LayoutResult {
        let sections = aspects.enumerated().map { s, list in
            TimelineLayout.Section(id: "s\(s)", hasHeader: headers, headerHeight: TimelineLayout.headerHeight(for: zoom),
                                   year: 2024 - s / 3, month: 12 - s % 12,
                                   items: list.enumerated().map { ("s\(s)-\($0.offset)", $0.element) })
        }
        return TimelineLayout.compute(sections: sections, width: width, zoom: zoom)
    }

    static let inner: CGFloat = 1000 - 24

    /// Rows that end a section and aren't full.
    static func isFull(_ row: LayoutResult.Row, _ r: LayoutResult) -> Bool {
        abs(r.items[row.items.last!].frame.maxX - (12 + inner)) < 0.001
    }

    @Test func fullRowsSpanTheInnerWidthExactly() {
        let r = Self.layout([Array(repeating: 1.5, count: 40) + [0.67, 1, 2, 0.8, 1.3]])
        let full = r.rows.dropLast()
        #expect(!full.isEmpty)
        for row in full {
            #expect(r.items[row.items.first!].frame.minX == 12)
            #expect(abs(r.items[row.items.last!].frame.maxX - (12 + Self.inner)) < 0.001)
            let heights = Set(row.items.map { r.items[$0].frame.height })
            #expect(heights.count == 1)
        }
    }

    @Test func lastRowKeepsTargetHeightAndIsLeftAligned() {
        let r = Self.layout([[1.5, 1.5, 1.5, 1.5, 1.5, 1.5, 1.0]])   // 6 × 1.5 × 180 ≥ 976 → second row has 1 photo
        let last = r.rows.last!
        #expect(r.items[last.items.first!].frame.height == 180)
        #expect(r.items[last.items.first!].frame.minX == 12)
        #expect(r.items[last.items.last!].frame.maxX < 12 + Self.inner)
    }

    @Test func aspectsAreClamped() {
        let r = Self.layout([[20, 0.05]], width: 4000)
        let wide = r.items[0].frame, tall = r.items[1].frame
        #expect(abs(wide.width / wide.height - 4) < 0.001)
        #expect(abs(tall.width / tall.height - 0.4) < 0.001)
    }

    @Test func singleWidePhotoRowsAreGuarded() {
        // A 4:1 photo in a narrow window would otherwise scale far beyond the target height.
        let r = Self.layout([[4, 4]], width: 300, zoom: .large)
        for item in r.items { #expect(item.frame.height <= 1.5 * 280 + 0.001) }
    }

    @Test func headersAndSectionSpacing() {
        let r = Self.layout([[1, 1], [1.5]])
        #expect(r.headers.count == 2)
        #expect(r.headers[0].frame.minY == 8)
        let firstTop = r.items[0].frame.minY
        #expect(firstTop == 44, "diff \(firstTop - 44)")
        // Second header starts 16 pt below the first section's last row.
        #expect(r.headers[1].frame.minY == r.headers[0].sectionMaxY + 16)
        let noHeaders = Self.layout([[1, 1]], headers: false)
        #expect(noHeaders.headers.isEmpty && noHeaders.items[0].frame.minY == 8)
    }

    @Test func layoutIsDeterministic() {
        let aspects = [(0..<500).map { Double(($0 * 37) % 30 + 5) / 10 }]
        #expect(Self.layout(aspects).items == Self.layout(aspects).items)
    }

    @Test func minimumDensityAtNarrowestWindow() {
        let r = Self.layout([Array(repeating: 1.5, count: 60)], width: 800, zoom: .large)
        let full = r.rows.dropLast()
        let average = Double(full.reduce(0) { $0 + $1.items.count }) / Double(full.count)
        #expect(average >= 2)
    }

    @Test func positionRoundTripsAcrossAWidthChange() {
        let aspects = [Array(repeating: 1.5, count: 30), Array(repeating: 0.75, count: 30), Array(repeating: 1, count: 30)]
        let wide = Self.layout(aspects, width: 1400)
        let scrollY: CGFloat = 900
        let position = try! #require(wide.position(at: scrollY))
        let narrow = Self.layout(aspects, width: 900)
        let restored = try! #require(narrow.offset(for: position))
        let frame = narrow.frame(of: position.photoID)!
        #expect(abs((restored - frame.minY) - position.offset) < 0.001)
        // The anchored photo is at the top of the view in both layouts.
        #expect(wide.frame(of: position.photoID)!.minY <= scrollY + 0.001)
    }

    @Test func visibilityMatchesALinearScan() {
        let aspects = (0..<20).map { s in (0..<(s * 7 % 23 + 1)).map { Double(($0 + s) % 9 + 4) / 6 } }
        let r = Self.layout(aspects, width: 1200)
        for rect in [CGRect(x: 0, y: 0, width: 1200, height: 700), CGRect(x: 0, y: 1500, width: 1200, height: 600),
                     CGRect(x: 300, y: 2500, width: 200, height: 50)] {
            let linear = r.items.indices.filter { r.items[$0].frame.intersects(rect) }
            #expect(r.items(in: rect) == linear)
        }
    }

    @Test func yearMarkersAreOrderedByY() {
        let r = Self.layout(Array(repeating: [1.5, 1.5], count: 9))
        let years = r.markers.filter { $0.kind == .year }
        #expect(years.map(\.label) == ["2024", "2023", "2022"])
        #expect(years.map(\.y) == years.map(\.y).sorted())
    }

    @Test func pinnedHeaderStaysWithinItsSection() {
        let r = Self.layout([Array(repeating: 1.5, count: 30), [1, 1]])
        let first = r.headers[0]
        #expect(r.pinnedHeaderFrame(0, scrollY: 0).minY == first.frame.minY)
        #expect(r.pinnedHeaderFrame(0, scrollY: 300).minY == 300)
        // Near the end of the section it is pushed up, never past the section's bottom.
        #expect(r.pinnedHeaderFrame(0, scrollY: first.sectionMaxY).maxY == first.sectionMaxY)
    }

    @Test func tenThousandPhotosLayOutQuickly() {
        let aspects = (0..<400).map { s in (0..<25).map { Double(($0 * 13 + s) % 30 + 5) / 10 } }
        let start = ContinuousClock.now
        let r = Self.layout(aspects, width: 1400)
        let elapsed = ContinuousClock.now - start
        #expect(r.items.count == 10_000)
        #expect(elapsed < .milliseconds(500), "debug build: \(elapsed)")   // release budget (16 ms) is checked by photoship-bench
    }
}
