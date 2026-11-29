import Foundation
import SQLite3

/// Numeric-only, durable identity ledger. Access is confined to the collector actor.
final class CodexLifetimeStore {
    private var db: OpaquePointer?
    private var statements: [String: OpaquePointer] = [:]
    private var sessionIDs: Set<String> = []
    private(set) var modernSessions: Set<String> = []
    private(set) var hasMixedHistory = false
    private let sessionLimit: Int
    private var transaction = false
    private var changed = true
    private var summaries: [CodexSessionSummary] = []
    private static let cap = Int64.max / 2
    enum Failure: Error { case storage, limit }
    private enum Value { case text(String), integer(Int64), real(Double) }

    init(url: URL?, sessionLimit: Int = 10_000) throws {
        self.sessionLimit = sessionLimit
        if let url { try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true) }
        guard sqlite3_open_v2(url?.path ?? ":memory:", &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            sqlite3_close(db); db = nil; throw Failure.storage
        }
        do {
            sqlite3_busy_timeout(db, 500)
            try execute("PRAGMA foreign_keys=ON")
            try execute("PRAGMA journal_mode=DELETE")
            try execute("PRAGMA synchronous=FULL")
            try execute("PRAGMA cache_size=-2048")
            try execute("PRAGMA max_page_count=65536")
            try begin()
            let version = try statement("PRAGMA user_version")
            guard sqlite3_step(version) == SQLITE_ROW, sqlite3_column_int(version, 0) <= 4 else { throw Failure.storage }
            let schema = sqlite3_column_int(version, 0)
            sqlite3_reset(version)
            try execute("""
                CREATE TABLE IF NOT EXISTS sessions (
                    id TEXT PRIMARY KEY, modern INTEGER NOT NULL DEFAULT 0, mixed INTEGER NOT NULL DEFAULT 0,
                    first REAL, last REAL, input INTEGER NOT NULL DEFAULT 0, cached INTEGER NOT NULL DEFAULT 0,
                    output INTEGER NOT NULL DEFAULT 0, reasoning INTEGER NOT NULL DEFAULT 0)
                """)
            try execute("""
                CREATE TABLE IF NOT EXISTS usage (
                    id TEXT PRIMARY KEY, session TEXT NOT NULL REFERENCES sessions(id), at REAL NOT NULL,
                    input INTEGER NOT NULL, cached INTEGER NOT NULL, output INTEGER NOT NULL, reasoning INTEGER NOT NULL)
                """)
            if schema < 2 {
                try execute("ALTER TABLE sessions ADD COLUMN missing_cache INTEGER NOT NULL DEFAULT 0")
                // The original schema stored both an omitted counter and a reported zero as zero.
                try execute("UPDATE usage SET cached=-1 WHERE input>0 AND cached=0")
                try execute("DROP TRIGGER IF EXISTS accumulate")
            }
            try execute("CREATE INDEX IF NOT EXISTS usage_session ON usage(session)")
            if schema < 3 {
                // V1 assumed a missing cumulative baseline was zero. V2 retained those deltas.
                // A legacy session contains only cumulative entries. Replay restores verified counts.
                try execute("UPDATE usage SET cached=-1 WHERE input>0 AND id GLOB 'legacy:*'")
                try execute("""
                    UPDATE sessions SET cached=CASE WHEN modern=0 THEN 0 ELSE cached END,
                        missing_cache=(SELECT COUNT(*) FROM usage WHERE session=sessions.id AND cached<0)
                    """)
            }
            try execute("""
                CREATE TRIGGER IF NOT EXISTS accumulate AFTER INSERT ON usage BEGIN
                    UPDATE sessions SET first=MIN(COALESCE(first, NEW.at), NEW.at), last=MAX(COALESCE(last, NEW.at), NEW.at),
                        input=MIN(\(Self.cap), input+NEW.input), cached=MIN(\(Self.cap), cached+MAX(0, NEW.cached)),
                        missing_cache=missing_cache+(NEW.cached<0),
                        output=MIN(\(Self.cap), output+NEW.output), reasoning=MIN(\(Self.cap), reasoning+NEW.reasoning)
                    WHERE id=NEW.session;
                END
                """)
            try execute("""
                CREATE TRIGGER IF NOT EXISTS recover_cache AFTER UPDATE OF cached ON usage
                WHEN OLD.cached<0 AND NEW.cached>=0 BEGIN
                    UPDATE sessions SET missing_cache=missing_cache-1, cached=MIN(\(Self.cap), cached+NEW.cached)
                    WHERE id=NEW.session;
                END
                """)
            if schema < 4 {
                try migrateLegacyIDs()
                try execute("UPDATE usage SET cached=0 WHERE input=0 AND cached<0")
            }
            try execute("PRAGMA user_version=4")
            try execute("COMMIT")
            transaction = false
            let rows = try statement("SELECT id, modern, mixed FROM sessions")
            var result = sqlite3_step(rows)
            while result == SQLITE_ROW {
                let id = string(rows, 0)
                sessionIDs.insert(id)
                guard sessionIDs.count <= sessionLimit else { throw Failure.limit }
                if sqlite3_column_int(rows, 1) != 0 { modernSessions.insert(id) }
                if sqlite3_column_int(rows, 2) != 0 { hasMixedHistory = true }
                result = sqlite3_step(rows)
            }
            sqlite3_reset(rows)
            guard result == SQLITE_DONE else { throw Failure.storage }
        } catch { close(); throw error }
    }
    // Replay affected sessions through the ordinary insert and recovery triggers so that
    // aliases collapse and even saturated session totals are recomputed from unique rows.
    private func migrateLegacyIDs() throws {
        try execute("""
            CREATE TEMP TABLE legacy_replay AS SELECT * FROM usage
            WHERE session IN (SELECT session FROM usage WHERE id GLOB 'legacy:*') ORDER BY rowid
            """)
        try execute("DELETE FROM usage WHERE session IN (SELECT session FROM legacy_replay)")
        try execute("""
            UPDATE sessions SET first=NULL, last=NULL, input=0, cached=0, missing_cache=0, output=0, reasoning=0
            WHERE id IN (SELECT session FROM legacy_replay)
            """)
        let rows = try statement("SELECT id, session, at, input, cached, output, reasoning FROM legacy_replay ORDER BY rowid")
        var result = sqlite3_step(rows)
        while result == SQLITE_ROW {
            let session = string(rows, 1)
            let cached = sqlite3_column_int64(rows, 4)
            let usage = CodexTokenUsage(input: sqlite3_column_int64(rows, 3), cachedInput: cached >= 0 ? cached : nil,
                                        output: sqlite3_column_int64(rows, 5), reasoning: sqlite3_column_int64(rows, 6))
            let event = CodexUsageEvent(id: CodexUsageEvent.canonicalID(string(rows, 0), session: session), sessionID: session,
                                        recordedAt: Date(timeIntervalSince1970: sqlite3_column_double(rows, 2)), usage: usage)
            try insertUsage(event)
            result = sqlite3_step(rows)
        }
        sqlite3_reset(rows)
        guard result == SQLITE_DONE else { throw Failure.storage }
        try execute("DROP TABLE legacy_replay")
    }
    deinit { close() }
    private func close() {
        for s in statements.values { sqlite3_finalize(s) }
        statements.removeAll()
        if transaction { sqlite3_exec(db, "ROLLBACK", nil, nil, nil) }
        sqlite3_close(db); db = nil
    }
    func begin() throws {
        guard !transaction else { return }
        try execute("BEGIN IMMEDIATE"); transaction = true
    }
    private func ensureSession(_ id: String) throws {
        guard !sessionIDs.contains(id) else { return }
        guard sessionIDs.count < sessionLimit else { throw Failure.limit }
        try execute("INSERT OR IGNORE INTO sessions(id) VALUES (?)", [.text(id)])
        sessionIDs.insert(id)
    }
    func markModern(_ session: String) throws {
        guard !modernSessions.contains(session) else { return }
        try ensureSession(session)
        // A session has only one accounting schema. Removing its legacy entries
        // and replacing its aggregate is atomic with the first identified record.
        try execute("DELETE FROM usage WHERE session=?", [.text(session)])
        let mixed = sqlite3_changes(db) > 0
        try execute("UPDATE sessions SET modern=1, mixed=MAX(mixed, ?), first=NULL, last=NULL, input=0, cached=0, missing_cache=0, output=0, reasoning=0 WHERE id=?", [.integer(mixed ? 1 : 0), .text(session)])
        modernSessions.insert(session); hasMixedHistory = hasMixedHistory || mixed; changed = true
    }
    func noteMixedHistory(_ session: String) throws {
        try ensureSession(session)
        try execute("UPDATE sessions SET mixed=1 WHERE id=?", [.text(session)])
        hasMixedHistory = true
    }
    func record(_ event: CodexUsageEvent) throws {
        if event.id.hasPrefix("legacy:"), modernSessions.contains(event.sessionID) { return }
        if event.id.hasPrefix("response:") { try markModern(event.sessionID) }
        try ensureSession(event.sessionID)
        try insertUsage(event)
    }
    private func insertUsage(_ event: CodexUsageEvent) throws {
        // The v1 cached column is NOT NULL. Reserve -1 for an unreported counter.
        try execute("""
            INSERT INTO usage(id, session, at, input, cached, output, reasoning) VALUES (?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET cached=excluded.cached
            WHERE usage.cached<0 AND excluded.cached>=0 AND usage.session=excluded.session
                AND usage.input=excluded.input AND usage.output=excluded.output
            """, [
            .text(event.id), .text(event.sessionID), .real(event.recordedAt.timeIntervalSince1970),
            .integer(event.usage.input), .integer(event.usage.cachedInput ?? -1), .integer(event.usage.output), .integer(event.usage.reasoning)
        ])
        changed = changed || sqlite3_changes(db) > 0
    }
    func finish() throws -> [CodexSessionSummary] {
        if transaction { try execute("COMMIT"); transaction = false }
        guard changed else { return summaries }
        var values: [CodexSessionSummary] = []
        let rows = try statement("SELECT id, last, input, cached, output, reasoning, missing_cache FROM sessions WHERE last IS NOT NULL ORDER BY last DESC, id")
        defer { sqlite3_reset(rows) }
        var result = sqlite3_step(rows)
        while result == SQLITE_ROW {
            values.append(CodexSessionSummary(id: string(rows, 0), lastRecordedAt: Date(timeIntervalSince1970: sqlite3_column_double(rows, 1)), usage: CodexTokenUsage(input: sqlite3_column_int64(rows, 2), cachedInput: sqlite3_column_int64(rows, 6) == 0 ? sqlite3_column_int64(rows, 3) : nil, output: sqlite3_column_int64(rows, 4), reasoning: sqlite3_column_int64(rows, 5))))
            result = sqlite3_step(rows)
        }
        guard result == SQLITE_DONE else { throw Failure.storage }
        summaries = values; changed = false
        return values
    }
    private func statement(_ sql: String) throws -> OpaquePointer {
        if let s = statements[sql] { sqlite3_reset(s); sqlite3_clear_bindings(s); return s }
        var s: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK, let s else { throw Failure.storage }
        statements[sql] = s; return s
    }
    private func execute(_ sql: String, _ values: [Value] = []) throws {
        let s = try statement(sql)
        defer { sqlite3_reset(s) }
        for (offset, value) in values.enumerated() {
            let index = Int32(offset + 1)
            let result: Int32
            switch value {
            case .text(let text): result = text.withCString { sqlite3_bind_text(s, index, $0, Int32(text.utf8.count), unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
            case .integer(let number): result = sqlite3_bind_int64(s, index, number)
            case .real(let number): result = sqlite3_bind_double(s, index, number)
            }
            guard result == SQLITE_OK else { throw Failure.storage }
        }
        var result = sqlite3_step(s)
        while result == SQLITE_ROW { result = sqlite3_step(s) }
        guard result == SQLITE_DONE else { throw Failure.storage }
    }
    private func string(_ s: OpaquePointer, _ column: Int32) -> String {
        guard let bytes = sqlite3_column_text(s, column) else { return "" }
        return String(decoding: UnsafeBufferPointer(start: bytes, count: Int(sqlite3_column_bytes(s, column))), as: UTF8.self)
    }
}
