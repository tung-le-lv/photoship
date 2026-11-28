import Foundation

/// A loaded style: its definition and baked LUT (data-model.md Style).
public struct Style: Sendable, Identifiable {
    public let definition: StyleDefinition
    /// 64³ RGBA Float32 cube (data-model.md Style.lut), runtime only.
    public let lut: Data

    public var id: StyleID { definition.id }
    public var name: String { definition.name }
    public var description: String { definition.description }
    public var sortIndex: Int { definition.sortIndex }
    public var kind: StyleKind { definition.kind }
}

/// The built-in styles, validated and baked at load (research R6, FR-011).
/// "Original" is not a style: it is the absence of an assignment.
public final class StyleCatalog: Sendable {
    public let styles: [Style]
    /// Files that failed validation and were excluded.
    public let errors: [StyleValidationError]
    private let byID: [StyleID: Style]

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

    public convenience init(directory: URL) {
        let files = ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var definitions: [StyleDefinition] = []
        var errors: [StyleValidationError] = []
        var seen = Set<StyleID>()
        for file in files {
            do {
                let definition = try StyleDefinition.decodeStrict(Data(contentsOf: file), file: file.lastPathComponent)
                guard seen.insert(definition.id).inserted else {
                    throw StyleValidationError(file: file.lastPathComponent, problems: ["duplicate id '\(definition.id)'"])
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
        self.init(definitions: definitions, errors: errors)
    }

    public init(definitions: [StyleDefinition], errors: [StyleValidationError] = []) {
        let sorted = definitions.sorted { ($0.sortIndex, $0.id) < ($1.sortIndex, $1.id) }
        var luts = [Data](repeating: Data(), count: sorted.count)
        luts.withUnsafeMutableBufferPointer { buffer in
            let base = UnsafeSendablePointer(pointer: buffer.baseAddress!)
            DispatchQueue.concurrentPerform(iterations: sorted.count) { i in
                base.pointer[i] = LUTBuilder.cubeData(for: sorted[i])
            }
        }
        styles = zip(sorted, luts).map { Style(definition: $0, lut: $1) }
        byID = Dictionary(uniqueKeysWithValues: styles.map { ($0.id, $0) })
        self.errors = errors
    }

    public func style(_ id: StyleID) -> Style? { byID[id] }

    public func contains(_ id: StyleID) -> Bool { byID[id] != nil }
}
