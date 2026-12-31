import AppIntents
import DailyCore
import Foundation
import UserNotifications

/// Checks or unchecks one task on one day. It carries the wanted result, not "toggle", and the
/// day it was drawn for, so repeated or outdated taps cannot corrupt anything.
struct SetTaskDoneIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Task Completion"
    static let isDiscoverable = false

    @Parameter(title: "Task") var taskID: String
    @Parameter(title: "Day") var day: String
    @Parameter(title: "Done") var done: Bool

    init() {}

    init(item: Item) {
        taskID = item.id.uuidString
        day = item.day.description
        done = !item.isDone
    }

    func perform() async throws -> some IntentResult {
        guard let id = UUID(uuidString: taskID), let day = Day(day) else {
            throw StoreError("This task no longer exists.")
        }
        // On disk before returning. A failure throws, and the redraw below shows the true state.
        defer { SharedStore.announceChange() }
        let saved = try SharedStore.open().setStatus(done ? .done : .open, taskID: id, day: day)
        if saved, done {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [ReminderPlan.id(id, day)])
        }
        return .result()
    }
}

/// Moves the widget to an absolute page, so a double tap cannot skip one.
struct ShowPageIntent: AppIntent {
    static let title: LocalizedStringResource = "Show Routine Page"
    static let isDiscoverable = false

    @Parameter(title: "Widget") var scope: String
    @Parameter(title: "Page") var offset: Int
    @Parameter(title: "Day") var day: String

    init() {}

    init(scope: String, offset: Int, day: Day) {
        self.scope = scope
        self.offset = offset
        self.day = day.description
    }

    func perform() async throws -> some IntentResult {
        guard let day = Day(day) else { return .result() }
        defer { SharedStore.announceChange() }
        try SharedStore.open().setPage(PageState(offset: offset, day: day, setAt: .now), scope: scope)
        return .result()
    }
}
