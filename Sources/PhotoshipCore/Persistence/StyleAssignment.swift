import Foundation

/// The link between a photo and the style chosen for it (data-model.md StyleAssignment).
/// "Original" is the absence of an assignment.
public struct StyleAssignment: Sendable, Hashable, Codable {
    public static let strengthRange = 0...100
    public static let defaultStrength = 100

    public var photoID: PhotoID
    public var styleID: StyleID
    /// 0...100; 0 renders exactly like the original (FR-016).
    public var strength: Int
    public var updatedAt: Date

    public init(photoID: PhotoID, styleID: StyleID, strength: Int = StyleAssignment.defaultStrength, updatedAt: Date = Date()) {
        self.photoID = photoID
        self.styleID = styleID
        self.strength = min(max(strength, Self.strengthRange.lowerBound), Self.strengthRange.upperBound)
        self.updatedAt = updatedAt
    }

    /// Same style and strength (ignoring the timestamp).
    public func sameLook(as other: StyleAssignment?) -> Bool {
        guard let other else { return false }
        return styleID == other.styleID && strength == other.strength
    }
}

/// The on-disk form inside folders/<folderID>.json, keyed by photo file name.
public struct AssignmentRecord: Codable, Sendable, Equatable {
    public var styleID: StyleID
    public var strength: Int
    public var updatedAt: Date
}
