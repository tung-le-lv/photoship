#if DEBUG
import AppKit
import PhotoshipCore

/// Debug-only launch arguments for scripted smoke checks (no effect in release builds):
///
///     Photoship -PhotoshipOpenFolder <path> [-PhotoshipViewPhoto <index>] [-PhotoshipApplyStyle <styleID>]
///               [-PhotoshipSelectAll YES] [-PhotoshipShowPanel YES] [-PhotoshipExportTo <dir>]
///               [-PhotoshipStyleSearch <text>] [-PhotoshipToggleFavorite <styleID>]
///               [-PhotoshipSnapshot <png path>]
///               [-PhotoshipQuitAfter <seconds>]
///
/// The snapshot renders the app's own window, so it needs no screen-recording permission.
@MainActor
enum DebugLaunch {
    static func run(model: AppModel) {
        let defaults = UserDefaults.standard
        guard let folder = defaults.string(forKey: "PhotoshipOpenFolder") else { return }
        model.open(url: URL(fileURLWithPath: (folder as NSString).expandingTildeInPath))
        let quitAfter = defaults.double(forKey: "PhotoshipQuitAfter")
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            if defaults.bool(forKey: "PhotoshipSelectAll") {
                model.selection = Set(model.photos.map(\.fileName))
            }
            if let style = defaults.string(forKey: "PhotoshipApplyStyle") {
                let targets = model.selection.isEmpty ? Set(model.photos.prefix(3).map(\.fileName)) : model.selection
                model.debugApplyStyle(style, to: targets)
            }
            if let dest = defaults.string(forKey: "PhotoshipExportTo") {
                model.startExport(to: URL(fileURLWithPath: dest), quality: 90, removeLocation: false)
            }
            if defaults.object(forKey: "PhotoshipViewPhoto") != nil {
                let index = defaults.integer(forKey: "PhotoshipViewPhoto")
                if model.photos.indices.contains(index) { model.openViewer(model.photos[index].fileName) }
            }
            if defaults.bool(forKey: "PhotoshipShowPanel") { model.showStylePanel = true }
            if let query = defaults.string(forKey: "PhotoshipStyleSearch") { model.styleSearchText = query }
            if let favorite = defaults.string(forKey: "PhotoshipToggleFavorite") { model.toggleFavorite(favorite) }
            try? await Task.sleep(for: .seconds(2))
            if defaults.bool(forKey: "PhotoshipProbeWindow"), let window = NSApp.windows.first(where: { $0.isVisible }) {
                // Double-click the empty middle of the title bar, through the real event queue.
                print("probe titlebarHeight=\(window.frame.height - window.contentLayoutRect.maxY)")
                window.setFrame(NSRect(x: 200, y: 250, width: 900, height: 560), display: true)
                try? await Task.sleep(for: .milliseconds(300))
                print("probe before frame=\(window.frame)")
                let point = NSPoint(x: window.frame.width * 0.45, y: window.frame.height - (window.frame.height - window.contentLayoutRect.maxY) / 2)
                for clicks in 1...2 {
                    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                        if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1) {
                            NSApp.postEvent(event, atStart: false)
                        }
                    }
                }
                try? await Task.sleep(for: .seconds(1.2))
                print("probe after double-click frame=\(window.frame) screen=\(window.screen?.visibleFrame ?? .zero)")
                let point2 = NSPoint(x: window.frame.width * 0.45, y: window.frame.height - (window.frame.height - window.contentLayoutRect.maxY) / 2)
                for clicks in 1...2 {
                    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                        if let event = NSEvent.mouseEvent(with: type, location: point2, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1) {
                            NSApp.postEvent(event, atStart: false)
                        }
                    }
                }
                try? await Task.sleep(for: .seconds(1.2))
                print("probe after second double-click frame=\(window.frame)")
            }
            if let path = defaults.string(forKey: "PhotoshipSnapshot") {
                snapshot(to: URL(fileURLWithPath: path))
            }
            if quitAfter > 0 {
                try? await Task.sleep(for: .seconds(quitAfter))
                NSApp.terminate(nil)
            }
        }
    }

    static func snapshot(to url: URL) {
        guard let window = NSApp.windows.first(where: { $0.isVisible }), let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            print("DebugLaunch: no window to snapshot")
            return
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: url)
        print("DebugLaunch: wrote \(url.path)")
    }
}
#endif
