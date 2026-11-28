import Foundation
import Testing
@testable import PhotoshipCore

@Suite struct StyleCatalogTests {
    /// Feature 001's styles: their ids and looks are locked (FR-005).
    static let originalEight = ["vivid", "nostalgic", "natural", "soft-portrait", "cool-matte", "golden-hour", "monochrome", "sepia"]

    /// Camera-manufacturer and film-simulation terms the built-in names must not use
    /// (constitution style-naming rule).
    static let trademarkDenylist = [
        "fuji", "fujifilm", "velvia", "provia", "astia", "classic chrome", "classic neg", "nostalgic neg",
        "eterna", "acros", "pro neg", "reala", "superia", "kodak", "kodachrome", "ektachrome", "ektar",
        "portra", "tri-x", "ilford", "agfa", "canon", "nikon", "sony", "leica", "olympus", "neg.",
    ]

    @Test func bundledStylesLoadInGenreOrder() throws {
        let catalog = StyleCatalog.bundled
        #expect(catalog.errors.isEmpty, "\(catalog.errors)")
        #expect(!catalog.contains("original"))
        // Styles are ordered by genre order, then by sortIndex within the genre.
        let order = Dictionary(uniqueKeysWithValues: catalog.genres.map { ($0.id, $0.order) })
        let keys = catalog.styles.map { order[$0.genreID]! * 10_000 + $0.sortIndex }
        #expect(keys == keys.sorted())
        for genre in catalog.genres {
            let indexes = catalog.styles(in: genre.id).map(\.sortIndex)
            #expect(Set(indexes).count == indexes.count, "duplicate sortIndex in \(genre.id)")
        }
    }

    /// data-model.md: all 56 ids by genre (FR-001, FR-002, SC-001).
    static let expectedByGenre: [String: [String]] = [
        "everyday": ["natural", "vivid"],
        "portrait": ["soft-portrait", "warm-portrait", "bright-and-airy", "moody-portrait", "high-key", "low-key"],
        "landscape": ["lush-green", "alpine-clear", "desert-warm", "autumn-gold", "misty-morning", "deep-ocean"],
        "street": ["street-grit", "urban-teal", "concrete", "neon-night", "rainy-city"],
        "light": ["golden-hour", "blue-hour", "sunset-glow", "midday-crisp", "overcast-soft"],
        "cinematic": ["teal-and-orange", "noir-film", "silver-wash", "muted-epic", "night-drive"],
        "vintage": ["nostalgic", "faded-print", "seventies-warm", "instant-print", "cross-process", "expired-film"],
        "black-white": ["monochrome", "sepia", "high-contrast-bw", "soft-gray", "silver-tone", "cyanotype"],
        "food": ["fresh-food", "rustic-table", "clean-product", "cafe-warm"],
        "wedding": ["romantic-pastel", "ivory-elegance", "celebration"],
        "travel": ["tropical", "winter-frost", "spring-bloom", "harvest"],
        "matte": ["cool-matte", "warm-matte", "pastel-matte", "clean-minimal"],
    ]

    @Test func libraryCoversEveryGenre() {
        let catalog = StyleCatalog.bundled
        #expect(catalog.styles.count >= 56)
        #expect(catalog.genres.count >= 12)
        for genre in catalog.genres {
            #expect(catalog.styles(in: genre.id).count >= 2, "\(genre.id) has fewer than 2 styles")
        }
        let actual = Dictionary(grouping: catalog.styles, by: \.genreID).mapValues { $0.map(\.id) }
        #expect(actual == Self.expectedByGenre)
    }

    @Test func originalEightKeepTheirIDs() {
        for id in Self.originalEight {
            #expect(StyleCatalog.bundled.contains(id), "missing original style \(id)")
        }
    }

    @Test func genresLoadFromGenresFile() throws {
        let genres = StyleCatalog.bundled.genres
        #expect(genres.first?.id == "everyday")
        #expect(genres.map(\.order) == genres.map(\.order).sorted())
        #expect(StyleCatalog.bundled.genre(of: "sepia")?.id == "black-white")
    }

    @Test func everyBundledFileValidatesStrictly() throws {
        let directory = try #require(StyleCatalog.bundledDirectory)
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" && $0.lastPathComponent != StyleCatalog.genresFileName }
        #expect(files.count == StyleCatalog.bundled.styles.count)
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
        let json = #"{"schemaVersion":2,"id":"x","name":"X","description":"d","genre":"everyday","sortIndex":0,"kind":"color","adjustments":{"glow":1}}"#
        #expect(throws: StyleValidationError.self) { try StyleDefinition.decodeStrict(Data(json.utf8)) }
        let badHaze = #"{"schemaVersion":2,"id":"x","name":"X","description":"d","genre":"everyday","sortIndex":0,"kind":"color","adjustments":{"haze":{"amount":0.2,"hue":3}}}"#
        #expect(throws: StyleValidationError.self) { try StyleDefinition.decodeStrict(Data(badHaze.utf8)) }
    }

    @Test func schemaVersionOneIsRejected() {
        let v1 = #"{"schemaVersion":1,"id":"x","name":"X","description":"d","genre":"everyday","sortIndex":0,"kind":"color"}"#
        #expect(throws: StyleValidationError.self) { try StyleDefinition.decodeStrict(Data(v1.utf8)) }
        let missingGenre = #"{"schemaVersion":2,"id":"x","name":"X","description":"d","sortIndex":0,"kind":"color"}"#
        #expect(throws: StyleValidationError.self) { try StyleDefinition.decodeStrict(Data(missingGenre.utf8)) }
    }

    @Test func invalidStyleIsExcludedAndReported() throws {
        let dir = TempDir("styles")
        let genres = #"{"schemaVersion":1,"genres":[{"id":"everyday","name":"Everyday","order":0}]}"#
        try Data(genres.utf8).write(to: dir.file(StyleCatalog.genresFileName))
        let good = #"{"schemaVersion":2,"id":"good","name":"Good","description":"Fine.","genre":"everyday","sortIndex":0,"kind":"color"}"#
        let bad = #"{"schemaVersion":2,"id":"bad","name":"Bad","description":"Broken.","genre":"everyday","sortIndex":1,"kind":"color","adjustments":{"saturation":500}}"#
        let orphan = #"{"schemaVersion":2,"id":"orphan","name":"Orphan","description":"No genre.","genre":"nowhere","sortIndex":2,"kind":"color"}"#
        try Data(orphan.utf8).write(to: dir.file("orphan.json"))
        try Data(good.utf8).write(to: dir.file("good.json"))
        try Data(bad.utf8).write(to: dir.file("bad.json"))
        try Data("{".utf8).write(to: dir.file("junk.json"))
        let catalog = StyleCatalog(directory: dir.url)
        #expect(catalog.styles.map(\.id) == ["good"])
        #expect(catalog.errors.count == 3)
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
