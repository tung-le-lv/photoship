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
    /// Screen-sized previews of the photos around the current one, decoded ahead so ← → (and the
    /// next photo after Move to Trash) show instantly, even from a slow SD card.
    @ObservationIgnored private var cache: [String: CGImage] = [:]
    @ObservationIgnored private var prefetching: [String: Task<Void, Never>] = [:]

    private static func key(_ photo: Photo) -> String { "\(photo.fileName)|\(photo.modifiedAt.timeIntervalSince1970)" }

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
        if let cached = cache[Self.key(photo)] {
            preview = cached
            return
        }
        if let pending = prefetching[Self.key(photo)] {
            await pending.value
            if photoID == photo.fileName, let cached = cache[Self.key(photo)] {
                preview = cached
                return
            }
        }
        let url = photo.url(in: folder)
        let size = Self.previewPixelSize
        do {
            let image = try await ImageLoader.loadDownsampled(url: url, maxPixelSize: size)
            guard photoID == photo.fileName else { return }
            preview = image
            cache[Self.key(photo)] = image
        } catch {
            guard photoID == photo.fileName else { return }
            preview = nil
            failed = true
        }
    }

    /// Decodes the neighbours' previews in the background and forgets everything else, so at most
    /// the current photo plus `neighbours` stay in memory (about 30 MB each at Retina size).
    func prefetch(_ neighbours: [Photo], current: Photo, folder: URL) {
        let keep = Set(([current] + neighbours).map(Self.key))
        cache = cache.filter { keep.contains($0.key) }
        for (key, task) in prefetching where !keep.contains(key) {
            task.cancel()
            prefetching[key] = nil
        }
        let size = Self.previewPixelSize
        for photo in neighbours {
            let key = Self.key(photo)
            guard cache[key] == nil, prefetching[key] == nil, photo.loadState != .unreadable else { continue }
            let url = photo.url(in: folder)
            prefetching[key] = Task { [weak self] in
                let image = try? await ImageLoader.loadDownsampled(url: url, maxPixelSize: size)
                guard let self, !Task.isCancelled else { return }
                self.prefetching[key] = nil
                if let image { self.cache[key] = image }
            }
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
