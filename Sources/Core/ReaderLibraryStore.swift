import Foundation
import Darwin

actor ReaderLibraryStore: ReaderLibraryStoring {
    private let root: URL
    private let maximumItems: Int
    private let maximumBytes: Int

    init(root: URL, maximumItems: Int = 500, maximumBytes: Int = 64 * 1024 * 1024) {
        self.root = root
        self.maximumItems = maximumItems
        self.maximumBytes = maximumBytes
    }

    func save(capture: ReaderCapture, summary: ReaderSummary, language: String) async throws -> ReaderLibraryItem {
        try Task.checkCancellation()
        let item = try ReaderLibraryItem(capture: capture, summary: summary, language: language)
        guard maximumItems > 0, maximumBytes > 0 else { throw LibraryFiles.capacity }
        guard let directory = try LibraryFiles.openRoot(root, create: true) else { throw LibraryFiles.unavailable }
        let lock = try await directory.lock()
        defer { lock.release() }
        try Task.checkCancellation()
        let entries = try directory.entries()
        let name = item.id + ".json"
        if try directory.exists(name) {
            // Never replace corrupt, unsafe or newer-schema data at a content ID.
            return try directory.readItem(name)
        }
        let data = try JSONEncoder().encode(item)
        var bytes: Int64 = 0
        var count = 0
        for entry in entries where LibraryFiles.recordID(entry) != nil {
            let size = try directory.size(entry)
            count += 1
            bytes = bytes > Int64.max - size ? Int64.max : bytes + size
        }
        guard count < maximumItems, bytes <= Int64(maximumBytes),
              Int64(data.count) <= Int64(maximumBytes) - bytes else { throw LibraryFiles.capacity }
        try directory.publish(data, name: name)
        return item
    }

    func list(query: String) async throws -> ReaderLibraryListing {
        try Task.checkCancellation()
        guard let directory = try LibraryFiles.openRoot(root, create: false) else {
            return ReaderLibraryListing(items: [], unreadableCount: 0)
        }
        let names = try directory.entries().filter { LibraryFiles.recordID($0) != nil }
        guard maximumItems >= 0, maximumBytes >= 0, names.count <= maximumItems else { throw LibraryFiles.listingCapacity }
        var remainingBytes = Int64(maximumBytes)
        var records: [(name: String, size: Int)] = []
        // Account for every record-shaped entry before decoding or filtering,
        // including corrupt and unsafe files. Cooperating stores publish
        // immutable records atomically; each later read stays within this size.
        for name in names {
            try Task.checkCancellation()
            let size = try directory.size(name)
            guard size <= remainingBytes else { throw LibraryFiles.listingCapacity }
            remainingBytes -= size
            records.append((name, Int(size)))
        }
        var items: [ReaderLibraryItem] = []
        var unreadable = 0
        for record in records {
            try Task.checkCancellation()
            do {
                let item = try directory.readItem(record.name, maximumBytes: record.size)
                let searchable = [item.capture.title, item.capture.sourceURL ?? "", item.capture.text,
                                  item.summary.tldr] + item.summary.points.map(\.text)
                if query.isEmpty || searchable.contains(where: {
                    $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                }) { items.append(item) }
            } catch { unreadable += 1 }
        }
        items.sort { $0.savedAt == $1.savedAt ? $0.id < $1.id : $0.savedAt > $1.savedAt }
        return ReaderLibraryListing(items: items, unreadableCount: unreadable)
    }

    func remove(id: String) async throws {
        guard ReaderLibraryItem.validID(id) else { throw LibraryFiles.invalid }
        try Task.checkCancellation()
        guard let directory = try LibraryFiles.openRoot(root, create: false) else { return }
        let lock = try await directory.lock()
        defer { lock.release() }
        try Task.checkCancellation()
        // Bound mutations even if an unrelated directory entry flood occurred.
        _ = try directory.entries()
        let name = id + ".json"
        guard try directory.exists(name) else { return }
        try directory.remove(name)
    }
}

// All record operations use this verified directory descriptor. No path found
// inside a saved record is ever used for filesystem access.
private final class LibraryFiles {
    let fd: Int32
    init(_ fd: Int32) { self.fd = fd }
    deinit { close(fd) }

    static var unavailable: ReaderError { ReaderError("The local reading library is unavailable. Check its private storage permissions and try again.", code: "library_storage") }
    static var invalid: ReaderError { ReaderError("This saved reading cannot be safely accessed.", code: "library_invalid") }
    static var capacity: ReaderError { ReaderError("The local reading library is full. Remove saved readings before saving another.", code: "library_full") }
    static var listingCapacity: ReaderError { ReaderError("The local reading library exceeds its storage limits. Remove saved readings and try again.", code: "library_full") }

    static func openRoot(_ url: URL, create: Bool) throws -> LibraryFiles? {
        let path = url.path
        let components = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard url.isFileURL, path.hasPrefix("/"), !components.isEmpty, !path.utf8.contains(0),
              !components.contains("."), !components.contains(".."), url.query == nil, url.fragment == nil else { throw unavailable }
        var current = open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard current >= 0 else { throw unavailable }
        defer { if current >= 0 { close(current) } }
        for (index, component) in components.enumerated() {
            var next = openat(current, component, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            if next < 0 && errno == ENOENT {
                guard create else { return nil }
                guard mkdirat(current, component, 0o700) == 0 || errno == EEXIST else { throw unavailable }
                next = openat(current, component, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            }
            guard next >= 0 else { throw unavailable }
            var info = stat()
            let last = index == components.count - 1
            let valid = fstat(next, &info) == 0 && (info.st_mode & S_IFMT) == S_IFDIR &&
                (last ? info.st_uid == getuid() && info.st_mode & 0o7777 == 0o700 :
                    (info.st_uid == getuid() || info.st_uid == 0) &&
                    (info.st_mode & 0o022 == 0 || (info.st_uid == 0 && info.st_mode & S_ISVTX != 0)))
            guard valid else { close(next); throw unavailable }
            close(current)
            current = next
        }
        let result = LibraryFiles(current)
        current = -1
        return result
    }

    static func recordID(_ name: String) -> String? {
        guard name.hasSuffix(".json") else { return nil }
        let id = String(name.dropLast(5))
        return ReaderLibraryItem.validID(id) ? id : nil
    }

    func entries() throws -> [String] {
        // openat(".") creates an independent directory offset for each scan.
        let scan = openat(fd, ".", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard scan >= 0 else { throw Self.unavailable }
        guard let directory = fdopendir(scan) else { close(scan); throw Self.unavailable }
        defer { closedir(directory) }
        var names: [String] = []
        errno = 0
        while let entry = readdir(directory) {
            let name = withUnsafePointer(to: entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) { String(cString: $0) }
            }
            if name == "." || name == ".." { continue }
            guard names.count < 2000 else { throw Self.unavailable }
            names.append(name)
            errno = 0
        }
        guard errno == 0 else { throw Self.unavailable }
        return names
    }

    func exists(_ name: String) throws -> Bool {
        var info = stat()
        if fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 { return true }
        if errno == ENOENT { return false }
        throw Self.unavailable
    }

    func size(_ name: String) throws -> Int64 {
        var info = stat()
        guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0, info.st_size >= 0 else { throw Self.unavailable }
        return Int64(info.st_size)
    }

    private func safeFile(_ file: Int32) throws -> stat {
        var info = stat()
        guard file >= 0, fstat(file, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              info.st_uid == getuid(), info.st_nlink == 1, info.st_mode & 0o7777 == 0o600 else { throw Self.invalid }
        return info
    }

    func readItem(_ name: String, maximumBytes: Int = ReaderLibraryItem.maximumRecordBytes) throws -> ReaderLibraryItem {
        guard let id = Self.recordID(name) else { throw Self.invalid }
        let file = openat(fd, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { throw Self.invalid }
        defer { close(file) }
        let info = try safeFile(file)
        let limit = min(maximumBytes, ReaderLibraryItem.maximumRecordBytes)
        guard limit >= 0, info.st_size >= 0, info.st_size <= limit else { throw Self.invalid }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        while true {
            let count = Darwin.read(file, &buffer, min(buffer.count, limit + 1 - data.count))
            if count < 0 && errno == EINTR { continue }
            guard count >= 0 else { throw Self.invalid }
            if count == 0 { break }
            data.append(contentsOf: buffer.prefix(count))
            guard data.count <= limit else { throw Self.invalid }
        }
        let after = try safeFile(file)
        guard data.count == info.st_size, after.st_size == info.st_size,
              after.st_mtimespec.tv_sec == info.st_mtimespec.tv_sec,
              after.st_mtimespec.tv_nsec == info.st_mtimespec.tv_nsec else { throw Self.invalid }
        do {
            let item = try JSONDecoder().decode(ReaderLibraryItem.self, from: data).validated()
            guard item.id == id else { throw Self.invalid }
            return item
        } catch { throw Self.invalid }
    }

    final class MutationLock {
        let file: Int32
        init(_ file: Int32) { self.file = file }
        func release() { flock(file, LOCK_UN) }
        deinit { close(file) }
    }

    func lock() async throws -> MutationLock {
        let name = ".library.lock"
        var file = openat(fd, name, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
        if file < 0 && errno == EEXIST { file = openat(fd, name, O_RDWR | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) }
        guard file >= 0 else { throw Self.unavailable }
        let lock = MutationLock(file)
        let info = try safeFile(file)
        for _ in 0..<50 {
            try Task.checkCancellation()
            if flock(file, LOCK_EX | LOCK_NB) == 0 {
                // Permissions or links may have changed while this task slept.
                _ = try safeFile(file)
                var directory = stat(), actual = stat()
                guard fstat(fd, &directory) == 0, directory.st_uid == getuid(),
                      (directory.st_mode & S_IFMT) == S_IFDIR, directory.st_mode & 0o7777 == 0o700,
                      fstatat(fd, name, &actual, AT_SYMLINK_NOFOLLOW) == 0,
                      actual.st_ino == info.st_ino, actual.st_dev == info.st_dev else { throw Self.unavailable }
                return lock
            }
            guard errno == EWOULDBLOCK || errno == EINTR else { throw Self.unavailable }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw ReaderError("The local reading library is busy. Try again shortly.", code: "library_busy")
    }

    func publish(_ data: Data, name: String) throws {
        guard data.count <= ReaderLibraryItem.maximumRecordBytes, Self.recordID(name) != nil else { throw Self.invalid }
        let temporary = ".write-" + UUID().uuidString.lowercased()
        let file = openat(fd, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard file >= 0 else { throw Self.unavailable }
        defer { close(file); unlinkat(fd, temporary, 0) }
        _ = try safeFile(file)
        try data.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                let written = Darwin.write(file, bytes.baseAddress!.advanced(by: offset), bytes.count - offset)
                if written < 0 && errno == EINTR { continue }
                guard written > 0 else { throw Self.unavailable }
                offset += written
            }
        }
        guard fsync(file) == 0 else { throw Self.unavailable }
        try Task.checkCancellation()
        // RENAME_EXCL is atomic and cannot replace a file that appeared after
        // the duplicate check, including a malformed or unknown-schema record.
        guard renameatx_np(fd, temporary, fd, name, UInt32(RENAME_EXCL)) == 0 else { throw Self.unavailable }
        guard fsync(fd) == 0 else { throw Self.unavailable }
    }

    func remove(_ name: String) throws {
        guard Self.recordID(name) != nil else { throw Self.invalid }
        let file = openat(fd, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { if errno == ENOENT { return }; throw Self.invalid }
        defer { close(file) }
        let info = try safeFile(file)
        var actual = stat()
        guard fstatat(fd, name, &actual, AT_SYMLINK_NOFOLLOW) == 0,
              actual.st_ino == info.st_ino, actual.st_dev == info.st_dev,
              unlinkat(fd, name, 0) == 0, fsync(fd) == 0 else { throw Self.unavailable }
    }
}
