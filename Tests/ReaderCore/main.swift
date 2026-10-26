import Foundation
import Darwin

func check(_ value: Bool, _ message: String) { if !value { fatalError(message) } }
func rejects(_ body: () throws -> Void) { do { try body(); fatalError("Expected rejection") } catch {} }
@main struct ReaderTests {
 static func main() async throws {
  func capture(_ text: String, version: Int = 1, url: String? = nil) -> ReaderCapture { ReaderCapture(schemaVersion: version, kind: .selection, title: " Example ", text: text, sourceURL: url) }
  rejects { _ = try capture(" \n ").validated() }
  rejects { _ = try capture(String(repeating: "界", count: 26_667)).validated() }
  rejects { _ = try capture("x", version: 2).validated() }
  for url in ["file:///tmp/x", "javascript:bad", "https://", "https://a b"] { rejects { _ = try capture("x", url: url).validated() } }
  rejects { _ = try ReaderCapture.decode(data: Data("{\"schemaVersion\":1,\"kind\":\"video\",\"title\":\"x\",\"text\":\"x\"}".utf8)) }
  rejects { _ = try ReaderCapture.decode(data: Data(repeating: 32, count: 262_145)) }
  let doc = try ReaderDocument(capture: capture(" A  👩🏽‍💻\tline.\n\n第二段。 "))
  check(doc.passages.map(\.text) == ["A 👩🏽‍💻 line.", "第二段。"], "Passage order and Unicode")
  check(doc.passages.map(\.id) == [1,2], "Stable IDs")
  _ = try capture(String(repeating: "界", count: 26_666)).validated()
  _ = try capture(String(repeating: "x", count: 80_000)).validated()
  try ReaderSummary(tldr: "Summary", points: [ReaderPoint(text: "Point", sourceIDs: [1])]).validate(document: doc)
  for invalidID in [0, -1] { rejects { try ReaderSummary(tldr: "x", points: [ReaderPoint(text: "x", sourceIDs: [invalidID])]).validate(document: doc) } }
  rejects { try ReaderSummary(tldr: "x", points: Array(repeating: ReaderPoint(text: "x", sourceIDs: [1]), count: 21)).validate(document: doc) }
  rejects { try ReaderSummary(tldr: String(repeating: "x", count: 16_001), points: []).validate(document: doc) }
  for summary in [ReaderSummary(tldr: "", points: []), ReaderSummary(tldr: "x", points: [ReaderPoint(text: "x", sourceIDs: [])]), ReaderSummary(tldr: "x", points: [ReaderPoint(text: "x", sourceIDs: [3])])] { rejects { try summary.validate(document: doc) } }
  rejects { _ = try JSONDecoder().decode(ReaderSummary.self, from: Data("{\"tldr\":7}".utf8)) }
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: root) }
  let oldHome = getenv("CODEX_HOME").map { String(cString: $0) }
  setenv("CODEX_HOME", root.appendingPathComponent("custom-codex-home").path, 1)
  defer { if let oldHome { setenv("CODEX_HOME", oldHome, 1) } else { unsetenv("CODEX_HOME") } }
  func fixture(_ mode: String) throws -> URL {
   let file = root.appendingPathComponent(mode)
   let script = """
   #!/usr/bin/python3
   import sys, os, json, time, subprocess, signal
   args=sys.argv[1:]
   assert '--ignore-user-config' in args and '--ignore-rules' in args
   assert 'web_search="disabled"' in args
   for feature in ['shell_tool','apps','plugins','hooks','browser_use','computer_use','multi_agent','view_image']: assert args[args.index(feature)-1]=='--disable'
   assert args[args.index('--sandbox')+1]=='read-only'
   assert os.getcwd().startswith('/private/var/') or 'Temporary' in os.getcwd() or '/tmp/' in os.getcwd()
   data=sys.stdin.read()
   assert 'UNTRUSTED' in data and '第二段' in data
   mode='\(mode)'
   assert os.environ.get('CODEX_HOME')=='\(root.path)/custom-codex-home'
   child=None
   if mode in ['sleep','flood','fileFlood','orphan']:
       child=subprocess.Popen([sys.executable,'-c','import signal,time; signal.signal(signal.SIGTERM,signal.SIG_IGN); time.sleep(60)'])
       open('\(root.path)/child-'+mode,'w').write(str(child.pid))
   open('\(root.path)/trace-'+mode,'w').write(str(os.getpid())+'\\n'+os.getcwd())
   if mode=='failure': sys.exit(7)
   if mode=='sleep': time.sleep(30)
   if mode=='fileFlood':
       open(args[args.index('-o')+1],'w').write('x'*300000); time.sleep(30)
   if mode=='flood':
       sys.stdout.write('x'*300000); sys.stdout.flush(); time.sleep(30)
   out=args[args.index('-o')+1]
   open(out,'w').write('bad' if mode=='malformed' else json.dumps({'tldr':'Summary','points':[{'text':'Point','sourceIDs':[1]}]}))
   """
   try script.write(to: file, atomically: true, encoding: .utf8)
   try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
   return file
  }
  func cleaned(_ mode: String) throws {
   let trace = try String(contentsOf: root.appendingPathComponent("trace-" + mode), encoding: .utf8).components(separatedBy: "\n")
   check(!FileManager.default.fileExists(atPath: trace[1]), "Temporary directory removed for \(mode)")
   check(kill(Int32(trace[0])!, 0) == -1 && errno == ESRCH, "Launcher process stopped for \(mode)")
   if let child = try? String(contentsOf: root.appendingPathComponent("child-" + mode), encoding: .utf8), let pid = Int32(child) {
    var stopped = false
    for _ in 0..<100 { if kill(pid, 0) == -1 && errno == ESRCH { stopped = true; break }; usleep(20_000) }
    if !stopped { kill(pid, SIGKILL) }
    check(stopped, "Descendant stopped for \(mode)")
   }
  }
  let success = try await ReaderCodex(executableURL: fixture("success"), timeout: 3).summarize(document: doc, language: "en")
  check(success.tldr == "Summary", "Fake success")
  try cleaned("success")
  _ = try await ReaderCodex(executableURL: fixture("orphan"), timeout: 3).summarize(document: doc, language: "en")
  try cleaned("orphan")
  _ = try await ReaderCodex(executableURL: fixture("success"), timeout: 3).summarize(document: doc, language: "source")
  for mode in ["failure", "malformed", "sleep", "flood", "fileFlood"] {
   do { _ = try await ReaderCodex(executableURL: fixture(mode), timeout: ["sleep", "flood", "fileFlood"].contains(mode) ? 1 : 3).summarize(document: doc, language: "en"); fatalError("Expected \(mode) failure") } catch {}
   try cleaned(mode)
  }
  let executable = try fixture("sleep")
  let task = Task { try await ReaderCodex(executableURL: executable, timeout: 20).summarize(document: doc, language: "en") }
  try await Task.sleep(nanoseconds: 800_000_000)
  let start = Date(); task.cancel()
  do { _ = try await task.value; fatalError("Expected cancellation") } catch is CancellationError {} catch { fatalError("Wrong cancellation: \(error)") }
  try cleaned("sleep")
  check(Date().timeIntervalSince(start) < 2, "Cancellation must stop promptly")
  print("Reader core: input, Unicode, citations, fake CLI success/failure/malformed/timeout/output limit/cancellation passed")
 }
}
