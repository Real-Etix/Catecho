import Foundation
import Combine

actor QuestionProvider: ReaderBookQuestionGenerating {
    var calls = 0
    var failAt: Int?
    var pending = false
    var continuation: CheckedContinuation<Void, Never>?
    init(failAt: Int? = nil, pending: Bool = false) { self.failAt = failAt; self.pending = pending }
    func answer(prompt: ReaderBookQuestionPrompt) async throws -> ReaderBookAnswer {
        calls += 1
        if pending { await withCheckedContinuation { continuation = $0 } }
        if calls == failAt { throw ReaderError("Synthetic recoverable failure") }
        return .init(status: .supported, answer: "The range halves.", points: [.init(text: "The sorted interval becomes smaller.", sourceIDs: [prompt.sourceIDs[0]])])
    }
    func count() -> Int { calls }
    func started() -> Bool { continuation != nil }
    func finish() { continuation?.resume(); continuation = nil; pending = false }
}
struct QuestionExtractor: ReaderBookExtracting {
    func extract(url: URL) async throws -> ReaderBookDocument { ReaderBookPreview.document() }
}
struct QuestionSummaryProvider: ReaderBookGenerating {
    func summarize(prompt: ReaderBookPrompt, language: String) async throws -> ReaderSummary {
        .init(tldr: "Retained summary", points: [.init(text: "Retained point", sourceIDs: prompt.items.flatMap(\.sourceIDs))])
    }
}
actor QuestionPendingCapture {
    var continuation: CheckedContinuation<ReaderCapture?, Never>?
    func read() async -> ReaderCapture? { await withCheckedContinuation { continuation = $0 } }
    func started() -> Bool { continuation != nil }
    func finish() { continuation?.resume(returning: nil); continuation = nil }
}
actor QuestionPendingSummary: ReaderBookGenerating {
    var continuation: CheckedContinuation<Void, Never>?
    func summarize(prompt: ReaderBookPrompt, language: String) async throws -> ReaderSummary {
        await withCheckedContinuation { continuation = $0 }
        return .init(tldr: "Late", points: [.init(text: "Late", sourceIDs: prompt.items.flatMap(\.sourceIDs))])
    }
    func started() -> Bool { continuation != nil }
    func finish() { continuation?.resume(); continuation = nil }
}
actor QuestionPendingReader: ReaderSummarizing {
    var continuation: CheckedContinuation<Void, Never>?
    func summarize(document: ReaderDocument, language: String) async throws -> ReaderSummary {
        await withCheckedContinuation { continuation = $0 }
        return .init(tldr: "Late", points: [.init(text: "Late", sourceIDs: [1])])
    }
    func started() -> Bool { continuation != nil }
    func finish() { continuation?.resume(); continuation = nil }
}
@main struct QuestionModelTests {
    @MainActor static func main() async throws {
        let document = ReaderBookPreview.document(), provider = QuestionProvider()
        let session = ReaderBookQuestionModel(provider: provider)
        let identity = UUID()
        session.configure(document: document, unitIDs: [1], language: "en", sessionID: identity)
        session.updateQuestion("Why does the range shrink?")
        let initial = await provider.count()
        precondition(initial == 0 && session.result == nil && session.plan != nil)
        session.ask(); await until { !session.isBusy }
        precondition(session.result?.isComplete == true && session.result?.answer?.citedIDs == [1])
        let copied = session.copyText()!
        precondition(copied.contains("Why does the range shrink?") && copied.contains("Section 1") && copied.contains("    mid") && copied.contains("en"))
        session.ask(); await until { !session.isBusy }
        let cached = await provider.count(); precondition(cached == 1)
        session.updateQuestion(" \n ")
        precondition(session.plan == nil && session.error != nil)
        session.updateQuestion("Why?\0")
        precondition(session.plan == nil && session.error != nil)
        session.updateQuestion(String(repeating: "中", count: 667))
        precondition(session.plan == nil && session.error != nil && session.question.utf8.count == 2001 && session.result == nil)
        session.ask(); let invalid = await provider.count(); precondition(invalid == cached)
        session.updateQuestion("Why does the range shrink?")
        session.configure(document: document, unitIDs: [1], language: "en", sessionID: UUID())
        precondition(session.question.isEmpty && session.result == nil && session.plan == nil)
        session.updateQuestion("Why does the range shrink?"); session.ask(); session.cancel()
        await until { !session.hasPendingWork }
        session.ask(); await until { !session.isBusy }
        let fresh = await provider.count(); precondition(fresh == cached + 1, "Queued cancelled reset cannot expose old cache")
        await session.shutdown()
        print("PASS explicit Ask, compatible cache, visible UTF-8 rejection, original-source copy, session reset and queued reset")
        try await bookResetAndSummary()
        try await cancelAndAdmission()
        try await libraryOpenAdmission()
        try await partialRetry()
        try await retiredReaderAndSummaryAdmission()
        try await cleanupObservation()
    }
    @MainActor static func bookResetAndSummary() async throws {
        let provider = QuestionProvider()
        let book = ReaderBookModel(extractor: QuestionExtractor(), provider: QuestionSummaryProvider(), questionProvider: provider)
        book.importBook(URL(fileURLWithPath: "/synthetic.epub")); await until { !book.isBusy }
        book.summarizeSelection(); await until { !book.isBusy }
        let encoded = try ReaderBookEncoding.encode(book.result!)
        let books = ReaderBookLibraryModel(store: ReaderMemoryBookStore())
        books.save(book: book); await until { !books.isBusy }
        let feedback = books.feedback(for: book)
        book.questions.updateQuestion("Why?"); book.selectPane(.ask)
        book.questions.ask(); await until { !book.questions.isBusy }
        book.selectPane(.summary); book.selectPane(.ask)
        let afterQuestion = try ReaderBookEncoding.encode(book.result!)
        precondition(afterQuestion == encoded)
        precondition(books.feedback(for: book) == feedback && book.pane == .ask)
        let saved = try ReaderBookLibraryItem(document: book.document!, result: book.result!)
        let callsBeforeOpen = await provider.count()
        precondition(books.open(saved, book: book))
        precondition(book.questions.result == nil && book.questions.question.isEmpty && book.pane == .summary)
        let before = await provider.count(); precondition(before == callsBeforeOpen, "Reopening must not infer")
        book.questions.updateQuestion("Why?"); book.questions.ask(); await until { !book.questions.isBusy }
        book.selectSection(1); precondition(book.questions.result == nil)
        book.questions.ask(); await until { !book.questions.isBusy }
        let beforeLanguage = await provider.count()
        book.changeLanguage("en"); precondition(book.questions.result == nil)
        book.importBook(URL(fileURLWithPath: "/synthetic.epub"))
        precondition(book.questions.question.isEmpty && book.questions.result == nil)
        await until { !book.isBusy }
        let after = await provider.count(); precondition(after == beforeLanguage, "Language and import must not infer")
        await book.shutdown(); await books.shutdown()
        print("PASS synchronous import/reopen/scope/language reset, pane retention, unchanged encoded summary and Save feedback")
    }
    @MainActor static func cancelAndAdmission() async throws {
        let provider = QuestionProvider(pending: true), capture = QuestionPendingCapture()
        let controller = ReaderController(provider: nil, captureScreen: { await capture.read() }, integrationEnabled: false,
            bookExtractor: QuestionExtractor(), bookProvider: QuestionSummaryProvider(), questionProvider: provider)
        controller.book.importBook(URL(fileURLWithPath: "/synthetic.epub")); await until { !controller.book.isBusy }
        controller.book.selectSection(1); controller.book.questions.updateQuestion("Why?")
        controller.readScreen(); await until { await capture.started() }
        controller.cancel(); controller.askWholeBook(); controller.askBookSelection()
        let calls = await provider.count(); precondition(calls == 0 && controller.book.selectedUnitIDs == [1])
        await capture.finish(); await until { !controller.hasPendingCaptureWork }
        controller.askBookSelection(); await until { await provider.started() }
        controller.book.questions.cancel()
        precondition(controller.book.questions.isBusy && controller.book.questions.hasPendingWork)
        controller.summarizeWholeBook(); controller.askWholeBook(); controller.retryReading(); controller.readScreen()
        precondition(!controller.book.isBusy && controller.book.selectedUnitIDs == [1])
        var drained = false
        let shutdown = Task { await controller.shutdown(); drained = true }
        await spin(); precondition(!drained)
        await provider.finish(); await shutdown.value
        precondition(drained && !controller.book.questions.isBusy && controller.book.questions.result == nil)
        controller.askWholeBook(); precondition(controller.book.selectedUnitIDs == [1])
        print("PASS cancelled capture/question cleanup blocks cross-workflow starts and scope changes; shutdown drains stale provider")
    }
    @MainActor static func libraryOpenAdmission() async throws {
        let questions = QuestionProvider(pending: true), summary = QuestionPendingSummary()
        let book = ReaderBookModel(extractor: QuestionExtractor(), provider: summary, questionProvider: questions)
        book.setPreviewState("result")
        let item = try ReaderBookLibraryItem(document: book.document!, result: book.result!)
        let books = ReaderBookLibraryModel(store: ReaderMemoryBookStore(items: [item]))
        var opens = 0
        let view = ReaderBookLibraryView(model: books, book: book, onOpen: { _ in opens += 1 })
        precondition(!view.hasPendingReading && view.canOpenBook)
        view.open(item); precondition(opens == 1)
        book.selectSection(1); book.questions.updateQuestion("Why?"); book.questions.ask()
        await until { await questions.started() }
        precondition(view.hasPendingReading && !view.canOpenBook, "Active questions must explain and disable Library Open")
        view.open(item); precondition(opens == 1, "Open action must reject active question work")
        book.questions.cancel()
        precondition(book.questions.hasPendingWork && view.hasPendingReading && !view.canOpenBook, "Cancelled question cleanup must keep Library Open blocked")
        view.open(item); precondition(opens == 1)
        var questionReenabled = false
        let questionObserver = book.objectWillChange.sink { if view.canOpenBook { questionReenabled = true } }
        await questions.finish(); await until { !book.hasPendingWork }; await spin()
        precondition(questionReenabled && !view.hasPendingReading && view.canOpenBook, "Existing book observation must reenable Library Open after question drainage")
        view.open(item); precondition(opens == 2)
        withExtendedLifetime(questionObserver) {}
        book.summarizeSelection(); await until { await summary.started() }
        precondition(view.hasPendingReading && !view.canOpenBook)
        view.open(item); precondition(opens == 2, "Open action must reject active summary work")
        book.cancel()
        precondition(!book.isBusy && book.hasPendingSummaryWork && view.hasPendingReading && !view.canOpenBook, "Retired summary cleanup must keep Library Open blocked after busy clears")
        view.open(item); precondition(opens == 2)
        var summaryReenabled = false
        let summaryObserver = book.objectWillChange.sink { if view.canOpenBook { summaryReenabled = true } }
        await summary.finish(); await until { !book.hasPendingWork }; await spin()
        precondition(summaryReenabled && !view.hasPendingReading && view.canOpenBook, "Existing book observation must reenable Library Open after summary drainage")
        view.open(item); precondition(opens == 3)
        withExtendedLifetime(summaryObserver) {}
        let external = ReaderBookLibraryView(model: books, book: book, externalBusy: true, onOpen: { _ in opens += 1 })
        precondition(external.hasPendingReading && !external.canOpenBook)
        external.open(item); precondition(opens == 3)
        books.search()
        precondition(!view.hasPendingReading && !view.canOpenBook, "Library updates also keep rows disabled")
        view.open(item); precondition(opens == 3)
        await until { !books.isBusy }
        precondition(view.canOpenBook)
        await book.shutdown(); await books.shutdown()
        print("PASS Library Open guidance/admission for active and retired question/summary work, observed drainage, external work and library updates")
    }
    @MainActor static func partialRetry() async throws {
        let provider = QuestionProvider(failAt: 3), session = ReaderBookQuestionModel(provider: provider)
        session.configure(document: ReaderBookPreview.document(), unitIDs: [1, 2, 3], language: "en", sessionID: UUID())
        session.updateQuestion("Why?"); session.ask(); await until { !session.isBusy }
        precondition(session.result?.isComplete == false && session.result?.chunks.count == 2 && session.error != nil && session.question == "Why?")
        let partialCopy = session.copyText()!
        precondition(partialCopy.contains("Incomplete evidence · no final answer"))
        precondition(!partialCopy.contains("Synthesized from question-specific evidence"), "Separate completed leaf notes must not claim an overall synthesis")
        precondition(partialCopy.contains("[1] Section 1") && partialCopy.contains("[2] Section 2"), "Partial Copy retains both original cited passages")
        session.ask(); await until { !session.isBusy }
        let calls = await provider.count(); precondition(calls == 4 && session.result?.isComplete == true)
        precondition(session.copyText()!.contains("Synthesized from question-specific evidence across extracted sections."), "Completed multi-leaf answers retain synthesis provenance")
        await session.shutdown()
        print("PASS recoverable failure retains question/partial evidence, honest partial copy and compatible Retry")
    }
    @MainActor static func retiredReaderAndSummaryAdmission() async throws {
        let reader = QuestionPendingReader(), questions = QuestionProvider()
        let controller = ReaderController(provider: reader, integrationEnabled: false,
            bookExtractor: QuestionExtractor(), bookProvider: QuestionSummaryProvider(), questionProvider: questions)
        controller.book.importBook(URL(fileURLWithPath: "/synthetic.epub")); await until { !controller.book.isBusy }
        controller.book.selectSection(1); controller.book.questions.updateQuestion("Why?")
        controller.model.accept(.init(schemaVersion: 1, kind: .selection, title: "Synthetic", text: "Synthetic text.", sourceURL: nil))
        await until { await reader.started() }
        controller.model.cancel(); controller.askWholeBook(); controller.summarizeWholeBook()
        let before = await questions.count()
        precondition(before == 0 && controller.book.selectedUnitIDs == [1] && !controller.book.isBusy)
        await reader.finish(); await until { !controller.model.hasPendingWork }
        controller.askBookSelection(); await until { !controller.book.questions.isBusy }
        precondition(controller.book.questions.result?.isComplete == true)
        await controller.shutdown()
        let summary = QuestionPendingSummary(), otherQuestions = QuestionProvider()
        let other = ReaderController(provider: nil, integrationEnabled: false,
            bookExtractor: QuestionExtractor(), bookProvider: summary, questionProvider: otherQuestions)
        other.book.importBook(URL(fileURLWithPath: "/synthetic.epub")); await until { !other.book.isBusy }
        other.book.selectSection(1); other.book.questions.updateQuestion("Why?")
        other.summarizeBookSelection(); await until { await summary.started() }
        other.book.cancel(); other.askWholeBook(); other.askBookSelection()
        let calls = await otherQuestions.count()
        precondition(calls == 0 && other.book.selectedUnitIDs == [1])
        await summary.finish(); await until { !other.book.hasPendingWork }
        other.askBookSelection(); await until { !other.book.questions.isBusy }
        precondition(other.book.questions.result?.isComplete == true)
        await other.shutdown()
        print("PASS retired cancelled reader and summary cleanup reject Ask/Summary before scope changes; admit after drainage")
    }
    @MainActor static func cleanupObservation() async throws {
        let provider = QuestionPendingReader(), reader = ReaderModel(provider: provider)
        reader.accept(.init(schemaVersion: 1, kind: .selection, title: "Synthetic", text: "Synthetic text.", sourceURL: nil))
        await until { await provider.started() }
        reader.cancel()
        var readerDrained = false
        let readerObserver = reader.objectWillChange.sink { if !reader.hasPendingWork { readerDrained = true } }
        await provider.finish(); await until { !reader.hasPendingWork }; await spin()
        precondition(readerDrained, "Reader owner must notify observers when its final cancelled task drains, without unrelated edits")
        withExtendedLifetime(readerObserver) {}
        await reader.shutdown()
        let summary = QuestionPendingSummary(), book = ReaderBookModel(extractor: QuestionExtractor(), provider: summary)
        book.importBook(URL(fileURLWithPath: "/synthetic.epub")); await until { !book.isBusy }
        book.selectSection(1); book.summarizeSelection(); await until { await summary.started() }
        book.cancel()
        var bookDrained = false
        let bookObserver = book.objectWillChange.sink { if !book.hasPendingSummaryWork { bookDrained = true } }
        await summary.finish(); await until { !book.hasPendingSummaryWork }; await spin()
        precondition(bookDrained, "Book owner must notify observers when its final cancelled summary drains, without unrelated edits")
        withExtendedLifetime(bookObserver) {}
        await book.shutdown()
        let questionProvider = QuestionProvider(pending: true)
        let answering = ReaderBookModel(extractor: QuestionExtractor(), provider: QuestionSummaryProvider(), questionProvider: questionProvider)
        answering.importBook(URL(fileURLWithPath: "/synthetic.epub")); await until { !answering.isBusy }
        answering.selectSection(1); answering.questions.updateQuestion("Why?"); answering.questions.ask()
        await until { await questionProvider.started() }
        answering.questions.cancel()
        var questionDrained = false
        let questionObserver = answering.objectWillChange.sink { if !answering.hasPendingWork { questionDrained = true } }
        await questionProvider.finish(); await until { !answering.hasPendingWork }; await spin()
        precondition(questionDrained, "Book owner must forward its child question's final drainage notification")
        withExtendedLifetime(questionObserver) {}
        await answering.shutdown()
        print("PASS Reader/Book observers receive final reader/summary/question drainage without unrelated state edits")
    }
    @MainActor static func until(_ predicate: () async -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline { if await predicate() { return }; try? await Task.sleep(for: .milliseconds(2)) }
        fatalError("Synthetic question fixture timed out")
    }
    @MainActor static func spin() async { for _ in 0..<40 { await Task.yield() } }
}
