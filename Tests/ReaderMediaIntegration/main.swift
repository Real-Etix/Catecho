import Foundation
@main struct MediaIntegration {
    static func main() async throws {
        let args = CommandLine.arguments
        guard args.count >= 4 else { fatalError("audio runtime worker [codex]") }
        let runtime = URL(fileURLWithPath: args[2])
        let media = ReaderMediaProcess(pythonURL: runtime.appendingPathComponent("venv/bin/python3"), workerURL: URL(fileURLWithPath: args[3]), runtimeURL: runtime, timeout: 180)
        let capture = try await media.read(ReaderMediaRequest(schemaVersion: 1, kind: "file", value: args[1]))
        guard capture.kind == .transcript, capture.sourceURL == nil, capture.text.lowercased().contains("binary"), capture.title.contains("local transcription") else { fatalError("Generated speech transcript contract") }
        let document = try ReaderDocument(capture: capture)
        guard document.passages.first?.text.hasPrefix("[00:00:") == true else { fatalError("Missing timestamp") }
        print("PASS real Swift adapter → media worker → local ASR → validated timestamped document")
        if args.count == 5 {
            let summary = try await ReaderCodex(executableURL: URL(fileURLWithPath: args[4])).summarize(document: document, language: "en")
            try summary.validate(document: document)
            guard summary.tldr.lowercased().contains("search") else { fatalError("Generated speech summary lost topic") }
            print("PASS real Codex → English TLDR with valid transcript citations")
        }
    }
}
