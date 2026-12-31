import DailyCore
import Observation
import SwiftUI
import UIKit

struct EditorTarget: Identifiable {
    var task: RoutineTask
    var isNew: Bool
    var id: UUID { task.id }
}

/// The app's view of the shared store. Nothing is cached beyond `state`, which is re-read after
/// every write and whenever the widget reports a change.
@MainActor @Observable
final class AppModel {
    private(set) var state = AppState(today: DayClock().day(at: .now))
    /// Goes up with each reload, for screens that query history themselves.
    private(set) var revision = 0
    private(set) var loadFailure: String?
    var failure: String?
    @ObservationIgnored private var reminders: Task<Void, Never>?

    var settings: Preferences { state.settings }

    init() {
        reload()
        let center = NotificationCenter.default
        for name in [UIApplication.significantTimeChangeNotification, .NSCalendarDayChanged, .NSSystemTimeZoneDidChange, .storeChanged] {
            _ = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.reload() }
            }
        }
        // Darwin notifications cross process boundaries; this one comes from the widget's intents.
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            NotificationCenter.default.post(name: .storeChanged, object: nil)
        }, SharedStore.changed as CFString, nil, .deliverImmediately)
    }

    func reload() {
        do {
            let fresh = try SharedStore.open().load()
            if fresh != state {
                state = fresh
                refreshReminders(fresh)
            }
            loadFailure = nil
        } catch {
            loadFailure = error.localizedDescription
        }
        revision += 1
    }

    /// One pass at a time, newest state last, so an older pass cannot bring back a finished task's reminder.
    private func refreshReminders(_ state: AppState) {
        let previous = reminders
        previous?.cancel()
        reminders = Task {
            await previous?.value
            await Reminders.reschedule(state)
        }
    }

    /// Runs one write. On failure the message is shown and the screen goes back to what is on disk.
    @discardableResult
    func perform(_ work: (Store) throws -> Void) -> Bool {
        var succeeded = false
        // Asks iOS for the moment needed to finish if the app is being suspended right now.
        let assertion = UIApplication.shared.beginBackgroundTask()
        do {
            try work(SharedStore.open())
            succeeded = true
            SharedStore.announceChange()
        } catch {
            failure = error.localizedDescription
        }
        reload()
        UIApplication.shared.endBackgroundTask(assertion)
        return succeeded
    }

    /// Called every minute while Today is visible, for custom reset times that no system event marks.
    func tick(_ date: Date) {
        if state.clock().day(at: date) != state.today { reload() }
    }

    func set(_ status: Status, _ item: Item) {
        perform {
            if try !$0.setStatus(status, taskID: item.id, day: item.day) {
                throw StoreError("A new day has started, so this list was out of date. It has been refreshed.")
            }
        }
    }

    func save(_ settings: Preferences) { perform { try $0.save(settings) } }

    func newTask(in routineID: UUID? = nil) -> EditorTarget? {
        let running = state.routines.first { $0.id == routineID } ?? state.routines.first { $0.runs(on: state.today) } ?? state.routines.first
        guard let routine = running else {
            failure = "Create a routine first."
            return nil
        }
        let order = (state.tasks.filter { $0.routineID == routine.id }.map(\.order).max() ?? -1) + 1
        return EditorTarget(task: RoutineTask(routineID: routine.id, name: "", schedule: Schedule(start: state.today), order: order), isNew: true)
    }

    func duplicate(_ task: RoutineTask) {
        var copy = task
        copy.id = UUID()
        copy.name += " copy"
        perform { try $0.save([copy]) }
    }

    func duplicate(_ routine: Routine) {
        var copy = routine
        copy.id = UUID()
        copy.name += " copy"
        copy.order = (state.routines.map(\.order).max() ?? 0) + 1
        // Starts switched off, so today's list does not suddenly hold everything twice.
        copy.isActive = false
        let tasks = state.tasks.filter { $0.routineID == routine.id && !$0.isArchived }.map { task in
            var task = task
            task.id = UUID()
            task.routineID = copy.id
            return task
        }
        perform { try $0.save(copy, with: tasks) }
    }
}

extension Notification.Name {
    static let storeChanged = Notification.Name("DailyStoreChanged")
}
