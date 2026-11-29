import Foundation

/// Moves photos to the macOS Trash and back. The only way the app ever touches an original
/// (Constitution II exception): it is user-initiated, confirmed, recoverable from the Trash with
/// Finder's Put Back, and undoable. Nothing is ever deleted permanently or overwritten.
public enum PhotoTrash {
    public struct Item: Sendable, Equatable {
        /// Where the photo was.
        public let original: URL
        /// Where it is now, in the Trash.
        public let inTrash: URL
    }

    public struct Result: Sendable {
        public var trashed: [Item] = []
        /// Files that couldn't be moved (locked, no permission), with the system's reason.
        public var failed: [(name: String, reason: String)] = []
        /// Files that were already gone (moved or deleted elsewhere): nothing to do, not an error.
        public var alreadyGone: [String] = []
    }

    /// Moves each file to the Trash of its volume.
    public static func moveToTrash(_ urls: [URL]) -> Result {
        var result = Result()
        for url in urls {
            guard FileManager.default.fileExists(atPath: url.path) else {
                result.alreadyGone.append(url.lastPathComponent)
                continue
            }
            var resulting: NSURL?
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
                result.trashed.append(Item(original: url, inTrash: (resulting as URL?) ?? url))
            } catch {
                let ns = error as NSError
                let underlying = (ns.userInfo[NSUnderlyingErrorKey] as? NSError)?.localizedDescription
                result.failed.append((url.lastPathComponent, underlying ?? ns.localizedDescription))
            }
        }
        return result
    }

    /// Moves trashed files back to where they were. A file whose original name has been taken in
    /// the meantime stays in the Trash (moving never overwrites). Returns the items put back.
    @discardableResult
    public static func putBack(_ items: [Item]) -> [Item] {
        items.filter { item in
            guard !FileManager.default.fileExists(atPath: item.original.path) else { return false }
            return (try? FileManager.default.moveItem(at: item.inTrash, to: item.original)) != nil
        }
    }
}
