import Foundation

/// A calendar day with no time and no time zone, such as a release date. Always Gregorian.
/// Codable as its `"yyyy-MM-dd"` string.
struct ReleaseDay: Hashable, Comparable, Codable, Sendable {
    let year: Int
    let month: Int
    let day: Int

    /// Nil unless the day exists in the Gregorian calendar (years 1 to 9999).
    init?(year: Int, month: Int, day: Int) {
        guard (1...9999).contains(year), (1...12).contains(month),
              (1...Self.daysIn(month: month, year: year)).contains(day) else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    /// Parses exactly `"yyyy-MM-dd"`.
    init?(iso: String) {
        let chars = Array(iso)
        guard chars.count == 10, chars[4] == "-", chars[7] == "-" else { return nil }
        func number(_ range: Range<Int>) -> Int? {
            let digits = chars[range]
            guard digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
            return Int(String(digits))
        }
        guard let year = number(0..<4), let month = number(5..<7), let day = number(8..<10) else { return nil }
        self.init(year: year, month: month, day: day)
    }

    var iso: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// The day `now` falls on in the calendar's time zone.
    static func today(now: Date = .now, calendar: Calendar = .current) -> ReleaseDay {
        // The user's calendar may not be Gregorian; only its time zone counts.
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let parts = gregorian.dateComponents([.year, .month, .day], from: now)
        // A Gregorian calendar always gives a valid day.
        return ReleaseDay(year: parts.year ?? 1, month: parts.month ?? 1, day: parts.day ?? 1)
            ?? ReleaseDay(year: 1, month: 1, day: 1)!
    }

    /// Whole calendar days from `other` to this day: positive when this day is later.
    func days(from other: ReleaseDay) -> Int {
        dayNumber - other.dayNumber
    }

    /// `"18 Dec 2027"`.
    var displayText: String {
        "\(day) \(Self.monthNames[month - 1]) \(year)"
    }

    /// `"today"`, `"in 1 day"`, `"in N days"`, or `""` once the day has passed.
    func countdown(from today: ReleaseDay) -> String {
        let days = days(from: today)
        switch days {
        case ..<0: return ""
        case 0: return "today"
        case 1: return "in 1 day"
        default: return "in \(days) days"
        }
    }

    static func < (lhs: ReleaseDay, rhs: ReleaseDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let day = ReleaseDay(iso: text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a yyyy-MM-dd day: \(text)")
        }
        self = day
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(iso)
    }

    private static let monthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                                     "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    private static func daysIn(month: Int, year: Int) -> Int {
        switch month {
        case 2: (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    /// Days since 1970-01-01 (the "days from civil" algorithm), for day arithmetic without a calendar.
    private var dayNumber: Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }
}

/// Today for the app. Views use it; logic takes a `ReleaseDay` parameter instead.
enum AppDay {
    /// The local day. In DEBUG, `-uiTestingToday yyyy-MM-dd` sets it instead.
    static func today() -> ReleaseDay {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "-uiTestingToday"), index + 1 < args.count,
           let day = ReleaseDay(iso: args[index + 1]) {
            return day
        }
        #endif
        return ReleaseDay.today()
    }
}
