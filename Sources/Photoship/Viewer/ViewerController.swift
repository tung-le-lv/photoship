import AppKit
import CoreImage
import Observation
import PhotoshipCore

/// Loads the viewed photo: a screen-sized preview first, full resolution only for 1:1 zoom.
@MainActor @Observable
final class ViewerController {
    private(set) var photoID: PhotoID?
    private(set) var preview: CGImage?
    private(set) var fullResolution: CGImage?
    private(set) var isLoadingFull = false
    private(set) var failed = false
    /// The base image rendered through the current style (nil = show the base image).
    private(set) var styled: CGImage?

    @ObservationIgnored private var fullTask: Task<Void, Never>?

    /// Longest edge for the screen-sized preview: the main screen in pixels.
    static var previewPixelSize: Int {
        let screen = NSScreen.main
        let size = screen?.frame.size ?? CGSize(width: 1728, height: 1117)
        return Int(max(size.width, size.height) * (screen?.backingScaleFactor ?? 2))
    }

    func load(_ photo: Photo, folder: URL) async {
        guard photo.fileName != photoID || preview == nil else { return }
        fullTask?.cancel()
        photoID = photo.fileName
        fullResolution = nil
        styled = nil
        isLoadingFull = false
        failed = false
        let url = photo.url(in: folder)
        let size = Self.previewPixelSize
        do {
            let image = try await ImageLoader.loadDownsampled(url: url, maxPixelSize: size)
            guard photoID == photo.fileName else { return }
            preview = image
        } catch {
            guard photoID == photo.fileName else { return }
            preview = nil
            failed = true
        }
    }

    /// Loads full resolution in the background (1:1 zoom).
    func loadFullResolution(_ photo: Photo, folder: URL) {
        guard fullResolution == nil, !isLoadingFull, photo.fileName == photoID else { return }
        isLoadingFull = true
        let url = photo.url(in: folder)
        fullTask = Task { [weak self] in
            let image = try? await ImageLoader.loadFullResolution(url: url)
            guard let self, !Task.isCancelled, self.photoID == photo.fileName else { return }
            self.fullResolution = image
            self.isLoadingFull = false
        }
    }

    @ObservationIgnored private var pendingRender: (assignment: StyleAssignment, base: CGImage, renderer: StyleRenderer)?
    @ObservationIgnored private var isRendering = false
    @ObservationIgnored private var renderGeneration = 0

    /// Renders the current base image through the style (FR-012).
    ///
    /// Renders are coalesced: at most one runs at a time, and while it runs only the latest request
    /// is kept, so dragging the strength slider never queues stale work (US4).
    func renderStyle(_ assignment: StyleAssignment?, mode: AppModel.ZoomMode, renderer: StyleRenderer) {
        renderGeneration += 1
        guard let base = baseImage(for: mode) else { return }
        guard let assignment, assignment.strength > 0, renderer.catalog.contains(assignment.styleID) else {
            pendingRender = nil
            styled = nil
            return
        }
        pendingRender = (assignment, base, renderer)
        guard !isRendering else { return }
        isRendering = true
        Task { [weak self] in
            while let self, let request = self.pendingRender {
                self.pendingRender = nil
                let generation = self.renderGeneration
                let signpost = Signposts.beginStylePreview()
                let result = await Task.detached(priority: .userInitiated) {
                    request.renderer.render(request.base, assignment: request.assignment)
                }.value
                Signposts.endStylePreview(signpost)
                // Show the result unless a newer, non-render change (e.g. back to Original) superseded it.
                if self.renderGeneration == generation || self.pendingRender != nil {
                    if self.pendingRender == nil { self.styled = result }
                }
            }
            self?.isRendering = false
        }
    }

    /// The image to show: original while comparing, otherwise the styled render when available.
    func displayImage(mode: AppModel.ZoomMode, comparing: Bool) -> CGImage? {
        let base = baseImage(for: mode)
        if comparing { return base }
        return styled ?? base
    }

    /// The best available image for the current zoom.
    func baseImage(for mode: AppModel.ZoomMode) -> CGImage? {
        mode == .actual ? (fullResolution ?? preview) : preview
    }
}
