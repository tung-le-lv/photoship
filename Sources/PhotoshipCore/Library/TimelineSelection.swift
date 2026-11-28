import Foundation

/// Pure selection helpers for the timeline (specs/003 research R6, FR-014, FR-015).
public enum TimelineSelection {
    public enum SectionState: Sendable, Equatable { case none, some, all }

    /// Photos from `anchor` to `target` inclusive, in timeline order (either direction).
    public static func range(from anchor: PhotoID, to target: PhotoID, in order: [PhotoID]) -> [PhotoID] {
        guard let a = order.firstIndex(of: anchor), let b = order.firstIndex(of: target) else { return [target] }
        return Array(order[min(a, b)...max(a, b)])
    }

    /// Whether none, some or all of a section's photos are selected (data-model.md DateSection.photoIDs).
    public static func state(of ids: [PhotoID], selection: Set<PhotoID>) -> SectionState {
        guard !ids.isEmpty else { return .none }
        let count = ids.reduce(0) { $0 + (selection.contains($1) ? 1 : 0) }
        return count == 0 ? .none : count == ids.count ? .all : .some
    }

    /// Selects all of a section, or deselects all when every photo is already selected.
    public static func toggleSection(_ ids: [PhotoID], selection: Set<PhotoID>) -> Set<PhotoID> {
        state(of: ids, selection: selection) == .all ? selection.subtracting(ids) : selection.union(ids)
    }
}
