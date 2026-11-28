import Foundation
import Testing
@testable import PhotoshipCore

/// FR-008: case- and accent-insensitive AND matching over name, genre and description.
@Suite struct StyleSearchTests {
    private let catalog = StyleCatalog.bundled
    private func ids(_ query: String) -> [StyleID] {
        StyleSearch.sections(in: catalog, query: query).flatMap { $0.styles.map(\.id) }
    }

    @Test func ignoresCaseAndAccents() {
        #expect(ids("CAFE") == ["cafe-warm"])
        #expect(ids("café") == ["cafe-warm"])
    }

    @Test func multipleWordsMustAllMatch() {
        #expect(ids("blue hour") == ["blue-hour"])
        #expect(ids("warm portrait").contains("warm-portrait"))
        #expect(!ids("warm portrait").contains("cool-matte"))
    }

    @Test func matchesGenreName() {
        let portrait = ids("portrait")
        for style in catalog.styles(in: "portrait") { #expect(portrait.contains(style.id)) }
    }

    @Test func matchesDescriptionWords() {
        #expect(ids("moody").contains("moody-portrait"))
        #expect(ids("noir") == ["noir-film"])
    }

    @Test func emptyQueryReturnsEverythingInOrder() {
        #expect(ids("") == catalog.styles.map(\.id))
        #expect(ids("   ") == catalog.styles.map(\.id))
        #expect(StyleSearch.originalMatches(""))
    }

    @Test func noMatchIsEmptyAndHidesGenres() {
        #expect(StyleSearch.sections(in: catalog, query: "zzzz").isEmpty)
        let sections = StyleSearch.sections(in: catalog, query: "cyanotype")
        #expect(sections.map(\.genre.id) == ["black-white"])
    }
}
