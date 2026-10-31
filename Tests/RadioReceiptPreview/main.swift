import AppKit
import SwiftUI
import Vision

@main struct ReceiptPreviewTests {
    @MainActor static func main() async throws {
        precondition(RadioReceiptPreview.isFixtureProcess, "Fixture settings must use the isolated login-service adapter")
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        try await citationFocus()
        try await renderStabilizationDeadline()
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
    @MainActor static func citationFocus() async throws {
        for (scenario, sourceID) in [(RadioReceiptPreview.Scenario.translation, 2), (.book, 1)] {
            let sample = try await RadioReceiptPreview.Session.make(scenario)
            let presentation = sample.controller.presentation
            presentation.expandReceipt(); presentation.focusSource(sourceID)
            let snapshot = presentation.expandedReceipt!
            let source = snapshot.sources.first { $0.id == sourceID }!
            let original: String
            switch snapshot.detail {
            case .book(let document, _): original = document.sources.first { $0.id == sourceID }!.text
            case .translation(let document, _): original = document.blocks.first { $0.id == sourceID }!.text
            default: preconditionFailure("Code focus fixtures must use original Book/Translation identities")
            }
            precondition(source.text == original && source.text.contains("\n    "), "Original ID and exact code whitespace must survive citation routing")
            let printRevision = presentation.printRevision, providerCalls = await sample.provider.calls
            let host = NSHostingView(rootView: RadioReceiptPreview.workspace(sample))
            let window = NSWindow(contentRect: CGRect(x: -2000, y: -2000, width: 620, height: 690), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false; window.contentView = host
            host.frame = CGRect(origin: .zero, size: CGSize(width: 620, height: 690))
            window.orderFront(nil)
            try await RadioReceiptPreview.settleNativeLayout(host)
            let lines = try visibleLines(host, name: "initial-\(scenario)")
            print("Native \(scenario) visible text: \(lines.joined(separator: " | "))"); fflush(stdout)
            precondition(codeIsVisible(lines, scenario: scenario),
                "Fresh mounted \(scenario) citation must bring exact original source \(sourceID) code fully into the viewport")
            precondition(presentation.expandedReceipt?.id == snapshot.id && presentation.printRevision == printRevision, "Rendering a citation cannot replace or print the retained result")
            let afterCalls = await sample.provider.calls
            precondition(afterCalls == providerCalls, "Rendering a citation must not infer")
            window.close(); await sample.shutdown()
        }
        print("PASS native citation render: first-mounted original Book/Translation code, exact typed sources/no print/no inference")
    }
    @MainActor static func renderStabilizationDeadline() async throws {
        let host = NSView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        let changingLayout = Task { @MainActor in
            while !Task.isCancelled {
                host.frame.size.width += 1
                try? await Task.sleep(for: .milliseconds(8))
            }
        }
        defer { changingLayout.cancel() }
        do {
            try await RadioReceiptPreview.settleNativeLayout(host)
            preconditionFailure("Continuously changing fixture layout must fail within the bounded render deadline")
        } catch let error as ReaderError {
            precondition(error.message.contains("did not stabilize"))
        }
        print("PASS native render stabilization rejects continuously changing geometry at its bounded deadline")
    }
    static func codeIsVisible(_ lines: [String], scenario: RadioReceiptPreview.Scenario) -> Bool {
        let text = lines.joined(separator: " ").lowercased()
        return text.contains("while low") && text.contains("mid =") && (scenario != .book || text.contains("compare(values"))
    }
    @MainActor static func visibleLines<Content: View>(_ host: NSHostingView<Content>, name: String) throws -> [String] {
        host.layoutSubtreeIfNeeded(); host.window?.displayIfNeeded()
        let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let root = URL(fileURLWithPath: "/private/tmp/CatechoReceiptCitationTests", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try bitmap.representation(using: .png, properties: [:])!.write(to: root.appendingPathComponent(name + ".png"))
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate; request.recognitionLanguages = ["en-US"]; request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: bitmap.cgImage!, options: [:]).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    }
    @MainActor static func settle() async { for _ in 0..<8 { await Task.yield() }; try? await Task.sleep(for: .milliseconds(100)) }
}
