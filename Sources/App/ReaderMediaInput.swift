import AppKit
import UniformTypeIdentifiers

// All input is explicit; presenting or cancelling a dialog never starts work.
@MainActor enum ReaderMediaInput {
    static var setupCommand: String {
        let path = (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appendingPathComponent("setup-reader-media.sh").path
        return "bash '" + path.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
    }
    static func videoLink() -> String? {
        let alert = NSAlert()
        alert.messageText = "Read a video link"
        alert.informativeText = "Paste a full HTTPS YouTube or Bilibili BV video link. Only captions or speech are read; visual frames are excluded."
        alert.addButton(withTitle: "Read transcript"); alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 380, height: 28))
        field.placeholderString = "https://www.youtube.com/watch?v=…"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        return alert.runModal() == .alertFirstButtonReturn ? field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) : nil
    }
    static func localFile() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Read local audio or video"
        panel.prompt = "Read transcript"
        panel.allowedContentTypes = [.audio, .movie]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        return panel.runModal() == .OK ? panel.url : nil
    }
    static func runtimeIsReady(_ runtime: URL) -> Bool {
        FileManager.default.isExecutableFile(atPath: runtime.appendingPathComponent("venv/bin/python3").path)
            && (try? runtime.appendingPathComponent("config.json").resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }
    static func reader() throws -> ReaderMediaProcess {
        let runtime = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/CatechoReader/MediaRuntime")
        let python = runtime.appendingPathComponent("venv/bin/python3")
        guard runtimeIsReady(runtime) else {
            throw ReaderError("Media transcription needs one-time setup. Run in Terminal:\n\n" + setupCommand)
        }
        guard let resource = Bundle.main.resourceURL else { throw ReaderError("Media worker resources are unavailable. Rebuild Catecho.") }
        return ReaderMediaProcess(pythonURL: python, workerURL: resource.appendingPathComponent("ReaderMedia/worker.py"), runtimeURL: runtime)
    }
}
