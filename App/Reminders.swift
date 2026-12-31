import DailyCore
import Foundation
import UserNotifications

enum Reminders {
    /// Asks once; afterwards reports the user's standing answer.
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Replaces every pending reminder with the next ones that are still needed.
    static func reschedule(_ state: AppState) async {
        guard !Task.isCancelled else { return }
        let center = UNUserNotificationCenter.current()
        let clock = state.clock()
        let plan = ReminderPlan.upcoming(state, now: .now, clock: clock)
        center.removeAllPendingNotificationRequests()
        for reminder in plan.reminders {
            guard !Task.isCancelled else { return } // a newer pass follows and starts clean
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = Format.time(reminder.minute, state.settings.timeStyle)
            content.sound = .default
            await add(reminder.id, content, at: reminder.date, clock, center)
        }
        if plan.isTruncated, let last = plan.reminders.last {
            let content = UNMutableNotificationContent()
            content.title = "Reminders are paused"
            content.body = "Open DAILY to schedule the next ones."
            await add("horizon", content, at: last.date.addingTimeInterval(60), clock, center)
        }
    }

    private static func add(_ id: String, _ content: UNNotificationContent, at date: Date, _ clock: DayClock,
                            _ center: UNUserNotificationCenter) async {
        // Clock components without a timezone, so a 07:00 reminder stays at 07:00 while travelling.
        let parts = clock.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}
