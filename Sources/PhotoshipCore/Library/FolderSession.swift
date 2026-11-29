import Foundation

/// One open folder: scanning, metadata (reusing the cached index), sorting, and live updates.
/// Availability follows the data-model.md PhotoFolder.availability state machine.
public actor FolderSession {
    public struct Snapshot: Sendable {
        public var availability: FolderAvailability
        public var photos: [Photo]
        public var sortOrder: PhotoSortOrder
        public var thumbnailSize: ThumbnailSize
        public var zoomLevel: ZoomLevel
    }

    public nonisolated let url: URL
    public nonisolated let folderID: FolderID
    public nonisolated let store: FolderStateStore
    public nonisolated let snapshots: AsyncStream<Snapshot>
    private let continuation: AsyncStream<Snapshot>.Continuation

    private var files: [ScannedFile] = []
    private var photos: [PhotoID: Photo] = [:]
    private var availability: FolderAvailability = .scanning
    private var watcher: FolderWatcher?
    private var closed = false

    public init(url: URL, dataStore: AppDataStore) {
        self.url = url.standardizedFileURL
        let folderID = FolderIdentity.folderID(for: url)
        self.folderID = folderID
        self.store = FolderStateStore(folderID: folderID, dataStore: dataStore)
        (snapshots, continuation) = AsyncStream.makeStream(of: Snapshot.self, bufferingPolicy: .bufferingNewest(8))
    }

    public var currentSnapshot: Snapshot { makeSnapshot() }

    /// scanning → scan → reuse index or read headers → sort → available (or accessDenied / missing).
    public func open() async {
        availability = .scanning
        emit()
        let scanned: [ScannedFile]
        do {
            scanned = try FolderScanner.scan(url)
        } catch {
            availability = error.availability
            // Keep last known photos dimmed when missing (from the index).
            if error == .missing { photos = indexedPhotosAsPhotos() }
            emit()
            if error == .missing { startWatcher(gone: true) }
            return
        }
        await reconcile(with: scanned)
        startWatcher(gone: false)
    }

    public func setSortOrder(_ order: PhotoSortOrder) {
        store.setSortOrder(order)
        emit()
    }

    public func setThumbnailSize(_ size: ThumbnailSize) {
        store.setThumbnailSize(size)
        emit()
    }

    public func setZoomLevel(_ level: ZoomLevel) {
        store.setZoomLevel(level)
        emit()
    }

    /// Drops photos the app just moved to the Trash, so they leave the grid at once instead of
    /// when the folder watcher notices (it will report them removed again; that's harmless).
    public func forget(_ names: [String]) {
        guard !names.isEmpty else { return }
        for name in names { photos.removeValue(forKey: name) }
        store.removeFromIndex(names)
        names.forEach { store.removeAssignment(for: $0) }
        emit()
    }

    /// Rescans now (after photos are put back from the Trash) rather than waiting for the watcher.
    public func rescan() async {
        guard !closed, let scanned = try? FolderScanner.scan(url) else { return }
        await reconcile(with: scanned)
    }

    public func close() {
        closed = true
        watcher?.stop()
        watcher = nil
        store.flush()
        continuation.finish()
    }

    // MARK: Reconciling

    private func reconcile(with scanned: [ScannedFile]) async {
        let index = store.indexedPhotos
        let present = Set(scanned.map(\.name))
        // Renames since last time: a new name whose file ID matches a vanished index entry.
        var renames: [(from: String, to: String)] = []
        let vanishedByID = Dictionary(index.filter { !present.contains($0.key) && $0.value.fileID != 0 }.map { ($0.value.fileID, $0.key) },
                                      uniquingKeysWith: { a, _ in a })
        for file in scanned where index[file.name] == nil {
            if let old = vanishedByID[file.fileID] { renames.append((old, file.name)) }
        }
        store.applyRenames(renames)

        let refreshedIndex = store.indexedPhotos
        var result: [PhotoID: Photo] = [:]
        var toRead: [ScannedFile] = []
        for file in scanned {
            if let entry = refreshedIndex[file.name], entry.matches(file) {
                var photo = entry.photo(named: file.name)
                photo.fileID = file.fileID
                photo.companions = file.companions
                result[file.name] = photo
            } else {
                toRead.append(file)
            }
        }
        let companions = Dictionary(uniqueKeysWithValues: scanned.map { ($0.name, $0.companions) })
        for var photo in await PhotoMetadataReader.makePhotos(toRead, in: url) {
            photo.companions = companions[photo.fileName] ?? []
            result[photo.fileName] = photo
        }
        guard !closed else { return }
        files = scanned
        photos = result
        availability = .available
        store.replaceIndex(with: Array(result.values))
        store.pruneAssignments(keeping: present)
        emit()
    }

    private func apply(_ event: FolderWatcher.Event) async {
        guard !closed else { return }
        switch event {
        case .rootGone:
            availability = .missing
            emit()
        case .rootBack(let scanned):
            await reconcile(with: scanned)
        case .changed(let diff, let scanned):
            files = scanned
            store.applyRenames(diff.renamed.map { ($0.from, $0.to) })
            for rename in diff.renamed {
                var photo = photos.removeValue(forKey: rename.from)
                photo?.fileName = rename.to
                photo?.fileID = rename.file.fileID
                if let photo { photos[rename.to] = photo }
            }
            for name in diff.removed { photos.removeValue(forKey: name) }
            store.removeFromIndex(diff.removed)
            diff.removed.forEach { store.removeAssignment(for: $0) }
            // Changed or new files go back to pending until their header is read.
            let changed = diff.inserted + diff.modified
            for file in changed {
                var pending = Photo(fileID: file.fileID, fileName: file.name, format: file.format,
                                    fileSize: file.fileSize, modifiedAt: file.modifiedAt, loadState: .pending)
                pending.companions = file.companions
                photos[file.name] = pending
            }
            emit()
            guard !changed.isEmpty else { return }
            let read = await PhotoMetadataReader.makePhotos(changed, in: url)
            guard !closed else { return }
            let companions = Dictionary(uniqueKeysWithValues: changed.map { ($0.name, $0.companions) })
            for var photo in read {
                photo.companions = companions[photo.fileName] ?? []
                photos[photo.fileName] = photo
            }
            store.updateIndex(read)
            emit()
        }
    }

    private func startWatcher(gone: Bool) {
        guard !closed, watcher == nil else { return }
        let watcher = FolderWatcher(url: url, initialFiles: files, startsGone: gone) { [weak self] event in
            guard let self else { return }
            Task { await self.apply(event) }
        }
        self.watcher = watcher
        watcher.start()
    }

    private func indexedPhotosAsPhotos() -> [PhotoID: Photo] {
        Dictionary(uniqueKeysWithValues: store.indexedPhotos.map { ($0.key, $0.value.photo(named: $0.key)) })
    }

    private func makeSnapshot() -> Snapshot {
        Snapshot(availability: availability,
                 photos: PhotoSorter.sorted(Array(photos.values), by: store.sortOrder),
                 sortOrder: store.sortOrder,
                 thumbnailSize: store.thumbnailSize,
                 zoomLevel: store.zoomLevel)
    }

    private func emit() {
        guard !closed else { return }
        continuation.yield(makeSnapshot())
    }
}
