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
private func fixture(_ title: String = "Café · Algorithms 算法") -> ReaderBookDocument {
    ReaderBookDocument(schemaVersion: 1, format: .pdf, title: title,
        sections: [.init(id: 1, title: "Résumé · 二分查找"), .init(id: 2, title: "Trees")],
        units: [.init(id: 1, sectionID: 1, locator: "Page 1", pageNumber: 1),
                .init(id: 2, sectionID: 1, locator: "Page 2", pageNumber: 2),
                .init(id: 3, sectionID: 2, locator: "Page 3", pageNumber: 3)],
        sources: [.init(id: 1, unitID: 1, text: "def search(items):\n    # 二分查找\n    return midpoint\n"),
                  .init(id: 2, unitID: 3, text: "树的节点\n\n    visit(node)\n")])
}
private func result(_ document: ReaderBookDocument, language: String = "zh-Hans", units: [Int]? = nil, complete: Bool = false, text: String = "二分 search notes") throws -> ReaderBookResult {
    let selected = units ?? document.units.map(\.id)
    let plan = try ReaderBookPlan.make(document: document, unitIDs: selected)
    let chunks = (complete ? plan.chunks : Array(plan.chunks.prefix(1))).map {
        ReaderBookChunkResult(chunk: $0, summary: ReaderSummary(tldr: text,
            points: [.init(text: "Point " + text, sourceIDs: $0.sourceIDs)]))
    }
    let overview = complete ? ReaderSummary(tldr: "Overview " + text, points: [.init(text: "Overview point", sourceIDs: chunks.flatMap(\.chunk.sourceIDs))]) : nil
    return ReaderBookResult(schemaVersion: 1, documentID: document.id, unitIDs: selected, language: language, chunks: chunks, overview: overview)
}
private func withRoot(_ action: (URL) async throws -> Void) async throws {
    let root = URL(fileURLWithPath: "/private/tmp", isDirectory: true).appendingPathComponent("catecho-books-" + UUID().uuidString)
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
private func names(_ root: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: root.path) }
private func mode(_ url: URL) -> mode_t {
    var info = stat(); _ = lstat(url.path, &info); return info.st_mode & 0o7777
}

@main struct ReaderBookStoreTests {
    static func main() async throws {
        try await roundTrip()
        try await identitySearchAndSort()
        try await validationAndCorruption()
        try await limits()
        try await encodedRecordLimit()
        try await atomicNoReplace()
        try await unsafePaths()
        try await concurrencyAndLocking()
        try await lockRevalidation()
        try await publicationFailure()
        try await enumerationLimit()
        try await readingLibraryCompatibility()
        print("PASS reader books store: \(assertions) assertions; synthetic private temporary storage only")
    }
    static func roundTrip() async throws {
        try await withRoot { root in
            let store = ReaderBookStore(root: root)
            let empty = try await store.list(query: "")
            try check(empty.items.isEmpty && empty.unreadableCount == 0, "missing root lists empty")
            try check(!FileManager.default.fileExists(atPath: root.path), "listing must not create storage")
            let doc = fixture(), partial = try result(doc)
            let item = try await store.save(document: doc, result: partial)
            let reopened = try await ReaderBookStore(root: root).list(query: "二分")
            try check(reopened.items.first?.id == item.id, "round trip identity")
            let saved = reopened.items[0]
            try check(saved.document.sources.map(\.text) == doc.sources.map(\.text), "exact English/Chinese code whitespace")
            try check(saved.document.units.map(\.locator) == ["Page 1", "Page 2", "Page 3"] && saved.document.units.map(\.pageNumber) == [1, 2, 3], "unit metadata exact")
            try check(saved.document.sources.map(\.unitID) == [1, 3] && saved.document.unreadableUnitIDs == [2], "source membership and unreadable coverage")
            try check(saved.result.language == "zh-Hans" && !saved.result.isComplete && saved.result.chunks[0].summary.points[0].sourceIDs == [1], "partial/language/citations exact")
            let before = try Data(contentsOf: recordURL(root, item.id))
            let duplicate = try await ReaderBookStore(root: root).save(document: doc, result: partial)
            try check(duplicate.id == item.id && duplicate.savedAt == item.savedAt, "duplicate preserves date")
            try check(try Data(contentsOf: recordURL(root, item.id)) == before, "duplicate does not rewrite bytes")
            try check(mode(root) == 0o700 && mode(recordURL(root, item.id)) == 0o600, "private modes")
            let complete = try await store.save(document: doc, result: result(doc, complete: true))
            try check(complete.id != item.id && complete.result.isComplete, "complete result is distinct")
            try check(!String(decoding: before, as: UTF8.self).contains(root.path), "storage does not persist original filesystem paths")
            try await store.remove(id: item.id); try await store.remove(id: item.id)
            let remaining = try await store.list(query: "")
            try check(remaining.items.map(\.id) == [complete.id], "scoped idempotent remove")
        }
        print("PASS partial/complete round trip, exact bilingual source metadata, duplicate/date, private modes, scoped remove")
    }
    static func identitySearchAndSort() async throws {
        let doc = fixture(), notes = try result(doc, complete: true)
        let first = try ReaderBookLibraryItem(document: doc, result: notes, savedAt: Date(timeIntervalSince1970: 20))
        let otherDate = try ReaderBookLibraryItem(document: doc, result: notes, savedAt: Date(timeIntervalSince1970: 30))
        struct Identity: Encodable { let document: ReaderBookDocument; let result: ReaderBookResult }
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        let expected = SHA256.hash(data: try encoder.encode(Identity(document: doc, result: notes))).map { String(format: "%02x", $0) }.joined()
        try check(first.id == expected && otherDate.id == expected, "sorted-key SHA256 excludes savedAt")
        try await withRoot { root in
            try privateDirectory(root)
            let tiedDoc = fixture("Tied"), newestDoc = fixture("Newest")
            let tied = try ReaderBookLibraryItem(document: tiedDoc, result: result(tiedDoc), savedAt: first.savedAt)
            let newest = try ReaderBookLibraryItem(document: newestDoc, result: result(newestDoc), savedAt: Date(timeIntervalSince1970: 50))
            for item in [first, tied, newest] { try write(JSONEncoder().encode(item), to: recordURL(root, item.id)) }
            let store = ReaderBookStore(root: root)
            let all = try await store.list(query: "")
            try check(all.items.map(\.id) == [newest.id] + [first.id, tied.id].sorted(), "newest-first ID tie-break")
            for query in ["CAFE", "resume", "二分", "visit(node)", "point 二分", "overview point", "OVERVIEW 二分"] {
                let matches = try await store.list(query: query)
                try check(matches.items.contains(where: { $0.id == first.id }), "search all content fields " + query)
            }
            for language in ["source", "en", "zh-Hant"] {
                let variant = try await store.save(document: doc, result: result(doc, language: language, complete: true))
                try check(variant.id != first.id && variant.result.language == language, "language is identity " + language)
            }
            let scoped = try await store.save(document: doc, result: result(doc, units: [1], complete: true))
            let changed = try await store.save(document: doc, result: result(doc, complete: true, text: "Other notes"))
            try check(scoped.id != first.id && changed.id != first.id && scoped.id != changed.id, "scope/summary distinct")
        }
        print("PASS sorted-key identity, all searchable fields, Unicode folding, language/scope/summary variants and sorting")
    }

    static func validationAndCorruption() async throws {
        let doc = fixture(), notes = try result(doc)
        let item = try ReaderBookLibraryItem(document: doc, result: notes)
        for date in [Double.infinity, -Double.infinity, Double.nan] {
            try await rejects("nonfinite date") { _ = try ReaderBookLibraryItem(document: doc, result: notes, savedAt: Date(timeIntervalSinceReferenceDate: date)) }
        }
        let changes: [(String, (inout [String: Any]) -> Void)] = [
            ("schema", { $0["schemaVersion"] = 2 }),
            ("invalid id", { $0["id"] = "../bad" }),
            ("uppercase id", { $0["id"] = String(repeating: "A", count: 64) }),
            ("forged id", { $0["id"] = String(repeating: "0", count: 64) }),
            ("document metadata", { var d = $0["document"] as! [String: Any]; d["title"] = "Tampered"; $0["document"] = d }),
            ("document schema", { var d = $0["document"] as! [String: Any]; d["schemaVersion"] = 2; $0["document"] = d }),
            ("source membership", { var d = $0["document"] as! [String: Any]; var src = d["sources"] as! [[String: Any]]; src[0]["unitID"] = 99; d["sources"] = src; $0["document"] = d }),
            ("result schema", { var r = $0["result"] as! [String: Any]; r["schemaVersion"] = 2; $0["result"] = r }),
            ("result document", { var r = $0["result"] as! [String: Any]; r["documentID"] = "forged"; $0["result"] = r }),
            ("result language", { var r = $0["result"] as! [String: Any]; r["language"] = "fr"; $0["result"] = r }),
            ("result scope", { var r = $0["result"] as! [String: Any]; r["unitIDs"] = [3, 1]; $0["result"] = r }),
            ("empty progress", { var r = $0["result"] as! [String: Any]; r["chunks"] = []; $0["result"] = r }),
            ("forged citation", { var r = $0["result"] as! [String: Any]; var c = r["chunks"] as! [[String: Any]]; c[0]["summary"] = ["tldr": "Bad", "points": [["text": "Foreign source", "sourceIDs": [2]]]]; r["chunks"] = c; $0["result"] = r }),
            ("forged completion", { var r = $0["result"] as! [String: Any]; r["overview"] = ["tldr": "Bad", "points": [["text": "Incomplete overview", "sourceIDs": [1]]]]; $0["result"] = r })
        ]
        for (label, mutate) in changes {
            var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(item)) as! [String: Any]
            mutate(&object)
            let bad = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
            try await rejects("decoded " + label) { _ = try JSONDecoder().decode(ReaderBookLibraryItem.self, from: bad).validated() }
            try await withRoot { root in
                try privateDirectory(root); try write(bad, to: recordURL(root, item.id))
                let store = ReaderBookStore(root: root)
                let listing = try await store.list(query: "no-match")
                try check(listing.items.isEmpty && listing.unreadableCount == 1, "tampering is unreadable " + label)
                try await rejects("no overwrite " + label) { _ = try await store.save(document: doc, result: notes) }
                try check(try Data(contentsOf: recordURL(root, item.id)) == bad, "preserve tampering " + label)
            }
        }
        try await withRoot { root in
            try privateDirectory(root)
            let invalid = Data("{not-json".utf8)
            try write(invalid, to: recordURL(root, item.id))
            try write(JSONEncoder().encode(item), to: recordURL(root, String(repeating: "b", count: 64)))
            try write(Data("keep".utf8), to: root.appendingPathComponent("notes.json"))
            let store = ReaderBookStore(root: root)
            let listing = try await store.list(query: "")
            try check(listing.items.isEmpty && listing.unreadableCount == 2, "corrupt JSON and filename mismatch")
            for id in ["../notes", "notes", String(repeating: "A", count: 64)] {
                try await rejects("remove validates id") { try await store.remove(id: id) }
            }
            try await store.remove(id: item.id)
            try check(try Data(contentsOf: root.appendingPathComponent("notes.json")) == Data("keep".utf8), "remove preserves unrelated file")
        }
        print("PASS document/result/reference/schema/date/identity validation, unreadable reporting and byte preservation")
    }

    static func limits() async throws {
        let doc = fixture(), notes = try result(doc)
        let candidate = try ReaderBookLibraryItem(document: doc, result: notes)
        let data = try JSONEncoder().encode(candidate)
        try await withRoot { root in
            let store = ReaderBookStore(root: root, maximumItems: 1)
            let saved = try await store.save(document: doc, result: notes)
            _ = try await store.save(document: doc, result: notes)
            let second = fixture("Second")
            try await rejects("item capacity") { _ = try await store.save(document: second, result: result(second)) }
            try write(Data("bad".utf8), to: recordURL(root, saved.id))
            try await rejects("corrupt counts toward capacity") { _ = try await store.save(document: second, result: result(second)) }
        }
        try await withRoot { root in
            try privateDirectory(root)
            let corrupt = Data(repeating: 32, count: 200)
            try write(corrupt, to: recordURL(root, String(repeating: "d", count: 64)))
            try await rejects("corrupt aggregate bytes") { _ = try await ReaderBookStore(root: root, maximumBytes: data.count + 150).save(document: doc, result: notes) }
            let store = ReaderBookStore(root: root)
            let item = try await store.save(document: doc, result: notes)
            let actual = try Data(contentsOf: recordURL(root, item.id))
            for query in ["", "no-match"] {
                try await rejects("listing count budget") { _ = try await ReaderBookStore(root: root, maximumItems: 1).list(query: query) }
                try await rejects("listing bytes budget") { _ = try await ReaderBookStore(root: root, maximumBytes: actual.count + 199).list(query: query) }
            }
            let exact = try await ReaderBookStore(root: root, maximumItems: 2, maximumBytes: actual.count + 200).list(query: "")
            try check(exact.items.count == 1 && exact.unreadableCount == 1, "exact count/bytes accepts corrupt accounting")
            try check(try Data(contentsOf: recordURL(root, item.id)) == actual, "capacity failure preserves record")
            let oversized = try await ReaderBookStore(root: root, maximumRecordBytes: actual.count - 1).list(query: "")
            try check(oversized.items.isEmpty && oversized.unreadableCount == 2, "injected item read bound")
        }
        try await withRoot { root in
            try await rejects("injected item write bound") { _ = try await ReaderBookStore(root: root, maximumRecordBytes: 1).save(document: doc, result: notes) }
            try check(!FileManager.default.fileExists(atPath: root.path), "invalid record before root creation")
            try await rejects("aggregate write bound") { _ = try await ReaderBookStore(root: root, maximumBytes: 1).save(document: doc, result: notes) }
            try check(try names(root).allSatisfy { !$0.hasPrefix(".write-") && !$0.hasSuffix(".json") }, "rejection leaves no record/temp")
        }
        print("PASS item/count/aggregate bounds, exact listing budgets, corrupt accounting and nonmutating failures")
    }

    static func encodedRecordLimit() async throws {
        func largeDocument(_ tabs: Int) -> ReaderBookDocument {
            var sources: [ReaderBookSource] = [.init(id: 1, unitID: 1, text: "Readable selection.")]
            var remaining = tabs
            while remaining > 0 {
                let size = min(remaining, 8000)
                sources.append(.init(id: sources.count + 1, unitID: 2, text: String(repeating: "\t", count: size)))
                remaining -= size
            }
            return ReaderBookDocument(schemaVersion: 1, format: .pdf, title: "Large escaped synthetic code",
                sections: [.init(id: 1, title: "Code")],
                units: [.init(id: 1, sectionID: 1, locator: "Page 1", pageNumber: 1), .init(id: 2, sectionID: 1, locator: "Page 2", pageNumber: 2)], sources: sources)
        }
        // Fit the validated document just under its 16 MiB bound, then add a
        // useful selected-page result that makes the containing record too big.
        let target = ReaderBookDocument.maximumEncodedBytes - 512
        var tabs = 8_300_000
        for _ in 0..<4 {
            let size = try JSONEncoder().encode(largeDocument(tabs)).count
            tabs += (target - size) / 2
        }
        let doc = try largeDocument(tabs).validated()
        let notes = try result(doc, units: [1], complete: true, text: String(repeating: "n", count: 1800))
        try await rejects("16 MiB encoded item limit") { _ = try ReaderBookLibraryItem(document: doc, result: notes) }
        try await withRoot { root in
            try privateDirectory(root)
            let oversized = Data(repeating: 32, count: ReaderBookLibraryItem.maximumRecordBytes + 1)
            let file = recordURL(root, String(repeating: "f", count: 64))
            try write(oversized, to: file)
            let listing = try await ReaderBookStore(root: root).list(query: "")
            try check(listing.items.isEmpty && listing.unreadableCount == 1, "16 MiB disk read bound")
            try check(try Data(contentsOf: file).count == oversized.count, "oversized record preserved")
        }
        print("PASS actual 16 MiB item encoding and bounded disk read without truncation")
    }

    static func atomicNoReplace() async throws {
        try await withRoot { root in
            try privateDirectory(root)
            let failure = ReaderError("Synthetic private storage failure")
            let policy = ReaderPrivateRecordFiles.Policy(maximumRecordBytes: 1024, lockName: ".books.lock", unavailable: failure, invalid: failure, busy: failure)
            guard let directory = try ReaderPrivateRecordFiles.openRoot(root, create: false, policy: policy) else { throw TestFailure.failed("open fixture") }
            let lock = try await directory.lock(); defer { lock.release() }
            let name = String(repeating: "a", count: 64) + ".json"
            let sentinel = Data("unknown-schema sentinel".utf8)
            try write(sentinel, to: root.appendingPathComponent(name))
            try await rejects("atomic no replacement") { try directory.publish(Data("replacement".utf8), name: name) }
            try check(try Data(contentsOf: root.appendingPathComponent(name)) == sentinel, "late destination preserved")
            try check(try names(root).allSatisfy { !$0.hasPrefix(".write-") }, "no-replace failure cleans temporary")
        }
        print("PASS atomic exclusive publication preserves appeared destination and cleans temporary")
    }

    static func unsafePaths() async throws {
        let doc = fixture(), notes = try result(doc)
        try await withRoot { outer in
            try privateDirectory(outer)
            let target = outer.appendingPathComponent("target"); try privateDirectory(target)
            let traversal = URL(string: outer.absoluteString + "/target/../escape")!
            for root in [traversal, URL(string: "https://example.com/books")!, outer.appendingPathComponent("alias")] {
                if root.lastPathComponent == "alias" { try FileManager.default.createSymbolicLink(at: root, withDestinationURL: target) }
                try await rejects("unsafe root") { _ = try await ReaderBookStore(root: root).save(document: doc, result: notes) }
            }
            try await rejects("symlink ancestor") { _ = try await ReaderBookStore(root: outer.appendingPathComponent("alias/Books")).save(document: doc, result: notes) }
            guard chmod(target.path, 0o777) == 0 else { throw TestFailure.failed("unsafe ancestor chmod") }
            try await rejects("writable ancestor") { _ = try await ReaderBookStore(root: target.appendingPathComponent("Books")).save(document: doc, result: notes) }
            guard chmod(target.path, 0o755) == 0 else { throw TestFailure.failed("unsafe root chmod") }
            try await rejects("root permissions") { _ = try await ReaderBookStore(root: target).save(document: doc, result: notes) }
        }
        for kind in ["symlink", "hardlink", "mode", "fifo", "directory"] {
            try await withRoot { outer in
                try privateDirectory(outer)
                let root = outer.appendingPathComponent("Books"); try privateDirectory(root)
                let item = try ReaderBookLibraryItem(document: doc, result: notes)
                let file = recordURL(root, item.id), outside = outer.appendingPathComponent("sentinel")
                let original = try JSONEncoder().encode(item); try write(original, to: outside)
                switch kind {
                case "symlink": try FileManager.default.createSymbolicLink(at: file, withDestinationURL: outside)
                case "hardlink": guard link(outside.path, file.path) == 0 else { throw TestFailure.failed("fixture hardlink") }
                case "fifo": guard mkfifo(file.path, 0o600) == 0 else { throw TestFailure.failed("fixture fifo") }
                case "directory": try privateDirectory(file)
                default: try write(original, to: file); _ = chmod(file.path, 0o644)
                }
                let store = ReaderBookStore(root: root)
                let listing = try await store.list(query: "")
                try check(listing.items.isEmpty && listing.unreadableCount == 1, "unsafe record unreadable " + kind)
                try await rejects("unsafe duplicate " + kind) { _ = try await store.save(document: doc, result: notes) }
                try await rejects("unsafe remove " + kind) { try await store.remove(id: item.id) }
                let other = fixture("Other")
                try await rejects("unsafe entries count " + kind) { _ = try await ReaderBookStore(root: root, maximumItems: 1).save(document: other, result: result(other)) }
                try check(try Data(contentsOf: outside) == original, "outside file unchanged " + kind)
            }
        }
        try await withRoot { outer in
            try privateDirectory(outer)
            let root = outer.appendingPathComponent("Books"); try privateDirectory(root)
            let sentinel = outer.appendingPathComponent("sentinel"); try write(Data("keep".utf8), to: sentinel)
            try FileManager.default.createSymbolicLink(at: root.appendingPathComponent(".books.lock"), withDestinationURL: sentinel)
            try await rejects("unsafe lock") { _ = try await ReaderBookStore(root: root).save(document: doc, result: notes) }
            try check(try Data(contentsOf: sentinel) == Data("keep".utf8), "lock target unchanged")
        }
        print("PASS nofollow ancestors/roots/locks, private modes, single-link files and unsafe record capacity accounting")
    }

    static func concurrencyAndLocking() async throws {
        let doc = fixture(), notes = try result(doc)
        try await withRoot { root in
            let ids = try await withThrowingTaskGroup(of: String.self) { group in
                for _ in 0..<10 { group.addTask { try await ReaderBookStore(root: root).save(document: doc, result: notes).id } }
                var ids: [String] = []; for try await id in group { ids.append(id) }; return ids
            }
            let store = ReaderBookStore(root: root)
            let listing = try await store.list(query: "")
            try check(Set(ids).count == 1 && listing.items.count == 1, "concurrent duplicate saves")
            let successes = await withTaskGroup(of: Bool.self) { group in
                for index in 0..<10 {
                    group.addTask {
                        let other = fixture("Concurrent \(index)")
                        do { _ = try await ReaderBookStore(root: root, maximumItems: 2).save(document: other, result: result(other)); return true } catch { return false }
                    }
                }
                var successes = 0; for await saved in group { if saved { successes += 1 } }; return successes
            }
            try check(successes == 1, "capacity serialized across stores")
            let file = open(root.appendingPathComponent(".books.lock").path, O_RDWR | O_NOFOLLOW)
            guard file >= 0, flock(file, LOCK_EX | LOCK_NB) == 0 else { throw TestFailure.failed("held lock fixture") }
            defer { flock(file, LOCK_UN); close(file) }
            let start = ContinuousClock.now
            try await rejects("bounded lock wait") { _ = try await store.save(document: doc, result: notes) }
            try check(start.duration(to: .now) >= .milliseconds(400) && start.duration(to: .now) < .seconds(3), "bounded contention duration")
            let pending = Task { try await store.save(document: doc, result: notes) }
            try await Task.sleep(for: .milliseconds(30)); pending.cancel()
            do { _ = try await pending.value; throw TestFailure.failed("cancelled save succeeded") } catch is CancellationError { assertions += 1 }
            let unlockedListing = try await store.list(query: "")
            try check(unlockedListing.items.count == 2, "listing works during mutation lock")
        }
        print("PASS concurrent duplicate/count admission, bounded lock waits, cancellation and unlocked listing")
    }

    static func lockRevalidation() async throws {
        for change in ["root-mode", "lock-mode", "lock-inode", "root-inode"] {
            try await withRoot { outer in
                try privateDirectory(outer)
                let root = outer.appendingPathComponent("Books"), doc = fixture()
                let store = ReaderBookStore(root: root)
                _ = try await store.save(document: doc, result: result(doc))
                let lockURL = root.appendingPathComponent(".books.lock")
                let file = open(lockURL.path, O_RDWR | O_NOFOLLOW)
                guard file >= 0, flock(file, LOCK_EX | LOCK_NB) == 0 else { throw TestFailure.failed("held lock fixture") }
                defer { flock(file, LOCK_UN); close(file); _ = chmod(root.path, 0o700); _ = chmod(lockURL.path, 0o600) }
                let other = fixture("Waiting")
                let pending = Task { try await store.save(document: other, result: result(other)) }
                try await Task.sleep(for: .milliseconds(50))
                switch change {
                case "root-mode": _ = chmod(root.path, 0o755)
                case "lock-mode": _ = chmod(lockURL.path, 0o644)
                case "lock-inode": try FileManager.default.moveItem(at: lockURL, to: root.appendingPathComponent("old-lock")); try write(Data(), to: lockURL)
                default: try FileManager.default.moveItem(at: root, to: outer.appendingPathComponent("old-root")); try privateDirectory(root)
                }
                flock(file, LOCK_UN)
                try await rejects("revalidate " + change) { _ = try await pending.value }
                let recordCounts = try FileManager.default.subpathsOfDirectory(atPath: outer.path).filter { $0.hasSuffix(".json") }.count
                try check(recordCounts == 1, "unsafe waiting save does not publish " + change)
            }
        }
        print("PASS root/lock permissions and inode revalidation after contention")
    }

    static func publicationFailure() async throws {
        let doc = fixture()
        try await withRoot { root in
            let store = ReaderBookStore(root: root)
            let existing = try await store.save(document: doc, result: result(doc))
            let previous = try Data(contentsOf: recordURL(root, existing.id))
            var original = rlimit()
            guard getrlimit(RLIMIT_FSIZE, &original) == 0 else { throw TestFailure.failed("read file-size limit") }
            var limited = rlimit(rlim_cur: 64, rlim_max: original.rlim_max)
            let priorSignal = signal(SIGXFSZ, SIG_IGN)
            guard setrlimit(RLIMIT_FSIZE, &limited) == 0 else { throw TestFailure.failed("inject write failure") }
            defer { _ = setrlimit(RLIMIT_FSIZE, &original); _ = signal(SIGXFSZ, priorSignal) }
            let other = fixture("Failed publication")
            try await rejects("partial publication") { _ = try await store.save(document: other, result: result(other)) }
            try check(try Data(contentsOf: recordURL(root, existing.id)) == previous, "prior bytes preserved")
            try check(try names(root).filter { $0.hasSuffix(".json") }.count == 1, "no failed publication")
            try check(try names(root).allSatisfy { !$0.hasPrefix(".write-") }, "failed publication temporary cleanup")
            let reopened = try await store.list(query: "")
            try check(reopened.items.map(\.id) == [existing.id], "previous record reopens")
        }
        print("PASS real partial-write failure, temporary cleanup and prior bytes preserved")
    }

    static func enumerationLimit() async throws {
        let doc = fixture()
        try await withRoot { root in
            let store = ReaderBookStore(root: root), notes = try result(doc)
            let item = try await store.save(document: doc, result: notes)
            for index in 0..<1998 { try write(Data(), to: root.appendingPathComponent("unrelated-\(index)")) }
            let allowed = try await store.list(query: "")
            try check(allowed.items.count == 1, "2000 total entries allowed")
            try write(Data(), to: root.appendingPathComponent("one-more"))
            try await rejects("enumeration list") { _ = try await store.list(query: "") }
            try await rejects("enumeration save") { _ = try await store.save(document: doc, result: notes) }
            try await rejects("enumeration remove") { try await store.remove(id: item.id) }
            try check(try names(root).count == 2001, "enumeration failure preserves all entries")
        }
        print("PASS bounded 2000-entry enumeration and failure preservation")
    }

    static func readingLibraryCompatibility() async throws {
        try await withRoot { outer in
            try privateDirectory(outer)
            let readings = outer.appendingPathComponent("Library"), books = outer.appendingPathComponent("Books")
            let capture = ReaderCapture(schemaVersion: 1, kind: .clipboard, title: "Existing synthetic reading", text: "二分 search.", sourceURL: nil)
            let summary = ReaderSummary(tldr: "Existing summary", points: [.init(text: "Existing point", sourceIDs: [1])])
            let oldItem = try ReaderLibraryItem(capture: capture, summary: summary, language: "en", savedAt: Date(timeIntervalSince1970: 20))
            try privateDirectory(readings)
            let original = try JSONEncoder().encode(oldItem)
            try write(original, to: recordURL(readings, oldItem.id))
            let doc = fixture(), store = ReaderBookStore(root: books)
            let book = try await store.save(document: doc, result: result(doc))
            try await store.remove(id: book.id)
            let reopened = try await ReaderLibraryStore(root: readings).list(query: "二分")
            let duplicate = try await ReaderLibraryStore(root: readings).save(capture: capture, summary: summary, language: "en")
            try check(reopened.items.first?.id == oldItem.id && duplicate.savedAt == oldItem.savedAt, "existing schema/date reopens")
            try check(try Data(contentsOf: recordURL(readings, oldItem.id)) == original, "reading record bytes unchanged by both stores")
        }
        print("PASS existing reading schema/date and byte-for-byte compatibility in separate private stores")
    }
}
