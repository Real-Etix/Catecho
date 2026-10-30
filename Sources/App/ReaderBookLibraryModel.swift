import Foundation
import Combine

@MainActor final class ReaderBookLibraryModel: ObservableObject {
    @Published var query = ""
    @Published private(set) var items: [ReaderBookLibraryItem] = []
    @Published private(set) var unreadableCount = 0
    @Published private(set) var isBusy = false
    @Published private(set) var isPresented = false
    @Published private(set) var error: String?
    @Published private(set) var status: String?
    private let store: any ReaderBookStoring
    private let searches = ReaderOwnedWork(), mutations = ReaderOwnedWork()
    private var generation = UUID()
    private var loading = false, mutating = false
    private var feedbackRevision: UUID?
    @Published private(set) var saveFeedback: String?
    init(store: any ReaderBookStoring) { self.store = store }
    func feedback(for book: ReaderBookModel) -> String? { feedbackRevision == book.revision ? saveFeedback : nil }
    func show() { guard !searches.isShuttingDown else { return }; isPresented = true; search() }
    func dismiss() { isPresented = false; generation = UUID(); searches.cancel(); loading = false; updateBusy() }
    func search() {
        guard !searches.isShuttingDown else { return }
        generation = UUID(); searches.cancel(); let id = generation, query = query, store = store
        loading = true; error = nil; updateBusy()
        searches.start { [weak self] in
            do {
                let listing = try await store.list(query: query)
                let valid = try listing.items.map { try $0.validated() }
                guard let self, self.generation == id, !Task.isCancelled else { return }
                self.items = valid; self.unreadableCount = listing.unreadableCount; self.loading = false; self.updateBusy()
            } catch {
                guard let self, self.generation == id, !Task.isCancelled else { return }
                self.error = ReaderBookModel.message(error); self.loading = false; self.updateBusy()
            }
        }
    }
    func save(book: ReaderBookModel) {
        guard !mutations.isShuttingDown, !mutating, !book.isBusy, let document = book.document, let result = book.result, !result.chunks.isEmpty else { return }
        save(document: document, result: result, revision: book.revision)
    }
    func save(document: ReaderBookDocument, result: ReaderBookResult, revision: UUID? = nil) {
        guard !mutations.isShuttingDown, !mutating, !result.chunks.isEmpty else { return }
        let store = store
        mutating = true; error = nil; status = nil; feedbackRevision = revision; saveFeedback = nil; updateBusy()
        mutations.start { [weak self] in
            do {
                _ = try await store.save(document: document, result: result)
                guard let self, !Task.isCancelled else { return }
                self.status = "Saved to Books."; self.saveFeedback = self.status; self.mutating = false; self.updateBusy()
                if self.isPresented { self.search() }
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.error = ReaderBookModel.message(error); self.saveFeedback = self.error; self.mutating = false; self.updateBusy()
            }
        }
    }
    @discardableResult func open(_ item: ReaderBookLibraryItem, book: ReaderBookModel) -> Bool {
        guard !searches.isShuttingDown, !book.isBusy else { return false }
        do { let valid = try item.validated(); try book.restore(document: valid.document, result: valid.result); dismiss(); return true }
        catch { self.error = ReaderBookModel.message(error); return false }
    }
    // Called only after the view's explicit Remove confirmation.
    func remove(_ item: ReaderBookLibraryItem) {
        guard !mutations.isShuttingDown, !mutating else { return }
        let store = store; mutating = true; error = nil; status = nil; feedbackRevision = nil; saveFeedback = nil; updateBusy()
        mutations.start { [weak self] in
            do {
                try await store.remove(id: item.id)
                guard let self, !Task.isCancelled else { return }
                self.items.removeAll { $0.id == item.id }; self.status = "Removed from Books."; self.mutating = false; self.updateBusy()
                if self.isPresented { self.search() }
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.error = ReaderBookModel.message(error); self.mutating = false; self.updateBusy()
            }
        }
    }
    private func updateBusy() { isBusy = loading || mutating }
    func beginShutdown() { searches.beginShutdown(); mutations.beginShutdown(); dismiss(); mutating = false; updateBusy() }
    func shutdown() async { beginShutdown(); async let a: Void = searches.shutdown(); await mutations.shutdown(); await a }
}
actor ReaderMemoryBookStore: ReaderBookStoring {
    private var items: [ReaderBookLibraryItem]
    init(items: [ReaderBookLibraryItem] = []) { self.items = items }
    func save(document: ReaderBookDocument, result: ReaderBookResult) async throws -> ReaderBookLibraryItem {
        let item = try ReaderBookLibraryItem(document: document, result: result)
        if let existing = items.first(where: { $0.id == item.id }) { return existing }
        items.append(item); return item
    }
    func list(query: String) async throws -> ReaderBookLibraryListing {
        let items = items.filter { item in
            query.isEmpty || ([item.document.title, item.result.overview?.tldr ?? ""] + item.document.sources.map(\.text) + item.result.chunks.map(\.summary.tldr))
                .contains { $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }.sorted { $0.savedAt > $1.savedAt }
        return .init(items: items, unreadableCount: 0)
    }
    func remove(id: String) async throws { items.removeAll { $0.id == id } }
}

extension ReaderBookLibraryModel {
    static func preview(_ state: String, book: ReaderBookModel) -> ReaderBookLibraryModel {
        let item = try? book.document.flatMap { document in try book.result.map { try ReaderBookLibraryItem(document: document, result: $0) } }
        let model = ReaderBookLibraryModel(store: ReaderMemoryBookStore(items: item.map { [$0] } ?? []))
        if state.hasPrefix("library") { model.isPresented = true }
        if state == "library" { model.items = item.map { [$0] } ?? []; model.unreadableCount = 1 }
        if state == "library-loading" { model.loading = true; model.updateBusy() }
        if state == "library-error" { model.error = "The saved books could not be opened. Try again." }
        if state == "library-no-match" { model.query = "unmatched words" }
        if state == "saved" { model.feedbackRevision = book.revision; model.saveFeedback = "Saved to Books."; model.status = model.saveFeedback }
        return model
    }
}
