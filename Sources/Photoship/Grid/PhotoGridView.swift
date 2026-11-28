import AppKit
import PhotoshipCore
import SwiftUI

/// The thumbnail grid: an NSCollectionView with recycling, prefetch and native multi-selection
/// (research R7, contracts/ui-commands.md#mouse-selection-in-the-grid-fr-018).
struct PhotoGridView: NSViewRepresentable {
    struct Input: Equatable {
        var folder: URL?
        var photos: [Photo]
        var thumbnailSize: ThumbnailSize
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

    func makeNSView(context: Context) -> NSScrollView {
        let collection = GridCollectionView()
        let layout = NSCollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 8
        layout.minimumLineSpacing = 8
        layout.sectionInset = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        collection.collectionViewLayout = layout
        collection.isSelectable = true
        collection.allowsMultipleSelection = true
        collection.allowsEmptySelection = true
        collection.backgroundColors = [.clear]
        collection.register(PhotoGridItem.self, forItemWithIdentifier: PhotoGridItem.identifier)
        collection.setAccessibilityLabel("Photos")

        let scroll = NSScrollView()
        scroll.documentView = collection
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = true

        context.coordinator.attach(collection)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.update(input)
    }

    @MainActor
    final class Coordinator: NSObject, NSCollectionViewDelegate, NSCollectionViewPrefetching {
        let model: AppModel
        private weak var collection: GridCollectionView?
        private var dataSource: NSCollectionViewDiffableDataSource<Int, PhotoID>?
        private var input: Input?
        private var photosByID: [PhotoID: Photo] = [:]
        private var applyingSelection = false

        init(model: AppModel) { self.model = model }

        func attach(_ collection: GridCollectionView) {
            self.collection = collection
            collection.delegate = self
            collection.prefetchDataSource = self
            collection.onOpen = { [weak self] id in self?.model.openViewer(id) }
            collection.onClearSelection = { [weak self] in self?.model.selection = [] }
            collection.photoID = { [weak self] indexPath in self?.dataSource?.itemIdentifier(for: indexPath) }
            dataSource = NSCollectionViewDiffableDataSource<Int, PhotoID>(collectionView: collection) { [weak self] collection, indexPath, id in
                let item = collection.makeItem(withIdentifier: PhotoGridItem.identifier, for: indexPath)
                if let self, let gridItem = item as? PhotoGridItem { self.configure(gridItem, id) }
                return item
            }
        }

        private var pixelSize: Int {
            let scale = collection?.window?.backingScaleFactor ?? 2
            return ThumbnailService.pixelSize(forTilePoints: input?.thumbnailSize.points ?? 192, scale: scale)
        }

        private func configure(_ item: PhotoGridItem, _ id: PhotoID) {
            guard let input, let folder = input.folder, let photo = photosByID[id] else { return }
            let assignment = input.assignments[id]
            item.configure(.init(
                photo: photo, folder: folder, pixelSize: pixelSize, assignment: assignment,
                styleName: assignment.flatMap { input.styleNames[$0.styleID] },
                thumbnails: model.thumbnails,
                onImageShown: { [weak self] in self?.model.noteFirstTileShown() }
            ))
        }

        func update(_ new: Input) {
            guard let collection, let dataSource else { return }
            let old = input
            input = new
            let newByID = Dictionary(new.photos.map { ($0.fileName, $0) }, uniquingKeysWith: { a, _ in a })

            if old?.thumbnailSize != new.thumbnailSize, let layout = collection.collectionViewLayout as? NSCollectionViewFlowLayout {
                layout.itemSize = NSSize(width: new.thumbnailSize.points, height: new.thumbnailSize.points)
                updateMemoryBudget()
            }

            let ids = new.photos.map(\.fileName)
            let structureChanged = old?.photos.map(\.fileName) != ids || old?.folder != new.folder
            var changed: [PhotoID] = []
            if let old {
                for id in ids {
                    if photosByID[id] != newByID[id] || old.assignments[id] != new.assignments[id] { changed.append(id) }
                }
                if old.thumbnailSize != new.thumbnailSize || old.styleNames != new.styleNames { changed = ids }
            }
            photosByID = newByID

            if structureChanged || !changed.isEmpty {
                var snapshot = NSDiffableDataSourceSnapshot<Int, PhotoID>()
                snapshot.appendSections([0])
                snapshot.appendItems(ids)
                let existing = Set(dataSource.snapshot().itemIdentifiers)
                let reload = changed.filter { existing.contains($0) }
                if !reload.isEmpty { snapshot.reloadItems(reload) }
                dataSource.apply(snapshot, animatingDifferences: false)
            }

            collection.alphaValue = new.isDimmed ? 0.45 : 1
            syncSelection(to: new.selection)

            if new.isActive, let focused = new.focusedPhotoID, old?.focusedPhotoID != focused || old?.isActive == false,
               let indexPath = dataSource.indexPath(for: focused) {
                collection.scrollToItems(at: [indexPath], scrollPosition: .centeredVertically)
                DispatchQueue.main.async { [weak self] in self?.model.focusedPhotoID = nil }
            }
            if new.isActive, old?.isActive != true {
                DispatchQueue.main.async { collection.window?.makeFirstResponder(collection) }
            }
        }

        /// About 3 screens of tiles in memory (research R5).
        private func updateMemoryBudget() {
            guard let collection, let input else { return }
            let visible = collection.enclosingScrollView?.contentSize ?? NSSize(width: 1400, height: 900)
            let tile = input.thumbnailSize.points + 8
            let tiles = Int((visible.width / tile).rounded(.up) * (visible.height / tile).rounded(.up))
            let bytesPerTile = pixelSize * pixelSize * 4
            model.thumbnails.setMemoryCostLimit(max(64 * 1024 * 1024, tiles * 3 * bytesPerTile))
        }

        private func syncSelection(to selection: Set<PhotoID>) {
            guard let collection, let dataSource else { return }
            let current = Set(collection.selectionIndexPaths.compactMap { dataSource.itemIdentifier(for: $0) })
            guard current != selection else { return }
            applyingSelection = true
            collection.selectionIndexPaths = Set(selection.compactMap { dataSource.indexPath(for: $0) })
            applyingSelection = false
        }

        private func pushSelection() {
            guard !applyingSelection, let collection, let dataSource else { return }
            model.selection = Set(collection.selectionIndexPaths.compactMap { dataSource.itemIdentifier(for: $0) })
        }

        // MARK: NSCollectionViewDelegate

        func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) { pushSelection() }
        func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) { pushSelection() }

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

/// Adds keyboard and double-click handling to NSCollectionView.
final class GridCollectionView: NSCollectionView {
    var onOpen: ((PhotoID) -> Void)?
    var onClearSelection: (() -> Void)?
    var photoID: ((IndexPath) -> PhotoID?)?

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76, 49: // Return, Enter, Space
            if let first = selectionIndexPaths.sorted().first, let id = photoID?(first) {
                onOpen?(id)
                return
            }
        case 53: // Esc
            deselectAll(nil)
            onClearSelection?()
            return
        default:
            break
        }
        super.keyDown(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if event.clickCount == 2 {
            let point = convert(event.locationInWindow, from: nil)
            if let indexPath = indexPathForItem(at: point), let id = photoID?(indexPath) {
                onOpen?(id)
            }
        }
    }
}
