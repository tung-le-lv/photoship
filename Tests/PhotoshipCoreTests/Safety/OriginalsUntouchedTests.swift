import CryptoKit
import Foundation
import Testing
@testable import PhotoshipCore

/// FR-028 / SC-007: a full scan → thumbnails → style → export run leaves every original
/// byte-identical, and the only new files are export files.
@Suite(.serialized) struct OriginalsUntouchedTests {
    /// Relative path → SHA-256 for every file under `root`, including hidden files and subfolders.
    static func checksums(_ root: URL) throws -> [String: String] {
        var result: [String: String] = [:]
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey])!
        for case let url as URL in enumerator {
            guard (try url.resourceValues(forKeys: [.isRegularFileKey])).isRegularFile == true else { continue }
            let relative = String(url.resolvingSymlinksInPath().path.dropFirst(root.resolvingSymlinksInPath().path.count + 1))
            result[relative] = SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
        }
        return result
    }

    @Test func fullWorkflowLeavesOriginalsByteIdentical() async throws {
        let dir = TempDir("safety")
        let folder = try dir.copyFixtureFolder("folder-sample")
        let before = try Self.checksums(folder)
        #expect(before.count >= 8)

        // Scan and metadata.
        let session = FolderSession(url: folder, dataStore: AppDataStore(root: dir.file("support")))
        await session.open()
        let photos = await session.currentSnapshot.photos

        // Thumbnails, plain and styled.
        let renderer = StyleTestSupport.renderer
        let thumbnails = ThumbnailService(diskCache: ThumbnailDiskCache(root: dir.file("thumbs")))
        thumbnails.setStyleTransform { image, assignment in renderer.render(image, assignment: assignment) }
        for photo in photos {
            _ = await thumbnails.thumbnail(for: photo, in: folder, maxPixelSize: 128)
            _ = await thumbnails.thumbnail(for: photo, in: folder, maxPixelSize: 128,
                                           style: StyleAssignment(photoID: photo.fileName, styleID: "sepia"))
        }

        // Assign styles to everything.
        let styles = StyleCatalog.bundled.styles.map(\.id)
        var assignments: [PhotoID: StyleAssignment] = [:]
        for (i, photo) in photos.enumerated() {
            assignments[photo.fileName] = StyleAssignment(photoID: photo.fileName, styleID: styles[i % styles.count], strength: 70)
        }
        session.store.setAssignments(assignments)

        // Export to a separate destination, then into the source folder itself.
        let service = ExportService(renderer: renderer)
        let separate = dir.file("exports")
        try FileManager.default.createDirectory(at: separate, withIntermediateDirectories: true)
        for destination in [separate, folder] {
            let job = ExportJob.make(photos: photos, assignments: assignments, catalog: .bundled,
                                     settings: ExportSettings(), destination: destination, sourceFolder: folder)
            let result = await service.run(job)
            #expect(result.state == .completed)
            #expect(result.exportedCount == photos.filter { $0.loadState != .unreadable }.count)
        }
        await session.close()

        let after = try Self.checksums(folder)
        for (path, hash) in before {
            #expect(after[path] == hash, "original changed or missing: \(path)")
        }
        let added = Set(after.keys).subtracting(before.keys)
        #expect(!added.isEmpty)
        for path in added {
            // Exports keep their source's format, so any of the four extensions is expected.
            let matchesContract = styles.contains { style in
                ExportFormat.allCases.contains { path.hasSuffix("-\(style).\($0.fileExtension)") }
            } && !path.contains("/")
            #expect(matchesContract, "unexpected file in source folder: \(path)")
        }
    }
}
