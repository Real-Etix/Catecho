import AppKit
import SwiftUI
import Carbon
import Combine

private struct ReaderUnavailableProvider: ReaderSummarizing {
    func summarize(document: ReaderDocument, language: String) async throws -> ReaderSummary {
        throw ReaderError("Codex CLI was not found. Install it and sign in, then reopen Catecho. Expected ~/.local/bin/codex, /opt/homebrew/bin/codex or /usr/local/bin/codex.")
    }
}
@MainActor final class ReaderController: NSObject {
    let translation: ReaderTranslationModel
    private var translationPanel: NSPanel?
    private var admissionObservers: Set<AnyCancellable> = []
    private var pumpScheduled = false
    private var translationArrival = ReaderInboxArrival()
    let model: ReaderModel
    let library: ReaderLibraryModel
    let book: ReaderBookModel
    let books: ReaderBookLibraryModel
    let integrationEnabled: Bool
    private let syntheticCaptureEnabled: Bool
    private var panel: NSPanel?
    private var lastExternalPID: pid_t?
    private var activationObserver: NSObjectProtocol?
    private var timer: Timer?
    private let inbox: ReaderInbox?
    private var inboxArrival = ReaderInboxArrival()
    private var pendingArrivalReveal = false
    private let captureWork = ReaderOwnedWork()
    private let captureScreen: @MainActor () async throws -> ReaderCapture?
    private var captureID = UUID()
    private var capturing = false
    private var hotKey: EventHotKeyRef?
    private var hotKeyHandler: EventHandlerRef?
    override convenience init() {
        self.init(provider: nil)
    }
    init(provider: (any ReaderSummarizing)?,
         captureScreen: (@MainActor () async throws -> ReaderCapture?)? = nil,
         integrationEnabled: Bool = true,
         libraryStore: (any ReaderLibraryStoring)? = nil,
         bookExtractor: (any ReaderBookExtracting)? = nil,
         bookProvider: (any ReaderBookGenerating)? = nil,
         bookStore: (any ReaderBookStoring)? = nil,
         questionProvider: (any ReaderBookQuestionGenerating)? = nil,
         translationProvider: (any ReaderTranslating)? = nil,
         translationPreferences: (any ReaderTranslationPreferences)? = nil,
         translationInbox: ReaderInbox? = nil) {
        self.integrationEnabled = integrationEnabled
        self.syntheticCaptureEnabled = captureScreen != nil
        self.captureScreen = captureScreen ?? { try await ReaderNativeCapture.screenRegion() }
        self.inbox = translationInbox ?? (integrationEnabled ? ReaderInbox() : nil)
        if let libraryStore { library = ReaderLibraryModel(store: libraryStore) }
        else if integrationEnabled {
            let root = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/CatechoReader/Library", isDirectory: true)
            library = ReaderLibraryModel(store: ReaderLibraryStore(root: root))
        } else { library = ReaderLibraryModel(store: ReaderMemoryLibraryStore()) }
        if let bookStore { books = ReaderBookLibraryModel(store: bookStore) }
        else if integrationEnabled {
            let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/CatechoReader/Books", isDirectory: true)
            books = ReaderBookLibraryModel(store: ReaderBookStore(root: root))
        } else { books = ReaderBookLibraryModel(store: ReaderMemoryBookStore()) }
        let candidates = integrationEnabled ? [FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/codex").path, "/opt/homebrew/bin/codex", "/usr/local/bin/codex", "/Applications/Codex.app/Contents/Resources/codex"] : []
        if let provider { model = ReaderModel(provider: provider) }
        else if let path = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            model = ReaderModel(provider: ReaderCodex(executableURL: URL(fileURLWithPath: path), timeout: 90))
        } else { model = ReaderModel(provider: ReaderUnavailableProvider()) }
        let resolvedBookProvider: any ReaderBookGenerating
        if let bookProvider { resolvedBookProvider = bookProvider }
        else if let path = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            resolvedBookProvider = ReaderBookCodex(executableURL: URL(fileURLWithPath: path))
        } else { resolvedBookProvider = ReaderUnavailableBookProvider() }
        let resolvedQuestionProvider: any ReaderBookQuestionGenerating
        if let questionProvider { resolvedQuestionProvider = questionProvider }
        else if let path = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            resolvedQuestionProvider = ReaderBookQuestionCodex(executableURL: URL(fileURLWithPath: path))
        } else { resolvedQuestionProvider = ReaderUnavailableQuestionProvider() }
        book = ReaderBookModel(extractor: bookExtractor ?? ReaderBookImporter(executableURL: URL(fileURLWithPath: CommandLine.arguments[0])), provider: resolvedBookProvider, questionProvider: resolvedQuestionProvider)
        let resolvedTranslator: any ReaderTranslating
        if let translationProvider { resolvedTranslator = translationProvider }
        else if let path = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            resolvedTranslator = ReaderTranslationCodex(executableURL: URL(fileURLWithPath: path))
        } else { resolvedTranslator = ReaderUnavailableTranslationProvider() }
        translation = ReaderTranslationModel(provider: resolvedTranslator,
            preferences: translationPreferences ?? (integrationEnabled ? ReaderTranslationDefaults(.standard) : ReaderTranslationMemoryPreferences()))
        super.init()
        translation.stateDidChange = { [weak self] in self?.scheduleTranslationPump() }
        captureWork.pendingWorkDidChange = { [weak self] in self?.scheduleTranslationPump() }
        for publisher in [model.objectWillChange, book.objectWillChange, library.objectWillChange, books.objectWillChange] {
            publisher.sink { [weak self] _ in self?.scheduleTranslationPump() }.store(in: &admissionObservers)
        }
        guard integrationEnabled else { return }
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
        guard !captureWork.isShuttingDown else { return }
        ReaderMediaInput.ensureEditingMenu()
        if panel == nil {
            let panel = ReaderPanel(contentRect: CGRect(x: 0, y: 0, width: 470, height: 650), styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
            panel.title = "Catecho Reader"; panel.level = .floating
            panel.isReleasedWhenClosed = false; panel.hidesOnDeactivate = false
            panel.contentView = NSHostingView(rootView: ReaderWorkspaceView(reader: model, library: library, book: book, books: books, translation: translation,
                onBook: { [weak self] in self?.readBook() },
                onSelection: { [weak self] in self?.readSelection() }, onClipboard: { [weak self] in self?.readClipboard() },
                onScreen: { [weak self] in self?.readScreen() },
                onVideo: { [weak self] in self?.readVideo() }, onMediaFile: { [weak self] in self?.readMediaFile() }, onNext: { [weak self] in self?.next() },
                onCancel: { [weak self] in self?.cancel() }, onClose: { [weak self] in self?.hide() },
                onRetry: { [weak self] in self?.retryReading() },
                onSummarizeSelection: { [weak self] in self?.summarizeBookSelection() },
                onSummarizeBook: { [weak self] in self?.summarizeWholeBook() },
                onAskSelection: { [weak self] in self?.askBookSelection() },
                onAskBook: { [weak self] in self?.askWholeBook() },
                onOpenBook: { [weak self] item in self?.openSavedBook(item) ?? false }))
            panel.center(); self.panel = panel
        }
        panel?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    }
    func hide() { library.dismiss(); books.dismiss(); panel?.orderOut(nil) }
    var translationOwnsWork: Bool { translation.isBusy || translation.hasPendingWork }
    var isBookBusy: Bool { book.isBusy || book.hasPendingWork }
    var hasPendingCaptureWork: Bool { captureWork.hasPendingWork }
    private var canStartBookWork: Bool {
        !translationOwnsWork && !captureWork.isShuttingDown && !capturing && !captureWork.hasPendingWork && !model.isBusy && !model.hasPendingWork && !isBookBusy
    }
    func askBookSelection() {
        guard canStartBookWork else { return }; book.questions.ask()
    }
    func askWholeBook() {
        guard canStartBookWork, book.questions.bookPlan != nil else { return }; book.selectBook(); book.questions.ask()
    }
    func readBook() {
        guard integrationEnabled, canStartBookWork else { return }
        book.importBook(ReaderBookInput.choose())
    }
    func nextCapture() { next() }
    func retryReading() {
        guard !translationOwnsWork, !captureWork.isShuttingDown, !isBookBusy, !capturing, !model.isBusy else { return }
        model.retry()
    }
    func summarizeBookSelection() {
        guard canStartBookWork else { return }
        book.summarizeSelection()
    }
    func summarizeWholeBook() {
        guard canStartBookWork else { return }
        book.summarizeBook()
    }
    @discardableResult func openSavedBook(_ item: ReaderBookLibraryItem) -> Bool {
        guard canStartBookWork, !books.isBusy else { return false }
        return books.open(item, book: book)
    }
    var isKey: Bool { panel?.isKeyWindow == true }
    private func prepareCapture() { cancel(); library.dismiss(); model.notice = nil }
    func readSelection() {
        guard !translationOwnsWork, integrationEnabled, !isBookBusy, !captureWork.isShuttingDown else { return }
        prepareCapture()
        remember(NSWorkspace.shared.frontmostApplication)
        do { let capture = try ReaderNativeCapture.selection(pid: lastExternalPID); model.accept(capture) }
        catch { model.showError(error.localizedDescription) }
        show()
    }
    func readClipboard() {
        guard !translationOwnsWork, integrationEnabled, !isBookBusy, !captureWork.isShuttingDown else { return }
        prepareCapture()
        do { model.accept(try ReaderNativeCapture.clipboard()) }
        catch { model.showError(error.localizedDescription) }
        show()
    }
    func readVideo() {
        guard !translationOwnsWork, integrationEnabled, !isBookBusy, !captureWork.isShuttingDown, !model.isBusy, let value = ReaderMediaInput.videoLink() else { return }
        startMedia(ReaderMediaRequest(schemaVersion: 1, kind: "url", value: value))
    }
    func readMediaFile() {
        guard !translationOwnsWork, integrationEnabled, !isBookBusy, !captureWork.isShuttingDown, !model.isBusy, let url = ReaderMediaInput.localFile() else { return }
        startMedia(ReaderMediaRequest(schemaVersion: 1, kind: "file", value: url.path))
    }
    private func startMedia(_ request: ReaderMediaRequest) {
        prepareCapture()
        do {
            let request = try request.validated()
            model.readMedia(request, using: try ReaderMediaInput.reader())
        } catch { model.showError(error.localizedDescription) }
        show()
    }
    func readScreen() {
        guard !translationOwnsWork, (integrationEnabled || syntheticCaptureEnabled), !isBookBusy, !captureWork.isShuttingDown else { return }
        prepareCapture(); panel?.orderOut(nil)
        capturing = true
        let id = captureID
        let captureScreen = captureScreen
        captureWork.start { [weak self] in
            do {
                let capture = try await captureScreen()
                guard let self, self.captureID == id, !Task.isCancelled else { return }
                self.capturing = false
                if let capture { self.model.accept(capture); self.show() }
            } catch {
                guard let self, self.captureID == id, !Task.isCancelled else { return }
                self.capturing = false
                self.model.showError(error.localizedDescription); self.show()
            }
        }
    }
    func cancel() { captureID = UUID(); captureWork.cancel(); capturing = false; model.cancel() }
    private func pollInbox() {
        pollTranslationRequests()
        guard let inbox, !isBookBusy, !captureWork.isShuttingDown else { return }
        do {
            model.pendingCount = try inbox.pendingCount()
            if inboxArrival.observe(model.pendingCount) { pendingArrivalReveal = true }
            if !translationOwnsWork && !model.isBusy && !capturing && model.document == nil && model.pendingCount > 0 {
                pendingArrivalReveal = false; next()
            } else if pendingArrivalReveal && !capturing {
                pendingArrivalReveal = false; show()
            }
        } catch { model.notice = "A browser capture could not be opened: \(error.localizedDescription)" }
    }
    private func next() {
        guard !translationOwnsWork, let inbox, !isBookBusy, !captureWork.isShuttingDown, !model.isBusy && !capturing else { return }
        do {
            if let capture = try inbox.dequeue() { model.accept(capture); show() }
            model.pendingCount = try inbox.pendingCount()
            _ = inboxArrival.observe(model.pendingCount)
        } catch { model.notice = "A browser capture could not be opened: \(error.localizedDescription)"; show() }
    }
    func submitTranslation(_ selection: ReaderTranslationSelection) throws {
        do {
            guard !captureWork.isShuttingDown else { throw ReaderError("Catecho is closing. Reopen it before translating.") }
            try translation.enqueue(selection)
            pumpTranslations()
            if integrationEnabled { showTranslation() }
        } catch {
            translation.showError(error.localizedDescription)
            if integrationEnabled { showTranslation() }
            throw error
        }
    }
    func retryTranslation() {
        guard !translationOwnsWork, let selection = translation.document?.selection else { return }
        try? submitTranslation(selection)
    }
    func translateClipboard() {
        guard integrationEnabled, !captureWork.isShuttingDown else { return }
        do {
            guard let text = NSPasteboard.general.string(forType: .string) else { throw ReaderError("Copy some text first, then choose Translate Clipboard.") }
            try submitTranslation(.init(kind: .clipboard, title: "Copied text", text: text, sourceURL: nil))
        } catch { translation.showError(error.localizedDescription); showTranslation() }
    }
    func cancelTranslation() {
        if translationOwnsWork { translation.cancel() }
        else { clearWaitingTranslations() }
    }
    func clearWaitingTranslations() {
        translation.clearWaiting()
        guard let inbox else { return }
        // Snapshot a bounded lane count. Malformed requests are removed by the
        // inbox even when decode throws, so one bad entry cannot hide the rest.
        do {
            let count = try inbox.pendingTranslationCount()
            for _ in 0..<min(count, 1000) {
                do { _ = try inbox.dequeueTranslation() }
                catch { translation.showError(error.localizedDescription) }
            }
            translation.inboxPendingCount = try inbox.pendingTranslationCount()
        } catch { translation.showError(error.localizedDescription) }
    }
    private func scheduleTranslationPump() {
        guard !pumpScheduled, !captureWork.isShuttingDown else { return }
        pumpScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.pumpScheduled = false
            self.pumpTranslations()
            self.pollTranslationRequests()
        }
    }
    private func pumpTranslations() {
        guard !captureWork.isShuttingDown, !capturing, !captureWork.hasPendingWork,
              !model.isBusy, !model.hasPendingWork, !isBookBusy, !library.isBusy, !books.isBusy else { return }
        translation.startNext()
    }
    func pollTranslationRequests() {
        guard let inbox, !captureWork.isShuttingDown else { return }
        do {
            let count = try inbox.pendingTranslationCount()
            let arrived = translationArrival.observe(count)
            for _ in 0..<min(count, 1000) {
                guard translation.waiting.count < ReaderTranslationModel.maximumWaiting else { break }
                do {
                    if let selection = try inbox.dequeueTranslation() {
                        try translation.enqueue(selection)
                        pumpTranslations()
                    }
                } catch { translation.showError(error.localizedDescription) }
            }
            translation.inboxPendingCount = try inbox.pendingTranslationCount()
            _ = translationArrival.observe(translation.inboxPendingCount)
            if arrived && integrationEnabled { showTranslation() }
        } catch { translation.showError(error.localizedDescription) }
    }
    var isTranslationKey: Bool { translationPanel?.isKeyWindow == true }
    func showTranslation() {
        guard !captureWork.isShuttingDown else { return }
        ReaderMediaInput.ensureEditingMenu()
        if translationPanel == nil {
            let panel = ReaderPanel(contentRect: CGRect(x: 0, y: 0, width: 470, height: 650), styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
            panel.title = "Catecho · Detailed Translation"; panel.level = .floating
            panel.isReleasedWhenClosed = false; panel.hidesOnDeactivate = false
            panel.contentView = NSHostingView(rootView: ReaderTranslationView(model: translation,
                onTranslate: { [weak self] in self?.retryTranslation() },
                onClipboard: { [weak self] in self?.translateClipboard() },
                onCancel: { [weak self] in self?.cancelTranslation() },
                onClearWaiting: { [weak self] in self?.clearWaitingTranslations() },
                onClose: { [weak self] in self?.hideTranslation() }))
            panel.center(); translationPanel = panel
        }
        translationPanel?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    }
    func hideTranslation() { translationPanel?.orderOut(nil) }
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
        captureWork.beginShutdown()
        clearWaitingTranslations()
        translation.beginShutdown()
        model.beginShutdown()
        library.beginShutdown()
        book.beginShutdown()
        books.beginShutdown()
        captureWork.beginShutdown()
        cancel(); timer?.invalidate(); timer = nil
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        if let hotKey { UnregisterEventHotKey(hotKey) }; hotKey = nil
        if let hotKeyHandler { RemoveEventHandler(hotKeyHandler) }; hotKeyHandler = nil
    }
    func shutdown() async {
        stop()
        // Both sets are cancelled before suspending; awaiting yields the main
        // actor so capture/model continuations can finish without deadlocking.
        async let translationWork: Void = translation.shutdown()
        async let inference: Void = model.shutdown()
        async let libraryWork: Void = library.shutdown()
        async let bookWork: Void = book.shutdown()
        async let bookLibraryWork: Void = books.shutdown()
        await captureWork.shutdown()
        await translationWork
        await inference
        await libraryWork
        await bookWork
        await bookLibraryWork
    }
}
private final class ReaderPanel: NSPanel { override var canBecomeKey: Bool { true } }

private struct ReaderUnavailableBookProvider: ReaderBookGenerating {
    func summarize(prompt: ReaderBookPrompt, language: String) async throws -> ReaderSummary {
        throw ReaderError("Codex CLI was not found. Install it and sign in, then reopen Catecho.")
    }
}
