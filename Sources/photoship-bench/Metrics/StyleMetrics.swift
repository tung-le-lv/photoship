import CoreGraphics
import Foundation
import PhotoshipCore

/// US2 budget: style switch on a 3024×1964 preview, worst style reported (SC-004).
enum StyleMetrics {
    static let previewPixels = 3024

    static let all: [Metric] = [
        Metric(id: "style-switch", budgetMs: 150) { ctx in
            let renderer = StyleRenderer()
            let preview = try previewImage(ctx.folder)
            // Warm up GPU kernels once so the first style isn't penalised for shader compilation.
            _ = renderer.render(preview, assignment: StyleAssignment(photoID: "bench", styleID: "vivid"))
            var worst = 0.0
            for style in renderer.catalog.styles {
                let assignment = StyleAssignment(photoID: "bench", styleID: style.id)
                let ms = await measureMs { _ = renderer.render(preview, assignment: assignment) }
                worst = max(worst, ms)
            }
            return worst
        },
    ]

    /// A screen-sized preview of a photo from the folder, decoded the way the viewer does.
    static func previewImage(_ folder: URL) throws -> CGImage {
        let files = try FolderScanner.scan(folder).sorted { $0.name < $1.name }
        guard let file = files.first(where: { $0.format == .jpeg }) ?? files.first else { throw BenchError.emptyFolder }
        return try ImageLoader.downsampled(url: folder.appendingPathComponent(file.name), maxPixelSize: previewPixels)
    }
}
