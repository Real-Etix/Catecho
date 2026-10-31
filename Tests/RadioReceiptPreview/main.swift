import AppKit
import SwiftUI
import Vision

@main struct ReceiptPreviewTests {
    @MainActor static func main() async throws {
        precondition(RadioReceiptPreview.isFixtureProcess, "Fixture settings must use the isolated login-service adapter")
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        if CommandLine.arguments.contains("--review-metadata") { try await receiptMetadata(); return }
        if CommandLine.arguments.contains("--review-language") { try await stagedSummaryLanguage(); return }
        if CommandLine.arguments.contains("--review-information-layout") { try await informationLayout(); return }
        try await informationLayout()
        try await receiptMetadata()
        try await stagedSummaryLanguage()
        try await mountedFlipTimeline()
        try await detachedSessionOnly()
        try await integratedPaperFeed()
        try await citationFocus()
        try await renderStabilizationDeadline()
        let idle = try await RadioReceiptPreview.Session.make(.idle)
        precondition(idle.controller.presentation.receipt == nil, "Fresh static idle must remain empty")
        try await idle.prepare(.article)
        let retainedID = idle.controller.presentation.receipt!.id
        try await idle.prepare(.idle)
        precondition(idle.controller.presentation.receipt?.id == retainedID, "Interactive idle is accurately labelled as retaining the preceding result")
        await idle.shutdown()
        print("PASS fresh idle remains empty; interactive idle retains its explicitly labelled previous result")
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
        precondition(panel.frame.height > 416, "Flips reserve the receipt layout while hiding the paper")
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
    @MainActor static func informationLayout() async throws {
        for appearance in ["Classic", "Flat"] {
            for language in [RadioLanguage.english, .simplified, .traditional] {
                let session = try await RadioReceiptPreview.Session.make(.idle, language: language, appearance: appearance)
                session.model.channel = .codex
                session.model.codex.window = .hour
                let actions = ReaderRadioActions(controller: session.controller, layout: session.layout, openControls: { _ in })
                actions.setMode(.feed)
                let name = "information-codex-\(appearance)-\(language.rawValue)"
                _ = try await mountedLines(ReaderRadioHost(model: session.model, actions: actions),
                    size: CGSize(width: 374, height: 416), name: name)
                if language == .english {
                    let imageURL = URL(fileURLWithPath: "/private/tmp/CatechoReceiptCitationTests/\(name).png")
                    let bitmap = NSBitmapImageRep(data: try Data(contentsOf: imageURL))!
                    let request = VNRecognizeTextRequest(); request.recognitionLevel = .accurate
                    request.recognitionLanguages = ["en-US"]; request.usesLanguageCorrection = false
                    try VNImageRequestHandler(cgImage: bitmap.cgImage!, options: [:]).perform([request])
                    let lines = request.results ?? []
                    guard let tabs = lines.first(where: { $0.topCandidates(1).first!.string.contains("Feed") }),
                          let footer = lines.first(where: { $0.topCandidates(1).first!.string.contains("LAST RECORD") }),
                          let caption = lines.first(where: { $0.topCandidates(1).first!.string.contains("CHANNEL") }) else {
                        throw ReaderError("Information navigation, status and dial caption must remain visible")
                    }
                    let top = (1 - tabs.boundingBox.maxY) * 416
                    let bottom = (1 - footer.boundingBox.minY) * 416
                    let captionBottom = (1 - caption.boundingBox.minY) * 416
                    print("Information \(appearance): navigation top=\(top), status bottom=\(bottom), caption bottom=\(captionBottom)"); fflush(stdout)
                    // The integrated LCD spans y=54...306. Keep breathing room at
                    // both ends, and keep the hardware caption above the outlet.
                    precondition(top >= 60, "Information navigation must keep its top inset inside the LCD")
                    precondition(bottom <= 298, "Information status must keep at least eight points of bottom inset inside the LCD")
                    precondition(captionBottom <= 386, "The channel label must stay on the casing above the outlet")
                }
                if appearance == "Classic" && language == .english {
                    _ = try await mountedLines(RadioView(model: session.model, previewLabel: "PREVIEW"),
                        size: CGSize(width: 374, height: 416), name: "information-standalone-codex")
                    session.model.channel = .ai
                    _ = try await mountedLines(ReaderRadioHost(model: session.model, actions: actions),
                        size: CGSize(width: 374, height: 416), name: "information-news")
                }
                let calls = await session.provider.calls
                precondition(calls == 0, "Information layout checks must not start inference")
                await session.shutdown()
            }
        }
        print("PASS native Information layout: inset navigation/status, visible channel caption and eight generated language/material/news/standalone frames")
    }
    @MainActor static func integratedPaperFeed() async throws {
        let sample = try await RadioReceiptPreview.Session.make(.article)
        let snapshot = sample.controller.presentation.receipt!, layout = sample.layout
        for progress: CGFloat in [0, 0.15, 0.45, 1] {
            let surface = ReaderReceiptSurface(snapshot: snapshot, layout: layout, feedProgress: progress)
            let lines = try await mountedLines(surface, size: layout.clipFrame.size, name: "integrated-feed-\(progress)")
            let text = lines.joined(separator: " ").lowercased()
            if progress == 0 { precondition(text.isEmpty, "No paper or tools may render above or below the outlet before feed starts") }
            else if progress < 1 { precondition(text.contains("save") && text.contains("expand"), "The joined tool strip travels with the emerging paper") }
            else { precondition(text.contains("copy") && text.contains("save") && text.contains("expand"), "The complete slip includes its full-width integrated tool strip") }
        }
        let earlyY = try expandToolCenter(in: "integrated-feed-0.15")
        let finalY = try expandToolCenter(in: "integrated-feed-1.0")
        precondition(earlyY - finalY > 0.5, "The native Expand label must move downward with the paper, rather than be wiped in at its final position")
        for scenario in [RadioReceiptPreview.Scenario.question, .translation] {
            let session = try await RadioReceiptPreview.Session.make(scenario)
            let surface = ReaderReceiptSurface(snapshot: session.controller.presentation.receipt!, layout: session.layout)
            let text = try await mountedLines(surface, size: session.layout.clipFrame.size, name: "integrated-tools-\(scenario)").joined(separator: " ").lowercased()
            precondition(text.contains("copy") && text.contains("expand") && !text.contains("save"), "Session-only receipts omit Save")
            await session.shutdown()
        }
        await sample.shutdown()
        try await RadioReceiptPreview.renderFeedStages(to: URL(fileURLWithPath: "/private/tmp/CatechoReaderControlsTask2", isDirectory: true))
        let imageURL = URL(fileURLWithPath: "/private/tmp/CatechoReaderControlsTask2/feed-Classic-1.0.png")
        let image = NSBitmapImageRep(data: try Data(contentsOf: imageURL))!.cgImage!
        let request = VNRecognizeTextRequest(); request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]; request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        guard let caption = request.results?.first(where: { $0.topCandidates(1).first?.string.lowercased() == "video link" }) else {
            throw ReaderError("The concise selected source must be readable beneath the dial")
        }
        // The root starts inside the case; the caption must remain above its
        // exterior lip, rather than above that hidden internal paper origin.
        precondition((1 - caption.boundingBox.minY) * layout.presentationFrame.height <= layout.contactLip.minY,
                     "The dial caption must fit on the ivory body, above the exterior lip")
        print("PASS native integrated paper/tools: 0/early/intermediate/complete clipping, session-only Save omission and fixed-casing render stages")
    }
    static func expandToolCenter(in name: String) throws -> CGFloat {
        let url = URL(fileURLWithPath: "/private/tmp/CatechoReceiptCitationTests/\(name).png")
        guard let image = NSBitmapImageRep(data: try Data(contentsOf: url))?.cgImage else { throw ReaderError("Missing native paper feed fixture") }
        let request = VNRecognizeTextRequest(); request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]; request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        guard let tool = request.results?.first(where: { $0.topCandidates(1).first?.string.lowercased().contains("expand") == true }) else {
            throw ReaderError("The joined native Expand tool did not emerge with the paper")
        }
        return tool.boundingBox.midY
    }
    @MainActor static func receiptMetadata() async throws {
        let document = ReaderBookPreview.document(format: .pdf)
        let plan = try ReaderBookPlan.make(document: document, unitIDs: [1, 2, 3])
        let note = ReaderSummary(tldr: "Keep exact evidence close.", points: [.init(text: "Check original code.", sourceIDs: [1])])
        let snapshots = try [false, true].map { complete in
            let chunks = plan.chunks.prefix(complete ? plan.chunks.count : 1).map { chunk in
                ReaderBookChunkResult(chunk: chunk, summary: .init(tldr: "Section summary.", points: [.init(text: "Evidence", sourceIDs: chunk.sourceIDs)]))
            }
            return try ReaderReceiptSnapshot.book(id: complete ? "complete" : "partial", document: document,
                result: .init(schemaVersion: 1, documentID: document.id, unitIDs: [1, 2, 3], language: "en", chunks: chunks, overview: complete ? note : nil))
        }
        for snapshot in snapshots {
            for height: CGFloat in [72, 96, 170, 200, 229, 280] {
                for previous in [false, true] {
                    let layout = ReaderReceiptLayout(anchor: CGRect(x: 0, y: 0, width: 54, height: 126),
                        visibleFrame: CGRect(x: 0, y: 0, width: 900, height: height + 384 + ReaderReceiptLayout.toolsHeight + 12), left: true,
                        hasReceipt: true, preferredPaperHeight: height)
                    let lines = try await mountedLines(ReaderReceiptView(snapshot: snapshot, layout: layout, previous: previous),
                        size: CGSize(width: 286, height: height), name: "metadata-\(snapshot.id)-\(Int(height))-\(previous)")
                    let text = lines.joined(separator: " ").lowercased()
                    print("Metadata \(snapshot.id)/\(height)/previous=\(previous): \(text)"); fflush(stdout)
                    precondition(text.contains("book receipt"), "Every size and previous variant must retain result kind")
                    precondition(text.contains("physical pages") && (text.contains("1-3") || text.contains("1–3")), "Actual covered page range must survive short paper")
                    precondition(text.contains("missing readable text") && text.contains("1"), "Complete or partial summaries must disclose unreadable selected locations")
                    if !snapshot.completeness.isComplete {
                        precondition(text.contains("incomplete") && text.contains("1/2"), "Compact paper must disclose incomplete extraction coverage")
                    }
                    if previous { precondition(text.contains("previous result"), "Previous status cannot replace kind") }
                }
            }
        }
        let question = try await RadioReceiptPreview.Session.make(.question)
        let layout = question.layout
        let lines = try await mountedLines(ReaderReceiptView(snapshot: question.controller.presentation.receipt!, layout: layout),
            size: CGSize(width: 286, height: layout.paperHeight), name: "metadata-question")
        precondition(lines.joined(separator: " ").contains("Book answer") && !lines.joined(separator: " ").contains("TLDR"), "Completed book answers cannot be labelled TLDR")
        await question.shutdown()
        print("PASS native receipt metadata: kind/scope/previous/incomplete/extraction at 72/96/170/200/229/280 and explicit Book answer")
    }
    @MainActor static func stagedSummaryLanguage() async throws {
        let sample = try await RadioReceiptPreview.Session.make(.article)
        let controller = sample.controller, id = sample.controller.presentation.receipt!.id
        controller.workspace.navigate(.summary)
        controller.model.stageLanguage("zh-Hans")
        let calls = await sample.provider.calls
        let lines = try await mountedLines(RadioReceiptPreview.workspace(sample), size: CGSize(width: 620, height: 690), name: "summary-staged-language")
        let text = lines.joined(separator: " ")
        print("Staged Summary visible text: \(text)"); fflush(stdout)
        precondition(text.contains("Result language") && text.contains("English"), "Summary controls must label the actual retained result language")
        precondition(text.contains("New target selected") && text.contains("Retry"), "Summary must explain the staged target until explicit Retry")
        let after = await sample.provider.calls
        precondition(calls == after && controller.model.resultLanguage == "en" && controller.presentation.receipt?.id == id, "Target changes must retain result identity and must not infer")
        await sample.shutdown()
        print("PASS native Summary actual-language label and staged-target notice without inference or receipt relabelling")
    }
    @MainActor static func mountedFlipTimeline() async throws {
        let sample = try await RadioReceiptPreview.Session.make(.article)
        sample.model.settingsOpen = true
        let controller = sample.controller, presentation = controller.presentation
        let oldID = presentation.receipt!.id
        let actions = ReaderRadioActions(controller: controller, layout: sample.layout)
        let host = NSHostingView(rootView: ReaderRadioHost(model: sample.model, actions: actions))
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -2000, y: -2000), size: sample.layout.presentationFrame.size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = host; window.orderFront(nil)
        defer { window.close() }
        try await RadioReceiptPreview.settleNativeLayout(host)
        precondition(!actions.faceState.frontReady)
        controller.model.accept(.init(schemaVersion: 1, kind: .selection, title: "Flip-held generated result", text: RadioReceiptPreview.Session.code, sourceURL: nil))
        await RadioReceiptPreview.until { presentation.receipt?.id != oldID && presentation.pendingPrintRevision != nil }
        let pending = presentation.pendingPrintRevision!, revision = presentation.printRevision
        precondition(!actions.faceState.frontReady && !actions.consumePrint(visible: true, reduceMotion: false))
        precondition(presentation.pendingPrintRevision == pending, "Mounted back must retain the generated print")
        sample.model.settingsOpen = false
        try await Task.sleep(for: .milliseconds(90))
        precondition(!actions.faceState.frontReady && presentation.pendingPrintRevision == pending,
            "Early actual return animation cannot admit paper or actions")
        let early = try visibleLines(host, name: "flip-return-intermediate").joined(separator: " ").lowercased()
        precondition(!early.contains("reading receipt") && !early.contains("copy") && !early.contains("expand"),
            "Sampled intermediate native return frame has neither paper metadata nor action strip")
        print("Flip intermediate: frontReady=false pending=\(pending) paper=false actions=false")
        await RadioReceiptPreview.until { actions.faceState.frontReady && presentation.pendingPrintRevision == nil }
        precondition(presentation.printRevision == revision && !actions.consumePrint(visible: true, reduceMotion: false))
        try await Task.sleep(for: .milliseconds(1900))
        let completed = try visibleLines(host, name: "flip-return-completed").joined(separator: " ").lowercased()
        precondition(completed.contains("reading receipt") && completed.contains("copy") && completed.contains("expand"))
        precondition(presentation.pendingPrintRevision == nil && presentation.printRevision == revision)
        print("Flip completed: frontReady=true pending=nil admitted=1 paper=true actions=true")
        await sample.shutdown()
        print("PASS mounted ReaderRadioHost actual SwiftUI completion holds pending back print, hides intermediate paper/actions and admits exactly once")
    }
    @MainActor static func detachedSessionOnly() async throws {
        for scenario in [RadioReceiptPreview.Scenario.question, .translation] {
            let sample = try await RadioReceiptPreview.Session.make(scenario)
            let controller = sample.controller, snapshot = controller.presentation.receipt!
            precondition(snapshot.savePayload == nil)
            controller.detachReceipt(snapshot, layout: sample.layout)
            let panel = controller.detachedReceipts.entries[snapshot.id]!.panel
            try await RadioReceiptPreview.settleNativeLayout(panel.contentView!)
            let host = panel.contentView as! NSHostingView<ReaderDetachedReceiptView>
            let text = try visibleLines(host, name: "detached-\(scenario)").joined(separator: " ").lowercased()
            precondition(text.contains("copy") && text.contains("expand") && !text.contains("save"))
            controller.saveReceipt(snapshot)
            precondition(controller.workspace.savingSnapshotID == nil && !controller.library.isBusy && !controller.books.isBusy)
            await sample.shutdown()
            precondition(controller.detachedReceipts.entries.isEmpty)
        }
        print("PASS native detached question/translation reuse joined surface and omit Save without persistence or shutdown leaks")
    }
    @MainActor static func mountedLines<Content: View>(_ content: Content, size: CGSize, name: String) async throws -> [String] {
        let host = NSHostingView(rootView: content)
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -2000, y: -2000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = host; host.frame = CGRect(origin: .zero, size: size)
        window.orderFront(nil); defer { window.close() }
        try await RadioReceiptPreview.settleNativeLayout(host)
        return try visibleLines(host, name: name)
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
