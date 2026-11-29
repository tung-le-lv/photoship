import PhotoshipCore
import SwiftUI

/// Menu commands and shortcuts (contracts/ui-commands.md#menu-commands).
struct AppCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open Folder…") { model.showOpenPanel() }
                .keyboardShortcut("o")
            Menu("Open Recent") {
                ForEach(model.settings.recentFolders) { recent in
                    let available = model.isAvailable(recent)
                    Button(available ? recent.displayName : "\(recent.displayName) (unavailable)") {
                        model.openRecent(recent)
                    }
                    .disabled(!available)
                }
                if !model.settings.recentFolders.isEmpty { Divider() }
                Button("Clear Menu") { model.clearRecents() }
                    .disabled(model.settings.recentFolders.isEmpty)
            }
            Divider()
            Button("Export Selected…") { model.beginExport() }
                .keyboardShortcut("e")
                .disabled(!model.canExport)
            Divider()
            // The Delete key (⌫) does this in the grid and the viewer; it isn't a menu shortcut so
            // it can't fire while typing in a search field.
            Button(model.styleTargets.count > 1 ? "Move \(model.styleTargets.count) Photos to Trash…" : "Move to Trash…") {
                model.moveToTrash()
            }
            .disabled(model.styleTargets.isEmpty)
        }

        // Select All (⌘A) is the standard Edit item, handled by the grid's collection view.
        CommandGroup(after: .pasteboard) {
            Button("Deselect All") { model.selection = [] }
                .keyboardShortcut("a", modifiers: [.command, .shift])
                .disabled(model.selection.isEmpty || model.viewedPhotoID != nil)
        }

        CommandGroup(after: .toolbar) {
            Picker("Sort By", selection: Binding(get: { model.sortOrder }, set: { model.setSortOrder($0) })) {
                ForEach(PhotoSortOrder.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            .disabled(model.folderURL == nil)

            // Timeline zoom (specs/003 contracts/ui-commands-delta.md#view-menu).
            Button("Zoom In") { model.zoomIn() }
                .keyboardShortcut("=")
                .disabled(model.folderURL == nil || model.zoomLevel.zoomedIn == nil || model.viewedPhotoID != nil)
            Button("Zoom Out") { model.zoomOut() }
                .keyboardShortcut("-")
                .disabled(model.folderURL == nil || model.zoomLevel.zoomedOut == nil || model.viewedPhotoID != nil)
            Menu("Zoom") {
                Button("Large") { model.setZoomLevel(.large) }.keyboardShortcut("1")
                Button("Medium") { model.setZoomLevel(.medium) }.keyboardShortcut("2")
                Button("Small") { model.setZoomLevel(.small) }.keyboardShortcut("3")
                Divider()
                Button("Week") { model.setZoomLevel(.week) }.keyboardShortcut("4")
                Button("Month") { model.setZoomLevel(.month) }.keyboardShortcut("5")
                Button("Year") { model.setZoomLevel(.year) }.keyboardShortcut("6")
            }
            .disabled(model.folderURL == nil)

            Button(model.showInfoPanel ? "Hide Info" : "Show Info") { model.showInfoPanel.toggle() }
                .keyboardShortcut("i")
                .disabled(model.viewedPhotoID == nil)
            Button(model.showStylePanel ? "Hide Style Panel" : "Show Style Panel") { model.showStylePanel.toggle() }
                .keyboardShortcut("s", modifiers: [.command, .option])
                .disabled(model.folderURL == nil)

            Divider()
            Button("Actual Size") { model.zoomMode = .actual }
                .keyboardShortcut("0")
                .disabled(model.viewedPhotoID == nil)
            Button("Zoom to Fit") { model.zoomMode = .fit }
                .keyboardShortcut("9")
                .disabled(model.viewedPhotoID == nil)
            Divider()
        }

        CommandMenu("Style") {
            let hasTargets = !model.styleTargets.isEmpty
            Button("Clear Style") { model.removeStyle() }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(!model.targetsHaveStyle)
            Divider()
            // ⌃1…⌃9 follow the first nine favorites (FR-013); with default favorites these are
            // the original 8 styles in their old order.
            Menu("Favorites") {
                ForEach(Array(model.favorites.enumerated()), id: \.element.id) { index, style in
                    let button = Button(style.name) { model.applyStyle(style.id) }.disabled(!hasTargets)
                    if index < 9 {
                        button.keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .control)
                    } else {
                        button
                    }
                }
            }
            Divider()
            ForEach(model.catalog.genres) { genre in
                Menu(genre.name) {
                    ForEach(model.catalog.styles(in: genre.id)) { style in
                        Button(style.name) { model.applyStyle(style.id) }.disabled(!hasTargets)
                    }
                }
            }
            Divider()
            Button("Try All Styles…") {
                if let id = model.viewedPhotoID ?? model.selection.sorted().first { model.openStyleGrid(id) }
            }
            .keyboardShortcut("t", modifiers: [.command, .shift])
            .disabled(model.viewedPhotoID == nil && model.selection.count != 1)
            Divider()
            Button("Stronger") { model.nudgeStrength(by: 10) }
                .keyboardShortcut("]")
                .disabled(!model.targetsHaveStyle)
            Button("Weaker") { model.nudgeStrength(by: -10) }
                .keyboardShortcut("[")
                .disabled(!model.targetsHaveStyle)
        }

        #if DEBUG
        CommandMenu("Debug") {
            Button(model.showFPSOverlay ? "Hide FPS Overlay" : "Show FPS Overlay") { model.showFPSOverlay.toggle() }
        }
        #endif
    }
}
