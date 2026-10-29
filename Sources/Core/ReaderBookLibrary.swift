import Foundation
import CryptoKit

struct ReaderBookLibraryItem: Codable, Sendable, Identifiable {
    static let maximumRecordBytes = 16 * 1024 * 1024
    let schemaVersion: Int
    let id: String
    let savedAt: Date
    let document: ReaderBookDocument
    let result: ReaderBookResult

    private struct ContentIdentity: Encodable {
        let document: ReaderBookDocument
        let result: ReaderBookResult
    }

    init(document: ReaderBookDocument, result: ReaderBookResult, savedAt: Date = Date()) throws {
        guard savedAt.timeIntervalSinceReferenceDate.isFinite else { throw Self.invalidRecord }
        let document = try document.validated()
        let result = try result.validated(document: document)
        self.schemaVersion = 1
        self.id = try Self.identity(document: document, result: result)
        self.savedAt = savedAt
        self.document = document
        self.result = result
        guard try JSONEncoder().encode(self).count <= Self.maximumRecordBytes else { throw Self.invalidRecord }
    }

    func validated() throws -> ReaderBookLibraryItem {
        guard schemaVersion == 1, Self.validID(id) else { throw Self.invalidRecord }
        let item = try Self(document: document, result: result, savedAt: savedAt)
        guard item.id == id else { throw Self.invalidRecord }
        return item
    }

    static func validID(_ id: String) -> Bool { ReaderPrivateRecordFiles.validID(id) }

    private static func identity(document: ReaderBookDocument, result: ReaderBookResult) throws -> String {
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(ContentIdentity(document: document, result: result))
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static var invalidRecord: ReaderError {
        ReaderError("This saved book is invalid or exceeds the library's record limits.", code: "book_library_invalid")
    }
}

struct ReaderBookLibraryListing: Sendable {
    let items: [ReaderBookLibraryItem]
    let unreadableCount: Int
}

protocol ReaderBookStoring: Sendable {
    func save(document: ReaderBookDocument, result: ReaderBookResult) async throws -> ReaderBookLibraryItem
    func list(query: String) async throws -> ReaderBookLibraryListing
    func remove(id: String) async throws
}
