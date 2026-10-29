import Foundation
import Darwin

enum ReaderBookExtraction {
    struct Limits: Sendable {
        var maximumInputBytes = 64 * 1024 * 1024
        var maximumPDFPages = 2000
        var maximumEntries = 5000
        var maximumEntryBytes = 16 * 1024 * 1024
        var maximumTotalBytes = 256 * 1024 * 1024
        var maximumTextBytes = ReaderBookDocument.maximumTextBytes
    }
    static func extract(url: URL) throws -> ReaderBookDocument { try extract(url: url, limits: Limits()) }
    static func extract(url: URL, limits: Limits) throws -> ReaderBookDocument {
        let data = try readRegular(url, maximumBytes: limits.maximumInputBytes)
        let format = url.pathExtension.lowercased()
        let document: ReaderBookDocument
        switch format {
        case "pdf": document = try ReaderBookPDF.extract(data: data, limits: limits)
        case "epub": document = try ReaderBookEPUB.extract(data: data, limits: limits)
        default: throw ReaderBookError.unsupportedFile
        }
        return try document.validated()
    }

    /// Called before NSApplication creation. The caller explicitly supplied a private snapshot.
    static func runHelperIfRequested() -> Bool {
        let arguments = CommandLine.arguments
        guard arguments.count > 1, arguments[1] == "--reader-book-extract" else { return false }
        guard arguments.count == 4 else { exit(1) }
        let envelope: ReaderBookEnvelope
        do { envelope = ReaderBookEnvelope(document: try extract(url: URL(fileURLWithPath: arguments[2])), failure: nil) }
        catch { envelope = ReaderBookEnvelope(document: nil, failure: error as? ReaderBookError ?? .helperFailed) }
        do {
            let bytes = try envelope.encoded()
            let fd = open(arguments[3], O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard fd >= 0 else { throw ReaderBookError.helperFailed }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            try handle.write(contentsOf: bytes); try handle.close()
            return true
        } catch { exit(1) }
    }

    static func readRegular(_ url: URL, maximumBytes: Int) throws -> Data {
        guard url.isFileURL, maximumBytes > 0 else { throw ReaderBookError.unsupportedFile }
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw ReaderBookError.unsupportedFile }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { throw ReaderBookError.unsupportedFile }
        guard info.st_size >= 0, info.st_size <= maximumBytes else { throw ReaderBookError.tooLarge }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        var data = Data()
        while let chunk = try handle.read(upToCount: min(65536, maximumBytes + 1 - data.count)), !chunk.isEmpty {
            data.append(chunk)
            guard data.count <= maximumBytes else { throw ReaderBookError.tooLarge }
        }
        return data
    }
}

struct ReaderBookEnvelope: Codable {
    let schemaVersion: Int
    let document: ReaderBookDocument?
    let failure: ReaderBookError?
    init(document: ReaderBookDocument?, failure: ReaderBookError?) { schemaVersion = 1; self.document = document; self.failure = failure }
    func encoded(maximumBytes: Int = ReaderBookDocument.maximumEncodedBytes) throws -> Data {
        let data = try JSONEncoder().encode(self)
        if data.count <= maximumBytes { return data }
        // Envelope overhead also counts: return a typed failure rather than a missing result.
        let failure = try JSONEncoder().encode(ReaderBookEnvelope(document: nil, failure: .tooLarge))
        guard failure.count <= maximumBytes else { throw ReaderBookError.tooLarge }
        return failure
    }
}
