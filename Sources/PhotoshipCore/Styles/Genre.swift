import Foundation

/// Lowercase kebab-case genre identifier (data-model.md Genre.id).
public typealias GenreID = String

/// A named group of styles (data-model.md Genre), loaded from genres.json
/// (contracts/genres.schema.json).
public struct Genre: Codable, Sendable, Equatable, Identifiable {
    public var id: GenreID
    /// 1...24 characters (data-model.md Genre.name).
    public var name: String
    /// Panel and menu position, unique, >= 0 (data-model.md Genre.order).
    public var order: Int

    public init(id: GenreID, name: String, order: Int) {
        self.id = id
        self.name = name
        self.order = order
    }
}

/// The genres.json file.
struct GenreFile: Codable {
    static let currentSchemaVersion = 1
    var schemaVersion: Int
    var genres: [Genre]

    /// Strict decoding: unknown keys rejected, schema 1, unique ids and orders, valid ids and names.
    static func decodeStrict(_ data: Data) throws -> [Genre] {
        let raw: JSONValue
        do { raw = try JSONDecoder().decode(JSONValue.self, from: data) } catch {
            throw StyleValidationError(file: "genres.json", problems: ["not valid JSON"])
        }
        var problems: [String] = []
        guard case .object(let top) = raw else {
            throw StyleValidationError(file: "genres.json", problems: ["root must be an object"])
        }
        for key in top.keys where !["schemaVersion", "genres"].contains(key) { problems.append("unknown key \(key)") }
        if case .array(let entries)? = top["genres"] {
            for case .object(let entry) in entries {
                for key in entry.keys where !["id", "name", "order"].contains(key) { problems.append("unknown key genres.\(key)") }
            }
        }
        guard problems.isEmpty else { throw StyleValidationError(file: "genres.json", problems: problems) }
        let file: GenreFile
        do { file = try JSONDecoder().decode(GenreFile.self, from: data) } catch {
            throw StyleValidationError(file: "genres.json", problems: ["does not match schema: \(error)"])
        }
        if file.schemaVersion != currentSchemaVersion { problems.append("schemaVersion must be \(currentSchemaVersion)") }
        if file.genres.isEmpty { problems.append("no genres") }
        if Set(file.genres.map(\.id)).count != file.genres.count { problems.append("duplicate genre id") }
        if Set(file.genres.map(\.order)).count != file.genres.count { problems.append("duplicate genre order") }
        for genre in file.genres {
            if !StyleDefinition.isValidID(genre.id) { problems.append("genre id '\(genre.id)' must be lowercase kebab-case") }
            if genre.name.isEmpty || genre.name.count > 24 { problems.append("genre '\(genre.id)' name must be 1...24 characters") }
            if genre.order < 0 { problems.append("genre '\(genre.id)' order must be >= 0") }
        }
        guard problems.isEmpty else { throw StyleValidationError(file: "genres.json", problems: problems) }
        return file.genres.sorted { $0.order < $1.order }
    }
}
