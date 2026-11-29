import Foundation
import Testing
@testable import PhotoshipCore

/// RAW+JPEG shots (e.g. Fujifilm DSCF0001.JPG + DSCF0001.RAF) become one photo; RAW-only shots
/// stay photos of their own. The scanner only reads names and types, so placeholder bytes do.
@Suite struct RAWPairingTests {
    private func scan(_ names: [String]) throws -> [ScannedFile] {
        let dir = TempDir("raw")
        for name in names { try Data("x".utf8).write(to: dir.file(name)) }
        return try FolderScanner.scan(dir.url).sorted { $0.name < $1.name }
    }

    @Test func rawFilesAreRecognised() {
        for name in ["DSCF0001.RAF", "IMG_1.DNG", "IMG_2.CR3", "DSC_3.NEF", "DSC04.ARW"] {
            #expect(SupportedFormats.format(fileName: name, contentType: nil) == .raw, "\(name)")
        }
        #expect(SupportedFormats.format(fileName: "scan.tiff", contentType: nil) == .tiff)
    }

    @Test func jpegAndRAWOfTheSameShotBecomeOnePhoto() throws {
        let files = try scan(["DSCF0001.JPG", "DSCF0001.RAF", "DSCF0002.JPG", "DSCF0003.RAF"])
        #expect(files.map(\.name) == ["DSCF0001.JPG", "DSCF0002.JPG", "DSCF0003.RAF"])
        #expect(files[0].companions == ["DSCF0001.RAF"])
        #expect(files[1].companions.isEmpty)
        #expect(files[2].format == .raw && files[2].companions.isEmpty)
    }

    @Test func pairingIgnoresCaseAndPrefersJPEG() throws {
        let files = try scan(["dscf0004.jpg", "DSCF0004.RAF", "DSCF0004.HEIC"])
        let jpeg = try #require(files.first { $0.name == "dscf0004.jpg" })
        #expect(jpeg.companions == ["DSCF0004.RAF"])
        // The HEIC stays a separate photo without the RAW.
        #expect(files.first { $0.name == "DSCF0004.HEIC" }?.companions == [])
        #expect(!files.contains { $0.name == "DSCF0004.RAF" })
    }
}
