#if DEBUG
import AppKit
import QuartzCore
import SwiftUI

/// Debug-only frame-rate overlay for the grid scrolling check in quickstart.md (Constitution III).
/// Counts display-link callbacks on the main run loop: a blocked main thread delays them, so the
/// number drops below the display rate when scrolling hitches.
struct FPSOverlay: NSViewRepresentable {
    func makeNSView(context: Context) -> FPSView { FPSView() }
    func updateNSView(_ nsView: FPSView, context: Context) {}
}

final class FPSView: NSView {
    private let label = NSTextField(labelWithString: "-- fps")
    private var link: CADisplayLink?
    private var frames = 0
    private var windowStart: CFTimeInterval = 0
    private var last: CFTimeInterval = 0
    private var worstInterval: CFTimeInterval = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.7).cgColor
        layer?.cornerRadius = 6
        label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        label.textColor = .systemGreen
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate()
        guard window != nil else { return }
        let link = displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        if last > 0 { worstInterval = max(worstInterval, now - last) }
        last = now
        if windowStart == 0 { windowStart = now }
        frames += 1
        let elapsed = now - windowStart
        guard elapsed >= 0.5 else { return }
        let fps = Double(frames) / elapsed
        label.stringValue = String(format: "%.0f fps · worst %.0f ms", fps, worstInterval * 1000)
        label.textColor = fps >= 58 ? .systemGreen : fps >= 45 ? .systemYellow : .systemRed
        frames = 0
        windowStart = now
        worstInterval = 0
    }
}
#endif
