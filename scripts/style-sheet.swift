#!/usr/bin/env swift
// Renders a contact sheet of style reference images for reviewing looks by eye.
// Usage: swift scripts/style-sheet.swift <out.png> [style-id ...]
// Rows are styles (grouped by genre, labelled), columns are the 5 chart fixtures.
import AppKit

let repo = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let fixtures = repo.appendingPathComponent("Tests/PhotoshipCoreTests/Fixtures")
let stylesDir = repo.appendingPathComponent("Sources/PhotoshipCore/Resources/styles")
guard CommandLine.arguments.count >= 2 else { print("usage: style-sheet.swift <out.png> [style-id ...]"); exit(2) }
let out = URL(fileURLWithPath: CommandLine.arguments[1])
let only = Set(CommandLine.arguments.dropFirst(2))

struct Row { let id: String; let name: String; let genre: String; let genreOrder: Int; let sort: Int }
let genresJSON = try JSONSerialization.jsonObject(with: Data(contentsOf: stylesDir.appendingPathComponent("genres.json"))) as! [String: Any]
var genreInfo: [String: (String, Int)] = [:]
for g in genresJSON["genres"] as! [[String: Any]] { genreInfo[g["id"] as! String] = (g["name"] as! String, g["order"] as! Int) }
var rows = [Row(id: "original", name: "Original", genre: "", genreOrder: -1, sort: 0)]
for file in try FileManager.default.contentsOfDirectory(at: stylesDir, includingPropertiesForKeys: nil) where file.pathExtension == "json" && file.lastPathComponent != "genres.json" {
    let s = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
    let genre = s["genre"] as? String ?? "?"
    rows.append(Row(id: s["id"] as! String, name: s["name"] as! String, genre: genreInfo[genre]?.0 ?? genre,
                    genreOrder: genreInfo[genre]?.1 ?? 99, sort: s["sortIndex"] as? Int ?? 0))
}
rows = rows.filter { only.isEmpty || only.contains($0.id) || $0.id == "original" }
rows.sort { ($0.genreOrder, $0.sort) < ($1.genreOrder, $1.sort) }

let charts = ["scene-landscape", "scene-portrait", "skin-tones", "color-chart", "gray-ramp"]
let cell = 150, labelWidth = 190, rowHeight = cell + 4
let width = labelWidth + cell * charts.count, height = rowHeight * rows.count
let image = NSImage(size: NSSize(width: width, height: height))
image.lockFocus()
NSColor(white: 0.2, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: width, height: height).fill()
for (r, row) in rows.enumerated() {
    let y = height - (r + 1) * rowHeight
    let label = row.genre.isEmpty ? row.name : "\(row.name)\n\(row.genre)"
    (label as NSString).draw(in: NSRect(x: 6, y: y + cell / 2 - 18, width: labelWidth - 10, height: 40),
                             withAttributes: [.foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 12)])
    for (c, chart) in charts.enumerated() {
        let path = row.id == "original"
            ? fixtures.appendingPathComponent("charts/\(chart).\(chart.hasPrefix("scene") ? "jpg" : "png")")
            : fixtures.appendingPathComponent("references/\(row.id)/\(chart).png")
        guard let im = NSImage(contentsOf: path) else { continue }
        let scale = min(Double(cell - 6) / im.size.width, Double(cell - 6) / im.size.height)
        let size = NSSize(width: im.size.width * scale, height: im.size.height * scale)
        im.draw(in: NSRect(x: Double(labelWidth + c * cell) + (Double(cell) - size.width) / 2,
                           y: Double(y) + (Double(cell) - size.height) / 2, width: size.width, height: size.height))
    }
}
image.unlockFocus()
let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
try rep.representation(using: .png, properties: [:])!.write(to: out)
print("wrote \(out.path) (\(rows.count) rows)")
