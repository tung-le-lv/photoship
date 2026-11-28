import CoreGraphics
import Darwin
import Foundation
import ImageIO
import PhotoshipCore
import UniformTypeIdentifiers

/// One benchmark metric (contracts/benchmark-cli.md#metrics-and-budgets).
struct Metric: Sendable {
    let id: String
    let budgetMs: Double
    /// Unit shown in the table; memory metrics report megabytes in the "ms" slot.
    var unit: String = "ms"
    /// Returns the measured value for one run.
    let run: @Sendable (BenchContext) async throws -> Double
}

struct BenchContext: Sendable {
    let folder: URL
    let scratch: URL
}

enum MetricRegistry {
    static var all: [Metric] {
        BrowseMetrics.all + TimelineMetrics.all + StyleMetrics.all + ExportMetrics.all + StrengthMetrics.all
    }
}

struct Options {
    var generate = false
    var count = BenchFolder.photoCount
    var folder: URL?
    var runs = 5
    var jsonPath: URL?
    var only: Set<String>?

    static func parse(_ args: [String]) throws -> Options {
        var options = Options()
        var iterator = args.dropFirst().makeIterator()
        while let arg = iterator.next() {
            switch arg {
            case "--generate": options.generate = true
            case "--count":
                guard let v = iterator.next(), let n = Int(v), n >= BenchFolder.uniqueCount else {
                    throw UsageError("--count needs an integer >= \(BenchFolder.uniqueCount)")
                }
                options.count = n
            case "--folder":
                guard let v = iterator.next() else { throw UsageError("--folder needs a path") }
                options.folder = URL(fileURLWithPath: (v as NSString).expandingTildeInPath)
            case "--runs":
                guard let v = iterator.next(), let n = Int(v), n > 0 else { throw UsageError("--runs needs a positive integer") }
                options.runs = n
            case "--json":
                guard let v = iterator.next() else { throw UsageError("--json needs a path") }
                options.jsonPath = URL(fileURLWithPath: v)
            case "--only":
                guard let v = iterator.next() else { throw UsageError("--only needs metric ids") }
                options.only = Set(v.split(separator: ",").map(String.init))
            case "-h", "--help":
                throw UsageError(nil)
            default:
                throw UsageError("unknown option \(arg)")
            }
        }
        return options
    }
}

struct UsageError: Error {
    let message: String?
    init(_ message: String?) { self.message = message }
    static let usage = "usage: photoship-bench [--generate [--count <n>]] [--folder <path>] [--runs <n>] [--json <path>] [--only <metric,...>]"
}

struct Result: Codable {
    let id: String
    let medianMs: Double
    let budgetMs: Double
    let status: String
}

enum Machine {
    static func sysctlString(_ name: String) -> String {
        var size = 0
        sysctlbyname(name, nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: size)
        sysctlbyname(name, &buffer, &size, nil, 0)
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    static var memoryBytes: UInt64 {
        var value: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        sysctlbyname("hw.memsize", &value, &size, nil, 0)
        return value
    }

    static var info: [String: String] {
        [
            "model": sysctlString("hw.model"),
            "memoryGB": String(memoryBytes / 1_073_741_824),
            "os": ProcessInfo.processInfo.operatingSystemVersionString,
            "cpu": sysctlString("machdep.cpu.brand_string"),
            "cores": String(ProcessInfo.processInfo.activeProcessorCount),
        ]
    }

    /// Reference machine: Apple Silicon with 8 GB (Constitution III).
    static var isReference: Bool {
        isAppleSilicon && memoryBytes == 8 * 1_073_741_824
    }

    static var isAppleSilicon: Bool {
        #if arch(arm64)
        true
        #else
        false
        #endif
    }

    /// Current resident memory footprint in bytes.
    static var residentBytes: UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : 0
    }
}

/// Times an async block in milliseconds.
func measureMs(_ body: () async throws -> Void) async rethrows -> Double {
    let start = ContinuousClock.now
    try await body()
    let elapsed = ContinuousClock.now - start
    return Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
}

func median(_ values: [Double]) -> Double {
    let sorted = values.sorted()
    guard !sorted.isEmpty else { return 0 }
    return sorted.count % 2 == 1 ? sorted[sorted.count / 2] : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
}

enum BenchFolder {
    static let defaultURL: URL = url(count: photoCount)

    static func url(count: Int) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("photoship-bench/folder-\(count)", isDirectory: true)
    }

    /// Capture date for photo `i`, spread over 4 years in a shuffled order.
    static func captureDate(_ i: Int, count: Int) -> Date {
        let start = Date(timeIntervalSince1970: 1_600_000_000)   // Sep 2020
        let span = 4.0 * 365 * 86_400
        return start.addingTimeInterval(Double((i * 7919) % count) / Double(count) * span)
    }

    static let photoCount = 1000

    /// Distinct encoded files; the rest of the folder is APFS clones of these.
    static let uniqueCount = 50

    /// Creates 1,000 synthetic 24 MP JPEGs (6000 x 4000) with varied EXIF capture dates.
    ///
    /// 50 distinct files are written (4 base images with different metadata, copied losslessly);
    /// the other 950 are APFS clones of those. Each clone is its own file (own inode, decoded
    /// separately by the app), but shares disk blocks, so the folder needs about 300 MB instead of
    /// about 6 GB. On non-APFS volumes it falls back to full copies.
    static func generate(at folder: URL, count: Int = photoCount) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let existing = (try? fm.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".jpg") }.count) ?? 0
        if existing >= count {
            print("Benchmark folder already has \(existing) photos: \(folder.path)")
            return
        }
        print("Generating \(count) × 24 MP JPEGs in \(folder.path) …")
        let bases = (0..<4).map { makeBase(seed: $0) }
        let baseData: [Data] = bases.map { image in
            let data = NSMutableData()
            let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
            CGImageDestinationFinalize(dest)
            return data as Data
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        func name(_ i: Int) -> URL { folder.appendingPathComponent(String(format: "IMG_%04d.jpg", i)) }
        for i in 0..<min(uniqueCount, count) {
            let url = name(i)
            if fm.fileExists(atPath: url.path) { continue }
            let source = CGImageSourceCreateWithData(baseData[i % baseData.count] as CFData, nil)!
            let metadata = CGImageMetadataCreateMutable()
            // Shuffle dates so capture order differs from name order.
            let date = captureDate(i, count: count)
            _ = date // dated by modification date below (see the clone loop)
            CGImageMetadataSetValueMatchingImageProperty(metadata, kCGImagePropertyTIFFDictionary,
                                                         kCGImagePropertyTIFFModel, "BenchCam" as CFString)
            let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
            let options: [CFString: Any] = [kCGImageDestinationMetadata: metadata, kCGImageDestinationMergeMetadata: true]
            var error: Unmanaged<CFError>?
            guard CGImageDestinationCopyImageSource(dest, source, options as CFDictionary, &error) else {
                throw error!.takeRetainedValue()
            }
        }
        for i in uniqueCount..<count {
            let url = name(i)
            if fm.fileExists(atPath: url.path) { continue }
            let original = name(i % uniqueCount)
            if clonefile(original.path, url.path, 0) != 0 {
                try fm.copyItem(at: original, to: url)
            }
            if i % 1000 == 999 { print("  \(i + 1)/\(count)") }
        }
        // Timeline dates come from modification dates (metadata only, so clones keep sharing
        // their blocks). Patching EXIF bytes inside clones proved unreliable: ImageIO's mapped
        // reads could still see the original's shared pages.
        for i in 0..<count {
            try fm.setAttributes([.modificationDate: captureDate(i, count: count)], ofItemAtPath: name(i).path)
        }
    }

    private static func makeBase(seed: Int) -> CGImage {
        let w = 6000, h = 4000
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let hue = Double(seed) / 4
        let top = CGColor(colorSpace: space, components: [0.3 + hue * 0.5, 0.5, 0.9 - hue * 0.4, 1])!
        let bottom = CGColor(colorSpace: space, components: [0.2, 0.4 + hue * 0.3, 0.2, 1])!
        let gradient = CGGradient(colorsSpace: space, colors: [bottom, top] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: h), options: [])
        // Texture so the JPEG is photo-sized (a few MB), not a flat gradient.
        var rng = SplitMix(seed: UInt64(seed + 1))
        for _ in 0..<40_000 {
            let x = Double(rng.next() % UInt64(w)), y = Double(rng.next() % UInt64(h))
            let r = Double(rng.next() % 40) + 4
            ctx.setFillColor(CGColor(colorSpace: space, components: [
                Double(rng.next() % 255) / 255, Double(rng.next() % 255) / 255, Double(rng.next() % 255) / 255, 0.6,
            ])!)
            ctx.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
        }
        return ctx.makeImage()!
    }
}

struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
