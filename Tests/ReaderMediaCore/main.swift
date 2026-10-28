import Foundation
import Darwin

func check(_ value: Bool, _ message: String) { if !value { fatalError(message) } }
func rejects(_ body: () throws -> Void) { do { try body(); fatalError("Expected rejection") } catch {} }
@main struct ReaderMediaTests {
 static func main() async throws {
  func url(_ value: String) throws -> ReaderMediaRequest { try ReaderMediaRequest(schemaVersion: 1, kind: "url", value: value).validated() }
  let request = try url("https://youtu.be/abcdefghijk?t=20")
  check(request.value == "https://www.youtube.com/watch?v=abcdefghijk", "Canonical YouTube link")
  check(try url("https://www.youtube.com/shorts/abcdefghijk").value == request.value, "Shorts")
  check(try url("https://www.bilibili.com/video/BV1xx411c7mD?p=1").value == "https://www.bilibili.com/video/BV1xx411c7mD", "Part one canonical contract")
  let bili = try url("https://www.bilibili.com/video/BV1xx411c7mD/?p=2&share=tracking")
  check(bili.value == "https://www.bilibili.com/video/BV1xx411c7mD?p=2", "Bilibili part retained")
  let localized = try url("https://www.bilibili.com/zh-Hant/video/BV1BM411G7TU/?p=2&share=x")
  check(localized.value == "https://www.bilibili.com/zh-Hant/video/BV1BM411G7TU?p=2", "Localized Bilibili source retained")
  let englishBili = try url("https://www.bilibili.com/en/video/BV1xx411c7mD/?p=2&spm_id_from=synthetic")
  check(englishBili.value == "https://www.bilibili.com/en/video/BV1xx411c7mD?p=2", "English Bilibili source and part retained without tracking")
  rejects { _ = try url("https://www.bilibili.com/arbitrary/video/BV1BM411G7TU") }
  for bad in ["http://youtu.be/abcdefghijk", "https://localhost/x", "https://youtube.com.evil.example/watch?v=abcdefghijk", "https://u:p@youtube.com/watch?v=abcdefghijk", "https://www.youtube.com/playlist?list=abc", "https://www.youtube.com/watch?v=abcdefghijk&list=abc", "https://b23.tv/a", "javascript:alert(1)", "https://www.youtube.com:999/watch?v=abcdefghijk"] { rejects { _ = try url(bad) } }
  rejects { _ = try ReaderMediaRequest(schemaVersion: 2, kind: "url", value: request.value).validated() }
  let root = FileManager.default.temporaryDirectory.appendingPathComponent("MediaTests-" + UUID().uuidString)
  try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
  defer { try? FileManager.default.removeItem(at: root) }
  let media = root.appendingPathComponent("sample.wav")
  try Data([1,2,3]).write(to: media)
  _ = try ReaderMediaRequest(schemaVersion: 1, kind: "file", value: media.path).validated()
  rejects { _ = try ReaderMediaRequest(schemaVersion: 1, kind: "file", value: root.path).validated() }
  let oversized = root.appendingPathComponent("oversized.wav")
  _ = FileManager.default.createFile(atPath: oversized.path, contents: nil)
  let handle = try FileHandle(forWritingTo: oversized); try handle.truncate(atOffset: 512 * 1024 * 1024 + 1); try handle.close()
  rejects { _ = try ReaderMediaRequest(schemaVersion: 1, kind: "file", value: oversized.path).validated() }
  let link = root.appendingPathComponent("link.wav"); try FileManager.default.createSymbolicLink(at: link, withDestinationURL: media)
  rejects { _ = try ReaderMediaRequest(schemaVersion: 1, kind: "file", value: link.path).validated() }
  func transcript(_ segments: [ReaderTranscript.Segment], source: String? = request.value) -> ReaderTranscript {
   ReaderTranscript(schemaVersion: 1, title: "Example", sourceURL: source, language: "en", method: "captions", segments: segments)
  }
  let good = transcript([.init(start: 12.5, end: 15.5, text: "Binary search."), .init(start: 40, end: 43, text: "二分查找。")])
  let capture = try good.capture(for: request)
  let doc = try ReaderDocument(capture: capture)
  check(capture.kind == .transcript && doc.passages.count == 2, "Transcript scope and passages")
  check(doc.passages[0].text == "[00:00:12–00:00:16] Binary search.", "Deterministic timing")
  check(ReaderMediaTimestamp.link(for: doc.passages[0], in: doc)?.absoluteString == request.value + "&t=12", "YouTube seek link")
  let bd = try ReaderDocument(capture: transcript(good.segments, source: bili.value).capture(for: bili))
  check(ReaderMediaTimestamp.link(for: bd.passages[1], in: bd)?.absoluteString == bili.value + "&t=40", "Bilibili part and seek")
  let localizedDocument = try ReaderDocument(capture: transcript(good.segments, source: localized.value).capture(for: localized))
  check(ReaderMediaTimestamp.link(for: localizedDocument.passages[1], in: localizedDocument)?.absoluteString == localized.value + "&t=40", "Localized timestamp source retained")
  let englishDocument = try ReaderDocument(capture: transcript(good.segments, source: englishBili.value).capture(for: englishBili))
  check(ReaderMediaTimestamp.link(for: englishDocument.passages[1], in: englishDocument)?.absoluteString == englishBili.value + "&t=40", "English Bilibili timestamp source retained")
  let local = try ReaderDocument(capture: transcript(good.segments, source: nil).capture(for: .init(schemaVersion: 1, kind: "file", value: media.path)))
  check(ReaderMediaTimestamp.link(for: local.passages[0], in: local) == nil, "No fake local seek link")
  let invalidSegments: [[ReaderTranscript.Segment]] = [[], [.init(start: -1, end: 2, text: "x")], [.init(start: 2, end: 1, text: "x")], [.init(start: .nan, end: 2, text: "x")], [.init(start: 0, end: 7201, text: "x")], [.init(start: 0, end: 2, text: " ")], [.init(start: 3, end: 4, text: "x"), .init(start: 1, end: 2, text: "y")], [.init(start: 0, end: 2, text: String(repeating: "界", count: 26667))]]
  for segments in invalidSegments { rejects { _ = try transcript(segments).capture(for: request) } }
  rejects { _ = try transcript(good.segments, source: "https://www.youtube.com/watch?v=00000000000").capture(for: request) }
  try transcriptFormattingTests(request: request)
  print("PASS media request, transcript limits, Unicode, scope and source timestamp mapping")
  try await processTests(request: request, good: good, root: root)
 }
 static func transcriptFormattingTests(request: ReaderMediaRequest) throws {
  func capture(_ segments: [ReaderTranscript.Segment]) throws -> ReaderCapture {
   try ReaderTranscript(schemaVersion: 1, title: " Synthetic ", sourceURL: request.value, language: "zh", method: "captions", segments: segments).capture(for: request)
  }
  func rejected(_ segments: [ReaderTranscript.Segment], containing message: String) {
   do { _ = try capture(segments); fatalError("Expected transcript rejection: \(message)") }
   catch { check(error.localizedDescription.contains(message), "Expected \(message), got \(error)") }
  }
  let defaultCapture = try capture([
   .init(start: 0.5, end: 8.2, text: " First\n words "),
   .init(start: 3, end: 4, text: "overlap"),
   .init(start: 13.2, end: 14, text: "five second gap"),
   .init(start: 19.1, end: 20, text: "new passage"),
   .init(start: 20, end: 50, text: "thirty second boundary")
  ])
  check(defaultCapture.text == "[00:00:00–00:00:14] First words overlap five second gap\n\n[00:00:19–00:00:20] new passage\n\n[00:00:20–00:00:50] thirty second boundary", "Normal grouping, gap, maximum end and rounded timestamps remain unchanged")
  let largeCue = String(repeating: "界", count: 220)
  check(try capture([.init(start: 0, end: 1, text: largeCue), .init(start: 1, end: 2, text: "tail")]).text == "[00:00:00–00:00:01] \(largeCue)\n\n[00:00:01–00:00:02] tail", "A cue larger than the normal passage target is never split or lost")
  let boundaryText = String(repeating: "b", count: 590) + " " + String(repeating: "c", count: 9)
  check(try capture([.init(start: 0, end: 1, text: String(repeating: "b", count: 590)), .init(start: 1, end: 2, text: String(repeating: "c", count: 9)), .init(start: 2, end: 3, text: "tail")]).text == "[00:00:00–00:00:02] \(boundaryText)\n\n[00:00:02–00:00:03] tail", "Normal grouping preserves the exact 600-byte content boundary")
  let largestFittingCue = String(repeating: "界", count: 26659) + "a"
  let exactLimit = try capture([.init(start: 0, end: 1, text: largestFittingCue)])
  check(exactLimit.text.utf8.count == 80_000 && exactLimit.text.hasSuffix(largestFittingCue), "A whole cue beyond every grouping target may fit exactly at the rendered byte limit")
  func dense(_ characters: Int) -> [ReaderTranscript.Segment] {
   (0..<725).map { index in
    let start = Double(index * 6 + (index >= 400 ? 12 : 0)) + 0.25
    return .init(start: start, end: start + 1.5, text: String(format: "cue%04d ", index) + String(repeating: "界", count: characters) + "!")
   }
  }
  let nearLimit = dense(32)
  // 76,125 raw bytes fit at ten cues per passage; 78,300 need twenty.
  for (segments, passageCount, firstEnd, gapPassage) in [(nearLimit, 73, "00:00:56", 40), (dense(33), 37, "00:01:56", 20)] {
   let result = try capture(segments)
   let document = try ReaderDocument(capture: result)
   check(result.text.utf8.count <= ReaderCapture.maximumTextBytes, "Fallback stays within rendered UTF-8 limit")
   check(document.passages.count == passageCount, "Use the first fitting bounded passage size")
   let recovered = document.passages.map { String($0.text.components(separatedBy: "] ")[1]) }.joined(separator: " ")
   check(recovered == segments.map(\.text).joined(separator: " "), "Every Unicode word and cue stays in order through regrouping")
   check(document.passages[0].text.hasPrefix("[00:00:00–\(firstEnd)] "), "Fallback passage timing covers all its cues")
   check(document.passages[gapPassage].text.hasPrefix("[00:40:12–"), "Fallback retains gaps over five seconds")
   check(result.title == "Synthetic · captions" && result.sourceURL == request.value, "Fallback retains transcript attribution")
   check(ReaderMediaTimestamp.link(for: document.passages[gapPassage], in: document)?.absoluteString == request.value + "&t=2412", "Regrouped timestamps keep canonical seek links")
  }
  rejected(nearLimit + [.init(start: .nan, end: 4400, text: "invalid tail")], containing: "timestamps are invalid")
  rejected(nearLimit + [.init(start: 0, end: 1, text: "out of order tail")], containing: "timestamps are invalid")
  rejected(nearLimit + [.init(start: 4400, end: 4401, text: " \n\t ")], containing: "transcript is empty")
  rejected(nearLimit + [.init(start: 4400, end: 4401, text: String(repeating: " ", count: 4000) + "word")], containing: "Choose shorter media")
  rejected([.init(start: 0, end: 1, text: String(repeating: "界", count: 26667))], containing: "Choose shorter media")
  rejected([.init(start: 0, end: 1, text: "word" + String(repeating: " ", count: 80_000))], containing: "Choose shorter media")
  rejected([.init(start: 0, end: 1, text: String(repeating: "界", count: 26666))], containing: "Choose shorter media")
  let separated = (0..<1000).map { ReaderTranscript.Segment(start: Double($0 * 7), end: Double($0 * 7 + 1), text: String(repeating: "x", count: 60)) }
  rejected(separated, containing: "Choose shorter media")
  rejected(Array(repeating: .init(start: 0, end: 1, text: "x"), count: 20_001), containing: "invalid transcript")
  print("PASS lossless bounded transcript formatting, first-fitting passages, raw and rendered UTF-8 limits, full-tail validation")
 }
 static func processTests(request: ReaderMediaRequest, good: ReaderTranscript, root: URL) async throws {
  setenv("OPENAI_API_KEY", "synthetic-do-not-forward", 1)
  defer { unsetenv("OPENAI_API_KEY") }
  let payload = try JSONEncoder().encode(good)
  let payloadFile = root.appendingPathComponent("payload.json"); try payload.write(to: payloadFile)
  func fixture(_ mode: String) throws -> URL {
   let file = root.appendingPathComponent(mode)
   let script = """
   #!/usr/bin/python3
   import json, os, pathlib, signal, subprocess, sys, time
   args = sys.argv
   request = json.load(open(args[args.index('--request')+1]))
   assert request['kind'] == 'url'
   assert os.environ.get('OPENAI_API_KEY') is None
   root = pathlib.Path(__file__).parent
   mode = pathlib.Path(__file__).name
   output = pathlib.Path(args[args.index('--output')+1])
   children = []
   if mode in ['sleep','orphan']:
       children = [subprocess.Popen([sys.executable, '-c', 'import signal,time; signal.signal(signal.SIGTERM,signal.SIG_IGN); time.sleep(60)']) for _ in range(24)]
   (root / ('trace-' + mode)).write_text(json.dumps({'pid':os.getpid(),'children':[child.pid for child in children],'cwd':os.getcwd()}))
   if mode=='failure': output.write_text('{"error":"access_unavailable"}'); sys.exit(3)
   if mode=='sleep': time.sleep(60)
   if mode=='flood': sys.stdout.write('x'*300000); sys.stdout.flush(); time.sleep(60)
   if mode=='missing': sys.exit(0)
   if mode=='symlink': output.symlink_to(root/'payload.json'); sys.exit(0)
   output.write_bytes(b'x' * 1048577 if mode=='oversized' else b'bad' if mode=='malformed' else (root/'payload.json').read_bytes())
   """
   try script.write(to: file, atomically: true, encoding: .utf8)
   try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
   return file
  }
  func adapter(_ mode: String) throws -> ReaderMediaProcess {
   ReaderMediaProcess(pythonURL: try fixture(mode), workerURL: root.appendingPathComponent("worker.py"), runtimeURL: root, timeout: mode == "sleep" ? 0.7 : 3)
  }
  func cleaned(_ mode: String) throws {
   let data = try Data(contentsOf: root.appendingPathComponent("trace-"+mode))
   let trace = try JSONSerialization.jsonObject(with: data) as! [String:Any]
   check(!FileManager.default.fileExists(atPath: trace["cwd"] as! String), "Media temp cleanup: \(mode)")
   let pid = Int32((trace["pid"] as! NSNumber).intValue)
   check(kill(pid, 0) == -1 && errno == ESRCH, "Worker reaped: \(mode)")
   for child in trace["children"] as! [NSNumber] {
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, child.int32Value]
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    let inspected = sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0
    let absent = kill(child.int32Value, 0) == -1 && errno == ESRCH
    // launchd owns orphan zombies; they cannot execute or access the temp directory.
    let zombie = inspected && size == MemoryLayout<kinfo_proc>.stride && Int32(info.kp_proc.p_stat) == SZOMB
    check(absent || zombie, "Child stopped before read returns: \(mode)")
   }
  }
  for mode in ["success", "orphan"] { let result = try await adapter(mode).read(request); check(result.kind == .transcript, "Fake worker result"); try cleaned(mode) }
  for mode in ["failure", "sleep", "flood", "missing", "symlink", "oversized", "malformed"] {
   do { _ = try await adapter(mode).read(request); fatalError("Expected worker failure: \(mode)") }
   catch let error as ReaderError { if mode == "failure" { check(error.code == "access_unavailable", "Typed access failure") } }
   catch {}
   try cleaned(mode)
  }
  let neverStarted = Task { () -> ReaderCapture in
   withUnsafeCurrentTask { $0?.cancel() }
   return try await adapter("never-started").read(request)
  }
  do { _ = try await neverStarted.value; fatalError("Expected prelaunch cancellation") } catch is CancellationError {}
  check(!FileManager.default.fileExists(atPath: root.appendingPathComponent("trace-never-started").path), "Cancelled work never launches")
  let active = try adapter("sleep")
  let task = Task { try await active.read(request) }
  try await Task.sleep(nanoseconds: 250_000_000); task.cancel()
  do { _ = try await task.value; fatalError("Expected cancellation") } catch is CancellationError {} catch { fatalError("Wrong cancellation error: \(error)") }
  try cleaned("sleep")
  print("PASS media worker output validation, timeout, cancellation, process groups and temporary cleanup")
 }
}
