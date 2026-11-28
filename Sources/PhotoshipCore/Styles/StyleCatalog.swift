import Foundation

/// A loaded style (data-model.md Style). Its LUT is built on first use (research R2).
public struct Style: Sendable, Identifiable {
    public let definition: StyleDefinition
    let lutCache: LUTCache

    /// 64³ RGBA Float32 cube (data-model.md Style.lut), built lazily through the catalog's cache.
    public var lut: Data { lutCache.lut(for: definition) }

    public var id: StyleID { definition.id }
    public var name: String { definition.name }
    public var description: String { definition.description }
    public var genreID: GenreID { definition.genre }
    public var sortIndex: Int { definition.sortIndex }
    public var kind: StyleKind { definition.kind }
}

/// The built-in styles and their genres (FR-001, FR-002). Loading only parses and validates JSON;
/// no LUT is built until a style is first rendered. "Original" is not a style: it is the absence
/// of an assignment.
public final class StyleCatalog: Sendable {
    /// All styles, in genre order and then within-genre order.
    public let styles: [Style]
    /// Genres in display order.
    public let genres: [Genre]
    /// Files that failed validation and were excluded.
    public let errors: [StyleValidationError]
    public let lutCache: LUTCache
    private let byID: [StyleID: Style]
    private let genresByID: [GenreID: Genre]
    private let stylesByGenre: [GenreID: [Style]]

    /// The styles bundled with the app.
    public static let bundled: StyleCatalog = {
        guard let directory = bundledDirectory else {
            Log.styles.fault("bundled styles directory missing")
            return StyleCatalog(definitions: [])
        }
        return StyleCatalog(directory: directory)
    }()

    public static var bundledDirectory: URL? {
        Bundle.module.url(forResource: "styles", withExtension: nil)
    }

    public static let genresFileName = "genres.json"

    /// Loads genres.json and every style file in `directory`.
    public convenience init(directory: URL, lutCache: LUTCache = LUTCache()) {
        var errors: [StyleValidationError] = []
        var genres: [Genre] = []
        do {
            genres = try GenreFile.decodeStrict(Data(contentsOf: directory.appendingPathComponent(Self.genresFileName)))
        } catch let error as StyleValidationError {
            errors.append(error)
        } catch {
            errors.append(StyleValidationError(file: Self.genresFileName, problems: ["missing or unreadable: \(error.localizedDescription)"]))
        }
        let files = ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" && $0.lastPathComponent != Self.genresFileName }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var definitions: [StyleDefinition] = []
        var seen = Set<StyleID>()
        let genreIDs = Set(genres.map(\.id))
        for file in files {
            do {
                let definition = try StyleDefinition.decodeStrict(Data(contentsOf: file), file: file.lastPathComponent)
                guard seen.insert(definition.id).inserted else {
                    throw StyleValidationError(file: file.lastPathComponent, problems: ["duplicate id '\(definition.id)'"])
                }
                guard genreIDs.contains(definition.genre) else {
                    throw StyleValidationError(file: file.lastPathComponent, problems: ["unknown genre '\(definition.genre)'"])
                }
                definitions.append(definition)
            } catch let error as StyleValidationError {
                errors.append(error)
            } catch {
                errors.append(StyleValidationError(file: file.lastPathComponent, problems: ["\(error)"]))
            }
        }
        for error in errors {
            Log.styles.error("excluded style \(error.description, privacy: .public)")
        }
        self.init(definitions: definitions, genres: genres, errors: errors, lutCache: lutCache)
    }

    /// Builds a catalog from definitions. When `genres` is empty, one genre per distinct
    /// `genre` value is synthesised (for tests).
    public init(definitions: [StyleDefinition], genres: [Genre] = [], errors: [StyleValidationError] = [],
                lutCache: LUTCache = LUTCache()) {
        var genres = genres.sorted { $0.order < $1.order }
        if genres.isEmpty {
            var seen: [GenreID] = []
            for definition in definitions where !seen.contains(definition.genre) { seen.append(definition.genre) }
            genres = seen.enumerated().map { Genre(id: $1, name: $1, order: $0) }
        }
        let order = Dictionary(uniqueKeysWithValues: genres.map { ($0.id, $0.order) })
        let sorted = definitions
            .filter { order[$0.genre] != nil }
            .sorted { (order[$0.genre]!, $0.sortIndex, $0.id) < (order[$1.genre]!, $1.sortIndex, $1.id) }
        self.lutCache = lutCache
        styles = sorted.map { Style(definition: $0, lutCache: lutCache) }
        self.genres = genres
        self.errors = errors
        byID = Dictionary(uniqueKeysWithValues: styles.map { ($0.id, $0) })
        genresByID = Dictionary(uniqueKeysWithValues: genres.map { ($0.id, $0) })
        stylesByGenre = Dictionary(grouping: styles, by: \.genreID)
    }

    public func style(_ id: StyleID) -> Style? { byID[id] }

    public func contains(_ id: StyleID) -> Bool { byID[id] != nil }

    /// Styles in a genre, in within-genre order.
    public func styles(in genre: GenreID) -> [Style] { stylesByGenre[genre] ?? [] }

    public func genre(_ id: GenreID) -> Genre? { genresByID[id] }

    /// The genre a style belongs to.
    public func genre(of styleID: StyleID) -> Genre? {
        byID[styleID].flatMap { genresByID[$0.genreID] }
    }
}
