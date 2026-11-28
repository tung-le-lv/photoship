import Foundation
import Testing
@testable import PhotoshipCore

@Suite struct ExportNamingTests {
    private func commit(in dir: TempDir, source: String, style: String) throws -> String {
        let temp = ExportNaming.tempURL(in: dir.url)
        try Data("new".utf8).write(to: temp)
        return try ExportNaming.commit(temp: temp, directory: dir.url, base: ExportNaming.baseName(source), styleID: style).lastPathComponent
    }

    @Test func contractTableRows() throws {
        let dir = TempDir("naming")
        #expect(try commit(in: dir, source: "IMG_0042.HEIC", style: "nostalgic") == "IMG_0042-nostalgic.jpg")
        // Destination already has IMG_0042-nostalgic.jpg → -2
        #expect(try commit(in: dir, source: "IMG_0042.jpg", style: "nostalgic") == "IMG_0042-nostalgic-2.jpg")
        try Data().write(to: dir.file("beach-soft-portrait.jpg"))
        try Data().write(to: dir.file("beach-soft-portrait-2.jpg"))
        #expect(try commit(in: dir, source: "beach.png", style: "soft-portrait") == "beach-soft-portrait-3.jpg")
    }

    @Test func baseNameDropsOnlyLastExtension() {
        #expect(ExportNaming.baseName("trip.2024.jpg") == "trip.2024")
        #expect(ExportNaming.baseName("IMG_0042.HEIC") == "IMG_0042")
        #expect(ExportNaming.baseName("noext") == "noext")
        #expect(ExportNaming.candidate(base: "trip.2024", styleID: "vivid", index: 1) == "trip.2024-vivid.jpg")
        #expect(ExportNaming.candidate(base: "trip.2024", styleID: "vivid", index: 3) == "trip.2024-vivid-3.jpg")
    }

    @Test func collisionsAreCaseInsensitive() throws {
        let dir = TempDir("naming")
        try Data().write(to: dir.file("IMG_7-NOSTALGIC.JPG"))
        #expect(try commit(in: dir, source: "IMG_7.jpg", style: "nostalgic") == "IMG_7-nostalgic-2.jpg")
    }

    @Test func neverOverwritesExistingFile() throws {
        let dir = TempDir("naming")
        let existing = dir.file("a-vivid.jpg")
        let original = Data("keep me".utf8)
        try original.write(to: existing)
        let name = try commit(in: dir, source: "a.jpg", style: "vivid")
        #expect(name == "a-vivid-2.jpg")
        #expect(try Data(contentsOf: existing) == original)
    }

    @Test func exhaustedSuffixesFail() throws {
        let dir = TempDir("naming")
        let fm = FileManager.default
        for index in 1...ExportNaming.maxSuffix {
            fm.createFile(atPath: dir.file(ExportNaming.candidate(base: "x", styleID: "vivid", index: index)).path, contents: nil)
        }
        let temp = ExportNaming.tempURL(in: dir.url)
        try Data("new".utf8).write(to: temp)
        #expect(throws: ExportNamingError.namesExhausted) {
            try ExportNaming.commit(temp: temp, directory: dir.url, base: "x", styleID: "vivid")
        }
    }

    @Test func leftoverTempFilesOlderThanAnHourAreCleaned() throws {
        let dir = TempDir("naming")
        let old = dir.file(".photoship-old.tmp"), fresh = dir.file(".photoship-fresh.tmp"), other = dir.file("keep.tmp")
        for url in [old, fresh, other] { try Data().write(to: url) }
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -7200)], ofItemAtPath: old.path)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -7200)], ofItemAtPath: other.path)
        ExportNaming.cleanLeftovers(in: dir.url)
        #expect(!FileManager.default.fileExists(atPath: old.path))
        #expect(FileManager.default.fileExists(atPath: fresh.path))
        #expect(FileManager.default.fileExists(atPath: other.path))
    }
}
