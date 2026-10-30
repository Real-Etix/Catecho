import Foundation
import Combine

struct ReaderUnavailableQuestionProvider: ReaderBookQuestionGenerating {
    func answer(prompt: ReaderBookQuestionPrompt) async throws -> ReaderBookAnswer {
        throw ReaderError("Book questions are unavailable. Check your Codex CLI sign-in, then try Ask again.")
    }
}

// Q&A belongs to this open book session only. No store or pasteboard is accessed here.
@MainActor final class ReaderBookQuestionModel: ObservableObject {
    @Published private(set) var question = ""
    @Published private(set) var plan: ReaderBookQuestionPlan?
    @Published private(set) var result: ReaderBookQuestionResult?
    @Published private(set) var error: String?
    @Published private(set) var progress: ReaderBookQuestionProgress?
    @Published private(set) var isBusy = false
    @Published private(set) var bookPlan: ReaderBookQuestionPlan?
    @Published private(set) var bookPreflightError: String?
    private var document: ReaderBookDocument?
    private var documentID = ""
    private var sourcePlan: ReaderBookPlan?
    private var wholeSourcePlan: ReaderBookPlan?
    private var sourceError: String?
    private var wholeSourceError: String?
    private var unitIDs: [Int] = []
    private var language = "source"
    private var sessionID: UUID?
    private var revision = UUID()
    private var freshSession = true
    private let questioner: ReaderBookQuestioner
    private let work = ReaderOwnedWork()
    private var active: Task<Void, Never>?
    var hasPendingWork: Bool { work.hasPendingWork }

    init(provider: any ReaderBookQuestionGenerating) {
        questioner = ReaderBookQuestioner(provider: provider)
        work.pendingWorkDidChange = { [weak self] in self?.objectWillChange.send() }
    }
    func configure(document: ReaderBookDocument?, unitIDs: [Int], language: String, sessionID: UUID) {
        // The owning book changes sessionID on import/reopen, including same-book reopen.
        let newSession = self.sessionID != sessionID
        guard newSession || self.unitIDs != unitIDs || self.language != language else { return }
        invalidate()
        self.unitIDs = unitIDs; self.language = language; self.sessionID = sessionID
        if newSession {
            question = ""
            self.document = try? document?.validated()
            documentID = self.document?.id ?? ""
            wholeSourcePlan = nil; wholeSourceError = nil
            if let document = self.document {
                do { wholeSourcePlan = try ReaderBookPlan.make(validDocument: document, documentID: documentID, unitIDs: document.units.map(\.id)) }
                catch { wholeSourceError = ReaderBookModel.message(error) }
            }
        }
        sourcePlan = nil; sourceError = nil
        if let document = self.document {
            do { sourcePlan = unitIDs == document.units.map(\.id) ? wholeSourcePlan : try ReaderBookPlan.make(validDocument: document, documentID: documentID, unitIDs: unitIDs) }
            catch { sourceError = ReaderBookModel.message(error) }
            if sourcePlan == nil && sourceError == nil { sourceError = wholeSourceError }
        }
        refreshPlans()
    }
    func updateQuestion(_ value: String) {
        guard !work.isShuttingDown, value != question else { return }
        invalidate(); question = value; refreshPlans()
    }
    private func invalidate() {
        cancel(); result = nil; progress = nil; error = nil; freshSession = true
    }
    // Structural chunks/identity are cached at configure, not rehashed on typing
    // or SwiftUI rendering. Exact leaf payload checks still include each question.
    private func refreshPlans() {
        plan = nil; bookPlan = nil; error = nil; bookPreflightError = nil
        guard document != nil, !question.isEmpty else { return }
        do {
            try ReaderBookQuestionPrompt.validateInput(question: question, language: language)
            if let sourcePlan { plan = try questionPlan(sourcePlan) }
            else { error = sourceError }
        } catch { self.error = ReaderBookModel.message(error) }
        do {
            try ReaderBookQuestionPrompt.validateInput(question: question, language: language)
            if let wholeSourcePlan { bookPlan = try questionPlan(wholeSourcePlan) }
            else { bookPreflightError = wholeSourceError }
        } catch { bookPreflightError = ReaderBookModel.message(error) }
    }
    private func questionPlan(_ structural: ReaderBookPlan) throws -> ReaderBookQuestionPlan {
        guard let document else { throw ReaderError("Choose a book first.") }
        for chunk in structural.chunks {
            _ = try ReaderBookQuestionPrompt(question: question, language: language,
                sources: chunk.sourceIDs.map { .init(text: document.sources[$0 - 1].text, sourceIDs: [$0]) }, notes: []).validatedData()
        }
        return .init(documentID: structural.documentID, unitIDs: structural.unitIDs, question: question,
            language: language, chunks: structural.chunks, estimatedRequests: structural.estimatedRequests)
    }
    func ask() {
        guard !work.isShuttingDown, !hasPendingWork, !isBusy, let document else { return }
        guard let plan else { refreshPlans(); return }
        let id = UUID(); revision = id
        let questioner = questioner, reset = freshSession
        result = nil; progress = nil; error = nil; isBusy = true
        let task = Task { [weak self] in
            do {
                try Task.checkCancellation()
                if reset {
                    await questioner.reset()
                    guard let self, self.revision == id, !Task.isCancelled else { return }
                    self.freshSession = false
                }
                let answer = try await questioner.answer(document: document, unitIDs: plan.unitIDs, question: plan.question, language: plan.language) { [weak self] value in
                    await self?.receive(value, revision: id, plan: plan)
                }
                let valid = try answer.validated(plan: plan)
                guard let self, self.revision == id, !Task.isCancelled else { return }
                self.result = valid
            } catch {
                guard let self, self.revision == id, !Task.isCancelled else { return }
                self.error = ReaderBookModel.message(error)
            }
        }
        active = task
        work.start { [weak self] in
            await task.value
            self?.active = nil; self?.isBusy = false
        }
    }
    private func receive(_ value: ReaderBookQuestionProgress, revision id: UUID, plan: ReaderBookQuestionPlan) {
        guard revision == id, !work.isShuttingDown else { return }
        progress = value
        if let valid = try? value.partial.validated(plan: plan), !valid.chunks.isEmpty || valid.isComplete { result = valid }
    }
    func cancel() {
        revision = UUID(); active?.cancel(); work.cancel()
        // Keep busy/admission until the provider's owned cleanup actually returns.
        if !hasPendingWork { isBusy = false }
    }
    func beginShutdown() { work.beginShutdown(); cancel() }
    func shutdown() async { beginShutdown(); await work.shutdown(); await active?.value }
    func copyText() -> String? {
        guard let result, let document else { return nil }
        let ids = result.chunks.flatMap { $0.chunk.sourceIDs }
        let selected = Set(result.unitIDs)
        let missing = document.units.filter { selected.contains($0.id) && document.unreadableUnitIDs.contains($0.id) }.map(\.locator)
        let unprocessed = document.sources.filter { selected.contains($0.unitID) && !ids.contains($0.id) }.count
        var lines = ["Question: " + result.question,
            "Selection: " + document.units.filter { selected.contains($0.id) }.map(\.locator).joined(separator: "; "),
            "Language: " + result.language,
            result.isComplete ? "Answer · extracted text only" : "Incomplete evidence · no final answer",
            "Coverage: \(ids.count) extracted passages processed; \(unprocessed) unprocessed; \(missing.count) locations missing readable text."]
        if !missing.isEmpty { lines.append("Missing: " + missing.joined(separator: "; ")) }
        let notes = result.answer.map { [$0] } ?? result.chunks.map(\.note)
        for note in notes {
            lines.append(note.status == .supported ? "Supported by extracted text" : "Insufficient evidence in extracted text")
            lines.append(note.answer)
            lines += note.points.map { $0.text + " [" + $0.sourceIDs.map(String.init).joined(separator: ", ") + "]" }
        }
        if result.isComplete && result.chunks.count > 1 { lines.append("Synthesized from question-specific evidence across extracted sections.") }
        let cited = Set(notes.flatMap(\.citedIDs))
        for source in document.sources where cited.contains(source.id) {
            lines.append("[\(source.id)] \(document.units[source.unitID - 1].locator)\n\(source.text)")
        }
        return lines.joined(separator: "\n\n")
    }
}

extension ReaderBookQuestionModel {
    // Synthetic native render states only; never calls a provider or touches disk.
    func setPreviewState(_ state: String) {
        guard state != "import", state != "empty-question", document != nil else { return }
        updateQuestion(state == "chinese" ? "为什么二分查找能够不断缩小范围，同时保留待查找的目标？" : "Why does binary search keep the target in a shrinking range?")
        guard let plan else { return }
        if state == "selection" { return }
        let chinese = state == "chinese"
        let chunks = plan.chunks.prefix(state == "partial" || state == "progress" ? 1 : plan.chunks.count).map { chunk in
            ReaderBookQuestionChunkResult(chunk: chunk, note: .init(status: .supported, answer: "The interval shrinks while retaining the target.", points: [.init(text: "The comparison narrows the sorted interval.", sourceIDs: chunk.sourceIDs)]))
        }
        if state == "error" { error = "Synthetic interruption. Check the connection, then choose Retry question. Your question is retained."; return }
        let answer: ReaderBookAnswer? = ["partial", "progress"].contains(state) ? nil : .init(status: state == "insufficient" ? .insufficient : .supported,
            answer: state == "insufficient" ? "The extracted passages do not establish a running-time guarantee for an unsorted input. The unreadable appendix cannot supply evidence." : chinese ? String(repeating: "每一步比较都根据有序区间的中间值排除一部分候选元素。循环不变量说明：如果目标存在，它仍在保留的区间中；区间缩小并不代表可以忽略边界条件。", count: 8) : "Each comparison narrows the sorted interval. The invariant keeps the target, if present, inside the remaining range.",
            points: state == "insufficient" ? [] : [.init(text: chinese ? "检查原始代码和边界条件，保留原有缩进与出处。" : "The sorted interval becomes smaller at every step.", sourceIDs: chunks.flatMap { $0.chunk.sourceIDs })])
        result = .init(documentID: plan.documentID, unitIDs: plan.unitIDs, question: question, language: language, chunks: chunks, answer: answer)
        if state == "partial" { error = "Synthetic interruption. Choose Retry question to resume completed evidence in this session." }
        if state == "progress" { isBusy = true; progress = .init(completedRequests: 1, estimatedRequests: plan.estimatedRequests, stage: "Checking extracted sections", partial: result!) }
    }
}
