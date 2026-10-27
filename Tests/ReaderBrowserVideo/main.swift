import Foundation
import Darwin

func check(_ condition: Bool, _ message: String) { if !condition { fatalError(message) } }
struct FixtureReader: ReaderMediaReading {
    let code: String?
    let title: String
    func read(_ request: ReaderMediaRequest) async throws -> ReaderCapture {
        if let code { throw ReaderError("Synthetic worker failure", code: code) }
        return ReaderCapture(schemaVersion: 1, kind: .transcript, title: title, text: "Synthetic", sourceURL: nil)
    }
}
struct Fixture: Sendable {
    let root: URL
    func write(_ value: Any, to url: URL) throws {
        try JSONSerialization.data(withJSONObject: value).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
    func directory(_ launch: URL) -> URL { root.appendingPathComponent("BrowserJobs/" + launch.fragment!) }
    func reply(_ launch: URL, mode: String = "success") throws {
        let directory = directory(launch)
        let request = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("request.json"))) as! [String: Any]
        check(launch.scheme == "chrome-extension" && launch.host == String(repeating: "a", count:32) && launch.path == "/video-job.html", "Only configured extension job page launches")
        check((request["expiresAt"] as! Double) - (request["createdAt"] as! Double) <= 180, "Bounded lifetime")
        check((try FileManager.default.attributesOfItem(atPath: directory.path)[.posixPermissions] as! NSNumber).intValue == 0o700, "Private directory")
        var transcript: [String:Any] = ["schemaVersion":1,"title":"Synthetic","sourceURL":request["sourceURL"]!,"method":"captions","language":"en","segments":[["start":0,"end":2,"text":"合成内容"]]]
        var duration = 5
        if mode == "source" { transcript["sourceURL"] = "https://www.youtube.com/watch?v=00000000000" }
        if mode == "method" { transcript["method"] = "whisper" }
        if mode == "duration" { duration = 1 }
        if mode == "long" { duration = 7201 }
        if mode == "rendered" { transcript["segments"] = (0..<1000).map { ["start":Double($0*7),"end":Double($0*7+1),"text":String(repeating:"x",count:60)] } ; duration = 7200 }
        let response = directory.appendingPathComponent("response.json")
        if mode == "symlink" { try FileManager.default.createSymbolicLink(at: response, withDestinationURL: directory.appendingPathComponent("request.json")) }
        else if mode == "hardlink" { try FileManager.default.linkItem(at: directory.appendingPathComponent("request.json"), to: response) }
        else if mode == "oversize" { try Data(repeating:120,count:1024*1024+1).write(to:response); chmod(response.path,0o600) }
        else { try write(["ok":true,"transcript":transcript,"duration":duration],to:response) }
        try write(["ok":true],to:directory.appendingPathComponent("closed.json"))
    }
    func jobs() throws -> [URL] { try FileManager.default.contentsOfDirectory(at:root.appendingPathComponent("BrowserJobs"),includingPropertiesForKeys:nil) }
    func waitForJob() async throws -> URL {
        for _ in 0..<1000 {
            if let directory = try? jobs().first { return directory }
            try await Task.sleep(nanoseconds:1_000_000)
        }
        fatalError("Job never started")
    }
}

@main struct BrowserVideoTests {
    static func main() async throws {
        let request = ReaderMediaRequest(schemaVersion:1,kind:"url",value:"https://youtu.be/abcdefghijk")
        let primary = FixtureReader(code:nil,title:"Public"), chrome = FixtureReader(code:nil,title:"Chrome")
        check(try await ReaderMediaFallback(publicReader:primary,chromeReader:chrome).read(request).title == "Public", "Public first")
        check(try await ReaderMediaFallback(publicReader:FixtureReader(code:"access_unavailable",title:""),chromeReader:chrome).read(request).title == "Chrome", "Typed fallback")
        for code in ["no_speech","too_long","processing_failed"] {
            do { _ = try await ReaderMediaFallback(publicReader:FixtureReader(code:code,title:""),chromeReader:chrome).read(request); fatalError("Unexpected fallback") }
            catch let error as ReaderError { check(error.code == code,"Preserve primary code") }
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("BrowserVideo-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? FileManager.default.removeItem(at:root) }
        let fixture = Fixture(root:root)
        let file=root.appendingPathComponent("audio.wav");try Data([1]).write(to:file)
        do { _ = try await ReaderMediaFallback(publicReader:FixtureReader(code:"access_unavailable",title:""),chromeReader:chrome).read(.init(schemaVersion:1,kind:"file",value:file.path));fatalError("Local file fell back") }
        catch let error as ReaderError { check(error.code == "access_unavailable","Local primary failure") }
        let configDirectory=root.appendingPathComponent("native-host")
        try FileManager.default.createDirectory(at:configDirectory,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        func reader(_ mode: String) -> ReaderBrowserVideo {
            ReaderBrowserVideo(supportRoot:root,timeout:0.03,cleanupTimeout:0.03,pollInterval:0.001,launcher:{ launch in
                if mode == "stalled" { try await Task.sleep(for:.seconds(0.2)); return }
                if mode == "launch" { throw ReaderError("Chrome launch fixture failed") }
                if mode != "idle" { try fixture.reply(launch,mode:mode) }
            })
        }
        do { _ = try await reader("success").read(request);fatalError("Missing setup accepted") }
        catch let error as ReaderError { check(error.code == "chrome_setup","Missing configuration action") }
        for identifier in [String(repeating:"a",count:32)+"\n",String(repeating:"z",count:32)] {
            try fixture.write(["schemaVersion":1,"extensionID":identifier],to:configDirectory.appendingPathComponent("browser.json"))
            do { _ = try await reader("success").read(request);fatalError("Unsafe extension identifier accepted") }
            catch let error as ReaderError { check(error.code == "chrome_setup","Unsafe config rejected before launch") }
        }
        try fixture.write(["schemaVersion":1,"extensionID":String(repeating:"a",count:32)],to:configDirectory.appendingPathComponent("browser.json"))
        let configFile=configDirectory.appendingPathComponent("browser.json")
        chmod(configFile.path,0o644)
        do { _ = try await reader("success").read(request);fatalError("Unsafe file mode accepted") }
        catch let error as ReaderError { check(error.code == "chrome_setup","Exact private file mode") }
        chmod(configFile.path,0o600)
        let result=try await reader("success").read(request)
        check(result.kind == .transcript && result.sourceURL == "https://www.youtube.com/watch?v=abcdefghijk","Canonical transcript result")
        check(try fixture.jobs().isEmpty,"Success removes owned job")
        for mode in ["launch","source","method","duration","long","rendered","symlink","hardlink","oversize"] {
            do { _ = try await reader(mode).read(request);fatalError("Accepted malicious result: \(mode)") } catch {}
            check(try fixture.jobs().isEmpty,"Failure cleanup: \(mode)")
        }
        // Cancellation remains owned until the synthetic extension acknowledges cleanup.
        let active=Task { try await reader("idle").read(request) }
        let directory=try await fixture.waitForJob()
        active.cancel()
        for _ in 0..<1000 {
            if FileManager.default.fileExists(atPath:directory.appendingPathComponent("cancel.json").path) { break }
            try await Task.sleep(nanoseconds:1_000_000)
        }
        check(FileManager.default.fileExists(atPath:directory.path),"Cancellation retains job until closed")
        try fixture.write(["ok":true],to:directory.appendingPathComponent("closed.json"))
        do { _ = try await active.value;fatalError("Cancellation returned result") } catch is CancellationError {}
        check(try fixture.jobs().isEmpty,"Cancellation cleanup acknowledged")
        do { _ = try await reader("idle").read(request);fatalError("Missing timeout") }
        catch let error as ReaderError { check(error.code == "chrome_timeout","Typed Chrome timeout") }
        check(try fixture.jobs().isEmpty,"Timeout cleanup bounded without acknowledgement")
        let launchStarted=ContinuousClock.now
        do { _ = try await reader("stalled").read(request);fatalError("Stalled launch exceeded deadline") }
        catch let error as ReaderError { check(error.code == "chrome_timeout","Bounded launch timeout") }
        check(launchStarted.duration(to:ContinuousClock.now) < .seconds(0.15),"Launch respects deadline")
        let launching=Task { try await reader("stalled").read(request) }
        _ = try await fixture.waitForJob()
        launching.cancel()
        do { _ = try await launching.value;fatalError("Stalled launch cancellation") } catch is CancellationError {}
        check(try fixture.jobs().isEmpty,"Cancelled launch cleanup")
        let cancelled=Task { () -> ReaderCapture in withUnsafeCurrentTask { $0?.cancel() }; return try await reader("success").read(request) }
        do { _ = try await cancelled.value;fatalError("Precancel launched") } catch is CancellationError {}
        check(try fixture.jobs().isEmpty,"Precancel creates no job")
        print("PASS typed fallback routing, config, private launch, canonical transcript, malicious responses, cancellation acknowledgement and bounded timeout cleanup")
    }
}
