import Foundation
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

enum SQLValue: Sendable, Equatable {
    case text(String)
    case integer(Int64)
    case real(Double)
    case null
}

struct SQLRow {
    let values: [String: SQLValue]

    func string(_ key: String) -> String? {
        guard case .text(let value)? = values[key] else { return nil }
        return value
    }

    func int(_ key: String) -> Int? {
        guard case .integer(let value)? = values[key] else { return nil }
        return Int(value)
    }

    func double(_ key: String) -> Double? {
        switch values[key] {
        case .real(let value): return value
        case .integer(let value): return Double(value)
        default: return nil
        }
    }

    func date(_ key: String) -> Date? {
        guard let value = double(key) else { return nil }
        return Date(timeIntervalSince1970: value)
    }
}

enum DatabaseError: LocalizedError {
    case open(String)
    case execution(String)
    case prepare(String)
    case bind(String)

    var errorDescription: String? {
        switch self {
        case .open(let message): return "Database open failed: \(message)"
        case .execution(let message): return "Database query failed: \(message)"
        case .prepare(let message): return "Database prepare failed: \(message)"
        case .bind(let message): return "Database bind failed: \(message)"
        }
    }
}

final class SQLiteDatabase: @unchecked Sendable {
    private var handle: OpaquePointer? = nil
    private let lock = NSRecursiveLock()
    let path: String

    init(url: URL = AppPaths.databaseURL) throws {
        path = url.path
        try SecureFileIO.prepareDirectory(url.deletingLastPathComponent())
        try configure()
    }

    static func inMemory() throws -> SQLiteDatabase {
        try SQLiteDatabase(databasePath: ":memory:")
    }

    private init(databasePath: String) throws {
        path = databasePath
        try configure()
    }

    private func configure() throws {
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        let result = sqlite3_open_v2(path, &handle, flags, nil)
        guard result == SQLITE_OK, let handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
            if let handle { sqlite3_close(handle) }
            self.handle = nil
            throw DatabaseError.open(message)
        }
        sqlite3_busy_timeout(handle, 2_000)
        try execute("PRAGMA journal_mode=WAL;")
        try execute("PRAGMA foreign_keys=ON;")
        try migrate()
        secureFilePermissions()
    }

    deinit {
        if let handle { sqlite3_close(handle) }
    }

    private func secureFilePermissions() {
        guard path != ":memory:" else { return }
        for candidate in [path, path + "-wal", path + "-shm"] where FileManager.default.fileExists(atPath: candidate) {
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: candidate)
        }
    }

    func execute(_ sql: String, bindings: [SQLValue] = []) throws {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { throw DatabaseError.execution("Database is closed") }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else {
            throw DatabaseError.prepare(String(cString: sqlite3_errmsg(handle)))
        }
        defer { sqlite3_finalize(statement) }
        try bind(bindings, to: statement, database: handle)
        let step = sqlite3_step(statement)
        guard step == SQLITE_DONE || step == SQLITE_ROW else {
            throw DatabaseError.execution(String(cString: sqlite3_errmsg(handle)))
        }
    }

    func executeScript(_ sql: String) throws {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { throw DatabaseError.execution("Database is closed") }
        var errorPointer: UnsafeMutablePointer<CChar>?
        let result = sqlite3_exec(handle, sql, nil, nil, &errorPointer)
        guard result == SQLITE_OK else {
            let message = errorPointer.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(handle))
            sqlite3_free(errorPointer)
            throw DatabaseError.execution(message)
        }
    }

    func rows(_ sql: String, bindings: [SQLValue] = []) throws -> [SQLRow] {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { throw DatabaseError.execution("Database is closed") }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else {
            throw DatabaseError.prepare(String(cString: sqlite3_errmsg(handle)))
        }
        defer { sqlite3_finalize(statement) }
        try bind(bindings, to: statement, database: handle)

        var result: [SQLRow] = []
        while true {
            let step = sqlite3_step(statement)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else {
                throw DatabaseError.execution(String(cString: sqlite3_errmsg(handle)))
            }
            var values: [String: SQLValue] = [:]
            for index in 0..<sqlite3_column_count(statement) {
                let name = String(cString: sqlite3_column_name(statement, index))
                switch sqlite3_column_type(statement, index) {
                case SQLITE_INTEGER:
                    values[name] = .integer(sqlite3_column_int64(statement, index))
                case SQLITE_FLOAT:
                    values[name] = .real(sqlite3_column_double(statement, index))
                case SQLITE_TEXT:
                    if let pointer = sqlite3_column_text(statement, index) {
                        values[name] = .text(String(cString: pointer))
                    } else {
                        values[name] = .null
                    }
                default:
                    values[name] = .null
                }
            }
            result.append(SQLRow(values: values))
        }
        return result
    }

    private func bind(_ values: [SQLValue], to statement: OpaquePointer?, database: OpaquePointer) throws {
        for (offset, value) in values.enumerated() {
            let index = Int32(offset + 1)
            let result: Int32
            switch value {
            case .text(let text):
                result = sqlite3_bind_text(statement, index, text, -1, sqliteTransient)
            case .integer(let integer):
                result = sqlite3_bind_int64(statement, index, integer)
            case .real(let number):
                result = sqlite3_bind_double(statement, index, number)
            case .null:
                result = sqlite3_bind_null(statement, index)
            }
            guard result == SQLITE_OK else {
                throw DatabaseError.bind(String(cString: sqlite3_errmsg(database)))
            }
        }
    }

    private func migrate() throws {
        try executeScript("""
            CREATE TABLE IF NOT EXISTS conversations (
                id TEXT PRIMARY KEY,
                title TEXT NOT NULL,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL
            );
            CREATE TABLE IF NOT EXISTS messages (
                id TEXT PRIMARY KEY,
                conversation_id TEXT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
                role TEXT NOT NULL,
                content TEXT NOT NULL,
                attachments_json TEXT NOT NULL DEFAULT '[]',
                created_at REAL NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_messages_conversation ON messages(conversation_id, created_at);
            CREATE TABLE IF NOT EXISTS notes (
                id TEXT PRIMARY KEY,
                collection TEXT NOT NULL DEFAULT 'Notes',
                title TEXT NOT NULL,
                body TEXT NOT NULL,
                updated_at REAL NOT NULL
            );
            CREATE TABLE IF NOT EXISTS tasks (
                id TEXT PRIMARY KEY,
                collection TEXT NOT NULL DEFAULT 'Tasks',
                title TEXT NOT NULL,
                notes TEXT NOT NULL DEFAULT '',
                is_done INTEGER NOT NULL DEFAULT 0,
                due_at REAL,
                created_at REAL NOT NULL
            );
            CREATE TABLE IF NOT EXISTS focus_sessions (
                id TEXT PRIMARY KEY,
                started_at REAL NOT NULL,
                duration_seconds INTEGER NOT NULL,
                completed INTEGER NOT NULL
            );
            CREATE TABLE IF NOT EXISTS media_history (
                id TEXT PRIMARY KEY,
                title TEXT NOT NULL,
                artist TEXT NOT NULL,
                source TEXT NOT NULL,
                artwork_url TEXT,
                url TEXT,
                played_at REAL NOT NULL
            );
            CREATE TABLE IF NOT EXISTS agent_activity (
                id TEXT PRIMARY KEY,
                timestamp REAL NOT NULL,
                call_id TEXT,
                tool TEXT,
                phase TEXT NOT NULL,
                title TEXT NOT NULL,
                detail TEXT NOT NULL,
                risk TEXT
            );
            CREATE INDEX IF NOT EXISTS idx_agent_activity_timestamp ON agent_activity(timestamp DESC);
            """)
        let messageColumns = try rows("PRAGMA table_info(messages)")
        if !messageColumns.contains(where: { $0.string("name") == "attachments_json" }) {
            try execute("ALTER TABLE messages ADD COLUMN attachments_json TEXT NOT NULL DEFAULT '[]'")
        }
    }
}

extension SQLiteDatabase {
    static func openDefault() -> SQLiteDatabase? {
        do {
            return try SQLiteDatabase()
        } catch {
            AppLog.shared.error("Primary database unavailable: \(error.localizedDescription)")
            do {
                let fallback = try SQLiteDatabase.inMemory()
                AppLog.shared.warning("Using an in-memory database for this session")
                return fallback
            } catch {
                AppLog.shared.error("In-memory database unavailable: \(error.localizedDescription)")
                return nil
            }
        }
    }
}
