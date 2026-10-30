import AppKit
import SwiftUI

@main struct ReceiptPreviewTests {
    @MainActor static func main() async throws {
        precondition(RadioReceiptPreview.isFixtureProcess, "Fixture settings must use the isolated login-service adapter")
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let session = try await RadioReceiptPreview.Session.make(.article)
        precondition(!session.controller.integrationEnabled)
        let id = session.controller.presentation.receipt!.id
        let revision = session.controller.presentation.printRevision
        let desktop = DesktopController(receiptPreview: session)
        desktop.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        await settle()
        let panel = app.windows.first { $0.title == "Catecho Receipt · Synthetic Preview" }!
        precondition(panel.isVisible && panel.frame.width == 374 && panel.frame.height > 416)
        let host = panel.contentView
        desktop.reveal(); await settle()
        precondition(panel.contentView === host, "Repeated reveal must retain the mounted radio host")
        session.model.settingsOpen = true; await settle()
        precondition(panel.frame.height == 416)
        session.model.settingsOpen = false; await settle()
        precondition(panel.frame.height > 416)
        desktop.tuck(); await settle()
        precondition(panel.frame.width == 54)
        desktop.reveal(); await settle()
        precondition(panel.frame.width == 374 && panel.frame.height > 416)
        precondition(session.controller.presentation.receipt!.id == id && session.controller.presentation.printRevision == revision)
        precondition(NSApp.servicesProvider == nil, "Fixture must not register a Service provider")
        let calls = await session.provider.calls
        precondition(calls == 0, "Reveal/settings/tuck and restored results cannot infer")
        let actions = ReaderRadioActions(controller: session.controller, layout: session.layout, openControls: { _ in })
        for source in ReaderRadioActions.Source.allCases where source != .screen { actions.chooseSource(source) }
        let afterSources = await session.provider.calls
        precondition(afterSources == 0, "Fixture source controls must not read personal data or infer")
        desktop.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        panel.close(); await session.shutdown()
        print("PASS isolated real Desktop lifecycle: mount/reveal/settings/tuck/restore, no replay/provider/Services")
        for scenario in [RadioReceiptPreview.Scenario.book, .partial, .question, .translation, .captureActive, .captureRetiring, .compact, .displayOnly] {
            let sample = try await RadioReceiptPreview.Session.make(scenario)
            if scenario == .captureActive || scenario == .captureRetiring {
                precondition(sample.controller.workspace.operationDestination == .summary)
                precondition(sample.controller.presentation.captureState == (scenario == .captureActive ? .active : .retiring))
                precondition(sample.controller.presentation.isShowingPreviousReceipt, "Actual prior book/translation snapshots must remain labelled previous during capture and cleanup")
            }
            if scenario == .book { precondition(sample.controller.presentation.receipt?.sources.first?.text.contains("\n    mid") == true, "Book code fixture must retain exact indentation") }
            if scenario == .translation { precondition(sample.controller.presentation.receipt?.sources.first(where: { $0.id == 2 })?.text.contains("\n        mid") == true, "Translation code fixture must retain original block identity/indentation") }
            if scenario == .partial { precondition(sample.controller.presentation.receipt?.completeness.isComplete == false) }
            if scenario == .question || scenario == .translation { precondition(sample.controller.presentation.receipt?.savePayload == nil) }
            if scenario == .compact { precondition(sample.layout.style == .compact) }
            if scenario == .displayOnly { precondition(sample.layout.style == .displayOnly) }
            await sample.shutdown()
        }
        let quitting = try await RadioReceiptPreview.Session.make(.captureActive)
        quitting.controller.stop()
        var drained = false
        let shutdown = Task { await quitting.controller.shutdown(); drained = true }
        try? await Task.sleep(for: .milliseconds(1100))
        let completedWithoutManualRelease = drained
        // Release the intentionally gated old implementation before failing RED.
        quitting.capture.finish(); await shutdown.value; await quitting.shutdown()
        precondition(completedWithoutManualRelease, "Quit must drain generated capture cleanup without a manual fixture change")
        print("PASS generated capture cancellation drains on Quit without a manual fixture change")
        print("PASS synthetic typed fixture coverage: partial/Q&A/translation/capture ownership and compact fallbacks")
    }
    @MainActor static func settle() async { for _ in 0..<8 { await Task.yield() }; try? await Task.sleep(for: .milliseconds(100)) }
}
