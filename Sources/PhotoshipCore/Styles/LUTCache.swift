import Foundation

/// Builds style LUTs on first use and keeps the most recently used ones (research R2).
///
/// - No LUT is built at catalog load, so launch cost doesn't grow with the library.
/// - Concurrent first uses of a style share one build (data-model.md LUTCache.inflight).
/// - At most `capacity` LUTs are kept (data-model.md LUTCache.capacity); the least recently used
///   one is evicted first. A rebuilt LUT is byte-identical, because building is deterministic.
public final class LUTCache: @unchecked Sendable {
    public static let defaultCapacity = 16

    public let capacity: Int
    private let lock = NSLock()
    /// data-model.md LUTCache.entries
    private var entries: [StyleID: (lut: Data, lastUsed: UInt64)] = [:]
    private var inflight: [StyleID: Build] = [:]
    private var tick: UInt64 = 0
    private var _bakedCount = 0

    private final class Build: @unchecked Sendable {
        let done = NSCondition()
        var result: Data?
    }

    public init(capacity: Int = LUTCache.defaultCapacity) {
        self.capacity = max(1, capacity)
    }

    /// LUTs built so far (for tests and benchmarks).
    public var bakedCount: Int { lock.withLock { _bakedCount } }

    /// Number of LUTs currently cached.
    public var count: Int { lock.withLock { entries.count } }

    public func contains(_ id: StyleID) -> Bool { lock.withLock { entries[id] != nil } }

    public func removeAll() {
        lock.withLock { entries.removeAll() }
    }

    public func lut(for definition: StyleDefinition) -> Data {
        let id = definition.id
        let (cached, build, owner): (Data?, Build?, Bool) = lock.withLock {
            tick += 1
            if let entry = entries[id] {
                entries[id] = (entry.lut, tick)
                return (entry.lut, nil, false)
            }
            if let existing = inflight[id] { return (nil, existing, false) }
            let build = Build()
            inflight[id] = build
            return (nil, build, true)
        }
        if let cached { return cached }
        guard let build else { fatalError("unreachable") }

        if !owner {
            build.done.lock()
            while build.result == nil { build.done.wait() }
            let result = build.result!
            build.done.unlock()
            return result
        }

        let lut = LUTBuilder.cubeData(for: definition)
        lock.withLock {
            tick += 1
            entries[id] = (lut, tick)
            inflight.removeValue(forKey: id)
            _bakedCount += 1
            while entries.count > capacity, let oldest = entries.min(by: { $0.value.lastUsed < $1.value.lastUsed })?.key {
                entries.removeValue(forKey: oldest)
            }
        }
        build.done.lock()
        build.result = lut
        build.done.broadcast()
        build.done.unlock()
        return lut
    }
}
