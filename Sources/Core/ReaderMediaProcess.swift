import Foundation
import Darwin

private final class MediaCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func cancel() { lock.lock(); value = true; lock.unlock() }
    var cancelled: Bool { lock.lock(); defer { lock.unlock() }; return value }
}

struct ReaderMediaProcess: ReaderMediaReading {
    let pythonURL: URL
    let workerURL: URL
    let runtimeURL: URL
    let timeout: TimeInterval
    init(pythonURL: URL, workerURL: URL, runtimeURL: URL, timeout: TimeInterval = 900) {
        self.pythonURL = pythonURL; self.workerURL = workerURL; self.runtimeURL = runtimeURL; self.timeout = timeout
    }

    func read(_ request: ReaderMediaRequest) async throws -> ReaderCapture {
        let cancellation = MediaCancellation()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            let result = try await Task.detached { try run(request, cancellation: cancellation) }.value
            try Task.checkCancellation()
            return result
        } onCancel: { cancellation.cancel() }
    }

    private func run(_ request: ReaderMediaRequest, cancellation: MediaCancellation) throws -> ReaderCapture {
        let request = try request.validated()
        guard timeout > 0, timeout.isFinite else { throw ReaderError("Invalid media timeout.") }
        guard FileManager.default.isExecutableFile(atPath: pythonURL.path) else { throw Self.failure("runtime_missing") }
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent("CatechoMedia-" + UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: directory) }
        let input = directory.appendingPathComponent("request.json"), output = directory.appendingPathComponent("transcript.json")
        try JSONEncoder().encode(request).write(to: input)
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
        environment["PYTHONDONTWRITEBYTECODE"] = "1"
        environment["HF_HUB_OFFLINE"] = "1"
        environment["TRANSFORMERS_OFFLINE"] = "1"
        let arguments = [pythonURL.path, "-B", workerURL.path, "--request", input.path, "--output", output.path, "--runtime", runtimeURL.path]
        if cancellation.cancelled { throw CancellationError() }
        var actions: posix_spawn_file_actions_t?, attributes: posix_spawnattr_t?
        func checked(_ result: Int32) throws { if result != 0 { throw ReaderError("Unable to start the media worker. Check the one-time media setup.") } }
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
                try checked(posix_spawn(&pid, pythonURL.path, &actions, &attributes, UnsafeMutablePointer(mutating: args.baseAddress!), UnsafeMutablePointer(mutating: env.baseAddress!)))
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
                    if total > 256 * 1024 { throw ReaderError("Media worker output exceeded the limit.") }
                }
            }
            var info = stat()
            if lstat(output.path, &info) == 0, info.st_size > ReaderTranscript.maximumTransportBytes {
                throw ReaderError("The transcript exceeds 1 MiB. Choose shorter media.")
            }
        }
        while true {
            if cancellation.cancelled { throw CancellationError() }
            if Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000_000 > timeout { throw ReaderError("Media preparation timed out. Choose shorter media or try a local file.") }
            try drain()
            let waited = waitpid(pid, &status, WNOHANG)
            if waited == pid { reaped = true; break }
            if waited == -1 && errno != EINTR { throw ReaderError("Unable to wait for the media worker.") }
            usleep(20_000)
        }
        try drain()
        if cancellation.cancelled { throw CancellationError() }
        let data = try Self.outputData(output)
        if status != 0 {
            struct Failure: Decodable { let error: String }
            throw Self.failure((try? JSONDecoder().decode(Failure.self, from: data).error) ?? "processing_failed")
        }
        let transcript: ReaderTranscript
        do { transcript = try JSONDecoder().decode(ReaderTranscript.self, from: data) }
        catch { throw ReaderError("The media worker returned malformed transcript JSON.") }
        return try transcript.capture(for: request)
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

    private static func outputData(_ url: URL) throws -> Data {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw ReaderError("The media worker did not return a readable transcript.") }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_size <= ReaderTranscript.maximumTransportBytes else {
            throw ReaderError("The media worker returned an invalid or oversized transcript file.")
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        let data = try handle.read(upToCount: ReaderTranscript.maximumTransportBytes + 1) ?? Data()
        guard data.count <= ReaderTranscript.maximumTransportBytes else { throw ReaderError("The transcript exceeds 1 MiB. Choose shorter media.") }
        return data
    }

    private static func failure(_ code: String) -> ReaderError {
        let messages = [
            "runtime_missing": "Media transcription is not set up. Run setup-reader-media.sh once from the Catecho project, then retry.",
            "ffmpeg_missing": "FFmpeg is unavailable. Install FFmpeg, then rerun setup-reader-media.sh.",
            "invalid_input": "Choose a supported YouTube/Bilibili video link or a local audio/video file.",
            "access_unavailable": "This video could not be accessed. It may require sign-in or block automated access. Try a local audio/video file you can access.",
            "no_speech": "No usable captions or speech were found in this media.",
            "too_large": "The media or transcript exceeds the size limit. Choose a shorter or smaller file.",
            "too_long": "Media exceeds the two-hour limit. Choose a shorter clip."
        ]
        return ReaderError(messages[code] ?? "Media preparation failed. Try a supported local file or check the one-time media setup.", code: code)
    }
}
