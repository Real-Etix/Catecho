import Foundation
import Combine

@MainActor final class ReaderBookModel: ObservableObject {
    @Published private(set) var document: ReaderBookDocument?
    @Published private(set) var result: ReaderBookResult?
    @Published private(set) var selectedUnitIDs: [Int] = []
    @Published private(set) var language = "source"
    @Published private(set) var isBusy = false
    @Published private(set) var isImporting = false
    @Published private(set) var error: String?
    @Published private(set) var progress: ReaderBookProgress?
    @Published private(set) var revision = UUID()
    @Published private(set) var documentRevision = UUID()
    var documentIdentity: String { documentID }
    @Published private(set) var restoredPartial = false
    enum Pane: String { case summary, ask }
    @Published private(set) var pane: Pane = .summary
    let questions: ReaderBookQuestionModel
    var hasPendingSummaryWork: Bool { work.hasPendingWork }
    private var questionChanges: AnyCancellable?
    var hasPendingWork: Bool { work.hasPendingWork || questions.hasPendingWork }
    func selectPane(_ value: Pane) { pane = value }
    private func configureQuestions() {
        questions.configure(document: document, unitIDs: selectedUnitIDs, language: language, sessionID: documentRevision)
    }
    private let extractor: any ReaderBookExtracting
    private let summarizer: ReaderBookSummarizer
    private let work = ReaderOwnedWork()
    private var active: Task<Void, Never>?
    private var freshSession = true
    private var documentID = ""
    @Published private(set) var plan: ReaderBookPlan?
    @Published private(set) var preflightError: String?
    private(set) var bookPlan: ReaderBookPlan?
    private(set) var bookPreflightError: String?
    init(extractor: any ReaderBookExtracting, provider: any ReaderBookGenerating, questionProvider: (any ReaderBookQuestionGenerating)? = nil) {
        questions = ReaderBookQuestionModel(provider: questionProvider ?? ReaderUnavailableQuestionProvider())
        self.extractor = extractor; summarizer = ReaderBookSummarizer(provider: provider)
        work.pendingWorkDidChange = { [weak self] in self?.objectWillChange.send() }
        questionChanges = questions.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }
    var estimate: Int? { plan?.estimatedRequests }
    private func refreshDocumentPlan() {
        documentRevision = UUID(); pane = .summary
        defer { configureQuestions() }
        guard let document else { documentID = ""; plan = nil; bookPlan = nil; preflightError = nil; bookPreflightError = nil; return }
        documentID = document.id
        do { bookPlan = try ReaderBookPlan.make(validDocument: document, documentID: documentID, unitIDs: document.units.map(\.id)); bookPreflightError = nil }
        catch { bookPlan = nil; bookPreflightError = Self.message(error) }
        refreshSelectionPlan()
    }
    private func refreshSelectionPlan() {
        defer { configureQuestions() }
        guard let document else { return }
        do { plan = try ReaderBookPlan.make(validDocument: document, documentID: documentID, unitIDs: selectedUnitIDs); preflightError = nil }
        catch { plan = nil; preflightError = Self.message(error) }
    }
    var selectedSources: [ReaderBookSource] {
        guard let document else { return [] }; let ids = Set(selectedUnitIDs)
        return document.sources.filter { ids.contains($0.unitID) }
    }
    var missingLocations: [String] {
        guard let document else { return [] }; let ids = Set(document.unreadableUnitIDs)
        return document.units.filter { ids.contains($0.id) }.map(\.locator)
    }
    var selectionTitle: String {
        guard let document else { return "Selection" }
        if selectedUnitIDs == document.units.map(\.id) { return "Whole book" }
        if document.format == .pdf, let first = selectedUnitIDs.first, let last = selectedUnitIDs.last { return "Physical pages \(first)–\(last)" }
        return document.sections.first { $0.id == document.units.first(where: { selectedUnitIDs.contains($0.id) })?.sectionID }?.title ?? "Selection"
    }
    // The selected URL exists only in this owned extraction closure, never in the model/store.
    func importBook(_ url: URL?) {
        guard let url, !work.isShuttingDown, !isBusy, !questions.hasPendingWork else { return }
        cancel(); document = nil; result = nil; selectedUnitIDs = []; error = nil; progress = nil
        refreshDocumentPlan(); freshSession = true; restoredPartial = false; isBusy = true; isImporting = true
        let id = revision, extractor = extractor
        enqueue { [weak self] in
            do {
                try Task.checkCancellation()
                let document = try await extractor.extract(url: url).validated()
                guard let self, self.revision == id, !Task.isCancelled else { return }
                self.document = document; self.selectedUnitIDs = document.units.map(\.id); self.refreshDocumentPlan()
                self.isBusy = false; self.isImporting = false
            } catch {
                guard let self, self.revision == id, !Task.isCancelled else { return }
                self.error = Self.message(error); self.isBusy = false; self.isImporting = false
            }
        }
    }
    func selectSection(_ id: Int) {
        guard let document else { return }
        updateSelection(document.units.filter { $0.sectionID == id }.map(\.id))
    }
    func selectPages(first: Int, last: Int) {
        guard let document, document.format == .pdf else { return }
        updateSelection(first > 0 && last >= first && last <= document.units.count ? Array(first...last) : [])
    }
    func selectBook() { guard let document else { return }; updateSelection(document.units.map(\.id)) }
    private func updateSelection(_ ids: [Int]) {
        guard !work.isShuttingDown, ids != selectedUnitIDs else { return }
        cancel(); selectedUnitIDs = ids; refreshSelectionPlan(); result = nil; progress = nil; error = nil; freshSession = true; restoredPartial = false
    }
    func changeLanguage(_ value: String) {
        guard !work.isShuttingDown, value != language, (try? ReaderBookEncoding.validateLanguage(value)) != nil else { return }
        cancel(); language = value; configureQuestions(); result = nil; progress = nil; error = nil; freshSession = true; restoredPartial = false
    }
    func summarizeBook() { guard !isBusy, !questions.hasPendingWork else { return }; selectBook(); summarizeSelection() }
    // Retry is this same explicit action; only compatible in-memory chunks are reused.
    func summarizeSelection() {
        guard !work.isShuttingDown, !isBusy, !questions.hasPendingWork, let document else { return }
        guard let plan else { error = preflightError; return }
        revision = UUID(); let id = revision, ids = selectedUnitIDs, language = language
        let summarizer = summarizer, reset = freshSession
        restoredPartial = false; result = nil; progress = nil; error = nil; isBusy = true
        enqueue { [weak self] in
            do {
                try Task.checkCancellation()
                if reset {
                    await summarizer.reset()
                    guard let self, self.revision == id, !Task.isCancelled else { return }
                    self.freshSession = false
                }
                let result = try await summarizer.summarize(document: document, unitIDs: ids, language: language) { [weak self] progress in
                    await self?.receive(progress, revision: id)
                }
                let validated = try result.validated(plan: plan)
                guard let self, self.revision == id, !Task.isCancelled else { return }
                self.result = validated; self.isBusy = false
            } catch {
                guard let self, self.revision == id, !Task.isCancelled else { return }
                self.error = Self.message(error); self.isBusy = false
            }
        }
    }
    private func receive(_ progress: ReaderBookProgress, revision id: UUID) {
        guard revision == id, !work.isShuttingDown, let plan else { return }
        self.progress = progress
        if let valid = try? progress.partial.validated(plan: plan) { result = valid }
    }
    func cancel() {
        revision = UUID(); active?.cancel(); work.cancel(); isBusy = false; isImporting = false
    }
    func restore(document: ReaderBookDocument, result: ReaderBookResult) throws {
        let document = try document.validated(), result = try result.validated(document: document)
        guard !work.isShuttingDown, !isBusy, !questions.hasPendingWork else { throw ReaderError("Finish or cancel the current book first.") }
        cancel(); self.document = document; self.result = result; selectedUnitIDs = result.unitIDs; language = result.language; refreshDocumentPlan()
        error = nil; progress = nil; freshSession = true; restoredPartial = !result.isComplete
    }
    // Every job waits for the previous provider/import cleanup; wrappers retain all retired tasks.
    private func enqueue(_ operation: @escaping @MainActor () async -> Void) {
        let previous = active
        let task = Task { await previous?.value; guard !Task.isCancelled else { return }; await operation() }
        active = task
        work.start { await task.value }
    }
    func beginShutdown() { questions.beginShutdown(); work.beginShutdown(); cancel() }
    func shutdown() async { beginShutdown(); async let questionWork: Void = questions.shutdown(); await work.shutdown(); await active?.value; await questionWork }
    static func message(_ error: Error) -> String {
        if let error = error as? ReaderBookError { return error.localizedDescription }
        return (error as? ReaderError)?.message ?? "The book could not finish. Try again."
    }
}

extension ReaderBookModel {
    func setPreviewState(_ state: String) {
        guard state != "import" else { return }
        let document = ReaderBookPreview.document()
        self.document = document; selectedUnitIDs = document.units.map(\.id)
        language = "en"; refreshDocumentPlan()
        if state == "selection" { selectSection(1) }
        if state == "loading" {
            isBusy = true
            progress = .init(completedRequests: 1, estimatedRequests: 3, stage: "Summarizing extracted sections", partial: .init(schemaVersion: 1, documentID: document.id, unitIDs: selectedUnitIDs, language: language, chunks: [], overview: nil))
        }
        if ["result", "partial", "saved"].contains(state) {
            let plan = try! ReaderBookPlan.make(document: document, unitIDs: selectedUnitIDs)
            let chunks = plan.chunks.prefix(state == "partial" ? 1 : plan.chunks.count).map { chunk in
                ReaderBookChunkResult(chunk: chunk, summary: ReaderSummary(tldr: "Binary search halves a sorted range and keeps its invariant.", points: [.init(text: "The interval shrinks at each step.", sourceIDs: chunk.sourceIDs)]))
            }
            result = .init(schemaVersion: 1, documentID: document.id, unitIDs: selectedUnitIDs, language: language, chunks: chunks, overview: state == "partial" ? nil : ReaderSummary(tldr: "A smaller search space, with sources close at hand.", points: [.init(text: "Binary search halves a sorted range.", sourceIDs: [1])]))
            if state == "partial" { error = "Synthetic interruption. Retry resumes completed sections in this session." }
        }
        if state == "error" { error = "Codex could not finish this summary. Check your CLI sign-in, then choose Retry summary." }
    }
}
