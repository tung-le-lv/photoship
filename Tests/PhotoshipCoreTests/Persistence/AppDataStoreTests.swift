import Foundation
import Testing
@testable import PhotoshipCore

private struct Sample: VersionedFile, Equatable {
    static let currentSchemaVersion = 1
    static func makeDefault() -> Sample { Sample(schemaVersion: 1, name: "default", count: 0) }
    var schemaVersion: Int
    var name: String
    var count: Int
}

@Suite struct AppDataStoreTests {
    @Test func roundTrip() throws {
        let dir = TempDir("store")
        let store = AppDataStore(root: dir.url)
        try store.save(Sample(schemaVersion: 1, name: "a", count: 3), to: "x/sample.json")
        let (value, outcome) = store.load(Sample.self, from: "x/sample.json")
        #expect(outcome == .loaded)
        #expect(value == Sample(schemaVersion: 1, name: "a", count: 3))
        // Sorted keys.
        let text = try String(contentsOf: store.url(for: "x/sample.json"), encoding: .utf8)
        #expect(text.range(of: "count")!.lowerBound < text.range(of: "schemaVersion")!.lowerBound)
    }

    @Test func missingFileGivesDefault() {
        let store = AppDataStore(root: TempDir("store").url)
        let (value, outcome) = store.load(Sample.self, from: "nope.json")
        #expect(outcome == .missing)
        #expect(value == Sample.makeDefault())
    }

    @Test func atomicReplaceKeepsSingleFile() throws {
        let dir = TempDir("store")
        let store = AppDataStore(root: dir.url)
        for i in 0..<5 { try store.save(Sample(schemaVersion: 1, name: "n\(i)", count: i), to: "s.json") }
        #expect(store.load(Sample.self, from: "s.json").value.count == 4)
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.url.path)
        #expect(files == ["s.json"])
    }

    @Test func corruptFileIsQuarantinedAndDefaulted() throws {
        let dir = TempDir("store")
        let store = AppDataStore(root: dir.url)
        try Data("{ not json".utf8).write(to: store.url(for: "s.json"))
        let (value, outcome) = store.load(Sample.self, from: "s.json")
        #expect(outcome == .recoveredFromCorruption)
        #expect(value == Sample.makeDefault())
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.url.path)
        #expect(files.contains { $0.hasPrefix("s.corrupt-") && $0.hasSuffix(".json") })
        #expect(!files.contains("s.json"))
    }

    @Test func newerSchemaIsNeverOverwritten() throws {
        let dir = TempDir("store")
        let store = AppDataStore(root: dir.url)
        let original = Data(#"{"schemaVersion": 99, "name": "future", "count": 1, "extra": true}"#.utf8)
        try original.write(to: store.url(for: "s.json"))
        let (_, outcome) = store.load(Sample.self, from: "s.json")
        #expect(outcome == .newerVersionReadOnly)
        try store.save(Sample.makeDefault(), to: "s.json")
        store.scheduleSave(Sample.makeDefault(), to: "s.json")
        store.flushAll()
        #expect(try Data(contentsOf: store.url(for: "s.json")) == original)
    }

    @Test func debouncedWritesAreFlushed() throws {
        let dir = TempDir("store")
        let store = AppDataStore(root: dir.url, debounceInterval: 60)
        store.scheduleSave(Sample(schemaVersion: 1, name: "first", count: 1), to: "s.json")
        store.scheduleSave(Sample(schemaVersion: 1, name: "second", count: 2), to: "s.json")
        #expect(store.hasPendingWrites)
        #expect(!FileManager.default.fileExists(atPath: store.url(for: "s.json").path))
        store.flushAll()
        #expect(!store.hasPendingWrites)
        #expect(store.load(Sample.self, from: "s.json").value.name == "second")
    }

    @Test func debounceWritesAfterInterval() async throws {
        let dir = TempDir("store")
        let store = AppDataStore(root: dir.url, debounceInterval: 0.1)
        store.scheduleSave(Sample(schemaVersion: 1, name: "later", count: 1), to: "s.json")
        try await Task.sleep(for: .milliseconds(400))
        #expect(store.load(Sample.self, from: "s.json").value.name == "later")
    }
}
