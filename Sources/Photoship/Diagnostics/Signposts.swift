import os

/// Signpost intervals used by the UI performance checks in quickstart.md (Constitution III).
enum Signposts {
    static let signposter = OSSignposter(subsystem: "app.photoship.Photoship", category: .pointsOfInterest)

    /// Folder chosen → first tiles drawn.
    static func beginFolderOpen() -> OSSignpostIntervalState {
        signposter.beginInterval("FolderOpen", id: signposter.makeSignpostID())
    }

    static func endFolderOpen(_ state: OSSignpostIntervalState) {
        signposter.endInterval("FolderOpen", state)
    }

    /// Style chosen → styled preview shown.
    static func beginStylePreview() -> OSSignpostIntervalState {
        signposter.beginInterval("StylePreview", id: signposter.makeSignpostID())
    }

    static func endStylePreview(_ state: OSSignpostIntervalState) {
        signposter.endInterval("StylePreview", state)
    }
}
