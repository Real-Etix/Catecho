import AppKit
import UniformTypeIdentifiers

// All input is explicit; presenting or cancelling a dialog never starts work.
@MainActor enum ReaderMediaInput {
    static var setupCommand: String {
        let path = (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appendingPathComponent("setup-reader-media.sh").path
        return "bash '" + path.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
    }
    static func videoLink() -> String? {
        ensureEditingMenu()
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
    private static func ensureEditingMenu() {
        // This accessory app has no nib-provided main menu. Standard editing
        // shortcuts need menu actions routed to the active field editor.
        let menu = NSApp.mainMenu ?? NSMenu()
        let identifier = NSUserInterfaceItemIdentifier("Catecho.ReaderEditingMenu")
        guard !menu.items.contains(where: { $0.identifier == identifier }) else { return }
        if menu.items.isEmpty {
            let application = NSMenuItem()
            application.submenu = NSMenu(title: "Catecho")
            application.submenu?.addItem(withTitle: "Quit Catecho", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            menu.addItem(application)
        }
        let edit = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        edit.identifier = identifier
        let commands = NSMenu(title: "Edit")
        for (title, action, key) in [
            ("Cut", #selector(NSText.cut(_:)), "x"),
            ("Copy", #selector(NSText.copy(_:)), "c"),
            ("Paste", #selector(NSText.paste(_:)), "v"),
            ("Select All", #selector(NSText.selectAll(_:)), "a")
        ] {
            commands.addItem(withTitle: title, action: action, keyEquivalent: key)
        }
        edit.submenu = commands
        menu.addItem(edit)
        NSApp.mainMenu = menu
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
    static func reader() throws -> any ReaderMediaReading {
        let runtime = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/CatechoReader/MediaRuntime")
        let python = runtime.appendingPathComponent("venv/bin/python3")
        guard runtimeIsReady(runtime) else {
            throw ReaderError("Media transcription needs one-time setup. Run in Terminal:\n\n" + setupCommand)
        }
        guard let resource = Bundle.main.resourceURL else { throw ReaderError("Media worker resources are unavailable. Rebuild Catecho.") }
        let support = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/CatechoReader")
        return ReaderMediaFallback(
            publicReader: ReaderMediaProcess(pythonURL: python, workerURL: resource.appendingPathComponent("ReaderMedia/worker.py"), runtimeURL: runtime),
            chromeReader: ReaderBrowserVideo(supportRoot: support, launcher: { url in try await openChromeJob(url) }))
    }

    private static func openChromeJob(_ url: URL) async throws {
        guard url.scheme == "chrome-extension", url.path == "/video-job.html", url.query == nil,
              let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") else {
            throw ReaderError("Google Chrome is required for browser captions. Install Chrome and set up Read with Catecho, then retry.", code: "chrome_setup")
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        let gate = ReaderChromeLaunchGate()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard gate.install(continuation) else { return }
                NSWorkspace.shared.open([url], withApplicationAt: chrome, configuration: configuration) { _, error in
                    if error != nil {
                        gate.finish(.failure(ReaderError("Google Chrome could not open the caption job. Check Chrome and Read with Catecho setup, then retry.", code: "chrome_failed")))
                    } else { gate.finish(.success(())) }
                }
            }
        } onCancel: { gate.finish(.failure(CancellationError())) }
    }
}

// NSWorkspace cannot cancel an OS open request. Resume the owned Swift task on
// cancellation and ignore a late callback; an expired/removed request cannot be claimed.
private final class ReaderChromeLaunchGate: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var result: Result<Void, Error>?
    func install(_ value: CheckedContinuation<Void, Error>) -> Bool {
        lock.lock()
        if let result { lock.unlock(); value.resume(with:result); return false }
        continuation = value
        lock.unlock()
        return true
    }
    func finish(_ value: Result<Void, Error>) {
        lock.lock()
        guard result == nil else { lock.unlock(); return }
        result = value
        let waiting = continuation
        continuation = nil
        lock.unlock()
        waiting?.resume(with:value)
    }
}
