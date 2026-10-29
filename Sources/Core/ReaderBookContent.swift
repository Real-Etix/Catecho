import Foundation
import CryptoKit

enum ReaderBookFormat: String, Codable, Sendable { case pdf, epub }
struct ReaderBookSection: Codable, Sendable, Identifiable {
    let id: Int
    let title: String
}
struct ReaderBookUnit: Codable, Sendable, Identifiable {
    let id: Int
    let sectionID: Int
    let locator: String
    let pageNumber: Int?
}
struct ReaderBookSource: Codable, Sendable, Identifiable {
    let id: Int
    let unitID: Int
    let text: String
}

/// Error codes cross the helper boundary; messages never include book text or local paths.
enum ReaderBookError: String, Error, Codable, Sendable, LocalizedError {
    case invalidDocument, unsupportedFile, tooLarge, malformedArchive, unsafeArchive
    case malformedEPUB, unsupportedMarkup, encrypted, invalidPDF, helperFailed, timeout
    var errorDescription: String? {
        switch self {
        case .invalidDocument: return "The book source map is invalid. Import the book again."
        case .unsupportedFile: return "Choose a regular local PDF or EPUB file."
        case .tooLarge: return "The book exceeds a reading limit. Choose a smaller book or split it first."
        case .malformedArchive, .unsafeArchive: return "This EPUB archive is damaged or contains unsafe entries."
        case .malformedEPUB: return "The EPUB package or reading order is incomplete or invalid."
        case .unsupportedMarkup: return "This EPUB uses document markup the reader cannot extract completely."
        case .encrypted: return "This book is encrypted or password protected. Choose an unencrypted copy you can access."
        case .invalidPDF: return "This PDF has no valid pages or could not be opened."
        case .helperFailed: return "Local book extraction failed. Try importing the file again."
        case .timeout: return "Book extraction timed out. Try a smaller book."
        }
    }
}

struct ReaderBookDocument: Codable, Sendable {
    let schemaVersion: Int
    let format: ReaderBookFormat
    let title: String
    let sections: [ReaderBookSection]
    let units: [ReaderBookUnit]
    let sources: [ReaderBookSource]
    static let maximumEncodedBytes = 16 * 1024 * 1024
    static let maximumTextBytes = 8 * 1024 * 1024
    static let maximumSourceBytes = 8000

    func validated() throws -> ReaderBookDocument {
        func metadata(_ value: String, _ limit: Int) -> Bool {
            !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && value.utf8.count <= limit && !value.contains("\0")
        }
        guard schemaVersion == 1, metadata(title, 4096), !sections.isEmpty, !units.isEmpty,
              units.count <= (format == .pdf ? 2000 : 5000), sections.count <= units.count,
              sources.count <= 32768,
              sections.enumerated().allSatisfy({ $0.element.id == $0.offset + 1 && metadata($0.element.title, 1024) }),
              units.enumerated().allSatisfy({ $0.element.id == $0.offset + 1 && (1...sections.count).contains($0.element.sectionID) && metadata($0.element.locator, 1024) }),
              sources.enumerated().allSatisfy({ $0.element.id == $0.offset + 1 && (1...units.count).contains($0.element.unitID) && !$0.element.text.isEmpty && $0.element.text.utf8.count <= Self.maximumSourceBytes && !$0.element.text.contains("\r") }),
              Set(units.map(\.sectionID)).count == sections.count,
              zip(units, units.dropFirst()).allSatisfy({ $0.sectionID <= $1.sectionID }),
              zip(sources, sources.dropFirst()).allSatisfy({ $0.unitID <= $1.unitID }),
              units.allSatisfy({ format == .pdf ? $0.pageNumber == $0.id : $0.pageNumber == nil }),
              sources.reduce(0, { $0 + $1.text.utf8.count }) <= Self.maximumTextBytes else { throw ReaderBookError.invalidDocument }
        guard try Self.encoder().encode(self).count <= Self.maximumEncodedBytes else { throw ReaderBookError.tooLarge }
        return self
    }
    var id: String {
        guard let valid = try? validated(), let data = try? Self.encoder().encode(valid) else { return "" }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    var unreadableUnitIDs: [Int] {
        let readable = Set(sources.map(\.unitID))
        return units.map(\.id).filter { !readable.contains($0) }
    }
    private static func encoder() -> JSONEncoder { let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]; return encoder }
}

protocol ReaderBookExtracting: Sendable {
    func extract(url: URL) async throws -> ReaderBookDocument
}

/// Accumulates bounded blocks without applying the short-excerpt whitespace normalizer.
struct ReaderBookBuilder {
    var sections: [ReaderBookSection] = []
    var units: [ReaderBookUnit] = []
    var sources: [ReaderBookSource] = []
    var textBytes = 0
    let maximumTextBytes: Int
    mutating func append(_ raw: String, unitID: Int) throws {
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard text.utf8.count <= maximumTextBytes - textBytes else { throw ReaderBookError.tooLarge }
        textBytes += text.utf8.count
        var start = text.unicodeScalars.startIndex, index = start, count = 0
        while index < text.unicodeScalars.endIndex {
            let size = text.unicodeScalars[index].utf8.count
            if count + size > ReaderBookDocument.maximumSourceBytes {
                try add(String(text.unicodeScalars[start..<index]), unitID: unitID)
                start = index; count = 0
            }
            count += size; index = text.unicodeScalars.index(after: index)
        }
        if start < index { try add(String(text.unicodeScalars[start..<index]), unitID: unitID) }
    }
    private mutating func add(_ text: String, unitID: Int) throws {
        guard sources.count < 32768 else { throw ReaderBookError.tooLarge }
        sources.append(ReaderBookSource(id: sources.count + 1, unitID: unitID, text: text))
    }
}
