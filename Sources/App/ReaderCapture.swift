import AppKit
import ApplicationServices
import Vision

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
    static func clipboard() throws -> ReaderCapture {
        guard let text = NSPasteboard.general.string(forType: .string) else { throw ReaderError("The clipboard has no text. Copy an excerpt and try again.") }
        return try ReaderCapture(schemaVersion: 1, kind: .clipboard, title: "Copied text", text: text, sourceURL: nil).validated()
    }
    static func screenRegion() async throws -> ReaderCapture? {
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            throw ReaderError("Allow Catecho in System Settings → Privacy & Security → Screen Recording, then try Read Screen Area again.")
        }
        let job = ReaderRegionJob()
        return try await withTaskCancellationHandler {
            try await Task.detached { try job.run() }.value
        } onCancel: { job.cancel() }
    }
}
private final class ReaderRegionJob: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false
    func cancel() { lock.lock(); cancelled = true; let process = process; lock.unlock(); if process?.isRunning == true { process?.terminate() } }
    func run() throws -> ReaderCapture? {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent("CatechoRegion-" + UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: directory) }
        let image = directory.appendingPathComponent("region.png")
        let capture = Process()
        capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        capture.arguments = ["-i", "-s", "-x", image.path]
        capture.standardOutput = FileHandle.nullDevice; capture.standardError = FileHandle.nullDevice
        lock.lock()
        if cancelled { lock.unlock(); return nil }
        process = capture
        do { try capture.run() } catch { lock.unlock(); throw error }
        lock.unlock()
        capture.waitUntilExit()
        lock.lock(); let wasCancelled = cancelled; process = nil; lock.unlock()
        guard !wasCancelled, capture.terminationStatus == 0, fm.fileExists(atPath: image.path) else { return nil }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(url: image).perform([request])
        lock.lock(); let cancelledAfterOCR = cancelled; lock.unlock()
        guard !cancelledAfterOCR else { return nil }
        let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        guard !text.isEmpty else { throw ReaderError("No text was found in that screen area. Try a larger text region or Read Clipboard. Diagrams and images are not summarized.") }
        return try ReaderCapture(schemaVersion: 1, kind: .screen, title: "Screen area · local OCR", text: text, sourceURL: nil).validated()
    }
}
