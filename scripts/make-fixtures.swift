#!/usr/bin/env swift
// Generates the synthetic test fixtures in Tests/PhotoshipCoreTests/Fixtures/.
// Usage: swift scripts/make-fixtures.swift
// All images are generated here (no third-party content), so they are free to commit.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath: CommandLine.arguments[0])
    .deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Tests/PhotoshipCoreTests/Fixtures")

let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
let p3 = CGColorSpace(name: CGColorSpace.displayP3)!

func makeContext(_ w: Int, _ h: Int, space: CGColorSpace = srgb) -> CGContext {
    CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

func rgb(_ r: Int, _ g: Int, _ b: Int) -> CGColor {
    CGColor(colorSpace: srgb, components: [CGFloat(r) / 255, CGFloat(g) / 255, CGFloat(b) / 255, 1])!
}

func write(_ image: CGImage, to relative: String, type: UTType, properties: [CFString: Any] = [:]) {
    let url = root.appendingPathComponent(relative)
    try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
        fatalError("cannot create destination for \(relative)")
    }
    var props = properties
    if type == .jpeg || type == .heic { props[kCGImageDestinationLossyCompressionQuality] = 0.92 }
    CGImageDestinationAddImage(dest, image, props as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { fatalError("cannot write \(relative)") }
    print("wrote \(relative)")
}

// MARK: - Charts

/// 24 patches (6 x 4) with commonly published colour-chart sRGB approximations.
func colorChart() -> CGImage {
    let colors: [(Int, Int, Int)] = [
        (115, 82, 68), (194, 150, 130), (98, 122, 157), (87, 108, 67), (133, 128, 177), (103, 189, 170),
        (214, 126, 44), (80, 91, 166), (193, 90, 99), (94, 60, 108), (157, 188, 64), (224, 163, 46),
        (56, 61, 150), (70, 148, 73), (175, 54, 60), (231, 199, 31), (187, 86, 149), (8, 133, 161),
        (243, 243, 242), (200, 200, 200), (160, 160, 160), (122, 122, 121), (85, 85, 85), (52, 52, 52),
    ]
    let w = 1024, h = 683
    let ctx = makeContext(w, h)
    ctx.setFillColor(rgb(30, 30, 30)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    let pw = CGFloat(w) / 6, ph = CGFloat(h) / 4
    for (i, c) in colors.enumerated() {
        let col = i % 6, row = 3 - i / 6
        ctx.setFillColor(rgb(c.0, c.1, c.2))
        ctx.fill(CGRect(x: CGFloat(col) * pw + 6, y: CGFloat(row) * ph + 6, width: pw - 12, height: ph - 12))
    }
    return ctx.makeImage()!
}

/// A smooth ramp on top and a 16-step ramp below.
func grayRamp() -> CGImage {
    let w = 1024, h = 256
    let ctx = makeContext(w, h)
    for x in 0..<w {
        let v = Int(Double(x) / Double(w - 1) * 255)
        ctx.setFillColor(rgb(v, v, v)); ctx.fill(CGRect(x: x, y: 128, width: 1, height: 128))
        let step = (x * 16 / w) * 17
        ctx.setFillColor(rgb(step, step, step)); ctx.fill(CGRect(x: x, y: 0, width: 1, height: 128))
    }
    return ctx.makeImage()!
}

func skinTones() -> CGImage {
    let tones: [(Int, Int, Int)] = [
        (255, 224, 196), (241, 194, 167), (224, 172, 135), (198, 134, 96),
        (161, 102, 70), (125, 78, 52), (92, 56, 39), (61, 38, 28),
    ]
    let w = 1024, h = 512
    let ctx = makeContext(w, h)
    ctx.setFillColor(rgb(90, 110, 90)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    let pw = CGFloat(w) / 4, ph = CGFloat(h) / 2
    for (i, c) in tones.enumerated() {
        let col = i % 4, row = 1 - i / 4
        ctx.setFillColor(rgb(c.0, c.1, c.2))
        ctx.fillEllipse(in: CGRect(x: CGFloat(col) * pw + 16, y: CGFloat(row) * ph + 16, width: pw - 32, height: ph - 32))
    }
    return ctx.makeImage()!
}

/// A photo-like scene: sky gradient, sun, hills, a lake and some foliage.
func scene(width w: Int, height h: Int, warm: Bool) -> CGImage {
    let ctx = makeContext(w, h)
    let sky = CGGradient(colorsSpace: srgb, colors: [
        warm ? rgb(250, 170, 90) : rgb(110, 170, 235),
        warm ? rgb(120, 90, 160) : rgb(30, 80, 170),
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: CGFloat(h) * 0.45), end: CGPoint(x: 0, y: CGFloat(h)), options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
    ctx.setFillColor(rgb(255, 240, 200))
    ctx.fillEllipse(in: CGRect(x: CGFloat(w) * 0.68, y: CGFloat(h) * 0.7, width: CGFloat(w) * 0.1, height: CGFloat(w) * 0.1))
    ctx.setFillColor(rgb(60, 110, 50))
    ctx.move(to: CGPoint(x: 0, y: CGFloat(h) * 0.45))
    for i in 0...20 {
        let x = CGFloat(w) * CGFloat(i) / 20
        ctx.addLine(to: CGPoint(x: x, y: CGFloat(h) * (0.42 + 0.08 * sin(Double(i) * 0.9))))
    }
    ctx.addLine(to: CGPoint(x: CGFloat(w), y: 0)); ctx.addLine(to: CGPoint(x: 0, y: 0)); ctx.fillPath()
    ctx.setFillColor(rgb(40, 90, 130))
    ctx.fill(CGRect(x: CGFloat(w) * 0.1, y: CGFloat(h) * 0.08, width: CGFloat(w) * 0.5, height: CGFloat(h) * 0.15))
    for i in 0..<12 {
        ctx.setFillColor(i % 2 == 0 ? rgb(200, 60, 60) : rgb(230, 200, 60))
        let x = CGFloat(w) * (0.65 + 0.025 * CGFloat(i)), y = CGFloat(h) * (0.12 + 0.02 * CGFloat(i % 4))
        ctx.fillEllipse(in: CGRect(x: x, y: y, width: CGFloat(w) * 0.02, height: CGFloat(w) * 0.02))
    }
    // A skin-tone face-like oval for portrait styles.
    ctx.setFillColor(rgb(224, 172, 135))
    ctx.fillEllipse(in: CGRect(x: CGFloat(w) * 0.3, y: CGFloat(h) * 0.25, width: CGFloat(w) * 0.12, height: CGFloat(w) * 0.16))
    return ctx.makeImage()!
}

func solid(_ w: Int, _ h: Int, _ color: CGColor, space: CGColorSpace = srgb) -> CGImage {
    let ctx = makeContext(w, h, space: space)
    ctx.setFillColor(color); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    return ctx.makeImage()!
}

/// Landscape-shaped pixels: red top half, blue bottom half (to check orientation).
func orientationPixels() -> CGImage {
    let ctx = makeContext(300, 200)
    ctx.setFillColor(rgb(0, 0, 255)); ctx.fill(CGRect(x: 0, y: 0, width: 300, height: 100))
    ctx.setFillColor(rgb(255, 0, 0)); ctx.fill(CGRect(x: 0, y: 100, width: 300, height: 100))
    return ctx.makeImage()!
}

func exif(date: String) -> [CFString: Any] {
    [kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: date]]
}

// MARK: - Generate

try? FileManager.default.removeItem(at: root.appendingPathComponent("folder-sample"))

write(colorChart(), to: "charts/color-chart.png", type: .png)
write(grayRamp(), to: "charts/gray-ramp.png", type: .png)
write(skinTones(), to: "charts/skin-tones.png", type: .png)
write(scene(width: 1024, height: 683, warm: false), to: "charts/scene-landscape.jpg", type: .jpeg)
write(scene(width: 683, height: 1024, warm: true), to: "charts/scene-portrait.jpg", type: .jpeg)

let sample = scene(width: 640, height: 427, warm: false)
write(sample, to: "formats/sample.jpg", type: .jpeg)
write(sample, to: "formats/sample.png", type: .png)
write(sample, to: "formats/sample.heic", type: .heic)
write(sample, to: "formats/sample.tiff", type: .tiff)
write(solid(320, 240, CGColor(colorSpace: p3, components: [1, 0, 0, 1])!, space: p3), to: "formats/display-p3.jpg", type: .jpeg)

write(orientationPixels(), to: "metadata/orientation-6.jpg", type: .jpeg, properties: [kCGImagePropertyOrientation: 6])
write(sample, to: "metadata/exif-full.jpg", type: .jpeg, properties: [
    kCGImagePropertyExifDictionary: [
        kCGImagePropertyExifDateTimeOriginal: "2024:06:01 12:30:45",
        kCGImagePropertyExifFNumber: 2.8,
        kCGImagePropertyExifExposureTime: 1.0 / 250,
    ],
    kCGImagePropertyExifAuxDictionary: [
        kCGImagePropertyExifAuxLensModel: "Test Lens 16-300mm",
        kCGImagePropertyExifAuxLensInfo: [16, 300, 3.5, 6.7],
    ],
    kCGImagePropertyTIFFDictionary: [
        kCGImagePropertyTIFFMake: "Photoship Test",
        kCGImagePropertyTIFFModel: "TestCam X1",
        kCGImagePropertyTIFFDateTime: "2024:06:01 12:31:00",
    ],
    kCGImagePropertyIPTCDictionary: [kCGImagePropertyIPTCCaptionAbstract: "Fixture caption"],
    kCGImagePropertyGPSDictionary: [
        kCGImagePropertyGPSLatitude: 64.1466, kCGImagePropertyGPSLatitudeRef: "N",
        kCGImagePropertyGPSLongitude: 21.9426, kCGImagePropertyGPSLongitudeRef: "W",
    ],
])
write(sample, to: "metadata/tiff-date-only.jpg", type: .jpeg, properties: [
    // ImageIO drops a TIFF dictionary containing only DateTime, so include Make too.
    kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFDateTime: "2023:02:03 04:05:06", kCGImagePropertyTIFFMake: "Photoship Test"],
])
write(sample, to: "metadata/no-date.png", type: .png)
// Taken in Tokyo late in the evening: local day differs from UTC and from most Macs' time zones.
write(sample, to: "metadata/offset-tokyo.jpg", type: .jpeg, properties: [
    kCGImagePropertyExifDictionary: [
        kCGImagePropertyExifDateTimeOriginal: "2024:06:01 23:30:00",
        kCGImagePropertyExifOffsetTimeOriginal: "+09:00",
    ],
])

// folder-sample: a.jpg (Jan 3), b.heic (Jan 1), c.png (no date), d.tiff (Jan 2), plus noise.
write(scene(width: 480, height: 320, warm: true), to: "folder-sample/a.jpg", type: .jpeg, properties: exif(date: "2024:01:03 10:00:00"))
write(scene(width: 480, height: 320, warm: false), to: "folder-sample/b.heic", type: .heic, properties: exif(date: "2024:01:01 10:00:00"))
write(skinTones(), to: "folder-sample/c.png", type: .png)
write(grayRamp(), to: "folder-sample/d.tiff", type: .tiff, properties: [
    kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFDateTime: "2024:01:02 10:00:00"],
])
write(sample, to: "folder-sample/.hidden.jpg", type: .jpeg)
write(sample, to: "folder-sample/subfolder/e.jpg", type: .jpeg)
try! "not a photo".write(to: root.appendingPathComponent("folder-sample/notes.txt"), atomically: true, encoding: .utf8)
try! "this is text, not a JPEG".write(to: root.appendingPathComponent("folder-sample/broken.jpg"), atomically: true, encoding: .utf8)
print("wrote folder-sample/notes.txt, folder-sample/broken.jpg")
print("done")
