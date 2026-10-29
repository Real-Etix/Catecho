import Foundation
import Darwin

private final class BookCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func cancel() { lock.lock(); value = true; lock.unlock() }
    var cancelled: Bool { lock.lock(); defer { lock.unlock() }; return value }
}

struct ReaderBookImporter: ReaderBookExtracting {
    let executableURL: URL
    let timeout: TimeInterval
    init(executableURL: URL, timeout: TimeInterval = 120) {
        self.executableURL = executableURL; self.timeout = timeout
    }

    func extract(url: URL) async throws -> ReaderBookDocument {
        let cancellation = BookCancellation()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            do {
                let result = try await Task.detached { try run(url, cancellation: cancellation) }.value
                try Task.checkCancellation()
                return result
            } catch {
                if cancellation.cancelled || error is CancellationError { throw CancellationError() }
                throw error as? ReaderBookError ?? .helperFailed
            }
        } onCancel: { cancellation.cancel() }
    }

    private func run(_ url: URL, cancellation: BookCancellation) throws -> ReaderBookDocument {
        guard timeout > 0, timeout.isFinite else { throw ReaderBookError.timeout }
        guard executableURL.isFileURL, FileManager.default.isExecutableFile(atPath: executableURL.path) else { throw ReaderBookError.helperFailed }
        let suffix = url.pathExtension.lowercased()
        guard ["pdf", "epub"].contains(suffix) else { throw ReaderBookError.unsupportedFile }
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent("CatechoBook-" + UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: directory) }
        let input = directory.appendingPathComponent("input." + suffix), output = directory.appendingPathComponent("result.json")
        // Snapshot a regular file with bounded reads before the helper receives access.
        if cancellation.cancelled { throw CancellationError() }
        let snapshot = try ReaderBookExtraction.readRegular(url, maximumBytes: 64 * 1024 * 1024)
        if cancellation.cancelled { throw CancellationError() }
        try snapshot.write(to: input, options: .withoutOverwriting)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: input.path)
        let stdin = try FileHandle(forReadingFrom: URL(fileURLWithPath: "/dev/null"))
        let stdout = Pipe(), stderr = Pipe()
        defer {
            try? stdin.close()
            for pipe in [stdout, stderr] { try? pipe.fileHandleForReading.close(); try? pipe.fileHandleForWriting.close() }
        }
        for pipe in [stdout, stderr] {
            let fd = pipe.fileHandleForReading.fileDescriptor
            _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        }
        var environment = ProcessInfo.processInfo.environment.filter { ["PATH", "LANG", "USER", "LOGNAME"].contains($0.key) }
        environment["PATH"] = environment["PATH"] ?? "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        environment["HOME"] = directory.path
        environment["TMPDIR"] = directory.path
        let arguments = [executableURL.path, "--reader-book-extract", input.path, output.path]
        if cancellation.cancelled { throw CancellationError() }
        var actions: posix_spawn_file_actions_t?, attributes: posix_spawnattr_t?
        func checked(_ result: Int32) throws { if result != 0 { throw ReaderBookError.helperFailed } }
        try checked(posix_spawn_file_actions_init(&actions)); defer { posix_spawn_file_actions_destroy(&actions) }
        try checked(posix_spawnattr_init(&attributes)); defer { posix_spawnattr_destroy(&attributes) }
        try checked(posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT)))
        try checked(posix_spawnattr_setpgroup(&attributes, 0))
        try checked(posix_spawn_file_actions_addchdir_np(&actions, directory.path))
        for (source, destination) in [(stdin.fileDescriptor, STDIN_FILENO), (stdout.fileHandleForWriting.fileDescriptor, STDOUT_FILENO), (stderr.fileHandleForWriting.fileDescriptor, STDERR_FILENO)] {
            try checked(posix_spawn_file_actions_adddup2(&actions, source, destination))
        }
        let argv = arguments.map { strdup($0) } + [nil], envp = environment.map { strdup($0.key + "=" + $0.value) } + [nil]
        defer { argv.forEach { free($0) }; envp.forEach { free($0) } }
        var pid: pid_t = 0
        try argv.withUnsafeBufferPointer { args in
            try envp.withUnsafeBufferPointer { env in
                try checked(posix_spawn(&pid, executableURL.path, &actions, &attributes, UnsafeMutablePointer(mutating: args.baseAddress!), UnsafeMutablePointer(mutating: env.baseAddress!)))
            }
        }
        try? stdout.fileHandleForWriting.close(); try? stderr.fileHandleForWriting.close()
        var status: Int32 = 0, reaped = false
        defer {
            // Clean descendants even if the launcher exited first. Keep ownership until cleanup finishes.
            kill(-pid, SIGTERM); usleep(100_000); kill(-pid, SIGKILL)
            if !reaped { while waitpid(pid, &status, 0) == -1 && errno == EINTR {} }
            // A successful kill only queues the signal. Descendants must finish exiting
            // before their private working directory and the job ownership are released.
            while Self.groupHasLiveProcesses(pid) { usleep(10_000) }
        }
        let started = DispatchTime.now().uptimeNanoseconds
        var total = 0
        func drain() throws {
            var buffer = [UInt8](repeating: 0, count: 8192)
            for pipe in [stdout, stderr] {
                while true {
                    let count = Darwin.read(pipe.fileHandleForReading.fileDescriptor, &buffer, buffer.count)
                    if count <= 0 { break }
                    total += count
                    if total > 256 * 1024 { throw ReaderBookError.helperFailed }
                }
            }
            var info = stat()
            if lstat(output.path, &info) == 0, info.st_size > ReaderBookDocument.maximumEncodedBytes {
                throw ReaderBookError.helperFailed
            }
        }
        while true {
            if cancellation.cancelled { throw CancellationError() }
            if Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000_000 > timeout { throw ReaderBookError.timeout }
            try drain()
            let waited = waitpid(pid, &status, WNOHANG)
            if waited == pid { reaped = true; break }
            if waited == -1 && errno != EINTR { throw ReaderBookError.helperFailed }
            usleep(20_000)
        }
        try drain()
        if cancellation.cancelled { throw CancellationError() }
        let data = try ReaderBookExtraction.readRegular(output, maximumBytes: ReaderBookDocument.maximumEncodedBytes)
        guard status == 0, let envelope = try? JSONDecoder().decode(ReaderBookEnvelope.self, from: data), envelope.schemaVersion == 1 else { throw ReaderBookError.helperFailed }
        if let failure = envelope.failure, envelope.document == nil { throw failure }
        guard envelope.failure == nil, let document = envelope.document else { throw ReaderBookError.helperFailed }
        return try document.validated()
    }

    private static func groupHasLiveProcesses(_ group: pid_t) -> Bool {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PGRP, group]
        while true {
            var size = 0
            if sysctl(&mib, u_int(mib.count), nil, &size, nil, 0) != 0 {
                // Never release ownership on a failed inspection. ESRCH is the only
                // kill result that proves the entire process group has disappeared.
                return kill(-group, 0) == 0 || errno != ESRCH
            }
            var processes = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 1)
            size = processes.count * MemoryLayout<kinfo_proc>.stride
            let result = processes.withUnsafeMutableBytes { buffer in
                sysctl(&mib, u_int(mib.count), buffer.baseAddress, &size, nil, 0)
            }
            if result != 0 {
                if errno == ENOMEM { continue } // Membership grew between snapshots.
                return kill(-group, 0) == 0 || errno != ESRCH
            }
            // Orphan zombies belong to launchd, cannot execute or touch files, and
            // cannot be reaped by us. The directly owned launcher is reaped above.
            return processes.prefix(size / MemoryLayout<kinfo_proc>.stride).contains {
                Int32($0.kp_proc.p_stat) != SZOMB
            }
        }
    }

}
