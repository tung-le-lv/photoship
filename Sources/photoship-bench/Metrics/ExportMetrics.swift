import Foundation
import PhotoshipCore

/// US3 budgets: single 24 MP export and a 100-photo batch (SC-005).
enum ExportMetrics {
    static let all: [Metric] = [
        Metric(id: "export-single", budgetMs: 2000) { ctx in
            let renderer = StyleRenderer()
            let files = try FolderScanner.scan(ctx.folder).sorted { $0.name < $1.name }
            guard let file = files.first(where: { $0.format == .jpeg }) ?? files.first else { throw BenchError.emptyFolder }
            let destination = try freshDirectory(ctx.scratch, "export-single")
            defer { try? FileManager.default.removeItem(at: destination) }
            let source = ctx.folder.appendingPathComponent(file.name)
            let assignment = StyleAssignment(photoID: file.name, styleID: "nostalgic")
            return try await measureMs {
                _ = try ExportService.exportOne(source: source, assignment: assignment, settings: ExportSettings(),
                                                destination: destination, renderer: renderer)
            }
        },
        Metric(id: "export-100", budgetMs: 60000) { ctx in
            let renderer = StyleRenderer()
            let styles = renderer.catalog.styles.map(\.id)
            let files = Array(try FolderScanner.scan(ctx.folder).sorted { $0.name < $1.name }.prefix(100))
            let photos = files.map { Photo(fileID: $0.fileID, fileName: $0.name, format: $0.format, fileSize: $0.fileSize,
                                           modifiedAt: $0.modifiedAt, loadState: .ready) }
            var assignments: [PhotoID: StyleAssignment] = [:]
            for (i, photo) in photos.enumerated() {
                assignments[photo.fileName] = StyleAssignment(photoID: photo.fileName, styleID: styles[i % styles.count])
            }
            let destination = try freshDirectory(ctx.scratch, "export-100")
            defer { try? FileManager.default.removeItem(at: destination) }
            let job = ExportJob.make(photos: photos, assignments: assignments, catalog: renderer.catalog,
                                     settings: ExportSettings(), destination: destination, sourceFolder: ctx.folder)
            let service = ExportService(renderer: renderer)
            var final: ExportJob?
            let ms = await measureMs { final = await service.run(job) }
            guard final?.state == .completed else { throw BenchError.folderUnavailable }
            return ms
        },
    ]

    static func freshDirectory(_ scratch: URL, _ name: String) throws -> URL {
        let url = scratch.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
