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
    let detachedReceipts = ReaderDetachedReceipts()
    let translation: ReaderTranslationModel
    private var admissionObservers: Set<AnyCancellable> = []
    private var pumpScheduled = false
    private var translationArrival = ReaderInboxArrival()
    let model: ReaderModel
    let presentation: ReaderPresentationModel
    let workspace: ReaderWorkspaceState
    let sampleTextCapture: ((ReaderCapture.Kind) -> ReaderCapture)?
    private let sampleMedia: (any ReaderMediaReading)?
    weak var radioPanel: NSPanel?
    private weak var hiddenCapturePanel: NSPanel?
    private var revealCaptureResult = false
    var requestReveal: (@MainActor () -> Void)?
    var radioFrame: (@MainActor () -> CGRect?)?
    var localize: (String) -> String = { $0 } { didSet { workspace.localizationDidChange() } }
    private var revealedPrintRevision: UInt64 = 0
    let library: ReaderLibraryModel
    let book: ReaderBookModel
    let books: ReaderBookLibraryModel
    let liveInputPreview: Bool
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
    private var capturing = false { didSet { publishCaptureState() } }
    private var hotKey: EventHotKeyRef?
    private var hotKeyHandler: EventHandlerRef?
    override convenience init() {
        self.init(provider: nil)
    }
    init(provider: (any ReaderSummarizing)?,
         captureScreen: (@MainActor () async throws -> ReaderCapture?)? = nil,
         sampleTextCapture: ((ReaderCapture.Kind) -> ReaderCapture)? = nil, sampleMedia: (any ReaderMediaReading)? = nil,
         integrationEnabled: Bool = true, liveInputPreview: Bool = false,
         libraryStore: (any ReaderLibraryStoring)? = nil,
         bookExtractor: (any ReaderBookExtracting)? = nil,
         bookProvider: (any ReaderBookGenerating)? = nil,
         bookStore: (any ReaderBookStoring)? = nil,
         questionProvider: (any ReaderBookQuestionGenerating)? = nil,
         translationProvider: (any ReaderTranslating)? = nil,
         translationPreferences: (any ReaderTranslationPreferences)? = nil,
         translationInbox: ReaderInbox? = nil, registerGlobalShortcut: Bool = true) {
        self.sampleTextCapture = sampleTextCapture
        self.sampleMedia = sampleMedia
        self.liveInputPreview = liveInputPreview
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
        let candidates = integrationEnabled || liveInputPreview ? [FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/codex").path, "/opt/homebrew/bin/codex", "/usr/local/bin/codex", "/Applications/Codex.app/Contents/Resources/codex"] : []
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
        presentation = ReaderPresentationModel(reader: model, book: book, translation: translation)
        workspace = ReaderWorkspaceState(presentation: presentation, reader: model, library: library, book: book, books: books, translation: translation)
        super.init()
        presentation.presentationDidChange = { [weak self] in
            guard let self, self.presentation.printRevision != self.revealedPrintRevision else { return }
            self.revealedPrintRevision = self.presentation.printRevision
            self.requestReveal?()
        }
        translation.stateDidChange = { [weak self] in self?.scheduleTranslationPump() }
        captureWork.pendingWorkDidChange = { [weak self] in
            guard let self else { return }
            if !self.captureWork.hasPendingWork {
                if !self.captureWork.isShuttingDown { self.hiddenCapturePanel?.orderFrontRegardless() }
                self.hiddenCapturePanel = nil
                if self.revealCaptureResult && !self.captureWork.isShuttingDown { self.revealReading() }
                self.revealCaptureResult = false
            }
            self.publishCaptureState(); self.scheduleTranslationPump()
        }
        for publisher in [model.objectWillChange, book.objectWillChange, library.objectWillChange, books.objectWillChange] {
            publisher.sink { [weak self] _ in self?.scheduleTranslationPump() }.store(in: &admissionObservers)
        }
        guard integrationEnabled else { return }
        remember(NSWorkspace.shared.frontmostApplication)
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] notification in
            MainActor.assumeIsolated { self?.remember(notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication) }
        }
        if registerGlobalShortcut { registerShortcut() }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in Task { @MainActor in self?.pollInbox() } }
    }
    private func remember(_ app: NSRunningApplication?) {
        guard let app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        lastExternalPID = app.processIdentifier
    }
    func show() {
        if let requestReveal, presentation.receipt == nil, workspace.operationDestination == nil {
            closeWorkspace()
            requestReveal()
        } else { showExpanded(destination: .summary) }
    }
    func showExpanded(destination: ReaderPresentationModel.Destination) {
        guard !captureWork.isShuttingDown else { return }
        if destination == .library { workspace.showLibrary() } else { workspace.navigate(destination) }; revealExpanded()
    }
    func showLibrary() {
        guard !captureWork.isShuttingDown else { return }
        workspace.showLibrary(); revealExpanded()
    }
    func expandReceipt(_ snapshot: ReaderReceiptSnapshot? = nil, sourceID: Int? = nil) {
        guard !captureWork.isShuttingDown else { return }
        presentation.expandReceipt(snapshot)
        if let sourceID { presentation.focusSource(sourceID) }
        revealReceiptDetail()
    }
    private func revealReceiptDetail() {
        if let requestReveal {
            presentation.showsWorkspaceInRadio = false
            hide()
            requestReveal()
        } else { revealExpanded() }
    }
    func detachReceipt(_ snapshot: ReaderReceiptSnapshot, layout: ReaderReceiptLayout, screenFrame: CGRect? = nil) {
        guard !captureWork.isShuttingDown else { return }
        let radio = radioFrame?() ?? layout.presentationFrame
        let paper = screenFrame ?? CGRect(x: radio.minX + layout.clipFrame.minX,
            y: radio.maxY - layout.clipFrame.maxY, width: layout.clipFrame.width, height: layout.clipFrame.height)
        detachedReceipts.detach(snapshot, layout: layout, screenFrame: paper, controller: self)
    }
    func copyReceipt(_ snapshot: ReaderReceiptSnapshot? = nil) {
        guard let snapshot = snapshot ?? presentation.receipt else { return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(snapshot.copyText, forType: .string)
    }
    func saveReceipt(_ snapshot: ReaderReceiptSnapshot? = nil) {
        guard !captureWork.isShuttingDown, let snapshot = snapshot ?? presentation.receipt, let payload = snapshot.savePayload else { return }
        switch payload {
        case .reading(let capture, let summary, let language):
            guard !library.isBusy else { return }; workspace.recordSave(of: snapshot)
            library.save(capture: capture, summary: summary, language: language)
        case .book(let document, let result):
            guard !books.isBusy else { return }; workspace.recordSave(of: snapshot)
            books.save(document: document, result: result)
        }
    }
    @discardableResult func openSavedReading(_ item: ReaderLibraryItem) -> Bool {
        guard canStartBookWork, !library.isBusy, library.open(item, reader: model) else { return false }
        presentation.presentRestoredReading(item)
        if requestReveal != nil { revealReceiptDetail() }
        return true
    }
    func closeWorkspace() {
        presentation.showsWorkspaceInRadio = false
        workspace.navigate(workspace.operationDestination ?? (presentation.destination == .library ? .summary : presentation.destination))
        hide()
    }
    func workspaceView(inRadio: Bool) -> ReaderWorkspaceView {
        ReaderWorkspaceView(reader: model, library: library, book: book, books: books, translation: translation, presentation: presentation, state: workspace,
            localize: { [weak self] in self?.localize($0) ?? $0 },
            onBook: { [weak self] in self?.readBook() },
            onSelection: { [weak self] in self?.readSelection() }, onClipboard: { [weak self] in self?.readClipboard() },
            onScreen: { [weak self] in self?.readScreen() },
            onVideo: { [weak self] in self?.readVideo() }, onMediaFile: { [weak self] in self?.readMediaFile() }, onNext: { [weak self] in self?.next() },
            onCancel: { [weak self] in self?.cancel() }, onClose: { [weak self] in self?.closeWorkspace() },
            onRetry: { [weak self] in self?.retryReading() },
            onSummarizeSelection: { [weak self] in self?.summarizeBookSelection() },
            onSummarizeBook: { [weak self] in self?.summarizeWholeBook() },
            onAskSelection: { [weak self] in self?.askBookSelection() },
            onAskBook: { [weak self] in self?.askWholeBook() },
            onOpenBook: { [weak self] item in self?.openSavedBook(item) ?? false },
            onOpenReading: { [weak self] item in self?.openSavedReading(item) ?? false },
            onTranslate: { [weak self] in self?.retryTranslation() }, onTranslateClipboard: { [weak self] in self?.translateClipboard() },
            onCancelTranslation: { [weak self] in self?.cancelTranslation() }, onClearWaiting: { [weak self] in self?.clearWaitingTranslations() },
            onCopyReceipt: { [weak self] in guard let self else { return }; self.copyReceipt(self.presentation.expandedReceipt) },
            onSaveReceipt: { [weak self] in guard let self else { return }; self.saveReceipt(self.presentation.expandedReceipt) },
            onSaveSnapshot: { [weak self] in self?.saveReceipt($0) }, inRadio: inRadio)
    }
    private func revealExpanded() {
        ReaderMediaInput.ensureEditingMenu()
        if let requestReveal {
            presentation.showsWorkspaceInRadio = true
            requestReveal()
            return
        }
        if panel == nil {
            let visible = currentVisibleFrame
            let frame = ReaderWorkspaceState.windowFrame(visibleFrame: visible, radioFrame: radioFrame?())
            let panel = ReaderPanel(contentRect: frame, styleMask: [.titled, .closable, .resizable, .utilityWindow], backing: .buffered, defer: false)
            panel.title = "Catecho Reader"; panel.level = .floating
            panel.isReleasedWhenClosed = false; panel.hidesOnDeactivate = false
            panel.contentView = NSHostingView(rootView: workspaceView(inRadio: false))
            self.panel = panel
            // Clamp the titled window as well as its content to the available desktop.
            var windowFrame = panel.frame
            windowFrame.size.width = min(windowFrame.width, visible.width); windowFrame.size.height = min(windowFrame.height, visible.height)
            windowFrame.origin.x = min(max(windowFrame.minX, visible.minX), visible.maxX - windowFrame.width)
            windowFrame.origin.y = min(max(windowFrame.minY, visible.minY), visible.maxY - windowFrame.height)
            panel.setFrame(windowFrame, display: false)
        }
        if let panel {
            let visible = currentVisibleFrame
            let titlebarHeight = panel.frame.height - panel.contentRect(forFrameRect: panel.frame).height
            panel.contentMinSize = CGSize(width: min(470, visible.width), height: min(420, max(1, visible.height - titlebarHeight)))
            var frame = panel.frame
            frame.size.width = min(frame.width, visible.width); frame.size.height = min(frame.height, visible.height)
            frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
            frame.origin.y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
            panel.setFrame(frame, display: false)
        }
        panel?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    }
    private var currentVisibleFrame: CGRect {
        let anchor = radioFrame?()
        return NSScreen.screens.first(where: { screen in anchor.map { screen.frame.intersects($0) } ?? false })?.visibleFrame
            ?? panel?.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 620, height: 690)
    }
    func hide() { panel?.orderOut(nil) }
    var translationOwnsWork: Bool { translation.isBusy || translation.hasPendingWork }
    var isBookBusy: Bool { book.isBusy || book.hasPendingWork }
    var hasPendingCaptureWork: Bool { captureWork.hasPendingWork }
    private func publishCaptureState() {
        presentation.updateCaptureState(capturing ? .active : (captureWork.hasPendingWork ? .retiring : .idle))
    }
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
        showExpanded(destination: .book)
        book.importBook(ReaderBookInput.choose())
    }
    func nextCapture() { next() }
    func retryReading() {
        guard !translationOwnsWork, !captureWork.isShuttingDown, !isBookBusy, !capturing, !captureWork.hasPendingWork, !model.isBusy else { return }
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
        guard books.open(item, book: book) else { return false }
        presentation.presentRestoredBook(item)
        if requestReveal != nil { revealReceiptDetail() }
        return true
    }
    var isKey: Bool { panel?.isKeyWindow == true }
    private func revealReading() {
        workspace.navigate(.summary)
        if let requestReveal { requestReveal() } else { show() }
    }
    private func prepareCapture() { cancel(); library.dismiss(); model.notice = nil }
    func readSelection() {
        guard !translationOwnsWork, integrationEnabled || sampleTextCapture != nil, !isBookBusy, !captureWork.isShuttingDown else { return }
        prepareCapture()
        if !integrationEnabled, let sampleTextCapture {
            model.accept(sampleTextCapture(.selection))
            revealReading()
            return
        }
        remember(NSWorkspace.shared.frontmostApplication)
        do { let capture = try ReaderNativeCapture.selection(pid: lastExternalPID); model.accept(capture) }
        catch { model.showError(error.localizedDescription) }
        revealReading()
    }
    func readClipboard(from pasteboard: NSPasteboard? = nil) {
        guard !translationOwnsWork, integrationEnabled || liveInputPreview || sampleTextCapture != nil, !isBookBusy, !captureWork.isShuttingDown else { return }
        prepareCapture()
        if !integrationEnabled, let sampleTextCapture {
            model.accept(sampleTextCapture(.clipboard))
            revealReading()
            return
        }
        do {
            let capture = try ReaderNativeCapture.clipboard(from: pasteboard ?? .general)
            if let url = try? ReaderMediaRequest.canonicalURL(capture.text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                readVideoLink(url)
                return
            }
            model.accept(capture)
        }
        catch { model.showError(error.localizedDescription) }
        revealReading()
    }
    func readVideo() {
        guard integrationEnabled || liveInputPreview, let value = ReaderMediaInput.videoLink() else { return }
        readVideoLink(value)
    }
    func readVideoLink(_ value: String) {
        guard !translationOwnsWork, integrationEnabled || liveInputPreview || sampleMedia != nil, !isBookBusy, !captureWork.isShuttingDown, !model.isBusy else { return }
        startMedia(ReaderMediaRequest(schemaVersion: 1, kind: "url", value: value.trimmingCharacters(in: .whitespacesAndNewlines)))
    }
    func readMediaFile() {
        guard !translationOwnsWork, integrationEnabled, !isBookBusy, !captureWork.isShuttingDown, !model.isBusy, let url = ReaderMediaInput.localFile() else { return }
        startMedia(ReaderMediaRequest(schemaVersion: 1, kind: "file", value: url.path))
    }
    private func startMedia(_ request: ReaderMediaRequest) {
        prepareCapture()
        do {
            let request = try request.validated()
            model.readMedia(request, using: try sampleMedia ?? ReaderMediaInput.reader())
        } catch { model.showError(error.localizedDescription) }
        revealReading()
    }
    func readScreen() {
        guard !translationOwnsWork, (integrationEnabled || syntheticCaptureEnabled), !isBookBusy, !captureWork.isShuttingDown else { return }
        prepareCapture()
        if let presentingPanel = radioPanel ?? panel, presentingPanel.isVisible {
            hiddenCapturePanel = presentingPanel
            presentingPanel.orderOut(nil)
        }
        capturing = true
        let id = captureID
        let captureScreen = captureScreen
        captureWork.start { [weak self] in
            do {
                let capture = try await captureScreen()
                guard let self, self.captureID == id, !Task.isCancelled else { return }
                self.capturing = false
                if let capture { self.model.accept(capture); self.revealCaptureResult = true }
            } catch {
                guard let self, self.captureID == id, !Task.isCancelled else { return }
                self.capturing = false
                self.model.showError(error.localizedDescription); self.revealCaptureResult = true
            }
        }
    }
    func cancel() { revealCaptureResult = false; captureID = UUID(); captureWork.cancel(); capturing = false; model.cancel() }
    private func pollInbox() {
        pollTranslationRequests()
        guard let inbox, !isBookBusy, !captureWork.isShuttingDown else { return }
        do {
            model.pendingCount = try inbox.pendingCount()
            if inboxArrival.observe(model.pendingCount) { pendingArrivalReveal = true }
            if !translationOwnsWork && !model.isBusy && !capturing && !captureWork.hasPendingWork && model.document == nil && model.pendingCount > 0 {
                pendingArrivalReveal = false; next()
            } else if pendingArrivalReveal && !capturing {
                pendingArrivalReveal = false; workspace.revealIncoming(.summary); requestReveal?()
            }
        } catch { model.notice = "A browser capture could not be opened: \(error.localizedDescription)" }
    }
    private func next() {
        guard !translationOwnsWork, let inbox, !isBookBusy, !captureWork.isShuttingDown, !model.isBusy && !capturing && !captureWork.hasPendingWork else { return }
        do {
            if let capture = try inbox.dequeue() { model.accept(capture); revealReading() }
            model.pendingCount = try inbox.pendingCount()
            _ = inboxArrival.observe(model.pendingCount)
        } catch { model.notice = "A browser capture could not be opened: \(error.localizedDescription)"; revealReading() }
    }
    func submitTranslation(_ selection: ReaderTranslationSelection) throws {
        do {
            guard !captureWork.isShuttingDown else { throw ReaderError("Catecho is closing. Reopen it before translating.") }
            workspace.revealIncoming(.translation)
            try translation.enqueue(selection)
            pumpTranslations()
            if integrationEnabled { requestReveal?() }
        } catch {
            translation.showError(error.localizedDescription)
            workspace.revealIncoming(.translation)
            if integrationEnabled { requestReveal?() }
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
        do { try inbox.discardPendingTranslations() }
        catch { translation.showError(error.localizedDescription) }
        // Refresh even after a partial unlink failure so remaining work is visible.
        do { translation.inboxPendingCount = try inbox.pendingTranslationCount() }
        catch { translation.showError(error.localizedDescription) }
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
                        workspace.revealIncoming(.translation)
                        try translation.enqueue(selection)
                        pumpTranslations()
                    }
                } catch { translation.showError(error.localizedDescription) }
            }
            translation.inboxPendingCount = try inbox.pendingTranslationCount()
            _ = translationArrival.observe(translation.inboxPendingCount)
            if arrived { workspace.revealIncoming(.translation); if integrationEnabled { requestReveal?() } }
        } catch { translation.showError(error.localizedDescription) }
    }
    var isTranslationKey: Bool { isKey && presentation.destination == .translation }
    func showTranslation() { showExpanded(destination: .translation) }
    func hideTranslation() { hide() }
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
        detachedReceipts.closeAll()
        panel?.close()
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
