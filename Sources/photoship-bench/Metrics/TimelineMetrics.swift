import Foundation
import PhotoshipCore

/// specs/003 research R9: grouping + justified layout of 10,000 photos within one frame.
enum TimelineMetrics {
    static let all: [Metric] = [
        Metric(id: "timeline-layout", budgetMs: 16) { _ in
            let photos = syntheticPhotos(count: 10_000, days: 400)
            var worst = 0.0
            for zoom in ZoomLevel.allCases {
                let ms = await measureMs {
                    let sections = TimelineGrouping.sections(photos: photos, sortOrder: .captureDateDescending, zoom: zoom)
                    _ = TimelineLayout.compute(sections: TimelineLayout.sections(from: sections, aspects: aspects, zoom: zoom),
                                               width: 1400, zoom: zoom)
                }
                worst = max(worst, ms)
            }
            return worst
        },
    ]

    nonisolated(unsafe) static var aspects: [PhotoID: Double] = [:]

    /// Mixed shapes (portrait, square, 3:2, 16:9, panoramas) over `days` days, newest first.
    static func syntheticPhotos(count: Int, days: Int) -> [Photo] {
        let shapes: [(Int, Int)] = [(6000, 4000), (4000, 6000), (4000, 4000), (3840, 2160), (12000, 3000), (3024, 4032)]
        var result: [Photo] = []
        var aspectMap: [PhotoID: Double] = [:]
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        for i in 0..<count {
            let (w, h) = shapes[(i * 7) % shapes.count]
            let name = String(format: "IMG_%05d.jpg", i)
            let date = start.addingTimeInterval(-Double(i % days) * 86_400 - Double(i) * 7)
            result.append(Photo(fileID: UInt64(i), fileName: name, format: .jpeg, fileSize: 1, modifiedAt: date,
                                captureDate: date, pixelWidth: w, pixelHeight: h, loadState: .ready))
            aspectMap[name] = Double(w) / Double(h)
        }
        aspects = aspectMap
        return PhotoSorter.sorted(result, by: .captureDateDescending)
    }
}
