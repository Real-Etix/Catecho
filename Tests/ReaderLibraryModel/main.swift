import Foundation

actor Provider: ReaderSummarizing {
    private var calls = 0
    func summarize(document: ReaderDocument, language: String) async throws -> ReaderSummary {
        calls += 1
        return ReaderSummary(tldr: "Explicit retry", points: [.init(text: "Point", sourceIDs: [1])])
    }
    func count() -> Int { calls }
}
actor SuspendedProvider: ReaderSummarizing {
    private var continuation: CheckedContinuation<ReaderSummary, Error>?
    private var calls = 0
    func summarize(document: ReaderDocument, language: String) async throws -> ReaderSummary {
        calls += 1
        return try await withCheckedThrowingContinuation { continuation = $0 }
    }
    func count() -> Int { calls }
    func finish() { continuation?.resume(returning: .init(tldr: "Stale generation", points: [.init(text: "Stale", sourceIDs: [1])])) ; continuation = nil }
}
actor Media: ReaderMediaReading {
    private var calls = 0
    func read(_ request: ReaderMediaRequest) async throws -> ReaderCapture {
        calls += 1
        throw ReaderError("Synthetic media failure")
    }
    func count() -> Int { calls }
}
actor ControlledStore: ReaderLibraryStoring {
    var searches: [(String, CheckedContinuation<ReaderLibraryListing, Error>)] = []
    var saves: [(ReaderCapture, ReaderSummary, String, CheckedContinuation<ReaderLibraryItem, Error>)] = []
    var removals: [(String, CheckedContinuation<Void, Error>)] = []
    func list(query: String) async throws -> ReaderLibraryListing {
        try await withCheckedThrowingContinuation { searches.append((query, $0)) }
    }
    func save(capture: ReaderCapture, summary: ReaderSummary, language: String) async throws -> ReaderLibraryItem {
        try await withCheckedThrowingContinuation { saves.append((capture, summary, language, $0)) }
    }
    func remove(id: String) async throws { try await withCheckedThrowingContinuation { removals.append((id, $0)) } }
    func searchCount() -> Int { searches.count }
    func saveCount() -> Int { saves.count }
    func removalCount() -> Int { removals.count }
    func finishSearch(_ index: Int, items: [ReaderLibraryItem], unreadable: Int = 0) {
        searches[index].1.resume(returning: .init(items: items, unreadableCount: unreadable))
    }
    func finishSave(_ index: Int, fail: Bool = false) throws {
        let value = saves[index]
        if fail { value.3.resume(throwing: ReaderError("Synthetic save failure")) }
        else { value.3.resume(returning: try ReaderLibraryItem(capture: value.0, summary: value.1, language: value.2)) }
    }
    func savedCapture(_ index: Int) -> ReaderCapture { saves[index].0 }
    func savedSummary(_ index: Int) -> ReaderSummary { saves[index].1 }
    func savedLanguage(_ index: Int) -> String { saves[index].2 }
    func finishRemove(_ index: Int, fail: Bool = false) {
        if fail { removals[index].1.resume(throwing: ReaderError("Synthetic remove failure")) }
        else { removals[index].1.resume() }
    }
}
@main struct LibraryTests {
    static let capture = ReaderCapture(schemaVersion: 1, kind: .transcript, title: "Synthetic · 二分查找", text: "[00:00:01–00:00:03] 二分查找 halves the range.\n\n[00:00:10–00:00:12] Keep source passages.", sourceURL: "https://www.youtube.com/watch?v=abcdefghijk")
    static let summary = ReaderSummary(tldr: "Halve the range.", points: [.init(text: "Keep sources.", sourceIDs: [1, 2])])
    @MainActor static func main() async throws {
        let provider = Provider(), media = Media(), reader = ReaderModel(provider: Provider())
        let tested = ReaderModel(provider: provider)
        tested.readMedia(.init(schemaVersion: 1, kind: "url", value: "https://youtu.be/abcdefghijk"), using: media)
        await until { tested.error != nil }
        try tested.restore(capture: capture, summary: summary, language: "zh-Hant")
        precondition(!tested.isBusy && !tested.isPreparingMedia && tested.error == nil)
        precondition(tested.document?.passages.map(\.id) == [1, 2] && tested.document?.capture.text == capture.text)
        precondition(tested.language == "zh-Hant" && tested.summary?.points[0].sourceIDs == [1, 2])
        precondition(ReaderMediaTimestamp.link(for: tested.document!.passages[1], in: tested.document!)?.absoluteString.contains("t=10") == true)
        let providerCount = await provider.count(), mediaCount = await media.count()
        precondition(providerCount == 0 && mediaCount == 1, "Restore must not invoke inference or extraction")
        for invalidLanguage in ["invalid"] {
            do { try tested.restore(capture: capture, summary: summary, language: invalidLanguage); fatalError("Invalid language accepted") } catch {}
        }
        let invalidSummary = ReaderSummary(tldr: "Invalid", points: [.init(text: "Bad reference", sourceIDs: [999])])
        do { try tested.restore(capture: capture, summary: invalidSummary, language: "en"); fatalError("Invalid reference accepted") } catch {}
        do { try tested.restore(capture: .init(schemaVersion: 1, kind: .page, title: "Invalid", text: " ", sourceURL: nil), summary: summary, language: "en"); fatalError("Invalid capture accepted") } catch {}
        precondition(tested.document?.capture.title == capture.title && tested.language == "zh-Hant" && tested.summary?.tldr == summary.tldr)
        // Successful restore clears media retry even after a later summary-free error.
        tested.cancel(); tested.retry()
        await until { tested.summary?.tldr == "Explicit retry" }
        let afterRetryMedia = await media.count()
        precondition(afterRetryMedia == 1)
        let staleProvider = SuspendedProvider()
        let replacing = ReaderModel(provider: staleProvider)
        replacing.accept(capture)
        await until { await staleProvider.count() == 1 }
        do { try replacing.restore(capture: capture, summary: invalidSummary, language: "en"); fatalError("Invalid restore accepted") } catch {}
        precondition(replacing.isBusy, "Invalid restore must not cancel existing inference")
        try replacing.restore(capture: capture, summary: summary, language: "zh-Hant")
        await staleProvider.finish()
        for _ in 0..<20 { await Task.yield() }
        precondition(replacing.summary?.tldr == summary.tldr && !replacing.isBusy, "Old inference must not replace a restored summary")
        await replacing.shutdown()
        print("PASS restore validates before replacement, preserves sources/language/timestamps, makes no provider/media call, clears media retry")

        try await feedbackOwnership()

        try reader.restore(capture: capture, summary: summary, language: "zh-Hans")
        let store = ControlledStore()
        let model = ReaderLibraryModel(store: store)
        model.save(reader: reader)
        await until { await store.saveCount() == 1 }
        try reader.restore(capture: .init(schemaVersion: 1, kind: .clipboard, title: "Newer reader", text: "New content.", sourceURL: nil), summary: .init(tldr: "New result", points: [.init(text: "New", sourceIDs: [1])]), language: "en")
        let savedCapture = await store.savedCapture(0)
        let savedSummary = await store.savedSummary(0), savedLanguage = await store.savedLanguage(0)
        precondition(savedCapture.text == capture.text, "Save must snapshot the completed reader before suspension")
        precondition(savedSummary.tldr == summary.tldr && savedSummary.points[0].sourceIDs == [1, 2] && savedLanguage == "zh-Hans", "Delayed Save must retain the original summary, references and output language")
        try await store.finishSave(0)
        await until { model.status != nil }
        precondition(reader.document?.capture.title == "Newer reader" && model.status == "Saved to Library.")
        precondition(ReaderView(model: reader, library: model).libraryFeedback == nil, "Delayed Save A must not mark newer reader B saved")
        model.save(reader: reader)
        await until { await store.saveCount() == 2 }
        try await store.finishSave(1, fail: true)
        await until { model.error != nil }
        precondition(reader.summary?.tldr == "New result")
        precondition(ReaderView(model: reader, library: model).libraryFeedback == model.error, "Save errors remain visible without discarding the current result")
        let item = try ReaderLibraryItem(capture: capture, summary: summary, language: "zh-Hant")
        model.show()
        await until { await store.searchCount() == 1 }
        model.query = "new"; model.search()
        await until { await store.searchCount() == 2 }
        await store.finishSearch(1, items: [item], unreadable: 2)
        await until { model.items.count == 1 }
        await store.finishSearch(0, items: [])
        for _ in 0..<20 { await Task.yield() }
        precondition(model.items.count == 1 && model.unreadableCount == 2, "Stale search must not replace current results")
        model.remove(item)
        await until { await store.removalCount() == 1 }
        await store.finishRemove(0, fail: true)
        await until { model.error != nil }
        precondition(model.items.count == 1 && reader.summary?.tldr == "New result", "Failed removal retains library/reader results")
        precondition(model.open(item, reader: reader))
        precondition(!model.isPresented && reader.language == "zh-Hant" && reader.document?.capture.text == capture.text)
        // Busy reader admission is rejected without replacing its source.
        reader.accept(.init(schemaVersion: 1, kind: .clipboard, title: "Busy", text: "Busy source.", sourceURL: nil))
        precondition(!model.open(item, reader: reader) && reader.document?.capture.title == "Busy")
        await reader.shutdown()
        print("PASS snapshot save, save/remove failure retention, stale search isolation, UI open restoration and busy admission")

        model.show()
        await until { await store.searchCount() == 3 }
        model.dismiss()
        var drained = false
        let shutdown = Task { await model.shutdown(); drained = true }
        for _ in 0..<20 { await Task.yield() }
        precondition(!drained, "Shutdown must await cancelled pending disk work")
        await store.finishSearch(2, items: [])
        await shutdown.value
        model.show(); model.save(reader: reader)
        for _ in 0..<20 { await Task.yield() }
        let searchCount = await store.searchCount()
        precondition(drained && searchCount == 3 && !model.isPresented)
        print("PASS dismiss invalidates pending results; shutdown drains work and closes admission")

        let pendingStore = ControlledStore()
        let pending = ReaderLibraryModel(store: pendingStore)
        pending.save(reader: tested)
        await until { await pendingStore.saveCount() == 1 }
        var mutationDrained = false
        let mutationShutdown = Task { await pending.shutdown(); mutationDrained = true }
        for _ in 0..<20 { await Task.yield() }
        precondition(!mutationDrained, "Shutdown must await in-flight Save completion")
        try await pendingStore.finishSave(0)
        await mutationShutdown.value
        precondition(pending.status == nil && !pending.isBusy, "Cancelled Save completion must not publish stale UI state")
        precondition(ReaderView(model: tested, library: pending).libraryFeedback == nil)
        print("PASS shutdown awaits pending mutation and suppresses its cancelled callback")

        let controllerStore = ControlledStore()
        let controller = ReaderController(provider: provider, integrationEnabled: false, libraryStore: controllerStore)
        controller.library.show()
        await until { await controllerStore.searchCount() == 1 }
        var controllerDrained = false
        let controllerShutdown = Task { await controller.shutdown(); controllerDrained = true }
        for _ in 0..<20 { await Task.yield() }
        precondition(!controllerDrained, "Controller shutdown must retain and await library disk work")
        await controllerStore.finishSearch(0, items: [])
        await controllerShutdown.value
        precondition(controllerDrained && !controller.library.isPresented)
        print("PASS integration-disabled controller owns injected library and awaits its shutdown")

        let root = URL(fileURLWithPath: "/private/tmp/CatechoLibraryModel-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let real = ReaderLibraryModel(store: ReaderLibraryStore(root: root))
        let restored = ReaderModel(provider: provider)
        try restored.restore(capture: capture, summary: summary, language: "zh-Hant")
        real.save(reader: restored)
        await until { real.status != nil }
        real.save(reader: restored)
        await until { !real.isBusy }
        precondition(real.status == "Saved to Library.", "Repeated save must report success")
        precondition(ReaderView(model: restored, library: real).libraryFeedback == "Saved to Library.", "Duplicate Save of current result must retain visible success")
        let reopened = ReaderLibraryModel(store: ReaderLibraryStore(root: root))
        reopened.show()
        await until { !reopened.isBusy }
        precondition(reopened.items.count == 1)
        precondition(reopened.open(reopened.items[0], reader: restored))
        precondition(restored.language == "zh-Hant" && restored.document?.passages.count == 2)
        let finalCalls = await provider.count()
        precondition(finalCalls == 1, "Integrated reopen must not call provider")
        await real.shutdown(); await reopened.shutdown(); await restored.shutdown(); await tested.shutdown()
        print("PASS real private temporary store round-trip, repeated Save and inference-free reopening")
    }
    @MainActor static func feedbackOwnership() async throws {
        let store = ControlledStore(), library = ReaderLibraryModel(store: store)
        let reader = ReaderModel(provider: Provider())
        let view = ReaderView(model: reader, library: library)
        try reader.restore(capture: capture, summary: summary, language: "en")
        library.save(reader: reader)
        await until { await store.saveCount() == 1 }
        try await store.finishSave(0)
        await until { !library.isBusy }
        precondition(view.libraryFeedback == "Saved to Library.", "Unchanged current result must show Save success")

        let newer = ReaderCapture(schemaVersion: 1, kind: .clipboard, title: "Unsaved B", text: "Another synthetic excerpt.", sourceURL: nil)
        try reader.restore(capture: newer, summary: .init(tldr: "Unsaved result", points: [.init(text: "Another point", sourceIDs: [1])]), language: "en")
        precondition(view.libraryFeedback == nil, "Completed Save A must not mark unsaved reader B saved")
        precondition(library.status == "Saved to Library.", "Reader feedback scoping must preserve library feedback")

        try reader.restore(capture: capture, summary: summary, language: "en")
        library.save(reader: reader)
        await until { await store.saveCount() == 2 }
        try await store.finishSave(1)
        await until { !library.isBusy }
        precondition(view.libraryFeedback == "Saved to Library.")
        let changedSummary = ReaderSummary(tldr: "Changed summary", points: [.init(text: "New point", sourceIDs: [2])])
        try reader.restore(capture: capture, summary: changedSummary, language: "en")
        precondition(view.libraryFeedback == nil, "Same capture with a changed summary must not inherit Save success")

        library.save(reader: reader)
        await until { await store.saveCount() == 3 }
        try await store.finishSave(2)
        await until { !library.isBusy }
        precondition(view.libraryFeedback == "Saved to Library.")
        reader.retry()
        precondition(view.libraryFeedback == nil, "Retry must hide success while replacing the summary")
        await until { !reader.isBusy }
        precondition(reader.summary?.tldr == "Explicit retry" && view.libraryFeedback == nil, "Retried summary must require its own Save")

        library.save(reader: reader)
        await until { await store.saveCount() == 4 }
        try await store.finishSave(3)
        await until { !library.isBusy }
        precondition(view.libraryFeedback == "Saved to Library.")
        reader.changeLanguage("zh-Hant")
        precondition(view.libraryFeedback == nil, "Language change must hide the previous Save success")
        await until { !reader.isBusy }
        precondition(reader.language == "zh-Hant" && view.libraryFeedback == nil, "Changed language must require Save even when summary text is identical")

        library.save(reader: reader)
        await until { await store.saveCount() == 5 }
        reader.changeLanguage("en")
        await until { !reader.isBusy }
        let savedLanguage = await store.savedLanguage(4)
        precondition(savedLanguage == "zh-Hant", "Language changes must not alter an in-flight Save snapshot")
        try await store.finishSave(4)
        await until { !library.isBusy }
        precondition(library.status == "Saved to Library." && view.libraryFeedback == nil, "Delayed Save must not mark a changed output language saved")
        let preview = ReaderLibraryModel.preview("saved-reader", reader: reader)
        precondition(ReaderView(model: reader, library: preview).libraryFeedback == "Saved to Library.", "Saved-reader fixture must use the displayed reader revision")
        precondition(ReaderView(model: ReaderModel.preview("media-result"), library: preview).libraryFeedback == nil, "Saved feedback must not apply to another reader instance")
        await library.shutdown(); await reader.shutdown()
        print("PASS reader feedback belongs to the saved result across replacement, summary retry and language change")
    }
    @MainActor static func until(_ predicate: () async -> Bool) async {
        for _ in 0..<1000 { if await predicate() { return }; try? await Task.sleep(for: .milliseconds(2)) }
        fatalError("Timed out waiting for synthetic fixture")
    }
}
