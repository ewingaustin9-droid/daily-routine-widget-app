import Foundation
import XCTest
@testable import DailyCore

final class BoardTests: XCTestCase {
    let day = Day(2026, 6, 1)
    let clock = DayClock(timeZone: newYork)

    /// Tasks on the hour from 06:00, the first `done` completed in order.
    private func items(_ count: Int, done: Int = 0) -> [Item] {
        (0..<count).map { i in
            Item(task: makeTask("T\(i)", 360 + i * (count > 18 ? 15 : 60), order: i), day: day, status: i < done ? .done : .open,
                 changedAt: i < done ? at(day, 6, i) : nil, offset: 360 + i, routineOrder: 0)
        }
    }

    private func board(_ items: [Item], _ hour: Int, _ minute: Int = 0, mode: DisplayMode = .focus,
                       completed: Bool = true, rows: Int = 8, offset: Int = 0) -> Board {
        Board(agenda: items, now: at(day, hour, minute), clock: clock, mode: mode,
              showsCompleted: completed, capacity: rows, offset: offset)
    }

    private func names(_ board: Board) -> [String] { board.rows.map(\.item.task.name) }

    /// Whatever the mode, size and time, paging from end to end shows every task, once.
    func testEveryTaskIsReachableExactlyOnceInEveryMode() {
        for mode in DisplayMode.allCases {
            for completed in [true, false] {
                for (count, done) in [(1, 0), (1, 1), (9, 4), (17, 3), (17, 17), (55, 0), (55, 20), (55, 54), (120, 60)] {
                    for rows in [1, 3, 4, 8, 9] {
                        for hour in [5, 12, 23] {
                            let list = items(count, done: done)
                            let home = board(list, hour, mode: mode, completed: completed, rows: rows)
                            var seen: [String] = []
                            for page in 0..<home.pageCount {
                                let shown = board(list, hour, mode: mode, completed: completed, rows: rows, offset: page - home.page)
                                XCTAssertEqual(shown.page, page)
                                XCTAssertLessThanOrEqual(shown.rows.count, rows)
                                seen += names(shown)
                            }
                            XCTAssertEqual(seen.count, count, "\(mode) \(count)/\(done) rows \(rows)")
                            XCTAssertEqual(Set(seen).count, count)
                        }
                    }
                }
            }
        }
    }

    func testHighlightFollowsTheClock() {
        func highlighted(_ h: Int, _ m: Int = 0) -> String? {
            board(items(4), h, m, mode: .all).rows.first { $0.phase == .highlighted }?.item.task.name
        }
        XCTAssertEqual(highlighted(5), "T0")
        XCTAssertEqual(highlighted(7, 10), "T1") // under way
        XCTAssertEqual(highlighted(7, 40), "T2") // T1 is overdue, T2 is next
        XCTAssertEqual(highlighted(23), "T3")    // nothing ahead: latest overdue
    }

    func testFocusShowsCurrentTasksDespiteManyOverdue() {
        let shown = board(items(17), 16, 10)
        XCTAssertEqual(names(shown), ["T8", "T9", "T10", "T11", "T12", "T13", "T14", "T15"])
        XCTAssertEqual(shown.rows.first { $0.phase == .highlighted }?.item.task.name, "T10")
    }

    func testFocusPrefersImportantOverdueTasks() {
        var list = items(17)
        list[1].task.priority = .high
        list[9].task.priority = .low
        XCTAssertEqual(names(board(list, 16, 10)).prefix(2), ["T1", "T8"])
    }

    func testFocusAdvancesAndKeepsLatestCompletionForUndo() {
        let shown = board(items(17, done: 3), 9)
        XCTAssertEqual(names(shown), ["T2", "T3", "T4", "T5", "T6", "T7", "T8", "T9"])
        XCTAssertEqual(shown.rows[0].phase, .done)
        XCTAssertEqual(names(board(items(17, done: 3), 9, offset: -1)), ["T0", "T1"])
        XCTAssertFalse(board(items(17, done: 3), 9, completed: false).rows.contains { $0.phase == .done })
    }

    func testChronologicalOpensOnCurrentPageAndAllOpensAtTheTop() {
        XCTAssertEqual(names(board(items(17), 16, 5, mode: .chronological)).first, "T8")
        XCTAssertEqual(names(board(items(17), 16, 5, mode: .all)).first, "T0")
        XCTAssertEqual(names(board(items(9, done: 2), 8, mode: .hideCompleted)).first, "T2")
    }

    func testCompleteAndEmpty() {
        let complete = board(items(10, done: 10), 20)
        XCTAssertEqual(complete.kind, .complete)
        XCTAssertEqual([complete.done, complete.total, complete.percent], [10, 10, 100])
        XCTAssertFalse(complete.hasNext)
        let back = board(items(10, done: 10), 20, offset: -1)
        XCTAssertEqual(back.kind, .tasks)
        XCTAssertEqual(names(back).last, "T9")
        XCTAssertEqual(board([], 9).kind, .empty)
        XCTAssertEqual(board([], 9).percent, 0)
        XCTAssertEqual(board(items(300, done: 299), 9).percent, 99)
    }

    func testSkippedTasksAreNotCounted() {
        var list = items(3, done: 2)
        list[2].status = .skipped
        XCTAssertEqual(board(list, 9).kind, .complete)
        XCTAssertEqual(board(list, 9).total, 2)
    }

    func testOffsetsAreClamped() {
        XCTAssertEqual(board(items(9), 5, offset: 99).page, 1)
        XCTAssertEqual(board(items(9), 5, offset: -99).page, 0)
    }

    func testPageExpires() {
        let page = PageState(offset: 2, day: day, setAt: at(day, 9))
        XCTAssertEqual(page.offset(at: at(day, 9, 5), on: day), 2)
        XCTAssertEqual(page.offset(at: at(day, 9, 10), on: day), 0)
        XCTAssertEqual(page.offset(at: at(day, 9, 5), on: day + 1), 0)
    }

    func testTimelineAlwaysContainsResets() {
        var state = AppState(today: day)
        let routine = Routine(name: "R")
        state.routines = [routine]
        state.tasks = (0..<100).map { makeTask("T\($0)", $0 * 14, routine: routine.id, order: $0) }
        let dates = Board.changes(in: state, routineID: nil, after: at(day, 0, 1), clock: clock)
        XCTAssertLessThanOrEqual(dates.count, 82)
        XCTAssertEqual(dates, dates.sorted())
        XCTAssertTrue(dates.contains(at(day + 1, 0)) && dates.contains(at(day + 2, 0)))
        XCTAssertTrue(dates.allSatisfy { $0 > at(day, 0, 1) })
    }

    func testReminders() {
        var state = AppState(today: day)
        let routine = Routine(name: "R")
        state.routines = [routine]
        state.tasks = (0..<5).map { var t = makeTask("T\($0)", 600 + $0 * 60, routine: routine.id, order: $0); t.reminder = 10; return t }
        XCTAssertEqual(ReminderPlan.upcoming(state, now: at(day, 9), clock: clock).reminders, [])
        state.settings.remindersEnabled = true
        state.records[state.tasks[1].id] = TaskRecord(task: state.tasks[1], day: day, status: .done, updatedAt: at(day, 9))
        let plan = ReminderPlan.upcoming(state, now: at(day, 9, 55), clock: clock)
        XCTAssertEqual(plan.reminders.prefix(2).map(\.title), ["T2", "T3"]) // T0's moment passed, T1 is done
        XCTAssertEqual(plan.reminders[0].date, at(day, 11, 50))
        XCTAssertEqual(plan.reminders.count, 60)
        XCTAssertTrue(plan.isTruncated)
        XCTAssertEqual(Set(plan.reminders.map(\.id)).count, 60)
    }
}

final class ThemeTests: XCTestCase {
    func testThemesAreReadable() {
        XCTAssertEqual(Set(Theme.all.map(\.id)).count, 6)
        for theme in Theme.all {
            let p = theme.palette
            for hex in [p.background, p.surface, p.text, p.secondary, p.accent, p.divider, p.completed] { XCTAssertNotNil(Palette.rgb(hex)) }
            XCTAssertGreaterThanOrEqual(Palette.contrast(p.text, p.background), 7, theme.name)
            XCTAssertGreaterThanOrEqual(Palette.contrast(p.secondary, p.background), 4.5, theme.name)
            XCTAssertGreaterThanOrEqual(Palette.contrast(p.completed, p.background), 4.5, theme.name)
            XCTAssertGreaterThanOrEqual(Palette.contrast(p.accent, p.background), 4.5, theme.name)
        }
    }

    func testFormatting() {
        let us = Locale(identifier: "en_US")
        XCTAssertEqual(Format.time(425, .h24), "07:05")
        XCTAssertEqual([0, 425, 720, 1439].map { Format.time($0, .h12) }, ["12:00 AM", "7:05 AM", "12:00 PM", "11:59 PM"])
        XCTAssertEqual(Format.date(Day(2026, 6, 1), .dayMonth, locale: us), "1 Jun")
        XCTAssertEqual(Format.weekday(Day(2026, 6, 1), locale: us), "Monday")
        XCTAssertEqual(Format.rule(.weekdays([2, 4, 6]), locale: us), "Mon Wed Fri")
        XCTAssertEqual(Format.rule(.workdays), "Weekdays")
    }

    func testQuickEntry() {
        func parse(_ text: String) -> String { let r = QuickEntry.parse(text); return "\(r.minute.map(String.init) ?? "-")|\(r.name)" }
        XCTAssertEqual(parse("7:30 Lift weights"), "450|Lift weights")
        XCTAssertEqual(parse("7:30pm  Read"), "1170|Read")
        XCTAssertEqual(parse("12:05 AM Sleep"), "5|Sleep")
        XCTAssertEqual(parse("Read 10 pages"), "-|Read 10 pages")
        XCTAssertEqual(parse("25:00 Nope"), "-|25:00 Nope")
        XCTAssertEqual(parse("7:30"), "-|7:30")
    }

    func testStarter() {
        let starter = Starter.routine(today: Day(2026, 6, 1))
        XCTAssertEqual(starter.tasks.count, 17)
        XCTAssertTrue(starter.tasks.allSatisfy { $0.routineID == starter.routine.id })
    }
}
