import AppKit
import Observation
import PhotoshipCore
import SwiftUI

/// Identifies a style grid window: one photo in one folder. Codable so SwiftUI can restore it.
struct StyleGridRequest: Codable, Hashable {
    var folderPath: String
    var photoID: PhotoID
}

/// State for one style grid window: the photo rendered in Original plus every style.
@MainActor @Observable
final class StyleGridModel {
    enum ExportState: Equatable {
        case idle
        case running(done: Int, total: Int)
        case finished(exported: Int, failed: Int, destination: URL)
        case error(String)
    }

    static let previewPixels = 720

    let request: StyleGridRequest
    private(set) var base: CGImage?
    private(set) var failed = false
    private(set) var rendered: [StyleID: CGImage] = [:]
    var selected: Set<StyleID> = []
    var tileSize: Double = 220
    /// Search text: matches a style's name, its family's name or its description (StyleSearch).
    var query = ""
    private(set) var exportState: ExportState = .idle
    @ObservationIgnored private var inflight: Set<StyleID> = []

    init(request: StyleGridRequest) { self.request = request }

    var folder: URL { URL(fileURLWithPath: request.folderPath) }

    func loadBase() async {
        guard base == nil else { return }
        do {
            base = try await ImageLoader.loadDownsampled(url: folder.appendingPathComponent(request.photoID), maxPixelSize: Self.previewPixels)
        } catch {
            failed = true
        }
    }

    /// Renders one tile through the shared renderer (the same pipeline as preview and export).
    func render(_ styleID: StyleID, renderer: StyleRenderer) async {
        guard rendered[styleID] == nil, !inflight.contains(styleID), let base else { return }
        inflight.insert(styleID)
        let assignment = StyleAssignment(photoID: request.photoID, styleID: styleID)
        let image = await Task.detached(priority: .userInitiated) { renderer.render(base, assignment: assignment) }.value
        inflight.remove(styleID)
        if let image { rendered[styleID] = image }
    }

    func toggle(_ styleID: StyleID) {
        if selected.contains(styleID) { selected.remove(styleID) } else { selected.insert(styleID) }
    }

    /// Exports one copy per selected style at full resolution and maximum quality, in the photo's
    /// own format, using the saved export settings.
    func export(app: AppModel) {
        guard !selected.isEmpty, !isExporting else { return }
        guard app.folderURL?.standardizedFileURL.path == folder.standardizedFileURL.path, let photo = app.photo(request.photoID) else {
            exportState = .error("Open “\(folder.lastPathComponent)” in the main window to export from it.")
            return
        }
        var settings = app.settings.exportDefaults ?? ExportSettings()
        let initial = settings.destinationBookmark.flatMap { BookmarkStore.resolve($0)?.url }
        guard let destination = app.chooseExportDestination(initial: initial) else { return }
        settings.destinationBookmark = try? BookmarkStore.makeBookmark(for: destination)
        app.updateSettings { $0.exportDefaults = settings }

        let order = app.catalog.styles.map(\.id).filter { selected.contains($0) }
        let job = ExportJob.makeVariants(photo: photo, styleIDs: order, catalog: app.catalog, settings: settings,
                                         destination: destination, sourceFolder: folder)
        exportState = .running(done: 0, total: job.totalCount)
        let service = ExportService(renderer: app.renderer)
        let access = SecurityScopedAccess(destination)
        // The window's model stays alive for the length of the export.
        let model = self
        Task {
            let final = await service.run(job) { update in
                Task { @MainActor in
                    guard case .running = model.exportState else { return }
                    model.exportState = .running(done: update.completedCount, total: update.totalCount)
                }
            }
            _ = access
            model.exportState = .finished(exported: final.exportedCount, failed: final.failedItems.count, destination: destination)
        }
    }

    var isExporting: Bool {
        if case .running = exportState { return true }
        return false
    }

    func dismissExportStatus() { exportState = .idle }

    // MARK: Full-size view

    /// Long edge of the full-size view's source: sharp on a Retina laptop screen, ~17 MB decoded.
    static let largePixels = 2560
    /// Large renders kept at once: the current style and its neighbours, for instant ←/→.
    static let largeCacheLimit = 5

    /// The style shown full size, or nil when the full-size view is closed.
    private(set) var focused: StyleID?
    /// The styles ←/→ step through: the section the tile was opened from.
    private(set) var focusOrder: [StyleID] = []
    private(set) var largeBase: CGImage?
    private(set) var largeRendered: [StyleID: CGImage] = [:]
    @ObservationIgnored private var largeRecent: [StyleID] = []
    @ObservationIgnored private var largeInflight: Set<StyleID> = []
    @ObservationIgnored private var largeBaseTask: Task<CGImage?, Never>?

    func openDetail(_ styleID: StyleID, order: [StyleID]) {
        focusOrder = order.contains(styleID) ? order : [styleID]
        focused = styleID
    }

    func closeDetail() { focused = nil }

    /// Moves to the previous (−1) or next (+1) style, wrapping at the ends.
    func step(_ delta: Int) {
        guard let focused, let index = focusOrder.firstIndex(of: focused) else { return }
        self.focused = focusOrder[(index + delta % focusOrder.count + focusOrder.count) % focusOrder.count]
    }

    /// The focused style's 1-based position in `focusOrder`.
    var focusPosition: (index: Int, count: Int)? {
        guard let focused, let index = focusOrder.firstIndex(of: focused) else { return nil }
        return (index + 1, focusOrder.count)
    }

    /// The styles next to the focused one, rendered ahead so stepping is instant.
    var focusNeighbours: [StyleID] {
        guard let focused, let index = focusOrder.firstIndex(of: focused), focusOrder.count > 1 else { return [] }
        let next = focusOrder[(index + 1) % focusOrder.count]
        let previous = focusOrder[(index - 1 + focusOrder.count) % focusOrder.count]
        return next == previous ? [next] : [next, previous]
    }

    /// Decodes the large source once, on first use (the grid itself never needs it).
    private func loadLargeBase() async -> CGImage? {
        if let largeBase { return largeBase }
        if largeBaseTask == nil {
            let url = folder.appendingPathComponent(request.photoID)
            largeBaseTask = Task { try? await ImageLoader.loadDownsampled(url: url, maxPixelSize: Self.largePixels) }
        }
        let image = await largeBaseTask?.value
        largeBase = image
        return image
    }

    /// Renders one style at full-size-view resolution, keeping only the most recent few.
    func renderLarge(_ styleID: StyleID, renderer: StyleRenderer) async {
        guard largeRendered[styleID] == nil, !largeInflight.contains(styleID) else { return }
        largeInflight.insert(styleID)
        defer { largeInflight.remove(styleID) }
        guard let base = await loadLargeBase() else { return }
        let assignment = StyleAssignment(photoID: request.photoID, styleID: styleID)
        guard let image = await Task.detached(priority: .userInitiated, operation: { renderer.render(base, assignment: assignment) }).value
        else { return }
        largeRendered[styleID] = image
        largeRecent.removeAll { $0 == styleID }
        largeRecent.append(styleID)
        while largeRecent.count > Self.largeCacheLimit {
            largeRendered[largeRecent.removeFirst()] = nil
        }
    }
}

/// A window showing one photo in every style, as a grid grouped by genre. Select styles and
/// export them, or apply one to the photo in the library.
struct StyleGridWindow: View {
    let request: StyleGridRequest
    @Environment(AppModel.self) private var app
    @ViewState private var model: StyleGridModel?

    var body: some View {
        Group {
            if let model {
                StyleGridContent(model: model)
            } else {
                ProgressView()
            }
        }
        .frame(minWidth: 640, minHeight: 480)
        .navigationTitle("Styles — \(request.photoID)")
        .onAppear {
            guard model == nil else { return }
            let created = StyleGridModel(request: request)
            #if DEBUG
            // -PhotoshipStyleDetail <styleID>: open that style full size (snapshots and manual checks).
            // -PhotoshipStyleGridSearch <text>: start with that search (snapshots).
            if let query = UserDefaults.standard.string(forKey: "PhotoshipStyleGridSearch") { created.query = query }
            if let styleID = UserDefaults.standard.string(forKey: "PhotoshipStyleDetail") {
                created.openDetail(styleID, order: app.catalog.styles.map(\.id))
            }
            #endif
            model = created
        }
    }
}

private struct StyleGridContent: View {
    let model: StyleGridModel
    @Environment(AppModel.self) private var app
    @FocusState private var searchFocused: Bool

    /// The styles shown: every style, or the search results in family order.
    private var sections: [StyleSearch.Section] { StyleSearch.sections(in: app.catalog, query: model.query) }
    private var searching: Bool { !StyleSearch.terms(model.query).isEmpty }
    private var visibleIDs: [StyleID] { sections.flatMap { $0.styles.map(\.id) } }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            if model.failed {
                ContentUnavailableView("Can’t Open Photo", systemImage: "exclamationmark.triangle",
                                       description: Text("“\(model.request.photoID)” couldn’t be read."))
            } else {
                // The original stays pinned on the right for comparison; drag the divider to resize it.
                HSplitView {
                    styleGrid
                        .frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
                        .layoutPriority(1)
                    OriginalPane(model: model)
                        // The grid takes the extra space, so the pane opens at its minimum width;
                        // drag the divider to widen it.
                        .frame(minWidth: 380, idealWidth: 380, maxWidth: 640, maxHeight: .infinity)
                }
            }
            exportStatus
        }
        .overlay {
            if let focused = model.focused {
                StyleDetailView(model: model, styleID: focused)
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                searchField
            }
            ToolbarItem(placement: .status) {
                Picker("Tile Size", selection: $model.tileSize) {
                    Image(systemName: "square.grid.4x3.fill").tag(160.0)
                    Image(systemName: "square.grid.3x2").tag(220.0)
                    Image(systemName: "square.grid.2x2").tag(320.0)
                }
                .pickerStyle(.segmented)
                .help("Tile size")
            }
            ToolbarItem(placement: .primaryAction) {
                // While searching, these act on the matching styles only.
                let visible = Set(visibleIDs)
                let allSelected = !visible.isEmpty && visible.isSubset(of: model.selected)
                Button(allSelected ? "Deselect All" : "Select All") {
                    if allSelected { model.selected.subtract(visible) } else { model.selected.formUnion(visible) }
                }
                .disabled(visible.isEmpty)
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Apply to Photo") {
                    if let id = model.selected.first { app.applyStyle(id, to: [model.request.photoID]) }
                }
                .help("Apply the selected style to this photo in the library")
                .disabled(model.selected.count != 1 || app.photo(model.request.photoID) == nil)
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    model.export(app: app)
                } label: {
                    Label(model.selected.isEmpty ? "Export…" : "Export \(model.selected.count)…", systemImage: "square.and.arrow.up")
                }
                .help("Export the selected styles at full resolution and maximum quality")
                .disabled(model.selected.isEmpty || model.isExporting)
            }
        }
        .task { await model.loadBase() }
    }

    /// Search box: ⌘F focuses it, Esc clears it, Return opens the first match full size.
    private var searchField: some View {
        @Bindable var model = model
        return HStack(spacing: 5) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search styles or families", text: $model.query)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .onSubmit { if let first = visibleIDs.first { model.openDetail(first, order: visibleIDs) } }
                .onExitCommand { model.query = ""; searchFocused = false }
            if !model.query.isEmpty {
                Button { model.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Clear search")
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .frame(width: 240)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.07)))
        .background {
            // ⌘F focuses the search box.
            Button("") { searchFocused = true }
                .keyboardShortcut("f")
                .opacity(0)
                .accessibilityHidden(true)
        }
        .help("Search styles by name, family or description (⌘F)")
    }

    /// Every style, grouped by family; only the matches while searching.
    @ViewBuilder private var styleGrid: some View {
        if sections.isEmpty {
            ContentUnavailableView.search(text: model.query)
        } else {
            styleScroll
        }
    }

    private var styleScroll: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: model.tileSize, maximum: model.tileSize * 1.6), spacing: 12)],
                      alignment: .leading, spacing: 16) {
                // Favorites first, in the user's order (same list as the style panel and ⌃1–⌃9).
                // Hidden while searching: matches show in their own family.
                let favorites = searching ? [] : app.favorites
                if !favorites.isEmpty {
                    Section {
                        // Prefixed IDs: the same styles also appear in their genre sections, and the
                        // lazy grid needs every tile's identity to be unique.
                        let favoriteIDs = favorites.map(\.id)
                        ForEach(favorites, id: \.favoriteTileID) { style in
                            StyleGridTile(model: model, styleID: style.id, name: style.name,
                                          genre: app.catalog.genre(of: style.id)?.name, order: favoriteIDs)
                        }
                    } header: {
                        Label("Favorites", systemImage: "star.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 6)
                    }
                }
                // Opened from a family section, ←/→ walks every shown style in grid order.
                let allIDs = visibleIDs
                ForEach(sections) { section in
                    let genre = section.genre
                    Section {
                        ForEach(section.styles) { style in
                            StyleGridTile(model: model, styleID: style.id, name: style.name, genre: genre.name, order: allIDs)
                        }
                    } header: {
                        Text(searching ? "\(genre.name)  ·  \(section.styles.count)" : genre.name)
                            .font(.headline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 6)
                    }
                }
            }
            .padding(16)
        }
    }

    @ViewBuilder private var exportStatus: some View {
        switch model.exportState {
        case .idle:
            EmptyView()
        case .running(let done, let total):
            HStack {
                ProgressView(value: Double(done), total: Double(max(total, 1))).frame(width: 220)
                Text("Exporting \(done) of \(total)").monospacedDigit()
                Spacer()
            }
            .padding(10)
            .background(.bar)
        case .finished(let exported, let failed, let destination):
            HStack {
                Image(systemName: failed == 0 ? "checkmark.circle" : "exclamationmark.triangle")
                Text(failed == 0 ? "Exported \(exported) photos" : "Exported \(exported), \(failed) failed")
                Spacer()
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([destination]) }
                Button("Done") { model.dismissExportStatus() }
            }
            .padding(10)
            .background(.bar)
        case .error(let message):
            HStack {
                Image(systemName: "exclamationmark.triangle")
                Text(message)
                Spacer()
                Button("OK") { model.dismissExportStatus() }
            }
            .padding(10)
            .background(.bar)
        }
    }
}

/// The original photo, pinned beside the style grid for comparison.
private struct OriginalPane: View {
    let model: StyleGridModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Original").font(.headline)
            Text(model.request.photoID).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            Group {
                if let base = model.base {
                    Image(decorative: base, scale: 1).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .accessibilityLabel("Original photo")
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .padding(16)
        .background(Color(nsColor: .underPageBackgroundColor))
    }
}

/// One style: the photo rendered in it, its name and genre, and a selection check.
private struct StyleGridTile: View {
    let model: StyleGridModel
    let styleID: StyleID?
    let name: String
    let genre: String?
    /// The section's styles, for stepping through them in the full-size view.
    let order: [StyleID]
    @Environment(AppModel.self) private var app

    var body: some View {
        let selected = styleID.map { model.selected.contains($0) } ?? false
        let image = styleID.map { model.rendered[$0] } ?? model.base
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.12))
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                } else {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if styleID != nil {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(selected ? Color.accentColor : Color.white)
                        .shadow(radius: 2)
                        .padding(8)
                }
            }
            .aspectRatio(aspect, contentMode: .fit)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(selected ? Color.accentColor : .clear, lineWidth: 3))
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.callout.weight(.medium)).lineLimit(1)
                if let genre { Text(genre).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
        }
        .contentShape(Rectangle())
        // Double-click opens the style full size; a single click (after the double-click
        // interval) toggles selection, as in the main window.
        .onTapGesture(count: 2) { if let styleID { model.openDetail(styleID, order: order) } }
        .onTapGesture { if let styleID { model.toggle(styleID) } }
        .contextMenu {
            if let styleID {
                Button("View Full Size") { model.openDetail(styleID, order: order) }
                Divider()
                Button("Apply to Photo"){ app.applyStyle(styleID, to: [model.request.photoID]) }
                    .disabled(app.photo(model.request.photoID) == nil)
                Button(app.isFavorite(styleID) ? "Remove from Favorites" : "Add to Favorites") { app.toggleFavorite(styleID) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(genre.map { "\(name), \($0)" } ?? name)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: "View Full Size") { if let styleID { model.openDetail(styleID, order: order) } }
        .task(id: "\(styleID ?? "original")|\(model.base != nil)") {
            if let styleID { await model.render(styleID, renderer: app.renderer) }
        }
    }

    private var aspect: CGFloat {
        guard let base = model.base, base.height > 0 else { return 1.5 }
        return CGFloat(base.width) / CGFloat(base.height)
    }
}

/// One style shown as large as the window allows, over the grid, with a before/after slider on
/// the photo. ←/→ step through the section the tile came from; Esc or ✕ returns to the grid.
private struct StyleDetailView: View {
    let model: StyleGridModel
    let styleID: StyleID
    @Environment(AppModel.self) private var app
    /// Divider position, kept while stepping between styles.
    @ViewState private var comparePosition = 0.5

    var body: some View {
        let style = app.catalog.style(styleID)
        let selected = model.selected.contains(styleID)
        VStack(spacing: 0) {
            header(name: style?.name ?? styleID, genre: app.catalog.genre(of: styleID)?.name, selected: selected)
            photo(name: style?.name ?? styleID)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
        }
        .background(Color.black)
        .environment(\.colorScheme, .dark)
        .task(id: styleID) {
            await model.renderLarge(styleID, renderer: app.renderer)
            for neighbour in model.focusNeighbours {
                await model.renderLarge(neighbour, renderer: app.renderer)
            }
        }
    }

    private func header(name: String, genre: String?, selected: Bool) -> some View {
        HStack(spacing: 10) {
            Button { model.step(-1) } label: { Image(systemName: "chevron.left") }
                .keyboardShortcut(.leftArrow, modifiers: [])
                .help("Previous style (←)")
            Button { model.step(1) } label: { Image(systemName: "chevron.right") }
                .keyboardShortcut(.rightArrow, modifiers: [])
                .help("Next style (→)")
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.headline).lineLimit(1)
                HStack(spacing: 6) {
                    if let genre { Text(genre) }
                    if let position = model.focusPosition { Text("\(position.index) of \(position.count)").monospacedDigit() }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(.leading, 4)
            Spacer()
            Button {
                model.toggle(styleID)
            } label: {
                Label(selected ? "Selected" : "Select", systemImage: selected ? "checkmark.circle.fill" : "circle")
            }
            .help("Select this style for export")
            Button("Apply to Photo") { app.applyStyle(styleID, to: [model.request.photoID]) }
                .disabled(app.photo(model.request.photoID) == nil)
                .help("Apply this style to the photo in the library")
            CloseButton(help: "Back to all styles (Esc)") { model.closeDetail() }
                .padding(.leading, 4)
        }
        .controlSize(.large)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    @ViewBuilder private func photo(name: String) -> some View {
        // Large renders when ready; until then the grid's tile renders stand in, so the view
        // never opens blank.
        let edited = model.largeRendered[styleID] ?? model.rendered[styleID]
        let original = model.largeRendered[styleID] != nil ? (model.largeBase ?? model.base) : model.base
        if let edited, let original {
            CompareSlider(original: original, edited: edited, editedName: name, position: $comparePosition)
        } else {
            ProgressView()
        }
    }
}

private extension Style {
    /// Identity for a tile in the Favorites section (distinct from the same style's genre tile).
    var favoriteTileID: String { "favorite:\(id)" }
}
