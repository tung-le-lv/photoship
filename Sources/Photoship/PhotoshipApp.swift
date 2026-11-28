import AppKit
import PhotoshipCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Owned here (not with @State, which needs Xcode's SwiftUI macro plugin).
    @MainActor let model: AppModel = {
        #if DEBUG
        // -PhotoshipDataRoot <dir> isolates app data for scripted debug runs.
        if let root = UserDefaults.standard.string(forKey: "PhotoshipDataRoot") {
            let base = URL(fileURLWithPath: root)
            return AppModel(dataStore: AppDataStore(root: base.appendingPathComponent("support")),
                            thumbnails: ThumbnailService(diskCache: ThumbnailDiskCache(root: base.appendingPathComponent("thumbs"))))
        }
        #endif
        return AppModel()
    }()

    @MainActor private let titleBarDoubleClick = TitleBarDoubleClick()

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated { titleBarDoubleClick.install() }
        // Needed when launched as a bare executable (swift run) rather than from the .app bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        MainActor.assumeIsolated {
            #if DEBUG
            if UserDefaults.standard.string(forKey: "PhotoshipOpenFolder") != nil {
                DebugLaunch.run(model: model)
                return
            }
            #endif
            model.launch()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { model.willTerminate() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct PhotoshipApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("Photoship", id: "main") {
            RootView()
                .environment(appDelegate.model)
                .frame(minWidth: 800, minHeight: 500)
        }
        // Compact title bar: title and toolbar share one short row.
        .windowToolbarStyle(.unifiedCompact)
        .commands { AppCommands(model: appDelegate.model) }

        // One window per photo, showing it in every style (double-click a photo).
        WindowGroup("Styles", id: "style-grid", for: StyleGridRequest.self) { $request in
            if let request {
                StyleGridWindow(request: request)
                    .environment(appDelegate.model)
            }
        }
        .defaultSize(width: 1100, height: 800)
        // Same compact title bar as the main window; the default tall style draws its separator
        // through the middle of the bar.
        .windowToolbarStyle(.unifiedCompact)
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        content
            .navigationTitle(model.folderName ?? "Photoship")
            .toolbar { toolbar }
            .onAppear { model.undoManager = undoManager }
            .onChange(of: undoManager) { _, manager in model.undoManager = manager }
            .onChange(of: model.styleGridRequest) { _, request in
                guard let request else { return }
                openWindow(id: "style-grid", value: request)
                model.styleGridRequest = nil
            }
    }

    @ViewBuilder private var content: some View {
        switch model.availability {
        case nil:
            EmptyStateView(kind: .noFolder)
        case .accessDenied:
            EmptyStateView(kind: .accessDenied(name: model.folderName ?? "folder"))
        case .scanning where model.photos.isEmpty:
            ProgressView("Opening “\(model.folderName ?? "")”…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .available where model.photos.isEmpty:
            EmptyStateView(kind: .emptyFolder(name: model.folderName ?? "folder"))
        default:
            BrowserView()
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            if model.viewedPhotoID != nil {
                Button { model.closeViewer() } label: { Label("Back to Grid", systemImage: "square.grid.2x2") }
                    .help("Back to grid (Esc)")
            }
        }
        // Timeline zoom levels (specs/003 FR-009); the selection count moved to SelectionBar.
        ToolbarItem(placement: .status) {
            if model.viewedPhotoID == nil, model.folderURL != nil {
                HStack(spacing: 8) {
                    // Thumbnail size while grouped by day; picking one returns to days.
                    Picker("Size", selection: Binding<ZoomLevel?>(
                        get: { model.zoomLevel.grouping == .day ? model.zoomLevel : nil },
                        set: { if let level = $0 { model.setZoomLevel(level) } })) {
                        Image(systemName: "square.grid.2x2").help("Large (⌘1)").tag(ZoomLevel?.some(.large))
                        Image(systemName: "square.grid.3x2").help("Medium (⌘2)").tag(ZoomLevel?.some(.medium))
                        Image(systemName: "square.grid.4x3.fill").help("Small (⌘3)").tag(ZoomLevel?.some(.small))
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("Thumbnail size")
                    Picker("Group By", selection: Binding(
                        get: { model.zoomLevel.grouping },
                        set: { model.setZoomLevel(ZoomLevel.level(for: $0, daySize: model.lastDayZoomLevel)) })) {
                        Text("Day").help("Group by day").tag(ZoomLevel.Grouping.day)
                        Text("Week").help("Group by week (⌘4)").tag(ZoomLevel.Grouping.week)
                        Text("Month").help("Group by month (⌘5)").tag(ZoomLevel.Grouping.month)
                        Text("Year").help("Group by year (⌘6)").tag(ZoomLevel.Grouping.year)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("Group photos by")
                }
            }
        }
        // Sort order (FR-002): date newest first (default), date oldest first, or file name.
        ToolbarItem(placement: .primaryAction) {
            if model.viewedPhotoID == nil, model.folderURL != nil {
                Menu {
                    Picker("Sort By", selection: Binding(get: { model.sortOrder }, set: { model.setSortOrder($0) })) {
                        ForEach(PhotoSortOrder.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                }
                .help("Sort by: \(model.sortOrder.displayName)")
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Button { model.showOpenPanel() } label: { Label("Open Folder", systemImage: "folder") }
                .help("Open Folder (⌘O)")
        }
        ToolbarItem(placement: .primaryAction) {
            Button { model.beginExport() } label: { Label("Export", systemImage: "square.and.arrow.up") }
                .help("Export Selected (⌘E)")
                .disabled(!model.canExport)
        }
        ToolbarItem(placement: .primaryAction) {
            Button { model.showStylePanel.toggle() } label: { Label("Styles", systemImage: "camera.filters") }
                .help("Show Style Panel (⌥⌘S)")
                .disabled(model.folderURL == nil)
        }
    }
}

/// The grid, with the viewer layered on top. The grid stays alive under the viewer so it keeps
/// its scroll position and selection.
struct BrowserView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        browser
            .overlay(alignment: .bottomTrailing) {
                if let job = model.exportJob {
                    if !job.state.isTerminal {
                        ExportProgressBar(job: job)
                    } else if model.exportSummaryShown {
                        // A card, not a sheet: it doesn't block browsing or quitting.
                        ExportSummaryView(job: job, onDone: { model.exportSummaryShown = false })
                    }
                }
            }
            .inspector(isPresented: $model.showStylePanel) {
                StylePanelView()
                    .inspectorColumnWidth(min: 240, ideal: 290, max: 380)
            }
            .sheet(isPresented: $model.exportSheetShown) { ExportSheet() }

    }

    private var browser: some View {
        let viewed = model.viewedPhotoID
        return ZStack(alignment: .top) {
            VStack(spacing: 0) {
                if !model.selection.isEmpty, viewed == nil {
                    SelectionBar()
                }
                PhotoGridView(input: gridInput(active: viewed == nil), model: model)
            }
            .opacity(viewed == nil ? 1 : 0)
            .allowsHitTesting(viewed == nil)
            .accessibilityHidden(viewed != nil)
            if let viewed {
                PhotoViewerView(photoID: viewed)
            }
            if model.availability == .missing {
                FolderStatusBanner(folderName: model.folderName ?? "Folder")
            }
            #if DEBUG
            if model.showFPSOverlay {
                FPSOverlay()
                    .fixedSize()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(8)
                    .allowsHitTesting(false)
            }
            #endif
        }
    }

    private func gridInput(active: Bool) -> PhotoGridView.Input {
        PhotoGridView.Input(
            folder: model.folderURL,
            photos: model.photos,
            sections: model.sections,
            zoomLevel: model.zoomLevel,
            assignments: model.assignments,
            styleNames: model.styleNames,
            selection: model.selection,
            focusedPhotoID: model.focusedPhotoID,
            isActive: active,
            isDimmed: model.availability == .missing
        )
    }
}
