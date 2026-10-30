import Foundation
import AppKit

actor ControlledTranslator: ReaderTranslating {
    var calls: [(String, String)] = []
    var continuations: [CheckedContinuation<ReaderTranslationResult, Error>] = []
    func translate(document: ReaderTranslationDocument, language: String) async throws -> ReaderTranslationResult {
        calls.append((document.selection.text, language))
        return try await withCheckedThrowingContinuation { continuations.append($0) }
    }
    func finish(fail: Bool = false) {
        let continuation = continuations.removeFirst()
        if fail { continuation.resume(throwing: ReaderError("Synthetic failure")) }
        else { continuation.resume(returning: .init(translations: [.init(sourceID: 1, text: "译文")], meaning: "Meaning", terms: [], structures: [], ambiguity: "", examples: [])) }
    }
    var count: Int { calls.count }
}
struct NeverSummary: ReaderSummarizing {
    func summarize(document: ReaderDocument, language: String) async throws -> ReaderSummary { throw ReaderError("Unexpected summary") }
}
actor AdmissionGate: ReaderSummarizing, ReaderBookGenerating, ReaderBookQuestionGenerating, ReaderBookExtracting {
    var continuation: CheckedContinuation<Void, Never>?
    var started: Bool { continuation != nil }
    func pause() async { await withCheckedContinuation { continuation = $0 } }
    func finish() { continuation?.resume(); continuation = nil }
    func capture() async -> ReaderCapture? { await pause(); return nil }
    func summarize(document: ReaderDocument, language: String) async throws -> ReaderSummary {
        await pause(); return .init(tldr: "Retained", points: [.init(text: "Retained", sourceIDs: [1])])
    }
    func summarize(prompt: ReaderBookPrompt, language: String) async throws -> ReaderSummary {
        await pause(); return .init(tldr: "Retained book", points: [.init(text: "Retained", sourceIDs: prompt.items.flatMap(\.sourceIDs))])
    }
    func answer(prompt: ReaderBookQuestionPrompt) async throws -> ReaderBookAnswer {
        await pause(); return .init(status: .supported, answer: "Retained answer", points: [.init(text: "Retained", sourceIDs: prompt.sourceIDs)])
    }
    func extract(url: URL) async throws -> ReaderBookDocument { await pause(); return ReaderBookPreview.document() }
}
struct ImmediateQuestion: ReaderBookQuestionGenerating {
    func answer(prompt: ReaderBookQuestionPrompt) async throws -> ReaderBookAnswer {
        .init(status: .supported, answer: "Retained answer", points: [.init(text: "Retained", sourceIDs: prompt.sourceIDs)])
    }
}
struct FixtureExtractor: ReaderBookExtracting {
    func extract(url: URL) async throws -> ReaderBookDocument { ReaderBookPreview.document() }
}
@main struct TranslationTests {
    @MainActor static func wait(line: UInt = #line, _ condition: @escaping @MainActor () async -> Bool) async {
        for _ in 0..<300 { if await condition() { return }; try? await Task.sleep(for: .milliseconds(5)) }
        fatalError("Timed out waiting for synthetic state requested at line \(line)")
    }
    static func selection(_ text: String = "Synthetic excerpt") -> ReaderTranslationSelection { .init(kind: .selection, title: "Fixture", text: text, sourceURL: nil) }
    @MainActor static func main() async throws {
        try await clearLargeWaitingSnapshot()
        try await admissionAndInbox()
        let provider = ControlledTranslator()
        let controller = ReaderController(provider: NeverSummary(), integrationEnabled: false, translationProvider: provider)
        let model = controller.translation
        try controller.submitTranslation(selection())
        await wait { await provider.count == 1 }
        precondition(model.isBusy && model.hasPendingWork)
        model.changeTarget("en")
        let stagedCount = await provider.count
        precondition(stagedCount == 1, "Changing target must only stage")
        try controller.submitTranslation(selection("Second"))
        precondition(model.pendingCount == 1 && model.waiting[0].language == "en")
        controller.retryReading(); controller.summarizeBookSelection(); controller.askBookSelection()
        precondition(controller.model.document == nil && controller.book.document == nil)
        await provider.finish()
        await wait { await provider.count == 2 }
        precondition(model.document?.selection.text == "Second")
        await provider.finish()
        await wait { !model.hasPendingWork }
        precondition(model.resultLanguage == "en" && model.copyTranslation == "译文")
        model.changeTarget("zh-Hant")
        precondition(model.resultLanguage == "en")
        try controller.submitTranslation(selection("Failure"))
        await wait { await provider.count == 3 }; await provider.finish(fail: true)
        await wait { !model.hasPendingWork }; precondition(model.error != nil)
        controller.retryTranslation()
        await wait { await provider.count == 4 }
        controller.cancelTranslation(); controller.cancelTranslation()
        try controller.submitTranslation(selection("After cancellation"))
        precondition(model.pendingCount == 1 && model.hasPendingWork)
        await provider.finish()
        await wait { await provider.count == 5 }
        precondition(model.document?.selection.text == "After cancellation" && model.result == nil)
        for index in 0..<20 { try controller.submitTranslation(selection("Queued \(index)")) }
        do { try controller.submitTranslation(selection("Overflow")); fatalError("Overflow accepted") } catch {}
        precondition(model.waiting.count == 20 && model.error != nil)
        controller.clearWaitingTranslations(); precondition(model.pendingCount == 0 && model.isBusy)
        await provider.finish(); await wait { !model.hasPendingWork }
        do { try controller.submitTranslation(selection(" ")); fatalError("Blank accepted") } catch {}
        do { try controller.submitTranslation(selection(String(repeating: "字", count: 4001))); fatalError("Oversized accepted") } catch {}
        let pb = NSPasteboard.withUniqueName(); defer { pb.releaseGlobally() }
        pb.setString("  Service\r\ntext  ", forType: .string)
        var received: ReaderTranslationSelection?
        let service = ReaderTranslationService { received = $0 }
        var message: NSString?
        let before = pb.changeCount, start = Date()
        service.translateSelection(pb, userData: nil, error: &message)
        precondition(Date().timeIntervalSince(start) < 0.1 && message == nil)
        precondition(received?.text == "  Service\ntext  " && received?.title == "Selected text")
        precondition(pb.changeCount == before && pb.string(forType: .string) == "  Service\r\ntext  ")
        pb.clearContents(); pb.setString(String(repeating: "x", count: 12001), forType: .string)
        message = nil; service.translateSelection(pb, userData: nil, error: &message)
        precondition(message != nil && received?.text == "  Service\ntext  ")
        pb.clearContents(); message = nil; service.translateSelection(pb, userData: nil, error: &message)
        precondition(message != nil)
        await controller.shutdown()
        do { try controller.submitTranslation(selection()); fatalError("Shutdown accepted") } catch {}
        print("PASS translation model: explicit requests, staged targets, FIFO, cancellation cleanup, limits, errors, Service and shutdown")
    }
    @MainActor static func admissionAndInbox() async throws {
        let input = URL(fileURLWithPath: "/synthetic.epub")
        let capture = ReaderCapture(schemaVersion: 1, kind: .selection, title: "Retained", text: "Retained source", sourceURL: nil)
        for kind in ["capture", "reader", "book", "question", "extraction"] {
            let gate = AdmissionGate(), translator = ControlledTranslator()
            let controller = ReaderController(provider: gate, captureScreen: { await gate.capture() }, integrationEnabled: false,
                bookExtractor: kind == "extraction" ? gate : FixtureExtractor(), bookProvider: gate, questionProvider: gate,
                translationProvider: translator)
            if kind == "capture" { controller.readScreen() }
            if kind == "reader" { controller.model.accept(capture) }
            if ["book", "question", "extraction"].contains(kind) {
                controller.book.importBook(input)
                if kind != "extraction" {
                    await wait { !controller.book.hasPendingWork }
                    if kind == "book" { controller.summarizeBookSelection() }
                    else { controller.book.questions.updateQuestion("Why?"); controller.askBookSelection() }
                }
            }
            await wait { await gate.started }
            try controller.submitTranslation(selection(kind))
            precondition(controller.translation.pendingCount == 1 && !controller.translation.isBusy)
            // Retired cancellation must retain admission until the suspended
            // provider actually returns; no timer or unrelated edit pumps it.
            if kind == "capture" || kind == "reader" { controller.cancel() }
            else if kind == "question" { controller.book.questions.cancel() }
            else { controller.book.cancel() }
            try? await Task.sleep(for: .milliseconds(20))
            let blocked = await translator.count; precondition(blocked == 0)
            await gate.finish()
            await wait { await translator.count == 1 }
            await translator.finish(); await wait { !controller.translation.hasPendingWork }
            await controller.shutdown()
        }
        print("PASS translation admission drains capture, reader, book, extraction and question cleanup without edits")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("translation-inbox-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inbox = ReaderInbox(directory: directory), gate = AdmissionGate(), translator = ControlledTranslator()
        let controller = ReaderController(provider: gate, integrationEnabled: false, translationProvider: translator, translationInbox: inbox)
        controller.model.accept(capture); await wait { await gate.started }
        for index in 0..<20 { try controller.submitTranslation(selection("Memory \(index)")) }
        for index in 0..<3 {
            let request = ReaderTranslationRequest(type: "translation-request", schemaVersion: 1, selection: selection("Disk \(index)"))
            try JSONEncoder().encode(request).write(to: directory.appendingPathComponent("translation-\(index).json"))
        }
        try JSONEncoder().encode(capture).write(to: directory.appendingPathComponent("summary.json"))
        controller.pollTranslationRequests()
        let diskWaiting = try inbox.pendingTranslationCount(); precondition(controller.translation.pendingCount == 23 && diskWaiting == 3)
        controller.clearWaitingTranslations()
        let summaries = try inbox.pendingCount(); precondition(controller.translation.pendingCount == 0 && summaries == 1)
        try Data("malformed".utf8).write(to: directory.appendingPathComponent("translation-a.json"))
        try JSONEncoder().encode(ReaderTranslationRequest(type: "translation-request", schemaVersion: 1, selection: selection())).write(to: directory.appendingPathComponent("translation-b.json"))
        controller.clearWaitingTranslations()
        let cleared = try inbox.pendingTranslationCount(); precondition(cleared == 0)
        try JSONEncoder().encode(ReaderTranslationRequest(type: "translation-request", schemaVersion: 1, selection: selection())).write(to: directory.appendingPathComponent("translation-next.json"))
        controller.pollTranslationRequests()
        precondition(controller.translation.pendingCount == 1)
        await gate.finish(); await wait { await translator.count == 1 }
        let summary = controller.model.copyText, revision = controller.model.revision
        let retainedSummaries = try inbox.pendingCount(); precondition(!summary.isEmpty && retainedSummaries == 1)
        await translator.finish(); await wait { !controller.translation.hasPendingWork }
        precondition(controller.model.copyText == summary && controller.model.revision == revision)
        await controller.shutdown()
        print("PASS translation inbox preserves disk waiters at capacity, clears malformed lane and leaves summary state intact")
        let savedTranslator = ControlledTranslator()
        let preserved = ReaderController(provider: NeverSummary(), integrationEnabled: false, questionProvider: ImmediateQuestion(), translationProvider: savedTranslator)
        let fixture = ReaderBookPreview.model("result")
        try preserved.book.restore(document: fixture.document!, result: fixture.result!)
        try preserved.model.restore(capture: capture, summary: .init(tldr: "Saved summary", points: [.init(text: "Saved point", sourceIDs: [1])]), language: "en")
        preserved.library.save(reader: preserved.model)
        preserved.books.save(book: preserved.book)
        await wait { !preserved.library.isBusy && !preserved.books.isBusy }
        preserved.book.questions.updateQuestion("Why?")
        preserved.askBookSelection()
        await wait { !preserved.book.questions.hasPendingWork }
        let bookBytes = try ReaderBookEncoding.encode(preserved.book.result!), questionCopy = preserved.book.questions.copyText()
        let readerCopy = preserved.model.copyText, readerRevision = preserved.model.revision, bookRevision = preserved.book.revision
        let readingSave = preserved.library.status(for: preserved.model), bookSave = preserved.books.feedback(for: preserved.book)
        let selectedUnits = preserved.book.selectedUnitIDs, pane = preserved.book.pane
        try preserved.submitTranslation(selection("Preservation")); await wait { await savedTranslator.count == 1 }
        preserved.retryReading(); preserved.summarizeWholeBook(); preserved.askWholeBook()
        await savedTranslator.finish(); await wait { !preserved.translation.hasPendingWork }
        let afterBookBytes = try ReaderBookEncoding.encode(preserved.book.result!)
        precondition(bookBytes == afterBookBytes && questionCopy == preserved.book.questions.copyText())
        precondition(readerCopy == preserved.model.copyText && readerRevision == preserved.model.revision && bookRevision == preserved.book.revision)
        precondition(readingSave == preserved.library.status(for: preserved.model) && bookSave == preserved.books.feedback(for: preserved.book))
        precondition(selectedUnits == preserved.book.selectedUnitIDs && pane == preserved.book.pane)
        await preserved.shutdown()
        print("PASS translation preserves exact summary/book/question results, selection, revisions and Save state")
        let immediate = ReaderController(provider: NeverSummary(), integrationEnabled: false, translationProvider: ControlledTranslator())
        try immediate.submitTranslation(selection()); immediate.cancelTranslation()
        await wait { !immediate.translation.hasPendingWork }
        precondition(immediate.translation.result == nil)
        let pendingDisplay = ReaderTranslationModel(provider: ControlledTranslator())
        try pendingDisplay.enqueue(selection("Cancelled old selection")); pendingDisplay.startNext(); pendingDisplay.cancel()
        await wait { !pendingDisplay.hasPendingWork }
        try pendingDisplay.enqueue(selection("New waiting selection"))
        precondition(pendingDisplay.displayDocument?.selection.text == "New waiting selection", "Waiting selection must replace a cancelled empty display")
        pendingDisplay.clearWaiting(); await pendingDisplay.shutdown()
        let preferences = ReaderTranslationMemoryPreferences(); preferences.targetLanguage = "zh-Hant"
        let preferred = ReaderTranslationModel(provider: ControlledTranslator(), preferences: preferences)
        precondition(preferred.target == "zh-Hant")
        preferred.changeTarget("en"); precondition(preferences.targetLanguage == "en")
        preferred.changeTarget("source"); precondition(preferred.target == "en")
        await preferred.shutdown()
        await immediate.shutdown()
    }

    @MainActor static func clearLargeWaitingSnapshot() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("translation-clear-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inbox = ReaderInbox(directory: directory), provider = ControlledTranslator()
        let controller = ReaderController(provider: NeverSummary(), integrationEnabled: false,
            translationProvider: provider, translationInbox: inbox)
        let summary = ReaderCapture(schemaVersion: 1, kind: .selection, title: "Retain summary", text: "Synthetic summary source", sourceURL: nil)
        try JSONEncoder().encode(summary).write(to: directory.appendingPathComponent("summary.json"))
        let request = try JSONEncoder().encode(ReaderTranslationRequest(type: "translation-request", schemaVersion: 1, selection: selection("Disk waiter")))
        func fill() throws {
            for index in 0..<1001 { try request.write(to: directory.appendingPathComponent("translation-\(index).json")) }
            // One malformed entry must not prevent clearing the remaining valid snapshot.
            try Data("invalid".utf8).write(to: directory.appendingPathComponent("translation-0.json"))
        }
        try controller.submitTranslation(selection("Active translation"))
        await wait { await provider.count == 1 }
        for action in ["clear", "idle cancel", "shutdown"] {
            try fill()
            let started = Date()
            if action == "clear" { controller.clearWaitingTranslations() }
            else if action == "idle cancel" { controller.cancelTranslation() }
            else { await controller.shutdown() }
            print("Snapshot \(action): \(Date().timeIntervalSince(started)) seconds for 1,001 requests")
            let left = try inbox.pendingTranslationCount(), summaries = try inbox.pendingCount()
            precondition(left == 0, "\(action) left browser translations beyond the former 1,000-entry cap")
            precondition(summaries == 1 && controller.translation.pendingCount == 0)
            if action == "clear" {
                precondition(controller.translation.isBusy && controller.translation.document?.selection.text == "Active translation")
                await provider.finish(); await wait { !controller.translation.hasPendingWork }
                precondition(controller.translation.result != nil)
            }
            controller.pollTranslationRequests()
            // Exercise both explicit delivery and scheduled ownership-drainage pump.
            try? await Task.sleep(for: .milliseconds(20))
            let calls = await provider.count
            precondition(calls == 1, "Cleared translations must never start after \(action)")
        }
        print("PASS Clear waiting, idle Cancel and shutdown drain all 1,001 disk requests, preserve summary/active translation and never restart cleared work")
    }

}
