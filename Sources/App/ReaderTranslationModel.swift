import Foundation
import Combine

@MainActor protocol ReaderTranslationPreferences: AnyObject {
    var targetLanguage: String { get set }
}
@MainActor final class ReaderTranslationMemoryPreferences: ReaderTranslationPreferences {
    var targetLanguage = "zh-Hans"
}
@MainActor final class ReaderTranslationDefaults: ReaderTranslationPreferences {
    private let defaults: UserDefaults
    init(_ defaults: UserDefaults) { self.defaults = defaults }
    var targetLanguage: String {
        get { defaults.string(forKey: "reader.translation.target") ?? "zh-Hans" }
        set { defaults.set(newValue, forKey: "reader.translation.target") }
    }
}
struct ReaderUnavailableTranslationProvider: ReaderTranslating {
    func translate(document: ReaderTranslationDocument, language: String) async throws -> ReaderTranslationResult {
        throw ReaderError("Codex CLI was not found. Install it and sign in, then reopen Catecho.")
    }
}

@MainActor final class ReaderTranslationModel: ObservableObject {
    struct Request: Identifiable {
        let id = UUID()
        let document: ReaderTranslationDocument
        let language: String
    }
    static let maximumWaiting = 20
    @Published private(set) var document: ReaderTranslationDocument?
    @Published private(set) var result: ReaderTranslationResult?
    @Published private(set) var resultLanguage: String?
    @Published private(set) var target: String
    @Published private(set) var isBusy = false
    @Published private(set) var error: String?
    @Published private(set) var waiting: [Request] = []
    @Published var inboxPendingCount = 0
    private let provider: any ReaderTranslating
    private let preferences: any ReaderTranslationPreferences
    private let work = ReaderOwnedWork()
    private var revision = UUID()
    var stateDidChange: (@MainActor () -> Void)?
    var hasPendingWork: Bool { work.hasPendingWork }
    var pendingCount: Int { waiting.count + inboxPendingCount }
    var displayDocument: ReaderTranslationDocument? {
        if result == nil && !hasPendingWork { return waiting.first?.document ?? document }
        return document ?? waiting.first?.document
    }
    var progress: String? { isBusy ? "Translating selected text…" : hasPendingWork ? "Finishing cancellation…" : nil }
    init(provider: any ReaderTranslating = ReaderUnavailableTranslationProvider(), preferences: (any ReaderTranslationPreferences)? = nil) {
        self.provider = provider
        self.preferences = preferences ?? ReaderTranslationMemoryPreferences()
        let preferred = self.preferences.targetLanguage
        target = ["en", "zh-Hans", "zh-Hant"].contains(preferred) ? preferred : "zh-Hans"
        work.pendingWorkDidChange = { [weak self] in
            self?.objectWillChange.send(); self?.stateDidChange?()
        }
    }
    func changeTarget(_ language: String) {
        guard !work.isShuttingDown, ["en", "zh-Hans", "zh-Hant"].contains(language) else { return }
        target = language; preferences.targetLanguage = language
    }
    func enqueue(_ selection: ReaderTranslationSelection) throws {
        do {
            guard !work.isShuttingDown else { throw ReaderError("Translation is closing.") }
            let document = try ReaderTranslationDocument(selection: selection)
            guard waiting.count < Self.maximumWaiting else { throw ReaderError("20 translations are already waiting. Clear waiting or let one finish, then send this selection again.") }
            waiting.append(Request(document: document, language: target))
            error = nil
        } catch { showError(error.localizedDescription); throw error }
    }
    func startNext() {
        guard !work.isShuttingDown, !hasPendingWork, !waiting.isEmpty else { return }
        let request = waiting.removeFirst(), id = UUID()
        revision = id; document = request.document; result = nil; resultLanguage = nil; error = nil; isBusy = true
        let provider = provider
        work.start { [weak self] in
            do {
                try Task.checkCancellation()
                let result = try await provider.translate(document: request.document, language: request.language).validated(document: request.document)
                guard let self, self.revision == id, !Task.isCancelled else { return }
                self.result = result; self.resultLanguage = request.language; self.isBusy = false
            } catch {
                guard let self, self.revision == id, !Task.isCancelled else { return }
                self.error = error.localizedDescription; self.isBusy = false
            }
        }
    }
    func cancel() {
        revision = UUID(); work.cancel(); isBusy = false
    }
    func clearWaiting() { waiting.removeAll() }
    func showError(_ message: String) { error = message }
    func beginShutdown() { work.beginShutdown(); cancel(); clearWaiting(); inboxPendingCount = 0 }
    func shutdown() async { beginShutdown(); await work.shutdown() }
    var copyTranslation: String { result?.translations.map(\.text).joined(separator: "\n\n") ?? "" }
    var copyAll: String {
        guard let result, let document else { return "" }
        var lines = ["\(document.selection.kind == .clipboard ? "Copied" : "Selected") text only · \(resultLanguage ?? "")", document.selection.title, "Translation", copyTranslation, "Meaning", result.meaning]
        for (label, entries) in [("Terms", result.terms), ("Structure", result.structures)] where !entries.isEmpty {
            lines.append(label)
            lines += entries.map { "\($0.quote) [\($0.sourceIDs.map(String.init).joined(separator: ", "))]\n\($0.explanation)" }
        }
        if !result.ambiguity.isEmpty { lines += ["Ambiguity", result.ambiguity] }
        if !result.examples.isEmpty { lines += ["Generated examples (not source text)"] + result.examples }
        lines.append("Original blocks")
        lines += document.blocks.map { "[\($0.id)] \($0.text)" }
        return lines.joined(separator: "\n\n")
    }
}
