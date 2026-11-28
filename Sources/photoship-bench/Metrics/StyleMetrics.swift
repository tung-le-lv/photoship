import CoreGraphics
import Foundation
import PhotoshipCore

/// Style budgets (feature 001 SC-004; feature 002 SC-002, SC-003, SC-006, research R10).
enum StyleMetrics {
    static let previewPixels = 3024

    static let all: [Metric] = [
        // Worst style switch on a 3024×1964 preview, every catalog style, LUTs warm.
        Metric(id: "style-switch", budgetMs: 150) { ctx in
            let renderer = StyleRenderer()
            let preview = try previewImage(ctx.folder)
            for style in renderer.catalog.styles { _ = style.lut }   // warm LUTs; measure rendering only
            _ = renderer.render(preview, assignment: StyleAssignment(photoID: "bench", styleID: "vivid"))
            var worst = 0.0
            for style in renderer.catalog.styles {
                let assignment = StyleAssignment(photoID: "bench", styleID: style.id)
                let ms = await measureMs { _ = renderer.render(preview, assignment: assignment) }
                worst = max(worst, ms)
            }
            return worst
        },
        // Launch-time catalog parse and validation; no LUTs are built (≤ main-thread limit).
        Metric(id: "catalog-load", budgetMs: 50) { _ in
            guard let directory = StyleCatalog.bundledDirectory else { throw BenchError.emptyFolder }
            return await measureMs { _ = StyleCatalog(directory: directory) }
        },
        // First render of a style whose LUT isn't cached yet, worst over a sample of styles.
        Metric(id: "lut-cold", budgetMs: 150) { ctx in
            let renderer = StyleRenderer(catalog: StyleCatalog(directory: StyleCatalog.bundledDirectory!))
            let preview = try previewImage(ctx.folder)
            _ = renderer.render(preview, assignment: StyleAssignment(photoID: "bench", styleID: "natural"))
            var worst = 0.0
            for style in renderer.catalog.styles.prefix(12) where style.id != "natural" {
                renderer.catalog.lutCache.removeAll()
                let assignment = StyleAssignment(photoID: "bench", styleID: style.id)
                worst = max(worst, await measureMs { _ = renderer.render(preview, assignment: assignment) })
            }
            return worst
        },
        // 10 panel mini-previews at 192 px from a thumbnail, LUTs cold (SC-003).
        Metric(id: "panel-previews", budgetMs: 500) { ctx in
            let renderer = StyleRenderer(catalog: StyleCatalog(directory: StyleCatalog.bundledDirectory!))
            let files = try FolderScanner.scan(ctx.folder).sorted { $0.name < $1.name }
            guard let file = files.first else { throw BenchError.emptyFolder }
            let thumbnail = try ImageLoader.downsampled(url: ctx.folder.appendingPathComponent(file.name), maxPixelSize: 192)
            let styles = Array(renderer.catalog.styles.prefix(10))
            return await measureMs {
                await withTaskGroup(of: Void.self) { group in
                    for style in styles {
                        group.addTask { _ = renderer.render(thumbnail, assignment: StyleAssignment(photoID: "bench", styleID: style.id)) }
                    }
                }
            }
        },
    ]

    /// A screen-sized preview of a photo from the folder, decoded the way the viewer does.
    static func previewImage(_ folder: URL) throws -> CGImage {
        let files = try FolderScanner.scan(folder).sorted { $0.name < $1.name }
        guard let file = files.first(where: { $0.format == .jpeg }) ?? files.first else { throw BenchError.emptyFolder }
        return try ImageLoader.downsampled(url: folder.appendingPathComponent(file.name), maxPixelSize: previewPixels)
    }
}
