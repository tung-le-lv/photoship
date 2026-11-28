import Foundation

/// Security-scoped bookmarks for recent folders and the export destination (research R9).
public enum BookmarkStore {
    public struct Resolved: Sendable {
        public var url: URL
        /// The bookmark should be recreated and saved again.
        public var isStale: Bool
    }

    /// Creates a security-scoped bookmark, falling back to a plain bookmark outside the sandbox.
    public static func makeBookmark(for url: URL) throws -> Data {
        do {
            return try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        } catch {
            return try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        }
    }

    /// Resolves a bookmark. Returns nil when the target no longer exists (shown as unavailable).
    public static func resolve(_ data: Data) -> Resolved? {
        var stale = false
        let url = (try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale))
            ?? (try? URL(resolvingBookmarkData: data, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale))
        guard let url, FileManager.default.fileExists(atPath: url.path) else { return nil }
        return Resolved(url: url, isStale: stale)
    }
}

/// Keeps a security-scoped resource open for as long as the value lives.
public final class SecurityScopedAccess: @unchecked Sendable {
    public let url: URL
    private let started: Bool

    public init(_ url: URL) {
        self.url = url
        started = url.startAccessingSecurityScopedResource()
    }

    deinit {
        if started { url.stopAccessingSecurityScopedResource() }
    }
}
