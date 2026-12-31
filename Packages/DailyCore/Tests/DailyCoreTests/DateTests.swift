import Foundation
import XCTest
@testable import DailyCore

final class DateTests: XCTestCase {
    func testDayMatchesFoundationAcrossCenturies() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        for ordinal in stride(from: -30_000, through: 60_000, by: 37) {
            let day = Day(ordinal: ordinal)
            let c = calendar.dateComponents([.year, .month, .day, .weekday],
                                            from: Date(timeIntervalSince1970: Double(ordinal) * 86_400))
            XCTAssertEqual([day.ymd.year, day.ymd.month, day.ymd.day, day.weekday], [c.year, c.month, c.day, c.weekday])
            XCTAssertEqual(Day(day.description), day)
        }
    }

    func testDayRejectsInvalidText() {
        for text in ["", "2026-02-30", "2026-13-01", "2026-1", "x-1-1", "2025-02-29", "2026-01-01-01"] {
            XCTAssertNil(Day(text), text)
        }
        XCTAssertNotNil(Day("2028-02-29"))
    }

    func testMidnightAndCustomReset() {
        let day = Day(2026, 6, 10)
        let midnight = DayClock(timeZone: newYork), four = DayClock(resetMinute: 240, timeZone: newYork)
        XCTAssertEqual(midnight.day(at: at(day, 0) - 1), day - 1)
        XCTAssertEqual(midnight.day(at: at(day, 0)), day)
        XCTAssertEqual(four.day(at: at(day, 3, 59)), day - 1)
        XCTAssertEqual(four.day(at: at(day, 4)), day)
        // 01:00 belongs to the end of the routine day and falls on the next civil date.
        XCTAssertGreaterThan(four.offset(ofMinute: 60), four.offset(ofMinute: 23 * 60))
        XCTAssertEqual(four.occurrence(day, minute: 60), at(day + 1, 1))
    }

    /// Every minute of both transition weekends maps to a day that never goes backwards.
    func testDaylightSavingNeverRepeatsOrSkipsADay() {
        for (zone, center) in [(newYork, Day(2026, 3, 8)), (newYork, Day(2026, 11, 1)),
                               (TimeZone(identifier: "Europe/London")!, Day(2026, 10, 25)),
                               (TimeZone(identifier: "America/Havana")!, Day(2026, 11, 1)),
                               (TimeZone(identifier: "Africa/Cairo")!, Day(2026, 4, 24)),
                               (TimeZone(identifier: "Australia/Lord_Howe")!, Day(2026, 4, 5))] {
            for reset in [0, 60, 90, 150, 240] {
                let clock = DayClock(resetMinute: reset, timeZone: zone)
                var date = clock.start(of: center - 1), previous = center - 1, seen: Set<Day> = []
                let end = clock.start(of: center + 2)
                while date < end {
                    let day = clock.day(at: date)
                    XCTAssertGreaterThanOrEqual(day, previous, "\(zone) reset \(reset) at \(date)")
                    seen.insert(day)
                    previous = day
                    date += 60
                }
                XCTAssertEqual(seen, [center - 1, center, center + 1], "\(zone) reset \(reset)")
            }
        }
    }

    func testDaylightSavingKeepsWallClockTimes() {
        let clock = DayClock(timeZone: newYork)
        let spring = Day(2026, 3, 8)
        XCTAssertEqual(clock.start(of: spring + 1).timeIntervalSince(clock.start(of: spring)), 23 * 3600)
        let seven = clock.calendar.dateComponents([.hour, .minute], from: clock.occurrence(spring, minute: 420))
        XCTAssertEqual([seven.hour, seven.minute], [7, 0])
        // 02:30 does not exist that morning; it must still land on the same day.
        XCTAssertEqual(clock.day(at: clock.occurrence(spring, minute: 150)), spring)
    }

    func testTimezoneChange() {
        let instant = at(Day(2026, 6, 10), 1) // 01:00 in New York, 22:00 the day before in Los Angeles
        XCTAssertEqual(DayClock(timeZone: newYork).day(at: instant), Day(2026, 6, 10))
        XCTAssertEqual(DayClock(timeZone: losAngeles).day(at: instant), Day(2026, 6, 9))
    }
}

final class RecurrenceTests: XCTestCase {
    let monday = Day(2026, 6, 1)

    private func week(_ rule: Rule) -> [Int] {
        (0..<7).filter { Schedule(rule: rule, start: monday).occurs(on: monday + $0) }
    }

    func testWeeklyRules() {
        XCTAssertEqual(week(.everyDay), Array(0..<7))
        XCTAssertEqual(week(.workdays), [0, 1, 2, 3, 4])
        XCTAssertEqual(week(.weekend), [5, 6])
        XCTAssertEqual(week(.weekdays([2, 4, 6])), [0, 2, 4])
        XCTAssertEqual(week(.weekdays([])), [])
        XCTAssertEqual(week(.once), [0])
    }

    func testEveryNDaysAcrossMonthsAndDaylightSaving() {
        let schedule = Schedule(rule: .everyDays(3), start: Day(2026, 2, 27))
        let hits = (0..<20).map { schedule.start + $0 }.filter(schedule.occurs)
        XCTAssertEqual(hits.map(\.description), ["2026-02-27", "2026-03-02", "2026-03-05", "2026-03-08",
                                                 "2026-03-11", "2026-03-14", "2026-03-17"])
        XCTAssertTrue(Schedule(rule: .everyDays(0), start: monday).occurs(on: monday)) // no division by zero
    }

    func testStartAndEndAreInclusive() {
        let schedule = Schedule(start: monday, end: monday + 2)
        XCTAssertEqual((-1...3).map { schedule.occurs(on: monday + $0) }, [false, true, true, true, false])
    }

    func testPauseResumeAndArchive() {
        var task = makeTask(start: monday)
        task.isActive = false
        XCTAssertFalse(task.isDue(on: monday + 100))
        task.resumesOn = monday + 2
        XCTAssertEqual([1, 2].map { task.isDue(on: monday + $0) }, [false, true])
        task.isArchived = true
        XCTAssertFalse(task.isDue(on: monday + 2))
    }

    func testRoutineDays() {
        var state = AppState(today: monday)
        let work = Routine(name: "Work", days: Set(2...6)), weekend = Routine(name: "Weekend", days: [1, 7], order: 1)
        state.routines = [work, weekend]
        state.tasks = [makeTask("a", 60, routine: work.id), makeTask("b", 60, routine: weekend.id)]
        XCTAssertEqual(state.agenda(on: monday).map(\.task.name), ["a"])
        XCTAssertEqual(state.agenda(on: monday + 5).map(\.task.name), ["b"])
        XCTAssertEqual(state.agenda(for: weekend.id, on: monday), [])
        XCTAssertEqual(state.title(), "Work")
    }
}

final class SortingTests: XCTestCase {
    func testChronologicalWithTiesAndUntimed() {
        var state = AppState(today: Day(2026, 6, 1))
        let routine = Routine(name: "R")
        state.routines = [routine]
        state.tasks = [makeTask("any", nil, routine: routine.id, order: 0), makeTask("late", 1380, routine: routine.id, order: 1),
                       makeTask("tie2", 420, routine: routine.id, order: 3), makeTask("tie1", 420, routine: routine.id, order: 2),
                       makeTask("night", 60, routine: routine.id, order: 4)]
        XCTAssertEqual(state.agenda().map(\.task.name), ["night", "tie1", "tie2", "late", "any"])
        state.settings.resetMinute = 240
        XCTAssertEqual(state.agenda().map(\.task.name), ["tie1", "tie2", "late", "night", "any"])
        state.routines[0].manualOrder = true
        XCTAssertEqual(state.agenda().map(\.task.name), ["any", "late", "tie1", "tie2", "night"])
        XCTAssertEqual(state.agenda(), state.agenda())
    }
}
