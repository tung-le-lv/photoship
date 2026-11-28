import AppKit

/// Makes double-clicking the title bar follow the system setting
/// (System Settings ▸ Desktop & Dock ▸ "Double-click a window's title bar to").
///
/// SwiftUI windows with a toolbar don't always get the system's double-click behavior, and the
/// "Fill" action relies on window tiling, which this window doesn't advertise. This monitor watches
/// double-clicks on the empty part of the title bar; if the system didn't already act on the
/// click, it performs the user's chosen action itself, so it never acts twice.
@MainActor
final class TitleBarDoubleClick {
    private var monitor: Any?
    /// Frames to restore when toggling out of "fill".
    private var restoreFrames: [ObjectIdentifier: NSRect] = [:]

    func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            if event.clickCount == 2, let window = event.window, let self, self.isOnEmptyTitleBar(event, in: window) {
                let before = window.frame
                // Give AppKit the chance to handle it first; act only if nothing happened.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self, weak window] in
                    guard let self, let window, !window.isMiniaturized, window.frame == before else { return }
                    self.performPreferredAction(on: window)
                }
            }
            return event
        }
    }

    /// The click is in the title bar / toolbar strip and not on a control.
    private func isOnEmptyTitleBar(_ event: NSEvent, in window: NSWindow) -> Bool {
        let point = event.locationInWindow
        guard point.y >= window.contentLayoutRect.maxY, point.y <= window.frame.height else { return false }
        guard let frameView = window.contentView?.superview else { return true }
        var view = frameView.hitTest(frameView.convert(point, from: nil))
        while let current = view {
            // Plain labels (the window title) count as empty title bar; real controls don't.
            if let field = current as? NSTextField, !field.isEditable, !field.isSelectable {
                view = current.superview
                continue
            }
            if current is NSControl || current is NSTextView { return false }
            let name = NSStringFromClass(type(of: current))
            if name.contains("Button") || name.contains("Segmented") || name.contains("SearchField") { return false }
            view = current.superview
        }
        return true
    }

    enum Action: Equatable { case fill, zoom, minimize, none }

    /// The system preference; defaults to zoom (fill) like macOS.
    static var preferredAction: Action {
        let defaults = UserDefaults.standard
        switch defaults.string(forKey: "AppleActionOnDoubleClick") {
        case "Fill": return .fill
        case "Maximize": return .zoom
        case "Minimize": return .minimize
        case "None": return .none
        default: return defaults.bool(forKey: "AppleMiniaturizeOnDoubleClick") ? .minimize : .zoom
        }
    }

    func performPreferredAction(on window: NSWindow) {
        switch Self.preferredAction {
        case .minimize:
            window.performMiniaturize(nil)
        case .none:
            break
        case .zoom, .fill:
            toggleFill(window)
        }
    }

    /// Fills the screen's visible area, or restores the previous frame if already filled.
    private func toggleFill(_ window: NSWindow) {
        guard let screen = window.screen ?? NSScreen.main else { return }
        let target = screen.visibleFrame
        let key = ObjectIdentifier(window)
        if window.frame.equalTo(target) || window.isZoomed {
            let restore = restoreFrames.removeValue(forKey: key)
            if let restore {
                window.setFrame(restore, display: true, animate: true)
            } else {
                window.zoom(nil)
            }
        } else {
            restoreFrames[key] = window.frame
            window.setFrame(target, display: true, animate: true)
        }
    }
}
