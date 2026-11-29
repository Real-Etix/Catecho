import AppKit
import SwiftUI

/// Isolated receipt fixtures and the separately requested live clipboard/video trial.
enum RadioReceiptPreview {
    enum LaunchMode { case fixture, liveTrial }
    static func launchMode(arguments: [String], info: [String: Any]) -> LaunchMode? {
        if arguments.contains("--reader-receipt-preview") || arguments.contains("--render-receipts") ||
            info["CatechoSyntheticReceiptPreview"] as? Bool == true { return .fixture }
        if arguments.contains("--reader-live-input-trial") || info["CatechoLiveInputPreview"] as? Bool == true { return .liveTrial }
        return nil
    }
    static let processMode = launchMode(arguments: CommandLine.arguments, info: Bundle.main.infoDictionary ?? [:])
    static var isFixtureProcess: Bool { processMode == .fixture }
    static var isLiveTrialProcess: Bool { processMode == .liveTrial }
    private struct SampleMedia: ReaderMediaReading {
        func read(_ request: ReaderMediaRequest) async throws -> ReaderCapture {
            .init(schemaVersion: 1, kind: .transcript, title: "Generated captions",
                text: "[00:00:00] A finite edition gives readers a stopping point.\n\n[00:00:12] The second passage preserves the original evidence.",
                sourceURL: nil)
        }
    }
    enum Scenario: String, CaseIterable {
        case article, video, book, partial, question, translation, library, idle, loading, error
        case longCode = "long-code", compact, displayOnly = "display-only", midFeed = "mid-feed"
        case captureActive = "capture-active", captureRetiring = "capture-retiring"
        case detached, flipPending = "flip-pending"
    }
    actor Provider: ReaderSummarizing {
        private(set) var calls = 0
        func summarize(document: ReaderDocument, language: String) async throws -> ReaderSummary {
            calls += 1
            try await Task.sleep(for: .milliseconds(document.capture.text.contains("PREVIEW_SLOW") ? 6500 : 500))
            if document.capture.text.contains("PREVIEW_ERROR") { throw ReaderError("Synthetic interruption. Retry this generated excerpt.") }
            return RadioReceiptPreview.summary(language: language)
        }
    }
    /// Generated selector with a short, cancellation-insensitive cleanup interval.
    /// It never accesses the display and cannot keep fixture Quit waiting forever.
    @MainActor final class CaptureGate {
        var continuation: CheckedContinuation<ReaderCapture?, Error>?
        private var activeID: UUID?
        func capture() async throws -> ReaderCapture? {
            let id = UUID(); activeID = id
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation = $0 }
            } onCancel: { [weak self] in
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(650))
                    guard self?.activeID == id else { return }
                    self?.finish()
                }
            }
        }
        func finish(_ result: ReaderCapture? = nil) { activeID = nil; continuation?.resume(returning: result); continuation = nil }
        func fail() { activeID = nil; continuation?.resume(throwing: ReaderError("Generated selector error")); continuation = nil }
    }
    @MainActor final class Session {
        let preferences: UserDefaults
        let suite = "Catecho.ReceiptFixture." + UUID().uuidString
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("CatechoReceiptFixture-" + UUID().uuidString)
        let provider = Provider()
        let capture = CaptureGate()
        let controller: ReaderController
        let model: RadioModel
        private(set) var scenario: Scenario = .article
        var menuTarget: AnyObject?
        var layout: ReaderReceiptLayout {
            let height: CGFloat = scenario == .compact ? 520 : scenario == .displayOnly ? 430 : 900
            return ReaderReceiptLayout(anchor: CGRect(x: 1386, y: 350, width: 54, height: 126),
                visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: height), left: false,
                hasReceipt: controller.presentation.receipt != nil)
        }
        var progress: CGFloat { scenario == .midFeed ? 0.45 : 1 }
        private init(liveInputs: Bool = false) {
            preferences = UserDefaults(suiteName: suite)!
            let selector = capture
            controller = ReaderController(provider: liveInputs ? nil : provider, captureScreen: { try await selector.capture() },
                sampleTextCapture: liveInputs ? nil : { kind in
                    .init(schemaVersion: 1, kind: kind, title: "A smaller search space · sample", text: Session.code, sourceURL: nil)
                }, sampleMedia: liveInputs ? nil : SampleMedia(), integrationEnabled: false, liveInputPreview: liveInputs,
                libraryStore: ReaderMemoryLibraryStore(), bookProvider: ReaderPreviewBookProvider(),
                bookStore: ReaderMemoryBookStore(), questionProvider: ReaderPreviewQuestionProvider(),
                translationProvider: ReaderPreviewTranslationProvider(), translationPreferences: ReaderTranslationMemoryPreferences())
            model = RadioModel(preview: true, preferences: preferences, cacheDirectory: directory,
                fetcher: { _, _ in .init(items: [RadioReceiptPreview.feedItem], fetchedAt: Date(timeIntervalSince1970: 1_793_232_000), warning: nil) })
            model.language = .english; model.appearance = "Classic"; model.isExpanded = true
            model.translateArticles = false
            model.configuration = FeedConfiguration(); model.configuration.enabledChannels = ["ai"]
            model.channel = .ai
            model.batches[.ai] = .init(items: [RadioReceiptPreview.feedItem], fetchedAt: Date(timeIntervalSince1970: 1_793_232_000), warning: nil)
            controller.localize = model.language.readerText
        }
        static func make(_ scenario: Scenario, language: RadioLanguage = .english, appearance: String = "Classic") async throws -> Session {
            let session = Session()
            session.model.language = language; session.model.appearance = appearance
            session.controller.localize = language.readerText
            try await session.prepare(scenario)
            return session
        }
        static func makeLiveInputTrial() async throws -> Session {
            let session = Session(liveInputs: true)
            try await session.prepare(.idle)
            return session
        }
        func prepare(_ value: Scenario) async throws {
            // Fixture menu changes are explicit, and drain prior generated work.
            capture.finish(); controller.cancel(); controller.book.cancel(); controller.book.questions.cancel(); controller.translation.cancel()
            controller.translation.clearWaiting()
            await settle()
            scenario = value
            let language = model.language == .english ? "en" : model.language == .traditional ? "zh-Hant" : "zh-Hans"
            if value == .idle { controller.presentation.route(to: .summary); return }
            let transcript = value == .video
            let capture = ReaderCapture(schemaVersion: 1, kind: transcript ? .transcript : .selection,
                title: transcript ? "A finite edition · generated captions" : "A smaller search space · synthetic excerpt",
                text: transcript ? "[00:00:00–00:00:12] A finite edition gives readers a stopping point.\n\n[00:00:35–00:00:48] Original transcript passages keep evidence close." : Self.code,
                sourceURL: "https://example.test/receipt-fixture")
            let summary = value == .longCode ? ReaderSummary(tldr: String(repeating: "Keep the original evidence close while narrowing the search interval. ", count: 20), points: [.init(text: "Indented code remains complete in the original passage.", sourceIDs: [2])]) : RadioReceiptPreview.summary(language: language)
            let item = try ReaderLibraryItem(capture: capture, summary: summary, language: language, savedAt: Date(timeIntervalSince1970: 1_793_232_000))
            guard controller.openSavedReading(item) else { throw ReaderError("Synthetic fixture could not restore reading") }
            if [.book, .partial, .question, .captureActive].contains(value) {
                controller.book.setPreviewState(value == .partial ? "partial" : "result")
                await settle()
                controller.presentation.route(to: .book)
                if value == .question {
                    controller.book.selectPane(.ask)
                    controller.book.questions.setPreviewState(language.hasPrefix("zh") ? "chinese" : "supported")
                    await settle()
                }
            }
            if value == .translation || value == .captureRetiring {
                controller.translation.changeTarget(language)
                try controller.submitTranslation(.init(kind: .selection, title: "A loop invariant · synthetic translation", text: ReaderTranslationPreview.excerpt, sourceURL: "https://example.test/receipt-fixture"))
                controller.translation.startNext()
                await until { !self.controller.translation.hasPendingWork }
                controller.presentation.route(to: .translation)
            }
            if value == .library {
                controller.saveReceipt(); await until { !self.controller.library.isBusy }
                controller.workspace.showLibrary(category: .readings)
                await until { !self.controller.library.isBusy }
            }
            if value == .loading || value == .error {
                controller.model.accept(.init(schemaVersion: 1, kind: .clipboard, title: "Generated replacement excerpt", text: value == .loading ? "PREVIEW_SLOW\n\nSynthetic content only." : "PREVIEW_ERROR\n\nSynthetic content only.", sourceURL: nil))
                if value == .error { await until { !self.controller.model.hasPendingWork } }
            }
            if value == .captureActive || value == .captureRetiring {
                controller.readScreen()
                await until { self.capture.continuation != nil }
                // Exercise ownership with prior Book/Translation navigation.
                controller.workspace.navigate(value == .captureActive ? .book : .translation)
                if value == .captureRetiring { controller.cancel() }
            }
            if value == .detached, let snapshot = controller.presentation.receipt {
                controller.detachReceipt(snapshot, layout: layout)
            }
            if value == .flipPending {
                model.settingsOpen = true
                let previousID = controller.presentation.receipt?.id
                controller.model.accept(.init(schemaVersion: 1, kind: .selection, title: "Pending generated receipt", text: Self.code, sourceURL: nil))
                await until { self.controller.presentation.receipt?.id != previousID && self.controller.presentation.pendingPrintRevision != nil }
            }
            await settle()
            controller.presentation.setMode(.reader)
        }
        static let code = "Binary search halves a sorted range while retaining the target.\n\n    while low < high:\n        mid = (low + high) // 2\n        if values[mid] < target:\n            low = mid + 1\n        else:\n            high = mid\n\nThe invariant explains why each comparison preserves the candidate interval."
        func shutdown() async {
            capture.finish(); await controller.shutdown(); cleanup()
        }
        func cleanup() {
            preferences.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
    }
    static func summary(language: String) -> ReaderSummary {
        let text = language == "zh-Hant" ? "每次比較都縮小有序區間，同時保留目標可能出現的位置。原始段落與程式碼始終可供核對。" : language.hasPrefix("zh") ? "每次比较都缩小有序区间，同时保留目标可能出现的位置。原始段落与代码始终可供核对。" : "Each comparison narrows the sorted interval while the invariant keeps the target in the remaining range."
        return .init(tldr: text, points: [.init(text: language.hasPrefix("zh") ? "核对来源与边界条件，保留代码缩进。" : "Check original passages and boundary conditions; preserve code indentation.", sourceIDs: [1, 2])])
    }
    static var feedItem: RadioItem { .init(id: "receipt-fixture-feed", title: "A quieter way to read", excerpt: "A generated finite edition, with a clear stopping point and room to think.", source: "Synthetic preview", url: URL(string: "https://example.test/fixture")!, publishedAt: nil, metric: nil) }
    @MainActor static func settle() async { for _ in 0..<8 { await Task.yield() }; try? await Task.sleep(for: .milliseconds(30)) }
    @MainActor static func until(_ condition: () -> Bool) async {
        for _ in 0..<500 { if condition() { return }; try? await Task.sleep(for: .milliseconds(10)) }
        preconditionFailure("Generated receipt fixture did not settle")
    }
    @MainActor static func workspace(_ session: Session) -> some View {
        let controller = session.controller
        return ReaderWorkspaceView(reader: controller.model, library: controller.library, book: controller.book, books: controller.books,
            translation: controller.translation, presentation: controller.presentation, state: controller.workspace,
            localize: session.model.language.readerText)
    }
    @MainActor static func render(to directory: URL) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var matrix: [[String: String]] = []
        let basics: [(Scenario, RadioLanguage, String)] = [.english, .simplified, .traditional].flatMap { language in
            ["Classic", "Flat"].map { (.article, language, $0) }
        }
        let others: [(Scenario, RadioLanguage, String)] = [
            (.video, .english, "Flat"), (.book, .english, "Classic"), (.partial, .simplified, "Classic"),
            (.question, .traditional, "Flat"), (.translation, .simplified, "Classic"), (.library, .english, "Flat"),
            (.idle, .english, "Classic"), (.loading, .simplified, "Flat"), (.error, .traditional, "Classic"),
            (.longCode, .english, "Classic"), (.compact, .traditional, "Flat"), (.displayOnly, .simplified, "Classic"),
            (.midFeed, .english, "Classic"), (.captureActive, .simplified, "Classic"), (.captureRetiring, .traditional, "Flat")]
        for (scenario, language, appearance) in basics + others {
            let session = try await Session.make(scenario, language: language, appearance: appearance)
            let name = "\(scenario.rawValue)-\(appearance)-\(language.rawValue)"
            let actions = ReaderRadioActions(controller: session.controller, layout: session.layout, openControls: { _ in })
            try await renderNative(AnyView(ReaderRadioHost(model: session.model, actions: actions, receiptProgress: session.progress)), directory.appendingPathComponent(name + ".png"), CGSize(width: 374, height: session.layout.presentationFrame.height))
            if [.book, .partial, .question, .translation, .library, .captureActive, .captureRetiring].contains(scenario) {
                if scenario != .library && scenario != .captureActive && scenario != .captureRetiring { session.controller.presentation.expandReceipt() }
                try await renderNative(AnyView(workspace(session)), directory.appendingPathComponent(name + "-expanded.png"), CGSize(width: 620, height: 690))
            }
            matrix.append(["name": name, "scenario": scenario.rawValue, "appearance": appearance, "language": language.rawValue, "layout": String(describing: session.layout.style), "progress": String(Double(session.progress))])
            await session.shutdown()
        }
        let session = try await Session.make(.book)
        session.controller.presentation.expandReceipt(); session.controller.presentation.focusSource(1)
        precondition(session.controller.presentation.receipt?.sources.first?.text.contains("\n    mid") == true)
        let actions = ReaderRadioActions(controller: session.controller, layout: session.layout, openControls: { _ in })
        let composition = HStack(alignment: .top, spacing: 24) {
            ReaderRadioHost(model: session.model, actions: actions, receiptProgress: 1).frame(width: 374, height: session.layout.presentationFrame.height)
            workspace(session).frame(width: 620, height: 690)
        }.padding(24).background(Color(red: 0.92, green: 0.92, blue: 0.89)).preferredColorScheme(.light)
        try await renderNative(AnyView(composition), directory.appendingPathComponent("radio-expanded-composition.png"), CGSize(width: 1066, height: 776))
        try await renderNative(AnyView(workspace(session)), directory.appendingPathComponent("code-book-source-1-expanded.png"), CGSize(width: 620, height: 690))
        await session.shutdown()
        let translation = try await Session.make(.translation)
        translation.controller.presentation.expandReceipt(); translation.controller.presentation.focusSource(2)
        precondition(translation.controller.presentation.receipt?.sources.first(where: { $0.id == 2 })?.text.contains("\n        mid") == true)
        try await renderNative(AnyView(workspace(translation)), directory.appendingPathComponent("code-translation-source-2-expanded.png"), CGSize(width: 620, height: 690))
        await translation.shutdown()
        let longText = try await Session.make(.longCode)
        longText.controller.presentation.expandReceipt()
        try await renderNative(AnyView(workspace(longText)), directory.appendingPathComponent("long-text-expanded.png"), CGSize(width: 620, height: 690))
        await longText.shutdown()
        let manifest = try JSONSerialization.data(withJSONObject: matrix, options: [.prettyPrinted, .sortedKeys])
        try manifest.write(to: directory.appendingPathComponent("coverage.json"))
        print("Rendered \(matrix.count) generated receipt scenarios plus expanded views/composition to \(directory.path). No real capture, live provider, inbox or Service registration.")
    }
    /// Focused native casing/contact proof. Uses the production host and exact
    /// deterministic feed input, with no provider or desktop integration.
    @MainActor static func renderFeedStages(to directory: URL) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for appearance in ["Classic", "Flat"] {
            let idle = try await Session.make(.idle, appearance: appearance)
            let emptyActions = ReaderRadioActions(controller: idle.controller, layout: idle.layout, openControls: { _ in })
            try await renderNative(AnyView(ReaderRadioHost(model: idle.model, actions: emptyActions, receiptProgress: 1)),
                directory.appendingPathComponent("idle-\(appearance).png"), CGSize(width: 374, height: 416))
            await idle.shutdown()
            let session = try await Session.make(.article, language: appearance == "Classic" ? .english : .traditional, appearance: appearance)
            let actions = ReaderRadioActions(controller: session.controller, layout: session.layout, openControls: { _ in })
            actions.stageSource(.video)
            for progress: CGFloat in [0, 0.15, 0.45, 1] {
                try await renderNative(AnyView(ReaderRadioHost(model: session.model, actions: actions, receiptProgress: progress)),
                    directory.appendingPathComponent("feed-\(appearance)-\(progress).png"),
                    CGSize(width: 374, height: session.layout.presentationFrame.height))
            }
            let calls = await session.provider.calls
            precondition(calls == 0, "Native render stages must not start inference")
            await session.shutdown()
        }
    }
    /// Native lazy scrolling needs main-executor turns between layout passes.
    /// A nested synchronous RunLoop cannot release the actor running this render.
    /// Wait for measured document/viewport geometry, with a hard fixture deadline;
    /// this does not change production focus or eagerly lay out a book's body.
    @MainActor static func settleNativeLayout(_ host: NSView) async throws {
        var previous: [CGRect]?
        var stablePasses = 0
        for _ in 0..<60 {
            try await Task.sleep(for: .milliseconds(16)) // Geometry poll cadence, not a fixed render delay.
            host.layoutSubtreeIfNeeded(); host.window?.displayIfNeeded()
            let scrolls = nativeScrollViews(host)
            let sample = [host.bounds] + scrolls.flatMap { [$0.documentView?.frame ?? .zero, $0.contentView.bounds] }
            let ready = !host.needsLayout && scrolls.allSatisfy { $0.documentView != nil && !$0.needsLayout }
            stablePasses = ready && sample == previous ? stablePasses + 1 : 0
            if stablePasses >= 3 { return }
            previous = sample
        }
        throw ReaderError("Synthetic native receipt layout did not stabilize before its deadline.")
    }
    @MainActor private static func nativeScrollViews(_ view: NSView) -> [NSScrollView] {
        (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap { nativeScrollViews($0) }
    }
    @MainActor private static func renderNative(_ content: AnyView, _ url: URL, _ size: CGSize) async throws {
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -2000, y: -2000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.isOpaque = false; window.backgroundColor = .clear
        let host = NSHostingView(rootView: content)
        host.frame = CGRect(origin: .zero, size: size); window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        try await settleNativeLayout(host)
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw ReaderError("Synthetic receipt bitmap was unavailable.") }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { throw ReaderError("Synthetic receipt PNG was unavailable.") }
        try png.write(to: url)
    }
    @MainActor static func run() {
        let app = NSApplication.shared
        let delegate = LaunchDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
    @MainActor private final class LaunchDelegate: NSObject, NSApplicationDelegate {
        var desktop: DesktopController?
        func applicationDidFinishLaunching(_ notification: Notification) {
            Task { @MainActor in
                do {
                    let args = CommandLine.arguments
                    let value = args.firstIndex(of: "--receipt-scenario").flatMap { args.indices.contains($0 + 1) ? Scenario(rawValue: args[$0 + 1]) : nil } ?? .article
                    let informationPreview = Bundle.main.object(forInfoDictionaryKey: "CatechoSyntheticInformationPreview") as? Bool == true
                    let startPreview = Bundle.main.object(forInfoDictionaryKey: "CatechoSyntheticStartPreview") as? Bool == true
                    let liveInputs = RadioReceiptPreview.isLiveTrialProcess
                    let session = try await (liveInputs ? Session.makeLiveInputTrial() : Session.make(informationPreview || startPreview ? .idle : value))
                    if informationPreview {
                        session.model.configuration.enabledChannels = ["codex"]
                        session.model.channel = .codex
                        session.controller.presentation.setMode(.feed)
                    }
                    let desktop = DesktopController(receiptPreview: session)
                    self.desktop = desktop
                    NSApp.delegate = desktop
                    desktop.applicationDidFinishLaunching(notification)
                    if Bundle.main.object(forInfoDictionaryKey: "CatechoSyntheticWorkspacePreview") as? Bool == true {
                        session.controller.show()
                    }
                    if liveInputs { ReaderMediaInput.ensureEditingMenu() } else { installMenu(session) }
                } catch { print("Synthetic receipt preview failed: \(error)"); NSApp.terminate(nil) }
            }
        }
    }
    @MainActor private final class MenuTarget: NSObject {
        let session: Session
        init(_ session: Session) { self.session = session }
        @objc func choose(_ sender: NSMenuItem) {
            guard let value = Scenario(rawValue: sender.representedObject as? String ?? "") else { return }
            Task { try? await session.prepare(value); session.model.onReveal?() }
        }
        @objc func detachCurrent() {
            guard let snapshot = session.controller.presentation.receipt else { return }
            session.controller.detachReceipt(snapshot, layout: session.layout)
        }
        @objc func pendingOnBack() {
            session.model.settingsOpen = true
            newReading()
        }
        @objc func returnToFront() { session.model.settingsOpen = false }
        @objc func newReading() {
            session.controller.model.accept(.init(schemaVersion: 1, kind: .selection, title: "New generated reading", text: Session.code, sourceURL: "https://example.test/fixture"))
        }
    }
    @MainActor private static func installMenu(_ session: Session) {
        ReaderMediaInput.ensureEditingMenu()
        let menu = NSApp.mainMenu ?? NSMenu()
        let appItem = NSMenuItem(title: "Receipt Preview", action: nil, keyEquivalent: "")
        let appMenu = NSMenu(title: "Receipt Preview")
        appMenu.addItem(withTitle: "Quit receipt preview", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu; menu.insertItem(appItem, at: 0)
        let target = MenuTarget(session); session.menuTarget = target
        let fixtures = NSMenu(title: "Synthetic fixtures")
        let new = fixtures.addItem(withTitle: "Print new generated result", action: #selector(MenuTarget.newReading), keyEquivalent: "n"); new.target = target
        let detach = fixtures.addItem(withTitle: "Detach current generated receipt", action: #selector(MenuTarget.detachCurrent), keyEquivalent: "d"); detach.target = target
        let pending = fixtures.addItem(withTitle: "Print new generated result on back", action: #selector(MenuTarget.pendingOnBack), keyEquivalent: "b"); pending.target = target
        let front = fixtures.addItem(withTitle: "Return to front", action: #selector(MenuTarget.returnToFront), keyEquivalent: "f"); front.target = target
        fixtures.addItem(.separator())
        for value in Scenario.allCases {
            let item = fixtures.addItem(withTitle: value == .idle ? "idle · retained previous result" : value.rawValue, action: #selector(MenuTarget.choose(_:)), keyEquivalent: "")
            item.target = target; item.representedObject = value.rawValue
        }
        let item = NSMenuItem(title: "Synthetic fixtures", action: nil, keyEquivalent: ""); item.submenu = fixtures; menu.addItem(item)
        NSApp.mainMenu = menu
    }
}
