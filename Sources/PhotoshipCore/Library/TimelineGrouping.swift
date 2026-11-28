import Foundation

/// A group of photos sharing a local capture day, week, month or year
/// (specs/003 data-model.md DateSection).
public struct DateSection: Sendable, Identifiable, Equatable {
    public enum Kind: Sendable, Equatable { case day, week, month, year, all }

    /// "day:YYYY-MM-DD", "week:YYYY-MM-DD" (the week's first day), "month:YYYY-MM", "year:YYYY"
    /// or "all" (data-model.md DateSection.id).
    public let id: String
    public let kind: Kind
    /// Year, month and day (the first day for a week; no day for a month; year only for a year);
    /// nil for `.all` (data-model.md DateSection.date).
    public let date: DateComponents?
    /// Heading text; empty for `.all` (data-model.md DateSection.title).
    public let title: String
    /// Photos in the folder's sort order (data-model.md DateSection.photoIDs).
    public var photoIDs: [PhotoID]
}

/// Groups sorted photos into timeline sections (research R3). Pure and deterministic.
public enum TimelineGrouping {
    /// - Parameters:
    ///   - photos: photos already in the folder's sort order.
    ///   - fallbackTimeZone: used for photos without a capture offset (normally the Mac's).
    ///   - now: decides whether a day title needs its year.
    public static func sections(photos: [Photo], sortOrder: PhotoSortOrder, zoom: ZoomLevel,
                                fallbackTimeZone: TimeZone = .current, now: Date = Date(),
                                locale: Locale = .current) -> [DateSection] {
        guard !photos.isEmpty else { return [] }
        if sortOrder == .fileName {
            return [DateSection(id: "all", kind: .all, date: nil, title: "", photoIDs: photos.map(\.fileName))]
        }
        let grouping = zoom.grouping
        // One calendar for photos without an offset (the Mac's zone, DST-aware) and one per
        // distinct capture offset; creating them per photo is the costly part.
        var fallbackCalendar = Calendar(identifier: .gregorian)
        fallbackCalendar.timeZone = fallbackTimeZone
        var offsetCalendars: [Int: Calendar] = [:]
        func calendar(for photo: Photo) -> Calendar {
            guard photo.captureDate != nil, let offset = photo.captureUTCOffset else { return fallbackCalendar }
            if let cached = offsetCalendars[offset] { return cached }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: offset) ?? fallbackTimeZone
            offsetCalendars[offset] = calendar
            return calendar
        }
        let units: Set<Calendar.Component> = switch grouping {
        case .day, .week: [.year, .month, .day]
        case .month: [.year, .month]
        case .year: [.year]
        }
        // Weeks are found from the local day, so they need no time zone; the locale decides
        // which day starts the week. Cached per day: few distinct days, many photos.
        var weekCalendar = Calendar(identifier: .gregorian)
        weekCalendar.timeZone = TimeZone(secondsFromGMT: 0)!
        weekCalendar.locale = locale
        var weekStarts: [Int: Int] = [:]
        func weekStart(ofDay key: Int) -> Int {
            if let cached = weekStarts[key] { return cached }
            let day = DateComponents(year: key / 10_000, month: key / 100 % 100, day: key % 100, hour: 12)
            var start = key
            if let date = weekCalendar.date(from: day), let week = weekCalendar.dateInterval(of: .weekOfYear, for: date) {
                let c = weekCalendar.dateComponents([.year, .month, .day], from: week.start)
                start = (c.year ?? 0) * 10_000 + (c.month ?? 0) * 100 + (c.day ?? 0)
            }
            weekStarts[key] = start
            return start
        }
        // Integer keys (yyyymmdd, the week's first day, yyyymm00 or yyyy0000) keep the per-photo
        // work cheap; string IDs are built per section.
        var order: [Int] = []
        var members: [Int: [PhotoID]] = [:]
        for photo in photos {
            let c = calendar(for: photo).dateComponents(units, from: photo.sortDate)
            var key = (c.year ?? 0) * 10_000 + (c.month ?? 0) * 100 + (c.day ?? 0)
            if grouping == .week { key = weekStart(ofDay: key) }
            if members[key] == nil {
                order.append(key)
                members[key] = []
            }
            members[key]!.append(photo.fileName)
        }
        let descending = sortOrder == .captureDateDescending
        order.sort { descending ? $0 > $1 : $0 < $1 }
        let currentYear = Calendar(identifier: .gregorian).component(.year, from: now)
        let titles = TitleFormatter(locale: locale)
        return order.map { key in
            let year = key / 10_000, month = key / 100 % 100, day = key % 100
            let (id, kind, date): (String, DateSection.Kind, DateComponents) = switch grouping {
            case .day: ("day:\(year)-\(pad(month))-\(pad(day))", .day, DateComponents(year: year, month: month, day: day))
            case .week: ("week:\(year)-\(pad(month))-\(pad(day))", .week, DateComponents(year: year, month: month, day: day))
            case .month: ("month:\(year)-\(pad(month))", .month, DateComponents(year: year, month: month))
            case .year: ("year:\(year)", .year, DateComponents(year: year))
            }
            return DateSection(id: id, kind: kind, date: date,
                               title: titles.title(for: date, kind: kind, currentYear: currentYear),
                               photoIDs: members[key]!)
        }
    }

    private static func pad(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }

    /// Formats headings with formatters made once per grouping (making a DateFormatter from a
    /// template costs ~0.2 ms; 400 sections would blow the layout budget).
    struct TitleFormatter {
        let day: DateFormatter
        let dayWithYear: DateFormatter
        let month: DateFormatter
        let week: DateIntervalFormatter
        let weekWithYear: DateIntervalFormatter
        var calendar = Calendar(identifier: .gregorian)

        init(locale: Locale) {
            let utc = TimeZone(secondsFromGMT: 0)!
            func make(_ template: String) -> DateFormatter {
                let formatter = DateFormatter()
                formatter.locale = locale
                formatter.timeZone = utc
                formatter.setLocalizedDateFormatFromTemplate(template)
                return formatter
            }
            func makeInterval(_ template: String) -> DateIntervalFormatter {
                let formatter = DateIntervalFormatter()
                formatter.locale = locale
                formatter.timeZone = utc
                formatter.dateTemplate = template
                return formatter
            }
            day = make("EEEdMMM")
            dayWithYear = make("EEEdMMMyyyy")
            month = make("MMMMyyyy")
            week = makeInterval("dMMM")
            weekWithYear = makeInterval("dMMMyyyy")
            calendar.timeZone = utc
        }

        func title(for components: DateComponents, kind: DateSection.Kind, currentYear: Int) -> String {
            switch kind {
            case .all: return ""
            case .year: return components.year.map(String.init) ?? ""
            default: break
            }
            var noon = components
            noon.day = components.day ?? 1
            noon.hour = 12
            guard let date = calendar.date(from: noon) else { return "" }
            switch kind {
            case .month:
                return month.string(from: date)
            case .week:
                // "2 – 8 Jun"; the year shows when the week isn't wholly in the current year.
                let end = calendar.date(byAdding: .day, value: 6, to: date) ?? date
                let inCurrentYear = components.year == currentYear && calendar.component(.year, from: end) == currentYear
                return (inCurrentYear ? week : weekWithYear).string(from: date, to: end)
            default:
                return (components.year == currentYear ? day : dayWithYear).string(from: date)
            }
        }
    }

    /// "Sat, 1 Jun" (current year), "Sat, 1 Jun 2023", or "June 2024", localized.
    public static func title(for components: DateComponents, month: Bool, currentYear: Int, locale: Locale) -> String {
        TitleFormatter(locale: locale).title(for: components, kind: month ? .month : .day, currentYear: currentYear)
    }

    /// A heading for any section kind, e.g. "2 – 8 Jun 2024" for a week or "2024" for a year.
    public static func title(for components: DateComponents, kind: DateSection.Kind, currentYear: Int, locale: Locale) -> String {
        TitleFormatter(locale: locale).title(for: components, kind: kind, currentYear: currentYear)
    }
}
