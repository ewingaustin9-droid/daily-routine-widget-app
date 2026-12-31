import Foundation
import XCTest
@testable import DailyCore

final class StoreTests: XCTestCase {
    let task = makeTask("Read", 420)

    func testCheckUncheckSurvivesReopen() throws {
        let f = try Fixture(tasks: [task])
        XCTAssertTrue(try f.set(.done, task, f.day, at(f.day, 9)))
        XCTAssertEqual(try Store(url: f.store.url).load(now: at(f.day, 9), timeZone: newYork).agenda().first?.status, .done)
        XCTAssertTrue(try f.set(.open, task, f.day, at(f.day, 10)))
        XCTAssertEqual(try f.load(at(f.day, 10)).agenda().first?.status, .open)
    }

    func testRepeatedTapsWriteOnce() throws {
        let f = try Fixture(tasks: [task])
        for minute in 0..<5 { try f.set(.done, task, f.day, at(f.day, 9, minute)) }
        let records = try f.store.records(from: f.day)
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records[0].updatedAt, at(f.day, 9, 0))
    }

    func testRolloverResetsAndKeepsHistory() throws {
        let other = makeTask("Walk", 480)
        let f = try Fixture(tasks: [task, other])
        try f.set(.done, task, f.day, at(f.day, 9))
        let next = try f.load(at(f.day + 1, 0, 1))
        XCTAssertEqual(next.today, f.day + 1)
        XCTAssertEqual(next.agenda().map(\.status), [.open, .open])
        for _ in 0..<3 { _ = try f.load(at(f.day + 1, 1)) } // repeated rollovers must not duplicate
        XCTAssertEqual(try f.store.records(from: f.day).map(\.status), [.done, .open])
    }

    func testStaleWidgetTapIsRefused() throws {
        let f = try Fixture(tasks: [task])
        XCTAssertFalse(try f.set(.done, task, f.day, at(f.day + 1, 0, 5)))
        XCTAssertFalse(try f.set(.done, task, f.day + 1, at(f.day, 23)))
        XCTAssertEqual(try f.load(at(f.day + 1, 1)).agenda().first?.status, .open)
        XCTAssertEqual(try f.store.records(from: f.day).filter { $0.status == .done }, [])
        XCTAssertFalse(try f.set(.done, makeTask("gone"), f.day + 1, at(f.day + 1, 1)))
    }

    func testCustomResetAppliesToRollover() throws {
        var settings = Preferences()
        settings.resetMinute = 240
        let f = try Fixture(tasks: [task], settings: settings)
        try f.set(.done, task, f.day, at(f.day, 23))
        XCTAssertEqual(try f.load(at(f.day + 1, 3, 59)).agenda().first?.status, .done)
        XCTAssertTrue(try f.set(.open, task, f.day, at(f.day + 1, 2)))
        XCTAssertEqual(try f.load(at(f.day + 1, 4)).today, f.day + 1)
    }

    func testEditsNeverRewriteHistory() throws {
        let f = try Fixture(tasks: [task])
        try f.set(.done, task, f.day, at(f.day, 9))
        // Four days later, without the app having run in between, the task is renamed and rescheduled.
        var edited = try f.load(at(f.day + 4, 9)).tasks[0]
        edited.name = "Read Tolstoy"
        edited.schedule.rule = .weekend
        try f.store.save([edited], now: at(f.day + 4, 9), timeZone: newYork)
        let past = try f.store.records(from: f.day)
        XCTAssertEqual(past.map(\.status), [.done, .open, .open, .open])
        XCTAssertEqual(Set(past.map(\.title)), ["Read"])
        XCTAssertEqual(try f.load(at(f.day + 4, 9)).agenda(), []) // Friday
    }

    func testDeleteAndArchiveKeepHistory() throws {
        let other = makeTask("Walk", 480)
        let f = try Fixture(tasks: [task, other])
        try f.set(.done, task, f.day, at(f.day, 9))
        _ = try f.load(at(f.day + 1, 9))
        try f.store.delete(taskID: task.id, now: at(f.day + 1, 9), timeZone: newYork)
        var archived = try f.load(at(f.day + 1, 9)).tasks[0]
        archived.isArchived = true
        try f.store.save([archived], now: at(f.day + 1, 9), timeZone: newYork)
        XCTAssertEqual(try f.load(at(f.day + 1, 9)).agenda(), [])
        try f.store.delete(routineID: f.routine.id, now: at(f.day + 1, 9), timeZone: newYork)
        XCTAssertEqual(try f.store.records(from: f.day).map(\.title), ["Read", "Walk"])
    }

    func testTravelWestReturnsToTheSameDay() throws {
        let f = try Fixture(tasks: [task])
        try f.set(.done, task, f.day, at(f.day, 9))
        let instant = at(f.day + 1, 1)
        XCTAssertEqual(try f.store.load(now: instant, timeZone: newYork).agenda().first?.status, .open)
        XCTAssertEqual(try f.store.load(now: instant, timeZone: losAngeles).agenda().first?.status, .done)
        XCTAssertTrue(try f.store.setStatus(.open, taskID: task.id, day: f.day, now: instant, timeZone: losAngeles))
        XCTAssertEqual(try f.store.records(from: f.day).count, 1)
    }

    /// Separate `Store` values open separate connections, as the app and widget processes do.
    func testSimultaneousWritersLoseNothing() throws {
        let tasks = (0..<60).map { makeTask("T\($0)", $0 * 10, order: $0) }
        let f = try Fixture(tasks: tasks)
        let url = f.store.url, day = f.day
        DispatchQueue.concurrentPerform(iterations: 60) { i in
            do {
                try Store(url: url).setStatus(.done, taskID: tasks[i].id, day: day, now: at(day, 9), timeZone: newYork)
                if i % 10 == 0 { try Store(url: url).save(Preferences(), now: at(day, 9), timeZone: newYork) }
                _ = try Store(url: url).load(now: at(day, 9), timeZone: newYork)
            } catch { XCTFail("\(error)") }
        }
        XCTAssertEqual(try f.load(at(day, 9)).agenda().filter(\.isDone).count, 60)
    }

    func testConcurrentFirstOpenAndRollover() throws {
        let f = try Fixture(tasks: [task])
        let fresh = f.folder.appendingPathComponent("fresh.sqlite"), url = f.store.url, day = f.day
        DispatchQueue.concurrentPerform(iterations: 16) { i in
            do {
                _ = try Store(url: fresh).load(now: at(day, 9), timeZone: newYork)
                _ = try Store(url: url).load(now: at(day + 3, 9), timeZone: newYork)
            } catch { XCTFail("\(error)") }
        }
        XCTAssertEqual(try f.store.records(from: day).count, 3)
    }

    func testFailuresAreReportedNotSwallowed() throws {
        let f = try Fixture(tasks: [task])
        try Data("this is not a database, just some damaged text".utf8).write(to: f.store.url)
        XCTAssertThrowsError(try f.load(at(f.day, 9)))
        XCTAssertThrowsError(try f.set(.done, task, f.day, at(f.day, 9)))
        let copy = try f.store.setAsideDamagedFile()
        XCTAssertTrue(FileManager.default.fileExists(atPath: copy.path))
        XCTAssertEqual(try f.load(at(f.day, 9)).tasks, [])
        XCTAssertThrowsError(try Store(url: URL(fileURLWithPath: "/nonexistent/x.sqlite")).load())
    }

    func testNewerSchemaIsRefused() throws {
        let f = try Fixture()
        try Connection(f.store.url).run("PRAGMA user_version = 99")
        XCTAssertThrowsError(try f.load(at(f.day, 9)))
    }

    func testReorder() throws {
        let tasks = ["a", "b", "c"].map { makeTask($0, 420) }
        let f = try Fixture(tasks: tasks)
        try f.store.reorder(tasks: [tasks[2].id, tasks[0].id, tasks[1].id], now: at(f.day, 9), timeZone: newYork)
        XCTAssertEqual(try f.load(at(f.day, 9)).agenda().map(\.task.name), ["c", "a", "b"])
    }

    func testBackupRoundTripAndRejection() throws {
        let f = try Fixture(tasks: [task])
        try f.set(.done, task, f.day, at(f.day, 9))
        let backup = try Backup(data: f.store.backup(now: at(f.day, 9), timeZone: newYork).encoded())
        let g = try Fixture(tasks: [makeTask("other")])
        try g.store.restore(backup, now: at(f.day, 10), timeZone: newYork)
        XCTAssertEqual(try g.load(at(f.day, 10)).agenda(), try f.load(at(f.day, 10)).agenda())

        XCTAssertThrowsError(try Backup(data: Data("{}".utf8)))
        var bad = backup
        bad.routines = []
        XCTAssertThrowsError(try g.store.restore(bad))
        bad = backup
        bad.tasks[0].minute = 5000
        XCTAssertThrowsError(try g.store.restore(bad))
        bad = backup
        bad.version = 2
        XCTAssertThrowsError(try g.store.restore(bad))
        XCTAssertEqual(try g.load(at(f.day, 10)).tasks.count, 1) // rejected restores changed nothing
    }

    func testSettingsTolerateMissingAndUnknownFields() throws {
        let json = #"{"title":"Mine","mode":"telepathy","futureField":1}"#
        let settings = try JSONDecoder().decode(Preferences.self, from: Data(json.utf8))
        XCTAssertEqual(settings.title, "Mine")
        XCTAssertEqual(settings.mode, .focus)
        var custom = Preferences()
        custom.density = .roomy
        custom.streakGoal = 50
        XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(custom)), custom)
    }
}

final class HistoryTests: XCTestCase {
    func testSummariesStreakAndConsistency() throws {
        let a = makeTask("A", 420), b = makeTask("B", 480)
        let f = try Fixture(tasks: [a, b])
        for step in 0..<4 { // day 1 only A; then both, both, skip B
            let day = f.day + step, now = at(day, 9)
            try f.set(.done, a, day, now)
            if step > 0 { try f.set(step == 3 ? .skipped : .done, b, day, now) }
        }
        let today = f.day + 4
        let state = try f.load(at(today, 9))
        let history = History(past: try f.store.records(from: f.day), agenda: state.agenda(), today: today)
        XCTAssertEqual((0..<5).map { history.days[f.day + $0]!.fraction }, [0.5, 1, 1, 1, 0])
        XCTAssertEqual(history.streak(goal: 80), 3) // unfinished today is neutral, day 1 ends it
        XCTAssertEqual(history.streak(goal: 50), 4)
        let consistency = history.consistency(window: 30)
        XCTAssertEqual(consistency.map(\.title), ["A", "B"])
        XCTAssertEqual(consistency.map(\.total), [4, 3])
        let weeks = history.weeklyAverages(count: 2, firstWeekday: 2)
        XCTAssertEqual(weeks.map(\.start), [f.day - 7, f.day])
        XCTAssertNil(weeks[0].average)
        XCTAssertEqual(weeks[1].average!, 0.7, accuracy: 0.0001)
    }
}
