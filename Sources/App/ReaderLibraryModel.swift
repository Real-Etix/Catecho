import Foundation
import Combine

@MainActor final class ReaderLibraryModel: ObservableObject {
    @Published var query = ""
    @Published private(set) var items: [ReaderLibraryItem] = []
    @Published private(set) var unreadableCount = 0
    @Published private(set) var isBusy = false
    @Published private(set) var error: String?
    @Published private(set) var status: String?
    @Published private(set) var saveFeedback: String?
    @Published private(set) var isPresented = false
    private let store: any ReaderLibraryStoring
    private let searches = ReaderOwnedWork()
    private let mutations = ReaderOwnedWork()
    private var generation = UUID()
    private var loading = false
    private var mutating = false
    private var savedReaderRevision: UUID?

    init(store: any ReaderLibraryStoring) { self.store = store }
    // Library feedback is global; reader success belongs only to the saved revision.
    func status(for reader: ReaderModel) -> String? {
        savedReaderRevision == reader.revision ? saveFeedback : nil
    }
    func show() {
        guard !searches.isShuttingDown else { return }
        isPresented = true
        search()
    }
    func dismiss() {
        isPresented = false
        generation = UUID(); searches.cancel(); loading = false; updateBusy()
    }
    // Search is explicitly submitted, so typing never starts disk work.
    func search() {
        guard !searches.isShuttingDown else { return }
        generation = UUID(); searches.cancel()
        let id = generation, query = query, store = store
        loading = true; error = nil; updateBusy()
        searches.start { [weak self] in
            do {
                let result = try await store.list(query: query)
                guard let self, self.generation == id, !Task.isCancelled else { return }
                self.items = result.items; self.unreadableCount = result.unreadableCount
                self.loading = false; self.updateBusy()
            } catch {
                guard let self, self.generation == id, !Task.isCancelled else { return }
                self.error = Self.message(error); self.loading = false; self.updateBusy()
            }
        }
    }
    func save(reader: ReaderModel) {
        guard !mutations.isShuttingDown, !mutating, !reader.isBusy,
              let capture = reader.document?.capture, let summary = reader.summary else { return }
        save(capture: capture, summary: summary, language: reader.resultLanguage ?? reader.language, revision: reader.revision)
    }
    func save(capture: ReaderCapture, summary: ReaderSummary, language: String, revision: UUID? = nil) {
        guard !mutations.isShuttingDown, !mutating else { return }
        let store = store
        mutating = true; error = nil; savedReaderRevision = nil; status = nil; saveFeedback = nil; updateBusy()
        mutations.start { [weak self] in
            do {
                _ = try await store.save(capture: capture, summary: summary, language: language)
                guard let self, !Task.isCancelled else { return }
                self.savedReaderRevision = revision; self.status = "Saved to Library."; self.saveFeedback = self.status
                self.mutating = false; self.updateBusy()
                if self.isPresented { self.search() }
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.error = Self.message(error); self.saveFeedback = self.error; self.mutating = false; self.updateBusy()
            }
        }
    }
    // The view requires explicit destructive confirmation before calling this.
    func remove(_ item: ReaderLibraryItem) {
        guard !mutations.isShuttingDown, !mutating else { return }
        let store = store
        mutating = true; error = nil; savedReaderRevision = nil; status = nil; saveFeedback = nil; updateBusy()
        mutations.start { [weak self] in
            do {
                try await store.remove(id: item.id)
                guard let self, !Task.isCancelled else { return }
                self.items.removeAll { $0.id == item.id }
                self.status = "Removed from Library."
                self.mutating = false; self.updateBusy()
                if self.isPresented { self.search() }
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.error = Self.message(error); self.mutating = false; self.updateBusy()
            }
        }
    }
    @discardableResult func open(_ item: ReaderLibraryItem, reader: ReaderModel) -> Bool {
        guard !searches.isShuttingDown, !reader.isBusy else { return false }
        do {
            let item = try item.validated()
            try reader.restore(capture: item.capture, summary: item.summary, language: item.language)
            dismiss()
            return true
        } catch { self.error = Self.message(error); return false }
    }
    func beginShutdown() {
        searches.beginShutdown(); mutations.beginShutdown(); dismiss()
        mutating = false; updateBusy()
    }
    func shutdown() async {
        beginShutdown()
        async let pendingSearches: Void = searches.shutdown()
        await mutations.shutdown()
        await pendingSearches
    }
    private func updateBusy() { isBusy = loading || mutating }
    private static func message(_ error: Error) -> String {
        // Do not expose arbitrary adapter/filesystem error descriptions.
        (error as? ReaderError)?.message ?? "The library could not finish. Try again."
    }
}

// Synthetic stores are used for tests, renders and integration-disabled controllers.
// They never consult preferences, accounts, capture services or disk paths.
actor ReaderMemoryLibraryStore: ReaderLibraryStoring {
    private var items: [ReaderLibraryItem]
    init(items: [ReaderLibraryItem] = []) { self.items = items }
    func save(capture: ReaderCapture, summary: ReaderSummary, language: String) async throws -> ReaderLibraryItem {
        let item = try ReaderLibraryItem(capture: capture, summary: summary, language: language)
        if let existing = items.first(where: { $0.id == item.id }) { return existing }
        items.append(item); return item
    }
    func list(query: String) async throws -> ReaderLibraryListing {
        let matching = items.filter { item in
            query.isEmpty || ([item.capture.title, item.capture.sourceURL ?? "", item.capture.text, item.summary.tldr] + item.summary.points.map(\.text))
                .contains { $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }.sorted { $0.savedAt == $1.savedAt ? $0.id < $1.id : $0.savedAt > $1.savedAt }
        return .init(items: matching, unreadableCount: 0)
    }
    func remove(id: String) async throws { items.removeAll { $0.id == id } }
}

extension ReaderLibraryModel {
    // Synchronous render fixtures; never create or read the on-disk library.
    static func preview(_ state: String, reader: ReaderModel? = nil) -> ReaderLibraryModel {
        let reader = reader ?? ReaderModel.preview("media-result")
        let item = try! ReaderLibraryItem(capture: reader.document!.capture, summary: reader.summary!, language: "en", savedAt: Date(timeIntervalSince1970: 1_793_232_000))
        let fixtures = state == "library-empty" ? [] : [item]
        let model = ReaderLibraryModel(store: ReaderMemoryLibraryStore(items: fixtures))
        model.isPresented = state.hasPrefix("library-")
        if state == "library-results" { model.items = fixtures; model.unreadableCount = 1 }
        if state == "library-no-results" { model.query = "unmatched phrase" }
        if state == "library-error" { model.error = "The library could not be opened. Try again." }
        if state == "saved-reader" { model.savedReaderRevision = reader.revision; model.status = "Saved to Library."; model.saveFeedback = model.status }
        return model
    }
}
