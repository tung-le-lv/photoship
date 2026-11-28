import AppKit
import PhotoshipCore

/// One recycled grid tile: thumbnail, "Can't open" placeholder, style chip, selection ring.
final class PhotoGridItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("PhotoGridItem")

    private let thumbnailView = NSImageView()
    private let placeholder = NSTextField(labelWithString: "Can’t open")
    private let chip = ChipLabel()
    private var loadTask: Task<Void, Never>?
    private(set) var photoID: PhotoID?
    private var renderKey: String?

    override func loadView() {
        let root = NSView()
        root.wantsLayer = true
        root.layer?.cornerRadius = 6
        root.layer?.masksToBounds = true
        root.layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor

        thumbnailView.imageScaling = .scaleProportionallyUpOrDown
        thumbnailView.imageAlignment = .alignCenter
        thumbnailView.translatesAutoresizingMaskIntoConstraints = false
        thumbnailView.wantsLayer = true

        placeholder.font = .systemFont(ofSize: 11, weight: .medium)
        placeholder.textColor = .secondaryLabelColor
        placeholder.alignment = .center
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        placeholder.isHidden = true

        chip.translatesAutoresizingMaskIntoConstraints = false
        chip.isHidden = true

        root.addSubview(thumbnailView)
        root.addSubview(placeholder)
        root.addSubview(chip)
        NSLayoutConstraint.activate([
            thumbnailView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 4),
            thumbnailView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -4),
            thumbnailView.topAnchor.constraint(equalTo: root.topAnchor, constant: 4),
            thumbnailView.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -4),
            placeholder.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            placeholder.centerYAnchor.constraint(equalTo: root.centerYAnchor),
            chip.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 8),
            chip.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -8),
            chip.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -8),
        ])
        view = root
        updateSelectionAppearance()
    }

    override var isSelected: Bool {
        didSet { updateSelectionAppearance() }
    }

    override var highlightState: NSCollectionViewItem.HighlightState {
        didSet { updateSelectionAppearance() }
    }

    private func updateSelectionAppearance() {
        let selected = isSelected || highlightState == .forSelection
        view.layer?.borderWidth = selected ? 3 : 0
        view.layer?.borderColor = NSColor.controlAccentColor.cgColor
        view.layer?.backgroundColor = (selected ? NSColor.selectedContentBackgroundColor.withAlphaComponent(0.25) : NSColor.quaternaryLabelColor).cgColor
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        loadTask?.cancel()
        loadTask = nil
        thumbnailView.image = nil
        placeholder.isHidden = true
        chip.isHidden = true
        photoID = nil
        renderKey = nil
    }

    struct Configuration {
        var photo: Photo
        var folder: URL
        var pixelSize: Int
        var assignment: StyleAssignment?
        /// Display name of the assigned style, or nil when the style ID is unknown.
        var styleName: String?
        var thumbnails: ThumbnailService
        var onImageShown: @MainActor () -> Void
    }

    func configure(_ config: Configuration) {
        let photo = config.photo
        photoID = photo.fileName
        let key = "\(photo.fileName)|\(photo.fileSize)|\(photo.modifiedAt.timeIntervalSince1970)|\(config.pixelSize)|\(config.assignment?.styleID ?? "")|\(config.assignment?.strength ?? -1)"
        configureChip(config)
        configureAccessibility(config)
        if photo.loadState == .unreadable {
            loadTask?.cancel()
            thumbnailView.image = nil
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
                self.thumbnailView.image = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
                self.placeholder.isHidden = true
                config.onImageShown()
            } else {
                self.thumbnailView.image = nil
                self.placeholder.isHidden = false
            }
        }
    }

    private func configureChip(_ config: Configuration) {
        guard let assignment = config.assignment else {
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
        if config.photo.loadState == .unreadable { label += ", can’t open" }
        if let name = config.styleName { label += ", style \(name)" }
        else if config.assignment != nil { label += ", unknown style" }
        view.setAccessibilityLabel(label)
    }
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

    override func draw(_ dirtyRect: NSRect) {
        // Inset text so the padding from intrinsicContentSize is balanced.
        super.draw(dirtyRect.insetBy(dx: 0, dy: 0))
    }

    private func updateColors() {
        textColor = .white
        alignment = .center
        layer?.backgroundColor = (isWarning ? NSColor.systemOrange : NSColor.black.withAlphaComponent(0.6)).cgColor
    }
}
