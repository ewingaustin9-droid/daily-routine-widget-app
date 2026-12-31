import Foundation

/// A civil calendar date with no time or timezone. Arithmetic is plain integer
/// maths, so daylight saving and travel can never shift it.
public struct Day: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    /// Days since 1970-01-01.
    public let ordinal: Int

    public init(ordinal: Int) { self.ordinal = ordinal }

    public init(_ year: Int, _ month: Int, _ day: Int) {
        // Howard Hinnant's days_from_civil.
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month > 2 ? month - 3 : month + 9) + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        ordinal = era * 146_097 + doe - 719_468
    }

    /// Parses `YYYY-MM-DD`; nil for anything that is not a real date.
    public init?(_ string: String) {
        let parts = string.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        guard parts.count == 3, let y = parts[0], let m = parts[1], let d = parts[2],
              (1...9999).contains(y), (1...12).contains(m), (1...31).contains(d) else { return nil }
        self.init(y, m, d)
        guard ymd == (y, m, d) else { return nil }
    }

    public var ymd: (year: Int, month: Int, day: Int) {
        let z = ordinal + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let month = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (month <= 2 ? 1 : 0), month, doy - (153 * mp + 2) / 5 + 1)
    }

    /// 1 = Sunday … 7 = Saturday, matching `Calendar`.
    public var weekday: Int { ((ordinal + 4) % 7 + 7) % 7 + 1 }

    public var description: String {
        let c = ymd
        return String(format: "%04d-%02d-%02d", c.year, c.month, c.day)
    }

    public static func < (a: Day, b: Day) -> Bool { a.ordinal < b.ordinal }
    public static func + (a: Day, n: Int) -> Day { Day(ordinal: a.ordinal + n) }
    public static func - (a: Day, n: Int) -> Day { Day(ordinal: a.ordinal - n) }

    public init(from decoder: Decoder) throws {
        let box = try decoder.singleValueContainer()
        let text = try box.decode(String.self)
        guard let day = Day(text) else {
            throw DecodingError.dataCorruptedError(in: box, debugDescription: "Invalid date \(text)")
        }
        self = day
    }

    public func encode(to encoder: Encoder) throws {
        var box = encoder.singleValueContainer()
        try box.encode(description)
    }
}

/// Converts between instants and routine days for one timezone and reset time.
public struct DayClock: Sendable, Equatable {
    /// Minutes after midnight at which a new routine day begins.
    public let resetMinute: Int
    public let calendar: Calendar

    public init(resetMinute: Int = 0, timeZone: TimeZone = .current) {
        self.resetMinute = min(max(resetMinute, 0), 12 * 60 - 1)
        // Always Gregorian: stored dates must not depend on the user's display calendar.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        self.calendar = calendar
    }

    /// Wall-clock `minute` on civil `day`. A time skipped by daylight saving resolves
    /// to the first valid instant after it; a repeated time resolves to its first pass.
    public func instant(_ day: Day, minute: Int) -> Date {
        let c = day.ymd
        let parts = DateComponents(year: c.year, month: c.month, day: c.day, hour: minute / 60, minute: minute % 60)
        guard let date = calendar.date(from: parts) else {
            return Date(timeIntervalSince1970: Double(day.ordinal) * 86_400 + Double(minute) * 60)
        }
        return date
    }

    public func start(of day: Day) -> Date { instant(day, minute: resetMinute) }

    /// The routine day containing `date`. Compares instants rather than clock
    /// readings, so the repeated hour in autumn cannot flip back to yesterday.
    public func day(at date: Date) -> Day {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        let civil = Day(c.year ?? 1970, c.month ?? 1, c.day ?? 1)
        return date >= start(of: civil) ? civil : civil - 1
    }

    /// Position of a clock time inside the routine day. With a 04:00 reset,
    /// 01:00 sorts after 23:00.
    public func offset(ofMinute minute: Int) -> Int { (minute - resetMinute + 1440) % 1440 }

    /// When a task scheduled at `minute` happens during routine day `day`.
    public func occurrence(_ day: Day, minute: Int) -> Date {
        instant(minute < resetMinute ? day + 1 : day, minute: minute)
    }
}
