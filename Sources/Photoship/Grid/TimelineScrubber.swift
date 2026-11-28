import AppKit
import PhotoshipCore

/// The year/month scrubber on the timeline's right edge (specs/003 research R5, FR-012).
/// Year labels sit at their section's position as a fraction of the content height, so they are
/// spaced by photo count. Hover shows the month and year; click or drag jumps immediately.
final class TimelineScrubber: NSView {
    static let width: CGFloat = 40

    var markers: [LayoutResult.Marker] = [] { didSet { needsDisplay = true } }
    var contentHeight: CGFloat = 1 { didSet { needsDisplay = true } }
    /// Visible part of the content, for the position indicator.
    var visibleRange: (top: CGFloat, height: CGFloat) = (0, 1) { didSet { needsDisplay = true } }
    /// "June 2024" (or a letter) for a content y.
    var labelForContentY: ((CGFloat) -> String?)?
    /// Scroll so that content y is at the top.
    var onScrub: ((CGFloat) -> Void)?
    /// Hover feedback: (label, y in this view's coordinates) or nil to hide.
    var onHover: ((String?, CGFloat) -> Void)?

    private var tracking: NSTrackingArea?
    private var hovering = false { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel("Timeline")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func viewY(forContent y: CGFloat) -> CGFloat {
        bounds.height * min(max(y / max(contentHeight, 1), 0), 1)
    }

    private func contentY(forView y: CGFloat) -> CGFloat {
        contentHeight * min(max(y / max(bounds.height, 1), 0), 1)
    }

    override func draw(_ dirtyRect: NSRect) {
        let alpha: CGFloat = hovering ? 1 : 0.55
        // Track.
        NSColor.secondaryLabelColor.withAlphaComponent(0.12 * alpha).setFill()
        NSBezierPath(roundedRect: NSRect(x: bounds.width - 6, y: 4, width: 3, height: bounds.height - 8), xRadius: 1.5, yRadius: 1.5).fill()
        // Current position.
        let top = viewY(forContent: visibleRange.top)
        let height = max(12, viewY(forContent: visibleRange.top + visibleRange.height) - top)
        NSColor.controlAccentColor.withAlphaComponent(0.8 * alpha).setFill()
        NSBezierPath(roundedRect: NSRect(x: bounds.width - 7, y: top, width: 5, height: height), xRadius: 2.5, yRadius: 2.5).fill()
        // Labels (years, or letters), skipping any that would overlap the previous one.
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10, weight: .semibold),
            .foregroundColor: NSColor.secondaryLabelColor.withAlphaComponent(alpha),
        ]
        var lastY = -CGFloat.infinity
        for marker in markers where marker.kind != .month {
            let y = viewY(forContent: marker.y)
            guard y - lastY >= 14 else { continue }
            let text = marker.label as NSString
            let size = text.size(withAttributes: attributes)
            text.draw(at: NSPoint(x: bounds.width - 10 - size.width, y: min(y, bounds.height - size.height)), withAttributes: attributes)
            lastY = y
        }
        // Month ticks.
        NSColor.tertiaryLabelColor.withAlphaComponent(alpha).setFill()
        for marker in markers where marker.kind == .month {
            NSRect(x: bounds.width - 9, y: viewY(forContent: marker.y), width: 3, height: 1).fill()
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }

    override func mouseExited(with event: NSEvent) {
        hovering = false
        onHover?(nil, 0)
    }

    override func mouseMoved(with event: NSEvent) {
        let y = convert(event.locationInWindow, from: nil).y
        onHover?(labelForContentY?(contentY(forView: y)), y)
    }

    override func mouseDown(with event: NSEvent) { scrub(event) }
    override func mouseDragged(with event: NSEvent) { scrub(event) }

    private func scrub(_ event: NSEvent) {
        let y = convert(event.locationInWindow, from: nil).y
        let content = contentY(forView: y)
        onScrub?(content)
        onHover?(labelForContentY?(content), y)
    }

    // MARK: Accessibility (adjustable: one month per step)

    override func accessibilityValue() -> Any? {
        labelForContentY?(visibleRange.top) ?? ""
    }

    override func accessibilityPerformIncrement() -> Bool { step(1) }
    override func accessibilityPerformDecrement() -> Bool { step(-1) }

    private func step(_ direction: Int) -> Bool {
        let stops = markers.map(\.y).sorted()
        let current = visibleRange.top
        let target = direction > 0 ? stops.first { $0 > current + 1 } : stops.last { $0 < current - 1 }
        guard let target else { return false }
        onScrub?(target)
        return true
    }
}
