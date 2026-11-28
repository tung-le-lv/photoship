import Foundation
import Testing
@testable import PhotoshipCore

@Suite struct StyleCatalogTests {
    static let expectedOrder = ["vivid", "nostalgic", "natural", "soft-portrait", "cool-matte", "golden-hour", "monochrome", "sepia"]

    /// Camera-manufacturer and film-simulation terms the built-in names must not use
    /// (constitution style-naming rule).
    static let trademarkDenylist = [
        "fuji", "fujifilm", "velvia", "provia", "astia", "classic chrome", "classic neg", "nostalgic neg",
        "eterna", "acros", "pro neg", "reala", "superia", "kodak", "kodachrome", "ektachrome", "ektar",
        "portra", "tri-x", "ilford", "agfa", "canon", "nikon", "sony", "leica", "olympus", "neg.",
    ]

    @Test func bundledStylesLoadInSpecOrder() throws {
        let catalog = StyleCatalog.bundled
        #expect(catalog.errors.isEmpty, "\(catalog.errors)")
        #expect(catalog.styles.map(\.id) == Self.expectedOrder)
        #expect(Set(catalog.styles.map(\.sortIndex)).count == catalog.styles.count)
        #expect(!catalog.contains("original"))
    }

    @Test func everyBundledFileValidatesStrictly() throws {
        let directory = try #require(StyleCatalog.bundledDirectory)
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }
        #expect(files.count == 8)
        for file in files {
            let definition = try StyleDefinition.decodeStrict(Data(contentsOf: file), file: file.lastPathComponent)
            #expect(file.deletingPathExtension().lastPathComponent == definition.id)
            #expect((1...24).contains(definition.name.count))
            #expect((1...80).contains(definition.description.count))
        }
    }

    @Test func namesAvoidTrademarkTerms() {
        // Whole-word matching ("Soft Portrait" is fine; "Portra" would not be).
        func words(_ text: String) -> String {
            " " + text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "-" && $0 != "." }).joined(separator: " ") + " "
        }
        for style in StyleCatalog.bundled.styles {
            let name = words(style.name)
            for term in Self.trademarkDenylist {
                #expect(!name.contains(words(term)), "\(style.name) contains '\(term)'")
            }
        }
        #expect(words("Portra 400").contains(words("portra")))
        #expect(!words("Soft Portrait").contains(words("portra")))
    }

    @Test func validationRejectsOutOfRangeAndBadShapes() {
        var def = StyleDefinition(id: "ok", name: "OK", description: "Fine.", sortIndex: 0)
        #expect(throws: Never.self) { try def.validate() }

        def.id = "Bad_ID"
        #expect(throws: StyleValidationError.self) { try def.validate() }
        def.id = "original"
        #expect(throws: StyleValidationError.self) { try def.validate() }
        def.id = "ok"

        def.adjustments = ColorAdjustments(contrast: 150)
        #expect(throws: StyleValidationError.self) { try def.validate() }
        def.adjustments = ColorAdjustments(toneCurve: [[0, 0], [0.5, 0.4], [0.4, 0.6], [0.8, 0.8], [1, 1]])
        #expect(throws: StyleValidationError.self) { try def.validate() }
        def.adjustments = ColorAdjustments(toneCurve: [[0, 0], [1, 1]])
        #expect(throws: StyleValidationError.self) { try def.validate() }
        def.adjustments = ColorAdjustments(channelMix: [1, 0, 0])
        #expect(throws: StyleValidationError.self) { try def.validate() }
        def.adjustments = nil
        def.effects = SpatialEffects(grain: Grain(amount: 2))
        #expect(throws: StyleValidationError.self) { try def.validate() }
        def.effects = nil
        def.name = String(repeating: "x", count: 25)
        #expect(throws: StyleValidationError.self) { try def.validate() }
    }

    @Test func strictDecodingRejectsUnknownKeys() {
        let json = #"{"schemaVersion":1,"id":"x","name":"X","description":"d","sortIndex":0,"kind":"color","adjustments":{"glow":1}}"#
        #expect(throws: StyleValidationError.self) { try StyleDefinition.decodeStrict(Data(json.utf8)) }
    }

    @Test func invalidStyleIsExcludedAndReported() throws {
        let dir = TempDir("styles")
        let good = #"{"schemaVersion":1,"id":"good","name":"Good","description":"Fine.","sortIndex":0,"kind":"color"}"#
        let bad = #"{"schemaVersion":1,"id":"bad","name":"Bad","description":"Broken.","sortIndex":1,"kind":"color","adjustments":{"saturation":500}}"#
        try Data(good.utf8).write(to: dir.file("good.json"))
        try Data(bad.utf8).write(to: dir.file("bad.json"))
        try Data("{".utf8).write(to: dir.file("junk.json"))
        let catalog = StyleCatalog(directory: dir.url)
        #expect(catalog.styles.map(\.id) == ["good"])
        #expect(catalog.errors.count == 2)
    }

    @Test func emptyDefinitionIsIdentity() {
        let pipeline = ColorPipeline(StyleDefinition(id: "id", name: "Id", description: "Identity.", sortIndex: 0))
        for c in [SIMD3<Double>(0, 0, 0), SIMD3(1, 1, 1), SIMD3(0.2, 0.5, 0.8), SIMD3(0.9, 0.1, 0.3)] {
            let out = pipeline.apply(c)
            #expect(abs(out.x - c.x) < 1e-9 && abs(out.y - c.y) < 1e-9 && abs(out.z - c.z) < 1e-9)
        }
    }

    @Test func monochromeOutputIsNeutral() throws {
        let mono = try #require(StyleCatalog.bundled.style("monochrome"))
        let pipeline = ColorPipeline(mono.definition)
        let out = pipeline.apply(SIMD3(0.8, 0.2, 0.4))
        #expect(abs(out.x - out.y) < 1e-9 && abs(out.y - out.z) < 1e-9)
    }
}
