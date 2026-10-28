import Foundation
import CryptoKit

struct ReaderLibraryItem: Codable, Sendable, Identifiable {
    static let maximumRecordBytes = 1024 * 1024
    let schemaVersion: Int
    let id: String
    let savedAt: Date
    let language: String
    let capture: ReaderCapture
    let summary: ReaderSummary

    private struct ContentIdentity: Encodable {
        let capture: ReaderCapture
        let summary: ReaderSummary
        let language: String
    }

    init(capture: ReaderCapture, summary: ReaderSummary, language: String, savedAt: Date = Date()) throws {
        let normalized = try Self.validate(capture: capture, summary: summary, language: language, savedAt: savedAt)
        self.schemaVersion = 1
        self.id = try Self.identity(capture: normalized, summary: summary, language: language)
        self.savedAt = savedAt
        self.language = language
        self.capture = normalized
        self.summary = summary
        try checkEncodedSize()
    }

    func validated() throws -> ReaderLibraryItem {
        guard schemaVersion == 1, Self.validID(id) else { throw Self.invalidRecord }
        let normalized = try Self.validate(capture: capture, summary: summary, language: language, savedAt: savedAt)
        guard try Self.identity(capture: normalized, summary: summary, language: language) == id else {
            throw Self.invalidRecord
        }
        let result = try Self(capture: normalized, summary: summary, language: language, savedAt: savedAt)
        return result
    }

    static func validID(_ id: String) -> Bool {
        id.utf8.count == 64 && id.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    private static func validate(capture: ReaderCapture, summary: ReaderSummary, language: String, savedAt: Date) throws -> ReaderCapture {
        guard ["source", "en", "zh-Hans", "zh-Hant"].contains(language),
              savedAt.timeIntervalSinceReferenceDate.isFinite,
              capture.title.utf8.count <= 4096, (capture.sourceURL?.utf8.count ?? 0) <= 8192 else {
            throw invalidRecord
        }
        let normalized = try capture.validated()
        try summary.validate(document: ReaderDocument(capture: normalized))
        return normalized
    }

    private static func identity(capture: ReaderCapture, summary: ReaderSummary, language: String) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(ContentIdentity(capture: capture, summary: summary, language: language))
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func checkEncodedSize() throws {
        guard try JSONEncoder().encode(self).count <= Self.maximumRecordBytes else { throw Self.invalidRecord }
    }

    private static var invalidRecord: ReaderError {
        ReaderError("This saved reading is invalid or exceeds the library's record limits.", code: "library_invalid")
    }
}

struct ReaderLibraryListing: Sendable {
    let items: [ReaderLibraryItem]
    let unreadableCount: Int
}

protocol ReaderLibraryStoring: Sendable {
    func save(capture: ReaderCapture, summary: ReaderSummary, language: String) async throws -> ReaderLibraryItem
    func list(query: String) async throws -> ReaderLibraryListing
    func remove(id: String) async throws
}
