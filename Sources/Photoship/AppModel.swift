import AppKit
import Foundation
import Observation
import os
import PhotoshipCore

/// App-wide state for the single main window.
@MainActor @Observable
final class AppModel {
    @ObservationIgnored static let log = Logger(subsystem: "app.photoship", category: "library")
    enum Route: Equatable {
        case grid
        case viewer(PhotoID)
    }

    enum ZoomMode: Equatable { case fit, actual }

    // MARK: Services

    @ObservationIgnored let dataStore: AppDataStore
    @ObservationIgnored let thumbnails: ThumbnailService
    @ObservationIgnored let catalog: StyleCatalog
    @ObservationIgnored let renderer: StyleRenderer

    // MARK: Settings

    private(set) var settings: AppSettings

    // MARK: Folder state

    private(set) var folderURL: URL?
    /// nil when no folder is open.
    private(set) var availability: FolderAvailability?
    private(set) var photos: [Photo] = []
    private(set) var sortOrder: PhotoSortOrder = .captureDateAscending
    private(set) var thumbnailSize: ThumbnailSize = .medium
    /// Timeline zoom level, remembered per folder (specs/003 data-model.md PhotoFolder.zoomLevel).
    private(set) var zoomLevel: ZoomLevel = .medium
    /// The day-grouped size to return to when switching back to Day from Week, Month or Year.
    private(set) var lastDayZoomLevel: ZoomLevel = .medium
    @ObservationIgnored private(set) var session: FolderSession?
    @ObservationIgnored private var photoPositions: [PhotoID: Int] = [:]
    /// Timeline sections for the grid (specs/003 TimelineGrouping), and their flattened order,
    /// which the viewer's arrow keys follow (FR-019).
    private(set) var sections: [DateSection] = []
    @ObservationIgnored private(set) var timelineOrder: [PhotoID] = []
    @ObservationIgnored private var timelinePositions: [PhotoID: Int] = [:]
    @ObservationIgnored private var folderAccess: SecurityScopedAccess?
    @ObservationIgnored private var snapshotTask: Task<Void, Never>?
    @ObservationIgnored private var folderOpenSignpost: OSSignpostIntervalState?
    @ObservationIgnored private var didEnforceCacheLimit = false

    // MARK: Navigation and selection

    var route: Route = .grid
    var zoomMode: ZoomMode = .fit
    var selection: Set<PhotoID> = [] {
        didSet { if selection.isEmpty { selectionAnchor = nil } }
    }
    /// The last photo clicked or circle-toggled; ⇧-click ranges start here
    /// (specs/003 data-model.md AppModel.selectionAnchor).
    @ObservationIgnored var selectionAnchor: PhotoID?
    /// Photo the grid should focus and scroll to (e.g. after leaving the viewer).
    var focusedPhotoID: PhotoID?
    /// The window's undo manager, set by the root view.
    @ObservationIgnored weak var undoManager: UndoManager?

    // MARK: Styles

    /// Style assignments for the open folder (data-model.md StyleAssignment).
    private(set) var assignments: [PhotoID: StyleAssignment] = [:]
    var showStylePanel = false
    /// Debug builds: frame-rate overlay for the scrolling check.
    var showFPSOverlay = false
    /// True while "hold to compare" is pressed (FR-013).
    var isComparing = false
    /// The viewer's Info panel (date, camera, file, style, location); hidden until ⓘ or ⌘I.
    var showInfoPanel = false
    @ObservationIgnored private var strengthDragStart: [PhotoID: StyleAssignment?]?

    // MARK: Export

    var exportSheetShown = false
    /// The running or most recently finished export.
    private(set) var exportJob: ExportJob?
    var exportSummaryShown = false
    @ObservationIgnored private var exportTask: Task<Void, Never>?
    @ObservationIgnored private var exportAccess: SecurityScopedAccess?

    init(dataStore: AppDataStore = AppDataStore(), thumbnails: ThumbnailService = ThumbnailService(),
         catalog: StyleCatalog = .bundled) {
        self.dataStore = dataStore
        self.thumbnails = thumbnails
        self.catalog = catalog
        let renderer = StyleRenderer(catalog: catalog)
        self.renderer = renderer
        // Grid tiles and panel mini-previews render through the same pipeline (FR-012).
        thumbnails.setStyleTransform { image, assignment in renderer.render(image, assignment: assignment) }
        settings = dataStore.load(AppSettings.self, from: AppSettings.relativePath).value
        // Keep the thumbnail cache within its 2 GB cap (research R5).
        let cache = thumbnails.diskCache
        Task.detached(priority: .background) { cache.enforceLimit() }
    }

    // MARK: Lifecycle

    /// Reopens the last folder (FR-009).
    func launch() {
        guard folderURL == nil, let last = settings.lastFolder else { return }
        openRecent(last)
    }

    func willTerminate() {
        Task { await session?.close() }
        session?.store.flush()
        dataStore.flushAll()
    }

    // MARK: Opening folders

    func showOpenPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Open"
        panel.message = "Choose a folder of photos"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        open(url: url)
    }

    func openRecent(_ recent: RecentFolder) {
        guard let resolved = BookmarkStore.resolve(recent.bookmark) else {
            Log.library.notice("recent folder unavailable: \(recent.displayName, privacy: .private)")
            return
        }
        open(url: resolved.url)
    }

    func isAvailable(_ recent: RecentFolder) -> Bool {
        BookmarkStore.resolve(recent.bookmark) != nil
    }

    func removeRecent(_ recent: RecentFolder) {
        settings.removeRecent(recent.folderID)
        saveSettings()
    }

    func clearRecents() {
        settings.clearRecents()
        saveSettings()
    }

    /// Re-picks the current folder (renews access after "access denied").
    func chooseFolderAgain() {
        showOpenPanel()
    }

    func open(url: URL) {
        closeFolder()
        didEnforceCacheLimit = false
        folderOpenSignpost = Signposts.beginFolderOpen()
        let access = SecurityScopedAccess(url)
        folderAccess = access
        let session = FolderSession(url: url, dataStore: dataStore)
        self.session = session
        folderURL = url
        availability = .scanning
        if let bookmark = try? BookmarkStore.makeBookmark(for: url) {
            settings.recordOpen(RecentFolder(folderID: session.folderID, displayName: url.lastPathComponent, bookmark: bookmark))
            saveSettings()
        }
        didOpenFolder(session)
        snapshotTask = Task { [weak self] in
            for await snapshot in session.snapshots {
                self?.apply(snapshot)
            }
        }
        Task { await session.open() }
    }

    /// Hook for subclass-free extension by later stories (styles).
    @ObservationIgnored var onFolderOpened: ((FolderSession) -> Void)?

    private func didOpenFolder(_ session: FolderSession) {
        onFolderOpened?(session)
    }

    func closeFolder() {
        snapshotTask?.cancel()
        snapshotTask = nil
        if let session {
            Task { await session.close() }
        }
        session = nil
        folderAccess = nil
        folderURL = nil
        availability = nil
        photos = []
        photoPositions = [:]
        sections = []
        timelineOrder = []
        timelinePositions = [:]
        assignments = [:]
        selection = []
        route = .grid
        undoManager?.removeAllActions()
    }

    private func apply(_ snapshot: FolderSession.Snapshot) {
        availability = snapshot.availability
        photos = snapshot.photos
        sortOrder = snapshot.sortOrder
        thumbnailSize = snapshot.thumbnailSize
        zoomLevel = snapshot.zoomLevel
        photoPositions = Dictionary(uniqueKeysWithValues: photos.enumerated().map { ($1.fileName, $0) })
        regroup()
        // The session prunes and renames assignments as files change.
        if let store = session?.store {
            let current = store.allAssignments
            if current != assignments { assignments = current }
        }
        // Drop selection and viewer state for photos that no longer exist.
        selection = selection.filter { photoPositions[$0] != nil }
        if case .viewer(let id) = route, photoPositions[id] == nil, snapshot.availability == .available {
            route = .grid
        }
        if snapshot.availability == .available, photos.isEmpty { endFolderOpenSignpost() }
        if snapshot.availability == .available, !didEnforceCacheLimit {
            // Keep the thumbnail cache within its cap after each folder scan (research R5).
            didEnforceCacheLimit = true
            let cache = thumbnails.diskCache
            Task.detached(priority: .background) { cache.enforceLimit() }
        }
    }

    /// Called by the grid when the first thumbnail is on screen (FolderOpen signpost end).
    func noteFirstTileShown() { endFolderOpenSignpost() }

    private func endFolderOpenSignpost() {
        if let state = folderOpenSignpost {
            Signposts.endFolderOpen(state)
            folderOpenSignpost = nil
        }
    }

    // MARK: View preferences

    func setSortOrder(_ order: PhotoSortOrder) {
        guard let session else { return }
        Task { await session.setSortOrder(order) }
    }

    func setThumbnailSize(_ size: ThumbnailSize) {
        setZoomLevel(ZoomLevel(size))
    }

    func setZoomLevel(_ level: ZoomLevel) {
        guard let session, level != zoomLevel else { return }
        if zoomLevel.grouping == .day { lastDayZoomLevel = zoomLevel }
        zoomLevel = level   // immediate, so the grid re-flows without waiting for the snapshot
        regroup()
        Task { await session.setZoomLevel(level) }
    }

    func zoomIn() { if let level = zoomLevel.zoomedIn { setZoomLevel(level) } }
    func zoomOut() { if let level = zoomLevel.zoomedOut { setZoomLevel(level) } }

    /// Rebuilds timeline sections from the sorted photos (FR-001 to FR-003, FR-007).
    private func regroup() {
        let grouped = TimelineGrouping.sections(photos: photos, sortOrder: sortOrder, zoom: zoomLevel)
        if grouped != sections { sections = grouped }
        timelineOrder = grouped.flatMap(\.photoIDs)
        timelinePositions = Dictionary(uniqueKeysWithValues: timelineOrder.enumerated().map { ($1, $0) })
    }

    // MARK: Style grid window

    /// Set to ask the UI to open a style grid window (opening windows needs SwiftUI's openWindow).
    var styleGridRequest: StyleGridRequest?

    /// Opens a window showing the photo in every style (double-click, or Style ▸ Try All Styles…).
    func openStyleGrid(_ id: PhotoID) {
        guard let folderURL, let photo = photo(id), photo.loadState != .unreadable else { return }
        styleGridRequest = StyleGridRequest(folderPath: folderURL.path, photoID: id)
    }

    // MARK: Timeline selection (specs/003 US3)

    /// While anything is selected, clicks toggle instead of opening (FR-015).
    var isSelectionMode: Bool { !selection.isEmpty }

    func toggleSelection(_ id: PhotoID) {
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
        selectionAnchor = selection.isEmpty ? nil : id
    }

    /// ⇧-click: selects from the anchor to `id` in timeline order, across sections.
    func extendSelection(to id: PhotoID) {
        guard let anchor = selectionAnchor else {
            toggleSelection(id)
            return
        }
        selection.formUnion(TimelineSelection.range(from: anchor, to: id, in: timelineOrder))
    }

    /// The heading circle: selects the whole section, or deselects it when all are selected (FR-014).
    func toggleSection(_ sectionID: String) {
        guard let section = sections.first(where: { $0.id == sectionID }) else { return }
        selection = TimelineSelection.toggleSection(section.photoIDs, selection: selection)
        if !selection.isEmpty, selectionAnchor == nil { selectionAnchor = section.photoIDs.first }
    }

    // MARK: Navigation

    var folderName: String? { folderURL?.lastPathComponent }

    func photo(_ id: PhotoID) -> Photo? {
        photoPositions[id].map { photos[$0] }
    }

    /// Position in timeline order (the viewer's "3 of 7").
    func position(of id: PhotoID) -> Int? { timelinePositions[id] }

    var viewedPhotoID: PhotoID? {
        if case .viewer(let id) = route { return id }
        return nil
    }

    func openViewer(_ id: PhotoID) {
        guard photo(id) != nil else { return }
        zoomMode = .fit
        route = .viewer(id)
    }

    /// Back to the grid with the photo scrolled into view. It isn't selected: selecting would
    /// switch the timeline into selection mode (specs/003 FR-015).
    func closeViewer() {
        guard case .viewer(let id) = route else { return }
        route = .grid
        focusedPhotoID = id
    }

    /// Moves to the next (+1) or previous (-1) photo in timeline order (001 FR-007, 003 FR-019).
    func showAdjacent(_ delta: Int) {
        guard case .viewer(let id) = route, let index = timelinePositions[id] else { return }
        let next = index + delta
        guard timelineOrder.indices.contains(next) else { return }
        zoomMode = .fit
        route = .viewer(timelineOrder[next])
    }

    // MARK: Styles (FR-011 to FR-019)

    /// Styles on ⌃1…⌃9: the first nine known favorites (FR-013).
    var shortcutStyleIDs: [StyleID] { settings.shortcutFavorites(in: catalog) }

    // MARK: Finding styles (feature 002 US2)

    /// Panel search text (data-model.md StyleSearch.query); not persisted.
    var styleSearchText = ""

    func isCollapsed(_ genre: GenreID) -> Bool { settings.isCollapsed(genre) }

    func toggleCollapsed(_ genre: GenreID) { updateSettings { $0.toggleCollapsed(genre) } }

    // MARK: Favorites (feature 002 US3)

    /// Known favorites in the user's order.
    var favorites: [Style] { settings.knownFavorites(in: catalog).compactMap { catalog.style($0) } }

    func isFavorite(_ id: StyleID) -> Bool { settings.isFavorite(id) }

    func toggleFavorite(_ id: StyleID) { updateSettings { $0.toggleFavorite(id) } }

    /// Moves a favorite so it sits just before `target` (drag and drop in the Favorites section).
    func moveFavorite(_ id: StyleID, before target: StyleID) {
        updateSettings { settings in
            let list = settings.resolvedFavorites
            guard let from = list.firstIndex(of: id), let to = list.firstIndex(of: target) else { return }
            settings.moveFavorites(fromOffsets: [from], toOffset: to)
        }
    }

    var styleNames: [StyleID: String] {
        Dictionary(uniqueKeysWithValues: catalog.styles.map { ($0.id, $0.name) })
    }

    /// The photos a style action applies to: the viewed photo, or the grid selection.
    var styleTargets: Set<PhotoID> {
        if let viewed = viewedPhotoID { return [viewed] }
        return selection
    }

    /// The common style of the targets: `.some(nil)` = all Original, nil = mixed.
    var commonStyle: StyleID?? {
        let ids = Set(styleTargets.map { assignments[$0]?.styleID })
        return ids.count == 1 ? ids.first! : nil
    }

    /// Applies a style (nil = Original) to the targets as one undoable action (FR-015, FR-019).
    func applyStyle(_ styleID: StyleID?, to targets: Set<PhotoID>? = nil) {
        // Unreadable photos can't be styled (data-model.md Photo.loadState).
        let targets = (targets ?? styleTargets).filter { photo($0)?.loadState != .unreadable || styleID == nil }
        guard !targets.isEmpty else { return }
        var changes: [PhotoID: StyleAssignment?] = [:]
        for id in targets {
            if let styleID {
                // Keep the photo's strength when switching between styles.
                let strength = assignments[id]?.strength ?? StyleAssignment.defaultStrength
                changes[id] = StyleAssignment(photoID: id, styleID: styleID, strength: strength)
            } else {
                changes[id] = .some(nil)
            }
        }
        let name = styleID.flatMap { catalog.style($0)?.name } ?? "Original"
        commit(changes, actionName: "Apply \(name)")
    }

    func removeStyle(from targets: Set<PhotoID>? = nil) {
        applyStyle(nil, to: targets)
    }

    /// Sets strength for targets that have a style. With `undoable: false` the change is not
    /// registered (used while dragging; `endStrengthDrag` registers one undo for the whole drag).
    func setStrength(_ value: Int, for targets: Set<PhotoID>? = nil, undoable: Bool = true) {
        let targets = targets ?? styleTargets
        var changes: [PhotoID: StyleAssignment?] = [:]
        for id in targets {
            guard var assignment = assignments[id] else { continue }
            assignment = StyleAssignment(photoID: id, styleID: assignment.styleID, strength: value)
            changes[id] = assignment
        }
        guard !changes.isEmpty else { return }
        if undoable {
            commit(changes, actionName: "Change Strength")
        } else {
            write(changes)
        }
    }

    /// Adjusts strength by a delta, clamped to 0...100 (Stronger / Weaker).
    func nudgeStrength(by delta: Int) {
        var changes: [PhotoID: StyleAssignment?] = [:]
        for id in styleTargets {
            guard let a = assignments[id] else { continue }
            changes[id] = StyleAssignment(photoID: id, styleID: a.styleID, strength: a.strength + delta)
        }
        guard !changes.isEmpty else { return }
        commit(changes, actionName: delta > 0 ? "Stronger" : "Weaker")
    }

    func beginStrengthDrag() {
        guard strengthDragStart == nil else { return }
        strengthDragStart = Dictionary(uniqueKeysWithValues: styleTargets.map { ($0, assignments[$0]) })
    }

    func endStrengthDrag() {
        guard let start = strengthDragStart else { return }
        strengthDragStart = nil
        let changed = start.filter { assignments[$0.key] != $0.value }
        guard !changed.isEmpty else { return }
        registerUndo(restoring: changed, actionName: "Change Strength")
    }

    /// The strength shown in the panel (first target with a style).
    var targetStrength: Int? {
        styleTargets.sorted().compactMap { assignments[$0]?.strength }.first
    }

    var targetsHaveStyle: Bool { styleTargets.contains { assignments[$0] != nil } }

    // MARK: Move to Trash

    /// Moves photos (default: the viewed photo, or the selection) to the macOS Trash after the user
    /// confirms. The viewer moves on to the next photo. Undo (⌘Z) puts them back with their styles.
    func moveToTrash(_ targets: Set<PhotoID>? = nil, confirm: Bool = true) {
        let ids = targets ?? styleTargets
        guard !ids.isEmpty, let folderURL, let session else { return }
        let rawCount = ids.reduce(0) { $0 + (photo($1)?.companions.count ?? 0) }
        if confirm, !confirmMoveToTrash(count: ids.count, name: ids.count == 1 ? ids.first : nil, rawCount: rawCount) { return }
        let wasViewing = viewedPhotoID != nil

        // Where the viewer goes: the next photo that stays, else the previous, else the grid.
        if case .viewer(let viewed) = route, ids.contains(viewed), let index = timelinePositions[viewed] {
            let after = timelineOrder[(index + 1)...].first { !ids.contains($0) }
            let before = timelineOrder[..<index].last { !ids.contains($0) }
            if let next = after ?? before { route = .viewer(next) } else { route = .grid }
        }
        // In the grid, the photo after the last one trashed becomes the selection, so pressing
        // Delete again keeps going down the timeline.
        let lastIndex = ids.compactMap { timelinePositions[$0] }.max()
        let nextInGrid = lastIndex.flatMap { last in
            timelineOrder[(last + 1)...].first { !ids.contains($0) } ?? timelineOrder[..<last].last { !ids.contains($0) }
        }
        let saved = ids.reduce(into: [PhotoID: StyleAssignment]()) { if let a = assignments[$1] { $0[$1] = a } }
        // Each shot goes with its RAW companions (DSCF0001.JPG + DSCF0001.RAF).
        let files = ids.sorted().flatMap { id in [id] + (photo(id)?.companions ?? []) }
        let result = PhotoTrash.moveToTrash(files.map { folderURL.appendingPathComponent($0) })
        let trashedNames = result.trashed.map(\.original.lastPathComponent).filter { ids.contains($0) }
        // Photos already gone from the disk just leave the grid too.
        let goneNames = result.alreadyGone.filter { ids.contains($0) }
        if !result.failed.isEmpty {
            Self.log.error("Move to Trash failed: \(result.failed.map { "\($0.name): \($0.reason)" }.joined(separator: "; "), privacy: .public)")
        }
        selection.subtract(trashedNames + goneNames)
        if !wasViewing, !trashedNames.isEmpty, let nextInGrid { selection = [nextInGrid] }
        Task { await session.forget(trashedNames + goneNames) }

        if !result.trashed.isEmpty, let undoManager {
            let items = result.trashed
            let photoNames = Set(trashedNames)
            let restoring = saved.filter { photoNames.contains($0.key) }
            undoManager.registerUndo(withTarget: self) { model in
                MainActor.assumeIsolated { model.putBack(items, photos: photoNames, assignments: restoring) }
            }
            undoManager.setActionName(trashedNames.count == 1 ? "Move to Trash" : "Move \(trashedNames.count) Photos to Trash")
        }
        if !result.failed.isEmpty {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = result.failed.count == 1 ? "“\(result.failed[0].name)” couldn’t be moved to the Trash."
                : "\(result.failed.count) files couldn’t be moved to the Trash."
            let readOnly = (try? folderURL.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true
            alert.informativeText = readOnly
                ? "The card or disk is read-only. If it’s an SD card, slide its lock switch up, then reinsert it. Nothing was changed."
                : "\(result.failed.first?.reason ?? "Unknown error.") The file\(result.failed.count == 1 ? " was" : "s were") left where \(result.failed.count == 1 ? "it is" : "they are")."
            alert.runModal()
        }
    }

    /// Undo of Move to Trash: back into the folder, styles restored. Redo trashes them again
    /// without asking (the user already confirmed once).
    private func putBack(_ items: [PhotoTrash.Item], photos: Set<PhotoID>, assignments restoring: [PhotoID: StyleAssignment]) {
        let restored = PhotoTrash.putBack(items)
        // Companion RAW files come back with their photos but aren't photos of their own.
        let names = photos.intersection(restored.map(\.original.lastPathComponent))
        if let session {
            Task {
                await session.rescan()
                let changes = restoring.filter { names.contains($0.key) }.mapValues { Optional($0) }
                if !changes.isEmpty { self.write(changes) }
            }
        }
        undoManager?.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated { model.moveToTrash(names, confirm: false) }
        }
        undoManager?.setActionName(names.count == 1 ? "Move to Trash" : "Move \(names.count) Photos to Trash")
        if restored.count < items.count {
            let alert = NSAlert()
            alert.messageText = "Some photos stayed in the Trash."
            alert.informativeText = "A file with the same name is now in the folder, so they weren’t moved back. You can find them in the Trash."
            alert.runModal()
        }
    }

    /// Asks first; Return or Delete confirms ("Move to Trash" is the default button), Esc cancels.
    private func confirmMoveToTrash(count: Int, name: String?, rawCount: Int) -> Bool {
        let alert = NSAlert()
        let raw = rawCount == 0 ? "" : rawCount == 1 && count == 1 ? " and its RAW file" : " and their \(rawCount) RAW files"
        alert.messageText = name.map { "Move “\($0)”\(raw) to the Trash?" } ?? "Move \(count) photos\(raw) to the Trash?"
        alert.informativeText = "You can put \(count == 1 && rawCount == 0 ? "it" : "them") back with Undo (⌘Z), or from the Trash in Finder."
        // Not marked destructive: macOS won't let a destructive button be the default, and Return
        // must confirm here (the user's culling flow is Delete, Return).
        let move = alert.addButton(withTitle: "Move to Trash")
        move.keyEquivalent = "\r"
        let cancel = alert.addButton(withTitle: "Cancel")
        cancel.keyEquivalent = "\u{1b}"
        // Return, Enter or a second Delete confirm, so culling is Delete, Return (or Delete, Delete).
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // A held key's repeats don't count: confirming takes a second, separate press.
            guard [36, 76, 51, 117].contains(event.keyCode), !event.isARepeat,
                  event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.function, .numericPad]).isEmpty
            else { return event }
            move.performClick(nil)
            return nil
        }
        defer { if let monitor { NSEvent.removeMonitor(monitor) } }
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func commit(_ changes: [PhotoID: StyleAssignment?], actionName: String) {
        let previous = Dictionary(uniqueKeysWithValues: changes.keys.map { ($0, assignments[$0]) })
        write(changes)
        registerUndo(restoring: previous, actionName: actionName)
    }

    private func registerUndo(restoring previous: [PhotoID: StyleAssignment?], actionName: String) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated { model.commit(previous, actionName: actionName) }
        }
        undoManager.setActionName(actionName)
    }

    private func write(_ changes: [PhotoID: StyleAssignment?]) {
        for (id, assignment) in changes {
            assignments[id] = assignment
        }
        session?.store.setAssignments(changes)
    }

    // MARK: Export (FR-021 to FR-027)

    struct ExportPlan {
        var photos: [Photo]
        var exportCount: Int
        var noStyleCount: Int
        var unreadableCount: Int
    }

    /// The selected photos (or the viewed photo), in grid order.
    var exportPlan: ExportPlan {
        let targets = styleTargets
        let selected = photos.filter { targets.contains($0.fileName) }
        let unreadable = selected.filter { $0.loadState == .unreadable }.count
        let styled = selected.filter { $0.loadState != .unreadable && (assignments[$0.fileName].map { catalog.contains($0.styleID) } ?? false) }.count
        return ExportPlan(photos: selected, exportCount: styled, noStyleCount: selected.count - styled - unreadable, unreadableCount: unreadable)
    }

    var isExporting: Bool { exportJob.map { !$0.state.isTerminal } ?? false }

    var canExport: Bool { !isExporting && exportPlan.exportCount > 0 }

    func beginExport() {
        guard canExport else { return }
        exportSheetShown = true
    }

    func chooseExportDestination(initial: URL?) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.message = "Choose where to save styled copies"
        panel.directoryURL = initial
        return panel.runModal() == .OK ? panel.url : nil
    }

    func startExport(to destination: URL, removeLocation: Bool) {
        guard let folderURL, !isExporting else { return }
        var settings = ExportSettings(removeLocation: removeLocation)
        settings.destinationBookmark = try? BookmarkStore.makeBookmark(for: destination)
        updateSettings { $0.exportDefaults = settings }
        exportAccess = SecurityScopedAccess(destination)

        let job = ExportJob.make(photos: exportPlan.photos, assignments: assignments, catalog: catalog,
                                 settings: settings, destination: destination, sourceFolder: folderURL)
        exportJob = job
        let service = ExportService(renderer: renderer)
        // The model lives as long as the app, so capturing it strongly is fine.
        let model = self
        exportTask = Task(priority: .utility) {
            let final = await service.run(job) { update in
                Task { @MainActor in
                    guard model.exportJob?.id == update.id, model.exportJob?.state.isTerminal != true else { return }
                    model.exportJob = update
                }
            }
            model.exportJob = final
            model.exportAccess = nil
            model.exportSummaryShown = true
        }
    }

    func cancelExport() {
        exportTask?.cancel()
        if var job = exportJob, job.state == .running {
            job.state = .cancelling
            exportJob = job
        }
    }

    #if DEBUG
    func debugApplyStyle(_ styleID: StyleID, to targets: Set<PhotoID>) {
        applyStyle(styleID, to: targets)
    }
    #endif

    // MARK: Settings

    func saveSettings() {
        dataStore.scheduleSave(settings, to: AppSettings.relativePath)
    }

    func updateSettings(_ body: (inout AppSettings) -> Void) {
        body(&settings)
        saveSettings()
    }
}
