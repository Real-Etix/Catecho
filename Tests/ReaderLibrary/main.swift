import Foundation
import Darwin
import CryptoKit

private enum TestFailure: Error { case failed(String) }
private var assertions = 0
private func check(_ condition: Bool, _ message: String) throws {
    guard condition else { throw TestFailure.failed(message) }
    assertions += 1
}
private func rejects(_ label: String, _ action: () async throws -> Void) async throws {
    do { try await action() }
    catch is TestFailure { throw TestFailure.failed("Unexpected test failure: " + label) }
    catch {
        try check(!error.localizedDescription.contains("/private/tmp") && !error.localizedDescription.contains("NSCocoaError"), "safe error: " + label)
        return
    }
    throw TestFailure.failed("Expected rejection: " + label)
}
private func fixture(_ name: String = "Synthetic · captions", text: String = "[00:00:01–00:00:03] 二分查找 halves the search space.") -> ReaderCapture {
    ReaderCapture(schemaVersion: 1, kind: .transcript, title: name, text: text, sourceURL: "https://www.bilibili.com/en/video/BV1xx411c7mD?p=2")
}
private let summary = ReaderSummary(tldr: "Halve the search space.", points: [.init(text: "Repeatedly halve the remaining range.", sourceIDs: [1])])
private func withRoot(_ action: (URL) async throws -> Void) async throws {
    let root = URL(fileURLWithPath: "/private/tmp", isDirectory: true).appendingPathComponent("catecho-library-" + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    try await action(root)
}
private func privateDirectory(_ root: URL) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
}
private func recordURL(_ root: URL, _ id: String) -> URL { root.appendingPathComponent(id + ".json") }
private func write(_ data: Data, to url: URL) throws {
    try data.write(to: url)
    guard chmod(url.path, 0o600) == 0 else { throw TestFailure.failed("fixture chmod") }
}
private func writeItem(_ item: ReaderLibraryItem, root: URL) throws {
    try write(JSONEncoder().encode(item), to: recordURL(root, item.id))
}
private func altered(_ item: ReaderLibraryItem, _ mutate: (inout [String: Any]) -> Void) throws -> Data {
    var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(item)) as! [String: Any]
    mutate(&object)
    return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
}
private func names(_ root: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: root.path) }
private func mode(_ url: URL) -> mode_t {
    var info = stat()
    _ = lstat(url.path, &info)
    return info.st_mode & 0o7777
}

@main struct ReaderLibraryTests {
    static func main() async throws {
        try await roundTrip()
        try await identityAndSearch()
        try await validation()
        try await corruptRecords()
        try await limits()
        try await listingLimits()
        try await unsafePaths()
        try await concurrencyAndLocking()
        try await lockRevalidation()
        try await publicationFailure()
        try await enumerationLimit()
        print("PASS reader library: \(assertions) assertions; synthetic private temporary storage only")
    }

    static func roundTrip() async throws {
        try await withRoot { root in
            let store = ReaderLibraryStore(root: root)
            let empty = try await store.list(query: "")
            try check(empty.items.isEmpty && empty.unreadableCount == 0, "missing is empty")
            try check(!FileManager.default.fileExists(atPath: root.path), "list does not create storage")
            try await store.remove(id: String(repeating: "a", count: 64))
            try check(!FileManager.default.fileExists(atPath: root.path), "missing remove does not create storage")
            let capture = fixture()
            let item = try await store.save(capture: capture, summary: summary, language: "en")
            let reopened = try await ReaderLibraryStore(root: root).list(query: "二分查找")
            try check(reopened.items.count == 1 && reopened.items[0].id == item.id, "round-trip/reopen")
            let saved = reopened.items[0]
            try check(saved.capture.text == capture.text && saved.capture.sourceURL == capture.sourceURL, "source round-trip")
            try check(saved.summary.points[0].sourceIDs == [1] && saved.summary.tldr == summary.tldr && saved.language == "en", "summary/citation/language round-trip")
            let document = try ReaderDocument(capture: saved.capture)
            try check(ReaderMediaTimestamp.link(for: document.passages[0], in: document)?.absoluteString.contains("p=2&t=1") == true, "timestamp preserved")
            try check(mode(root) == 0o700 && mode(recordURL(root, item.id)) == 0o600 && mode(root.appendingPathComponent(".library.lock")) == 0o600, "private modes")
            let before = try Data(contentsOf: recordURL(root, item.id))
            let duplicate = try await ReaderLibraryStore(root: root).save(capture: capture, summary: summary, language: "en")
            try check(duplicate.id == item.id && duplicate.savedAt == item.savedAt, "duplicate retains date")
            try check(try Data(contentsOf: recordURL(root, item.id)) == before, "duplicate/read do not rewrite")
            try await store.remove(id: item.id)
            try await store.remove(id: item.id)
            let removed = try await ReaderLibraryStore(root: root).list(query: "")
            try check(removed.items.isEmpty && removed.unreadableCount == 0, "remove/reopen idempotent")
        }
        print("PASS round-trip, lazy storage, private modes, exact duplicate, remove/reopen")
    }

    static func identityAndSearch() async throws {
        let raw = ReaderCapture(schemaVersion: 1, kind: .transcript, title: "  Café captions  ", text: "  二分查找  halves\r\n\r\nSecond  passage.  ", sourceURL: "https://example.com/Reading")
        let cited = ReaderSummary(tldr: "Résumé of the range.", points: [.init(text: "Retain citations.", sourceIDs: [2, 1])])
        let first = try ReaderLibraryItem(capture: raw, summary: cited, language: "source", savedAt: Date(timeIntervalSince1970: 20))
        let normalized = try raw.validated()
        let otherDate = try ReaderLibraryItem(capture: normalized, summary: cited, language: "source", savedAt: Date(timeIntervalSince1970: 30))
        try check(first.id == otherDate.id && first.capture.text == "二分查找 halves\n\nSecond passage.", "normalized identity excludes date")
        struct Identity: Encodable { let capture: ReaderCapture; let summary: ReaderSummary; let language: String }
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        let expected = SHA256.hash(data: try encoder.encode(Identity(capture: normalized, summary: cited, language: "source"))).map { String(format: "%02x", $0) }.joined()
        try check(first.id == expected, "sorted-key SHA256 content identity")
        try await withRoot { root in
            try privateDirectory(root)
            try writeItem(first, root: root)
            let tied = try ReaderLibraryItem(capture: fixture("Tie"), summary: summary, language: "en", savedAt: first.savedAt)
            let newest = try ReaderLibraryItem(capture: fixture("Newest"), summary: summary, language: "en", savedAt: Date(timeIntervalSince1970: 50))
            try writeItem(tied, root: root); try writeItem(newest, root: root)
            let store = ReaderLibraryStore(root: root)
            let all = try await store.list(query: "")
            try check(all.items.map(\.id) == [newest.id] + [first.id, tied.id].sorted(), "newest-first, stable ID tie-break")
            for query in ["CAFE", "resume", "二分查找", "EXAMPLE.COM/reading", "retain citations", "second passage"] {
                let result = try await store.list(query: query)
                try check(result.items.contains(where: { $0.id == first.id }), "search field/Unicode: " + query)
            }
            for language in ["en", "zh-Hans", "zh-Hant"] {
                let variant = try await store.save(capture: raw, summary: cited, language: language)
                try check(variant.id != first.id && variant.language == language, "language variant " + language)
            }
            let changedSummary = ReaderSummary(tldr: "Another summary.", points: cited.points)
            let changed = try await store.save(capture: raw, summary: changedSummary, language: "source")
            try check(changed.id != first.id, "different summary is distinct")
            let passages = try ReaderDocument(capture: first.capture).passages
            try check(passages.map(\.id) == [1, 2] && first.summary.points[0].sourceIDs == [2, 1], "passage numbering and citation order exact")
        }
        print("PASS content identity, language variants, source/citation integrity, search, sorting")
    }

    static func validation() async throws {
        for language in ["", "fr", "EN", "../../en"] {
            try await rejects("language") { _ = try ReaderLibraryItem(capture: fixture(), summary: summary, language: language) }
        }
        let invalidSummary = ReaderSummary(tldr: "Bad reference", points: [.init(text: "Missing passage", sourceIDs: [2])])
        try await rejects("missing reference") { _ = try ReaderLibraryItem(capture: fixture(), summary: invalidSummary, language: "en") }
        try await rejects("nonfinite date") { _ = try ReaderLibraryItem(capture: fixture(), summary: summary, language: "en", savedAt: Date(timeIntervalSinceReferenceDate: .infinity)) }
        try await rejects("title limit") { _ = try ReaderLibraryItem(capture: fixture(String(repeating: "x", count: 4097)), summary: summary, language: "en") }
        let longURL = ReaderCapture(schemaVersion: 1, kind: .page, title: "Synthetic", text: "Text.", sourceURL: "https://example.com/" + String(repeating: "a", count: 8192))
        try await rejects("URL metadata limit") { _ = try ReaderLibraryItem(capture: longURL, summary: summary, language: "en") }
        let bigCapture = fixture(text: String(repeating: "字", count: 26_667))
        try await rejects("capture limit") { _ = try ReaderLibraryItem(capture: bigCapture, summary: summary, language: "en") }
        let huge = ReaderSummary(tldr: "Synthetic", points: [.init(text: "Synthetic point", sourceIDs: Array(repeating: 1, count: 600_000))])
        try await rejects("encoded record limit") { _ = try ReaderLibraryItem(capture: fixture(), summary: huge, language: "en") }
        let item = try ReaderLibraryItem(capture: fixture(), summary: summary, language: "en")
        for change: ([String: Any]) -> [String: Any] in [
            { var x = $0; x["schemaVersion"] = 2; return x },
            { var x = $0; x["id"] = "../bad"; return x },
            { var x = $0; x["id"] = String(repeating: "A", count: 64); return x },
            { var x = $0; x["id"] = String(repeating: "0", count: 64); return x }
        ] {
            let data = try altered(item) { $0 = change($0) }
            try await rejects("decoded contract") { _ = try JSONDecoder().decode(ReaderLibraryItem.self, from: data).validated() }
        }
        print("PASS language, reference, date, metadata, text, record-size and decoded identity validation")
    }

    static func corruptRecords() async throws {
        try await withRoot { root in
            let store = ReaderLibraryStore(root: root)
            let item = try await store.save(capture: fixture(), summary: summary, language: "en")
            let file = recordURL(root, item.id)
            let corrupt = Data("{unreadable".utf8)
            try write(corrupt, to: file)
            let otherID = String(repeating: "a", count: 64)
            let unknown = try altered(item) { $0["schemaVersion"] = 999; $0["id"] = otherID }
            try write(unknown, to: recordURL(root, otherID))
            let mismatchID = String(repeating: "b", count: 64)
            try write(JSONEncoder().encode(item), to: recordURL(root, mismatchID))
            try write(Data(repeating: 32, count: ReaderLibraryItem.maximumRecordBytes + 1), to: recordURL(root, String(repeating: "c", count: 64)))
            try write(Data("untouched".utf8), to: root.appendingPathComponent("notes.json"))
            let result = try await store.list(query: "unmatched")
            try check(result.items.isEmpty && result.unreadableCount == 4, "unreadable independent of query")
            try await rejects("corrupt content ID never overwritten") { _ = try await store.save(capture: fixture(), summary: summary, language: "en") }
            try check(try Data(contentsOf: file) == corrupt, "corrupt retained")
            try check(try Data(contentsOf: recordURL(root, otherID)) == unknown, "unknown schema retained")
            // The unknown schema occupies the exact ID of the requested content.
            try write(try altered(item) { $0["schemaVersion"] = 2 }, to: file)
            try await rejects("unknown schema at content ID") { _ = try await store.save(capture: fixture(), summary: summary, language: "en") }
            try check(try names(root).contains("notes.json"), "unrelated preserved")
            try check(try names(root).filter { $0.hasSuffix(".json") }.count == 5, "all malformed files preserved")
        }
        print("PASS corrupt, unknown schema, ID/content mismatch, bounded read and unrelated preservation")
    }

    static func limits() async throws {
        try await withRoot { root in
            let store = ReaderLibraryStore(root: root, maximumItems: 1)
            let item = try await store.save(capture: fixture(), summary: summary, language: "en")
            _ = try await store.save(capture: fixture(), summary: summary, language: "en")
            try await rejects("count limit") { _ = try await store.save(capture: fixture("Second"), summary: summary, language: "en") }
            try write(Data("bad".utf8), to: recordURL(root, item.id))
            try await rejects("corrupt counts toward limit") { _ = try await store.save(capture: fixture("Third"), summary: summary, language: "en") }
        }
        try await withRoot { root in
            try privateDirectory(root)
            try write(Data(repeating: 32, count: 200), to: recordURL(root, String(repeating: "d", count: 64)))
            let candidate = try ReaderLibraryItem(capture: fixture(), summary: summary, language: "en")
            let bytes = try JSONEncoder().encode(candidate).count
            let store = ReaderLibraryStore(root: root, maximumBytes: bytes + 150)
            try await rejects("corrupt bytes count") { _ = try await store.save(capture: fixture(), summary: summary, language: "en") }
            try check(try names(root).filter { $0.hasSuffix(".json") }.count == 1, "capacity rejection preserves existing")
        }
        try await withRoot { root in
            let store = ReaderLibraryStore(root: root, maximumBytes: 1)
            try await rejects("byte limit") { _ = try await store.save(capture: fixture(), summary: summary, language: "en") }
            try check(try names(root).allSatisfy { !$0.hasPrefix(".write-") }, "no partial files after limit rejection")
        }
        print("PASS count and aggregate byte limits, including malformed files")
    }

    static func listingLimits() async throws {
        try await withRoot { root in
            let writer = ReaderLibraryStore(root: root)
            let first = try await writer.save(capture: fixture(), summary: summary, language: "en")
            let second = try await writer.save(capture: fixture("Second stored record"), summary: summary, language: "en")
            let firstBytes = try Data(contentsOf: recordURL(root, first.id))
            let secondBytes = try Data(contentsOf: recordURL(root, second.id))
            let combinedSize = firstBytes.count + secondBytes.count
            for query in ["", "unmatched-query"] {
                try await rejects("listing item budget") {
                    _ = try await ReaderLibraryStore(root: root, maximumItems: 1).list(query: query)
                }
                try await rejects("listing aggregate byte budget") {
                    _ = try await ReaderLibraryStore(root: root, maximumBytes: combinedSize - 1).list(query: query)
                }
            }
            let exact = try await ReaderLibraryStore(root: root, maximumItems: 2, maximumBytes: combinedSize).list(query: "")
            try check(exact.items.count == 2 && exact.unreadableCount == 0, "listing accepts exact budgets without truncation")
            try check(try Data(contentsOf: recordURL(root, first.id)) == firstBytes && Data(contentsOf: recordURL(root, second.id)) == secondBytes, "overbudget listings preserve valid records")
            try check(try names(root).count == 3, "overbudget listings leave all files intact")
        }
        try await withRoot { root in
            let writer = ReaderLibraryStore(root: root)
            let item = try await writer.save(capture: fixture(), summary: summary, language: "en")
            let validBytes = try Data(contentsOf: recordURL(root, item.id))
            let corruptURL = recordURL(root, String(repeating: "e", count: 64))
            let corruptBytes = Data("{invalid-record".utf8)
            try write(corruptBytes, to: corruptURL)
            try await rejects("malformed entry counts toward listing item budget") {
                _ = try await ReaderLibraryStore(root: root, maximumItems: 1).list(query: "")
            }
            try await rejects("malformed bytes count toward listing byte budget") {
                _ = try await ReaderLibraryStore(root: root, maximumBytes: validBytes.count + corruptBytes.count - 1).list(query: "")
            }
            let bounded = ReaderLibraryStore(root: root, maximumItems: 2, maximumBytes: validBytes.count + corruptBytes.count)
            let all = try await bounded.list(query: "")
            let unmatched = try await bounded.list(query: "unmatched-query")
            try check(all.items.count == 1 && all.unreadableCount == 1 && unmatched.items.isEmpty && unmatched.unreadableCount == 1, "in-budget corrupt reporting remains independent of search")
            try check(try Data(contentsOf: recordURL(root, item.id)) == validBytes && Data(contentsOf: corruptURL) == corruptBytes, "overbudget listings preserve corrupt and valid bytes")
            try check(try names(root).count == 3, "corrupt budget failures never delete files")
        }
        print("PASS aggregate listing count/byte budgets, malformed accounting and nonmutating failures")
    }

    static func unsafePaths() async throws {
        try await withRoot { outer in
            try privateDirectory(outer)
            let target = outer.appendingPathComponent("target")
            try privateDirectory(target)
            let traversal = URL(string: outer.absoluteString + "/target/../escape")!
            try await rejects("root traversal") { _ = try await ReaderLibraryStore(root: traversal).save(capture: fixture(), summary: summary, language: "en") }
            try await rejects("non-file root") { _ = try await ReaderLibraryStore(root: URL(string: "https://example.com/library")!).list(query: "") }
            let link = outer.appendingPathComponent("root-link")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
            try await rejects("root symlink") { _ = try await ReaderLibraryStore(root: link).list(query: "") }
            try await rejects("ancestor symlink") { _ = try await ReaderLibraryStore(root: link.appendingPathComponent("new")).save(capture: fixture(), summary: summary, language: "en") }
            try check(try names(target).isEmpty, "unsafe root never written")
            guard chmod(target.path, 0o755) == 0 else { throw TestFailure.failed("chmod fixture") }
            try await rejects("public root") { _ = try await ReaderLibraryStore(root: target).list(query: "") }
        }
        try await withRoot { root in
            let store = ReaderLibraryStore(root: root)
            let item = try await store.save(capture: fixture(), summary: summary, language: "en")
            let file = recordURL(root, item.id)
            let held = root.appendingPathComponent("unrelated")
            try FileManager.default.moveItem(at: file, to: held)
            try FileManager.default.createSymbolicLink(at: file, withDestinationURL: held)
            var result = try await store.list(query: "")
            try check(result.unreadableCount == 1 && result.items.isEmpty, "record symlink unreadable")
            try await rejects("symlink removal") { try await store.remove(id: item.id) }
            try await rejects("symlink save") { _ = try await store.save(capture: fixture(), summary: summary, language: "en") }
            try FileManager.default.removeItem(at: file)
            guard Darwin.link(held.path, file.path) == 0 else { throw TestFailure.failed("hardlink fixture") }
            result = try await store.list(query: "")
            try check(result.unreadableCount == 1 && result.items.isEmpty, "record hardlink unreadable")
            try await rejects("hardlink removal") { try await store.remove(id: item.id) }
            try await rejects("hardlink save") { _ = try await store.save(capture: fixture(), summary: summary, language: "en") }
            try FileManager.default.removeItem(at: file)
            try FileManager.default.moveItem(at: held, to: file)
            guard chmod(file.path, 0o644) == 0 else { throw TestFailure.failed("chmod fixture") }
            result = try await store.list(query: "")
            try check(result.unreadableCount == 1, "public record unreadable")
            for id in ["../unrelated", "", String(repeating: "a", count: 64) + ".json", String(repeating: "A", count: 64)] {
                try await rejects("traversal/malformed remove") { try await store.remove(id: id) }
            }
            let lock = root.appendingPathComponent(".library.lock")
            try FileManager.default.removeItem(at: lock)
            try FileManager.default.createSymbolicLink(at: lock, withDestinationURL: file)
            try await rejects("symlink lock") { _ = try await store.save(capture: fixture("New"), summary: summary, language: "en") }
            try FileManager.default.removeItem(at: lock)
            guard chmod(file.path, 0o600) == 0, Darwin.link(file.path, lock.path) == 0 else { throw TestFailure.failed("lock hardlink fixture") }
            try await rejects("hardlink lock") { _ = try await store.save(capture: fixture("New"), summary: summary, language: "en") }
        }
        print("PASS unsafe root/ancestor/record/lock links, permissions and traversal rejection")
    }

    static func concurrencyAndLocking() async throws {
        try await withRoot { root in
            let ids = try await withThrowingTaskGroup(of: String.self) { group in
                for _ in 0..<20 {
                    group.addTask { try await ReaderLibraryStore(root: root).save(capture: fixture(), summary: summary, language: "en").id }
                }
                var ids: [String] = []
                for try await id in group { ids.append(id) }
                return ids
            }
            let store = ReaderLibraryStore(root: root)
            let result = try await store.list(query: "")
            try check(Set(ids).count == 1 && result.items.count == 1, "cross-store concurrent duplicate saves")
            let outcomes = await withTaskGroup(of: Bool.self) { group in
                for index in 0..<10 {
                    group.addTask {
                        do { _ = try await ReaderLibraryStore(root: root, maximumItems: 2).save(capture: fixture("Concurrent \(index)"), summary: summary, language: "en"); return true }
                        catch { return false }
                    }
                }
                var successes = 0
                for await saved in group { if saved { successes += 1 } }
                return successes
            }
            try check(outcomes == 1, "capacity protected against concurrent writers")
            let file = open(root.appendingPathComponent(".library.lock").path, O_RDWR | O_NOFOLLOW)
            guard file >= 0, flock(file, LOCK_EX | LOCK_NB) == 0 else { throw TestFailure.failed("held lock fixture") }
            defer { flock(file, LOCK_UN); close(file) }
            let started = ContinuousClock.now
            try await rejects("bounded lock wait") { _ = try await store.save(capture: fixture("Blocked"), summary: summary, language: "en") }
            let duration = started.duration(to: .now)
            try check(duration >= .milliseconds(400) && duration < .seconds(3), "short bounded lock duration")
            let pending = Task { try await store.save(capture: fixture("Cancelled"), summary: summary, language: "en") }
            try await Task.sleep(for: .milliseconds(30)); pending.cancel()
            do { _ = try await pending.value; throw TestFailure.failed("cancelled lock succeeded") }
            catch is CancellationError { assertions += 1 }
            let listWhileLocked = try await store.list(query: "")
            try check(listWhileLocked.items.count == 2, "listing remains available while locked")
        }
        print("PASS concurrent duplicates/capacity, bounded lock contention and cancellation")
    }

    static func lockRevalidation() async throws {
        for changeDirectory in [false, true] {
            try await withRoot { root in
                let store = ReaderLibraryStore(root: root)
                _ = try await store.save(capture: fixture(), summary: summary, language: "en")
                let lockURL = root.appendingPathComponent(".library.lock")
                let file = open(lockURL.path, O_RDWR | O_NOFOLLOW)
                guard file >= 0, flock(file, LOCK_EX | LOCK_NB) == 0 else { throw TestFailure.failed("held lock fixture") }
                defer { flock(file, LOCK_UN); close(file); _ = chmod(root.path, 0o700); _ = chmod(lockURL.path, 0o600) }
                let pending = Task { try await store.save(capture: fixture("Permission changed while waiting"), summary: summary, language: "en") }
                try await Task.sleep(for: .milliseconds(50))
                guard chmod(changeDirectory ? root.path : lockURL.path, changeDirectory ? 0o755 : 0o644) == 0 else { throw TestFailure.failed("change waiting permissions") }
                flock(file, LOCK_UN)
                try await rejects("revalidate permissions after lock wait") { _ = try await pending.value }
                try check(try names(root).filter { $0.hasSuffix(".json") }.count == 1, "unsafe wait does not publish")
            }
        }
        print("PASS directory and lock permissions revalidated after contention")
    }

    static func publicationFailure() async throws {
        try await withRoot { root in
            let store = ReaderLibraryStore(root: root)
            let existing = try await store.save(capture: fixture(), summary: summary, language: "en")
            let previous = try Data(contentsOf: recordURL(root, existing.id))
            var original = rlimit()
            guard getrlimit(RLIMIT_FSIZE, &original) == 0 else { throw TestFailure.failed("read file-size limit") }
            var limited = rlimit(rlim_cur: 64, rlim_max: original.rlim_max)
            let priorSignal = signal(SIGXFSZ, SIG_IGN)
            guard setrlimit(RLIMIT_FSIZE, &limited) == 0 else { throw TestFailure.failed("inject write failure") }
            defer { _ = setrlimit(RLIMIT_FSIZE, &original); _ = signal(SIGXFSZ, priorSignal) }
            try await rejects("partial publication write failure") { _ = try await store.save(capture: fixture("Failed publication"), summary: summary, language: "en") }
            try check(try Data(contentsOf: recordURL(root, existing.id)) == previous, "failed publication preserves prior bytes")
            try check(try names(root).filter { $0.hasSuffix(".json") }.count == 1, "failed publication did not publish")
            try check(try names(root).allSatisfy { !$0.hasPrefix(".write-") }, "failed publication cleans temporary")
            let reopened = try await ReaderLibraryStore(root: root).list(query: "")
            try check(reopened.items.count == 1 && reopened.items[0].id == existing.id, "prior record reopens after failure")
        }
        print("PASS real partial-write failure cleans temporary and preserves prior records")
    }

    static func enumerationLimit() async throws {
        try await withRoot { root in
            let store = ReaderLibraryStore(root: root)
            let item = try await store.save(capture: fixture(), summary: summary, language: "en")
            for index in 0..<1998 { try write(Data(), to: root.appendingPathComponent("unrelated-\(index)")) }
            let allowed = try await store.list(query: "")
            try check(allowed.items.count == 1, "2000 total directory entries allowed")
            try write(Data(), to: root.appendingPathComponent("one-more"))
            try await rejects("enumeration list bound") { _ = try await store.list(query: "") }
            try await rejects("enumeration save bound") { _ = try await store.save(capture: fixture("Another"), summary: summary, language: "en") }
            try await rejects("enumeration remove bound") { try await store.remove(id: item.id) }
            try check(try names(root).count == 2001, "overbound fails without deletion")
        }
        print("PASS bounded enumeration preserves all entries on failure")
    }
}
