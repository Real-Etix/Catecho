import Foundation

actor ReaderBookSummarizer {
    private let provider: any ReaderBookGenerating
    private var compatibility: String?
    private var cache: [Data: ReaderSummary] = [:]
    private var running = false
    init(provider: any ReaderBookGenerating) { self.provider = provider }

    // A running job owns admission through all provider and progress callbacks.
    // Reset invalidates its generation; it cannot populate the next session's cache.
    private var generation = UUID()
    func reset() { generation = UUID(); compatibility = nil; cache.removeAll() }

    func summarize(document: ReaderBookDocument, unitIDs: [Int], language: String,
                   onProgress: @escaping @Sendable (ReaderBookProgress) async -> Void) async throws -> ReaderBookResult {
        guard !running else { throw ReaderError("A book summary is already running.") }
        running = true
        defer { running = false }
        try Task.checkCancellation()
        try ReaderBookEncoding.validateLanguage(language)
        let plan = try ReaderBookPlan.make(document: document, unitIDs: unitIDs)
        let session = "\(plan.documentID):\(unitIDs):\(language)"
        if compatibility != session { cache.removeAll(); compatibility = session; generation = UUID() }
        let job = generation
        var leaves: [ReaderBookChunkResult] = []
        var requests = 0
        var completed = 0
        func partial(_ overview: ReaderSummary? = nil) -> ReaderBookResult {
            ReaderBookResult(schemaVersion: 1, documentID: plan.documentID, unitIDs: plan.unitIDs, language: language, chunks: leaves, overview: overview)
        }
        func checkJob() throws {
            try Task.checkCancellation()
            guard generation == job else { throw CancellationError() }
        }
        func progress(_ stage: String, overview: ReaderSummary? = nil) async {
            await onProgress(ReaderBookProgress(completedRequests: completed, estimatedRequests: plan.estimatedRequests, stage: stage, partial: partial(overview)))
        }
        func request(_ prompt: ReaderBookPrompt) async throws -> ReaderSummary {
            try checkJob()
            let data = try prompt.validatedData()
            var key = Data([prompt.isReduction ? 1 : 0]); key.append(data)
            if let cached = cache[key] { completed += 1; return cached }
            guard requests < 256 else { throw ReaderError("The book summary reached its request limit.") }
            requests += 1
            let summary = try await provider.summarize(prompt: prompt, language: language)
            try checkJob()
            try ReaderBookEncoding.validateNote(summary, sourceIDs: prompt.items.flatMap(\.sourceIDs))
            cache[key] = summary
            completed += 1
            return summary
        }
        do {
            await progress("Starting")
            for chunk in plan.chunks {
                try checkJob()
                let prompt = ReaderBookPrompt(isReduction: false, items: chunk.sourceIDs.map { ReaderBookPromptItem(text: document.sources[$0 - 1].text, sourceIDs: [$0]) })
                let summary = try await request(prompt)
                leaves.append(ReaderBookChunkResult(chunk: chunk, summary: summary))
                await progress("Summarizing extracted sections")
            }
            var notes = leaves.map(\.summary)
            while notes.count > 1 {
                var next: [ReaderSummary] = []
                var index = 0
                while index < notes.count {
                    try checkJob()
                    var items: [ReaderBookPromptItem] = []
                    while index < notes.count && items.count < 4 {
                        let note = notes[index]
                        let item = ReaderBookPromptItem(text: String(decoding: try ReaderBookEncoding.encode(note), as: UTF8.self), sourceIDs: ReaderBookEncoding.citations(note))
                        let candidate = ReaderBookPrompt(isReduction: true, items: items + [item])
                        let candidateBytes = try candidate.encodedItems().count
                        if items.count >= 2 && candidateBytes > 48_000 { break }
                        _ = try candidate.validatedData()
                        items.append(item); index += 1
                    }
                    if items.count == 1 { next.append(notes[index - 1]) }
                    else {
                        next.append(try await request(ReaderBookPrompt(isReduction: true, items: items)))
                        await progress("Synthesizing section summaries")
                    }
                }
                notes = next
            }
            try checkJob()
            let result = try partial(notes[0]).validated(plan: plan)
            await progress("Complete", overview: notes[0])
            try checkJob()
            return result
        } catch {
            // Even cancelled work publishes its useful partial before cleanup returns.
            // Admission remains held, so a later job cannot receive this callback.
            await progress(error is CancellationError ? "Cancelled" : "Failed")
            throw error
        }
    }
}
