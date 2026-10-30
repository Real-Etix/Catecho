import Foundation

actor ReaderBookQuestioner {
    private let provider: any ReaderBookQuestionGenerating
    private var compatibility: Data?
    private var cache: [Data: ReaderBookAnswer] = [:]
    private var running = false
    private var generation = UUID()
    // Bump whenever question instructions, schema or encoding semantics change.
    private static let promptVersion = 1

    init(provider: any ReaderBookQuestionGenerating) { self.provider = provider }

    func reset() { generation = UUID(); compatibility = nil; cache.removeAll() }

    func answer(document: ReaderBookDocument, unitIDs: [Int], question: String, language: String,
                onProgress: @escaping @Sendable (ReaderBookQuestionProgress) async -> Void) async throws -> ReaderBookQuestionResult {
        guard !running else { throw ReaderError("A book question is already running.") }
        running = true
        defer { running = false }
        try Task.checkCancellation()
        let plan = try ReaderBookQuestionPlan.make(document: document, unitIDs: unitIDs, question: question, language: language)
        let session = try ReaderBookEncoding.encode(Session(documentID: plan.documentID, unitIDs: unitIDs,
            question: question, language: language, version: Self.promptVersion))
        if compatibility != session { cache.removeAll(); compatibility = session; generation = UUID() }
        let job = generation
        var leaves: [ReaderBookQuestionChunkResult] = []
        var requests = 0
        var completed = 0
        func partial(_ answer: ReaderBookAnswer? = nil) -> ReaderBookQuestionResult {
            ReaderBookQuestionResult(documentID: plan.documentID, unitIDs: plan.unitIDs, question: question,
                language: language, chunks: leaves, answer: answer)
        }
        func checkJob() throws {
            try Task.checkCancellation()
            guard generation == job else { throw CancellationError() }
        }
        func progress(_ stage: String, answer: ReaderBookAnswer? = nil) async throws {
            await onProgress(ReaderBookQuestionProgress(completedRequests: completed,
                estimatedRequests: plan.estimatedRequests, stage: stage, partial: partial(answer)))
            try checkJob()
        }
        func request(_ prompt: ReaderBookQuestionPrompt) async throws -> ReaderBookAnswer {
            try checkJob()
            let key = try prompt.validatedData()
            if let cached = cache[key] { completed += 1; return cached }
            guard requests < 256, completed < plan.estimatedRequests else { throw ReaderError("The book question reached its request limit. Choose a smaller range.") }
            requests += 1
            let answer = try await provider.answer(prompt: prompt)
            try checkJob()
            _ = try answer.validated(sourceIDs: prompt.sourceIDs)
            cache[key] = answer
            completed += 1
            return answer
        }
        do {
            try await progress("Starting")
            for chunk in plan.chunks {
                try checkJob()
                let prompt = ReaderBookQuestionPrompt(question: question, language: language,
                    sources: chunk.sourceIDs.map { ReaderBookPromptItem(text: document.sources[$0 - 1].text, sourceIDs: [$0]) }, notes: [])
                let note = try await request(prompt)
                leaves.append(ReaderBookQuestionChunkResult(chunk: chunk, note: note))
                try await progress("Checking extracted sections")
            }
            var notes = leaves.map(\.note)
            while notes.count > 1 {
                var next: [ReaderBookAnswer] = []
                var index = 0
                while index < notes.count {
                    try checkJob()
                    // Carry a singleton without a provider call. Every other group
                    // reduces 2...4 children; the binary bound is at most 2n - 1.
                    // Notes stay encoded as objects (<=8,000 bytes each), not
                    // escaped JSON strings. Even a maximally escaped 2,000-byte
                    // query adds <=12,000 bytes, so two notes always fit at 80k.
                    if index == notes.count - 1 { next.append(notes[index]); index += 1; continue }
                    var group = Array(notes[index..<min(index + 2, notes.count)])
                    _ = try ReaderBookQuestionPrompt(question: question, language: language, sources: [], notes: group).validatedData()
                    while group.count < 4 && index + group.count < notes.count {
                        let candidate = group + [notes[index + group.count]]
                        guard (try? ReaderBookQuestionPrompt(question: question, language: language, sources: [], notes: candidate).validatedData()) != nil else { break }
                        group = candidate
                    }
                    index += group.count
                    next.append(try await request(ReaderBookQuestionPrompt(question: question, language: language, sources: [], notes: group)))
                    try await progress("Synthesizing cited evidence")
                }
                notes = next
            }
            try checkJob()
            let result = try partial(notes[0]).validated(plan: plan)
            try await progress("Complete", answer: notes[0])
            try checkJob()
            return result
        } catch {
            // Keep admission while delivering useful completed leaves. Never label
            // partial coverage as an overall answer, including failed reductions.
            let invalidated = generation != job || Task.isCancelled
            await onProgress(ReaderBookQuestionProgress(completedRequests: completed,
                estimatedRequests: plan.estimatedRequests, stage: invalidated || error is CancellationError ? "Cancelled" : "Failed", partial: partial()))
            try checkJob()
            throw error
        }
    }

    private struct Session: Encodable {
        let documentID: String
        let unitIDs: [Int]
        let question: String
        let language: String
        let version: Int
    }
}
