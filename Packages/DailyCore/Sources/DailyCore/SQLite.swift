import Foundation
#if canImport(SQLite3)
import SQLite3
#else
import CSQLite
#endif

public struct StoreError: LocalizedError, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

enum Value: Equatable {
    case null, int(Int), real(Double), text(String)

    init(_ value: Int?) { self = value.map(Value.int) ?? .null }
    var int: Int? { if case .int(let v) = self { v } else { nil } }
    var real: Double? { switch self { case .real(let v): v; case .int(let v): Double(v); default: nil } }
    var text: String? { if case .text(let v) = self { v } else { nil } }
}

/// A short-lived connection. Opening one per operation means the app never holds a file lock
/// in the shared container while suspended, which iOS punishes with 0xDEAD10CC termination.
final class Connection {
    private var handle: OpaquePointer?
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(_ url: URL) throws {
        var flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        #if os(iOS)
        flags |= 0x0030_0000 // SQLITE_OPEN_FILEPROTECTION_COMPLETEUNTILFIRSTUSERAUTHENTICATION
        #endif
        guard sqlite3_open_v2(url.path, &handle, flags, nil) == SQLITE_OK else {
            let error = failure("open")
            sqlite3_close_v2(handle)
            handle = nil
            throw error
        }
        sqlite3_busy_timeout(handle, 3000) // app and widget take turns
        try run("PRAGMA synchronous = FULL")
    }

    deinit { sqlite3_close_v2(handle) }

    private func failure(_ context: String) -> StoreError {
        StoreError("Storage error (\(context)): \(handle.map { String(cString: sqlite3_errmsg($0)) } ?? "out of memory")")
    }

    @discardableResult
    func run(_ sql: String, _ values: [Value] = []) throws -> [[Value]] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else { throw failure("prepare") }
        defer { sqlite3_finalize(statement) }
        for (index, value) in values.enumerated() {
            let slot = Int32(index + 1)
            let code = switch value {
            case .null: sqlite3_bind_null(statement, slot)
            case .int(let v): sqlite3_bind_int64(statement, slot, Int64(v))
            case .real(let v): sqlite3_bind_double(statement, slot, v)
            case .text(let v): sqlite3_bind_text(statement, slot, v, -1, Self.transient)
            }
            guard code == SQLITE_OK else { throw failure("bind") }
        }
        var rows: [[Value]] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_DONE: return rows
            case SQLITE_ROW:
                rows.append((0..<sqlite3_column_count(statement)).map { column in
                    switch sqlite3_column_type(statement, column) {
                    case SQLITE_INTEGER: .int(Int(sqlite3_column_int64(statement, column)))
                    case SQLITE_FLOAT: .real(sqlite3_column_double(statement, column))
                    case SQLITE_TEXT: .text(String(cString: sqlite3_column_text(statement, column)))
                    default: .null
                    }
                })
            default: throw failure("step")
            }
        }
    }

    var changes: Int { Int(sqlite3_changes(handle)) }

    /// `write` takes the lock up front, so two processes cannot both read and then overwrite.
    func transaction<T>(write: Bool, _ body: () throws -> T) throws -> T {
        try run(write ? "BEGIN IMMEDIATE" : "BEGIN")
        do {
            let result = try body()
            try run("COMMIT")
            return result
        } catch {
            _ = try? run("ROLLBACK")
            throw error
        }
    }
}
