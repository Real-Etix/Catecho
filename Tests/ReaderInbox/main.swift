import Foundation

@main
struct ReaderInboxTests {
    static func expect(_ condition: Bool, _ message: String = "") { precondition(condition, message) }
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderInboxTests-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inbox = ReaderInbox(directory: directory)
        expect(try inbox.pendingCount() == 0)
        expect(try inbox.dequeue() == nil)
        let capture = ReaderCapture(schemaVersion: 1, kind: .page, title: "Fixture", text: "A source paragraph.", sourceURL: "https://example.com")
        let data = try JSONEncoder().encode(capture)
        let first = directory.appendingPathComponent("first.json"), second = directory.appendingPathComponent("second.json")
        try data.write(to: first)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-20)], ofItemAtPath: first.path)
        try data.write(to: second)
        expect(try inbox.pendingCount() == 2)
        expect(try inbox.dequeue()?.text == capture.text)
        precondition(!FileManager.default.fileExists(atPath: first.path))
        expect(try inbox.pendingCount() == 1)
        _ = try inbox.dequeue()
        print("PASS reader inbox consumes FIFO captures once")

        let bad = directory.appendingPathComponent("bad.json")
        try Data("invalid JSON".utf8).write(to: bad)
        do { _ = try inbox.dequeue(); fatalError("Malformed capture accepted") } catch {}
        precondition(!FileManager.default.fileExists(atPath: bad.path))
        try Data(repeating: 65, count: ReaderCapture.maximumTransportBytes + 1).write(to: bad)
        do { _ = try inbox.dequeue(); fatalError("Oversized capture accepted") } catch {}
        precondition(!FileManager.default.fileExists(atPath: bad.path))
        print("PASS reader inbox rejects and removes malformed/oversized requests")

        let outside = directory.appendingPathComponent("outside.txt")
        try data.write(to: outside)
        try FileManager.default.createSymbolicLink(at: bad, withDestinationURL: outside)
        do { _ = try inbox.dequeue(); fatalError("Symlink accepted") } catch {}
        precondition(FileManager.default.fileExists(atPath: outside.path))
        expect(try inbox.pendingCount() == 0)
        try data.write(to: first)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-90_000)], ofItemAtPath: first.path)
        expect(try inbox.dequeue() == nil, "Expired requests must not trigger model usage")
        print("PASS reader inbox ignores non-JSON files and discards stale captures without following symlinks")

        // Translation names select a separate lane; summary counts must ignore them.
        let translationURL = directory.appendingPathComponent("translation-fixture.json")
        let request = Data(#"{"type":"translation-request","schemaVersion":1,"selection":{"kind":"selection","title":"Fixture","text":"Selected words","sourceURL":"https://example.test/article"}}"#.utf8)
        try request.write(to: translationURL)
        expect(try inbox.pendingCount() == 0, "Summary count included a translation request")
        expect(try inbox.pendingTranslationCount() == 1)
        try data.write(to: first)
        expect(try inbox.pendingCount() == 1)
        expect(try inbox.dequeueTranslation()?.text == "Selected words")
        expect(try inbox.dequeueTranslation() == nil)
        expect(try inbox.pendingCount() == 1)
        expect(try inbox.dequeue()?.text == capture.text)
        expect(try inbox.dequeue() == nil)
        print("PASS reader inbox interleaves typed lanes and consumes each exactly once")

        // A directory may match either lane's filename pattern. Its children
        // must survive a read, and it must not block the next real request.
        for translation in [false, true] {
            let name = translation ? "translation-unrelated.json" : "unrelated.json"
            let folder = directory.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            let child = folder.appendingPathComponent("keep.txt")
            try data.write(to: child)
            if translation {
                try request.write(to: translationURL)
                expect(try inbox.pendingTranslationCount() == 1)
                expect(try inbox.dequeueTranslation()?.text == "Selected words")
                expect(try inbox.dequeueTranslation() == nil)
            } else {
                try data.write(to: first)
                expect(try inbox.pendingCount() == 1)
                expect(try inbox.dequeue()?.text == capture.text)
                expect(try inbox.dequeue() == nil)
            }
            expect(try Data(contentsOf: child) == data)
            try FileManager.default.removeItem(at: folder)
        }
        print("PASS reader inbox preserves JSON-named directories and consumes adjacent requests in both lanes")

        // Neither an incorrectly named request nor legacy-shaped extra fields can
        // cross a lane. Each malformed file is removed after its one attempt.
        func rejects(_ bytes: Data, at url: URL, translation: Bool) throws {
            try bytes.write(to: url)
            do {
                if translation { _ = try inbox.dequeueTranslation() }
                else { _ = try inbox.dequeue() }
                fatalError("Wrong or malformed lane accepted")
            } catch {}
            expect(!FileManager.default.fileExists(atPath: url.path))
        }
        try rejects(request, at: first, translation: false)
        try rejects(data, at: translationURL, translation: true)
        let disguised = Data(#"{"type":"translation-request","schemaVersion":1,"kind":"page","title":"Fixture","text":"Never summarize","selection":{"kind":"selection","title":"Fixture","text":"Only translate"}}"#.utf8)
        try rejects(disguised, at: first, translation: false)
        try rejects(Data("{}".utf8), at: translationURL, translation: true)
        try rejects(Data(repeating: 65, count: ReaderTranslationRequest.maximumEncodedBytes + 1), at: translationURL, translation: true)
        try request.write(to: translationURL)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-90_000)], ofItemAtPath: translationURL.path)
        expect(try inbox.dequeueTranslation() == nil)
        expect(!FileManager.default.fileExists(atPath: translationURL.path))
        try FileManager.default.createSymbolicLink(at: translationURL, withDestinationURL: outside)
        do { _ = try inbox.dequeueTranslation(); fatalError("Translation symlink accepted") } catch {}
        expect(FileManager.default.fileExists(atPath: outside.path))
        expect(try inbox.pendingTranslationCount() == 0)
        let literal = Data(#"{"type":"translation-request","schemaVersion":1,"selection":{"kind":"selection","title":"","text":"  code\r\n    words\r\n"}}"#.utf8)
        try literal.write(to: translationURL)
        expect(try inbox.dequeueTranslation()?.text == "  code\n    words\n")
        print("PASS reader inbox validates lane envelopes, removes invalid/expired translations, preserves whitespace and refuses symlinks")

        // Clearing snapshots filenames once: malformed/expired data and symlinks
        // are discarded without decoding or following their targets.
        try data.write(to: first)
        for index in 0..<1001 { try request.write(to: directory.appendingPathComponent("translation-clear-\(index).json")) }
        try Data("malformed".utf8).write(to: translationURL)
        let symlink = directory.appendingPathComponent("translation-link.json")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: outside)
        try inbox.discardPendingTranslations()
        expect(try inbox.pendingTranslationCount() == 0)
        expect(try inbox.pendingCount() == 1)
        expect(try Data(contentsOf: outside) == data, "Discard followed a symlink target")
        expect(try inbox.dequeue()?.text == capture.text)

        // A non-file name cannot be unlinked. Failure must not stop the rest of
        // the snapshot or recursively remove unrelated directory contents.
        let blocked = directory.appendingPathComponent("translation-directory.json")
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: false)
        try data.write(to: blocked.appendingPathComponent("keep.txt"))
        try request.write(to: translationURL)
        do { try inbox.discardPendingTranslations(); fatalError("Unlink failure hidden") }
        catch { expect(error.localizedDescription.contains("could not be cleared")) }
        expect(!FileManager.default.fileExists(atPath: translationURL.path))
        expect(FileManager.default.fileExists(atPath: blocked.appendingPathComponent("keep.txt").path))
        try FileManager.default.removeItem(at: blocked)
        // A writer publishes after the first snapshot file is deleted but before
        // the final one is removed. Its new filename must survive this clear.
        let sentinel = directory.appendingPathComponent("translation-race-first.json")
        let final = directory.appendingPathComponent("translation-race-last.json")
        let arrival = directory.appendingPathComponent("translation-arrival.json")
        try request.write(to: sentinel)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-60)], ofItemAtPath: sentinel.path)
        for index in 0..<4000 { try request.write(to: directory.appendingPathComponent("translation-race-\(index).json")) }
        try request.write(to: final)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: final.path)
        let ready = DispatchSemaphore(value: 0), finished = DispatchSemaphore(value: 0)
        let observed = directory.appendingPathComponent("race-observed.txt")
        DispatchQueue.global(qos: .userInitiated).async {
            ready.signal()
            let deadline = Date().addingTimeInterval(5)
            while FileManager.default.fileExists(atPath: sentinel.path) && Date() < deadline { Thread.sleep(forTimeInterval: 0.0001) }
            if !FileManager.default.fileExists(atPath: sentinel.path), FileManager.default.fileExists(atPath: final.path) {
                try? request.write(to: arrival)
                try? Data().write(to: observed)
            }
            finished.signal()
        }
        expect(ready.wait(timeout: .now() + 2) == .success)
        try inbox.discardPendingTranslations()
        expect(finished.wait(timeout: .now() + 5) == .success)
        expect(FileManager.default.fileExists(atPath: observed.path), "Fixture did not publish during snapshot clearing")
        expect(try inbox.pendingTranslationCount() == 1, "Snapshot clear consumed a later arrival")
        expect(try inbox.dequeueTranslation()?.text == "Selected words")
        print("PASS reader inbox clears the entire translation filename snapshot without decoding/following links, preserves summaries/later arrivals and continues after unlink failure")


    }
}
