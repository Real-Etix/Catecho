import AppKit
import SwiftUI
import Combine

actor RadioReceiptProvider: ReaderSummarizing {
    var calls = 0
    func summarize(document: ReaderDocument, language: String) async throws -> ReaderSummary {
        calls += 1
        return .init(tldr: "A complete synthetic result.", points: [.init(text: "Exact source", sourceIDs: [1])])
    }
}
actor RadioReceiptGate: ReaderSummarizing {
    var pending: CheckedContinuation<ReaderSummary, Error>?
    func summarize(document: ReaderDocument, language: String) async throws -> ReaderSummary {
        try await withCheckedThrowingContinuation { pending = $0 }
    }
    func started() -> Bool { pending != nil }
    func finish() { pending?.resume(throwing: CancellationError()); pending = nil }
}
@MainActor final class RadioCaptureGate {
    var pending: CheckedContinuation<ReaderCapture?, Error>?
    var calls = 0
    func capture() async throws -> ReaderCapture? {
        calls += 1
        return try await withCheckedThrowingContinuation { pending = $0 }
    }
    func finish(_ capture: ReaderCapture? = nil) { pending?.resume(returning: capture); pending = nil }
    func fail() { pending?.resume(throwing: ReaderError("Synthetic capture failure")); pending = nil }
}
actor RadioTranslationGate: ReaderTranslating {
    var calls = 0
    var pending: CheckedContinuation<ReaderTranslationResult, Error>?
    func translate(document: ReaderTranslationDocument, language: String) async throws -> ReaderTranslationResult {
        calls += 1
        return try await withCheckedThrowingContinuation { pending = $0 }
    }
    func finish() { pending?.resume(throwing: CancellationError()); pending = nil }
}
@main struct ReaderRadioTests {
    @MainActor static func main() async throws {
        faceCompletion()
        try await stagedSources()
        try await unstagedLanguageRoutes()
        try await captureOwnership()
        let provider = RadioReceiptProvider()
        let controller = ReaderController(provider: provider, integrationEnabled: false)
        var openedControls: ReaderPresentationModel.Destination?
        let actions = ReaderRadioActions(controller: controller, openControls: { openedControls = $0 })
        let presentation = controller.presentation
        var reveals = 0
        controller.requestReveal = { reveals += 1 }
        controller.model.accept(.init(schemaVersion: 1, kind: .selection, title: "Synthetic A", text: "Original source.", sourceURL: nil))
        await until { presentation.receipt != nil }
        precondition(presentation.pendingPrintRevision != nil)
        precondition(!actions.consumePrint(visible: false, reduceMotion: false), "A hidden paper must not animate")
        precondition(presentation.pendingPrintRevision != nil, "Hidden settings/feed cannot consume a new print")
        precondition(!actions.consumePrint(visible: true, reduceMotion: false) && presentation.pendingPrintRevision != nil, "A completion must wait until its paper geometry is mounted")
        actions.layout = ReaderReceiptLayout(anchor: .zero, visibleFrame: CGRect(x: 0, y: 0, width: 1400, height: 900), left: false, hasReceipt: true)
        precondition(!actions.consumePrint(visible: true, reduceMotion: false), "Target front visibility during an unfinished flip must not consume pending print")
        precondition(presentation.pendingPrintRevision != nil, "An unfinished return must retain pending print")
        let oldTurn = actions.faceState.beginTransition()
        let currentTurn = actions.faceState.beginTransition()
        precondition(!actions.faceState.complete(token: oldTurn, front: true))
        precondition(!actions.consumePrint(visible: true, reduceMotion: false))
        precondition(actions.faceState.complete(token: currentTurn, front: true))
        precondition(actions.consumePrint(visible: true, reduceMotion: false), "The first completed front must feed its paper")
        precondition(presentation.pendingPrintRevision == nil)
        precondition(!actions.consumePrint(visible: true, reduceMotion: false), "Repeated reveal cannot replay")
        actions.setMode(.feed); actions.setMode(.reader)
        presentation.showLibrary(); presentation.expandReceipt()
        precondition(!actions.consumePrint(visible: true, reduceMotion: false), "Mode and Library do not replay")
        precondition(reveals == 1, "Radio action adapter must preserve the controller completion callback")
        controller.model.retry(); await until { presentation.printRevision == 2 }
        precondition(!actions.consumePrint(visible: true, reduceMotion: true) && presentation.pendingPrintRevision == nil, "Reduce Motion consumes with immediate presentation")
        controller.model.retry(); await until { presentation.printRevision == 3 }
        actions.layout = ReaderReceiptLayout(anchor: .zero, visibleFrame: CGRect(x: 0, y: 0, width: 800, height: 450), left: false, hasReceipt: true)
        precondition(actions.layout.style == .displayOnly && !actions.consumePrint(visible: true, reduceMotion: false) && presentation.pendingPrintRevision == nil, "LCD-only fallback consumes without later replay")
        let before = await provider.calls
        actions.stageLanguage("zh-Hans")
        actions.setMode(.feed); actions.setMode(.reader)
        await settle()
        let after = await provider.calls
        precondition(before == after && presentation.receipt?.language == "source", "Navigation/output staging must not infer or relabel")
        print("PASS print once, hidden admission, Reduce Motion, callback preservation and no-inference navigation/staging")
        for source in ReaderRadioActions.Source.allCases {
            precondition(!source.label.isEmpty)
            let oldReceipt = presentation.receipt?.id, oldRevision = presentation.printRevision
            actions.chooseSource(source) // integration disabled: no capture, provider, dialogs or external app
            await settle()
            precondition(presentation.receipt?.id == oldReceipt && presentation.printRevision == oldRevision)
        }
        let prefs = UserDefaults(suiteName: "Catecho.RadioReceiptTests.\(UUID())")!
        let feed = RadioModel(preview: true, preferences: prefs, cacheDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        feed.positions[feed.channel] = 3
        let channel = feed.channel, positions = feed.positions
        actions.setMode(.feed); actions.setMode(.reader); actions.setMode(.feed)
        precondition(feed.channel == channel && feed.positions == positions, "Reader routes must preserve feed selection and position")
        precondition(RadioLanguage.simplified.readerText("Reading receipt") == "阅读小票" && RadioLanguage.traditional.readerText("Choose scope") == "選擇範圍")
        print("PASS all source routes retain receipt identity and feed position without starting inference; shared UI localization")
        let visible = CGRect(x: -1440, y: -180, width: 1440, height: 850)
        let anchor = AntennaAnchor(x: 0.9, y: 0.1), saved = anchor.frame(visible: visible)
        let paper = ReaderReceiptLayout(anchor: saved, visibleFrame: visible, left: false, hasReceipt: true)
        let drag = CGSize(width: -37, height: 42)
        let moved = RadioPlacement.movedAntenna(anchor: saved, initialPresentation: paper.presentationFrame, movedPresentation: paper.presentationFrame.offsetBy(dx: drag.width, dy: drag.height), visible: visible)
        precondition(moved == RadioPlacement.clamp(saved.offsetBy(dx: drag.width, dy: drag.height), visible: visible), "Drag uses the saved anchor plus real movement, not the clamped tall panel bottom")
        precondition(RadioPlacement.movedAntenna(anchor: saved, initialPresentation: paper.presentationFrame, movedPresentation: paper.presentationFrame, visible: visible) == saved)
        precondition(anchor.frame(visible: visible) == saved, "Paper and settings must not rewrite the saved anchor")
        precondition(paper.paperOriginY == paper.clipFrame.minY && paper.paperOriginY < paper.contactLip.maxY)
        let empty = ReaderReceiptLayout(anchor: saved, visibleFrame: visible, left: false, hasReceipt: false)
        let casing = RadioCasingShape().path(in: paper.bodyFrame)
        precondition(casing == RadioCasingShape().path(in: empty.bodyFrame), "Idle and printing use exactly one casing geometry")
        precondition(!casing.contains(CGPoint(x: paper.bodyFrame.midX, y: paper.bodyFrame.maxY - 3)))
        precondition(casing.contains(CGPoint(x: paper.bodyFrame.minX + 18, y: paper.bodyFrame.maxY - 8)))
        let oldHostToken = actions.beginFaceTransition()
        actions.invalidateFace(front: true) // newly mounted host establishes its front
        let newHostToken = actions.beginFaceTransition()
        precondition(!actions.completeFace(token: oldHostToken, front: true) && !actions.faceState.frontReady,
                     "Obsolete host completion cannot admit paper for a newly mounted host")
        precondition(actions.completeFace(token: newHostToken, front: true) && actions.faceState.frontReady)
        for source in ReaderRadioActions.Source.allCases {
            for language in [RadioLanguage.english, .simplified, .traditional] {
                precondition(language.readerText(source.caption).count <= 14, "Dial captions must remain concise")
            }
        }
        print("PASS fixed raised casing, behind-lip root, shared face authority across remount and preserved anchor geometry")
        controller.presentation.route(to: .summary)
        controller.model.showError("Synthetic capture unavailable")
        await settle()
        precondition(actions.primaryLabel == "Operation controls", "A failed capture without retryable data must not recapture an unrelated selection")
        actions.performPrimary()
        precondition(openedControls == .summary)
        let callsAfterControls = await provider.calls
        precondition(callsAfterControls == after)
        let gate = RadioReceiptGate(), cancelling = ReaderController(provider: gate, integrationEnabled: false)
        let cancellingActions = ReaderRadioActions(controller: cancelling)
        cancelling.model.accept(.init(schemaVersion: 1, kind: .clipboard, title: "Blocked work", text: "Synthetic pending content.", sourceURL: nil))
        await until { await gate.started() }; await settle()
        precondition(cancellingActions.primaryLabel == "Cancel")
        cancellingActions.performPrimary(); await settle()
        precondition(!cancelling.model.isBusy && cancelling.model.hasPendingWork && cancellingActions.retiring, "Cancel must keep retired work owned and distinguish it from active inference")
        precondition(cancellingActions.primaryLabel == "Finishing cancellation…")
        await gate.finish(); await until { !cancelling.model.hasPendingWork }
        await cancelling.shutdown()
        NSApplication.shared.setActivationPolicy(.prohibited)
        actions.layout = ReaderReceiptLayout(anchor: .zero, visibleFrame: CGRect(x: 0, y: 0, width: 1400, height: 900), left: false, hasReceipt: false)
        presentation.setMode(.feed)
        let window = NSWindow(contentRect: CGRect(x: -10000, y: -10000, width: 374, height: 416), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: RadioView(model: feed, previewLabel: "Synthetic fixture", reader: actions))
        host.sizingOptions = []; window.contentView = host; window.orderFront(nil)
        let feedImage = capture(host, window: window)
        precondition(capture(host, window: window) == feedImage, "The static synthetic Feed fixture must be stable")
        let feedChannel = feed.channel, feedPositions = feed.positions
        actions.setMode(.reader)
        let readerImage = capture(host, window: window)
        precondition(readerImage != feedImage, "Mounted RadioView must redraw Feed→Reader without an unrelated RadioModel publication")
        actions.setMode(.feed)
        let restoredFeedImage = capture(host, window: window)
        precondition(feed.channel == feedChannel && feed.positions == feedPositions)
        let fixtureRoot = FileManager.default.temporaryDirectory.appendingPathComponent("CatechoReceiptTask3", isDirectory: true)
        try FileManager.default.createDirectory(at: fixtureRoot, withIntermediateDirectories: true)
        try feedImage.write(to: fixtureRoot.appendingPathComponent("feed.png"))
        try readerImage.write(to: fixtureRoot.appendingPathComponent("reader.png"))
        try restoredFeedImage.write(to: fixtureRoot.appendingPathComponent("feed-restored.png"))
        precondition(restoredFeedImage == feedImage, "Reader→Feed must restore its original mounted feed and controls")
        window.orderOut(nil); window.close()
        await controller.shutdown()
        print("PASS mounted native Feed→Reader→Feed redraws without RadioModel changes and preserves feed state")
        print("PASS operation recovery does not infer, Cancel retires owned work, and graceful cleanup finishes")
    }
    @MainActor static func faceCompletion() {
        var face = ReaderRadioFaceState()
        precondition(!face.frontReady)
        let first = face.beginTransition()
        let second = face.beginTransition()
        precondition(!face.complete(token: first, front: true) && !face.frontReady, "Stale completion must not expose paper")
        precondition(face.complete(token: second, front: false) && !face.frontReady, "Back completion cannot admit paper")
        let drag = face.beginTransition()
        face.invalidate(front: false) // setup/drag interruption
        precondition(!face.complete(token: drag, front: true) && !face.frontReady)
        let reduced = face.beginTransition()
        face.invalidate(front: true) // Reduce Motion settles immediately
        precondition(face.frontReady && !face.complete(token: reduced, front: false))
        let returning = face.beginTransition()
        precondition(!face.frontReady && face.complete(token: returning, front: true) && face.frontReady)
        print("PASS generation-guarded face completion rejects stale turns, setup/drag and Reduce Motion interruptions")
    }
    @MainActor static func stagedSources() async throws {
        let provider = RadioReceiptProvider(), gate = RadioCaptureGate()
        let controller = ReaderController(provider: provider, captureScreen: { try await gate.capture() }, integrationEnabled: false)
        let actions = ReaderRadioActions(controller: controller)
        controller.model.pendingCount = 2
        controller.model.showError("Old failure")
        let destination = controller.presentation.destination
        for index in 1...ReaderRadioActions.Source.allCases.count {
            actions.stepSource(1)
            precondition(actions.sourceIndex == index % ReaderRadioActions.Source.allCases.count)
            precondition(!actions.sourceLabel.isEmpty)
        }
        actions.stepSource(-1)
        precondition(actions.selectedSource == .translation)
        actions.stageLanguage("en")
        actions.stageLanguage("source")
        precondition(controller.translation.target == "en" && controller.model.language == "source", "Staged translation retains valid targets in its own lane")
        actions.stageSource(.book); actions.stageLanguage("zh-Hant")
        precondition(controller.book.language == "zh-Hant" && controller.model.language == "source")
        actions.stageSource(.screen)
        await settle()
        let before = await provider.calls
        precondition(gate.calls == 0 && before == 0, "Stepping all sources must never capture or infer")
        precondition(controller.presentation.destination == destination && controller.model.pendingCount == 2, "Dial staging cannot reroute or clear waiting work")
        precondition(actions.primaryLabel == "Read", "A deliberate source must take precedence over an old error/waiting capture")
        actions.performPrimary()
        await until { gate.pending != nil }; await settle()
        precondition(gate.calls == 1 && actions.primaryLabel == "Cancel", "Explicit primary must capture the staged screen source")
        actions.stageSource(.translation)
        precondition(actions.controlDestination == .summary && actions.primaryLabel == "Cancel", "Staging cannot steal Cancel from active capture")
        actions.performPrimary(); await settle()
        precondition(actions.retiring && actions.primaryLabel == "Finishing cancellation…")
        gate.finish(); await until { !controller.hasPendingCaptureWork }
        await controller.shutdown()
        print("PASS all-source stepping has zero capture/backend calls, explicit staged dispatch, language lanes, waiting preservation and Cancel ownership")
    }
    @MainActor static func unstagedLanguageRoutes() async throws {
        let provider = RadioReceiptProvider(), translator = RadioTranslationGate()
        let controller = ReaderController(provider: provider, integrationEnabled: false, translationProvider: translator)
        let actions = ReaderRadioActions(controller: controller)
        controller.book.changeLanguage("zh-Hant")
        try controller.submitTranslation(.init(kind: .selection, title: "Incoming translation", text: "Synthetic selected text.", sourceURL: nil))
        await until { await translator.calls == 1 }
        precondition(controller.presentation.destination == .translation && actions.primaryLabel == "Cancel")
        precondition(actions.outputLanguage == "zh-Hans" && !actions.allowsSourceLanguage,
            "Unstaged incoming translation must display its target and exclude Source language")
        precondition(actions.sourceLabel == ReaderRadioActions.Source.translation.label && actions.sourceIndex == 6,
            "Unstaged translation must display the translation source on the dial")
        controller.workspace.navigate(.book)
        actions.stageLanguage("en"); actions.stageLanguage("source")
        precondition(actions.outputLanguage == "en" && !actions.allowsSourceLanguage && controller.translation.target == "en",
            "Unstaged language controls follow active translation ownership and retain valid targets despite navigation")
        precondition(controller.model.language == "source" && controller.book.language == "zh-Hant")
        actions.performPrimary(); await translator.finish()
        await until { !controller.translation.hasPendingWork }
        precondition(actions.outputLanguage == "zh-Hant" && actions.allowsSourceLanguage,
            "After translation cleanup, unstaged controls must follow the current book route")
        precondition(actions.sourceLabel == ReaderRadioActions.Source.book.label && actions.sourceIndex == 5,
            "Unstaged book navigation must display the book source on the dial")
        actions.stageLanguage("zh-Hans")
        precondition(controller.book.language == "zh-Hans" && controller.model.language == "source" && controller.translation.target == "en")
        controller.workspace.navigate(.summary); actions.stageLanguage("en")
        actions.chooseSource(.translation) // Integration disabled: remember the explicit choice without clipboard access.
        controller.workspace.navigate(.book)
        precondition(actions.outputLanguage == "zh-Hans" && actions.allowsSourceLanguage,
            "A remembered explicit translation source must not override a later book route")
        actions.stageLanguage("source")
        precondition(controller.book.language == "source" && controller.translation.target == "en")
        controller.workspace.navigate(.translation)
        precondition(actions.outputLanguage == "en" && !actions.allowsSourceLanguage)
        actions.stageLanguage("zh-Hant")
        controller.workspace.navigate(.summary)
        precondition(actions.outputLanguage == "en" && actions.allowsSourceLanguage,
            "Unstaged controls must keep following subsequent navigation rather than the remembered source")
        precondition(actions.sourceLabel == ReaderRadioActions.Source.selection.label && actions.sourceIndex == 0)
        actions.stageLanguage("zh-Hans")
        precondition(controller.model.language == "zh-Hans" && controller.translation.target == "zh-Hant")
        controller.workspace.navigate(.book)
        actions.stepSource(1)
        precondition(actions.selectedSource == .translation && actions.sourceIndex == 6,
            "Stepping an unstaged book route must advance from book, not the remembered source")
        precondition(actions.outputLanguage == "zh-Hant" && !actions.allowsSourceLanguage,
            "An explicitly staged source still overrides the current navigation for language controls")
        actions.stageLanguage("en")
        precondition(controller.translation.target == "en" && controller.model.language == "zh-Hans")
        let calls = await provider.calls, translationCalls = await translator.calls
        precondition(calls == 0 && translationCalls == 1, "Language staging and navigation must not start extra inference")
        await controller.shutdown()
        print("PASS unstaged translation/book language routes, active ownership, remembered-source navigation and explicit staging")
    }
    @MainActor static func captureOwnership() async throws {
        precondition(RadioLanguage.simplified.readerText("Capturing screen area…") == "正在捕获屏幕区域…")
        precondition(RadioLanguage.traditional.readerText("Capturing screen area…") == "正在擷取螢幕區域…")
        for destination in [ReaderPresentationModel.Destination.book, .translation, .library] {
            let provider = RadioReceiptProvider(), gate = RadioCaptureGate(), translator = RadioTranslationGate()
            let controller = ReaderController(provider: provider, captureScreen: { try await gate.capture() },
                integrationEnabled: false, translationProvider: translator)
            let presentation = controller.presentation, workspace = controller.workspace
            let actions = ReaderRadioActions(controller: controller, openControls: workspace.navigate)
            let source = ReaderCapture(schemaVersion: 1, kind: .selection, title: "Retained receipt", text: "Synthetic source.", sourceURL: nil)
            controller.model.accept(source)
            await until { presentation.receipt != nil && !controller.model.hasPendingWork }
            let receipt = presentation.receipt!, revision = presentation.printRevision
            var reveals = 0
            controller.requestReveal = { reveals += 1 }
            workspace.navigate(destination)
            actions.chooseSource(.screen)
            await until { gate.pending != nil }; await settle()
            precondition(gate.calls == 1 && controller.hasPendingCaptureWork, "Screen route must start actual injected capture")
            precondition(workspace.operationDestination == .summary && actions.operationDestination == .summary,
                "Active screen capture must own Summary controls regardless of prior navigation")
            precondition(presentation.captureState == .active && presentation.isBusy && presentation.hasPendingWork && actions.busy && !actions.retiring)
            precondition(actions.status == "Capturing screen area…" && actions.title == "Screen area" && actions.sourceTitle == nil)
            precondition(presentation.isShowingPreviousReceipt && presentation.receipt?.id == receipt.id)
            precondition(presentation.destination == destination && reveals == 0, "Capture must start before any reveal/focus")
            try controller.submitTranslation(.init(kind: .selection, title: "Waiting", text: "Synthetic waiting translation.", sourceURL: nil))
            precondition(presentation.destination == destination && controller.translation.pendingCount == 1)
            actions.openControls(actions.operationDestination)
            precondition(presentation.destination == .summary, "Operation controls must route to the capture lane")
            workspace.navigate(.library); workspace.navigate(destination)
            actions.performPrimary(); await settle()
            precondition(presentation.captureState == .retiring && !presentation.isBusy && presentation.hasPendingWork && !actions.busy && actions.retiring,
                "Cancel must retire capture regardless of the visible destination")
            precondition(actions.primaryLabel == "Finishing cancellation…" && workspace.operationDestination == .summary)
            precondition(presentation.isShowingPreviousReceipt && presentation.receipt?.id == receipt.id)
            workspace.revealIncoming(.translation)
            precondition(presentation.destination == destination, "Retired capture must protect navigation from arrivals")
            let blockedCalls = await translator.calls
            precondition(blockedCalls == 0)
            controller.clearWaitingTranslations(); await settle()
            var publications = 0, modelPublications = 0
            let observation = presentation.objectWillChange.sink { publications += 1 }
            let modelObservation = controller.model.objectWillChange.sink { modelPublications += 1 }
            gate.finish(source) // A cancelled capture's late result must never become new inference.
            await until { !controller.hasPendingCaptureWork }; await settle()
            precondition(presentation.captureState == .idle && !presentation.hasPendingWork && !actions.busy && !actions.retiring && workspace.operationDestination == nil)
            precondition(publications > 0 && modelPublications == 0, "Final capture cleanup must publish without unrelated model changes")
            precondition(presentation.receipt?.id == receipt.id && presentation.printRevision == revision)
            let calls = await provider.calls
            precondition(calls == 1 && reveals == 0, "Cancelled capture must not infer, print or focus")
            withExtendedLifetime((observation, modelObservation)) {}
            // A subsequent capture proves admission reopens; waiting work starts only after its cleanup drains.
            actions.chooseSource(.screen); await until { gate.pending != nil }
            try controller.submitTranslation(.init(kind: .selection, title: "After drain", text: "Synthetic queued text.", sourceURL: nil))
            actions.performPrimary(); await settle()
            let stillBlocked = await translator.calls
            precondition(stillBlocked == 0 && gate.calls == 2)
            gate.finish()
            await until { await translator.calls == 1 }; await settle()
            precondition(workspace.operationDestination == .translation && actions.operationDestination == .translation && actions.busy)
            controller.cancelTranslation(); await translator.finish()
            await until { !controller.translation.hasPendingWork }; await settle()
            // Cover normal selector cancellation, capture failure, and successful capture→summary handoff.
            actions.chooseSource(.screen); await until { gate.pending != nil }
            precondition(presentation.receipt?.id == receipt.id && presentation.printRevision == revision)
            switch destination {
            case .book: gate.finish()
            case .translation: gate.fail()
            default:
                gate.finish(.init(schemaVersion: 1, kind: .screen, title: "New screen excerpt", text: "Synthetic screen text.", sourceURL: nil))
            }
            await until { !controller.hasPendingCaptureWork && !controller.model.hasPendingWork }; await settle()
            precondition(presentation.captureState == .idle && !presentation.hasPendingWork)
            if destination == .library {
                precondition(presentation.receipt?.id != receipt.id && presentation.receipt?.title == "New screen excerpt")
                precondition(presentation.printRevision == revision + 1 && !presentation.isShowingPreviousReceipt)
                let completedCalls = await provider.calls
                precondition(completedCalls == 2)
            } else {
                precondition(presentation.receipt?.id == receipt.id && presentation.printRevision == revision && presentation.isShowingPreviousReceipt)
                let unchangedCalls = await provider.calls
                precondition(unchangedCalls == 1)
            }
            await controller.shutdown()
            print("PASS synthetic capture from \(destination): ownership, previous receipt, arrivals, Cancel, retired cleanup, drained publication and queue admission")
        }
    }
    @MainActor static func capture(_ host: NSHostingView<RadioView>, window: NSWindow) -> Data {
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        host.layoutSubtreeIfNeeded(); window.displayIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { fatalError("Missing fixture bitmap") }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { fatalError("Missing fixture PNG") }
        return data
    }
    @MainActor static func until(_ predicate: @escaping @MainActor () async -> Bool) async {
        for _ in 0..<1000 { if await predicate() { return }; try? await Task.sleep(for: .milliseconds(5)) }; fatalError("Timed out")
    }
    @MainActor static func settle() async { for _ in 0..<20 { await Task.yield() }; try? await Task.sleep(for: .milliseconds(15)) }
}
