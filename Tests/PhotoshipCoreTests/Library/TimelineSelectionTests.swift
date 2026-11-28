import Foundation
import Testing
@testable import PhotoshipCore

/// specs/003 FR-014, FR-015.
@Suite struct TimelineSelectionTests {
    static let order = ["d1-a", "d1-b", "d1-c", "d2-a", "d2-b", "d3-a"]

    @Test func rangeIsInclusiveInEitherDirectionAcrossSections() {
        #expect(TimelineSelection.range(from: "d1-b", to: "d2-b", in: Self.order) == ["d1-b", "d1-c", "d2-a", "d2-b"])
        #expect(TimelineSelection.range(from: "d3-a", to: "d2-a", in: Self.order) == ["d2-a", "d2-b", "d3-a"])
        #expect(TimelineSelection.range(from: "d1-a", to: "d1-a", in: Self.order) == ["d1-a"])
        #expect(TimelineSelection.range(from: "gone", to: "d2-a", in: Self.order) == ["d2-a"])
    }

    @Test func sectionState() {
        let day = ["d1-a", "d1-b", "d1-c"]
        #expect(TimelineSelection.state(of: day, selection: []) == .none)
        #expect(TimelineSelection.state(of: day, selection: ["d1-b", "d3-a"]) == .some)
        #expect(TimelineSelection.state(of: day, selection: Set(day)) == .all)
        #expect(TimelineSelection.state(of: [], selection: ["x"]) == .none)
    }

    @Test func sectionToggleSelectsAllThenDeselectsAll() {
        let day = ["d1-a", "d1-b", "d1-c"]
        let some = TimelineSelection.toggleSection(day, selection: ["d1-a", "d3-a"])
        #expect(some == Set(day + ["d3-a"]))
        let none = TimelineSelection.toggleSection(day, selection: some)
        #expect(none == ["d3-a"])
    }
}
