import CoreGraphics
import Foundation

/// Limits concurrent work; the most recent request is served first (LIFO), so tiles that just
/// scrolled into view win over ones requested earlier.
actor LIFOLimiter {
    private var available: Int
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(_ permits: Int) { available = max(1, permits) }

    func acquire() async {
        if available > 0 {
            available -= 1
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    func release() {
        if let next = waiters.popLast() {
            next.resume()
        } else {
            available += 1
        }
    }
}

private final class ImageBox {
    let image: CGImage
    init(_ image: CGImage) { self.image = image }
}

/// Thumbnails for the grid and style panel (research R4, R5): a cost-limited memory cache in front
/// of the disk cache, deduplicated in-flight decodes, prefetch, and cancellation.
public final class ThumbnailService: @unchecked Sendable {
    /// Renders a styled variant from a base thumbnail. Set by the style layer (US2).
    public typealias StyleTransform = @Sendable (CGImage, StyleAssignment) -> CGImage?

    public static let maxThumbnailPixels = 512

    public let diskCache: ThumbnailDiskCache
    private let memory = NSCache<NSString, ImageBox>()
    private let lock = NSLock()
    private var inflight: [String: Job] = [:]
    private var prefetchTasks: [String: Task<Void, Never>] = [:]
    private var transform: StyleTransform?
    private var _decodeCount = 0
    private let limiter = LIFOLimiter(ProcessInfo.processInfo.activeProcessorCount)

    private final class Job: @unchecked Sendable {
        var waiters = 0
        var task: Task<CGImage?, Never>?
    }

    public init(diskCache: ThumbnailDiskCache = ThumbnailDiskCache(), memoryCostLimit: Int = 256 * 1024 * 1024) {
        self.diskCache = diskCache
        memory.totalCostLimit = memoryCostLimit
    }

    /// Number of source-file decodes performed (for tests and the benchmark).
    public var decodeCount: Int { lock.withLock { _decodeCount } }

    public func setStyleTransform(_ transform: StyleTransform?) {
        lock.withLock { self.transform = transform }
        memory.removeAllObjects()
    }

    /// About 3 screens of tiles (research R5).
    public func setMemoryCostLimit(_ bytes: Int) { memory.totalCostLimit = bytes }

    public func removeAllFromMemory() { memory.removeAllObjects() }

    /// Max pixel size for a tile: tile points × backing scale, capped at 512.
    public static func pixelSize(forTilePoints points: Double, scale: Double) -> Int {
        min(maxThumbnailPixels, Int((points * scale).rounded(.up)))
    }

    /// Returns the (optionally styled) thumbnail, or nil when the photo can't be decoded.
    public func thumbnail(for photo: Photo, in folder: URL, maxPixelSize: Int, style: StyleAssignment? = nil) async -> CGImage? {
        let url = photo.url(in: folder)
        let baseKey = ThumbnailDiskCache.key(path: url.path, fileSize: photo.fileSize, modifiedAt: photo.modifiedAt, maxPixelSize: maxPixelSize)
        guard let base = await baseThumbnail(key: baseKey, url: url, maxPixelSize: maxPixelSize) else { return nil }
        guard let style, style.strength > 0, let transform = lock.withLock({ self.transform }) else { return base }
        let styledKey = "\(baseKey)|\(style.styleID)|\(style.strength)" as NSString
        if let hit = memory.object(forKey: styledKey) { return hit.image }
        guard !Task.isCancelled else { return nil }
        let styled = await Task.detached(priority: .userInitiated) { transform(base, style) }.value
        if let styled {
            memory.setObject(ImageBox(styled), forKey: styledKey, cost: styled.bytesPerRow * styled.height)
        }
        return styled ?? base
    }

    /// Starts loading thumbnails ahead of need.
    public func prefetch(_ photos: [Photo], in folder: URL, maxPixelSize: Int) {
        for photo in photos {
            let key = prefetchKey(photo, maxPixelSize)
            let shouldStart = lock.withLock { prefetchTasks[key] == nil }
            guard shouldStart else { continue }
            let task = Task.detached(priority: .utility) { [weak self] in
                _ = await self?.thumbnail(for: photo, in: folder, maxPixelSize: maxPixelSize)
                _ = self?.lock.withLock { self?.prefetchTasks.removeValue(forKey: key) }
            }
            lock.withLock { prefetchTasks[key] = task }
        }
    }

    public func cancelPrefetch(_ photos: [Photo], maxPixelSize: Int) {
        let tasks: [Task<Void, Never>] = lock.withLock {
            photos.compactMap { prefetchTasks.removeValue(forKey: prefetchKey($0, maxPixelSize)) }
        }
        tasks.forEach { $0.cancel() }
    }

    private func prefetchKey(_ photo: Photo, _ size: Int) -> String { "\(photo.fileName)|\(size)" }

    // MARK: Base thumbnails

    private func baseThumbnail(key: String, url: URL, maxPixelSize: Int) async -> CGImage? {
        if let hit = memory.object(forKey: key as NSString) { return hit.image }
        let job: Job = lock.withLock {
            if let existing = inflight[key] {
                existing.waiters += 1
                return existing
            }
            let job = Job()
            job.waiters = 1
            inflight[key] = job
            job.task = Task.detached(priority: .userInitiated) { [weak self] in
                await self?.produce(key: key, url: url, maxPixelSize: maxPixelSize, job: job)
            }
            return job
        }
        let task = lock.withLock { job.task }
        return await withTaskCancellationHandler {
            await task?.value
        } onCancel: {
            lock.withLock { job.waiters -= 1 }
        }
    }

    private func produce(key: String, url: URL, maxPixelSize: Int, job: Job) async -> CGImage? {
        defer { lock.withLock { _ = inflight.removeValue(forKey: key) } }
        if let cached = diskCache.image(forKey: key) {
            memory.setObject(ImageBox(cached), forKey: key as NSString, cost: cached.bytesPerRow * cached.height)
            return cached
        }
        await limiter.acquire()
        // Skip the decode if every caller went away while we waited (tile scrolled off screen).
        let abandoned = lock.withLock { job.waiters <= 0 }
        guard !abandoned else {
            await limiter.release()
            return nil
        }
        let image = try? ImageLoader.downsampled(url: url, maxPixelSize: maxPixelSize)
        await limiter.release()
        lock.withLock { _decodeCount += 1 }
        guard let image else { return nil }
        memory.setObject(ImageBox(image), forKey: key as NSString, cost: image.bytesPerRow * image.height)
        diskCache.store(image, forKey: key)
        return image
    }
}
