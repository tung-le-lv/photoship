import Foundation
import PhotoshipCore

// photoship-bench: headless performance harness (contracts/benchmark-cli.md, Constitution III).

let options: Options
do {
    options = try Options.parse(CommandLine.arguments)
} catch let error as UsageError {
    if let message = error.message { FileHandle.standardError.write(Data("error: \(message)\n".utf8)) }
    print(UsageError.usage)
    exit(error.message == nil ? 0 : 2)
}

let folder = options.folder ?? BenchFolder.url(count: options.count)
if options.generate && options.folder == nil {
    do { try BenchFolder.generate(at: folder, count: options.count) } catch {
        FileHandle.standardError.write(Data("error: generating benchmark folder failed: \(error)\n".utf8))
        exit(2)
    }
}

var isDirectory: ObjCBool = false
guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
    FileHandle.standardError.write(Data("error: benchmark folder not found: \(folder.path) (run with --generate)\n".utf8))
    exit(2)
}

let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("photoship-bench-\(UUID().uuidString)")
try? FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: scratch) }

let context = BenchContext(folder: folder, scratch: scratch)
let metrics = MetricRegistry.all.filter { options.only?.contains($0.id) ?? true }

print("Machine: " + Machine.info.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ", "))
if !Machine.isReference {
    print("Notice: this is not the reference machine (Apple Silicon, 8 GB); budgets are indicative only.")
}
print("Folder: \(folder.path)")
print("")
print("metric".padding(toLength: 16, withPad: " ", startingAt: 0) + "median".leftPad(10) + "budget".leftPad(10) + "   status")

var results: [Result] = []
var exitCode: Int32 = 0
for metric in metrics {
    var values: [Double] = []
    do {
        for _ in 0..<options.runs { values.append(try await metric.run(context)) }
    } catch {
        print("\(metric.id): error \(error)")
        exitCode = 2
        continue
    }
    let value = median(values)
    let over = (value - metric.budgetMs) / metric.budgetMs
    let status = value <= metric.budgetMs ? "ok" : over <= 0.10 ? "warn" : "FAIL"
    if status == "FAIL" && exitCode == 0 { exitCode = 1 }
    let suffix = status == "ok" ? "" : String(format: " (+%.0f%%)", over * 100)
    let unit = metric.unit
    print(metric.id.padding(toLength: 16, withPad: " ", startingAt: 0)
        + String(format: "%.0f %@", value, unit).leftPad(10)
        + String(format: "%.0f %@", metric.budgetMs, unit).leftPad(10)
        + "   \(status)\(suffix)")
    results.append(Result(id: metric.id, medianMs: value, budgetMs: metric.budgetMs, status: status))
}

if let jsonPath = options.jsonPath {
    struct Report: Codable { let machine: [String: String]; let date: String; let results: [Result] }
    let report = Report(machine: Machine.info, date: ISO8601DateFormatter().string(from: Date()), results: results)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(report).write(to: jsonPath)
}

exit(exitCode)

extension String {
    func leftPad(_ width: Int) -> String {
        count >= width ? self : String(repeating: " ", count: width - count) + self
    }
}
