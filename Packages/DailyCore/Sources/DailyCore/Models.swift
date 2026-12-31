import Foundation

// MARK: - Definitions

public enum Rule: Codable, Hashable, Sendable {
    case weekdays(Set<Int>)      // 1 = Sunday … 7 = Saturday
    case everyDays(Int)          // counted from the schedule's start date
    case once                    // on the schedule's start date only

    public static let everyDay = Rule.weekdays(Set(1...7))
    public static let workdays = Rule.weekdays(Set(2...6))
    public static let weekend = Rule.weekdays([1, 7])
}

public struct Schedule: Codable, Hashable, Sendable {
    public var rule: Rule
    public var start: Day
    public var end: Day?

    public init(rule: Rule = .everyDay, start: Day, end: Day? = nil) {
        self.rule = rule
        self.start = start
        self.end = end
    }

    public func occurs(on day: Day) -> Bool {
        guard day >= start, end.map({ day <= $0 }) ?? true else { return false }
        switch rule {
        case .weekdays(let days): return days.contains(day.weekday)
        case .everyDays(let n): return (day.ordinal - start.ordinal) % max(n, 1) == 0
        case .once: return day == start
        }
    }
}

public enum Priority: Int, Codable, CaseIterable, Sendable { case low, normal, high }

public struct RoutineTask: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var routineID: UUID
    public var name: String
    /// Minutes after midnight; nil means any time during the day.
    public var minute: Int?
    public var duration: Int?
    public var notes = ""
    public var category = ""
    public var symbol: String?
    /// `RRGGBB`; nil follows the theme.
    public var accent: String?
    public var schedule: Schedule
    /// Minutes before the scheduled time; nil means no reminder.
    public var reminder: Int?
    public var priority = Priority.normal
    /// Manual position; also decides the order of tasks that share a time.
    public var order = 0
    public var isActive = true
    /// When paused, the day the task resumes by itself.
    public var resumesOn: Day?
    public var isArchived = false

    public init(routineID: UUID, name: String, minute: Int? = nil, category: String = "", symbol: String? = nil,
                schedule: Schedule, order: Int = 0) {
        self.routineID = routineID
        self.name = name
        self.minute = minute
        self.category = category
        self.symbol = symbol
        self.schedule = schedule
        self.order = order
    }

    public func isPaused(on day: Day) -> Bool { !isActive && (resumesOn.map { day < $0 } ?? true) }

    public func isDue(on day: Day) -> Bool {
        !isArchived && !isPaused(on: day) && schedule.occurs(on: day)
    }
}

public struct Routine: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var name: String
    /// Weekdays on which the whole routine runs.
    public var days: Set<Int> = Set(1...7)
    public var isActive = true
    /// true: use the drag order everywhere. false: sort by time, drag order breaks ties.
    public var manualOrder = false
    public var order = 0

    public init(name: String, days: Set<Int> = Set(1...7), order: Int = 0) {
        self.name = name
        self.days = days
        self.order = order
    }

    public func runs(on day: Day) -> Bool { isActive && days.contains(day.weekday) }
}

// MARK: - History

public enum Status: Int, Codable, Sendable { case open = 0, done = 1, skipped = 2 }

/// One task on one day. Carries its own title and time so it outlives edits and deletion.
public struct TaskRecord: Codable, Identifiable, Hashable, Sendable {
    public var taskID: UUID
    public var routineID: UUID
    public var day: Day
    public var title: String
    public var minute: Int?
    public var status: Status
    public var updatedAt: Date

    /// Stable occurrence identifier.
    public var id: String { "\(taskID.uuidString)|\(day)" }

    public init(task: RoutineTask, day: Day, status: Status, updatedAt: Date) {
        taskID = task.id
        routineID = task.routineID
        self.day = day
        title = task.name
        minute = task.minute
        self.status = status
        self.updatedAt = updatedAt
    }

    init(taskID: UUID, routineID: UUID, day: Day, title: String, minute: Int?, status: Status, updatedAt: Date) {
        self.taskID = taskID
        self.routineID = routineID
        self.day = day
        self.title = title
        self.minute = minute
        self.status = status
        self.updatedAt = updatedAt
    }
}

// MARK: - Preferences

public enum DisplayMode: String, Codable, CaseIterable, Sendable { case chronological, focus, hideCompleted, all }
public enum TimeStyle: String, Codable, CaseIterable, Sendable { case system, h24, h12 }
public enum DateStyle: String, Codable, CaseIterable, Sendable { case dayMonth, monthDay, numeric, iso }
public enum FontStyle: String, Codable, CaseIterable, Sendable { case grotesk, mono, condensed }
public enum TextSize: String, Codable, CaseIterable, Sendable {
    case small, medium, large, extraLarge
    public var points: Double { switch self { case .small: 13; case .medium: 14; case .large: 16; case .extraLarge: 18 } }
}
public enum Density: String, Codable, CaseIterable, Sendable {
    case compact, standard, roomy
    public var minimumRow: Double { switch self { case .compact: 26; case .standard: 30; case .roomy: 38 } }
}
public enum CheckboxStyle: String, Codable, CaseIterable, Sendable { case check, solid, cross }
public enum ProgressStyle: String, Codable, CaseIterable, Sendable { case segments, dots, line }

public struct Preferences: Codable, Equatable, Sendable {
    /// Empty: use the routine's own name.
    public var title = ""
    public var themeID = Theme.graphite.id
    /// When on, `lightThemeID` replaces `themeID` in light appearance.
    public var followsSystem = false
    public var lightThemeID = Theme.bone.id
    public var customPalette = Theme.graphite.palette
    public var timeStyle = TimeStyle.h24
    public var dateStyle = DateStyle.dayMonth
    public var font = FontStyle.grotesk
    public var textSize = TextSize.medium
    public var density = Density.compact
    public var checkbox = CheckboxStyle.check
    public var progress = ProgressStyle.segments
    public var mode = DisplayMode.focus
    public var showsTimes = true
    public var showsCategories = true
    public var showsCompleted = true
    public var resetMinute = 0
    public var remindersEnabled = false
    public var showsStreak = true
    /// Percentage of a day's tasks that keeps a streak alive.
    public var streakGoal = 80

    public init() {}

    /// A missing or unrecognised preference falls back to its default, so settings saved by
    /// any other version of the app always load.
    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ field: inout T) {
            if let value = try? box.decode(T.self, forKey: key) { field = value }
        }
        read(.title, &title)
        read(.themeID, &themeID)
        read(.followsSystem, &followsSystem)
        read(.lightThemeID, &lightThemeID)
        read(.customPalette, &customPalette)
        read(.timeStyle, &timeStyle)
        read(.dateStyle, &dateStyle)
        read(.font, &font)
        read(.textSize, &textSize)
        read(.density, &density)
        read(.checkbox, &checkbox)
        read(.progress, &progress)
        read(.mode, &mode)
        read(.showsTimes, &showsTimes)
        read(.showsCategories, &showsCategories)
        read(.showsCompleted, &showsCompleted)
        read(.resetMinute, &resetMinute)
        read(.remindersEnabled, &remindersEnabled)
        read(.showsStreak, &showsStreak)
        read(.streakGoal, &streakGoal)
    }

    /// Switches to the custom theme with these colours.
    public mutating func use(_ palette: Palette) {
        customPalette = palette
        themeID = Theme.customID
        followsSystem = false
    }

    public func palette(dark: Bool) -> Palette {
        let id = followsSystem && !dark ? lightThemeID : themeID
        return id == Theme.customID ? customPalette : (Theme.all.first { $0.id == id } ?? .graphite).palette
    }
}

// MARK: - Whole state

public struct AppState: Equatable, Sendable {
    public var settings = Preferences()
    public var routines: [Routine] = []
    public var tasks: [RoutineTask] = []
    /// Records for `today` only; history is queried separately.
    public var records: [UUID: TaskRecord] = [:]
    public var today: Day
    public var isOnboarded = false

    public init(today: Day) { self.today = today }

    public func clock(_ timeZone: TimeZone = .current) -> DayClock {
        DayClock(resetMinute: settings.resetMinute, timeZone: timeZone)
    }

    public func isDue(_ task: RoutineTask, on day: Day) -> Bool {
        task.isDue(on: day) && (routines.first { $0.id == task.routineID }?.runs(on: day) ?? false)
    }

    /// The day's tasks in display order. `routineID` nil combines every routine running that day.
    /// `day` is explicit so future widget entries never inherit today's completions.
    public func agenda(for routineID: UUID? = nil, on day: Day? = nil) -> [Item] {
        let day = day ?? today
        let clock = DayClock(resetMinute: settings.resetMinute)
        let running = Dictionary(uniqueKeysWithValues: routines.filter { $0.runs(on: day) }.map { ($0.id, $0) })
        let due = tasks.filter {
            $0.isDue(on: day) && running[$0.routineID] != nil && (routineID == nil || $0.routineID == routineID)
        }
        let involved = Set(due.map(\.routineID))
        let manual = involved.count == 1 && running[involved.first!]!.manualOrder
        return due
            .map { task in
                let record = day == today ? records[task.id] : nil
                return Item(task: task, day: day, status: record?.status ?? .open, changedAt: record?.updatedAt,
                            offset: task.minute.map(clock.offset(ofMinute:)), routineOrder: running[task.routineID]!.order)
            }
            .sorted { manual ? $0.manualKey < $1.manualKey : $0.timeKey < $1.timeKey }
    }

    /// Every unarchived task of a routine, due today or not, in its display order.
    public func tasks(in routine: Routine) -> [RoutineTask] {
        let clock = DayClock(resetMinute: settings.resetMinute)
        return tasks.filter { $0.routineID == routine.id && !$0.isArchived }.sorted {
            let (a, b) = ($0, $1)
            let times = [a, b].map { routine.manualOrder ? 0 : $0.minute.map(clock.offset(ofMinute:)) ?? 1440 }
            return (times[0], a.order, a.id.uuidString) < (times[1], b.order, b.id.uuidString)
        }
    }

    /// Title for the widget header and Today screen.
    public func title(for routineID: UUID? = nil, on day: Day? = nil) -> String {
        if let routineID, let routine = routines.first(where: { $0.id == routineID }) { return routine.name }
        if !settings.title.isEmpty { return settings.title }
        let running = routines.filter { $0.runs(on: day ?? today) }
        return running.count == 1 ? running[0].name : "Daily routine"
    }
}

/// A task as it appears on one particular day.
public struct Item: Identifiable, Equatable, Sendable {
    public var task: RoutineTask
    public var day: Day
    public var status: Status
    public var changedAt: Date?
    public var offset: Int?
    var routineOrder: Int

    public var id: UUID { task.id }
    public var isDone: Bool { status == .done }

    // The UUID makes ordering total, so rows never swap between refreshes.
    var timeKey: SortKey { SortKey(parts: [offset ?? 1440, routineOrder, task.order], id: id.uuidString) }
    var manualKey: SortKey { SortKey(parts: [routineOrder, task.order], id: id.uuidString) }
}

struct SortKey: Comparable {
    let parts: [Int]
    let id: String
    static func < (a: SortKey, b: SortKey) -> Bool {
        a.parts == b.parts ? a.id < b.id : a.parts.lexicographicallyPrecedes(b.parts)
    }
}
