import Foundation

public enum Format {
    public static func uses24Hour(_ style: TimeStyle, locale: Locale = .current) -> Bool {
        switch style {
        case .h24: true
        case .h12: false
        case .system: !(DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale) ?? "HH").contains("a")
        }
    }

    /// `07:05` or `7:05 AM`.
    public static func time(_ minute: Int, _ style: TimeStyle, locale: Locale = .current) -> String {
        let (h, m) = (minute / 60, minute % 60)
        if uses24Hour(style, locale: locale) { return String(format: "%02d:%02d", h, m) }
        return String(format: "%d:%02d %@", h % 12 == 0 ? 12 : h % 12, m, h < 12 ? "AM" : "PM")
    }

    public static func date(_ day: Day, _ style: DateStyle, locale: Locale = .current) -> String {
        switch style {
        case .dayMonth: text(day, "d MMM", locale)
        case .monthDay: text(day, "MMM d", locale)
        case .numeric: text(day, "dd.MM.yy", locale)
        case .iso: day.description
        }
    }

    public static func weekday(_ day: Day, locale: Locale = .current) -> String { text(day, "EEEE", locale) }
    public static func month(_ day: Day, locale: Locale = .current) -> String { text(day, "LLLL yyyy", locale) }

    private static func text(_ day: Day, _ format: String, _ locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.locale = locale
        formatter.dateFormat = format
        return formatter.string(from: Date(timeIntervalSince1970: Double(day.ordinal) * 86_400 + 43_200))
    }

    /// `Every day`, `Weekdays`, `Mon Wed Fri`, `Every 3 days`, `Once`.
    public static func rule(_ rule: Rule, locale: Locale = .current) -> String {
        switch rule {
        case .weekdays(let days): weekdays(days, locale: locale)
        case .everyDays(let n): n == 1 ? "Every day" : "Every \(n) days"
        case .once: "Once"
        }
    }

    public static func weekdays(_ days: Set<Int>, locale: Locale = .current) -> String {
        if days.count == 7 { return "Every day" }
        if days == Set(2...6) { return "Weekdays" }
        if days == [1, 7] { return "Weekends" }
        if days.isEmpty { return "Never" }
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        let names = calendar.shortWeekdaySymbols
        return ([2, 3, 4, 5, 6, 7, 1].filter(days.contains)).map { names[$0 - 1] }.joined(separator: " ")
    }
}
