import Foundation
import PhotoshipCore

/// US4 budget: re-render a 3024×1964 preview at 10 strengths; per-frame median ≤ 33 ms.
enum StrengthMetrics {
    static let all: [Metric] = [
        Metric(id: "strength-drag", budgetMs: 33) { ctx in
            let renderer = StyleRenderer()
            let preview = try StyleMetrics.previewImage(ctx.folder)
            _ = renderer.render(preview, assignment: StyleAssignment(photoID: "bench", styleID: "vivid", strength: 50))
            var frames: [Double] = []
            for strength in stride(from: 10, through: 100, by: 10) {
                let assignment = StyleAssignment(photoID: "bench", styleID: "vivid", strength: strength)
                frames.append(await measureMs { _ = renderer.render(preview, assignment: assignment) })
            }
            return median(frames)
        },
    ]
}
