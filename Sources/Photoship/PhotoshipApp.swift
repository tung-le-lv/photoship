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
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        content
            .navigationTitle(model.folderName ?? "Photoship")
            .toolbar { toolbar }
            .onAppear { model.undoManager = undoManager }
            .onChange(of: undoManager) { _, manager in model.undoManager = manager }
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
        ToolbarItem(placement: .status) {
            if !model.selection.isEmpty, model.viewedPhotoID == nil {
                Text("\(model.selection.count) selected").foregroundStyle(.secondary).monospacedDigit()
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
            PhotoGridView(input: gridInput(active: viewed == nil), model: model)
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
            thumbnailSize: model.thumbnailSize,
            assignments: model.assignments,
            styleNames: model.styleNames,
            selection: model.selection,
            focusedPhotoID: model.focusedPhotoID,
            isActive: active,
            isDimmed: model.availability == .missing
        )
    }
}
