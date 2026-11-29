import AppKit
import PhotoshipCore

/// One recycled timeline tile: the uncropped thumbnail filling its frame (specs/003 FR-004),
/// a hover check circle (FR-013), "Can't open" placeholder, style chip and selection ring.
final class PhotoGridItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("PhotoGridItem")

    private let imageLayer = CALayer()
    private let placeholder = NSTextField(labelWithString: "Can’t open")
    private let chip = ChipLabel()
    /// "RAW" (RAW only) or "RAW+J" (RAW + JPEG/HEIC pair) in the top-right corner.
    private let rawBadge = ChipLabel()
    private let circle = NSImageView()
    private var loadTask: Task<Void, Never>?
    private(set) var photoID: PhotoID?
    private var renderKey: String?
    private var hovering = false { didSet { updateCircle() } }
    private var selectionMode = false

    override func loadView() {
        let root = ItemRootView()
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor
        root.layer?.masksToBounds = true
        root.owner = self

        // Aspect-fill: the layout already sized the frame to the photo's shape, so nothing is
        // cropped except panoramas beyond the clamp limits.
        imageLayer.contentsGravity = .resizeAspectFill
        imageLayer.masksToBounds = true
        root.layer?.addSublayer(imageLayer)

        placeholder.font = .systemFont(ofSize: 11, weight: .medium)
        placeholder.textColor = .secondaryLabelColor
        placeholder.alignment = .center
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        placeholder.isHidden = true

        chip.translatesAutoresizingMaskIntoConstraints = false
        chip.isHidden = true

        circle.translatesAutoresizingMaskIntoConstraints = false
        circle.imageScaling = .scaleProportionallyUpOrDown
        circle.isHidden = true
        circle.wantsLayer = true
        circle.shadow = {
            let shadow = NSShadow()
            shadow.shadowBlurRadius = 2
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.5)
            return shadow
        }()

        rawBadge.translatesAutoresizingMaskIntoConstraints = false
        rawBadge.font = .systemFont(ofSize: 9, weight: .bold)
        rawBadge.isHidden = true

        root.addSubview(placeholder)
        root.addSubview(chip)
        root.addSubview(rawBadge)
        root.addSubview(circle)
        NSLayoutConstraint.activate([
            placeholder.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            placeholder.centerYAnchor.constraint(equalTo: root.centerYAnchor),
            chip.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 6),
            chip.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -6),
            chip.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -6),
            rawBadge.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -6),
            rawBadge.topAnchor.constraint(equalTo: root.topAnchor, constant: 6),
            circle.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 6),
            circle.topAnchor.constraint(equalTo: root.topAnchor, constant: 6),
            circle.widthAnchor.constraint(equalToConstant: 20),
            circle.heightAnchor.constraint(equalToConstant: 20),
        ])
        view = root
        updateSelectionAppearance()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let inset: CGFloat = isSelected ? min(10, view.bounds.width * 0.06) : 0
        imageLayer.frame = view.bounds.insetBy(dx: inset, dy: inset)
        CATransaction.commit()
        // Small Week/Month/Year tiles are too narrow for the words; show a sign with the words as a tooltip.
        let narrow = view.bounds.width < 72
        placeholder.stringValue = narrow ? "⚠︎" : "Can’t open"
        placeholder.toolTip = narrow ? "Can’t open" : nil
    }

    override var isSelected: Bool {
        didSet { updateSelectionAppearance() }
    }

    override var highlightState: NSCollectionViewItem.HighlightState {
        didSet { updateSelectionAppearance() }
    }

    private func updateSelectionAppearance() {
        let selected = isSelected || highlightState == .forSelection
        view.layer?.borderWidth = selected ? 2 : 0
        view.layer?.borderColor = NSColor.controlAccentColor.cgColor
        view.layer?.backgroundColor = (selected ? NSColor.controlAccentColor.withAlphaComponent(0.18) : NSColor.quaternaryLabelColor).cgColor
        view.needsLayout = true
        updateCircle()
    }

    /// Circle: hidden normally, empty on hover, always visible in selection mode, filled when selected.
    private func updateCircle() {
        let selected = isSelected
        circle.isHidden = !(hovering || selectionMode || selected) || photoID == nil
        let symbol = selected ? "checkmark.circle.fill" : "circle"
        circle.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 18, weight: .medium))
        circle.contentTintColor = selected ? .controlAccentColor : .white
        let name = photoID ?? "photo"
        circle.setAccessibilityLabel(selected ? "Deselect \(name)" : "Select \(name)")
    }

    /// Whether a point (in the collection view's coordinates) hits the check circle (FR-013).
    func circleHit(_ point: NSPoint, in collectionView: NSView) -> Bool {
        let local = view.convert(point, from: collectionView)
        return circle.frame.insetBy(dx: -6, dy: -6).contains(local) && view.bounds.contains(local)
    }

    fileprivate func setHovering(_ value: Bool) { hovering = value }

    override func prepareForReuse() {
        super.prepareForReuse()
        loadTask?.cancel()
        loadTask = nil
        imageLayer.contents = nil
        placeholder.isHidden = true
        chip.isHidden = true
        photoID = nil
        renderKey = nil
        hovering = false
    }

    struct Configuration {
        var photo: Photo
        var folder: URL
        var pixelSize: Int
        var assignment: StyleAssignment?
        /// Display name of the assigned style, or nil when the style ID is unknown.
        var styleName: String?
        var showChip: Bool
        var selectionMode: Bool
        var thumbnails: ThumbnailService
        var onImageShown: @MainActor () -> Void
    }

    func configure(_ config: Configuration) {
        let photo = config.photo
        photoID = photo.fileName
        selectionMode = config.selectionMode
        updateCircle()
        let key = "\(photo.fileName)|\(photo.fileSize)|\(photo.modifiedAt.timeIntervalSince1970)|\(config.pixelSize)|\(config.assignment?.styleID ?? "")|\(config.assignment?.strength ?? -1)"
        configureChip(config)
        rawBadge.isHidden = !(config.showChip && photo.hasRAW)
        rawBadge.stringValue = photo.format == .raw ? "RAW" : "RAW+J"
        configureAccessibility(config)
        if photo.loadState == .unreadable {
            loadTask?.cancel()
            imageLayer.contents = nil
            placeholder.isHidden = false
            renderKey = key
            return
        }
        guard key != renderKey else { return }
        renderKey = key
        placeholder.isHidden = true
        loadTask?.cancel()
        // Only style the tile when the style is known (unknown IDs render as Original).
        let style = config.styleName != nil ? config.assignment : nil
        loadTask = Task { [weak self] in
            let image = await config.thumbnails.thumbnail(for: photo, in: config.folder, maxPixelSize: config.pixelSize, style: style)
            guard !Task.isCancelled, let self, self.photoID == photo.fileName else { return }
            if let image {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                self.imageLayer.contents = image
                CATransaction.commit()
                self.placeholder.isHidden = true
                config.onImageShown()
            } else {
                self.imageLayer.contents = nil
                self.placeholder.isHidden = false
            }
        }
    }

    /// Refreshes only the selection-mode circle state (no reload).
    func setSelectionMode(_ mode: Bool) {
        guard mode != selectionMode else { return }
        selectionMode = mode
        updateCircle()
    }

    private func configureChip(_ config: Configuration) {
        guard config.showChip, let assignment = config.assignment else {
            chip.isHidden = true
            return
        }
        chip.isHidden = false
        if let name = config.styleName {
            chip.stringValue = name
            chip.isWarning = false
        } else {
            chip.stringValue = "⚠︎ \(assignment.styleID)"
            chip.isWarning = true
        }
    }

    private func configureAccessibility(_ config: Configuration) {
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.image)
        var label = config.photo.fileName
        if config.photo.hasRAW { label += config.photo.format == .raw ? ", RAW" : ", with RAW" }
        if config.photo.loadState == .unreadable { label += ", can’t open" }
        if let name = config.styleName { label += ", style \(name)" }
        else if config.assignment != nil { label += ", unknown style" }
        view.setAccessibilityLabel(label)
    }
}

/// The item's root view: tracks hover to show the check circle.
private final class ItemRootView: NSView {
    weak var owner: PhotoGridItem?
    private var tracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { owner?.setHovering(true) }
    override func mouseExited(with event: NSEvent) { owner?.setHovering(false) }
}

/// A small rounded label for the style name.
final class ChipLabel: NSTextField {
    var isWarning = false { didSet { updateColors() } }

    init() {
        super.init(frame: .zero)
        isEditable = false
        isBordered = false
        isSelectable = false
        drawsBackground = false
        font = .systemFont(ofSize: 10, weight: .semibold)
        lineBreakMode = .byTruncatingTail
        wantsLayer = true
        layer?.cornerRadius = 4
        updateColors()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var intrinsicContentSize: NSSize {
        let size = super.intrinsicContentSize
        return NSSize(width: size.width + 10, height: size.height + 4)
    }

    private func updateColors() {
        textColor = .white
        alignment = .center
        layer?.backgroundColor = (isWarning ? NSColor.systemOrange : NSColor.black.withAlphaComponent(0.6)).cgColor
    }
}
