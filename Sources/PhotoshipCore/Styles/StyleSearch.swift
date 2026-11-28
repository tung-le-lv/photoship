import Foundation

/// Filters the style library (FR-008, data-model.md StyleSearch.query, research R7).
///
/// The query is split on whitespace; a style matches when every term appears in its name, its
/// genre's name or its description, ignoring case and accents. An empty query matches everything.
/// Results keep genre order and within-genre order, and genres without matches are dropped.
public enum StyleSearch {
    public struct Section: Sendable, Identifiable {
        public var id: GenreID { genre.id }
        public let genre: Genre
        public let styles: [Style]
    }

    public static func terms(_ query: String) -> [String] {
        query.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    public static func matches(_ text: String, terms: [String]) -> Bool {
        terms.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    public static func matches(_ style: Style, genreName: String, terms: [String]) -> Bool {
        terms.isEmpty || matches("\(style.name) \(genreName) \(style.description)", terms: terms)
    }

    public static func sections(in catalog: StyleCatalog, query: String) -> [Section] {
        let terms = terms(query)
        return catalog.genres.compactMap { genre in
            let styles = catalog.styles(in: genre.id).filter { matches($0, genreName: genre.name, terms: terms) }
            return styles.isEmpty ? nil : Section(genre: genre, styles: styles)
        }
    }

    /// Whether the "Original" row matches (it has no genre).
    public static func originalMatches(_ query: String) -> Bool {
        let terms = terms(query)
        return terms.isEmpty || matches("Original No change; the photo as captured.", terms: terms)
    }
}
