import AppKit
import PhotoshipCore

/// A date heading in the timeline (specs/003 FR-003) with a check circle that selects the whole
/// section (FR-014). Transparent in place; while pinned it shows a blurred backdrop so the
/// heading stays readable over the photos scrolling beneath it.
final class SectionHeaderView: NSView, NSCollectionViewElement {
    static let identifier = NSUserInterfaceItemIdentifier("SectionHeaderView")

    private let backdrop = NSVisualEffectView()
    private let label = NSTextField(labelWithString: "")
    private let circle = NSButton()
    private var tracking: NSTrackingArea?
    private var hovering = false { didSet { updateCircle() } }
    private var state: TimelineSelection.SectionState = .none
    private var selectionMode = false
    private var sectionID: String?
    private var onToggle: ((String) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        backdrop.material = .headerView
        backdrop.blendingMode = .withinWindow
        backdrop.state = .followsWindowActiveState
        backdrop.isHidden = true
        backdrop.frame = bounds
        backdrop.autoresizingMask = [.width, .height]
        addSubview(backdrop)

        circle.isBordered = false
        circle.bezelStyle = .regularSquare
        circle.imagePosition = .imageOnly
        circle.target = self
        circle.action = #selector(toggle)
        circle.translatesAutoresizingMaskIntoConstraints = false

        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = .labelColor
        label.translatesAutoresizingMaskIntoConstraints = false

        addSubview(circle)
        addSubview(label)
        NSLayoutConstraint.activate([
            circle.leadingAnchor.constraint(equalTo: leadingAnchor),
            circle.centerYAnchor.constraint(equalTo: centerYAnchor),
            circle.widthAnchor.constraint(equalToConstant: 20),
            circle.heightAnchor.constraint(equalToConstant: 20),
            label.leadingAnchor.constraint(equalTo: circle.trailingAnchor, constant: 6),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
        ])
        updateCircle()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func apply(_ layoutAttributes: NSCollectionViewLayoutAttributes) {
        backdrop.isHidden = !((layoutAttributes as? TimelineHeaderAttributes)?.isPinned ?? false)
    }

    func configure(section: DateSection, state: TimelineSelection.SectionState, selectionMode: Bool, onToggle: @escaping (String) -> Void) {
        sectionID = section.id
        label.stringValue = section.title
        let size: CGFloat = switch section.kind {
        case .year: 17
        case .month: 15
        default: 13
        }
        label.font = .systemFont(ofSize: size, weight: .semibold)
        self.state = state
        self.selectionMode = selectionMode
        self.onToggle = onToggle
        updateCircle()
        circle.setAccessibilityLabel(state == .all ? "Deselect all photos from \(section.title)" : "Select all photos from \(section.title)")
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(section.title)
    }

    private func updateCircle() {
        let visible = hovering || selectionMode || state != .none
        circle.isHidden = !visible
        let symbol: String
        switch state {
        case .all: symbol = "checkmark.circle.fill"
        case .some: symbol = "minus.circle.fill"
        case .none: symbol = "circle"
        }
        circle.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .regular))
        circle.contentTintColor = state == .none ? .secondaryLabelColor : .controlAccentColor
    }

    @objc private func toggle() {
        if let sectionID { onToggle?(sectionID) }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func prepareForReuse() {
        super.prepareForReuse()
        hovering = false
        sectionID = nil
        onToggle = nil
    }
}
