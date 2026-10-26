import Foundation
import Darwin

/// Private, one-shot requests created by the browser native messaging host.
struct ReaderInbox {
    static var defaultDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/CatechoReader/inbox")
    }
    let directory: URL
    init(directory: URL = ReaderInbox.defaultDirectory) { self.directory = directory }

    func pendingCount() throws -> Int { try candidates().count }

    func dequeue() throws -> ReaderCapture? {
        let fm = FileManager.default
        for url in try candidates() {
            // Remove each consumed request even if it is malformed; never retry hidden input forever.
            defer { try? fm.removeItem(at: url) }
            let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
            guard fd >= 0 else { throw ReaderError("A queued capture could not be opened safely. Send it again from your browser.") }
            defer { close(fd) }
            var info = stat()
            guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_uid == getuid(),
                  info.st_size > 0, info.st_size <= ReaderCapture.maximumTransportBytes else {
                throw ReaderError("A queued capture was invalid or oversized. Select a smaller passage and try again.")
            }
            if Date().timeIntervalSince1970 - Double(info.st_mtimespec.tv_sec) > 86_400 { continue }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
            let data = try handle.read(upToCount: ReaderCapture.maximumTransportBytes + 1) ?? Data()
            return try ReaderCapture.decode(data: data)
        }
        return nil
    }

    private func candidates() throws -> [URL] {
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
            .filter { $0.pathExtension == "json" }
        return urls.sorted {
            let left = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let right = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return left == right ? $0.lastPathComponent < $1.lastPathComponent : left < right
        }
    }
}
