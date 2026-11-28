import AppKit
import SwiftUI

/// Fit-to-window or 1:1 display with pan and pinch zoom (research R8).
/// The document is always sized to the photo's pixel dimensions (in points at the screen's scale),
/// so swapping the screen-sized preview for the full-resolution image keeps the layout stable.
struct ZoomableImageView: NSViewRepresentable {
    var image: CGImage?
    var pixelSize: CGSize
    var mode: AppModel.ZoomMode

    func makeNSView(context: Context) -> ZoomScrollView { ZoomScrollView() }

    func updateNSView(_ view: ZoomScrollView, context: Context) {
        view.update(image: image, pixelSize: pixelSize, mode: mode)
    }
}

final class ZoomScrollView: NSScrollView {
    private let imageView = NSImageView()
    private var mode: AppModel.ZoomMode = .fit
    private var pixelSize: CGSize = .zero
    private weak var currentImage: CGImage?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        contentView = CenteringClipView()
        imageView.imageScaling = .scaleAxesIndependently
        imageView.setAccessibilityLabel("Photo")
        documentView = imageView
        hasVerticalScroller = true
        hasHorizontalScroller = true
        autohidesScrollers = true
        allowsMagnification = true
        minMagnification = 0.02
        maxMagnification = 8
        drawsBackground = true
        backgroundColor = .windowBackgroundColor
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func update(image: CGImage?, pixelSize: CGSize, mode: AppModel.ZoomMode) {
        let scale = window?.backingScaleFactor ?? 2
        let sizeChanged = pixelSize != self.pixelSize
        if sizeChanged {
            self.pixelSize = pixelSize
            imageView.frame = CGRect(origin: .zero, size: CGSize(width: max(1, pixelSize.width / scale), height: max(1, pixelSize.height / scale)))
        }
        if image !== currentImage {
            currentImage = image
            imageView.image = image.map { NSImage(cgImage: $0, size: imageView.frame.size) }
        }
        let modeChanged = mode != self.mode
        self.mode = mode
        if sizeChanged || modeChanged {
            switch mode {
            case .fit: fit()
            case .actual: showActualSize()
            }
        }
    }

    override func layout() {
        super.layout()
        if mode == .fit { fit() }
    }

    private func fit() {
        let doc = imageView.frame.size
        guard doc.width > 0, doc.height > 0, bounds.width > 0, bounds.height > 0 else { return }
        let m = min(bounds.width / doc.width, bounds.height / doc.height)
        minMagnification = min(0.02, m)
        magnification = m
    }

    private func showActualSize() {
        let center = CGPoint(x: imageView.frame.midX, y: imageView.frame.midY)
        setMagnification(1, centeredAt: center)
    }
}

/// Keeps a document smaller than the visible area centered.
final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        guard let doc = documentView else { return rect }
        if rect.width > doc.frame.width { rect.origin.x = (doc.frame.width - rect.width) / 2 }
        if rect.height > doc.frame.height { rect.origin.y = (doc.frame.height - rect.height) / 2 }
        return rect
    }
}
