import Foundation
import AppKit

actor WorkspaceProvider: ReaderSummarizing {
    var count = 0
    var pending: CheckedContinuation<ReaderSummary, Error>?
    func summarize(document: ReaderDocument, language: String) async throws -> ReaderSummary {
        count += 1
        return try await withCheckedThrowingContinuation { pending = $0 }
    }
    func started() -> Bool { pending != nil }
    func finish() { pending?.resume(returning: .init(tldr: "Completed B", points: [.init(text: "Point", sourceIDs: [1])])); pending = nil }
}
actor FeedbackReadingStore: ReaderLibraryStoring {
    let memory = ReaderMemoryLibraryStore()
    func save(capture: ReaderCapture, summary: ReaderSummary, language: String) async throws -> ReaderLibraryItem { try await memory.save(capture: capture, summary: summary, language: language) }
    func list(query: String) async throws -> ReaderLibraryListing { if query == "fail" { throw ReaderError("Synthetic search failure") }; return try await memory.list(query: query) }
    func remove(id: String) async throws { throw ReaderError("Synthetic remove failure") }
}
actor FeedbackBookStore: ReaderBookStoring {
    let memory = ReaderMemoryBookStore()
    func save(document: ReaderBookDocument, result: ReaderBookResult) async throws -> ReaderBookLibraryItem { try await memory.save(document: document, result: result) }
    func list(query: String) async throws -> ReaderBookLibraryListing { if query == "fail" { throw ReaderError("Synthetic book search failure") }; return try await memory.list(query: query) }
    func remove(id: String) async throws { throw ReaderError("Synthetic book remove failure") }
}
@main struct WorkspaceTests {
    @MainActor static func main() async throws {
        try await saveFeedbackIsolation()
        let provider = WorkspaceProvider()
        let store = ReaderMemoryLibraryStore(), controller = ReaderController(provider: provider, integrationEnabled: false, libraryStore: store)
        let workspace = controller.workspace
        var reveals = 0
        controller.requestReveal = { reveals += 1 }
        let item = try ReaderLibraryItem(capture: .init(schemaVersion: 1, kind: .selection, title: "Retained A", text: "code:\n    keep whitespace", sourceURL: nil), summary: .init(tldr: "Saved A", points: [.init(text: "A point", sourceIDs: [1])]), language: "en")
        precondition(controller.openSavedReading(item))
        let original = controller.presentation.receipt!
        precondition(controller.presentation.expandedReceipt?.id == original.id && controller.presentation.pendingPrintRevision == nil)
        let callsBefore = await provider.count
        precondition(callsBefore == 0, "Library Open cannot infer")
        workspace.navigate(.translation); precondition(controller.presentation.destination == .translation)
        workspace.navigate(.summary); precondition(controller.presentation.destination == .summary)
        controller.presentation.expandReceipt()
        controller.model.stageLanguage("zh-Hans")
        controller.saveReceipt()
        await until { !controller.library.isBusy }
        let saved = try await store.list(query: "")
        precondition(saved.items.count == 1 && saved.items[0].language == "en" && saved.items[0].capture.title == "Retained A", "Snapshot Save must use original source and actual language")
        controller.model.accept(.init(schemaVersion: 1, kind: .clipboard, title: "B", text: "Synthetic B", sourceURL: nil))
        await until { await provider.started() }
        workspace.navigate(.summary)
        try controller.submitTranslation(.init(kind: .selection, title: "Waiting translation", text: "Synthetic queued text", sourceURL: nil))
        precondition(controller.translation.pendingCount == 1)
        controller.clearWaitingTranslations()
        workspace.revealIncoming(.translation)
        precondition(controller.presentation.destination == .summary, "Waiting translation must not take over summary controls")
        workspace.showLibrary(); controller.hide(); workspace.navigate(.book)
        precondition(controller.model.isBusy, "Library, hide and navigation cannot cancel")
        controller.presentation.expandReceipt()
        precondition(controller.presentation.expandedReceipt?.id == original.id && controller.presentation.expandedReceipt?.sources[0].text == original.sources[0].text)
        let callsAfter = await provider.count; precondition(callsAfter == 1, "Expand cannot infer")
        await provider.finish(); await until { !controller.model.isBusy }; await settle()
        precondition(controller.presentation.receipt?.title == "B" && controller.presentation.expandedReceipt?.title == "Retained A", "Expanded detail remains immutable after a later completion")
        controller.saveReceipt()
        await until { !controller.library.isBusy }
        let allSaved = try await store.list(query: "")
        precondition(Set(allSaved.items.map { $0.capture.title }) == Set(["Retained A", "B"]), "Radio Save must save current B even while old A is expanded")
        precondition(workspace.saveFeedback(for: original) == nil && workspace.saveFeedback(for: controller.presentation.receipt!) == "Saved to Library.", "Save feedback must stay with its snapshot")
        let currentID = controller.presentation.receipt!.id, printRevision = controller.presentation.printRevision
        workspace.focusSource(1, in: .summary)
        precondition(controller.presentation.expandedReceipt?.id == currentID && workspace.saveFeedback(for: controller.presentation.expandedReceipt!) == "Saved to Library.", "Current result citations must share the paper identity and Save feedback")
        controller.presentation.expandReceipt(original)
        controller.presentation.focusSource(1)
        precondition(controller.presentation.expandedReceipt?.id == original.id && controller.presentation.focusedSourceID == 1)
        precondition(controller.presentation.receipt?.id == currentID && controller.presentation.printRevision == printRevision, "Explicit lane detail must not replace or print the paper receipt")
        controller.presentation.expandReceipt()
        precondition(controller.presentation.expandedReceipt?.id == currentID, "Paper Expand must target the current receipt")
        precondition(reveals == 1, "Only the new completed result should request a receipt reveal")
        let localeRevision = workspace.localizationRevision
        controller.localize = { "Localized: " + $0 }
        precondition(workspace.localizationRevision == localeRevision + 1)
        print("PASS shared destinations, no-inference restore/Expand, retained snapshot Save, busy arrival admission and hide/navigation without cancellation")
        let book = ReaderBookPreview.model("result"), reader = ReaderModel.preview("media-result"), translations = ReaderTranslationModel()
        let presentation = ReaderPresentationModel(reader: reader, book: book, translation: translations)
        let state = ReaderWorkspaceState(presentation: presentation, reader: reader, library: ReaderLibraryModel(store: ReaderMemoryLibraryStore()), book: book, books: ReaderBookLibraryModel(store: ReaderMemoryBookStore()), translation: translations)
        let savedBook = try ReaderBookLibraryItem(document: book.document!, result: book.result!)
        let restorePrint = controller.presentation.printRevision
        precondition(controller.openSavedBook(savedBook))
        precondition(controller.book.document?.id == savedBook.document.id && controller.presentation.expandedReceipt?.kind == .bookSummary && controller.presentation.printRevision == restorePrint)
        let retainedPaper = presentation.receipt!.id, priorPrint = presentation.printRevision
        state.focusSource(1, in: .summary)
        precondition(presentation.expandedReceipt?.kind == .transcript && presentation.expandedReceipt?.sources[0].text == reader.document?.passages[0].text)
        precondition(presentation.receipt?.id == retainedPaper && presentation.printRevision == priorPrint, "A live lane citation must retain its own source without replacing paper from another lane")
        book.selectSection(2); book.questions.updateQuestion("Retained question draft")
        state.firstPage = "2"; state.lastPage = "27"
        state.navigate(.book); state.showLibrary(category: .books); state.navigate(.translation); state.navigate(.book)
        precondition(book.selectedUnitIDs == [2] && book.questions.question == "Retained question draft" && state.firstPage == "2" && state.lastPage == "27", "Scope and unapplied page draft must survive navigation")
        state.revealIncoming(.summary)
        precondition(presentation.destination == .summary)
        for frame in [CGRect(x: 0, y: 20, width: 1440, height: 900), CGRect(x: -700, y: -200, width: 580, height: 430)] {
            let placed = ReaderWorkspaceState.windowFrame(visibleFrame: frame, radioFrame: CGRect(x: frame.minX + 20, y: frame.minY + 20, width: 374, height: 416))
            precondition(frame.contains(placed), "Expanded Reader must fit the visible desktop")
        }
        let busyBook = ReaderBookPreview.model("loading")
        let busyPresentation = ReaderPresentationModel(reader: reader, book: busyBook, translation: translations)
        let busyState = ReaderWorkspaceState(presentation: busyPresentation, reader: reader, library: controller.library, book: busyBook, books: controller.books, translation: translations)
        busyState.navigate(.book); busyState.revealIncoming(.translation)
        precondition(busyPresentation.destination == .book && busyState.operationDestination == .book && busyBook.isBusy, "Waiting translation cannot displace active book controls")
        await busyBook.shutdown()
        await controller.shutdown(); await book.shutdown(); await reader.shutdown(); await translations.shutdown()
        print("PASS retained book scope/question/page drafts and screen-constrained expanded placement")
    }
    @MainActor static func saveFeedbackIsolation() async throws {
        let readings = FeedbackReadingStore(), books = FeedbackBookStore()
        let controller = ReaderController(provider: nil, integrationEnabled: false, libraryStore: readings, bookStore: books)
        let reader = ReaderModel.preview("media-result")
        let item = try ReaderLibraryItem(capture: reader.document!.capture, summary: reader.summary!, language: "en")
        precondition(controller.openSavedReading(item))
        let snapshot = controller.presentation.receipt!
        let controls = workspaceView(controller)
        let readingControls = controls.readingControls
        precondition(controller.workspace.saveFeedback(for: snapshot) == nil)
        readingControls.saveIfAvailable(); await until { !controller.library.isBusy }
        precondition(controller.workspace.savingSnapshotID == snapshot.id && controller.workspace.saveFeedback(for: snapshot) == "Saved to Library.", "First Save from embedded Summary must attribute feedback to its exact snapshot")
        controller.saveReceipt(); await until { !controller.library.isBusy }
        precondition(readingControls.libraryFeedback == "Saved to Library.", "Paper Save must also appear in Summary operation controls")
        controller.library.query = "fail"; controller.library.search(); await until { !controller.library.isBusy }
        precondition(controller.library.error == "Synthetic search failure")
        precondition(controller.workspace.saveFeedback(for: snapshot) == "Saved to Library.", "A Library search failure must not masquerade as snapshot Save feedback")
        precondition(readingControls.libraryFeedback == "Saved to Library.", "Embedded feedback must isolate unrelated search errors")
        controller.library.remove(item); await until { !controller.library.isBusy }
        precondition(controller.workspace.saveFeedback(for: snapshot) != "Synthetic remove failure", "A Library removal failure must not masquerade as snapshot Save feedback")
        let book = ReaderBookPreview.model("result")
        let savedBook = try ReaderBookLibraryItem(document: book.document!, result: book.result!)
        precondition(controller.openSavedBook(savedBook))
        let bookSnapshot = controller.presentation.receipt!
        let bookControls = controls.bookControls
        precondition(controller.workspace.saveFeedback(for: bookSnapshot) == nil)
        bookControls.saveIfAvailable(); await until { !controller.books.isBusy }
        precondition(controller.workspace.savingSnapshotID == bookSnapshot.id && controller.workspace.saveFeedback(for: bookSnapshot) == "Saved to Books.", "First Save from embedded Book must attribute feedback to its exact snapshot")
        controller.saveReceipt(); await until { !controller.books.isBusy }
        precondition(bookControls.libraryFeedback == "Saved to Books.", "Paper Save must appear in Book operation controls")
        precondition(readingControls.libraryFeedback == nil, "A book Save cannot be attributed to the retained Summary")
        controller.books.query = "fail"; controller.books.search(); await until { !controller.books.isBusy }
        precondition(controller.books.error == "Synthetic book search failure")
        precondition(controller.workspace.saveFeedback(for: bookSnapshot) == "Saved to Books.", "A Books search failure must not masquerade as snapshot Save feedback")
        precondition(bookControls.libraryFeedback == "Saved to Books.", "Embedded Book feedback must isolate unrelated search errors")
        controller.books.remove(savedBook); await until { !controller.books.isBusy }
        precondition(controller.workspace.saveFeedback(for: bookSnapshot) != "Synthetic book remove failure", "A Books removal failure must not masquerade as snapshot Save feedback")
        await controller.shutdown(); await reader.shutdown(); await book.shutdown()
        print("PASS bidirectional embedded/paper/detail snapshot Save feedback and isolation from other results, Library searches and removals")
    }
    @MainActor static func workspaceView(_ controller: ReaderController) -> ReaderWorkspaceView {
        ReaderWorkspaceView(reader: controller.model, library: controller.library, book: controller.book, books: controller.books,
            translation: controller.translation, presentation: controller.presentation, state: controller.workspace,
            onSaveSnapshot: { controller.saveReceipt($0) })
    }
    @MainActor static func settle() async { for _ in 0..<8 { await Task.yield() }; try? await Task.sleep(for: .milliseconds(15)) }
    @MainActor static func until(_ condition: () async -> Bool) async { for _ in 0..<500 { if await condition() { return }; try? await Task.sleep(for: .milliseconds(10)) }; fatalError("Synthetic operation did not settle") }
}
