import Foundation

struct ReaderBookChunk: Codable, Sendable, Identifiable {
    let id: String
    let sourceIDs: [Int]
}

struct ReaderBookPlan: Sendable {
    let documentID: String
    let unitIDs: [Int]
    let chunks: [ReaderBookChunk]
    let estimatedRequests: Int

    static func make(document: ReaderBookDocument, unitIDs: [Int]) throws -> ReaderBookPlan {
        let valid = try document.validated()
        return try make(validDocument: valid, documentID: valid.id, unitIDs: unitIDs)
    }

    // Internal callers retain a validated identity across progress updates and cache lookups.
    static func make(validDocument document: ReaderBookDocument, documentID: String, unitIDs: [Int]) throws -> ReaderBookPlan {
        guard !unitIDs.isEmpty, unitIDs.count <= document.units.count,
              unitIDs.allSatisfy({ (1...document.units.count).contains($0) }),
              zip(unitIDs, unitIDs.dropFirst()).allSatisfy({ $0 < $1 }) else { throw ReaderError("Choose an ordered, nonempty book selection.") }
        let selected = Set(unitIDs)
        let sources = document.sources.filter { selected.contains($0.unitID) }
        guard sources.contains(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { throw ReaderError("The selected book locations have no readable text.") }
        var chunks: [ReaderBookChunk] = []
        var current: [Int] = [], size = 2, sectionID: Int?, part = 0
        func appendChunk() {
            guard !current.isEmpty else { return }
            part += 1
            chunks.append(ReaderBookChunk(id: "\(documentID):section-\(sectionID!)-part-\(part):\(current.first!)-\(current.last!)", sourceIDs: current))
            current = []; size = 2
        }
        for source in sources {
            let section = document.units[source.unitID - 1].sectionID
            if section != sectionID { appendChunk(); sectionID = section; part = 0 }
            let item = ReaderBookPromptItem(text: source.text, sourceIDs: [source.id])
            let itemBytes = try ReaderBookEncoding.encode(item).count
            guard itemBytes + 2 <= ReaderCapture.maximumTextBytes else { throw ReaderError("A book source exceeds the request limit.") }
            if !current.isEmpty && size + 1 + itemBytes > 48_000 { appendChunk() }
            size += (current.isEmpty ? 0 : 1) + itemBytes
            current.append(source.id)
        }
        appendChunk()
        // Notes are <=8k encoded bytes, but wrapping their JSON as text and carrying
        // citations can expand it. Byte-aware groups have 2...4 children; a binary
        // tree is the safe upper bound, including unusually escape-heavy notes.
        let estimate = chunks.count * 2 - 1
        guard estimate <= 256 else { throw ReaderError("This selection needs more than 256 summary requests. Choose a smaller range.") }
        return ReaderBookPlan(documentID: documentID, unitIDs: unitIDs, chunks: chunks, estimatedRequests: estimate)
    }
}

struct ReaderBookChunkResult: Codable, Sendable {
    let chunk: ReaderBookChunk
    let summary: ReaderSummary
}
struct ReaderBookResult: Codable, Sendable {
    let schemaVersion: Int
    let documentID: String
    let unitIDs: [Int]
    let language: String
    let chunks: [ReaderBookChunkResult]
    let overview: ReaderSummary?
    var isComplete: Bool { overview != nil }

    func validated(document: ReaderBookDocument) throws -> ReaderBookResult {
        let plan = try ReaderBookPlan.make(document: document, unitIDs: unitIDs)
        return try validated(plan: plan)
    }

    func validated(plan: ReaderBookPlan) throws -> ReaderBookResult {
        try ReaderBookEncoding.validateLanguage(language)
        guard schemaVersion == 1, documentID == plan.documentID, unitIDs == plan.unitIDs,
              !chunks.isEmpty, chunks.count <= plan.chunks.count else { throw ReaderError("The book result has invalid identity or coverage.") }
        let positions = Dictionary(uniqueKeysWithValues: plan.chunks.enumerated().map { ($0.element.id, $0.offset) })
        var previous = -1
        for result in chunks {
            guard let position = positions[result.chunk.id], position > previous,
                  result.chunk.sourceIDs == plan.chunks[position].sourceIDs else { throw ReaderError("The book result has overlapping or invalid chunks.") }
            try ReaderBookEncoding.validateNote(result.summary, sourceIDs: result.chunk.sourceIDs)
            previous = position
        }
        if let overview {
            guard chunks.count == plan.chunks.count else { throw ReaderError("An overview requires every selected readable source chunk.") }
            try ReaderBookEncoding.validateNote(overview, sourceIDs: chunks.flatMap { ReaderBookEncoding.citations($0.summary) })
        }
        return self
    }
}

struct ReaderBookPromptItem: Codable, Sendable {
    let text: String
    let sourceIDs: [Int]
}
struct ReaderBookPrompt: Sendable {
    let isReduction: Bool
    let items: [ReaderBookPromptItem]

    func encodedItems() throws -> Data { try ReaderBookEncoding.encode(items) }
    func validatedData() throws -> Data {
        // A nonblank extracted block may split into whitespace-only code pieces.
        // Leaves preserve those pieces; reduction notes must still be nonblank.
        guard !items.isEmpty, items.count <= (isReduction ? 4 : 32768),
              items.allSatisfy({ !$0.text.isEmpty && (!isReduction || !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) && $0.text.utf8.count <= 8000 && !$0.text.contains("\0") && !$0.sourceIDs.isEmpty && $0.sourceIDs.count <= 32768 && $0.sourceIDs.allSatisfy({ $0 > 0 }) && zip($0.sourceIDs, $0.sourceIDs.dropFirst()).allSatisfy({ $0 < $1 }) }) else { throw ReaderError("The book summary request is invalid or oversized.") }
        if !isReduction {
            let ids = items.flatMap(\.sourceIDs)
            guard items.allSatisfy({ $0.sourceIDs.count == 1 }), zip(ids, ids.dropFirst()).allSatisfy({ $0 < $1 }) else { throw ReaderError("Book source IDs must retain original order.") }
        }
        let data = try encodedItems()
        guard data.count <= ReaderCapture.maximumTextBytes else { throw ReaderError("The book request exceeds 80,000 UTF-8 bytes.") }
        return data
    }
}
protocol ReaderBookGenerating: Sendable {
    func summarize(prompt: ReaderBookPrompt, language: String) async throws -> ReaderSummary
}
struct ReaderBookProgress: Sendable {
    let completedRequests: Int
    let estimatedRequests: Int
    let stage: String
    let partial: ReaderBookResult
}

enum ReaderBookEncoding {
    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }
    static func validateLanguage(_ language: String) throws {
        guard ["source", "en", "zh-Hans", "zh-Hant"].contains(language) else { throw ReaderError("Unsupported summary language.") }
    }
    static func citations(_ note: ReaderSummary) -> [Int] { Array(Set(note.points.flatMap(\.sourceIDs))).sorted() }
    static func validateNote(_ note: ReaderSummary, sourceIDs: [Int]) throws {
        let allowed = Set(sourceIDs)
        guard !note.tldr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, note.tldr.utf8.count <= 8000, !note.tldr.contains("\0"),
              !note.points.isEmpty, note.points.count <= 20,
              note.points.allSatisfy({ !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.text.utf8.count <= 8000 && !$0.text.contains("\0") && !$0.sourceIDs.isEmpty && $0.sourceIDs.count <= 32768 && Set($0.sourceIDs).count == $0.sourceIDs.count && $0.sourceIDs.allSatisfy(allowed.contains) }),
              try encode(note).count <= 8000 else { throw ReaderError("A book note is malformed, exceeds 8,000 encoded bytes, or cites unrelated sources.") }
    }
}
