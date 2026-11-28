import Foundation

/// data-model.md Style.kind
public enum StyleKind: String, Codable, Sendable {
    case color, monochrome
}

/// One built-in style file (specs/002-genre-style-library/contracts/style-definition.schema.json,
/// schema v2). Every adjustment is optional; an omitted adjustment is the identity.
public struct StyleDefinition: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 2
    public static let reservedID = "original"

    public var schemaVersion: Int
    public var id: StyleID
    public var name: String
    public var description: String
    /// The genre this style belongs to (data-model.md Style.genre).
    public var genre: GenreID
    /// Order within the genre (data-model.md Style.sortIndex).
    public var sortIndex: Int
    public var kind: StyleKind
    public var adjustments: ColorAdjustments?
    public var effects: SpatialEffects?

    public init(id: StyleID, name: String, description: String, genre: GenreID = "everyday", sortIndex: Int,
                kind: StyleKind = .color, adjustments: ColorAdjustments? = nil, effects: SpatialEffects? = nil) {
        schemaVersion = Self.currentSchemaVersion
        self.id = id
        self.name = name
        self.description = description
        self.genre = genre
        self.sortIndex = sortIndex
        self.kind = kind
        self.adjustments = adjustments
        self.effects = effects
    }
}

public struct ColorAdjustments: Codable, Sendable, Equatable {
    public var temperature: Double?
    public var tint: Double?
    public var exposure: Double?
    public var contrast: Double?
    /// Five [x, y] points, x strictly increasing.
    public var toneCurve: [[Double]]?
    public var blackLift: Double?
    public var highlightRolloff: Double?
    /// 3x3 row-major RGB matrix; for monochrome only the first row is used.
    public var channelMix: [Double]?
    public var saturation: Double?
    public var vibrance: Double?
    public var splitTone: SplitTone?
    /// Atmospheric haze, baked into the LUT after split toning (data-model.md Style.adjustments.haze).
    public var haze: Haze?

    public init(temperature: Double? = nil, tint: Double? = nil, exposure: Double? = nil, contrast: Double? = nil,
                toneCurve: [[Double]]? = nil, blackLift: Double? = nil, highlightRolloff: Double? = nil,
                channelMix: [Double]? = nil, saturation: Double? = nil, vibrance: Double? = nil, splitTone: SplitTone? = nil,
                haze: Haze? = nil) {
        self.temperature = temperature
        self.tint = tint
        self.exposure = exposure
        self.contrast = contrast
        self.toneCurve = toneCurve
        self.blackLift = blackLift
        self.highlightRolloff = highlightRolloff
        self.channelMix = channelMix
        self.saturation = saturation
        self.vibrance = vibrance
        self.splitTone = splitTone
        self.haze = haze
    }
}

public struct Haze: Codable, Sendable, Equatable {
    public var amount: Double
    /// Haze color from cool (-1) to warm (+1); default 0.
    public var warmth: Double?

    public init(amount: Double, warmth: Double? = nil) {
        self.amount = amount
        self.warmth = warmth
    }
}

public struct SplitTone: Codable, Sendable, Equatable {
    public var shadowHue: Double?
    public var shadowAmount: Double?
    public var highlightHue: Double?
    public var highlightAmount: Double?
    public var balance: Double?

    public init(shadowHue: Double? = nil, shadowAmount: Double? = nil, highlightHue: Double? = nil,
                highlightAmount: Double? = nil, balance: Double? = nil) {
        self.shadowHue = shadowHue
        self.shadowAmount = shadowAmount
        self.highlightHue = highlightHue
        self.highlightAmount = highlightAmount
        self.balance = balance
    }
}

public struct SpatialEffects: Codable, Sendable, Equatable {
    public var grain: Grain?
    public var vignette: Vignette?
    /// Glow around highlights (data-model.md Style.effects.glow).
    public var glow: Glow?

    public init(grain: Grain? = nil, vignette: Vignette? = nil, glow: Glow? = nil) {
        self.grain = grain
        self.vignette = vignette
        self.glow = glow
    }
}

public struct Grain: Codable, Sendable, Equatable {
    public var amount: Double
    /// Relative to the image's short edge; default 0.5.
    public var size: Double?
    /// Fixed seed so output is deterministic (FR-017).
    public var seed: Int?
}

public struct Glow: Codable, Sendable, Equatable {
    public var amount: Double
    /// Blur radius as radius × 3% of the short edge; default 0.5.
    public var radius: Double?
    /// Luminance above which light glows; default 0.7.
    public var threshold: Double?

    public init(amount: Double, radius: Double? = nil, threshold: Double? = nil) {
        self.amount = amount
        self.radius = radius
        self.threshold = threshold
    }
}

public struct Vignette: Codable, Sendable, Equatable {
    public var amount: Double
    /// Relative to half the image diagonal; default 0.75.
    public var radius: Double?
}

// MARK: - Validation

public struct StyleValidationError: Error, CustomStringConvertible, Sendable {
    public let file: String
    public let problems: [String]
    public var description: String { "\(file): " + problems.joined(separator: "; ") }
}

extension StyleDefinition {
    /// `^[a-z0-9]+(-[a-z0-9]+)*$`
    static func isValidID(_ id: String) -> Bool {
        let parts = id.split(separator: "-", omittingEmptySubsequences: false)
        return !id.isEmpty && parts.allSatisfy { part in
            !part.isEmpty && part.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) }
        }
    }

    /// Decodes a style file, rejecting keys the schema doesn't allow (additionalProperties: false).
    public static func decodeStrict(_ data: Data, file: String = "style") throws -> StyleDefinition {
        let raw: JSONValue
        do { raw = try JSONDecoder().decode(JSONValue.self, from: data) } catch {
            throw StyleValidationError(file: file, problems: ["not valid JSON"])
        }
        var problems: [String] = []
        checkKeys(raw, allowed: ["schemaVersion", "id", "name", "description", "genre", "sortIndex", "kind", "adjustments", "effects"], path: "", into: &problems)
        if case .object(let top) = raw {
            if let adjustments = top["adjustments"] {
                checkKeys(adjustments, allowed: ["temperature", "tint", "exposure", "contrast", "toneCurve", "blackLift",
                                                 "highlightRolloff", "channelMix", "saturation", "vibrance", "splitTone", "haze"], path: "adjustments.", into: &problems)
                if case .object(let adj) = adjustments, let split = adj["splitTone"] {
                    checkKeys(split, allowed: ["shadowHue", "shadowAmount", "highlightHue", "highlightAmount", "balance"], path: "adjustments.splitTone.", into: &problems)
                }
                if case .object(let adj) = adjustments, let haze = adj["haze"] {
                    checkKeys(haze, allowed: ["amount", "warmth"], path: "adjustments.haze.", into: &problems)
                }
            }
            if let effects = top["effects"] {
                checkKeys(effects, allowed: ["grain", "vignette", "glow"], path: "effects.", into: &problems)
                if case .object(let eff) = effects {
                    if let grain = eff["grain"] { checkKeys(grain, allowed: ["amount", "size", "seed"], path: "effects.grain.", into: &problems) }
                    if let vignette = eff["vignette"] { checkKeys(vignette, allowed: ["amount", "radius"], path: "effects.vignette.", into: &problems) }
                    if let glow = eff["glow"] { checkKeys(glow, allowed: ["amount", "radius", "threshold"], path: "effects.glow.", into: &problems) }
                }
            }
        }
        guard problems.isEmpty else { throw StyleValidationError(file: file, problems: problems) }
        let definition: StyleDefinition
        do { definition = try JSONDecoder().decode(StyleDefinition.self, from: data) } catch {
            throw StyleValidationError(file: file, problems: ["does not match schema: \(error)"])
        }
        try definition.validate(file: file)
        return definition
    }

    private static func checkKeys(_ value: JSONValue, allowed: Set<String>, path: String, into problems: inout [String]) {
        guard case .object(let object) = value else {
            problems.append("\(path.isEmpty ? "root" : String(path.dropLast())) must be an object")
            return
        }
        for key in object.keys where !allowed.contains(key) {
            problems.append("unknown key \(path)\(key)")
        }
    }

    /// Enforces every constraint from the schema and data-model.md Style.
    public func validate(file: String = "style") throws {
        var p: [String] = []
        func range(_ value: Double?, _ r: ClosedRange<Double>, _ name: String) {
            if let value, !r.contains(value) { p.append("\(name) \(value) outside \(r.lowerBound)...\(r.upperBound)") }
        }
        if schemaVersion != Self.currentSchemaVersion { p.append("schemaVersion must be \(Self.currentSchemaVersion)") }
        if !Self.isValidID(id) { p.append("id '\(id)' must be lowercase kebab-case") }
        if id == Self.reservedID { p.append("id 'original' is reserved") }
        if name.isEmpty || name.count > 24 { p.append("name must be 1...24 characters") }
        if description.isEmpty || description.count > 80 { p.append("description must be 1...80 characters") }
        if sortIndex < 0 { p.append("sortIndex must be >= 0") }
        if !Self.isValidID(genre) { p.append("genre '\(genre)' must be a lowercase kebab-case genre id") }
        if let a = adjustments {
            range(a.temperature, -100...100, "temperature")
            range(a.tint, -100...100, "tint")
            range(a.exposure, -2...2, "exposure")
            range(a.contrast, -100...100, "contrast")
            range(a.blackLift, 0...0.3, "blackLift")
            range(a.highlightRolloff, 0...1, "highlightRolloff")
            range(a.saturation, -100...100, "saturation")
            range(a.vibrance, -100...100, "vibrance")
            if let curve = a.toneCurve {
                if curve.count != 5 || curve.contains(where: { $0.count != 2 }) {
                    p.append("toneCurve must have 5 [x, y] points")
                } else {
                    if curve.flatMap({ $0 }).contains(where: { !(0...1).contains($0) }) { p.append("toneCurve values must be in 0...1") }
                    for i in 1..<curve.count where curve[i][0] <= curve[i - 1][0] {
                        p.append("toneCurve x must be strictly increasing")
                        break
                    }
                }
            }
            if let mix = a.channelMix {
                if mix.count != 9 { p.append("channelMix must have 9 values") }
                if mix.contains(where: { !(-2...2).contains($0) }) { p.append("channelMix values must be in -2...2") }
            }
            if let s = a.splitTone {
                range(s.shadowHue, 0...360, "splitTone.shadowHue")
                range(s.highlightHue, 0...360, "splitTone.highlightHue")
                range(s.shadowAmount, 0...1, "splitTone.shadowAmount")
                range(s.highlightAmount, 0...1, "splitTone.highlightAmount")
                range(s.balance, -1...1, "splitTone.balance")
            }
            if let h = a.haze {
                range(h.amount, 0...1, "haze.amount")
                range(h.warmth, -1...1, "haze.warmth")
            }
        }
        if let e = effects {
            if let g = e.grain {
                range(g.amount, 0...1, "grain.amount")
                range(g.size, 0...1, "grain.size")
                if let seed = g.seed, seed < 0 { p.append("grain.seed must be >= 0") }
            }
            if let v = e.vignette {
                range(v.amount, 0...1, "vignette.amount")
                range(v.radius, 0...1, "vignette.radius")
            }
            if let g = e.glow {
                range(g.amount, 0...1, "glow.amount")
                range(g.radius, 0...1, "glow.radius")
                range(g.threshold, 0...1, "glow.threshold")
            }
        }
        if !p.isEmpty { throw StyleValidationError(file: file, problems: p) }
    }
}
