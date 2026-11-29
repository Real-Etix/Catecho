import Foundation
import SQLite3

@main struct LifetimeTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static func check(_ value: Bool, _ label: String) { guard value else { fatalError(label) }; print("PASS lifetime: " + label) }
    static func row(_ type: String, _ payload: [String: Any], age: Double) -> String {
        let date = ISO8601DateFormatter().string(from: now.addingTimeInterval(-age))
        return String(data: try! JSONSerialization.data(withJSONObject: ["type": type, "timestamp": date, "payload": payload]), encoding: .utf8)! + "\n"
    }
    static func meta(_ id: String, age: Double = 900_000, parent: String? = nil) -> String {
        var p = ["id": id, "timestamp": ISO8601DateFormatter().string(from: now.addingTimeInterval(-age))]
        if let parent { p["parent_thread_id"] = parent }
        return row("session_meta", p, age: age)
    }
    static func record(_ id: String, _ session: String = "chat", _ input: Int = 100, age: Double) -> String {
        row("token_usage_record", ["response_id": id, "thread_id": session, "usage": ["input_tokens": input, "output_tokens": 10, "cached_input_tokens": 50, "reasoning_output_tokens": 5]], age: age)
    }
    static func settled(_ c: CodexUsageCollector, at: Date = now) async -> CodexUsageSnapshot {
        for _ in 0..<1000 { let s = await c.poll(now: at); if !s.isIndexing { return s } }; fatalError("Did not settle")
    }
    static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CatechoLifetime-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("sessions"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let log = root.appendingPathComponent("sessions/a.jsonl"), cache = root.appendingPathComponent("numeric.json")
        let text = meta("chat") + record("old", age: 300_000) + record("new", "chat", 200, age: 10)
        try Data(text.utf8).write(to: log)
        let collector = CodexUsageCollector(rootDirectory: root, historyURL: cache)
        var s = await settled(collector)
        check(s.events.count == 1 && s.lifetimeSessions?.first?.usage.total == 320, "old usage contributes to lifetime while the recent cache stays bounded")
        try Data(text.utf8).write(to: root.appendingPathComponent("sessions/copy.jsonl"))
        s = await settled(collector)
        check(s.lifetimeSessions?.first?.usage.total == 320, "duplicate files and repeated polls do not inflate lifetime")
        s = await settled(CodexUsageCollector(rootDirectory: root, historyURL: cache))
        check(s.lifetimeSessions?.first?.usage.total == 320, "restart and full replay are idempotent")
        try FileManager.default.removeItem(at: root.appendingPathComponent("sessions"))
        s = await settled(CodexUsageCollector(rootDirectory: root, historyURL: cache), at: now.addingTimeInterval(200_000))
        check(s.events.isEmpty && s.lifetimeSessions?.first?.usage.total == 320 && s.issue == .noLogs, "saved totals survive source removal and rolling expiry with unavailable status")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("sessions"), withIntermediateDirectories: true)
        try Data((text + record("append", age: 0) + record("future", age: -100)).utf8).write(to: log)
        s = await settled(CodexUsageCollector(rootDirectory: root, historyURL: cache))
        check(s.lifetimeSessions?.first?.usage.total == 430, "new records extend saved totals and future records are excluded")
        let child = meta("child", age: 50, parent: "chat") + record("old", age: 300_000) + record("child-only", "child", 40, age: 20)
        try Data(child.utf8).write(to: root.appendingPathComponent("sessions/child.jsonl"))
        s = await settled(CodexUsageCollector(rootDirectory: root, historyURL: cache))
        check(s.lifetimeSessions?.first(where: { $0.id == "child" })?.usage.total == 50 && s.lifetimeSessions?.first(where: { $0.id == "chat" })?.usage.total == 430, "children have separate totals without inherited parent usage")
        let migratedCache = root.appendingPathComponent("migration.json")
        let e = CodexUsageEvent(id: "response:cached", sessionID: "cached", recordedAt: now.addingTimeInterval(-200_000), usage: CodexTokenUsage(input: 90, cachedInput: 20, output: 10, reasoning: 5))
        struct OldCache: Encodable { var version = 1; let events: [CodexUsageEvent] }
        try JSONEncoder().encode(OldCache(events: [e])).write(to: migratedCache)
        s = await settled(CodexUsageCollector(rootDirectory: root.appendingPathComponent("missing"), historyURL: migratedCache))
        check(s.events.isEmpty && s.lifetimeSessions?.first?.usage.total == 100, "valid old numeric cache seeds lifetime before recent expiry")
        let mixedRoot = root.appendingPathComponent("mixed-source")
        try FileManager.default.createDirectory(at: mixedRoot.appendingPathComponent("sessions"), withIntermediateDirectories: true)
        let mixedCache = root.appendingPathComponent("mixed-cache.json")
        let modernSeed = CodexUsageEvent(id: "response:identified", sessionID: "mixed", recordedAt: now.addingTimeInterval(-10), usage: CodexTokenUsage(input: 200, cachedInput: 50, output: 10, reasoning: 5))
        let oldCount = row("event_msg", ["type": "token_count", "info": ["total_token_usage": ["input_tokens": 100, "output_tokens": 10], "last_token_usage": ["input_tokens": 100, "output_tokens": 10]]], age: 200_000)
        try JSONEncoder().encode(OldCache(events: [modernSeed])).write(to: mixedCache)
        try Data((meta("mixed") + oldCount + record("identified", "mixed", 200, age: 10)).utf8).write(to: mixedRoot.appendingPathComponent("sessions/old.jsonl"))
        s = await settled(CodexUsageCollector(rootDirectory: mixedRoot, historyURL: mixedCache))
        check(s.lifetimeSessions?.first?.usage.total == 210 && s.warning?.contains("mixes cumulative") == true, "cached modern identities do not hide skipped older legacy history")
        try FileManager.default.removeItem(at: mixedRoot)
        s = await settled(CodexUsageCollector(rootDirectory: mixedRoot, historyURL: mixedCache))
        check(s.warning?.contains("mixes cumulative") == true, "mixed-history warning survives restart without source files")
        let mixedCacheOnly = root.appendingPathComponent("mixed-cache-only.json")
        let legacySeed = CodexUsageEvent(id: "legacy:mixed:old", sessionID: "mixed", recordedAt: now.addingTimeInterval(-200_000), usage: e.usage)
        try JSONEncoder().encode(OldCache(events: [legacySeed, modernSeed])).write(to: mixedCacheOnly)
        s = await settled(CodexUsageCollector(rootDirectory: mixedRoot, historyURL: mixedCacheOnly))
        check(s.lifetimeSessions?.first?.usage.total == 210 && s.warning?.contains("mixes cumulative") == true, "mixed numeric-cache migration also preserves partial-coverage provenance")
        s = await settled(CodexUsageCollector(rootDirectory: mixedRoot, historyURL: mixedCacheOnly))
        check(s.warning?.contains("mixes cumulative") == true, "cache-only mixed provenance remains durable after migrating modern records")
        let badCache = root.appendingPathComponent("bad.json")
        try Data("not sqlite".utf8).write(to: badCache.deletingPathExtension().appendingPathExtension("lifetime.sqlite"))
        s = await settled(CodexUsageCollector(rootDirectory: root, historyURL: badCache))
        check(s.lifetimeSessions == nil && !s.events.isEmpty && s.warning != nil, "broken lifetime storage is unavailable while recent collection continues")
        let compressedRoot = root.appendingPathComponent("compressed")
        try FileManager.default.createDirectory(at: compressedRoot.appendingPathComponent("sessions"), withIntermediateDirectories: true)
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("CodexUsage/Fixtures/numeric.jsonl.zst")
        try Data(contentsOf: fixture).write(to: compressedRoot.appendingPathComponent("sessions/old.jsonl.zst"))
        s = await settled(CodexUsageCollector(rootDirectory: compressedRoot), at: now.addingTimeInterval(200_000))
        check(s.events.isEmpty && (s.lifetimeSessions?.first?.usage.total ?? 0) > 0 && s.warning == nil, "compressed records older than the rolling window contribute to lifetime")
        let paired = meta("paired") + record("paired-r", "paired", 100, age: 10) + row("event_msg", ["type": "token_count", "info": ["total_token_usage": ["input_tokens": 100, "output_tokens": 10], "last_token_usage": ["input_tokens": 100, "output_tokens": 10]]], age: 10)
        let pairedRoot = root.appendingPathComponent("paired")
        try FileManager.default.createDirectory(at: pairedRoot.appendingPathComponent("sessions"), withIntermediateDirectories: true)
        try Data(paired.utf8).write(to: pairedRoot.appendingPathComponent("sessions/paired.jsonl"))
        s = await settled(CodexUsageCollector(rootDirectory: pairedRoot))
        check(s.lifetimeSessions?.first?.usage.total == 110 && s.warning == nil, "normal modern record and cumulative notification pairs remain silent and count once")

        let oldDatabase = root.appendingPathComponent("v1.sqlite")
        var db: OpaquePointer?
        guard sqlite3_open(oldDatabase.path, &db) == SQLITE_OK else { fatalError("Creating v1 fixture") }
        let schema = """
            CREATE TABLE sessions(id TEXT PRIMARY KEY, modern INTEGER DEFAULT 0, mixed INTEGER DEFAULT 0,
                first REAL, last REAL, input INTEGER DEFAULT 0, cached INTEGER DEFAULT 0, output INTEGER DEFAULT 0, reasoning INTEGER DEFAULT 0);
            CREATE TABLE usage(id TEXT PRIMARY KEY, session TEXT, at REAL, input INTEGER, cached INTEGER NOT NULL, output INTEGER, reasoning INTEGER);
            INSERT INTO sessions VALUES('old',1,0,1,1,90,20,10,0);
            INSERT INTO usage VALUES('response:zero','old',1,50,0,5,0), ('response:positive','old',1,40,20,5,0);
            PRAGMA user_version=1;
            """
        guard sqlite3_exec(db, schema, nil, nil, nil) == SQLITE_OK else { fatalError("Seeding v1 fixture") }
        sqlite3_close(db)
        let migrated = try CodexLifetimeStore(url: oldDatabase)
        let beforeReplay = try migrated.finish()
        check(beforeReplay.first?.usage.total == 100 && beforeReplay.first?.usage.cacheHitRate == nil,
              "v1 migration preserves totals and marks an ambiguous cached zero as unknown")
        let confirmed = CodexUsageEvent(id: "response:zero", sessionID: "old", recordedAt: Date(timeIntervalSince1970: 1),
                                       usage: CodexTokenUsage(input: 50, cachedInput: 0, output: 5, reasoning: 0))
        try migrated.begin()
        try migrated.record(confirmed)
        try migrated.record(confirmed)
        let afterReplay = try migrated.finish()
        check(afterReplay.first?.usage.total == 100 && afterReplay.first?.usage.cachedInput == 20,
              "source replay confirms a genuine zero while retaining other cache counts and deduplication")

        // One v1/v2 legacy delta was recorded as 15 cached when the starting cache count was absent.
        // Exercise both persistent stores without logs, then verify their aggregates after replay.
        for version in [1, 2] {
            let history = root.appendingPathComponent("legacy-v" + String(version) + ".json")
            let legacyID = "legacy:legacy-chat:1799999990.0:120:15:12:0"
            let original = CodexUsageEvent(id: legacyID, sessionID: "legacy-chat", recordedAt: now.addingTimeInterval(-10),
                                           usage: CodexTokenUsage(input: 20, cachedInput: 15, output: 2, reasoning: 0))
            try JSONEncoder().encode(OldCache(version: version, events: [original])).write(to: history)
            var handle: OpaquePointer?
            let path = history.deletingPathExtension().appendingPathExtension("lifetime.sqlite").path
            guard sqlite3_open(path, &handle) == SQLITE_OK else { fatalError("Opening legacy fixture") }
            let legacySQL = """
                INSERT INTO sessions VALUES('legacy-chat',0,0,1799999990,1799999990,20,15,2,0);
                INSERT INTO usage VALUES('\(legacyID)','legacy-chat',1799999990,20,15,2,0);
                """
            let v2SQL = version == 2 ? "ALTER TABLE sessions ADD COLUMN missing_cache INTEGER NOT NULL DEFAULT 0; PRAGMA user_version=2;" : ""
            guard sqlite3_exec(handle, schema + legacySQL + v2SQL, nil, nil, nil) == SQLITE_OK else { fatalError("Seeding legacy delta") }
            sqlite3_close(handle)
            let source = root.appendingPathComponent("legacy-source-" + String(version))
            let migrated = await settled(CodexUsageCollector(rootDirectory: source, historyURL: history))
            let migratedUsage = migrated.lifetimeSessions?.first { $0.id == "legacy-chat" }?.usage
            check(migrated.events.first?.usage.total == 22 && migrated.events.first?.usage.cachedInput == nil &&
                  migratedUsage?.total == 22 && migratedUsage?.cachedInput == nil, "v\(version) positive legacy delta is unknown in recent and lifetime history")
            try FileManager.default.createDirectory(at: source.appendingPathComponent("sessions"), withIntermediateDirectories: true)
            let baseline = row("event_msg", ["type": "token_count", "info": ["total_token_usage": ["input_tokens": 100, "output_tokens": 10, "cached_input_tokens": 8]]], age: 20)
            let end = row("event_msg", ["type": "token_count", "info": ["total_token_usage": ["input_tokens": 120, "output_tokens": 12, "cached_input_tokens": 15]]], age: 10)
            try Data((meta("legacy-chat") + baseline + end).utf8).write(to: source.appendingPathComponent("sessions/a.jsonl"))
            let replayed = await settled(CodexUsageCollector(rootDirectory: source, historyURL: history))
            let usage = replayed.lifetimeSessions?.first { $0.id == "legacy-chat" }?.usage
            check(replayed.events.count == 1 && replayed.events.first?.usage.cachedInput == 7 && usage?.cachedInput == 7 && usage?.total == 22,
                  "v\(version) replay restores verified cache without double counting old session aggregates")
        }

        // A v3 ledger can contain two keys for the same cumulative step, and can
        // mark an output-only record unknown. Restore both stores with the logs absent.
        let history = root.appendingPathComponent("v3.json")
        let session = "legacy:chat"
        let prefix = "legacy:" + session + ":1799999990.0:100:"
        let unknownID = prefix + "0:10:0", knownID = prefix + "40:10:0"
        let outputID = "legacy:" + session + ":1799999995.0:100:0:15:0"
        func saved(_ id: String, _ input: Int, _ output: Int, _ cached: Int?, _ age: Double) -> [String: Any] {
            var usage = ["input": input, "output": output, "reasoning": 0]
            usage["cachedInput"] = cached
            return ["id": id, "sessionID": session, "recordedAt": now.addingTimeInterval(-age).timeIntervalSinceReferenceDate, "usage": usage]
        }
        let rows = [saved(unknownID, 100, 10, nil, 10), saved(knownID, 100, 10, 40, 10), saved(outputID, 0, 5, nil, 5)]
        try JSONSerialization.data(withJSONObject: ["version": 3, "events": rows]).write(to: history)
        var handle: OpaquePointer?
        guard sqlite3_open(history.deletingPathExtension().appendingPathExtension("lifetime.sqlite").path, &handle) == SQLITE_OK else { fatalError("Opening v3 fixture") }
        let seed = """
            ALTER TABLE sessions ADD COLUMN missing_cache INTEGER DEFAULT 0;
            INSERT INTO sessions VALUES('\(session)',0,0,1799999990,1799999995,200,40,25,0,2);
            INSERT INTO usage VALUES('\(unknownID)','\(session)',1799999990,100,-1,10,0),
                ('\(knownID)','\(session)',1799999990,100,40,10,0), ('\(outputID)','\(session)',1799999995,0,-1,5,0);
            INSERT INTO sessions VALUES('modern-output',1,0,1,1,100,40,15,0,1);
            INSERT INTO usage VALUES('response:input','modern-output',1,100,40,10,0), ('response:out','modern-output',1,0,-1,5,0);
            PRAGMA user_version=3;
            """
        guard sqlite3_exec(handle, schema + seed, nil, nil, nil) == SQLITE_OK else { fatalError("Seeding v3 fixture") }
        sqlite3_close(handle)
        let source = root.appendingPathComponent("alternate-copies")
        let expected = CodexTokenUsage(input: 100, cachedInput: 40, output: 15, reasoning: 0)
        for _ in 0..<2 {
            let snapshot = await settled(CodexUsageCollector(rootDirectory: source, historyURL: history))
            check(snapshot.events.count == 2 && CodexUsageWindow.minute.total(snapshot.events, now: now) == expected &&
                  snapshot.lifetimeSessions?.first(where: { $0.id == session })?.usage == expected &&
                  snapshot.lifetimeSessions?.first(where: { $0.id == "modern-output" })?.usage == expected,
                  "v3 duplicate legacy keys and output-only missing counts reconcile without logs and survive restart")
        }
        try FileManager.default.createDirectory(at: source.appendingPathComponent("sessions"), withIntermediateDirectories: true)
        let unknown = ["input_tokens": 100, "output_tokens": 10]
        let known = ["input_tokens": 100, "output_tokens": 10, "cached_input_tokens": 40]
        func cumulative(_ counters: [String: Int]) -> String {
            row("event_msg", ["type": "token_count", "info": ["total_token_usage": counters, "last_token_usage": counters]], age: 10)
        }
        let outputStep = row("event_msg", ["type": "token_count", "info": ["total_token_usage": ["input_tokens": 100, "output_tokens": 15]]], age: 5)
        try Data((meta(session) + cumulative(unknown) + outputStep).utf8).write(to: source.appendingPathComponent("sessions/a.jsonl"))
        try Data((meta(session) + cumulative(known) + outputStep).utf8).write(to: source.appendingPathComponent("sessions/b.jsonl"))
        let modernLog = meta("modern-output") + row("token_usage_record", ["thread_id": "modern-output", "response_id": "input", "usage": known], age: 10)
            + row("token_usage_record", ["thread_id": "modern-output", "response_id": "out", "usage": ["input_tokens": 0, "output_tokens": 5]], age: 5)
        try Data(modernLog.utf8).write(to: source.appendingPathComponent("sessions/c.jsonl"))
        for destination in [nil, history] {
            let snapshot = await settled(CodexUsageCollector(rootDirectory: source, historyURL: destination))
            check(snapshot.events.count == 4 && snapshot.events.filter { $0.usage.input == 0 }.allSatisfy { $0.usage.cachedInput == 0 } &&
                  CodexUsageWindow.minute.total(snapshot.events, now: now) == expected.adding(expected) &&
                  [session, "modern-output"].allSatisfy { id in snapshot.lifetimeSessions?.first(where: { $0.id == id })?.usage == expected },
                  "fresh and migrated replay deduplicates alternate cumulative copies and keeps output-only cache contributions zero")
        }

        let store = try CodexLifetimeStore(url: nil)
        try store.begin()
        let legacy = CodexUsageEvent(id: "legacy:mixed:1", sessionID: "mixed", recordedAt: now, usage: e.usage)
        try store.record(legacy)
        try store.markModern("mixed")
        let modern = CodexUsageEvent(id: "response:mixed", sessionID: "mixed", recordedAt: now, usage: e.usage)
        try store.record(modern); try store.record(legacy); try store.record(modern)
        let totals = try store.finish()
        check(totals.count == 1 && totals[0].usage.total == 100 && store.hasMixedHistory, "modern identity replaces legacy contributions atomically and suppresses later legacy replay")
        let limited = try CodexLifetimeStore(url: nil, sessionLimit: 1)
        try limited.begin(); try limited.record(e)
        do { try limited.record(modern); fatalError("Expected explicit session limit") } catch {}
        print("PASS lifetime: session limits fail explicitly")
        let overflow = try CodexLifetimeStore(url: nil)
        try overflow.begin()
        for i in 0..<8 {
            try overflow.record(CodexUsageEvent(id: "response:huge-\(i)", sessionID: "huge", recordedAt: now, usage: CodexTokenUsage(input: Int64.max / 4, cachedInput: 0, output: Int64.max / 4, reasoning: 0)))
        }
        let clamped = try overflow.finish()
        check(clamped[0].usage.input == Int64.max / 2 && clamped[0].usage.total == Int64.max - 1, "extreme aggregates saturate without integer overflow")
    }
}
