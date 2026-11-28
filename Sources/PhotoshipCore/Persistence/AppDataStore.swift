import Foundation

/// A JSON file with a top-level `schemaVersion` (contracts/app-data.md#write-rules).
public protocol VersionedFile: Codable, Sendable {
    static var currentSchemaVersion: Int { get }
    /// The value used when the file is missing or corrupt.
    static func makeDefault() -> Self
}

private struct SchemaProbe: Decodable { let schemaVersion: Int }

/// Loads and saves the app's own JSON files under Application Support.
///
/// - Writes are sorted-key UTF-8 JSON, atomic, and debounced to at most one per second per file.
/// - A file with a newer `schemaVersion` than this build knows is treated as read-only.
/// - Corrupt JSON is renamed to `<name>.corrupt-<timestamp>.json` and replaced with defaults.
public final class AppDataStore: @unchecked Sendable {
    public enum LoadOutcome: Equatable, Sendable {
        case loaded, missing, recoveredFromCorruption, newerVersionReadOnly
    }

    public let root: URL
    public let debounceInterval: TimeInterval

    private let lock = NSLock()
    private var pending: [String: Data] = [:]
    private var scheduled: Set<String> = []
    private var readOnlyPaths: Set<String> = []
    private let queue = DispatchQueue(label: "app.photoship.appdatastore", qos: .utility)

    public init(root: URL = AppDataStore.defaultRoot(), debounceInterval: TimeInterval = 1.0) {
        self.root = root
        self.debounceInterval = debounceInterval
    }

    public static func defaultRoot() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent(Photoship.bundleIdentifier, isDirectory: true)
    }

    public static func defaultCachesRoot() -> URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent(Photoship.bundleIdentifier, isDirectory: true)
    }

    public func url(for relativePath: String) -> URL {
        root.appendingPathComponent(relativePath, isDirectory: false)
    }

    // MARK: Loading

    public func load<T: VersionedFile>(_ type: T.Type, from relativePath: String) -> (value: T, outcome: LoadOutcome) {
        let fileURL = url(for: relativePath)
        guard let data = try? Data(contentsOf: fileURL) else {
            return (T.makeDefault(), .missing)
        }
        guard let probe = try? JSONDecoder().decode(SchemaProbe.self, from: data) else {
            quarantine(fileURL)
            return (T.makeDefault(), .recoveredFromCorruption)
        }
        if probe.schemaVersion > T.currentSchemaVersion {
            lock.withLock { _ = readOnlyPaths.insert(relativePath) }
            Log.persistence.notice("\(relativePath, privacy: .public) has newer schema \(probe.schemaVersion); read-only")
            let value = (try? Self.decoder.decode(T.self, from: data)) ?? T.makeDefault()
            return (value, .newerVersionReadOnly)
        }
        do {
            return (try Self.decoder.decode(T.self, from: data), .loaded)
        } catch {
            Log.persistence.error("corrupt \(relativePath, privacy: .public): \(error.localizedDescription, privacy: .public)")
            quarantine(fileURL)
            return (T.makeDefault(), .recoveredFromCorruption)
        }
    }

    public func isReadOnly(_ relativePath: String) -> Bool {
        lock.withLock { readOnlyPaths.contains(relativePath) }
    }

    // MARK: Saving

    /// Writes immediately (atomic). Ignored for read-only paths.
    public func save<T: Encodable>(_ value: T, to relativePath: String) throws {
        guard !isReadOnly(relativePath) else { return }
        let data = try Self.encoder.encode(value)
        lock.withLock { _ = pending.removeValue(forKey: relativePath) }
        try write(data, to: relativePath)
    }

    /// Encodes now and writes after the debounce interval; later calls replace earlier ones.
    public func scheduleSave<T: Encodable>(_ value: T, to relativePath: String) {
        guard !isReadOnly(relativePath) else { return }
        guard let data = try? Self.encoder.encode(value) else {
            Log.persistence.error("failed to encode \(relativePath, privacy: .public)")
            return
        }
        let shouldSchedule: Bool = lock.withLock {
            pending[relativePath] = data
            return scheduled.insert(relativePath).inserted
        }
        guard shouldSchedule else { return }
        queue.asyncAfter(deadline: .now() + debounceInterval) { [weak self] in
            self?.flush(relativePath)
        }
    }

    /// Writes every pending debounced save now. Call on quit.
    public func flushAll() {
        let paths: [String] = lock.withLock { Array(pending.keys) }
        for path in paths { flush(path) }
    }

    public var hasPendingWrites: Bool { lock.withLock { !pending.isEmpty } }

    private func flush(_ relativePath: String) {
        let data: Data? = lock.withLock {
            scheduled.remove(relativePath)
            return pending.removeValue(forKey: relativePath)
        }
        guard let data else { return }
        do {
            try write(data, to: relativePath)
        } catch {
            Log.persistence.error("write failed \(relativePath, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    private func write(_ data: Data, to relativePath: String) throws {
        let fileURL = url(for: relativePath)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }

    private func quarantine(_ fileURL: URL) {
        let stamp = Int(Date().timeIntervalSince1970)
        let name = fileURL.deletingPathExtension().lastPathComponent
        let target = fileURL.deletingLastPathComponent().appendingPathComponent("\(name).corrupt-\(stamp).json")
        try? FileManager.default.moveItem(at: fileURL, to: target)
        Log.persistence.error("quarantined corrupt file to \(target.lastPathComponent, privacy: .public)")
    }

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(ISO8601Dates.string(from: date))
        }
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = ISO8601Dates.date(from: text) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "invalid date \(text)")
            }
            return date
        }
        return decoder
    }()
}

/// ISO 8601 with millisecond precision (so file modification dates compare exactly enough).
enum ISO8601Dates {
    nonisolated(unsafe) private static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    nonisolated(unsafe) private static let plain = ISO8601DateFormatter()
    private static let lock = NSLock()

    static func string(from date: Date) -> String { lock.withLock { fractional.string(from: date) } }

    static func date(from text: String) -> Date? {
        lock.withLock { fractional.date(from: text) ?? plain.date(from: text) }
    }
}
