import Foundation
import UniformTypeIdentifiers

/// A supported photo file found directly inside a folder.
public struct ScannedFile: Sendable, Hashable {
    public var name: String
    public var fileID: UInt64
    public var fileSize: Int64
    public var modifiedAt: Date
    public var format: PhotoFormat

    public init(name: String, fileID: UInt64, fileSize: Int64, modifiedAt: Date, format: PhotoFormat) {
        self.name = name
        self.fileID = fileID
        self.fileSize = fileSize
        self.modifiedAt = modifiedAt
        self.format = format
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
        return files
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
