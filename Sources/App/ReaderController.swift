import AppKit
import SwiftUI
import Carbon

private struct ReaderUnavailableProvider: ReaderSummarizing {
    func summarize(document: ReaderDocument, language: String) async throws -> ReaderSummary {
        throw ReaderError("Codex CLI was not found. Install it and sign in, then reopen Catecho. Expected ~/.local/bin/codex, /opt/homebrew/bin/codex or /usr/local/bin/codex.")
    }
}
@MainActor final class ReaderController: NSObject {
    let model: ReaderModel
    private var panel: NSPanel?
    private var lastExternalPID: pid_t?
    private var activationObserver: NSObjectProtocol?
    private var timer: Timer?
    private let inbox = ReaderInbox()
    private var inboxArrival = ReaderInboxArrival()
    private var pendingArrivalReveal = false
    private var captureTask: Task<Void, Never>?
    private var captureID = UUID()
    private var capturing = false
    private var hotKey: EventHotKeyRef?
    private var hotKeyHandler: EventHandlerRef?
    override init() {
        let candidates = [FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/codex").path, "/opt/homebrew/bin/codex", "/usr/local/bin/codex", "/Applications/Codex.app/Contents/Resources/codex"]
        if let path = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            model = ReaderModel(provider: ReaderCodex(executableURL: URL(fileURLWithPath: path), timeout: 90))
        } else { model = ReaderModel(provider: ReaderUnavailableProvider()) }
        super.init()
        remember(NSWorkspace.shared.frontmostApplication)
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] notification in
            MainActor.assumeIsolated { self?.remember(notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication) }
        }
        registerShortcut()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in Task { @MainActor in self?.pollInbox() } }
    }
    private func remember(_ app: NSRunningApplication?) {
        guard let app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        lastExternalPID = app.processIdentifier
    }
    func show() {
        if panel == nil {
            let panel = ReaderPanel(contentRect: CGRect(x: 0, y: 0, width: 470, height: 650), styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
            panel.title = "Catecho Reader"; panel.level = .floating
            panel.isReleasedWhenClosed = false; panel.hidesOnDeactivate = false
            panel.contentView = NSHostingView(rootView: ReaderView(model: model,
                onSelection: { [weak self] in self?.readSelection() }, onClipboard: { [weak self] in self?.readClipboard() },
                onScreen: { [weak self] in self?.readScreen() }, onNext: { [weak self] in self?.next() },
                onCancel: { [weak self] in self?.cancel() }, onClose: { [weak self] in self?.hide() }))
            panel.center(); self.panel = panel
        }
        panel?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    }
    func hide() { panel?.orderOut(nil) }
    var isKey: Bool { panel?.isKeyWindow == true }
    private func prepareCapture() { cancel(); model.notice = nil }
    func readSelection() {
        prepareCapture()
        remember(NSWorkspace.shared.frontmostApplication)
        do { let capture = try ReaderNativeCapture.selection(pid: lastExternalPID); model.accept(capture) }
        catch { model.showError(error.localizedDescription) }
        show()
    }
    func readClipboard() {
        prepareCapture()
        do { model.accept(try ReaderNativeCapture.clipboard()) }
        catch { model.showError(error.localizedDescription) }
        show()
    }
    func readScreen() {
        prepareCapture(); panel?.orderOut(nil)
        capturing = true
        let id = captureID
        captureTask = Task { [weak self] in
            do {
                let capture = try await ReaderNativeCapture.screenRegion()
                guard let self, self.captureID == id, !Task.isCancelled else { return }
                self.capturing = false; self.captureTask = nil
                if let capture { self.model.accept(capture); self.show() }
            } catch {
                guard let self, self.captureID == id, !Task.isCancelled else { return }
                self.capturing = false; self.captureTask = nil
                self.model.showError(error.localizedDescription); self.show()
            }
        }
    }
    func cancel() { captureID = UUID(); captureTask?.cancel(); captureTask = nil; capturing = false; model.cancel() }
    private func pollInbox() {
        do {
            model.pendingCount = try inbox.pendingCount()
            if inboxArrival.observe(model.pendingCount) { pendingArrivalReveal = true }
            if !model.isBusy && !capturing && model.document == nil && model.pendingCount > 0 {
                pendingArrivalReveal = false; next()
            } else if pendingArrivalReveal && !capturing {
                pendingArrivalReveal = false; show()
            }
        } catch { model.notice = "A browser capture could not be opened: \(error.localizedDescription)" }
    }
    private func next() {
        guard !model.isBusy && !capturing else { return }
        do {
            if let capture = try inbox.dequeue() { model.accept(capture); show() }
            model.pendingCount = try inbox.pendingCount()
            _ = inboxArrival.observe(model.pendingCount)
        } catch { model.notice = "A browser capture could not be opened: \(error.localizedDescription)"; show() }
    }
    private func registerShortcut() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        let handlerStatus = InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            MainActor.assumeIsolated { Unmanaged<ReaderController>.fromOpaque(context).takeUnretainedValue().readSelection() }
            return noErr
        }, 1, &type, context, &hotKeyHandler)
        let id = EventHotKeyID(signature: 0x43545244, id: 1)
        let status = handlerStatus == noErr ? RegisterEventHotKey(UInt32(kVK_ANSI_R), UInt32(cmdKey | optionKey), id, GetApplicationEventTarget(), 0, &hotKey) : handlerStatus
        if status != noErr { model.notice = "⌘⌥R is unavailable (code \(status)). Use Catecho’s menu → Read Selection, or free that shortcut and reopen Catecho." }
    }
    func stop() {
        cancel(); timer?.invalidate(); timer = nil
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        if let hotKey { UnregisterEventHotKey(hotKey) }; hotKey = nil
        if let hotKeyHandler { RemoveEventHandler(hotKeyHandler) }; hotKeyHandler = nil
    }
}
private final class ReaderPanel: NSPanel { override var canBecomeKey: Bool { true } }
