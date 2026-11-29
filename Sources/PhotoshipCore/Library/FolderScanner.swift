import Foundation
import UniformTypeIdentifiers

/// A supported photo file found directly inside a folder.
public struct ScannedFile: Sendable, Hashable {
    public var name: String
    public var fileID: UInt64
    public var fileSize: Int64
    public var modifiedAt: Date
    public var format: PhotoFormat
    /// RAW files of the same shot (same base name), e.g. ["DSCF0001.RAF"] for "DSCF0001.JPG".
    public var companions: [String]

    public init(name: String, fileID: UInt64, fileSize: Int64, modifiedAt: Date, format: PhotoFormat, companions: [String] = []) {
        self.name = name
        self.fileID = fileID
        self.fileSize = fileSize
        self.modifiedAt = modifiedAt
        self.format = format
        self.companions = companions
    }
}

public enum FolderScanError: Error, Equatable, Sendable {
    case accessDenied
    case missing

    /// data-model.md PhotoFolder.availability for this error.
    public var availability: FolderAvailability {
        switch self {
        case .accessDenied: .accessDenied
        case .missing: .missing
        }
    }
}

/// Lists the supported photos directly in a folder (FR-001, FR-002). Never recurses.
public enum FolderScanner {
    static let keys: [URLResourceKey] = [
        .fileIdentifierKey, .fileSizeKey, .contentModificationDateKey, .contentTypeKey,
        .isDirectoryKey, .isHiddenKey, .isRegularFileKey,
    ]

    public static func scan(_ folder: URL) throws(FolderScanError) -> [ScannedFile] {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw .missing
        }
        let urls: [URL]
        do {
            urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [])
        } catch {
            throw map(error)
        }
        var files: [ScannedFile] = []
        files.reserveCapacity(urls.count)
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isDirectory != true, values.isHidden != true, values.isRegularFile == true else { continue }
            let name = url.lastPathComponent
            guard let format = SupportedFormats.format(fileName: name, contentType: values.contentType) else { continue }
            files.append(ScannedFile(
                name: name,
                fileID: values.fileIdentifier ?? 0,
                fileSize: Int64(values.fileSize ?? 0),
                modifiedAt: values.contentModificationDate ?? .distantPast,
                format: format
            ))
        }
        return pairRAW(files)
    }

    /// Cameras shooting RAW+JPEG write two files per shot (DSCF0001.JPG + DSCF0001.RAF). Each shot
    /// becomes one photo: the JPEG (or HEIC/TIFF/PNG) carries its RAW files as companions. A RAW
    /// with no such partner stays a photo of its own. Base names match case-insensitively.
    static func pairRAW(_ files: [ScannedFile]) -> [ScannedFile] {
        func base(_ name: String) -> String { (name as NSString).deletingPathExtension.lowercased() }
        let raws = Dictionary(grouping: files.filter { $0.format == .raw }, by: { base($0.name) })
        guard !raws.isEmpty else { return files }
        let rank: [PhotoFormat: Int] = [.jpeg: 0, .heic: 1, .tiff: 2, .png: 3]
        // The partner for each base name: JPEG first, then HEIC, TIFF, PNG.
        var partner: [String: String] = [:]
        for file in files where file.format != .raw && raws[base(file.name)] != nil {
            let key = base(file.name)
            if let current = partner[key], let other = files.first(where: { $0.name == current }),
               rank[other.format, default: 9] <= rank[file.format, default: 9] { continue }
            partner[key] = file.name
        }
        return files.compactMap { file in
            let key = base(file.name)
            if file.format == .raw { return partner[key] == nil ? file : nil }
            guard partner[key] == file.name, let group = raws[key] else { return file }
            var paired = file
            paired.companions = group.map(\.name).sorted()
            return paired
        }
    }

    static func map(_ error: Error) -> FolderScanError {
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain {
            switch ns.code {
            case NSFileReadNoPermissionError: return .accessDenied
            case NSFileReadNoSuchFileError, NSFileNoSuchFileError: return .missing
            default: break
            }
        }
        if let posix = ns.userInfo[NSUnderlyingErrorKey] as? NSError, posix.domain == NSPOSIXErrorDomain {
            if posix.code == Int(EACCES) || posix.code == Int(EPERM) { return .accessDenied }
        }
        return .missing
    }
}
