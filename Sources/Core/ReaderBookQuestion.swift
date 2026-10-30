import Foundation

struct ReaderBookAnswer: Codable, Sendable {
    enum Status: String, Codable, Sendable { case supported, insufficient }
    let status: Status
    let answer: String
    let points: [ReaderPoint]
    var citedIDs: [Int] { Array(Set(points.flatMap(\.sourceIDs))).sorted() }

    func validated(sourceIDs: [Int]) throws -> ReaderBookAnswer {
        let allowed = Set(sourceIDs)
        guard !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              answer.utf8.count <= 8000, !answer.contains("\0"),
              points.count <= 20, status == .insufficient || !points.isEmpty,
              points.allSatisfy({
                  !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                  $0.text.utf8.count <= 8000 && !$0.text.contains("\0") &&
                  !$0.sourceIDs.isEmpty && $0.sourceIDs.count <= 32768 &&
                  Set($0.sourceIDs).count == $0.sourceIDs.count &&
                  $0.sourceIDs.allSatisfy({ $0 > 0 && allowed.contains($0) })
              }), try ReaderBookEncoding.encode(self).count <= 8000 else {
            throw ReaderError("The book answer is malformed, exceeds 8,000 encoded bytes, or cites unrelated sources.")
        }
        return self
    }
}

struct ReaderBookQuestionPlan: Sendable {
    let documentID: String
    let unitIDs: [Int]
    let question: String
    let language: String
    let chunks: [ReaderBookChunk]
    let estimatedRequests: Int

    static func make(document: ReaderBookDocument, unitIDs: [Int], question: String,
                     language: String) throws -> ReaderBookQuestionPlan {
        try ReaderBookQuestionPrompt.validateInput(question: question, language: language)
        let plan = try ReaderBookPlan.make(document: document, unitIDs: unitIDs)
        // Validate every full encoded leaf before any provider request can start.
        for chunk in plan.chunks {
            _ = try ReaderBookQuestionPrompt(question: question, language: language,
                sources: chunk.sourceIDs.map { ReaderBookPromptItem(text: document.sources[$0 - 1].text, sourceIDs: [$0]) }, notes: []).validatedData()
        }
        return ReaderBookQuestionPlan(documentID: plan.documentID, unitIDs: plan.unitIDs,
            question: question, language: language, chunks: plan.chunks, estimatedRequests: plan.estimatedRequests)
    }
}

struct ReaderBookQuestionPrompt: Sendable {
    let question: String
    let language: String
    let sources: [ReaderBookPromptItem]
    let notes: [ReaderBookAnswer]
    var isReduction: Bool { !notes.isEmpty }
    var sourceIDs: [Int] {
        isReduction ? Array(Set(notes.flatMap(\.citedIDs))).sorted() : sources.flatMap(\.sourceIDs)
    }

    static func validateInput(question: String, language: String) throws {
        guard !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              question.utf8.count <= 2000, !question.contains("\0") else {
            throw ReaderError("Enter a nonblank question of at most 2,000 UTF-8 bytes, without NUL characters.")
        }
        try ReaderBookEncoding.validateLanguage(language)
    }

    func validatedData() throws -> Data {
        try Self.validateInput(question: question, language: language)
        if isReduction {
            guard sources.isEmpty, (2...4).contains(notes.count) else { throw ReaderError("A book question reduction requires 2–4 notes and no raw sources.") }
            for note in notes { _ = try note.validated(sourceIDs: sourceIDs) }
        } else {
            // Preserve legitimate whitespace-only pieces produced by book splitting.
            guard !sources.isEmpty, sources.count <= 32768,
                  sources.allSatisfy({ !$0.text.isEmpty && $0.text.utf8.count <= 8000 && !$0.text.contains("\0") && $0.sourceIDs.count == 1 && $0.sourceIDs[0] > 0 }),
                  zip(sourceIDs, sourceIDs.dropFirst()).allSatisfy({ $0 < $1 }) else {
                throw ReaderError("The book question sources are invalid or oversized; retain their original order.")
            }
        }
        let data = try ReaderBookEncoding.encode(Payload(question: question, language: language, sources: sources, notes: notes))
        guard data.count <= ReaderCapture.maximumTextBytes else { throw ReaderError("The book question request exceeds 80,000 UTF-8 bytes. Choose a smaller range.") }
        return data
    }

    private struct Payload: Encodable {
        let question: String
        let language: String
        let sources: [ReaderBookPromptItem]
        let notes: [ReaderBookAnswer]
    }
}

protocol ReaderBookQuestionGenerating: Sendable {
    func answer(prompt: ReaderBookQuestionPrompt) async throws -> ReaderBookAnswer
}

struct ReaderBookQuestionChunkResult: Sendable {
    let chunk: ReaderBookChunk
    let note: ReaderBookAnswer
}

struct ReaderBookQuestionResult: Sendable {
    let documentID: String
    let unitIDs: [Int]
    let question: String
    let language: String
    let chunks: [ReaderBookQuestionChunkResult]
    let answer: ReaderBookAnswer?
    var isComplete: Bool { answer != nil }

    func validated(plan: ReaderBookQuestionPlan) throws -> ReaderBookQuestionResult {
        try ReaderBookQuestionPrompt.validateInput(question: question, language: language)
        guard documentID == plan.documentID, unitIDs == plan.unitIDs,
              question == plan.question, language == plan.language,
              chunks.count <= plan.chunks.count else { throw ReaderError("The book question result has invalid identity or coverage.") }
        let positions = Dictionary(uniqueKeysWithValues: plan.chunks.enumerated().map { ($0.element.id, $0.offset) })
        var previous = -1
        for result in chunks {
            guard let position = positions[result.chunk.id], position > previous,
                  result.chunk.sourceIDs == plan.chunks[position].sourceIDs else { throw ReaderError("The book question result has overlapping or invalid chunks.") }
            _ = try result.note.validated(sourceIDs: result.chunk.sourceIDs)
            previous = position
        }
        if let answer {
            guard chunks.count == plan.chunks.count else { throw ReaderError("An answer requires every selected readable source chunk.") }
            _ = try answer.validated(sourceIDs: chunks.flatMap { $0.note.citedIDs })
        }
        return self
    }
}

struct ReaderBookQuestionProgress: Sendable {
    let completedRequests: Int
    let estimatedRequests: Int
    let stage: String
    let partial: ReaderBookQuestionResult
}
