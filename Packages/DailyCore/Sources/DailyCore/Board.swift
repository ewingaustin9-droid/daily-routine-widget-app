import Foundation

/// Everything the widget draws for one moment: which rows, which page, which highlight.
public struct Board: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case tasks, complete, empty }
    public enum Phase: Equatable, Sendable { case done, highlighted, overdue, waiting }

    public struct Row: Identifiable, Equatable, Sendable {
        public let item: Item
        public let phase: Phase
        public var id: UUID { item.id }
    }

    public var kind: Kind
    public var rows: [Row]
    public var done: Int
    public var total: Int
    /// Position relative to the page the mode opens on; negative is earlier.
    public var offset: Int
    public var page: Int
    public var pageCount: Int

    public var hasPrevious: Bool { page > 0 }
    public var hasNext: Bool { page < pageCount - 1 }
    public var fraction: Double { total == 0 ? 0 : Double(done) / Double(total) }
    /// Rounded down so 100 only ever means finished.
    public var percent: Int { total == 0 ? 0 : done * 100 / total }

    /// How long after its start a task without a duration counts as current rather than overdue.
    static let grace = 30

    public init(agenda: [Item], now: Date, clock: DayClock, mode: DisplayMode,
                showsCompleted: Bool, capacity: Int, offset requested: Int = 0) {
        let capacity = max(capacity, 1)
        let items = agenda.filter { $0.status != .skipped }
        let open = items.filter { !$0.isDone }
        let finished = items.filter(\.isDone)
        let phases = Self.phases(open, now: now, clock: clock)
        done = finished.count
        total = items.count

        var pages: [[Item]]
        let home: Int

        if items.isEmpty {
            (kind, pages, home) = (.empty, [[]], 0)
        } else if open.isEmpty {
            // The summary is the last page; finished tasks sit behind it for undo.
            pages = Self.pagesFromEnd(finished, capacity) + [[]]
            home = pages.count - 1
            kind = .complete
        } else {
            kind = .tasks
            switch mode {
            case .all:
                pages = Self.pages(items, capacity)
                home = 0
            case .chronological where showsCompleted:
                pages = Self.pages(items, capacity)
                home = pages.firstIndex { $0.contains { phases[$0.id] == .highlighted } } ?? 0
            case .chronological, .hideCompleted:
                let back = Self.pagesFromEnd(finished, capacity)
                pages = back + Self.pages(open, capacity)
                home = back.count
            case .focus:
                // Keep the latest completion on screen so a mis-tap is one tap to undo.
                let latest = showsCompleted && capacity > 3
                    ? finished.max { ($0.changedAt ?? .distantPast) < ($1.changedAt ?? .distantPast) } : nil
                let first = capacity - (latest == nil ? 0 : 1)
                let queue = Self.focusOrder(open, phases: phases, capacity: first)
                let back = Self.pagesFromEnd(finished.filter { $0.id != latest?.id }, capacity)
                let lead = (latest.map { [$0] } ?? []) + queue.prefix(first)
                pages = back + [lead] + Self.pages(Array(queue.dropFirst(first)), capacity)
                home = back.count
            }
        }

        page = min(max(home + requested, 0), pages.count - 1)
        offset = page - home
        pageCount = pages.count
        rows = pages[page].map { Row(item: $0, phase: $0.isDone ? .done : phases[$0.id] ?? .waiting) }
        if kind == .complete, page != home { kind = .tasks }
    }

    /// Exactly one unfinished task is highlighted: the one under way, else the next, else the
    /// latest overdue one once nothing is left ahead.
    static func phases(_ open: [Item], now: Date, clock: DayClock) -> [UUID: Phase] {
        var result: [UUID: Phase] = [:]
        var underway: (id: UUID, start: Date)?, next: (id: UUID, start: Date)?, late: (id: UUID, start: Date)?
        for item in open {
            guard let minute = item.task.minute else { result[item.id] = .waiting; continue }
            let start = clock.occurrence(item.day, minute: minute)
            let end = start.addingTimeInterval(Double(item.task.duration ?? grace) * 60)
            if now >= end {
                result[item.id] = .overdue
                if late == nil || start > late!.start { late = (item.id, start) }
            } else {
                result[item.id] = .waiting
                if start <= now {
                    if underway == nil || start > underway!.start { underway = (item.id, start) }
                } else if next == nil || start < next!.start {
                    next = (item.id, start)
                }
            }
        }
        if let pick = underway?.id ?? next?.id ?? open.first(where: { $0.task.minute == nil })?.id ?? late?.id {
            result[pick] = .highlighted
        }
        return result
    }

    /// Current and upcoming tasks fill the page; overdue ones get the remaining slots, and at
    /// least a third. The most important, then most recent, overdue tasks take those slots.
    static func focusOrder(_ open: [Item], phases: [UUID: Phase], capacity: Int) -> [Item] {
        let overdue = open.filter { phases[$0.id] == .overdue }
        let ahead = open.filter { phases[$0.id] != .overdue }
        let slots = max(capacity / 3, capacity - ahead.count)
        guard overdue.count > slots else { return overdue + ahead }
        let chosen = Set(overdue.enumerated()
            .sorted { ($0.element.task.priority.rawValue, $0.offset) > ($1.element.task.priority.rawValue, $1.offset) }
            .prefix(slots).map(\.element.id))
        return overdue.filter { chosen.contains($0.id) } + ahead + overdue.filter { !chosen.contains($0.id) }
    }

    static func pages(_ items: [Item], _ size: Int) -> [[Item]] {
        stride(from: 0, to: items.count, by: size).map { Array(items[$0..<min($0 + size, items.count)]) }
    }

    /// Fills pages from the end, so stepping back once shows a full page of the latest items.
    static func pagesFromEnd(_ items: [Item], _ size: Int) -> [[Item]] {
        pages(items.reversed(), size).map { $0.reversed() }.reversed()
    }

    /// Moments at which the drawing changes by itself: task starts, ends, and day resets.
    /// Covers `days` routine days so a late WidgetKit refresh still rolls over on time.
    public static func changes(in state: AppState, routineID: UUID?, after now: Date, clock: DayClock,
                               days: Int = 2, limit: Int = 80) -> [Date] {
        var dates: Set<Date> = []
        let today = clock.day(at: now)
        for step in 0..<days {
            let day = today + step
            dates.insert(clock.start(of: day))
            for item in state.agenda(for: routineID, on: day) {
                guard let minute = item.task.minute else { continue }
                let start = clock.occurrence(day, minute: minute)
                dates.insert(start)
                dates.insert(start.addingTimeInterval(Double(item.task.duration ?? grace) * 60))
            }
        }
        let resets = (1...days).map { clock.start(of: today + $0) }
        let upcoming = dates.filter { $0 > now && $0 < resets.last! }.sorted().prefix(limit)
        // Resets are never dropped, however crowded the day is.
        return Set(upcoming).union(resets).sorted()
    }
}

/// Remembered widget page. It expires so the widget always drifts back to "now".
public struct PageState: Codable, Equatable, Sendable {
    public static let lifetime: TimeInterval = 10 * 60
    public var offset: Int
    public var day: Day
    public var setAt: Date

    public init(offset: Int, day: Day, setAt: Date) {
        self.offset = offset
        self.day = day
        self.setAt = setAt
    }

    public var expiry: Date { setAt.addingTimeInterval(Self.lifetime) }

    public func offset(at date: Date, on day: Day) -> Int {
        day == self.day && date >= setAt.addingTimeInterval(-1) && date < expiry ? offset : 0
    }
}
