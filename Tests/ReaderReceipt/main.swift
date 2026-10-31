import Foundation
import AppKit

actor ReceiptSummaryProvider: ReaderSummarizing {
    var count = 0
    var pending: CheckedContinuation<ReaderSummary, Error>?
    func summarize(document: ReaderDocument, language: String) async throws -> ReaderSummary {
        count += 1
        if count > 1 { return try await withCheckedThrowingContinuation { pending = $0 } }
        return .init(tldr: String(repeating: "Full summary in \(language). ", count: 40), points: [.init(text: "Retained cited point", sourceIDs: [1])])
    }
    func started() -> Bool { pending != nil }
    func fail() { pending?.resume(throwing: ReaderError("Synthetic failure B")); pending = nil }
}
actor ReceiptBookExtractor: ReaderBookExtracting {
    func extract(url: URL) async throws -> ReaderBookDocument { ReceiptTests.bookDocument }
}
actor ReceiptBookProvider: ReaderBookGenerating {
    var calls = 0
    let failAt: Int
    init(failAt: Int = 2) { self.failAt = failAt }
    func summarize(prompt: ReaderBookPrompt, language: String) async throws -> ReaderSummary {
        calls += 1
        if calls == failAt { throw ReaderError("Synthetic partial interruption") }
        return .init(tldr: "Book note", points: [.init(text: "Original passage", sourceIDs: prompt.items.flatMap(\.sourceIDs))])
    }
}
struct ReceiptQuestionProvider: ReaderBookQuestionGenerating {
    func answer(prompt: ReaderBookQuestionPrompt) async throws -> ReaderBookAnswer {
        .init(status: .supported, answer: "An answer from exact sources.", points: [.init(text: "Evidence", sourceIDs: prompt.sourceIDs)])
    }
}
struct ReceiptTranslationProvider: ReaderTranslating {
    func translate(document: ReaderTranslationDocument, language: String) async throws -> ReaderTranslationResult {
        .init(translations: document.blocks.map { .init(sourceID: $0.id, text: "Translated \(language) \($0.text)") }, meaning: "Complete meaning", terms: [], structures: [], ambiguity: "", examples: [])
    }
}
@main struct ReceiptTests {
    static let bookDocument = ReaderBookDocument(schemaVersion: 1, format: .epub, title: "Synthetic book", sections: [.init(id: 1, title: "Code"), .init(id: 2, title: "Proof"), .init(id: 3, title: "Image")], units: (1...3).map { .init(id: $0, sectionID: $0, locator: "Chapter \($0)", pageNumber: nil) }, sources: [.init(id: 1, unitID: 1, text: "while low < high:\n    mid = low + 1"), .init(id: 2, unitID: 2, text: "A proof of the invariant.")])
    @MainActor static func main() async throws {
        let provider = ReceiptSummaryProvider(), reader = ReaderModel(provider: provider)
        let book = ReaderBookModel(extractor: ReceiptBookExtractor(), provider: ReceiptBookProvider(), questionProvider: ReceiptQuestionProvider())
        let translation = ReaderTranslationModel(provider: ReceiptTranslationProvider())
        let presentation = ReaderPresentationModel(reader: reader, book: book, translation: translation)
        let capture = ReaderCapture(schemaVersion: 1, kind: .selection, title: "Source A", text: "Synthetic source A.", sourceURL: nil)
        reader.stageLanguage("en"); reader.accept(capture)
        await until { presentation.receipt != nil }
        let a = presentation.receipt!, revision = presentation.printRevision
        precondition(presentation.consumePrintRevision() == revision && presentation.consumePrintRevision() == nil)
        precondition(a.language == "en" && a.title == "Source A" && a.copyText == reader.copyText)
        precondition(a.copyText.count > a.preview.count && a.sources.map(\.id) == [1])
        reader.stageLanguage("zh-Hans"); await settle()
        let stagedCalls = await provider.count; precondition(stagedCalls == 1, "Staging must not invoke a provider")
        precondition(reader.resultLanguage == "en" && presentation.receipt?.id == a.id && presentation.receipt?.language == "en")
        reader.accept(.init(schemaVersion: 1, kind: .clipboard, title: "Source B", text: "Synthetic source B.", sourceURL: nil))
        await until { await provider.started() }
        precondition(presentation.receipt?.id == a.id && presentation.isShowingPreviousReceipt && presentation.isBusy)
        await provider.fail(); await until { !reader.isBusy }; await settle()
        precondition(presentation.receipt?.id == a.id && presentation.printRevision == revision && presentation.isShowingPreviousReceipt)
        if case .reading(let savedCapture, let savedSummary, let language) = a.savePayload {
            let item = try ReaderLibraryItem(capture: savedCapture, summary: savedSummary, language: language)
            precondition(item.capture.title == "Source A" && item.language == "en")
            try reader.restore(capture: item.capture, summary: item.summary, language: item.language)
            presentation.presentRestoredReading(item)
        } else { fatalError("Reading save payload missing") }
        await settle(); precondition(presentation.printRevision == revision && !presentation.isShowingPreviousReceipt)
        presentation.route(to: .library); presentation.setMode(.feed); presentation.setMode(.reader); presentation.expandReceipt()
        await settle(); precondition(presentation.printRevision == revision && presentation.destination == .summary)
        print("PASS atomic retained summary/source/language/copy/save across staging, B failure, saved restore and navigation")
        let failingBook = ReaderBookModel(extractor: ReceiptBookExtractor(), provider: ReceiptBookProvider(failAt: 1))
        let crossLane = ReaderPresentationModel(reader: reader, book: failingBook, translation: translation)
        let retainedID = crossLane.receipt!.id
        failingBook.importBook(URL(fileURLWithPath: "/synthetic.epub")); await until { !failingBook.isBusy }; await settle()
        precondition(crossLane.receipt?.id == retainedID && crossLane.isShowingPreviousReceipt, "Another source lane must identify retained A as previous")
        failingBook.summarizeSelection(); await until { !failingBook.isBusy }; await settle()
        precondition(failingBook.error != nil && crossLane.receipt?.id == retainedID && crossLane.isShowingPreviousReceipt, "A failed different-lane B must leave A labelled previous")
        await failingBook.shutdown()
        print("PASS cross-lane import and failed book leave the existing reading labelled previous")
        book.importBook(URL(fileURLWithPath: "/synthetic.epub")); await until { !book.isBusy }
        book.changeLanguage("en"); book.summarizeSelection(); await until { !book.isBusy }; await settle()
        let partial = presentation.receipt!
        presentation.expandReceipt()
        let expandedPartial = presentation.expandedReceipt!
        precondition(partial.kind == .bookSummary && !partial.completeness.isComplete && partial.completeness.processedSources == 1 && partial.completeness.totalSources == 2 && partial.completeness.missingLocations == ["Chapter 3"])
        precondition(partial.sources[0].text.contains("\n    mid"))
        book.selectSection(2); book.changeLanguage("zh-Hant"); await settle()
        precondition(presentation.receipt?.id == partial.id && presentation.receipt?.language == "en" && presentation.isShowingPreviousReceipt)
        if case .book(_, let retainedResult) = expandedPartial.detail { precondition(retainedResult.unitIDs == [1, 2, 3] && retainedResult.language == "en") } else { fatalError("Lost typed expansion detail") }
        if case .book(let document, let result) = partial.savePayload {
            precondition(result.unitIDs == [1, 2, 3])
            let saved = try ReaderBookLibraryItem(document: document, result: result), printRevision = presentation.printRevision
            try book.restore(document: saved.document, result: saved.result)
            presentation.presentRestoredBook(saved); await settle()
            precondition(presentation.printRevision == printRevision && presentation.pendingPrintRevision == nil && !presentation.isShowingPreviousReceipt)
        } else { fatalError("Partial book save missing") }
        book.questions.updateQuestion("What does the proof establish?"); book.questions.ask(); await until { !book.questions.isBusy }; await settle()
        precondition(presentation.receipt?.kind == .bookAnswer && presentation.receipt?.savePayload == nil && presentation.receipt?.copyText == book.questions.copyText())
        let qID = presentation.receipt!.id, qRevision = presentation.printRevision
        reader.notice = "Unrelated"; await settle(); precondition(presentation.receipt?.id == qID && presentation.printRevision == qRevision)
        print("PASS honest partial coverage, code/source IDs, retained scope, session-only question and no lane replay")
        try translation.enqueue(.init(kind: .selection, title: "Code translation", text: "if ready:\n    run()\n\nDone.", sourceURL: nil)); translation.startNext()
        await until { !translation.isBusy && translation.result != nil }; await settle()
        let t = presentation.receipt!
        precondition(t.kind == .translation && t.savePayload == nil && t.copyText == translation.copyAll && t.translationText == translation.copyTranslation && t.sources[0].text.contains("\n    run()"))
        translation.changeTarget("en"); await settle(); precondition(presentation.receipt?.id == t.id && presentation.receipt?.language == "zh-Hans")
        let firstTranslationRevision = presentation.printRevision
        translation.changeTarget("zh-Hans")
        try translation.enqueue(.init(kind: .selection, title: "Code translation", text: "if ready:\n    run()\n\nDone.", sourceURL: nil)); translation.startNext()
        await until { !translation.isBusy && translation.result != nil }; await settle()
        precondition(presentation.receipt?.id != t.id && presentation.printRevision == firstTranslationRevision + 1, "Identical completed output from a new explicit request prints once")
        let existing = ReaderPresentationModel(reader: reader, book: book, translation: translation)
        precondition(existing.receipt != nil && existing.printRevision == 0 && existing.pendingPrintRevision == nil, "Existing-result reveal is non-printing")
        print("PASS translation complete copy and ordered original code, staged target, identical new completion and existing-result no replay")
        try geometry()
        await reader.shutdown(); await book.shutdown(); await translation.shutdown()
    }
    static func geometry() throws {
        for visible in [CGRect(x: 0, y: 25, width: 1440, height: 900), CGRect(x: -1440, y: -300, width: 1440, height: 700)] {
            for left in [true, false] {
                let anchor = CGRect(x: left ? visible.minX : visible.maxX - 54, y: visible.midY, width: 54, height: 126)
                let layout = ReaderReceiptLayout(anchor: anchor, visibleFrame: visible, left: left, hasReceipt: true, preferredPaperHeight: 320)
                precondition(layout.anchor == anchor && visible.contains(layout.presentationFrame))
                precondition(layout.paperFrame.minY < layout.contactLip.maxY, "Paper root must be occluded behind the fixed ivory lip")
                precondition(layout.paperOriginY == layout.paperFrame.minY && layout.clipFrame.minY == layout.paperOriginY)
                precondition(layout.actionsFrame!.minY == layout.paperFrame.maxY, "Tools must join paper without a floating gap")
                precondition(layout.clipFrame.contains(layout.actionsFrame!), "Paper and tools must share the feed clipping rectangle")
                precondition(layout.visibleSurfaceHeight(progress: 0) == 0)
                precondition(layout.feedOffset(progress: 0) == -layout.clipFrame.height, "The entire paper/tools surface begins above the outlet")
                precondition(layout.actionsFrame!.offsetBy(dx: 0, dy: layout.feedOffset(progress: 0)).maxY == layout.clipFrame.minY)
                precondition(layout.feedOffset(progress: 0.45) < layout.feedOffset(progress: 1), "Paper and joined tools must move downward")
                precondition(layout.feedOffset(progress: 1) == 0)
                precondition(layout.visibleSurfaceHeight(progress: 1) == layout.clipFrame.height)
                precondition(layout.paperFrame.minX - layout.slot.minX == layout.slot.maxX - layout.paperFrame.maxX)
                precondition(CGRect(origin: .zero, size: layout.presentationFrame.size).contains(layout.actionsFrame!))
                let plain = ReaderReceiptLayout(anchor: anchor, visibleFrame: visible, left: left, hasReceipt: false)
                precondition(layout.bodyFrame.size == CGSize(width: 350, height: 392) && plain.anchor == layout.anchor)
                precondition(layout.presentationFrame.minX == plain.presentationFrame.minX && layout.presentationFrame.maxY == plain.presentationFrame.maxY)
                precondition(layout.paperFrame.midX == layout.bodyFrame.midX && layout.paperHeight <= 320)
            }
        }
        let anchor = CGRect(x: 0, y: 100, width: 54, height: 126)
        let compact = ReaderReceiptLayout(anchor: anchor, visibleFrame: CGRect(x: 0, y: 0, width: 900, height: 560), left: true, hasReceipt: true)
        precondition(compact.style == .compact && compact.paperHeight < 170)
        let tiny = ReaderReceiptLayout(anchor: anchor, visibleFrame: CGRect(x: 0, y: 0, width: 900, height: 440), left: true, hasReceipt: true)
        precondition(tiny.style == .displayOnly && tiny.actionsFrame == nil && tiny.paperHeight == 0)
        print("PASS geometry slot/clip/contact alignment, equal margins, left/right negative screens, actions, compact/display fallback and preserved anchor")
    }
    @MainActor static func settle() async { for _ in 0..<40 { await Task.yield() }; try? await Task.sleep(for: .milliseconds(5)) }
    @MainActor static func until(_ predicate: () async -> Bool) async { for _ in 0..<2000 { if await predicate() { return }; try? await Task.sleep(for: .milliseconds(2)) }; fatalError("Synthetic wait timed out") }
}
