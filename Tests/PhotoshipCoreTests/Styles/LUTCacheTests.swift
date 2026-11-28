import CoreGraphics
import Foundation
import Testing
@testable import PhotoshipCore

/// research R2: LUTs are built lazily, deduplicated, and bounded.
@Suite struct LUTCacheTests {
    private func definitions(_ count: Int) -> [StyleDefinition] {
        (0..<count).map { i in
            StyleDefinition(id: "s\(i)", name: "S\(i)", description: "Test style.", sortIndex: i,
                            adjustments: ColorAdjustments(temperature: Double(i * 5 - 40)))
        }
    }

    @Test func catalogLoadBuildsNoLUTs() throws {
        let cache = LUTCache()
        let directory = try #require(StyleCatalog.bundledDirectory)
        let catalog = StyleCatalog(directory: directory, lutCache: cache)
        #expect(!catalog.styles.isEmpty)
        #expect(cache.bakedCount == 0)
        _ = catalog.styles[0].lut
        #expect(cache.bakedCount == 1)
        _ = catalog.styles[0].lut
        #expect(cache.bakedCount == 1)
    }

    @Test func concurrentFirstUsesShareOneBuild() async {
        let cache = LUTCache()
        let definition = definitions(1)[0]
        let results = await withTaskGroup(of: Data.self) { group in
            for _ in 0..<8 { group.addTask { cache.lut(for: definition) } }
            var all: [Data] = []
            for await lut in group { all.append(lut) }
            return all
        }
        #expect(cache.bakedCount == 1)
        #expect(Set(results).count == 1)
    }

    @Test func keepsAtMostCapacityLUTs() {
        let cache = LUTCache(capacity: 16)
        for definition in definitions(17) { _ = cache.lut(for: definition) }
        #expect(cache.count == 16)
        #expect(!cache.contains("s0"), "least recently used should be evicted")
        #expect(cache.contains("s16"))
    }

    @Test func recentlyUsedSurvivesEviction() {
        let cache = LUTCache(capacity: 3)
        let defs = definitions(4)
        _ = cache.lut(for: defs[0]); _ = cache.lut(for: defs[1]); _ = cache.lut(for: defs[2])
        _ = cache.lut(for: defs[0])       // touch s0
        _ = cache.lut(for: defs[3])       // evicts s1, the least recently used
        #expect(cache.contains("s0"))
        #expect(!cache.contains("s1"))
    }

    @Test func renderAfterEvictionIsIdentical() throws {
        let cache = LUTCache(capacity: 1)
        let catalog = StyleCatalog(definitions: StyleCatalog.bundled.styles.map(\.definition), genres: StyleCatalog.bundled.genres, lutCache: cache)
        let renderer = StyleRenderer(catalog: catalog)
        let input = try StyleTestSupport.fixture("scene-landscape.jpg", maxPixelSize: 256)
        let assignment = StyleTestSupport.assignment("nostalgic")
        let first = try #require(renderer.render(input, assignment: assignment, colorSpace: RenderContext.sRGB))
        _ = catalog.style("vivid")!.lut   // evicts nostalgic
        #expect(!cache.contains("nostalgic"))
        let second = try #require(renderer.render(input, assignment: assignment, colorSpace: RenderContext.sRGB))
        #expect(ImageComparison.compare(first, second).max == 0)
    }
}
