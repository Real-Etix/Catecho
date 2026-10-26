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
    }
}
