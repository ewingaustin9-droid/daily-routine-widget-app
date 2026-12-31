import DailyCore
import Foundation

extension AppState {
    /// Example data for the widget gallery, Xcode previews and an empty customisation preview. Never saved.
    static func sample(done: Int = 3, count: Int = 17, now: Date) -> AppState {
        let today = DayClock().day(at: now)
        let starter = Starter.routine(today: today)
        var state = AppState(today: today)
        state.isOnboarded = true
        state.routines = [starter.routine]
        state.tasks = (0..<count).map { index in
            if index < starter.tasks.count { return starter.tasks[index] }
            return RoutineTask(routineID: starter.routine.id, name: "Task \(index + 1)", minute: index * 23 % 1440,
                               schedule: Schedule(start: today), order: index)
        }
        for (index, item) in state.agenda().prefix(done).enumerated() {
            state.records[item.id] = TaskRecord(task: item.task, day: today, status: .done,
                                                updatedAt: now.addingTimeInterval(Double(index - done) * 60))
        }
        return state
    }
}
