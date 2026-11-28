import Foundation

/// Fast header reader for JPEG files (Constitution III, scan-cold budget).
///
/// ImageIO's property parsing costs about 1 ms per file and doesn't scale past a few threads, which
/// alone blows the 1 s first-screen budget for a 1,000-photo folder. This reader parses only what
/// the grid needs (dimensions, EXIF orientation, capture date and offset, camera model, ICC profile
/// name) from the first bytes of the file. It returns nil for anything unexpected, and the caller
/// then falls back to ImageIO, so results always match ImageIO or come from it.
enum JPEGHeaderReader {
    /// Enough for EXIF (max 64 KB per APP1), an ICC header chunk and the frame header in
    /// practically every camera and phone JPEG.
    static let prefixLength = 196_608

    static func read(_ url: URL) -> PhotoMetadata? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: prefixLength) else { return nil }
        return parse(data)
    }

    static func parse(_ data: Data) -> PhotoMetadata? {
        let bytes = [UInt8](data)
        guard bytes.count > 4, bytes[0] == 0xFF, bytes[1] == 0xD8 else { return nil }
        var exif: ExifFields?
        var profileName: String?
        var hasICC = false
        var i = 2
        while i + 4 <= bytes.count {
            guard bytes[i] == 0xFF else { return nil }
            var marker = bytes[i + 1]
            // Skip fill bytes.
            while marker == 0xFF, i + 2 < bytes.count {
                i += 1
                marker = bytes[i + 1]
            }
            if marker == 0xD8 || (0xD0...0xD7).contains(marker) || marker == 0x01 {
                i += 2
                continue
            }
            if marker == 0xD9 || marker == 0xDA { return nil } // No frame header before scan data.
            let length = Int(bytes[i + 2]) << 8 | Int(bytes[i + 3])
            guard length >= 2 else { return nil }
            let start = i + 4, end = i + 2 + length
            switch marker {
            case 0xE1 where exif == nil:
                if end <= bytes.count, hasPrefix(bytes, start, "Exif\0\0") {
                    exif = parseTIFF(bytes, start + 6, end)
                }
            case 0xE2:
                if hasPrefix(bytes, start, "ICC_PROFILE\0") {
                    hasICC = true
                    // Chunk 1 holds the header and tag table; the name is usually there too.
                    if profileName == nil, end <= bytes.count, start + 13 < end, bytes[start + 12] == 1 {
                        profileName = iccDescription(bytes, start + 14, end)
                    }
                }
            case 0xC0...0xCF where marker != 0xC4 && marker != 0xC8 && marker != 0xCC:
                guard start + 5 <= bytes.count else { return nil }
                let height = Int(bytes[start + 1]) << 8 | Int(bytes[start + 2])
                let width = Int(bytes[start + 3]) << 8 | Int(bytes[start + 4])
                guard width > 0, height > 0 else { return nil }
                // A profile we couldn't name: let ImageIO decide to stay identical to it.
                if hasICC, profileName == nil { return nil }
                // Without an ICC profile ImageIO reports sRGB when EXIF ColorSpace is 1 (sRGB).
                if !hasICC {
                    guard exif?.colorSpace == 1 else { return nil }
                    profileName = "sRGB IEC61966-2.1"
                }
                let orientation = exif?.orientation ?? 1
                guard (1...8).contains(orientation) else { return nil }
                let swapped = (5...8).contains(orientation)
                var captureDate: Date?
                var offset: String?
                if let original = exif?.dateTimeOriginal {
                    offset = exif?.offsetTimeOriginal
                    captureDate = PhotoMetadataReader.parseExifDate(original, offset: offset)
                }
                if captureDate == nil, let dateTime = exif?.dateTime {
                    offset = exif?.offsetTime
                    captureDate = PhotoMetadataReader.parseExifDate(dateTime, offset: offset)
                }
                let model = exif?.model?.trimmingCharacters(in: .whitespacesAndNewlines)
                return PhotoMetadata(captureDate: captureDate,
                                     pixelWidth: swapped ? height : width,
                                     pixelHeight: swapped ? width : height,
                                     orientation: orientation,
                                     cameraModel: model?.isEmpty == false ? model : nil,
                                     colorSpaceName: profileName,
                                     captureUTCOffset: captureDate == nil ? nil : offset.flatMap(PhotoMetadataReader.utcOffsetSeconds))
            default:
                break
            }
            i = end
        }
        return nil
    }

    // MARK: EXIF / TIFF

    struct ExifFields {
        var orientation: UInt32?
        var model: String?
        var dateTime: String?
        var dateTimeOriginal: String?
        var offsetTime: String?
        var offsetTimeOriginal: String?
        var colorSpace: Int?
    }

    private static func parseTIFF(_ b: [UInt8], _ base: Int, _ end: Int) -> ExifFields? {
        guard base + 8 <= end else { return nil }
        let little: Bool
        if b[base] == 0x49, b[base + 1] == 0x49 { little = true }
        else if b[base] == 0x4D, b[base + 1] == 0x4D { little = false }
        else { return nil }
        func u16(_ o: Int) -> Int? {
            guard o >= base, o + 2 <= end else { return nil }
            return little ? Int(b[o]) | Int(b[o + 1]) << 8 : Int(b[o]) << 8 | Int(b[o + 1])
        }
        func u32(_ o: Int) -> Int? {
            guard o >= base, o + 4 <= end else { return nil }
            let v = little
                ? Int(b[o]) | Int(b[o + 1]) << 8 | Int(b[o + 2]) << 16 | Int(b[o + 3]) << 24
                : Int(b[o]) << 24 | Int(b[o + 1]) << 16 | Int(b[o + 2]) << 8 | Int(b[o + 3])
            return v
        }
        func ascii(_ entry: Int) -> String? {
            guard let count = u32(entry + 4), count > 0, count < 4096 else { return nil }
            let offset = count <= 4 ? entry + 8 : (u32(entry + 8).map { base + $0 } ?? -1)
            guard offset >= base, offset + count <= end else { return nil }
            let raw = b[offset..<(offset + count)].prefix { $0 != 0 }
            return String(bytes: raw, encoding: .utf8) ?? String(bytes: raw, encoding: .isoLatin1)
        }
        guard u16(base + 2) == 42, let ifd0Offset = u32(base + 4) else { return nil }
        var fields = ExifFields()
        var exifIFD: Int?
        func walk(_ ifd: Int, _ visit: (Int, Int) -> Void) -> Bool {
            guard let count = u16(ifd), count < 1000 else { return false }
            for n in 0..<count {
                let entry = ifd + 2 + n * 12
                guard let tag = u16(entry) else { return false }
                visit(tag, entry)
            }
            return true
        }
        let ok0 = walk(base + ifd0Offset) { tag, entry in
            switch tag {
            case 0x0112: fields.orientation = u16(entry + 8).map(UInt32.init)
            case 0x0110: fields.model = ascii(entry)
            case 0x0132: fields.dateTime = ascii(entry)
            case 0x8769: exifIFD = u32(entry + 8)
            default: break
            }
        }
        guard ok0 else { return nil }
        if let exifIFD {
            guard walk(base + exifIFD, { tag, entry in
                switch tag {
                case 0x9003: fields.dateTimeOriginal = ascii(entry)
                case 0x9010: fields.offsetTime = ascii(entry)
                case 0x9011: fields.offsetTimeOriginal = ascii(entry)
                case 0xA001: fields.colorSpace = u16(entry + 8)
                default: break
                }
            }) else { return nil }
        }
        return fields
    }

    // MARK: ICC

    /// The profile's 'desc' tag (v2 'desc' or v4 'mluc'), if it's in this chunk.
    private static func iccDescription(_ b: [UInt8], _ base: Int, _ end: Int) -> String? {
        func u32(_ o: Int) -> Int? {
            guard o >= base, o + 4 <= end else { return nil }
            return Int(b[o]) << 24 | Int(b[o + 1]) << 16 | Int(b[o + 2]) << 8 | Int(b[o + 3])
        }
        guard let count = u32(base + 128), count < 200 else { return nil }
        for n in 0..<count {
            let entry = base + 132 + n * 12
            guard let sig = u32(entry), let offset = u32(entry + 4), let size = u32(entry + 8) else { return nil }
            guard sig == 0x6465_7363 else { continue } // 'desc'
            let tag = base + offset
            guard tag + 12 <= end, tag + size <= end, let type = u32(tag) else { return nil }
            if type == 0x6465_7363, let length = u32(tag + 8), length > 0, tag + 12 + length <= end { // 'desc' (v2)
                let raw = b[(tag + 12)..<(tag + 12 + length)].prefix { $0 != 0 }
                return String(bytes: raw, encoding: .ascii)
            }
            if type == 0x6D6C_7563, let records = u32(tag + 8), records > 0, let recordSize = u32(tag + 12) { // 'mluc' (v4)
                _ = recordSize
                let record = tag + 16
                guard let length = u32(record + 4), let stringOffset = u32(record + 8),
                      tag + stringOffset + length <= end else { return nil }
                let raw = Array(b[(tag + stringOffset)..<(tag + stringOffset + length)])
                return String(bytes: raw, encoding: .utf16BigEndian)?.trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
            }
            return nil
        }
        return nil
    }

    private static func hasPrefix(_ b: [UInt8], _ offset: Int, _ text: String) -> Bool {
        let expected = Array(text.utf8)
        guard offset + expected.count <= b.count else { return false }
        return Array(b[offset..<(offset + expected.count)]) == expected
    }
}
