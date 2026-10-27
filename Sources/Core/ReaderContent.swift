import Foundation

struct ReaderError: LocalizedError, Sendable {
    let message: String
    let code: String?
    var errorDescription: String? { message }
    init(_ message: String, code: String? = nil) { self.message = message; self.code = code }
}

struct ReaderCapture: Codable, Sendable {
    enum Kind: String, Codable, Sendable { case selection, page, screen, clipboard, transcript }
    static let maximumTextBytes = 80_000
    static let maximumTransportBytes = 256 * 1024
    let schemaVersion: Int
    let kind: Kind
    let title: String
    let text: String
    let sourceURL: String?

    static func decode(data: Data) throws -> ReaderCapture {
        guard data.count <= maximumTransportBytes else { throw ReaderError("Capture exceeds 256 KiB. Select a smaller excerpt.") }
        return try JSONDecoder().decode(Self.self, from: data).validated()
    }

    func validated() throws -> Self {
        guard schemaVersion == 1 else { throw ReaderError("Unsupported capture schema version.") }
        guard text.utf8.count <= Self.maximumTextBytes else { throw ReaderError("Text exceeds 80,000 UTF-8 bytes. Select a smaller excerpt.") }
        let normalized = Self.normalize(text)
        guard !normalized.isEmpty else { throw ReaderError("No readable text was captured.") }
        if let sourceURL {
            guard let components = URLComponents(string: sourceURL),
                  ["http", "https"].contains(components.scheme?.lowercased() ?? ""),
                  let host = components.host, !host.isEmpty,
                  !sourceURL.contains(where: { $0.isWhitespace }), components.url != nil else {
                throw ReaderError("Source URL must be an HTTP or HTTPS URL.")
            }
        }
        return Self(schemaVersion: schemaVersion, kind: kind, title: title.trimmingCharacters(in: .whitespacesAndNewlines), text: normalized, sourceURL: sourceURL)
    }

    static func normalize(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n").map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct ReaderPassage: Identifiable, Sendable { let id: Int; let text: String }
struct ReaderDocument: Sendable {
    let capture: ReaderCapture
    let passages: [ReaderPassage]
    init(capture: ReaderCapture) throws {
        self.capture = try capture.validated()
        // Paragraph boundaries are retained; wrapping within a paragraph becomes a space.
        let paragraphs = self.capture.text.components(separatedBy: "\n\n").map {
            $0.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }.filter { !$0.isEmpty }
        self.passages = paragraphs.enumerated().map { ReaderPassage(id: $0.offset + 1, text: $0.element) }
    }
}
struct ReaderPoint: Codable, Sendable { let text: String; let sourceIDs: [Int] }
struct ReaderSummary: Codable, Sendable {
    let tldr: String
    let points: [ReaderPoint]
    func validate(document: ReaderDocument) throws {
        let ids = Set(document.passages.map(\.id))
        guard !tldr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              tldr.utf8.count <= 16_000, !points.isEmpty, points.count <= 20,
              points.allSatisfy({ !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.text.utf8.count <= 16_000 && !$0.sourceIDs.isEmpty && $0.sourceIDs.allSatisfy(ids.contains) }) else {
            throw ReaderError("Summary is empty, oversized, or references missing source passages. Retry the summary.")
        }
    }
}
protocol ReaderSummarizing: Sendable {
    func summarize(document: ReaderDocument, language: String) async throws -> ReaderSummary
}
