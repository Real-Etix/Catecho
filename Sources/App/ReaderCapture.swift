import AppKit
import ApplicationServices
import Darwin

@MainActor enum ReaderNativeCapture {
    static func selection(pid: pid_t?) throws -> ReaderCapture {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options) else {
            throw ReaderError("Allow Catecho in System Settings → Privacy & Security → Accessibility, then try again. Or copy the text and choose Read Clipboard.")
        }
        guard let pid, pid != ProcessInfo.processInfo.processIdentifier else {
            throw ReaderError("Select text in another app, then choose Read Selection. Or copy it and choose Read Clipboard.")
        }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else {
            throw ReaderError("This app does not expose selected text. Copy the text, then choose Read Clipboard.")
        }
        let element = unsafeBitCast(focused, to: AXUIElement.self)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &value) == .success,
              let text = value as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ReaderError("No accessible selection was found. Select some text or copy it, then choose Read Clipboard.")
        }
        let title = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "Selected text"
        return try ReaderCapture(schemaVersion: 1, kind: .selection, title: title, text: text, sourceURL: nil).validated()
    }
    static func clipboard(from pasteboard: NSPasteboard = .general) throws -> ReaderCapture {
        guard let text = pasteboard.string(forType: .string) else { throw ReaderError("The clipboard has no text. Copy an excerpt and try again.") }
        return try ReaderCapture(schemaVersion: 1, kind: .clipboard, title: "Copied text", text: text, sourceURL: nil).validated()
    }
    static func screenRegion(executableURL: URL = URL(fileURLWithPath: "/usr/sbin/screencapture"),
                             requiresPermission: Bool = true,
                             ocrExecutableURL: URL = Bundle.main.executableURL!) async throws -> ReaderCapture? {
        try Task.checkCancellation()
        guard !requiresPermission || CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            throw ReaderError("Allow Catecho in System Settings → Privacy & Security → Screen Recording, then try Read Screen Area again.")
        }
        let job = ReaderRegionJob(executableURL: executableURL, ocrExecutableURL: ocrExecutableURL)
        return try await withTaskCancellationHandler {
            try await Task.detached { try job.run() }.value
        } onCancel: { job.cancel() }
    }
}
private final class ReaderRegionJob: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private let executableURL: URL
    private let ocrExecutableURL: URL
    init(executableURL: URL, ocrExecutableURL: URL) {
        self.executableURL = executableURL; self.ocrExecutableURL = ocrExecutableURL
    }
    func cancel() { lock.lock(); cancelled = true; lock.unlock() }
    private var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
    func run() throws -> ReaderCapture? {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent("CatechoRegion-" + UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: directory) }
        let image = directory.appendingPathComponent("region.png")
        guard try runProcess(executableURL, arguments: [executableURL.path, "-i", "-s", "-x", image.path], directory: directory, timeout: 120, nonzeroIsCancellation: true),
              !isCancelled, fm.fileExists(atPath: image.path) else { return nil }
        let output = directory.appendingPathComponent("ocr.txt")
        guard try runProcess(ocrExecutableURL, arguments: [ocrExecutableURL.path, "--reader-ocr", image.path, output.path], directory: directory, timeout: 30),
              !isCancelled else { return nil }
        let handle = try FileHandle(forReadingFrom: output)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: 256 * 1024 + 1) ?? Data()
        guard data.count <= 256 * 1024, let text = String(data: data, encoding: .utf8) else {
            throw ReaderError("Screen OCR exceeded the text limit.")
        }
        return try ReaderCapture(schemaVersion: 1, kind: .screen, title: "Screen area · local OCR", text: text, sourceURL: nil).validated()
    }
    // Each stage owns a separate atomically created process group. TERM gets a
    // 100ms grace period, then KILL and reap run before returning to the owner.
    private func runProcess(_ executableURL: URL, arguments: [String], directory: URL, timeout: TimeInterval, nonzeroIsCancellation: Bool = false) throws -> Bool {
        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        func checked(_ value: Int32) throws {
            if value != 0 { throw POSIXError(POSIXErrorCode(rawValue: value) ?? .EIO) }
        }
        try checked(posix_spawn_file_actions_init(&actions))
        defer { posix_spawn_file_actions_destroy(&actions) }
        try checked(posix_spawnattr_init(&attributes))
        defer { posix_spawnattr_destroy(&attributes) }
        try checked(posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP)))
        try checked(posix_spawnattr_setpgroup(&attributes, 0))
        try checked(posix_spawn_file_actions_addchdir_np(&actions, directory.path))
        for fd in [STDIN_FILENO, STDOUT_FILENO, STDERR_FILENO] {
            try checked(posix_spawn_file_actions_addopen(&actions, fd, "/dev/null", O_RDWR, 0))
        }
        let argv = arguments.map { strdup($0) } + [nil]
        let envp = ProcessInfo.processInfo.environment.map { strdup($0.key + "=" + $0.value) } + [nil]
        defer { envp.forEach { free($0) } }
        defer { argv.forEach { free($0) } }
        // Cancellation before launch cannot start a capture. If cancellation races
        // this check, the polling owner still kills/reaps the newly created group.
        guard !isCancelled else { return false }
        var pid: pid_t = 0
        try argv.withUnsafeBufferPointer { argvBuffer in
            try envp.withUnsafeBufferPointer { envBuffer in
                try checked(posix_spawn(&pid, executableURL.path, &actions, &attributes,
                                        UnsafeMutablePointer(mutating: argvBuffer.baseAddress!),
                                        UnsafeMutablePointer(mutating: envBuffer.baseAddress!)))
            }
        }
        var status: Int32 = 0
        var reaped = false
        defer {
            kill(-pid, SIGTERM)
            usleep(100_000)
            kill(-pid, SIGKILL)
            if !reaped { while waitpid(pid, &status, 0) == -1 && errno == EINTR {} }
        }
        let started = DispatchTime.now().uptimeNanoseconds
        while true {
            if isCancelled { return false }
            // A forgotten rectangle selector must never keep owned work forever.
            if Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000_000 > timeout {
                throw ReaderError("Screen capture or OCR timed out. Try again.")
            }
            let waited = waitpid(pid, &status, WNOHANG)
            if waited == pid { reaped = true; break }
            if waited == -1 && errno != EINTR { throw ReaderError("Unable to wait for screen capture.") }
            usleep(20_000)
        }
        if isCancelled { return false }
        guard status == 0 else {
            if nonzeroIsCancellation { return false }
            throw ReaderError("Screen OCR failed. Try again.")
        }
        return true
    }
}
