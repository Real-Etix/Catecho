import Foundation
import Darwin

// FDs keep each operation anchored to the owned directory. Never follow a file
// link or recursively delete content supplied by the browser.
private final class BrowserVideoFiles: @unchecked Sendable {
    let fd: Int32
    init(fd: Int32, privateMode: Bool = true) throws {
        self.fd = fd
        var info = stat()
        guard fd >= 0, fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR,
              info.st_uid == getuid(), info.st_mode & 0o022 == 0,
              !privateMode || info.st_mode & 0o7777 == 0o700 else {
            if fd >= 0 { close(fd) }
            throw ReaderError("Chrome reader setup needs a private directory. Rerun the native-host installer.", code: "chrome_setup")
        }
    }
    deinit { close(fd) }
    static func support(_ url: URL) throws -> BrowserVideoFiles {
        if mkdir(url.path, 0o700) != 0 && errno != EEXIST {
            throw ReaderError("Chrome reader setup is unavailable. Run the native-host installer.", code: "chrome_setup")
        }
        return try BrowserVideoFiles(fd:open(url.path,O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC),privateMode:false)
    }
    func directory(_ name: String, create: Bool = false) throws -> BrowserVideoFiles {
        if create && mkdirat(fd,name,0o700) != 0 && errno != EEXIST {
            throw ReaderError("Could not create a private Chrome transcript job.", code:"chrome_failed")
        }
        return try BrowserVideoFiles(fd:openat(fd,name,O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC))
    }
    func read(_ name: String, limit: Int) throws -> Data? {
        let file = openat(fd,name,O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if file < 0 && errno == ENOENT { return nil }
        guard file >= 0 else { throw ReaderError("Chrome returned an unsafe job file.",code:"chrome_failed") }
        defer { close(file) }
        var info = stat()
        guard fstat(file,&info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              info.st_uid == getuid(), info.st_nlink == 1, info.st_mode & 0o7777 == 0o600,
              info.st_size >= 0, info.st_size <= limit else { throw ReaderError("Chrome returned an unsafe or oversized job file.",code:"chrome_failed") }
        let data = try FileHandle(fileDescriptor:file,closeOnDealloc:false).read(upToCount:limit+1) ?? Data()
        guard data.count <= limit else { throw ReaderError("Chrome transcript exceeds its size limit.",code:"chrome_failed") }
        return data
    }
    func write<T: Encodable>(_ value: T, name: String) throws {
        let temporary = ".write-" + UUID().uuidString.lowercased()
        let file = openat(fd,temporary,O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW | O_CLOEXEC,0o600)
        guard file >= 0 else { throw ReaderError("Could not write the Chrome transcript job.",code:"chrome_failed") }
        defer { close(file); unlinkat(fd,temporary,0) }
        let data = try JSONEncoder().encode(value)
        try FileHandle(fileDescriptor:file,closeOnDealloc:false).write(contentsOf:data)
        guard fsync(file) == 0, renameat(fd,temporary,fd,name) == 0 else {
            throw ReaderError("Could not publish the Chrome transcript job.",code:"chrome_failed")
        }
    }
    func removeJob(_ name: String, directory: BrowserVideoFiles) {
        var actual = stat(), owned = stat()
        guard fstatat(fd,name,&actual,AT_SYMLINK_NOFOLLOW) == 0, fstat(directory.fd,&owned) == 0,
              actual.st_ino == owned.st_ino, actual.st_dev == owned.st_dev, (actual.st_mode & S_IFMT) == S_IFDIR else { return }
        for file in ["request.json","response.json","cancel.json","closed.json"] { unlinkat(directory.fd,file,0) }
        unlinkat(fd,name,AT_REMOVEDIR)
    }
}

struct ReaderBrowserVideo: ReaderMediaReading {
    typealias Launcher = @Sendable (URL) async throws -> Void
    let supportRoot: URL
    let clock: @Sendable () -> Date
    let timeout: TimeInterval
    let cleanupTimeout: TimeInterval
    let pollInterval: TimeInterval
    let launcher: Launcher

    init(supportRoot: URL, clock: @escaping @Sendable () -> Date = { Date() }, timeout: TimeInterval = 180,
         cleanupTimeout: TimeInterval = 5, pollInterval: TimeInterval = 0.05, launcher: @escaping Launcher) {
        self.supportRoot = supportRoot; self.clock = clock; self.timeout = timeout
        self.cleanupTimeout = cleanupTimeout; self.pollInterval = pollInterval; self.launcher = launcher
    }
    private struct Configuration: Decodable { let schemaVersion: Int; let extensionID: String }
    private struct Request: Encodable { let schemaVersion = 1; let jobID: String; let sourceURL: String; let createdAt: Double; let expiresAt: Double }
    private struct Response: Decodable { let ok: Bool; let error: String?; let transcript: ReaderTranscript?; let duration: Double? }
    private struct Acknowledgement: Codable { let ok: Bool }

    func read(_ request: ReaderMediaRequest) async throws -> ReaderCapture {
        try Task.checkCancellation()
        let request = try request.validated()
        guard request.kind == "url", timeout.isFinite, timeout > 0, timeout <= 180,
              cleanupTimeout.isFinite, cleanupTimeout >= 0, cleanupTimeout <= 5,
              pollInterval.isFinite, pollInterval > 0, pollInterval <= 1 else { throw ReaderError("Invalid Chrome transcript request.",code:"chrome_failed") }
        let support = try BrowserVideoFiles.support(supportRoot)
        let configuration: Configuration
        do {
            let config = try support.directory("native-host")
            guard let data = try config.read("browser.json",limit:4096) else { throw ReaderError("Missing configuration") }
            configuration = try JSONDecoder().decode(Configuration.self,from:data)
            guard configuration.schemaVersion == 1, configuration.extensionID.utf8.count == 32, configuration.extensionID.range(of:"^[a-p]{32}$",options:.regularExpression) != nil else { throw ReaderError("Invalid configuration") }
        } catch { throw ReaderError("Chrome captions need one-time setup. Run BrowserExtension/install_native_host.py with your Chrome extension ID and Catecho app path, then reload Read with Catecho.",code:"chrome_setup") }
        let jobs = try support.directory("BrowserJobs",create:true)
        let id = UUID().uuidString.lowercased()
        // UUID creation must be exclusive: never adopt a preexisting directory.
        guard mkdirat(jobs.fd,id,0o700) == 0 else { throw ReaderError("Could not create a Chrome transcript job.",code:"chrome_failed") }
        let directory = try jobs.directory(id)
        defer { jobs.removeJob(id,directory:directory) }
        let now = clock().timeIntervalSince1970
        guard now.isFinite else { throw ReaderError("Invalid Chrome job clock.",code:"chrome_failed") }
        try directory.write(Request(jobID:id,sourceURL:request.value,createdAt:now,expiresAt:now+timeout),name:"request.json")
        let url = URL(string:"chrome-extension://\(configuration.extensionID)/video-job.html#\(id)")!
        let deadline = ContinuousClock.now.advanced(by:.seconds(timeout))
        var didCleanup = false
        do {
            // Both children remain owned until completion. Launchers must honor
            // cancellation; the AppKit adapter resumes its completion gate on cancel.
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask { try await launcher(url) }
                group.addTask { try await Task.sleep(for:.seconds(timeout)); throw Self.failure("chrome_timeout") }
                defer { group.cancelAll() }
                try await group.next()
            }
            while true {
                try Task.checkCancellation()
                guard ContinuousClock.now < deadline, clock().timeIntervalSince1970 < now+timeout else { throw Self.failure("chrome_timeout") }
                if let data = try directory.read("response.json",limit:ReaderTranscript.maximumTransportBytes) {
                    let response: Response
                    do { response = try JSONDecoder().decode(Response.self,from:data) }
                    catch { throw ReaderError("Chrome returned malformed transcript JSON.",code:"chrome_failed") }
                    guard response.ok else { throw Self.failure(response.error ?? "chrome_failed") }
                    guard let transcript = response.transcript, transcript.method == "captions",
                          let duration = response.duration, duration.isFinite, duration > 0, duration <= 7200,
                          transcript.segments.allSatisfy({ $0.end <= duration }) else { throw ReaderError("Chrome returned invalid captions or video duration.",code:"chrome_failed") }
                    let capture = try transcript.capture(for:request)
                    await cleanup(directory,cancel:false)
                    didCleanup = true
                    try Task.checkCancellation()
                    return capture
                }
                try await Task.sleep(for:.seconds(pollInterval))
            }
        } catch {
            if !didCleanup { await cleanup(directory,cancel:true) }
            if Task.isCancelled { throw CancellationError() }
            throw error
        }
    }

    private func cleanup(_ directory: BrowserVideoFiles, cancel: Bool) async {
        if cancel { try? directory.write(Acknowledgement(ok:true),name:"cancel.json") }
        let timeout = cleanupTimeout, interval = pollInterval
        // An owned, awaited task can sleep during parent cancellation. It cannot
        // outlive read(), unlike fire-and-forget or detached cleanup work.
        let acknowledgement = Task {
            let deadline = ContinuousClock.now.advanced(by:.seconds(timeout))
            while ContinuousClock.now < deadline {
                if let data = try? directory.read("closed.json",limit:4096),
                   let value = try? JSONDecoder().decode(Acknowledgement.self,from:data), value.ok { return }
                try? await Task.sleep(for:.seconds(interval))
            }
        }
        await withTaskCancellationHandler {
            await acknowledgement.value
        } onCancel: {
            try? directory.write(Acknowledgement(ok:true),name:"cancel.json")
        }
    }
    private static func failure(_ code: String) -> ReaderError {
        let messages = [
            "chrome_permission":"Open the Chrome job page and enable Read with Catecho for this video site, then retry.",
            "chrome_verification":"Chrome needs your sign-in or verification. Complete it in Chrome, then retry the video link.",
            "chrome_no_captions":"Catecho could not read a complete caption transcript from Chrome. Try again, or use a local audio/video file for speech transcription.",
            "chrome_navigation":"The Chrome video tab changed. Retry the original link and leave its temporary tab on that video.",
            "chrome_timeout":"Chrome captions timed out after waiting for the video. Check Chrome for sign-in or verification, then retry.",
            "chrome_failed":"Chrome could not return captions. Check Read with Catecho setup and retry."
        ]
        let safe = messages[code] == nil ? "chrome_failed" : code
        return ReaderError(messages[safe]!,code:safe)
    }
}
