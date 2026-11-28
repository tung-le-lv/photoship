import Foundation
import Testing
@testable import PhotoshipCore

@Suite struct FolderScannerTests {
    @Test func returnsOnlySupportedPhotosDirectlyInFolder() throws {
        let dir = TempDir("scan")
        let folder = try dir.copyFixtureFolder("folder-sample")
        // Make sure a hidden photo exists even if a copy step dropped dotfiles.
        try FileManager.default.copyItem(at: Fixtures.url("formats/sample.jpg"), to: folder.appendingPathComponent(".also-hidden.jpg"))
        let names = try FolderScanner.scan(folder).map(\.name).sorted()
        // notes.txt, hidden files and subfolder/e.jpg are excluded; broken.jpg is a "photo" by type.
        #expect(names == ["a.jpg", "b.heic", "broken.jpg", "c.png", "d.tiff"])
    }

    @Test func decidesByContentTypeNotJustExtension() throws {
        let dir = TempDir("scan")
        try FileManager.default.copyItem(at: Fixtures.url("formats/sample.jpg"), to: dir.file("photo.JPEG"))
        try FileManager.default.copyItem(at: Fixtures.url("formats/sample.tiff"), to: dir.file("scan.tif"))
        try Data("x".utf8).write(to: dir.file("readme.md"))
        try Data("x".utf8).write(to: dir.file("movie.mov"))
        let files = try FolderScanner.scan(dir.url)
        #expect(Set(files.map(\.name)) == ["photo.JPEG", "scan.tif"])
        #expect(Set(files.map(\.format)) == [.jpeg, .tiff])
    }

    @Test func readsFileAttributes() throws {
        let dir = TempDir("scan")
        try FileManager.default.copyItem(at: Fixtures.url("formats/sample.heic"), to: dir.file("x.heic"))
        let file = try #require(try FolderScanner.scan(dir.url).first)
        #expect(file.format == .heic)
        #expect(file.fileID != 0)
        #expect(file.fileSize > 0)
        #expect(file.modifiedAt > Date(timeIntervalSince1970: 0))
    }

    @Test func emptyFolderGivesEmptyList() throws {
        let dir = TempDir("scan")
        #expect(try FolderScanner.scan(dir.url).isEmpty)
    }

    @Test func missingFolderMapsToMissing() {
        #expect(throws: FolderScanError.missing) {
            try FolderScanner.scan(URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)"))
        }
        #expect(FolderScanError.missing.availability == .missing)
    }

    @Test func unreadableFolderMapsToAccessDenied() throws {
        let dir = TempDir("scan")
        let locked = dir.file("locked")
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
        #expect(throws: FolderScanError.accessDenied) { try FolderScanner.scan(locked) }
        #expect(FolderScanError.accessDenied.availability == .accessDenied)
    }
}
