import Foundation

public struct PlannedReminder: Equatable, Sendable, Identifiable {
    public var id: String
    public var date: Date
    public var title: String
    public var minute: Int
}

public enum ReminderPlan {
    /// iOS keeps at most 64 pending notifications per app; the rest are discarded silently.
    public static let limit = 60

    /// The next reminders in time order, leaving out finished and skipped tasks.
    /// `isTruncated` means more were due than fit.
    public static func upcoming(_ state: AppState, now: Date, clock: DayClock,
                                limit: Int = limit) -> (reminders: [PlannedReminder], isTruncated: Bool) {
        guard state.settings.remindersEnabled else { return ([], false) }
        var found: [PlannedReminder] = []
        for step in 0..<60 {
            let day = state.today + step
            for item in state.agenda(on: day) where item.status == .open {
                guard let minute = item.task.minute, let lead = item.task.reminder else { continue }
                let date = clock.occurrence(day, minute: minute).addingTimeInterval(Double(-lead) * 60)
                guard date > now else { continue }
                found.append(PlannedReminder(id: id(item.id, day), date: date, title: item.task.name, minute: minute))
            }
            // A lead of up to a day can place the next day's reminder before this day's last one.
            if found.count > limit * 2 { break }
        }
        found.sort { ($0.date, $0.id) < ($1.date, $1.id) }
        return (Array(found.prefix(limit)), found.count > limit)
    }

    public static func id(_ taskID: UUID, _ day: Day) -> String { "task|\(taskID.uuidString)|\(day)" }
}
