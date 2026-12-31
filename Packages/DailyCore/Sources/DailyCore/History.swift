import Foundation

public struct DaySummary: Equatable, Sendable, Identifiable {
    public var day: Day
    public var done: Int
    public var total: Int
    public var id: Day { day }
    public var fraction: Double { total == 0 ? 0 : Double(done) / Double(total) }

    public init(day: Day, done: Int, total: Int) {
        self.day = day
        self.done = done
        self.total = total
    }
}

public struct TaskConsistency: Equatable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var done: Int
    public var total: Int
    public var fraction: Double { total == 0 ? 0 : Double(done) / Double(total) }
}

/// Statistics derived from frozen records plus today's live agenda. Skipped tasks never count.
public struct History: Sendable {
    public let records: [TaskRecord]
    public let days: [Day: DaySummary]
    public let today: Day

    public init(past: [TaskRecord], agenda: [Item], today: Day) {
        let live = agenda.map { TaskRecord(task: $0.task, day: today, status: $0.status, updatedAt: $0.changedAt ?? .distantPast) }
        records = (past.filter { $0.day < today } + live).filter { $0.status != .skipped }
        self.today = today
        days = Dictionary(grouping: records, by: \.day).mapValues { group in
            DaySummary(day: group[0].day, done: group.filter { $0.status == .done }.count, total: group.count)
        }
    }

    public func records(on day: Day) -> [TaskRecord] {
        records.filter { $0.day == day }.sorted { ($0.minute ?? 1440, $0.title) < ($1.minute ?? 1440, $1.title) }
    }

    /// Average of daily percentages per week, oldest first; nil where nothing was scheduled.
    /// `firstWeekday` is 1 = Sunday … 7 = Saturday.
    public func weeklyAverages(count: Int, firstWeekday: Int) -> [(start: Day, average: Double?)] {
        let thisWeek = today - (today.weekday - firstWeekday + 7) % 7
        return (0..<count).reversed().map { back in
            let start = thisWeek - back * 7
            let values = (0..<7).compactMap { days[start + $0]?.fraction }
            return (start, values.isEmpty ? nil : values.reduce(0, +) / Double(values.count))
        }
    }

    /// Per-task completion over the last `window` finished days, steadiest first.
    public func consistency(window: Int) -> [TaskConsistency] {
        let recent = records.filter { $0.day < today && $0.day >= today - window }
        return Dictionary(grouping: recent, by: \.taskID).map { id, group in
            TaskConsistency(id: id, title: group.max { $0.day < $1.day }!.title,
                            done: group.filter { $0.status == .done }.count, total: group.count)
        }
        .sorted { ($1.fraction, $0.title, $0.id.uuidString) < ($0.fraction, $1.title, $1.id.uuidString) }
    }

    /// Consecutive scheduled days at or above `goal` percent. Days with nothing scheduled are
    /// neutral, and an unfinished today does not break the run.
    public func streak(goal: Int) -> Int {
        var count = 0
        for summary in days.values.sorted(by: { $0.day > $1.day }) {
            if summary.done * 100 >= summary.total * goal { count += 1 } else if summary.day != today { break }
        }
        return count
    }
}
