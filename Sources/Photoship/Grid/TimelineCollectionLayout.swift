import AppKit
import PhotoshipCore

/// An `NSCollectionViewLayout` that renders `TimelineLayout`'s justified frames, with section
/// headers pinned while their section scrolls (specs/003 research R2, FR-006).
@MainActor
final class TimelineCollectionLayout: NSCollectionViewLayout {
    static let headerKind = NSCollectionView.elementKindSectionHeader

    private(set) var sections: [DateSection] = []
    private var aspects: [PhotoID: Double] = [:]
    private(set) var zoom: ZoomLevel = .medium
    /// Width kept free on the right for the scrubber.
    var trailingInset: CGFloat = 0 {
        didSet { if trailingInset != oldValue { dirty = true; invalidateLayout() } }
    }

    private(set) var result = LayoutResult()
    private var dirty = true
    private var computedWidth: CGFloat = -1
    /// Called after a recompute (for the scrubber and the coordinator).
    var onRelayout: ((LayoutResult) -> Void)?

    func setContent(sections: [DateSection], aspects: [PhotoID: Double], zoom: ZoomLevel) {
        self.sections = sections
        self.aspects = aspects
        self.zoom = zoom
        dirty = true
        invalidateLayout()
    }

    private var availableWidth: CGFloat {
        let width = collectionView?.enclosingScrollView?.contentView.bounds.width ?? collectionView?.bounds.width ?? 800
        return max(200, width - trailingInset)
    }

    /// Recomputes when the content or width changed. On a width-only change, the photo at the top
    /// of the view is kept in view (FR-005).
    func recomputeIfNeeded() {
        let width = availableWidth
        guard dirty || abs(width - computedWidth) > 0.5 else { return }
        let widthOnly = !dirty && computedWidth > 0
        let anchor = widthOnly ? collectionView.flatMap { result.position(at: $0.visibleRect.minY) } : nil
        result = TimelineLayout.compute(sections: TimelineLayout.sections(from: sections, aspects: aspects, zoom: zoom),
                                        width: width, zoom: zoom)
        dirty = false
        computedWidth = width
        onRelayout?(result)
        if let anchor, let y = result.offset(for: anchor), let collectionView {
            DispatchQueue.main.async { collectionView.scroll(NSPoint(x: 0, y: max(0, y))) }
        }
    }

    override func prepare() {
        super.prepare()
        recomputeIfNeeded()
    }

    override var collectionViewContentSize: NSSize {
        NSSize(width: availableWidth + trailingInset, height: result.contentHeight)
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: NSRect) -> Bool {
        // Re-pin headers on scroll; a width change also recomputes in prepare().
        true
    }

    override func layoutAttributesForElements(in rect: NSRect) -> [NSCollectionViewLayoutAttributes] {
        var attributes = result.items(in: rect).compactMap(itemAttributes(flat:))
        let scrollY = collectionView?.visibleRect.minY ?? 0
        for (index, header) in result.headers.enumerated()
        where header.frame.minY <= rect.maxY && header.sectionMaxY >= rect.minY {
            attributes.append(headerAttributes(index, scrollY: scrollY))
        }
        return attributes
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> NSCollectionViewLayoutAttributes? {
        guard indexPath.section < result.sectionItemStart.count else { return nil }
        return itemAttributes(flat: result.sectionItemStart[indexPath.section] + indexPath.item)
    }

    override func layoutAttributesForSupplementaryView(ofKind elementKind: NSCollectionView.SupplementaryElementKind,
                                                       at indexPath: IndexPath) -> NSCollectionViewLayoutAttributes? {
        guard elementKind == Self.headerKind, indexPath.section < result.headers.count else { return nil }
        return headerAttributes(indexPath.section, scrollY: collectionView?.visibleRect.minY ?? 0)
    }

    private func itemAttributes(flat index: Int) -> NSCollectionViewLayoutAttributes? {
        guard result.items.indices.contains(index) else { return nil }
        let item = result.items[index]
        let attributes = NSCollectionViewLayoutAttributes(forItemWith: IndexPath(item: index - result.sectionItemStart[item.section], section: item.section))
        attributes.frame = item.frame
        return attributes
    }

    private func headerAttributes(_ index: Int, scrollY: CGFloat) -> NSCollectionViewLayoutAttributes {
        let attributes = TimelineHeaderAttributes(forSupplementaryViewOfKind: Self.headerKind, with: IndexPath(item: 0, section: index))
        attributes.frame = result.pinnedHeaderFrame(index, scrollY: scrollY)
        // Pinned = pushed down from its place, so photos scroll beneath it.
        attributes.isPinned = attributes.frame.minY > result.headers[index].frame.minY
        attributes.zIndex = 10
        return attributes
    }

    // MARK: Geometry helpers for the coordinator

    func indexPath(forFlat index: Int) -> IndexPath? {
        guard result.items.indices.contains(index) else { return nil }
        let item = result.items[index]
        return IndexPath(item: index - result.sectionItemStart[item.section], section: item.section)
    }

    func flatIndex(for indexPath: IndexPath) -> Int? {
        guard indexPath.section < result.sectionItemStart.count else { return nil }
        return result.sectionItemStart[indexPath.section] + indexPath.item
    }
}

/// Header attributes that also say whether the heading is pinned over scrolled photos, so the
/// heading shows a backdrop only then (between sections it sits directly on the grid).
final class TimelineHeaderAttributes: NSCollectionViewLayoutAttributes {
    var isPinned = false

    override func copy(with zone: NSZone? = nil) -> Any {
        let copy = super.copy(with: zone)
        (copy as? TimelineHeaderAttributes)?.isPinned = isPinned
        return copy
    }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? TimelineHeaderAttributes, other.isPinned == isPinned else { return false }
        return super.isEqual(object)
    }
}
