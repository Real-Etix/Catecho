import Foundation
import Darwin

// All record operations use this verified directory descriptor. No path found
// inside a saved record is ever used for filesystem access.
final class ReaderPrivateRecordFiles {
    struct Policy {
        let maximumRecordBytes: Int
        let lockName: String
        let unavailable: ReaderError
        let invalid: ReaderError
        let busy: ReaderError
    }

    let fd: Int32
    private let root: URL
    private let policy: Policy
    private init(_ fd: Int32, root: URL, policy: Policy) {
        self.fd = fd; self.root = root; self.policy = policy
    }
    deinit { close(fd) }

    static func openRoot(_ url: URL, create: Bool, policy: Policy) throws -> ReaderPrivateRecordFiles? {
        let unavailable = policy.unavailable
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
        let result = ReaderPrivateRecordFiles(current, root: url, policy: policy)
        current = -1
        return result
    }

    static func validID(_ id: String) -> Bool {
        id.utf8.count == 64 && id.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    // Reopen the configured path without following any ancestor symlink and make
    // sure a lock wait or filesystem mutation did not detach our descriptor.
    private func revalidateRoot() throws {
        guard let actual = try Self.openRoot(root, create: false, policy: policy) else { throw policy.unavailable }
        var held = stat(), current = stat()
        guard fstat(fd, &held) == 0, fstat(actual.fd, &current) == 0,
              held.st_ino == current.st_ino, held.st_dev == current.st_dev else { throw policy.unavailable }
    }

    static func recordID(_ name: String) -> String? {
        guard name.hasSuffix(".json") else { return nil }
        let id = String(name.dropLast(5))
        return Self.validID(id) ? id : nil
    }

    func entries() throws -> [String] {
        try revalidateRoot()
        // openat(".") creates an independent directory offset for each scan.
        let scan = openat(fd, ".", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard scan >= 0 else { throw policy.unavailable }
        guard let directory = fdopendir(scan) else { close(scan); throw policy.unavailable }
        defer { closedir(directory) }
        var names: [String] = []
        errno = 0
        while let entry = readdir(directory) {
            let name = withUnsafePointer(to: entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) { String(cString: $0) }
            }
            if name == "." || name == ".." { continue }
            guard names.count < 2000 else { throw policy.unavailable }
            names.append(name)
            errno = 0
        }
        guard errno == 0 else { throw policy.unavailable }
        return names
    }

    func exists(_ name: String) throws -> Bool {
        var info = stat()
        if fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 { return true }
        if errno == ENOENT { return false }
        throw policy.unavailable
    }

    func size(_ name: String) throws -> Int64 {
        var info = stat()
        guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0, info.st_size >= 0 else { throw policy.unavailable }
        return Int64(info.st_size)
    }

    private func safeFile(_ file: Int32) throws -> stat {
        var info = stat()
        guard file >= 0, fstat(file, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              info.st_uid == getuid(), info.st_nlink == 1, info.st_mode & 0o7777 == 0o600 else { throw policy.invalid }
        return info
    }

    func read(_ name: String, maximumBytes: Int? = nil) throws -> Data {
        try revalidateRoot()
        guard Self.recordID(name) != nil else { throw policy.invalid }
        let file = openat(fd, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { throw policy.invalid }
        defer { close(file) }
        let info = try safeFile(file)
        let limit = min(maximumBytes ?? policy.maximumRecordBytes, policy.maximumRecordBytes)
        guard limit >= 0, info.st_size >= 0, info.st_size <= limit else { throw policy.invalid }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        while true {
            let count = Darwin.read(file, &buffer, min(buffer.count, limit + 1 - data.count))
            if count < 0 && errno == EINTR { continue }
            guard count >= 0 else { throw policy.invalid }
            if count == 0 { break }
            data.append(contentsOf: buffer.prefix(count))
            guard data.count <= limit else { throw policy.invalid }
        }
        let after = try safeFile(file)
        guard data.count == info.st_size, after.st_size == info.st_size,
              after.st_mtimespec.tv_sec == info.st_mtimespec.tv_sec,
              after.st_mtimespec.tv_nsec == info.st_mtimespec.tv_nsec else { throw policy.invalid }
        var actual = stat()
        guard fstatat(fd, name, &actual, AT_SYMLINK_NOFOLLOW) == 0,
              actual.st_ino == info.st_ino, actual.st_dev == info.st_dev else { throw policy.invalid }
        return data
    }

    final class MutationLock {
        let file: Int32
        init(_ file: Int32) { self.file = file }
        func release() { flock(file, LOCK_UN) }
        deinit { close(file) }
    }

    func lock() async throws -> MutationLock {
        let name = policy.lockName
        var file = openat(fd, name, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
        if file < 0 && errno == EEXIST { file = openat(fd, name, O_RDWR | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) }
        guard file >= 0 else { throw policy.unavailable }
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
                      actual.st_ino == info.st_ino, actual.st_dev == info.st_dev else { throw policy.unavailable }
                try revalidateRoot()
                return lock
            }
            guard errno == EWOULDBLOCK || errno == EINTR else { throw policy.unavailable }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw policy.busy
    }

    func publish(_ data: Data, name: String) throws {
        try revalidateRoot()
        guard data.count <= policy.maximumRecordBytes, Self.recordID(name) != nil else { throw policy.invalid }
        let temporary = ".write-" + UUID().uuidString.lowercased()
        let file = openat(fd, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard file >= 0 else { throw policy.unavailable }
        defer { close(file); unlinkat(fd, temporary, 0) }
        _ = try safeFile(file)
        try data.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                let written = Darwin.write(file, bytes.baseAddress!.advanced(by: offset), bytes.count - offset)
                if written < 0 && errno == EINTR { continue }
                guard written > 0 else { throw policy.unavailable }
                offset += written
            }
        }
        guard fsync(file) == 0 else { throw policy.unavailable }
        try Task.checkCancellation()
        try revalidateRoot()
        // RENAME_EXCL is atomic and cannot replace a file that appeared after
        // the duplicate check, including a malformed or unknown-schema record.
        guard renameatx_np(fd, temporary, fd, name, UInt32(RENAME_EXCL)) == 0 else { throw policy.unavailable }
        guard fsync(fd) == 0 else { throw policy.unavailable }
    }

    func remove(_ name: String) throws {
        try revalidateRoot()
        guard Self.recordID(name) != nil else { throw policy.invalid }
        let file = openat(fd, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { if errno == ENOENT { return }; throw policy.invalid }
        defer { close(file) }
        let info = try safeFile(file)
        var actual = stat()
        guard fstatat(fd, name, &actual, AT_SYMLINK_NOFOLLOW) == 0,
              actual.st_ino == info.st_ino, actual.st_dev == info.st_dev,
              unlinkat(fd, name, 0) == 0, fsync(fd) == 0 else { throw policy.unavailable }
    }
}
