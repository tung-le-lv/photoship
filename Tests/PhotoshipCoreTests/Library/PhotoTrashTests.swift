import Foundation
import Testing
@testable import PhotoshipCore

/// Put Back (Undo of Move to Trash). Uses a stand-in trash folder, never the user's real Trash.
@Suite struct PhotoTrashTests {
    @Test func putBackRestoresTheFile() throws {
        let dir = TempDir("trash")
        let folder = dir.file("Photos"), trash = dir.file("Trash")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        let inTrash = trash.appendingPathComponent("a.jpg")
        try Data("photo".utf8).write(to: inTrash)
        let item = PhotoTrash.Item(original: folder.appendingPathComponent("a.jpg"), inTrash: inTrash)
        #expect(PhotoTrash.putBack([item]) == [item])
        #expect(try Data(contentsOf: item.original) == Data("photo".utf8))
        #expect(!FileManager.default.fileExists(atPath: inTrash.path))
    }

    @Test func putBackNeverOverwritesANewFileWithTheSameName() throws {
        let dir = TempDir("trash")
        let original = dir.file("a.jpg"), inTrash = dir.file("trashed-a.jpg")
        try Data("new".utf8).write(to: original)
        try Data("old".utf8).write(to: inTrash)
        #expect(PhotoTrash.putBack([PhotoTrash.Item(original: original, inTrash: inTrash)]).isEmpty)
        #expect(try Data(contentsOf: original) == Data("new".utf8))
        #expect(FileManager.default.fileExists(atPath: inTrash.path))
    }
}
