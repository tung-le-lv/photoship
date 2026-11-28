import Foundation
import ImageIO

/// Header-only photo properties (data-model.md Photo fields).
public struct PhotoMetadata: Sendable, Equatable {
    public var captureDate: Date?
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var orientation: UInt32
    public var cameraModel: String?
    public var colorSpaceName: String?
    /// UTC offset in seconds from EXIF OffsetTimeOriginal / OffsetTime (data-model.md Photo.captureUTCOffset).
    public var captureUTCOffset: Int? = nil
}

/// Reads photo metadata without decoding pixels (research R4).
public enum PhotoMetadataReader {
    /// Returns nil when the file's header can't be read (data-model.md Photo.loadState = unreadable).
    /// JPEGs use the fast header reader; everything else (and any JPEG it can't handle) uses ImageIO.
    public static func read(_ url: URL) -> PhotoMetadata? {
        let ext = url.pathExtension.lowercased()
        if ext == "jpg" || ext == "jpeg" || ext == "jpe", let fast = JPEGHeaderReader.read(url) {
            return fast
        }
        return readWithImageIO(url)
    }

    static func readWithImageIO(_ url: URL) -> PhotoMetadata? {
        guard let props = try? ImageLoader.properties(url: url),
              let rawWidth = props[kCGImagePropertyPixelWidth] as? Int,
              let rawHeight = props[kCGImagePropertyPixelHeight] as? Int, rawWidth > 0, rawHeight > 0 else {
            return nil
        }
        let orientation = (props[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value ?? 1
        let swapped = (5...8).contains(orientation)
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        var captureDate: Date?
        var offset: String?
        if let original = exif?[kCGImagePropertyExifDateTimeOriginal] as? String {
            offset = exif?[kCGImagePropertyExifOffsetTimeOriginal] as? String
            captureDate = parseExifDate(original, offset: offset)
        }
        if captureDate == nil, let tiffDate = tiff?[kCGImagePropertyTIFFDateTime] as? String {
            offset = exif?[kCGImagePropertyExifOffsetTime] as? String
            captureDate = parseExifDate(tiffDate, offset: offset)
        }
        let model = (tiff?[kCGImagePropertyTIFFModel] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return PhotoMetadata(
            captureDate: captureDate,
            pixelWidth: swapped ? rawHeight : rawWidth,
            pixelHeight: swapped ? rawWidth : rawHeight,
            orientation: orientation,
            cameraModel: model?.isEmpty == false ? model : nil,
            colorSpaceName: props[kCGImagePropertyProfileName] as? String,
            captureUTCOffset: captureDate == nil ? nil : offset.flatMap(utcOffsetSeconds)
        )
    }

    /// Builds a Photo from a scanned file by reading its header.
    public static func makePhoto(_ file: ScannedFile, in folder: URL) -> Photo {
        var photo = Photo(fileID: file.fileID, fileName: file.name, format: file.format,
                          fileSize: file.fileSize, modifiedAt: file.modifiedAt)
        if let meta = read(folder.appendingPathComponent(file.name)) {
            photo.captureDate = meta.captureDate
            photo.captureUTCOffset = meta.captureUTCOffset
            photo.pixelWidth = meta.pixelWidth
            photo.pixelHeight = meta.pixelHeight
            photo.orientation = meta.orientation
            photo.cameraModel = meta.cameraModel
            photo.colorSpaceName = meta.colorSpaceName
            photo.loadState = .ready
        } else {
            photo.loadState = .unreadable
        }
        return photo
    }

    /// Reads many files in parallel. ImageIO's header parsing contends internally beyond about four
    /// threads, so the width is capped there.
    public static func makePhotos(_ files: [ScannedFile], in folder: URL) async -> [Photo] {
        guard !files.isEmpty else { return [] }
        let width = max(1, min(4, ProcessInfo.processInfo.activeProcessorCount))
        return await withTaskGroup(of: [Photo].self) { group in
            let chunk = (files.count + width - 1) / width
            for start in stride(from: 0, to: files.count, by: chunk) {
                let slice = Array(files[start..<min(start + chunk, files.count)])
                group.addTask { slice.map { makePhoto($0, in: folder) } }
            }
            var all: [Photo] = []
            all.reserveCapacity(files.count)
            for await part in group { all.append(contentsOf: part) }
            return all
        }
    }

    /// Parses "yyyy:MM:dd HH:mm:ss" in the given "+HH:MM" offset, or the local time zone.
    static func parseExifDate(_ text: String, offset: String?) -> Date? {
        let parts = text.split(whereSeparator: { $0 == ":" || $0 == " " || $0 == "-" || $0 == "T" }).compactMap { Int($0) }
        guard parts.count >= 6, parts[0] > 1800 else { return nil }
        var components = DateComponents(year: parts[0], month: parts[1], day: parts[2],
                                        hour: parts[3], minute: parts[4], second: parts[5])
        components.timeZone = offset.flatMap(timeZone(fromOffset:)) ?? TimeZone.current
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = components.timeZone!
        return calendar.date(from: components)
    }

    /// "+09:00" → 32400; nil for anything else.
    static func utcOffsetSeconds(_ offset: String) -> Int? {
        timeZone(fromOffset: offset)?.secondsFromGMT()
    }

    static func timeZone(fromOffset offset: String) -> TimeZone? {
        let trimmed = offset.trimmingCharacters(in: .whitespaces)
        guard let sign = trimmed.first, sign == "+" || sign == "-" else { return nil }
        let digits = trimmed.dropFirst().split(separator: ":").compactMap { Int($0) }
        guard digits.count == 2 else { return nil }
        let seconds = (digits[0] * 3600 + digits[1] * 60) * (sign == "-" ? -1 : 1)
        return TimeZone(secondsFromGMT: seconds)
    }
}
