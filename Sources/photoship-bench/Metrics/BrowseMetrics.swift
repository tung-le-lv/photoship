import Foundation
import PhotoshipCore

/// US1 budgets: scan-cold, scan-warm, viewer-open, memory-peak (contracts/benchmark-cli.md).
enum BrowseMetrics {
    /// Tiles on the first screen.
    static let firstScreenTiles = 40
    /// Medium tile (192 pt) at 2x.
    static let tilePixels = ThumbnailService.pixelSize(forTilePoints: ThumbnailSize.medium.points, scale: 2)

    static let all: [Metric] = [
        Metric(id: "scan-cold", budgetMs: 1000) { ctx in
            let env = Env(scratch: ctx.scratch)
            env.clear()
            return try await measureMs { try await openAndShowFirstScreen(ctx.folder, env: env) }
        },
        Metric(id: "scan-warm", budgetMs: 300) { ctx in
            let env = Env(scratch: ctx.scratch)
            env.clear()
            try await openAndShowFirstScreen(ctx.folder, env: env) // warm the index and disk cache
            env.dataStore.flushAll()
            return try await measureMs { try await openAndShowFirstScreen(ctx.folder, env: env) }
        },
        Metric(id: "viewer-open", budgetMs: 200) { ctx in
            let files = try FolderScanner.scan(ctx.folder).sorted { $0.name < $1.name }
            guard let file = files.randomElement() else { throw BenchError.emptyFolder }
            let url = ctx.folder.appendingPathComponent(file.name)
            return try await measureMs { _ = try await ImageLoader.loadDownsampled(url: url, maxPixelSize: 3024) }
        },
        Metric(id: "memory-peak", budgetMs: 1536, unit: "MB") { ctx in
            let env = Env(scratch: ctx.scratch)
            env.clear()
            let sampler = MemorySampler()
            sampler.start()
            let session = FolderSession(url: ctx.folder, dataStore: env.dataStore)
            let snapshot = try await openSession(session)
            let service = ThumbnailService(diskCache: env.diskCache)
            // Request every thumbnail, as a full scroll through the folder would.
            await withTaskGroup(of: Void.self) { group in
                for photo in snapshot.photos {
                    group.addTask { _ = await service.thumbnail(for: photo, in: ctx.folder, maxPixelSize: tilePixels) }
                }
            }
            await session.close()
            return Double(sampler.stop()) / 1_048_576
        },
    ]

    struct Env {
        let dataStore: AppDataStore
        let diskCache: ThumbnailDiskCache
        let root: URL

        init(scratch: URL) {
            root = scratch.appendingPathComponent("browse-env")
            dataStore = AppDataStore(root: root.appendingPathComponent("support"))
            diskCache = ThumbnailDiskCache(root: root.appendingPathComponent("thumbs"))
        }

        func clear() { try? FileManager.default.removeItem(at: root) }
    }

    /// Folder chosen → scanned, sorted, and the first screen of thumbnails decoded.
    static func openAndShowFirstScreen(_ folder: URL, env: Env) async throws {
        let session = FolderSession(url: folder, dataStore: env.dataStore)
        let snapshot = try await openSession(session)
        let service = ThumbnailService(diskCache: env.diskCache)
        let first = snapshot.photos.prefix(firstScreenTiles)
        await withTaskGroup(of: Void.self) { group in
            for photo in first {
                group.addTask { _ = await service.thumbnail(for: photo, in: folder, maxPixelSize: tilePixels) }
            }
        }
        await session.close()
    }

    static func openSession(_ session: FolderSession) async throws -> FolderSession.Snapshot {
        async let opening: Void = session.open()
        for await snapshot in session.snapshots where snapshot.availability != .scanning {
            await opening
            guard snapshot.availability == .available else { throw BenchError.folderUnavailable }
            return snapshot
        }
        throw BenchError.folderUnavailable
    }
}

enum BenchError: Error { case emptyFolder, folderUnavailable }

/// Samples the process footprint every 10 ms and keeps the peak.
final class MemorySampler: @unchecked Sendable {
    private let lock = NSLock()
    private var peak: UInt64 = 0
    private var timer: DispatchSourceTimer?

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now(), repeating: .milliseconds(10))
        timer.setEventHandler { [weak self] in
            let now = Machine.residentBytes
            self?.lock.withLock { if now > self!.peak { self!.peak = now } }
        }
        timer.resume()
        self.timer = timer
    }

    func stop() -> UInt64 {
        timer?.cancel()
        let now = Machine.residentBytes
        return lock.withLock { max(peak, now) }
    }
}
