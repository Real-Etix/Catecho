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


    }
}
