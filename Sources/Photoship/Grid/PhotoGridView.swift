import AppKit
import PhotoshipCore
import SwiftUI

/// The timeline gallery (specs/003): an NSCollectionView with a justified, date-sectioned layout,
/// pinned headings, zoom levels, a scrubber and check-circle selection. Recycling, prefetch and
/// the thumbnail pipeline are unchanged from feature 001.
struct PhotoGridView: NSViewRepresentable {
    struct Input: Equatable {
        var folder: URL?
        var photos: [Photo]
        var sections: [DateSection]
        var zoomLevel: ZoomLevel
        var assignments: [PhotoID: StyleAssignment]
        var styleNames: [StyleID: String]
        var selection: Set<PhotoID>
        var focusedPhotoID: PhotoID?
        var isActive: Bool
        var isDimmed: Bool
    }

    let input: Input
    let model: AppModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> TimelineContainerView {
        let container = TimelineContainerView()
        context.coordinator.attach(container)
        return container
    }

    func updateNSView(_ container: TimelineContainerView, context: Context) {
        context.coordinator.update(input)
    }

    @MainActor
    final class Coordinator: NSObject, NSCollectionViewDelegate, NSCollectionViewPrefetching {
        let model: AppModel
        private weak var container: TimelineContainerView?
        private var collection: GridCollectionView? { container?.collection }
        private var layout: TimelineCollectionLayout? { container?.layout }
        private var dataSource: NSCollectionViewDiffableDataSource<String, PhotoID>?
        private var input: Input?
        private var photosByID: [PhotoID: Photo] = [:]
        private var sectionsByID: [String: DateSection] = [:]
        private var applyingSelection = false
        /// Set by a pinch: keep this photo under the pointer through the next re-layout (FR-010).
        private var pendingAnchor: (position: TimelinePosition, viewOffset: CGFloat)?

        init(model: AppModel) { self.model = model }

        func attach(_ container: TimelineContainerView) {
            self.container = container
            let collection = container.collection
            collection.delegate = self
            collection.prefetchDataSource = self
            collection.onOpen = { [weak self] id in self?.model.openViewer(id) }
            collection.onDoubleClick = { [weak self] id in self?.model.openStyleGrid(id) }
            collection.onClearSelection = { [weak self] in self?.model.selection = [] }
            collection.photoID = { [weak self] indexPath in self?.dataSource?.itemIdentifier(for: indexPath) }
            collection.isSelectionMode = { [weak self] in self?.model.isSelectionMode ?? false }
            collection.onToggle = { [weak self] id in self?.model.toggleSelection(id) }
            collection.onExtend = { [weak self] id in self?.model.extendSelection(to: id) }
            collection.onZoomStep = { [weak self] step, point in self?.zoom(step: step, around: point) }
            collection.onArrow = { [weak self] direction, extend in self?.moveFocus(direction, extend: extend) }
            collection.contextMenu = { [weak self] id in self?.contextMenu(for: id) }
            collection.onDelete = { [weak self] in self?.model.moveToTrash() }

            dataSource = NSCollectionViewDiffableDataSource<String, PhotoID>(collectionView: collection) { [weak self] collection, indexPath, id in
                let item = collection.makeItem(withIdentifier: PhotoGridItem.identifier, for: indexPath)
                if let self, let gridItem = item as? PhotoGridItem { self.configure(gridItem, id) }
                return item
            }
            dataSource?.supplementaryViewProvider = { [weak self] collection, kind, indexPath in
                // Only SectionHeaderView is registered for this kind.
                let header = collection.makeSupplementaryView(ofKind: kind, withIdentifier: SectionHeaderView.identifier, for: indexPath) as! SectionHeaderView
                self?.configure(header, section: indexPath.section)
                return header
            }

            container.layout.onRelayout = { [weak self] result in self?.updateScrubber(result) }
            container.scrubber.labelForContentY = { [weak self] y in self?.scrubberLabel(at: y) }
            container.scrubber.onScrub = { [weak self] y in self?.scroll(toContentY: y) }
            container.onScroll = { [weak self] in self?.updateScrubberPosition() }
        }

        // MARK: Configuration

        /// Thumbnail pixel size for the zoom level: 1.5 × row height × backing scale, capped at 512.
        private var pixelSize: Int {
            let scale = collection?.window?.backingScaleFactor ?? 2
            let rowHeight = input?.zoomLevel.rowHeight ?? 180
            return ThumbnailService.pixelSize(forTilePoints: rowHeight * 1.5, scale: scale)
        }

        private func configure(_ item: PhotoGridItem, _ id: PhotoID) {
            guard let input, let folder = input.folder, let photo = photosByID[id] else { return }
            let assignment = input.assignments[id]
            item.configure(.init(
                photo: photo, folder: folder, pixelSize: pixelSize, assignment: assignment,
                styleName: assignment.flatMap { input.styleNames[$0.styleID] },
                showChip: input.zoomLevel.rowHeight >= 100,   // no room for the style chip on the smallest thumbnails
                selectionMode: !input.selection.isEmpty,
                thumbnails: model.thumbnails,
                onImageShown: { [weak self] in self?.model.noteFirstTileShown() }
            ))
        }

        private func configure(_ header: SectionHeaderView, section index: Int) {
            guard let input, input.sections.indices.contains(index) else { return }
            let section = input.sections[index]
            header.configure(section: section,
                             state: TimelineSelection.state(of: section.photoIDs, selection: input.selection),
                             selectionMode: !input.selection.isEmpty) { [weak self] id in self?.model.toggleSection(id) }
        }

        // MARK: Updates

        func update(_ new: Input) {
            guard let collection, let layout, let dataSource else { return }
            let old = input
            let newByID = Dictionary(new.photos.map { ($0.fileName, $0) }, uniquingKeysWith: { a, _ in a })

            let structureChanged = old?.sections.map(\.id) != new.sections.map(\.id)
                || old?.sections.map(\.photoIDs) != new.sections.map(\.photoIDs)
                || old?.zoomLevel != new.zoomLevel || old?.folder != new.folder
            var changed: [PhotoID] = []
            if let old, old.folder == new.folder {
                for photo in new.photos where photosByID[photo.fileName] != photo || old.assignments[photo.fileName] != new.assignments[photo.fileName] {
                    changed.append(photo.fileName)
                }
                if old.styleNames != new.styleNames { changed = new.photos.map(\.fileName) }
            }

            // Keep the user's place across re-layouts (research R4, R8).
            var anchor: (position: TimelinePosition, viewOffset: CGFloat)?
            if structureChanged, old?.folder == new.folder, old != nil {
                anchor = pendingAnchor ?? layout.result.position(at: collection.visibleRect.minY).map { ($0, 0) }
            }
            pendingAnchor = nil

            input = new
            photosByID = newByID
            sectionsByID = Dictionary(uniqueKeysWithValues: new.sections.map { ($0.id, $0) })

            if structureChanged || !changed.isEmpty {
                if structureChanged {
                    let aspects = Dictionary(uniqueKeysWithValues: new.photos.map { photo -> (PhotoID, Double) in
                        (photo.fileName, photo.pixelWidth > 0 && photo.pixelHeight > 0 ? Double(photo.pixelWidth) / Double(photo.pixelHeight) : 1)
                    })
                    layout.setContent(sections: new.sections, aspects: aspects, zoom: new.zoomLevel)
                }
                var snapshot = NSDiffableDataSourceSnapshot<String, PhotoID>()
                for section in new.sections {
                    snapshot.appendSections([section.id])
                    snapshot.appendItems(section.photoIDs, toSection: section.id)
                }
                let existing = Set(dataSource.snapshot().itemIdentifiers)
                let reload = changed.filter { existing.contains($0) }
                if !reload.isEmpty { snapshot.reloadItems(reload) }
                dataSource.apply(snapshot, animatingDifferences: false)
                if structureChanged { updateMemoryBudget() }
            }

            if let anchor {
                layout.recomputeIfNeeded()
                if let y = layout.result.offset(for: anchor.position) {
                    scroll(toContentY: y - anchor.viewOffset)
                }
            } else if structureChanged, old?.folder != new.folder {
                scroll(toContentY: 0)
            }

            collection.alphaValue = new.isDimmed ? 0.45 : 1
            syncSelection(to: new.selection)
            if old?.selection != new.selection || old?.selection.isEmpty != new.selection.isEmpty {
                refreshSelectionDecorations()
            }

            if new.isActive, let focused = new.focusedPhotoID, old?.focusedPhotoID != focused || old?.isActive == false {
                scrollIntoView(focused)
                DispatchQueue.main.async { [weak self] in self?.model.focusedPhotoID = nil }
            }
            if new.isActive, old?.isActive != true {
                DispatchQueue.main.async { collection.window?.makeFirstResponder(collection) }
            }
        }

        /// Circles on visible items and headers follow selection mode (FR-013 to FR-015).
        private func refreshSelectionDecorations() {
            guard let collection, let input else { return }
            let mode = !input.selection.isEmpty
            for item in collection.visibleItems() {
                (item as? PhotoGridItem)?.setSelectionMode(mode)
            }
            for indexPath in collection.indexPathsForVisibleSupplementaryElements(ofKind: TimelineCollectionLayout.headerKind) {
                if let header = collection.supplementaryView(forElementKind: TimelineCollectionLayout.headerKind, at: indexPath) as? SectionHeaderView {
                    configure(header, section: indexPath.section)
                }
            }
        }

        /// About 3 screens of thumbnails in memory (001 research R5).
        private func updateMemoryBudget() {
            guard let collection, let input else { return }
            let visible = collection.enclosingScrollView?.contentSize ?? NSSize(width: 1400, height: 900)
            let rowHeight = input.zoomLevel.rowHeight
            let tiles = Int((visible.width / (rowHeight * 1.2)).rounded(.up) * (visible.height / rowHeight).rounded(.up))
            let bytesPerTile = pixelSize * pixelSize * 3
            model.thumbnails.setMemoryCostLimit(max(64 * 1024 * 1024, tiles * 3 * bytesPerTile))
        }

        // MARK: Scrolling

        func scroll(toContentY y: CGFloat) {
            guard let collection, let clip = collection.enclosingScrollView?.contentView else { return }
            let maxY = max(0, collection.frame.height - clip.bounds.height)
            clip.scroll(to: NSPoint(x: 0, y: min(max(0, y), maxY)))
            collection.enclosingScrollView?.reflectScrolledClipView(clip)
            updateScrubberPosition()
        }

        private func scrollIntoView(_ id: PhotoID) {
            guard let collection, let frame = layout?.result.frame(of: id) else { return }
            let visible = collection.visibleRect
            if !visible.contains(frame) {
                scroll(toContentY: frame.midY - visible.height / 2)
            }
        }

        // MARK: Zoom (research R4)

        private func zoom(step: Int, around point: NSPoint?) {
            guard let collection, let layout, let current = input?.zoomLevel else { return }
            let target = step > 0 ? current.zoomedIn : current.zoomedOut
            guard let target else { return }
            if let point, let position = layout.result.position(at: CGPoint(x: point.x, y: point.y)) {
                pendingAnchor = (position, point.y - collection.visibleRect.minY)
            }
            model.setZoomLevel(target)
        }

        // MARK: Keyboard (FR-017)

        private func moveFocus(_ direction: GridCollectionView.Direction, extend: Bool) {
            guard let layout, !layout.result.items.isEmpty else { return }
            let result = layout.result
            let current = model.selectionAnchor.flatMap { result.index[$0] }
                ?? model.selection.compactMap { result.index[$0] }.min()
            guard let current else {
                select(result.items[result.items(in: collection?.visibleRect ?? .zero).first ?? 0].id, extend: false)
                return
            }
            var target = current
            switch direction {
            case .left: target = max(0, current - 1)
            case .right: target = min(result.items.count - 1, current + 1)
            case .up, .down:
                guard let row = result.rows.firstIndex(where: { $0.items.contains(current) }) else { return }
                let next = direction == .up ? row - 1 : row + 1
                guard result.rows.indices.contains(next) else { return }
                let midX = result.items[current].frame.midX
                target = result.rows[next].items.min { abs(result.items[$0].frame.midX - midX) < abs(result.items[$1].frame.midX - midX) } ?? current
            }
            select(result.items[target].id, extend: extend)
        }

        private func select(_ id: PhotoID, extend: Bool) {
            if extend, model.selectionAnchor != nil {
                let anchor = model.selectionAnchor!
                model.selection = Set(TimelineSelection.range(from: anchor, to: id, in: model.timelineOrder))
                model.selectionAnchor = anchor
            } else {
                model.selection = [id]
                model.selectionAnchor = id
            }
            scrollIntoView(id)
        }

        // MARK: Scrubber (research R5)

        private func updateScrubber(_ result: LayoutResult) {
            guard let container else { return }
            let distinct = result.markers.filter { $0.kind != .letter }.count >= 2 || result.markers.filter { $0.kind == .letter }.count >= 2
            container.setScrubberVisible(distinct)
            container.scrubber.markers = result.markers
            container.scrubber.contentHeight = result.contentHeight
            updateScrubberPosition()
        }

        private func updateScrubberPosition() {
            guard let collection, let container else { return }
            let visible = collection.visibleRect
            container.scrubber.visibleRange = (visible.minY, visible.height)
        }

        private func scrubberLabel(at y: CGFloat) -> String? {
            guard let input, let result = layout?.result, let position = result.position(at: y),
                  let index = result.index[position.photoID] else { return nil }
            let section = input.sections[result.items[index].section]
            if section.kind == .all { return String(position.photoID.prefix(1)).uppercased() }
            guard let date = section.date, let year = date.year, let month = date.month else { return section.title }
            return TimelineGrouping.title(for: DateComponents(year: year, month: month), month: true, currentYear: 0, locale: .current)
        }

        // MARK: Context menu

        /// Right-clicking a selected photo acts on the whole selection; right-clicking any other
        /// photo selects just that one first, as in Finder.
        func contextMenu(for id: PhotoID) -> NSMenu {
            if !model.selection.contains(id) { model.selection = [id] }
            let targets = model.selection
            let styled = targets.filter { model.assignments[$0] != nil }
            let menu = NSMenu()
            menu.autoenablesItems = false
            menu.addItem(ClosureMenuItem("Open") { [weak self] in self?.model.openViewer(id) })
            let tryAll = ClosureMenuItem("Try All Styles…") { [weak self] in self?.model.openStyleGrid(id) }
            tryAll.isEnabled = targets.count == 1 && model.photo(id)?.loadState != .unreadable
            menu.addItem(tryAll)
            menu.addItem(.separator())
            let title = styled.count > 1 ? "Clear Style from \(styled.count) Photos" : "Clear Style"
            let clear = ClosureMenuItem(title) { [weak self] in self?.model.removeStyle(from: styled) }
            clear.isEnabled = !styled.isEmpty
            menu.addItem(clear)
            menu.addItem(.separator())
            let export = ClosureMenuItem(targets.count > 1 ? "Export \(targets.count) Photos…" : "Export…") { [weak self] in self?.model.beginExport() }
            export.isEnabled = model.canExport
            menu.addItem(export)
            menu.addItem(.separator())
            menu.addItem(ClosureMenuItem(targets.count > 1 ? "Move \(targets.count) Photos to Trash…" : "Move to Trash…") { [weak self] in
                self?.model.moveToTrash(targets)
            })
            return menu
        }

        // MARK: Selection sync

        private func syncSelection(to selection: Set<PhotoID>) {
            guard let collection, let dataSource else { return }
            let current = Set(collection.selectionIndexPaths.compactMap { dataSource.itemIdentifier(for: $0) })
            guard current != selection else { return }
            applyingSelection = true
            collection.selectionIndexPaths = Set(selection.compactMap { dataSource.indexPath(for: $0) })
            applyingSelection = false
        }

        private func pushSelection(anchor indexPaths: Set<IndexPath>) {
            guard !applyingSelection, let collection, let dataSource else { return }
            model.selection = Set(collection.selectionIndexPaths.compactMap { dataSource.itemIdentifier(for: $0) })
            if let id = indexPaths.first.flatMap({ dataSource.itemIdentifier(for: $0) }), model.selection.contains(id) {
                model.selectionAnchor = id
            }
        }

        // MARK: NSCollectionViewDelegate

        func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) { pushSelection(anchor: indexPaths) }
        func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) { pushSelection(anchor: []) }

        // MARK: Prefetching

        func collectionView(_ collectionView: NSCollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
            guard let folder = input?.folder else { return }
            let photos = indexPaths.compactMap { dataSource?.itemIdentifier(for: $0) }.compactMap { photosByID[$0] }
                .filter { $0.loadState != .unreadable }
            model.thumbnails.prefetch(photos, in: folder, maxPixelSize: pixelSize)
        }

        func collectionView(_ collectionView: NSCollectionView, cancelPrefetchingForItemsAt indexPaths: [IndexPath]) {
            let photos = indexPaths.compactMap { dataSource?.itemIdentifier(for: $0) }.compactMap { photosByID[$0] }
            model.thumbnails.cancelPrefetch(photos, maxPixelSize: pixelSize)
        }
    }
}

/// Scroll view + collection view + scrubber overlay + hover bubble.
final class TimelineContainerView: NSView {
    let scrollView = NSScrollView()
    let collection = GridCollectionView()
    let layout = TimelineCollectionLayout()
    let scrubber = TimelineScrubber()
    private let bubble = NSTextField(labelWithString: "")
    var onScroll: (() -> Void)?
    private var scrubberVisible = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        collection.collectionViewLayout = layout
        collection.isSelectable = true
        collection.allowsMultipleSelection = true
        collection.allowsEmptySelection = true
        collection.backgroundColors = [.clear]
        collection.register(PhotoGridItem.self, forItemWithIdentifier: PhotoGridItem.identifier)
        collection.register(SectionHeaderView.self, forSupplementaryViewOfKind: TimelineCollectionLayout.headerKind,
                            withIdentifier: SectionHeaderView.identifier)
        collection.setAccessibilityLabel("Photos")

        scrollView.documentView = collection
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.automaticallyAdjustsContentInsets = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        scrubber.translatesAutoresizingMaskIntoConstraints = false
        scrubber.isHidden = true
        addSubview(scrubber)

        bubble.font = .systemFont(ofSize: 12, weight: .semibold)
        bubble.textColor = .white
        bubble.drawsBackground = true
        bubble.backgroundColor = NSColor.black.withAlphaComponent(0.75)
        bubble.isBordered = false
        bubble.wantsLayer = true
        bubble.layer?.cornerRadius = 5
        bubble.alignment = .center
        bubble.isHidden = true
        addSubview(bubble)

        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            scrubber.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrubber.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            scrubber.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            scrubber.widthAnchor.constraint(equalToConstant: TimelineScrubber.width),
        ])

        scrubber.onHover = { [weak self] label, y in self?.showBubble(label, at: y) }
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scrollView.contentView, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onScroll?() }
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    func setScrubberVisible(_ visible: Bool) {
        guard visible != scrubberVisible else { return }
        scrubberVisible = visible
        scrubber.isHidden = !visible
        // Called from inside a layout pass; invalidating there is ignored, so apply the gutter on
        // the next turn of the run loop.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.layout.trailingInset = visible ? TimelineScrubber.width : 0
        }
    }

    private func showBubble(_ label: String?, at y: CGFloat) {
        guard let label else {
            bubble.isHidden = true
            return
        }
        bubble.stringValue = "  \(label)  "
        bubble.sizeToFit()
        let scrubberFrame = scrubber.frame
        bubble.frame.origin = NSPoint(x: scrubberFrame.minX - bubble.frame.width - 6,
                                      y: min(max(scrubberFrame.minY + y - bubble.frame.height / 2, 4), bounds.height - bubble.frame.height - 4))
        bubble.isHidden = false
    }
}

/// Click, keyboard and pinch handling for the timeline (contracts/ui-commands-delta.md#grid-interaction).
final class GridCollectionView: NSCollectionView {
    enum Direction { case left, right, up, down }

    var onOpen: ((PhotoID) -> Void)?
    /// Double-click: open the style grid window for the photo.
    var onDoubleClick: ((PhotoID) -> Void)?
    var onClearSelection: (() -> Void)?
    var photoID: ((IndexPath) -> PhotoID?)?
    var isSelectionMode: (() -> Bool)?
    var onToggle: ((PhotoID) -> Void)?
    var onExtend: ((PhotoID) -> Void)?
    /// +1 zoom in / −1 zoom out, with the pointer location in content coordinates.
    var onZoomStep: ((Int, NSPoint?) -> Void)?
    var onArrow: ((Direction, Bool) -> Void)?
    var onDelete: (() -> Void)?
    /// Right-click (or Control-click) on a photo.
    var contextMenu: ((PhotoID) -> NSMenu?)?

    private var magnification: CGFloat = 0
    /// A single click waits one double-click interval so a second click can turn it into a double-click.
    private var pendingOpen: DispatchWorkItem?
    static let pinchStep: CGFloat = 0.35

    override var acceptsFirstResponder: Bool { true }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        guard let indexPath = indexPathForItem(at: point), let id = photoID?(indexPath) else { return nil }
        pendingOpen?.cancel()
        pendingOpen = nil
        return contextMenu?(id)
    }

    override func keyDown(with event: NSEvent) {
        let extend = event.modifierFlags.contains(.shift)
        switch event.keyCode {
        case 36, 76, 49: // Return, Enter, Space
            if let id = selectionIndexPaths.sorted().first.flatMap({ photoID?($0) }) {
                onOpen?(id)
                return
            }
        case 51, 117: // Delete, Forward Delete: move the selection to the Trash
            if !selectionIndexPaths.isEmpty { onDelete?(); return }
        case 53: // Esc
            deselectAll(nil)
            onClearSelection?()
            return
        case 123: onArrow?(.left, extend); return
        case 124: onArrow?(.right, extend); return
        case 125: onArrow?(.down, extend); return
        case 126: onArrow?(.up, extend); return
        default:
            break
        }
        super.keyDown(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        // Control-click opens the context menu, like a right-click.
        if event.modifierFlags.contains(.control) {
            if let menu = menu(for: event) { NSMenu.popUpContextMenu(menu, with: event, for: self) }
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        guard let indexPath = indexPathForItem(at: point), let id = photoID?(indexPath) else {
            super.mouseDown(with: event)   // empty space: rubber band / deselect
            return
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.clickCount >= 2 {
            pendingOpen?.cancel()
            pendingOpen = nil
            if !(isSelectionMode?() ?? false), flags.isEmpty {
                onDoubleClick?(id)
            }
            return
        }
        if let item = item(at: indexPath) as? PhotoGridItem, item.circleHit(point, in: self) {
            onToggle?(id)
            return
        }
        if flags.contains(.command) {
            super.mouseDown(with: event)   // native toggle (001)
            return
        }
        let selecting = isSelectionMode?() ?? false
        if flags.contains(.shift) {
            if selecting { onExtend?(id) } else { super.mouseDown(with: event) }
            return
        }
        if selecting {
            onToggle?(id)
        } else {
            // Nothing selected: a click opens the photo (003 US3 scenario 1), after the
            // double-click interval so a double-click can open the style grid instead.
            pendingOpen?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.pendingOpen = nil
                self?.onOpen?(id)
            }
            pendingOpen = work
            DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: work)
        }
    }

    override func magnify(with event: NSEvent) {
        magnification += event.magnification
        let point = convert(event.locationInWindow, from: nil)
        if magnification >= Self.pinchStep {
            magnification = 0
            onZoomStep?(1, point)
        } else if magnification <= -Self.pinchStep {
            magnification = 0
            onZoomStep?(-1, point)
        }
        if event.phase == .ended || event.phase == .cancelled { magnification = 0 }
    }
}

/// A menu item that runs a closure (keeps context menus free of selector plumbing).
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func run() { handler() }
}
