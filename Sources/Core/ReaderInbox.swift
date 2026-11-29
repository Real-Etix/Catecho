import Foundation
import Darwin

/// Private, one-shot requests created by the browser native messaging host.
struct ReaderInbox {
    static var defaultDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/CatechoReader/inbox")
    }
    let directory: URL
    init(directory: URL = ReaderInbox.defaultDirectory) { self.directory = directory }

    func pendingCount() throws -> Int { try candidates(translation: false).count }
    func pendingTranslationCount() throws -> Int { try candidates(translation: true).count }

    // Clear only the filenames present at this action's snapshot. Decoding is
    // unnecessary; unlink removes a request/symlink, never its target or a directory.
    // A single scan avoids quadratic dequeue rescans and never consumes later arrivals.
    func discardPendingTranslations() throws {
        let snapshot = try candidates(translation: true, includeDirectories: true)
        var failed = false
        for url in snapshot {
            if unlink(url.path) != 0 && errno != ENOENT { failed = true }
        }
        if failed {
            throw ReaderError("Some waiting translations could not be cleared. Check inbox permissions and choose Clear waiting again.")
        }
    }

    func dequeue() throws -> ReaderCapture? {
        try consume(translation: false, maximumBytes: ReaderCapture.maximumTransportBytes) { data in
            // Codable legacy captures ignore unknown keys. A typed envelope must
            // never become a summary even if it also supplies legacy fields.
            if let object = try JSONSerialization.jsonObject(with: data) as? [String: Any], object.keys.contains("type") {
                throw ReaderError("A typed request cannot be read as a queued summary.")
            }
            return try ReaderCapture.decode(data: data)
        }
    }

    func dequeueTranslation() throws -> ReaderTranslationSelection? {
        try consume(translation: true, maximumBytes: ReaderTranslationRequest.maximumEncodedBytes) {
            try ReaderTranslationRequest.decode(data: $0).selection
        }
    }

    private func consume<Value>(translation: Bool, maximumBytes: Int, decode: (Data) throws -> Value) throws -> Value? {
        for url in try candidates(translation: translation) {
            // Remove each consumed request even if it is malformed; never retry hidden input forever.
            // A directory substituted after enumeration must also survive cleanup.
            defer { _ = unlink(url.path) }
            let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
            guard fd >= 0 else { throw ReaderError("A queued capture could not be opened safely. Send it again from your browser.") }
            defer { close(fd) }
            var info = stat()
            guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_uid == getuid(),
                  info.st_size > 0, info.st_size <= maximumBytes else {
                throw ReaderError("A queued capture was invalid or oversized. Select a smaller passage and try again.")
            }
            if Date().timeIntervalSince1970 - Double(info.st_mtimespec.tv_sec) > 86_400 { continue }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
            let data = try handle.read(upToCount: maximumBytes + 1) ?? Data()
            guard data.count <= maximumBytes else {
                throw ReaderError("A queued request was oversized. Select a smaller passage and try again.")
            }
            return try decode(data)
        }
        return nil
    }

    private func candidates(translation: Bool, includeDirectories: Bool = false) throws -> [URL] {
        let fm = FileManager.default
        var info = stat()
        if lstat(directory.path, &info) != 0 {
            guard errno == ENOENT else { throw ReaderError("The Catecho reading inbox is unavailable.") }
            try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            guard lstat(directory.path, &info) == 0 else { throw ReaderError("The Catecho reading inbox could not be created.") }
        }
        guard (info.st_mode & S_IFMT) == S_IFDIR, info.st_uid == getuid() else {
            throw ReaderError("The Catecho reading inbox must be a directory owned by you.")
        }
        guard chmod(directory.path, 0o700) == 0 else { throw ReaderError("The Catecho reading inbox could not be made private.") }
        let urls = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])
            .filter { url in
                guard url.pathExtension == "json", url.lastPathComponent.hasPrefix("translation-") == translation else { return false }
                if includeDirectories { return true }
                var entry = stat()
                return lstat(url.path, &entry) == 0 && (entry.st_mode & S_IFMT) != S_IFDIR
            }
        return urls.sorted {
            let left = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let right = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return left == right ? $0.lastPathComponent < $1.lastPathComponent : left < right
        }
    }
}
