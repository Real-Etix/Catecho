import Foundation

actor BookExtractor: ReaderBookExtracting {
    var calls = 0
    let document: ReaderBookDocument
    init(_ document: ReaderBookDocument) { self.document = document }
    func extract(url: URL) async throws -> ReaderBookDocument { calls += 1; return document }
    func count() -> Int { calls }
}
actor BookProvider: ReaderBookGenerating {
    var calls = 0
    var failed = false
    var failOnce: Bool
    init(failOnce: Bool = false) { self.failOnce = failOnce }
    func summarize(prompt: ReaderBookPrompt, language: String) async throws -> ReaderSummary {
        calls += 1
        if failOnce && calls == 2 && !failed { failed = true; throw ReaderError("Synthetic interruption; Retry resumes completed sections.") }
        return .init(tldr: "Synthetic " + language, points: [.init(text: "Cited extracted text", sourceIDs: prompt.items.flatMap(\.sourceIDs))])
    }
    func count() -> Int { calls }
}
actor PendingExtractor: ReaderBookExtracting {
    var continuation: CheckedContinuation<ReaderBookDocument, Error>?
    var entered = false
    func extract(url: URL) async throws -> ReaderBookDocument { entered = true; return try await withCheckedThrowingContinuation { continuation = $0 } }
    func started() -> Bool { entered }
    func finish(_ document: ReaderBookDocument) { continuation?.resume(returning: document); continuation = nil }
}
actor PendingBookProvider: ReaderBookGenerating {
    var continuation: CheckedContinuation<ReaderSummary, Error>?
    var ids: [Int] = []
    func summarize(prompt: ReaderBookPrompt, language: String) async throws -> ReaderSummary {
        ids = prompt.items.flatMap(\.sourceIDs)
        return try await withCheckedThrowingContinuation { continuation = $0 }
    }
    func started() -> Bool { continuation != nil }
    func finish() { continuation?.resume(returning: .init(tldr: "Late", points: [.init(text: "Late", sourceIDs: ids)])); continuation = nil }
}
actor PendingBookStore: ReaderBookStoring {
    var saves: [(ReaderBookDocument, ReaderBookResult, CheckedContinuation<ReaderBookLibraryItem, Error>)] = []
    var searches: [CheckedContinuation<ReaderBookLibraryListing, Error>] = []
    func save(document: ReaderBookDocument, result: ReaderBookResult) async throws -> ReaderBookLibraryItem {
        try await withCheckedThrowingContinuation { saves.append((document, result, $0)) }
    }
    func list(query: String) async throws -> ReaderBookLibraryListing { try await withCheckedThrowingContinuation { searches.append($0) } }
    func remove(id: String) async throws {}
    func count() -> Int { saves.count }
    func searchCount() -> Int { searches.count }
    func snapshot() -> ReaderBookResult { saves[0].1 }
    func finishSave(fail: Bool = false) throws {
        let (document, result, continuation) = saves.last!
        if fail { continuation.resume(throwing: ReaderError("Synthetic store failure")) }
        else { continuation.resume(returning: try .init(document: document, result: result)) }
    }
    func finishSearch(_ index: Int, items: [ReaderBookLibraryItem]) { searches[index].resume(returning: .init(items: items, unreadableCount: index)) }
}
actor PendingBookCapture {
    var continuation: CheckedContinuation<ReaderCapture?, Never>?
    func read() async -> ReaderCapture? { await withCheckedContinuation { continuation = $0 } }
    func started() -> Bool { continuation != nil }
    func finish() { continuation?.resume(returning: nil); continuation = nil }
}
@main struct BooksModelTests {
    static let fixture = ReaderBookDocument(schemaVersion: 1, format: .epub, title: "Synthetic algorithms", sections: [.init(id: 1, title: "Search"), .init(id: 2, title: "Proof"), .init(id: 3, title: "Image")], units: [.init(id: 1, sectionID: 1, locator: "Section 1 · Search", pageNumber: nil), .init(id: 2, sectionID: 2, locator: "Section 2 · Proof", pageNumber: nil), .init(id: 3, sectionID: 3, locator: "Section 3 · Image", pageNumber: nil)], sources: [.init(id: 1, unitID: 1, text: "while low < high:\n    mid = (low + high) / 2"), .init(id: 2, unitID: 2, text: "二分查找 halves the range.")])
    @MainActor static func main() async throws {
        let extractor = BookExtractor(fixture), provider = BookProvider(failOnce: true)
        let model = ReaderBookModel(extractor: extractor, provider: provider)
        model.importBook(nil)
        precondition(model.document == nil && !model.isBusy)
        model.importBook(URL(fileURLWithPath: "/synthetic.epub"))
        await until { !model.isBusy }
        let imports = await extractor.count(), initialCalls = await provider.count()
        precondition(imports == 1 && initialCalls == 0 && model.result == nil, "Import only extracts")
        precondition(model.estimate == 3 && model.missingLocations == ["Section 3 · Image"])
        model.selectSection(2)
        precondition(model.selectedUnitIDs == [2] && model.estimate == 1)
        model.changeLanguage("en")
        let afterScope = await provider.count()
        precondition(afterScope == 0, "Scope/language must not infer")
        model.summarizeBook()
        await until { !model.isBusy }
        precondition(model.result?.isComplete == false && model.result?.chunks.count == 1 && model.error != nil)
        model.summarizeSelection()
        await until { !model.isBusy }
        precondition(model.result?.isComplete == true && model.result?.unitIDs == [1, 2, 3])
        let retriedCalls = await provider.count()
        precondition(retriedCalls == 4, "Retry must reuse one completed leaf")
        let store = PendingBookStore(), library = ReaderBookLibraryModel(store: store)
        library.save(book: model)
        await until { await store.count() == 1 }
        model.changeLanguage("zh-Hans")
        precondition(model.result == nil && library.feedback(for: model) == nil)
        let snapshot = await store.snapshot()
        precondition(snapshot.language == "en" && snapshot.unitIDs == [1, 2, 3])
        try await store.finishSave()
        await until { !library.isBusy }
        precondition(library.feedback(for: model) == nil)
        try model.restore(document: fixture, result: snapshot)
        let restoredCalls = await provider.count()
        let restoredRevision = model.revision
        model.importBook(nil)
        precondition(model.revision == restoredRevision && model.result != nil, "Chooser cancellation preserves current content")
        precondition(restoredCalls == retriedCalls && model.language == "en" && model.result?.isComplete == true)
        library.save(book: model)
        await until { await store.count() == 2 }
        try await store.finishSave(fail: true)
        await until { !library.isBusy }
        precondition(library.feedback(for: model) == "Synthetic store failure" && model.result != nil)
        library.show(); await until { await store.searchCount() == 1 }
        library.query = "new"; library.search(); await until { await store.searchCount() == 2 }
        let item = try ReaderBookLibraryItem(document: fixture, result: snapshot)
        await store.finishSearch(1, items: [item]); await until { library.items.count == 1 }
        await store.finishSearch(0, items: []); await spin()
        precondition(library.items.count == 1 && library.unreadableCount == 1)
        precondition(library.open(item, book: model) && model.result != nil)
        model.selectSection(1); model.summarizeSelection()
        precondition(!library.open(item, book: model), "Busy open must not replace job")
        let savedPartial = ReaderBookResult(schemaVersion: 1, documentID: fixture.id, unitIDs: snapshot.unitIDs, language: snapshot.language, chunks: [snapshot.chunks[0]], overview: nil)
        model.cancel(); try model.restore(document: fixture, result: savedPartial)
        precondition(model.restoredPartial && model.result?.isComplete == false)
        model.summarizeSelection(); await until { !model.isBusy }
        let freshCalls = await provider.count()
        precondition(freshCalls >= retriedCalls + 3, "Restored partial starts fresh from retained text")
        await model.shutdown(); await library.shutdown()
        print("PASS chooser cancellation, import without AI, chapter/preflight, explicit partial/retry cache, language invalidation, snapshot/scoped feedback, inference-free restoration, stale search, busy open")
        try await pdfScope()
        try await ownedWork()
        try await storeShutdown()
        try await generatedPreviewFixtures()
        try await crossPaneAdmission()
        try await queuedCacheInvalidation()
        try await removalFeedback()
        try await captureBookAdmission()
        try await pdfDraftRestoration()
        let controller = ReaderController(provider: nil, integrationEnabled: false, bookExtractor: extractor, bookProvider: provider)
        precondition(!controller.integrationEnabled)
        controller.readSelection(); controller.readClipboard(); controller.readScreen(); controller.readVideo(); controller.readMediaFile(); controller.nextCapture()
        await controller.shutdown()
        print("PASS integration-disabled controller rejects capture/inbox/account hooks and owns book shutdown")
    }
    @MainActor static func pdfScope() async throws {
        let pdf = ReaderBookDocument(schemaVersion: 1, format: .pdf, title: "Synthetic PDF", sections: [.init(id: 1, title: "Pages")], units: (1...3).map { .init(id: $0, sectionID: 1, locator: "Physical page \($0)", pageNumber: $0) }, sources: [.init(id: 1, unitID: 2, text: "Code\n    stays indented")])
        let provider = BookProvider(), model = ReaderBookModel(extractor: BookExtractor(pdf), provider: provider)
        model.importBook(URL(fileURLWithPath: "/fixture.pdf")); await until { !model.isBusy }
        model.selectPages(first: 2, last: 2)
        precondition(model.selectedUnitIDs == [2] && model.estimate == 1 && model.selectedSources.map(\.id) == [1])
        model.summarizeSelection(); await until { !model.isBusy }
        precondition(model.result?.chunks[0].summary.points[0].sourceIDs == [1])
        precondition(model.document?.sources[0].text == "Code\n    stays indented")
        model.selectPages(first: 3, last: 2)
        precondition(model.estimate == nil && model.result == nil)
        await model.shutdown()
        print("PASS physical PDF range validation and original source/code integrity")
    }
    @MainActor static func ownedWork() async throws {
        let extractor = PendingExtractor(), provider = PendingBookProvider()
        let model = ReaderBookModel(extractor: extractor, provider: provider)
        model.importBook(URL(fileURLWithPath: "/fixture.epub")); await until { await extractor.started() }
        model.cancel()
        var drained = false
        let task = Task { await model.shutdown(); drained = true }
        await spin(); precondition(!drained)
        await extractor.finish(fixture); await task.value
        precondition(model.document == nil && drained)
        let active = ReaderBookModel(extractor: BookExtractor(fixture), provider: provider)
        active.importBook(URL(fileURLWithPath: "/fixture.epub")); await until { !active.isBusy }
        active.summarizeSelection(); await until { await provider.started() }
        active.changeLanguage("en")
        precondition(active.result == nil && !active.isBusy)
        drained = false
        let shutdown = Task { await active.shutdown(); drained = true }
        await spin(); precondition(!drained)
        await provider.finish(); await shutdown.value
        precondition(active.result == nil && drained)
        active.importBook(URL(fileURLWithPath: "/closed.epub")); precondition(!active.isBusy)
        print("PASS cancelled import/provider retained through shutdown, stale callbacks suppressed, admission closed")
    }
    @MainActor static func storeShutdown() async throws {
        let model = ReaderBookModel(extractor: BookExtractor(fixture), provider: BookProvider())
        model.importBook(URL(fileURLWithPath: "/fixture.epub")); await until { !model.isBusy }
        model.summarizeSelection(); await until { !model.isBusy }
        let store = PendingBookStore(), library = ReaderBookLibraryModel(store: store)
        library.save(book: model); await until { await store.count() == 1 }
        var drained = false
        let shutdown = Task { await library.shutdown(); drained = true }
        await spin(); precondition(!drained)
        try await store.finishSave(); await shutdown.value
        precondition(drained && library.feedback(for: model) == nil && !library.isBusy)
        let searches = PendingBookStore(), searching = ReaderBookLibraryModel(store: searches)
        searching.show(); await until { await searches.searchCount() == 1 }
        searching.dismiss(); drained = false
        let ending = Task { await searching.shutdown(); drained = true }
        await spin(); precondition(!drained)
        await searches.finishSearch(0, items: []); await ending.value
        precondition(drained && !searching.isPresented)
        await model.shutdown()
        print("PASS book Save/search shutdown awaits store work and suppresses cancelled feedback")
    }
    @MainActor static func generatedPreviewFixtures() async throws {
        let root = try ReaderBookPreview.generateFixtures()
        let extractor = ReaderPreviewBookExtractor(allowedRoot: root)
        for suffix in ["pdf", "epub"] {
            let document = try await extractor.extract(url: root.appendingPathComponent("Algorithms." + suffix))
            precondition(document.units.count == 3 && document.unreadableUnitIDs == [3])
            precondition(document.sources.contains { $0.text.contains("Binary search") })
            if suffix == "epub" { precondition(document.sources.contains { $0.text.contains("\n    mid") }) }
        }
        do { _ = try await extractor.extract(url: URL(fileURLWithPath: "/synthetic-outside-preview.epub")); fatalError("Preview admitted an unrelated file") } catch {}
        let model = ReaderBookModel(extractor: extractor, provider: ReaderPreviewBookProvider())
        model.importBook(root.appendingPathComponent("Partial-Retry.epub")); await until { !model.isBusy }
        model.summarizeBook()
        for _ in 0..<3000 { if !model.isBusy { break }; try await Task.sleep(for: .milliseconds(2)) }
        precondition(model.result?.chunks.count == 1 && model.result?.isComplete == false && model.error != nil)
        model.summarizeSelection()
        for _ in 0..<3000 { if !model.isBusy { break }; try await Task.sleep(for: .milliseconds(2)) }
        precondition(model.result?.isComplete == true)
        await model.shutdown()
        print("PASS generated synthetic PDF/EPUB extraction coverage/code, preview file admission, deterministic partial/retry")
    }
    @MainActor static func crossPaneAdmission() async throws {
        let pending = PendingBookProvider()
        let controller = ReaderController(provider: nil, integrationEnabled: false, bookExtractor: BookExtractor(fixture), bookProvider: pending)
        let capture = ReaderCapture(schemaVersion: 1, kind: .clipboard, title: "Retained reading", text: "Synthetic source.", sourceURL: nil)
        try controller.model.restore(capture: capture, summary: .init(tldr: "Retained summary", points: [.init(text: "Source", sourceIDs: [1])]), language: "en")
        ReaderView(model: controller.model, library: controller.library, externalBusy: true).retryIfAvailable()
        precondition(!controller.model.isBusy && controller.model.summary?.tldr == "Retained summary", "Book busy guard must block direct regular-reader Retry actions")
        controller.book.importBook(URL(fileURLWithPath: "/fixture.epub")); await until { !controller.book.isBusy }
        controller.book.summarizeSelection(); await until { await pending.started() }
        controller.retryReading()
        precondition(!controller.model.isBusy && controller.model.summary?.tldr == "Retained summary", "Controller must reject regular Retry while book work is active")
        controller.book.cancel(); await pending.finish()
        await controller.shutdown()
        print("PASS cross-pane Retry admission preserves retained regular reading during book work")
    }
    @MainActor static func queuedCacheInvalidation() async throws {
        let provider = BookProvider(), model = ReaderBookModel(extractor: BookExtractor(fixture), provider: provider)
        model.importBook(URL(fileURLWithPath: "/fixture.epub")); await until { !model.isBusy }
        model.summarizeSelection(); await until { !model.isBusy }
        let before = await provider.count()
        model.changeLanguage("en"); model.changeLanguage("source")
        model.summarizeSelection(); model.cancel(); model.summarizeSelection()
        await until { !model.isBusy }
        let after = await provider.count()
        precondition(after == before + 3, "A reset-required job cancelled before it starts must not clear pending cache invalidation")
        await model.shutdown()
        print("PASS pending cache invalidation survives cancellation before queued job admission")
    }
    @MainActor static func removalFeedback() async throws {
        let model = ReaderBookModel(extractor: BookExtractor(fixture), provider: BookProvider())
        model.importBook(URL(fileURLWithPath: "/fixture.epub")); await until { !model.isBusy }
        model.summarizeSelection(); await until { !model.isBusy }
        let library = ReaderBookLibraryModel(store: ReaderMemoryBookStore())
        library.save(book: model); await until { !library.isBusy }
        precondition(library.feedback(for: model) == "Saved to Books.")
        let item = try ReaderBookLibraryItem(document: fixture, result: model.result!)
        library.remove(item); await until { !library.isBusy }
        precondition(library.feedback(for: model) == nil, "Removing a saved book must clear its prior Save success")
        await library.shutdown(); await model.shutdown()
        print("PASS confirmed book removal clears prior result Save feedback")
    }
    @MainActor static func captureBookAdmission() async throws {
        let capture = PendingBookCapture(), provider = BookProvider()
        let controller = ReaderController(provider: nil, captureScreen: { await capture.read() }, integrationEnabled: false,
            bookExtractor: BookExtractor(fixture), bookProvider: provider)
        controller.book.importBook(URL(fileURLWithPath: "/fixture.epub")); await until { !controller.book.isBusy }
        controller.book.selectSection(2)
        let plan = try ReaderBookPlan.make(document: fixture, unitIDs: [1])
        let note = ReaderSummary(tldr: "Saved search", points: [.init(text: "Original source", sourceIDs: [1])])
        let savedResult = ReaderBookResult(schemaVersion: 1, documentID: fixture.id, unitIDs: [1], language: "en", chunks: [.init(chunk: plan.chunks[0], summary: note)], overview: note)
        let saved = try ReaderBookLibraryItem(document: fixture, result: savedResult)
        controller.readScreen(); await until { await capture.started() }
        let revision = controller.book.revision
        precondition(!controller.openSavedBook(saved), "Saved-book Open must reject an outstanding selector")
        precondition(controller.book.revision == revision && controller.book.result == nil && controller.book.selectedUnitIDs == [2] && controller.book.document?.id == fixture.id, "Rejected Open must preserve current book source/result/revision")
        controller.summarizeBookSelection(); controller.summarizeWholeBook()
        precondition(!controller.book.isBusy && controller.book.selectedUnitIDs == [2], "Book actions must reject an outstanding selector before changing scope or starting inference")
        let calls = await provider.count(); precondition(calls == 0)
        controller.cancel()
        precondition(!controller.openSavedBook(saved), "Open must reject cancelled capture cleanup still in progress")
        await capture.finish()
        await until { !controller.hasPendingCaptureWork }
        precondition(controller.openSavedBook(saved), "Open is admitted after explicit capture cancellation")
        precondition(controller.book.selectedUnitIDs == [1] && controller.book.result?.overview?.tldr == "Saved search")
        await controller.shutdown()
        let restoredRevision = controller.book.revision
        precondition(!controller.openSavedBook(saved) && controller.book.revision == restoredRevision, "Closing controller rejects Open without replacing current results")
        controller.summarizeBookSelection(); controller.summarizeWholeBook()
        precondition(!controller.book.isBusy)
        print("PASS capture-to-book summary/Open admission preserves source/result/revision, and shutdown closes actions")
    }
    @MainActor static func pdfDraftRestoration() async throws {
        let pdf = ReaderBookDocument(schemaVersion: 1, format: .pdf, title: "Synthetic selected PDF", sections: [.init(id: 1, title: "Pages")], units: (1...3).map { .init(id: $0, sectionID: 1, locator: "Page \($0)", pageNumber: $0) }, sources: [.init(id: 1, unitID: 1, text: "First page"), .init(id: 2, unitID: 2, text: "Second page\n    code"), .init(id: 3, unitID: 3, text: "Third page")])
        let model = ReaderBookModel(extractor: BookExtractor(pdf), provider: BookProvider())
        model.importBook(URL(fileURLWithPath: "/fixture.pdf")); await until { !model.isBusy }
        model.selectPages(first: 2, last: 2)
        let imported = ReaderBookPageRangeDraft(book: model)
        precondition(imported.firstPage == "2" && imported.lastPage == "2")
        // A newly mounted Reader or a return from Library uses this same initializer.
        let readerRemount = ReaderBookPageRangeDraft(book: model), libraryRemount = ReaderBookPageRangeDraft(book: model)
        precondition(readerRemount == imported && libraryRemount == imported)
        let identity = model.documentIdentity, documentRevision = model.documentRevision
        var unapplied = imported; unapplied.firstPage = "3"
        model.changeLanguage("en")
        precondition(model.documentIdentity == identity && model.documentRevision == documentRevision && unapplied.firstPage == "3", "Unrelated updates must not reset draft hooks or recalculate identity")
        model.summarizeSelection(); await until { !model.isBusy }
        precondition(model.documentIdentity == identity && model.documentRevision == documentRevision)
        let saved = try ReaderBookLibraryItem(document: pdf, result: model.result!)
        let restored = ReaderBookModel(extractor: BookExtractor(pdf), provider: BookProvider())
        try restored.restore(document: saved.document, result: saved.result)
        precondition(ReaderBookPageRangeDraft(book: restored) == imported && restored.documentIdentity == identity)
        let previousRestore = restored.documentRevision
        try restored.restore(document: saved.document, result: saved.result)
        precondition(restored.documentRevision != previousRestore && ReaderBookPageRangeDraft(book: restored) == imported, "Restoring the same identity still refreshes draft selection")
        precondition(restored.result?.chunks[0].summary.points[0].sourceIDs == [2] && restored.document?.sources[1].text == "Second page\n    code")
        await restored.shutdown(); await model.shutdown()
        print("PASS imported/saved PDF range survives Reader/Library remount, cached identity stays stable during summary, and original references remain intact")
    }
    @MainActor static func spin() async { for _ in 0..<30 { await Task.yield() } }
    @MainActor static func until(_ predicate: () async -> Bool) async {
        for _ in 0..<1500 { if await predicate() { return }; try? await Task.sleep(for: .milliseconds(2)) }
        fatalError("Synthetic model wait timed out")
    }
}
