import CoreGraphics
import Foundation

/// Where the user is in the timeline: a photo and the distance from its top edge to a reference
/// line (the top of the view, or the pointer) (specs/003 data-model.md TimelinePosition).
public struct TimelinePosition: Sendable, Equatable {
    public var photoID: PhotoID
    public var offset: CGFloat

    public init(photoID: PhotoID, offset: CGFloat) {
        self.photoID = photoID
        self.offset = offset
    }
}

/// The justified timeline layout (research R1, contracts/timeline-layout.md). Pure: the same input
/// always gives the same frames.
public struct TimelineLayout: Sendable {
    public struct Section: Sendable {
        public var id: String
        public var hasHeader: Bool
        public var headerHeight: CGFloat
        /// Year/month used for scrubber markers (nil for `.all`).
        public var year: Int?
        public var month: Int?
        public var items: [(id: PhotoID, aspect: Double)]

        public init(id: String, hasHeader: Bool, headerHeight: CGFloat, year: Int?, month: Int?, items: [(id: PhotoID, aspect: Double)]) {
            self.id = id
            self.hasHeader = hasHeader
            self.headerHeight = headerHeight
            self.year = year
            self.month = month
            self.items = items
        }
    }

    // contracts/timeline-layout.md constants
    public static let horizontalPadding: CGFloat = 12
    public static let topPadding: CGFloat = 8
    public static let sectionSpacing: CGFloat = 16
    public static let minAspect = 0.4
    public static let maxAspect = 4.0
    public static let maxRowScale: CGFloat = 1.5
    public static func headerHeight(for zoom: ZoomLevel) -> CGFloat {
        switch zoom.grouping {
        case .day, .week: 36
        case .month: 30
        case .year: 34
        }
    }

    /// Builds layout sections from date sections and photo aspect ratios (1.0 when unknown).
    public static func sections(from dateSections: [DateSection], aspects: [PhotoID: Double], zoom: ZoomLevel) -> [Section] {
        dateSections.map { section in
            Section(id: section.id, hasHeader: section.kind != .all, headerHeight: headerHeight(for: zoom),
                    year: section.date?.year, month: section.date?.month,
                    items: section.photoIDs.map { ($0, aspects[$0] ?? 1) })
        }
    }

    public static func compute(sections: [Section], width: CGFloat, zoom: ZoomLevel) -> LayoutResult {
        let rowHeight = CGFloat(zoom.rowHeight)
        let gap = CGFloat(zoom.gap)
        let left = horizontalPadding
        let inner = max(1, width - 2 * horizontalPadding)
        var result = LayoutResult()
        result.width = width
        var y = topPadding
        var lastYear: Int?
        var lastMonth: Int?
        var lastLetter: String?

        for (sectionIndex, section) in sections.enumerated() {
            if sectionIndex > 0 { y += sectionSpacing }
            let sectionStart = y
            // Scrubber markers.
            if let year = section.year {
                if year != lastYear {
                    result.markers.append(.init(label: String(year), kind: .year, y: sectionStart))
                    lastYear = year
                    lastMonth = section.month
                } else if let month = section.month, month != lastMonth {
                    result.markers.append(.init(label: String(month), kind: .month, y: sectionStart))
                    lastMonth = month
                }
            }
            var headerIndex: Int?
            if section.hasHeader {
                headerIndex = result.headers.count
                result.headers.append(.init(id: section.id, frame: CGRect(x: left, y: y, width: inner, height: section.headerHeight), sectionMaxY: 0))
                y += section.headerHeight
            }
            result.sectionItemStart.append(result.items.count)

            var row: [(id: PhotoID, aspect: Double)] = []
            var aspectSum = 0.0
            func place(_ row: [(id: PhotoID, aspect: Double)], height h: CGFloat, fill: Bool, centered: Bool) {
                let start = result.items.count
                var x = left
                if centered, let only = row.first {
                    x = left + (inner - CGFloat(only.aspect) * h) / 2
                }
                for (i, item) in row.enumerated() {
                    var w = CGFloat(item.aspect) * h
                    if fill && i == row.count - 1 { w = left + inner - x }   // pixel-exact right edge
                    let frame = CGRect(x: x, y: y, width: max(1, w), height: h)
                    result.items.append(.init(id: item.id, frame: frame, section: sectionIndex))
                    result.index[item.id] = result.items.count - 1
                    x += w + gap
                }
                result.rows.append(.init(minY: y, maxY: y + h, items: start..<result.items.count))
                y += h + gap
            }
            for item in section.items {
                let aspect = min(max(item.aspect.isFinite && item.aspect > 0 ? item.aspect : 1, minAspect), maxAspect)
                row.append((item.id, aspect))
                aspectSum += aspect
                let natural = CGFloat(aspectSum) * rowHeight + gap * CGFloat(row.count - 1)
                if natural >= inner {
                    var h = (inner - gap * CGFloat(row.count - 1)) / CGFloat(aspectSum)
                    var fill = true
                    var centered = false
                    if row.count == 1 && h > maxRowScale * rowHeight {
                        h = maxRowScale * rowHeight
                        fill = false
                        centered = true
                    }
                    place(row, height: h, fill: fill, centered: centered)
                    row = []
                    aspectSum = 0
                }
            }
            if !row.isEmpty {
                place(row, height: rowHeight, fill: false, centered: false)   // last row: target height, left-aligned
            }
            if !section.items.isEmpty { y -= gap }   // no gap after a section's last row
            if let headerIndex { result.headers[headerIndex].sectionMaxY = y }
            // Letter markers for the single `.all` section.
            if section.year == nil {
                for item in result.items[result.sectionItemStart.last!...] {
                    let letter = String(item.id.prefix(1)).uppercased()
                    if letter != lastLetter {
                        result.markers.append(.init(label: letter, kind: .letter, y: item.frame.minY))
                        lastLetter = letter
                    }
                }
            }
        }
        result.contentHeight = y + topPadding
        return result
    }
}

/// Output of `TimelineLayout` (specs/003 data-model.md LayoutResult).
public struct LayoutResult: Sendable {
    public struct Item: Sendable, Equatable {
        public var id: PhotoID
        public var frame: CGRect
        public var section: Int
    }

    public struct Header: Sendable, Equatable {
        public var id: String
        /// Unpinned position.
        public var frame: CGRect
        /// Bottom of the section's last row (the pinned header never goes below this).
        public var sectionMaxY: CGFloat
    }

    public struct Row: Sendable, Equatable {
        public var minY: CGFloat
        public var maxY: CGFloat
        public var items: Range<Int>
    }

    public struct Marker: Sendable, Equatable {
        public enum Kind: Sendable { case year, month, letter }
        public var label: String
        public var kind: Kind
        public var y: CGFloat
    }

    public var width: CGFloat = 0
    /// In timeline order (data-model.md LayoutResult.itemFrames).
    public var items: [Item] = []
    public var index: [PhotoID: Int] = [:]
    /// data-model.md LayoutResult.headerFrames
    public var headers: [Header] = []
    /// Sorted by y (data-model.md LayoutResult.rows).
    public var rows: [Row] = []
    /// First item index of each section.
    public var sectionItemStart: [Int] = []
    /// data-model.md LayoutResult.contentHeight
    public var contentHeight: CGFloat = 0
    /// Scrubber markers (data-model.md LayoutResult.markers).
    public var markers: [Marker] = []

    public init() {}

    public func frame(of id: PhotoID) -> CGRect? { index[id].map { items[$0].frame } }

    /// Index of the first row whose bottom is below `y` (binary search).
    func firstRow(endingAfter y: CGFloat) -> Int {
        var low = 0, high = rows.count
        while low < high {
            let mid = (low + high) / 2
            if rows[mid].maxY <= y { low = mid + 1 } else { high = mid }
        }
        return low
    }

    /// Item indices whose frames intersect `rect`, found by binary search over rows.
    public func items(in rect: CGRect) -> [Int] {
        var found: [Int] = []
        var r = firstRow(endingAfter: rect.minY)
        while r < rows.count, rows[r].minY < rect.maxY {
            for i in rows[r].items where items[i].frame.intersects(rect) { found.append(i) }
            r += 1
        }
        return found
    }

    /// The photo at (or just below) content `y`, with `offset = y − its top`.
    public func position(at y: CGFloat) -> TimelinePosition? {
        let r = firstRow(endingAfter: y)
        guard r < rows.count, let first = rows[r].items.first else { return items.last.map { TimelinePosition(photoID: $0.id, offset: 0) } }
        return TimelinePosition(photoID: items[first].id, offset: y - items[first].frame.minY)
    }

    /// The photo whose frame contains `point` (for pinch anchoring), else the nearest row's first.
    public func position(at point: CGPoint) -> TimelinePosition? {
        let r = firstRow(endingAfter: point.y)
        guard r < rows.count else { return position(at: point.y) }
        let hit = rows[r].items.first { items[$0].frame.minX <= point.x && point.x <= items[$0].frame.maxX } ?? rows[r].items.first!
        return TimelinePosition(photoID: items[hit].id, offset: point.y - items[hit].frame.minY)
    }

    /// Content `y` that puts the position's photo back at the same distance from the reference line.
    public func offset(for position: TimelinePosition) -> CGFloat? {
        guard let frame = frame(of: position.photoID) else { return nil }
        return frame.minY + min(position.offset, frame.height)
    }

    /// Header frame pinned to the top of the view while its section is scrolled through (FR-006).
    public func pinnedHeaderFrame(_ headerIndex: Int, scrollY: CGFloat) -> CGRect {
        let header = headers[headerIndex]
        var frame = header.frame
        let maxY = header.sectionMaxY - frame.height
        frame.origin.y = min(max(frame.minY, scrollY), max(frame.minY, maxY))
        return frame
    }
}
