import Foundation

/// SQLite storage shared by the app and the widget extension. Every call is one transaction
/// that is on disk when it returns, and every failure is thrown to the caller.
///
/// Before anything can change, days that have ended are "frozen": each task that was due gets
/// a permanent record. Later edits to schedules therefore cannot rewrite history.
public struct Store: Sendable {
    static let schema = 1
    /// Longest gap that is filled in with missed tasks after the store was left untouched.
    static let maximumBackfill = 400

    public let url: URL

    public init(url: URL) { self.url = url }

    // MARK: Reading

    public func load(now: Date = .now, timeZone: TimeZone = .current) throws -> AppState {
        let db = try open()
        let (state, frozen) = try db.transaction(write: false) { try read(db, now, timeZone) }
        guard frozen < state.today - 1 else { return state }
        try db.transaction(write: true) { try freeze(db, now, timeZone) }
        return state
    }

    /// Every stored record from `first` onward, oldest first.
    public func records(from first: Day) throws -> [TaskRecord] {
        try records(open(), where: "day >= ?", [.text(first.description)])
    }

    // MARK: Completion

    /// Sets, rather than flips, one task's status, so repeated taps are harmless.
    /// Returns false without writing when `day` is no longer the current routine day
    /// or the task is no longer due: that is a tap on an outdated widget.
    @discardableResult
    public func setStatus(_ status: Status, taskID: UUID, day: Day,
                          now: Date = .now, timeZone: TimeZone = .current) throws -> Bool {
        try write(now, timeZone) { db, state in
            guard day == state.today, let task = state.tasks.first(where: { $0.id == taskID }),
                  state.isDue(task, on: day) else { return false }
            try insert(TaskRecord(task: task, day: day, status: status, updatedAt: now), db, onConflict: """
                DO UPDATE SET status = excluded.status, updated_at = excluded.updated_at,
                title = excluded.title, minute = excluded.minute WHERE status != excluded.status
                """)
            return true
        }
    }

    // MARK: Definitions

    public func save(_ settings: Preferences, now: Date = .now, timeZone: TimeZone = .current) throws {
        try write(now, timeZone) { db, _ in try setMeta("settings", encode(settings), db) }
    }

    public func save(_ routine: Routine, now: Date = .now, timeZone: TimeZone = .current) throws {
        try write(now, timeZone) { db, _ in try put(routine, db) }
    }

    public func save(_ tasks: [RoutineTask], now: Date = .now, timeZone: TimeZone = .current) throws {
        try write(now, timeZone) { db, _ in for task in tasks { try put(task, db) } }
    }

    public func save(_ routine: Routine, with tasks: [RoutineTask],
                     now: Date = .now, timeZone: TimeZone = .current) throws {
        try write(now, timeZone) { db, _ in
            try put(routine, db)
            for task in tasks { try put(task, db) }
        }
    }

    /// Stores new positions only, leaving every other field as it is on disk.
    public func reorder(tasks ids: [UUID], now: Date = .now, timeZone: TimeZone = .current) throws {
        try write(now, timeZone) { db, state in
            for (order, id) in ids.enumerated() {
                guard var task = state.tasks.first(where: { $0.id == id }) else { continue }
                task.order = order
                try put(task, db)
            }
        }
    }

    public func reorder(routines ids: [UUID], now: Date = .now, timeZone: TimeZone = .current) throws {
        try write(now, timeZone) { db, state in
            for (order, id) in ids.enumerated() {
                guard var routine = state.routines.first(where: { $0.id == id }) else { continue }
                routine.order = order
                try put(routine, db)
            }
        }
    }

    /// Removes the definition; its history stays.
    public func delete(taskID: UUID, now: Date = .now, timeZone: TimeZone = .current) throws {
        try write(now, timeZone) { db, _ in try db.run("DELETE FROM tasks WHERE id = ?", [.text(taskID.uuidString)]) }
    }

    public func delete(routineID: UUID, now: Date = .now, timeZone: TimeZone = .current) throws {
        try write(now, timeZone) { db, _ in
            try db.run("DELETE FROM tasks WHERE routine_id = ?", [.text(routineID.uuidString)])
            try db.run("DELETE FROM routines WHERE id = ?", [.text(routineID.uuidString)])
        }
    }

    public func finishOnboarding(now: Date = .now, timeZone: TimeZone = .current) throws {
        try write(now, timeZone) { db, _ in try setMeta("onboarded", "1", db) }
    }

    // MARK: Widget page

    public func setPage(_ page: PageState, scope: String) throws {
        let db = try open()
        try db.transaction(write: true) { try setMeta("page:" + scope, encode(page), db) }
    }

    public func page(scope: String) throws -> PageState? {
        try meta("page:" + scope, open()).flatMap { try? decode(PageState.self, $0) }
    }

    // MARK: Backup

    public func backup(now: Date = .now, timeZone: TimeZone = .current) throws -> Backup {
        let db = try open()
        return try db.transaction(write: false) {
            let state = try read(db, now, timeZone).state
            return Backup(exportedAt: now, settings: state.settings, routines: state.routines,
                          tasks: state.tasks, records: try records(db, where: "1", []))
        }
    }

    /// Replaces everything, or changes nothing if any part of the backup is invalid.
    public func restore(_ backup: Backup, now: Date = .now, timeZone: TimeZone = .current) throws {
        try backup.validate()
        let db = try open()
        try db.transaction(write: true) {
            for table in ["records", "tasks", "routines", "meta"] { try db.run("DELETE FROM \(table)") }
            try setMeta("settings", encode(backup.settings), db)
            try setMeta("onboarded", "1", db)
            for routine in backup.routines { try put(routine, db) }
            for task in backup.tasks { try put(task, db) }
            for record in backup.records { try insert(record, db, onConflict: "DO NOTHING") }
            // Days between the backup and today have no data, so they are left blank, not "missed".
            let clock = DayClock(resetMinute: backup.settings.resetMinute, timeZone: timeZone)
            try setMeta("frozen", (clock.day(at: now) - 1).description, db)
        }
    }

    /// Moves an unreadable database aside (never deletes it) so the app can start again.
    @discardableResult
    public func setAsideDamagedFile(now: Date = .now) throws -> URL {
        let copy = url.deletingPathExtension().appendingPathExtension("damaged-\(Int(now.timeIntervalSince1970)).sqlite")
        try FileManager.default.moveItem(at: url, to: copy)
        // A leftover journal must travel with its database, never be replayed into a new one.
        let journal = URL(fileURLWithPath: url.path + "-journal")
        if FileManager.default.fileExists(atPath: journal.path) {
            try FileManager.default.moveItem(at: journal, to: URL(fileURLWithPath: copy.path + "-journal"))
        }
        return copy
    }

    // MARK: - Internals

    private func open() throws -> Connection {
        let db = try Connection(url)
        guard try version(db) != Self.schema else { return db }
        try db.transaction(write: true) {
            // Re-read under the lock: the other process may have migrated meanwhile.
            var version = try version(db)
            guard version <= Self.schema else {
                throw StoreError("This data was saved by a newer version of DAILY. Update the app to open it.")
            }
            while version < Self.schema {
                for sql in Self.migrations[version] { try db.run(sql) }
                version += 1
                try db.run("PRAGMA user_version = \(version)")
            }
        }
        return db
    }

    private func version(_ db: Connection) throws -> Int { try db.run("PRAGMA user_version").first?.first?.int ?? 0 }

    /// `migrations[n]` upgrades version n to n + 1. Append only; never edit a shipped step.
    private static let migrations: [[String]] = [[
        "CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)",
        "CREATE TABLE routines (id TEXT PRIMARY KEY, data TEXT NOT NULL)",
        "CREATE TABLE tasks (id TEXT PRIMARY KEY, routine_id TEXT NOT NULL, data TEXT NOT NULL)",
        """
        CREATE TABLE records (
            task_id TEXT NOT NULL, day TEXT NOT NULL, routine_id TEXT NOT NULL, title TEXT NOT NULL,
            minute INTEGER, status INTEGER NOT NULL, updated_at REAL NOT NULL,
            PRIMARY KEY (task_id, day))
        """,
        "CREATE INDEX records_day ON records (day)",
    ]]

    @discardableResult
    private func write<T>(_ now: Date, _ timeZone: TimeZone, _ body: (Connection, AppState) throws -> T) throws -> T {
        let db = try open()
        return try db.transaction(write: true) {
            try freeze(db, now, timeZone)
            return try body(db, read(db, now, timeZone).state)
        }
    }

    private func read(_ db: Connection, _ now: Date, _ timeZone: TimeZone) throws -> (state: AppState, frozen: Day) {
        let settings = try meta("settings", db).map { try decode(Preferences.self, $0) } ?? Preferences()
        let today = DayClock(resetMinute: settings.resetMinute, timeZone: timeZone).day(at: now)
        var state = AppState(today: today)
        state.settings = settings
        state.isOnboarded = try meta("onboarded", db) != nil
        state.routines = try db.run("SELECT data FROM routines")
            .map { try decode(Routine.self, $0[0].text ?? "") }
            .sorted { ($0.order, $0.id.uuidString) < ($1.order, $1.id.uuidString) }
        state.tasks = try db.run("SELECT data FROM tasks")
            .map { try decode(RoutineTask.self, $0[0].text ?? "") }
            .sorted { ($0.order, $0.id.uuidString) < ($1.order, $1.id.uuidString) }
        for record in try records(db, where: "day = ?", [.text(today.description)]) { state.records[record.taskID] = record }
        // Absent only in a brand-new store, which has no past to freeze.
        let frozen = try meta("frozen", db).flatMap(Day.init) ?? today - 1
        return (state, frozen)
    }

    private func freeze(_ db: Connection, _ now: Date, _ timeZone: TimeZone) throws {
        let (state, frozen) = try read(db, now, timeZone)
        let yesterday = state.today - 1
        guard try frozen < yesterday || meta("frozen", db) == nil else { return }
        var day = max(frozen, yesterday - Self.maximumBackfill) + 1
        while day <= yesterday {
            for task in state.tasks where state.isDue(task, on: day) {
                try insert(TaskRecord(task: task, day: day, status: .open, updatedAt: now), db, onConflict: "DO NOTHING")
            }
            day = day + 1
        }
        try setMeta("frozen", max(frozen, yesterday).description, db)
    }

    private func put(_ task: RoutineTask, _ db: Connection) throws {
        try db.run("INSERT OR REPLACE INTO tasks VALUES (?, ?, ?)",
                   [.text(task.id.uuidString), .text(task.routineID.uuidString), .text(encode(task))])
    }

    private func put(_ routine: Routine, _ db: Connection) throws {
        try db.run("INSERT OR REPLACE INTO routines VALUES (?, ?)", [.text(routine.id.uuidString), .text(encode(routine))])
    }

    private func insert(_ r: TaskRecord, _ db: Connection, onConflict: String) throws {
        try db.run("""
            INSERT INTO records (task_id, day, routine_id, title, minute, status, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?) ON CONFLICT (task_id, day) \(onConflict)
            """, [.text(r.taskID.uuidString), .text(r.day.description), .text(r.routineID.uuidString),
                  .text(r.title), Value(r.minute), .int(r.status.rawValue), .real(r.updatedAt.timeIntervalSince1970)])
    }

    private func records(_ db: Connection, where condition: String, _ values: [Value]) throws -> [TaskRecord] {
        try db.run("""
            SELECT task_id, routine_id, day, title, minute, status, updated_at
            FROM records WHERE \(condition) ORDER BY day, minute
            """, values).map { row in
            guard let task = row[0].text.flatMap(UUID.init(uuidString:)),
                  let routine = row[1].text.flatMap(UUID.init(uuidString:)),
                  let day = row[2].text.flatMap(Day.init), let title = row[3].text,
                  let status = row[5].int.flatMap(Status.init), let updated = row[6].real
            else { throw StoreError("A history record is damaged.") }
            return TaskRecord(taskID: task, routineID: routine, day: day, title: title, minute: row[4].int,
                          status: status, updatedAt: Date(timeIntervalSince1970: updated))
        }
    }

    private func meta(_ key: String, _ db: Connection) throws -> String? {
        try db.run("SELECT value FROM meta WHERE key = ?", [.text(key)]).first?.first?.text
    }

    private func setMeta(_ key: String, _ value: String, _ db: Connection) throws {
        try db.run("INSERT OR REPLACE INTO meta VALUES (?, ?)", [.text(key), .text(value)])
    }

    private func encode(_ value: some Encodable) throws -> String {
        String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
    }

    private func decode<T: Decodable>(_ type: T.Type, _ text: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(text.utf8))
    }
}
