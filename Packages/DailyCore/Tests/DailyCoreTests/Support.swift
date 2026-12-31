import Foundation
import XCTest
@testable import DailyCore

let newYork = TimeZone(identifier: "America/New_York")!
let losAngeles = TimeZone(identifier: "America/Los_Angeles")!

func at(_ day: Day, _ h: Int, _ m: Int = 0, _ zone: TimeZone = newYork) -> Date {
    DayClock(timeZone: zone).instant(day, minute: h * 60 + m)
}

func makeTask(_ name: String = "Task", _ minute: Int? = nil, routine: UUID = UUID(), start: Day = Day(2026, 1, 1),
              rule: Rule = .everyDay, order: Int = 0) -> RoutineTask {
    RoutineTask(routineID: routine, name: name, minute: minute, schedule: Schedule(rule: rule, start: start), order: order)
}

/// A store in its own temporary folder, seeded with one routine.
final class Fixture {
    let folder: URL
    let store: Store
    let routine = Routine(name: "Routine")
    let day = Day(2026, 6, 1) // a Monday

    init(tasks: [RoutineTask] = [], settings: Preferences? = nil) throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store = Store(url: folder.appendingPathComponent("daily.sqlite"))
        let now = at(day, 8)
        try store.save(routine, with: tasks.map { var t = $0; t.routineID = routine.id; return t }, now: now, timeZone: newYork)
        if let settings { try store.save(settings, now: now, timeZone: newYork) }
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    func load(_ date: Date) throws -> AppState { try store.load(now: date, timeZone: newYork) }
    @discardableResult
    func set(_ status: Status, _ task: RoutineTask, _ day: Day, _ date: Date) throws -> Bool {
        try store.setStatus(status, taskID: task.id, day: day, now: date, timeZone: newYork)
    }
}
