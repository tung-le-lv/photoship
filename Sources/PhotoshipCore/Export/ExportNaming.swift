import Darwin
import Foundation

public enum ExportNamingError: Error, Equatable, Sendable {
    /// Every suffix up to -9999 is taken.
    case namesExhausted
    case renameFailed(errno: Int32)
}

/// Export file names and the no-overwrite commit (contracts/export-output.md#file-name).
public enum ExportNaming {
    public static let maxSuffix = 9999
    public static let tempPrefix = ".photoship-"
    public static let tempSuffix = ".tmp"

    /// The source file name without its last extension ("trip.2024.jpg" → "trip.2024").
    public static func baseName(_ fileName: String) -> String {
        let base = (fileName as NSString).deletingPathExtension
        return base.isEmpty ? fileName : base
    }

    /// "<base>-<styleID>.<ext>" for index 1, then "<base>-<styleID>-<index>.<ext>"; the extension
    /// follows the export format (jpg, heic, png or tiff).
    public static func candidate(base: String, styleID: StyleID, index: Int, fileExtension: String = "jpg") -> String {
        index <= 1 ? "\(base)-\(styleID).\(fileExtension)" : "\(base)-\(styleID)-\(index).\(fileExtension)"
    }

    public static func tempURL(in directory: URL) -> URL {
        directory.appendingPathComponent("\(tempPrefix)\(UUID().uuidString)\(tempSuffix)")
    }

    /// Moves `temp` to the first free candidate name using `renamex_np(RENAME_EXCL)`, which fails
    /// rather than overwrites, so no existing file can ever be replaced. Names are compared
    /// case-insensitively. On failure the temp file is left for the caller to delete.
    public static func commit(temp: URL, directory: URL, base: String, styleID: StyleID,
                              fileExtension: String = "jpg") throws(ExportNamingError) -> URL {
        let taken = Set(((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).map { $0.lowercased() })
        for index in 1...maxSuffix {
            let name = candidate(base: base, styleID: styleID, index: index, fileExtension: fileExtension)
            if taken.contains(name.lowercased()) { continue }
            let target = directory.appendingPathComponent(name)
            let result = temp.path.withCString { from in
                target.path.withCString { to in renamex_np(from, to, UInt32(RENAME_EXCL)) }
            }
            if result == 0 { return target }
            let code = errno
            if code == EEXIST { continue }
            throw .renameFailed(errno: code)
        }
        throw .namesExhausted
    }

    /// Deletes leftover temp files older than `age` (they only exist after a crash).
    public static func cleanLeftovers(in directory: URL, olderThan age: TimeInterval = 3600) {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: directory.path) else { return }
        let cutoff = Date().addingTimeInterval(-age)
        for name in names where name.hasPrefix(tempPrefix) && name.hasSuffix(tempSuffix) {
            let url = directory.appendingPathComponent(name)
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if modified < cutoff { try? fm.removeItem(at: url) }
        }
    }
}
