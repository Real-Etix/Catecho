import Foundation

struct ReaderTranslationSelection: Codable, Sendable {
    enum Kind: String, Codable, Sendable { case selection, clipboard }
    static let maximumTextBytes = 12_000
    let kind: Kind
    let title: String
    let text: String
    let sourceURL: String?

    func validated() throws -> Self {
        // Check the supplied bytes before normalizing line endings; never truncate.
        guard text.utf8.count <= Self.maximumTextBytes else {
            throw ReaderError("The selection exceeds 12,000 UTF-8 bytes. Select a smaller passage.")
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !text.utf8.contains(0), title.utf8.count <= 512, !title.utf8.contains(0) else {
            throw ReaderError("Select nonblank text without NUL characters, with a title of at most 512 UTF-8 bytes.")
        }
        if let sourceURL {
            guard sourceURL.utf8.count <= 4_096,
                  sourceURL.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
                  let components = URLComponents(string: sourceURL),
                  let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
                  let host = components.host, !host.isEmpty,
                  components.user == nil, components.password == nil, components.url != nil else {
                throw ReaderError("The translation source URL must be credential-free HTTP(S) and at most 4,096 UTF-8 bytes.")
            }
        }
        return Self(kind: kind, title: title,
                    text: text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"),
                    sourceURL: sourceURL)
    }
}

struct ReaderTranslationBlock: Codable, Sendable {
    let id: Int
    let text: String
}

struct ReaderTranslationDocument: Sendable {
    let selection: ReaderTranslationSelection
    let blocks: [ReaderTranslationBlock]

    init(selection: ReaderTranslationSelection) throws {
        self.selection = try selection.validated()
        let lines = self.selection.text.components(separatedBy: "\n")
        var blocks: [ReaderTranslationBlock] = []
        var paragraph = ""
        var hasContent = false
        var followsSeparator = false
        for (index, line) in lines.enumerated() {
            let blank = line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if !blank && hasContent && followsSeparator {
                blocks.append(ReaderTranslationBlock(id: blocks.count + 1, text: paragraph))
                paragraph = ""
                hasContent = false
            }
            paragraph += line
            if index < lines.count - 1 { paragraph += "\n" }
            if !blank { hasContent = true }
            followsSeparator = blank
        }
        if hasContent { blocks.append(ReaderTranslationBlock(id: blocks.count + 1, text: paragraph)) }
        self.blocks = blocks
    }
}

struct ReaderTranslationPassage: Codable, Sendable {
    let sourceID: Int
    let text: String
}

struct ReaderTranslationExplanation: Codable, Sendable {
    let quote: String
    let explanation: String
    let sourceIDs: [Int]
}

struct ReaderTranslationResult: Codable, Sendable {
    static let maximumEncodedBytes = 128 * 1024
    let translations: [ReaderTranslationPassage]
    let meaning: String
    let terms: [ReaderTranslationExplanation]
    let structures: [ReaderTranslationExplanation]
    let ambiguity: String
    let examples: [String]

    func validated(document: ReaderTranslationDocument) throws -> Self {
        func nonblank(_ text: String) -> Bool {
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !text.utf8.contains(0)
        }
        let allowed = Set(document.blocks.map(\.id))
        func validExplanation(_ entry: ReaderTranslationExplanation) -> Bool {
            guard nonblank(entry.quote), nonblank(entry.explanation), !entry.sourceIDs.isEmpty,
                  Set(entry.sourceIDs).count == entry.sourceIDs.count,
                  entry.sourceIDs.allSatisfy({ allowed.contains($0) }) else { return false }
            // A quote can cross adjacent cited blocks, but cannot splice uncited text away.
            let cited = Set(entry.sourceIDs)
            var contiguousText = ""
            for block in document.blocks {
                if cited.contains(block.id) {
                    contiguousText += block.text
                    if contiguousText.range(of: entry.quote, options: .literal) != nil { return true }
                } else { contiguousText = "" }
            }
            return false
        }
        guard translations.map(\.sourceID) == document.blocks.map(\.id),
              translations.allSatisfy({ nonblank($0.text) }), nonblank(meaning),
              terms.count <= 10, structures.count <= 10, examples.count <= 10,
              terms.allSatisfy(validExplanation), structures.allSatisfy(validExplanation),
              examples.allSatisfy(nonblank), !ambiguity.utf8.contains(0),
              try JSONEncoder().encode(self).count <= Self.maximumEncodedBytes else {
            throw ReaderError("The translation is malformed, exceeds 128 KiB, or does not cover and cite the original selected blocks in order.")
        }
        return self
    }
}

protocol ReaderTranslating: Sendable {
    func translate(document: ReaderTranslationDocument, language: String) async throws -> ReaderTranslationResult
}

struct ReaderTranslationRequest: Codable, Sendable {
    static let maximumEncodedBytes = 128 * 1024
    let type: String
    let schemaVersion: Int
    let selection: ReaderTranslationSelection

    static func decode(data: Data) throws -> Self {
        guard data.count <= maximumEncodedBytes else { throw ReaderError("The translation request is oversized. Select a smaller passage.") }
        let request: Self
        do { request = try JSONDecoder().decode(Self.self, from: data) }
        catch { throw ReaderError("The translation request is malformed or unsupported.") }
        return try request.validated()
    }

    func validated() throws -> Self {
        guard type == "translation-request", schemaVersion == 1 else {
            throw ReaderError("Unsupported translation request type or schema version.")
        }
        return Self(type: type, schemaVersion: schemaVersion, selection: try selection.validated())
    }
}
