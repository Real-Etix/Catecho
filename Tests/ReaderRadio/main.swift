import AppKit
import SwiftUI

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
@main struct ReaderRadioTests {
    @MainActor static func main() async throws {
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
        precondition(actions.consumePrint(visible: true, reduceMotion: false), "The first visible completion must feed its paper")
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
        precondition(paper.paperOriginY == paper.clipFrame.minY && paper.contactLip.maxY == paper.paperOriginY)
        print("PASS combined presentation preserves saved anchors, exact drag deltas and midpoint aperture geometry")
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
