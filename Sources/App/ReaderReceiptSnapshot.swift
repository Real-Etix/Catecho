import Foundation

/// An immutable presentation value. Its source, language, actions and full detail
/// always travel with the result, even when an authoritative model starts new work.
struct ReaderReceiptSnapshot: Identifiable, Sendable {
    enum Kind: String, Sendable { case summary, transcript, bookSummary, bookAnswer, translation }
    enum Scope: Sendable {
        case capture(ReaderCapture.Kind)
        case book(unitIDs: [Int], locations: [String])
        case translation(ReaderTranslationSelection.Kind)
    }
    struct SourceReference: Identifiable, Sendable {
        let id: Int
        let location: String?
        let text: String
    }
    struct Completeness: Sendable {
        let isComplete: Bool
        let processedSources: Int
        let totalSources: Int
        let missingLocations: [String]
    }
    enum Detail: Sendable {
        case reading(ReaderDocument, ReaderSummary)
        case book(ReaderBookDocument, ReaderBookResult)
        case question(ReaderBookDocument, ReaderBookQuestionResult)
        case translation(ReaderTranslationDocument, ReaderTranslationResult)
    }
    enum SavePayload: Sendable {
        case reading(ReaderCapture, ReaderSummary, language: String)
        case book(ReaderBookDocument, ReaderBookResult)
    }
    let id: String
    let kind: Kind
    let title: String
    let language: String
    let scope: Scope
    /// A bounded preview only; the renderer also limits it to five lines.
    let preview: String
    let sources: [SourceReference]
    let citedSourceIDs: [Int]
    let completeness: Completeness
    let copyText: String
    let translationText: String?
    let savePayload: SavePayload?
    let detail: Detail

    static func reading(id: String, document: ReaderDocument, summary: ReaderSummary, language: String) throws -> Self {
        try summary.validate(document: document)
        try ReaderBookEncoding.validateLanguage(language)
        let text = summaryText(summary)
        return .init(id: id, kind: document.capture.kind == .transcript ? .transcript : .summary,
            title: document.capture.title, language: language, scope: .capture(document.capture.kind),
            preview: preview(summary.tldr), sources: document.passages.map { .init(id: $0.id, location: nil, text: $0.text) },
            citedSourceIDs: ReaderBookEncoding.citations(summary),
            completeness: .init(isComplete: true, processedSources: document.passages.count, totalSources: document.passages.count, missingLocations: []),
            copyText: text, translationText: nil, savePayload: .reading(document.capture, summary, language: language), detail: .reading(document, summary))
    }
    static func book(id: String, document: ReaderBookDocument, result: ReaderBookResult) throws -> Self {
        let document = try document.validated(), result = try result.validated(document: document)
        let notes = result.overview.map { [$0] } ?? result.chunks.map(\.summary)
        let coverage = coverage(document: document, unitIDs: result.unitIDs, processed: result.chunks.flatMap { $0.chunk.sourceIDs }, complete: result.isComplete)
        var lines = [document.title, result.isComplete ? "Complete summary · extracted text only" : "Partial summary · extracted text only", "Language: " + result.language,
            "Selection: " + locations(document, result.unitIDs).joined(separator: "; "), coverageText(coverage)]
        // Include every completed leaf as well as the overview; Copy never copies a preview.
        if let overview = result.overview { lines += ["Overview", summaryText(overview)] }
        lines += result.chunks.map { summaryText($0.summary) }
        let cited = Array(Set((result.chunks.map(\.summary) + (result.overview.map { [$0] } ?? [])).flatMap { ReaderBookEncoding.citations($0) })).sorted()
        lines += document.sources.filter { cited.contains($0.id) }.map { "[\($0.id)] \(document.units[$0.unitID - 1].locator)\n\($0.text)" }
        return .init(id: id, kind: .bookSummary, title: document.title, language: result.language,
            scope: .book(unitIDs: result.unitIDs, locations: locations(document, result.unitIDs)), preview: preview(notes.map(\.tldr).joined(separator: "\n\n")),
            sources: bookSources(document), citedSourceIDs: cited, completeness: coverage, copyText: lines.joined(separator: "\n\n"), translationText: nil,
            savePayload: .book(document, result), detail: .book(document, result))
    }
    static func question(id: String, document: ReaderBookDocument, result: ReaderBookQuestionResult, copyText: String) throws -> Self {
        let document = try document.validated()
        let plan = try ReaderBookQuestionPlan.make(document: document, unitIDs: result.unitIDs, question: result.question, language: result.language)
        let result = try result.validated(plan: plan)
        guard result.isComplete || !result.chunks.isEmpty else { throw ReaderError("No question evidence is ready.") }
        let notes = result.answer.map { [$0] } ?? result.chunks.map(\.note)
        return .init(id: id, kind: .bookAnswer, title: document.title, language: result.language,
            scope: .book(unitIDs: result.unitIDs, locations: locations(document, result.unitIDs)), preview: preview(notes.map(\.answer).joined(separator: "\n\n")),
            sources: bookSources(document), citedSourceIDs: Array(Set(notes.flatMap(\.citedIDs))).sorted(),
            completeness: coverage(document: document, unitIDs: result.unitIDs, processed: result.chunks.flatMap { $0.chunk.sourceIDs }, complete: result.isComplete),
            copyText: copyText, translationText: nil, savePayload: nil, detail: .question(document, result))
    }
    static func translation(id: String, document: ReaderTranslationDocument, result: ReaderTranslationResult, language: String, copyText: String) throws -> Self {
        let result = try result.validated(document: document)
        guard ["en", "zh-Hans", "zh-Hant"].contains(language) else { throw ReaderError("Unsupported translation language.") }
        let text = result.translations.map(\.text).joined(separator: "\n\n")
        return .init(id: id, kind: .translation, title: document.selection.title, language: language,
            scope: .translation(document.selection.kind), preview: preview(text), sources: document.blocks.map { .init(id: $0.id, location: nil, text: $0.text) },
            citedSourceIDs: document.blocks.map(\.id), completeness: .init(isComplete: true, processedSources: document.blocks.count, totalSources: document.blocks.count, missingLocations: []),
            copyText: copyText, translationText: text, savePayload: nil, detail: .translation(document, result))
    }
    private static func summaryText(_ summary: ReaderSummary) -> String {
        ([summary.tldr] + summary.points.map { $0.text + " [" + $0.sourceIDs.map(String.init).joined(separator: ", ") + "]" }).joined(separator: "\n\n")
    }
    private static func preview(_ text: String) -> String { text.count > 360 ? String(text.prefix(359)) + "…" : text }
    private static func locations(_ document: ReaderBookDocument, _ ids: [Int]) -> [String] {
        let ids = Set(ids); return document.units.filter { ids.contains($0.id) }.map(\.locator)
    }
    private static func bookSources(_ document: ReaderBookDocument) -> [SourceReference] {
        document.sources.map { .init(id: $0.id, location: document.units[$0.unitID - 1].locator, text: $0.text) }
    }
    private static func coverage(document: ReaderBookDocument, unitIDs: [Int], processed: [Int], complete: Bool) -> Completeness {
        let ids = Set(unitIDs), processed = Set(processed)
        return .init(isComplete: complete, processedSources: processed.count,
            totalSources: document.sources.filter { ids.contains($0.unitID) }.count,
            missingLocations: document.units.filter { ids.contains($0.id) && document.unreadableUnitIDs.contains($0.id) }.map(\.locator))
    }
    private static func coverageText(_ value: Completeness) -> String {
        var text = "Coverage: \(value.processedSources) extracted passages processed; \(value.totalSources - value.processedSources) unprocessed; \(value.missingLocations.count) locations missing readable text."
        if !value.missingLocations.isEmpty { text += "\nMissing: " + value.missingLocations.joined(separator: "; ") }
        return text
    }
}
