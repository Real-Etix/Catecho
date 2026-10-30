import Foundation
import Darwin

func check(_ value: Bool, _ message: String) { if !value { fatalError(message) } }
func rejects(_ message: String, _ body: () throws -> Void) {
    do { try body(); fatalError("Expected rejection: \(message)") } catch {}
}

@main struct ReaderTranslationTests {
    static func main() async throws {
        func selection(_ text: String, title: String = "Fixture", url: String? = nil) -> ReaderTranslationSelection {
            ReaderTranslationSelection(kind: .selection, title: title, text: text, sourceURL: url)
        }
        for text in ["", " \t\r\n", "bad\0text", String(repeating: "界", count: 4001), String(repeating: "\r\n", count: 6000) + "x"] {
            rejects("selection bounds/empty/NUL") { _ = try selection(text).validated() }
        }
        _ = try selection(String(repeating: "界", count: 4000)).validated()
        _ = try selection(String(repeating: "a", count: 11996) + "🦉").validated()
        rejects("Unicode byte boundary") { _ = try selection(String(repeating: "a", count: 11997) + "🦉").validated() }
        _ = try selection("x", title: String(repeating: "é", count: 256)).validated()
        for title in ["bad\0title", String(repeating: "é", count: 257)] {
            rejects("title validation") { _ = try selection("x", title: title).validated() }
        }
        for url in ["file:///tmp/x", "https://", "https://a b", "https://user:secret@example.test", "https://user@example.test", "https://example.test/\0", "https://example.test/" + String(repeating: "a", count: 4096)] {
            rejects("source URL validation") { _ = try selection("x", url: url).validated() }
        }
        _ = try selection("x", url: "https://example.test/article?q=1").validated()
        _ = try selection("x", url: "https://example.test/" + String(repeating: "a", count: 4096 - "https://example.test/".utf8.count)).validated()
        let copied = try ReaderTranslationSelection(kind: .clipboard, title: "", text: "  copied\n", sourceURL: nil).validated()
        check(copied.kind == .clipboard && copied.text == "  copied\n" && copied.title.isEmpty, "Clipboard scope and absent title preserved")
        let normalized = try selection(" \r\nA sorted range.\r\n \t\r\n    mid = (lo + hi) / 2\r\n\r\n第二段。\r").validated()
        let document = try ReaderTranslationDocument(selection: normalized)
        check(document.selection.text == " \nA sorted range.\n \t\n    mid = (lo + hi) / 2\n\n第二段。\n", "Only line endings normalize")
        check(document.blocks.map(\.text) == [" \nA sorted range.\n \t\n", "    mid = (lo + hi) / 2\n\n", "第二段。\n"], "Separators and indentation preserved in ordered paragraphs")
        check(Array(document.blocks.map(\.text).joined().utf8) == Array(document.selection.text.utf8), "Every normalized source byte retained")
        check(document.blocks.map(\.id) == [1,2,3], "Stable 1-based IDs")
        let long = try ReaderTranslationDocument(selection: selection(String(repeating: "x", count: 12000)))
        check(long.blocks.count == 1, "Long paragraph is not chunked")
        for text in ["\n\n A\n\n\n", " A\n    \n\tB\n", "👩🏽‍💻\n\n第二段", "a\nline\n"] {
            let doc = try ReaderTranslationDocument(selection: selection(text))
            check(Array(doc.blocks.map(\.text).joined().utf8) == Array(text.utf8), "Source round trip")
            check(doc.blocks.allSatisfy { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }, "No whitespace-only blocks")
        }
        let request = ReaderTranslationRequest(type: "translation-request", schemaVersion: 1, selection: normalized)
        let decoded = try ReaderTranslationRequest.decode(data: JSONEncoder().encode(request))
        check(decoded.selection.text == normalized.text, "Typed request round trip")
        for (type, version) in [("capture", 1), ("translation-request", 2), ("translation-request\0", 1)] {
            rejects("request discriminator/version") { _ = try ReaderTranslationRequest(type: type, schemaVersion: version, selection: normalized).validated() }
        }
        rejects("invalid request JSON") { _ = try ReaderTranslationRequest.decode(data: Data("{}".utf8)) }
        rejects("oversized request JSON") { _ = try ReaderTranslationRequest.decode(data: Data(repeating: 32, count: 131073)) }
        rejects("invalid kind") { _ = try ReaderTranslationRequest.decode(data: Data(#"{"type":"translation-request","schemaVersion":1,"selection":{"kind":"page","title":"x","text":"x"}}"#.utf8)) }
        func result(ids: [Int] = [1,2,3], text: String = "译文", meaning: String = "解释", terms: [ReaderTranslationExplanation] = [], structures: [ReaderTranslationExplanation] = [], ambiguity: String = "", examples: [String] = []) -> ReaderTranslationResult {
            ReaderTranslationResult(translations: ids.map { ReaderTranslationPassage(sourceID: $0, text: text) }, meaning: meaning, terms: terms, structures: structures, ambiguity: ambiguity, examples: examples)
        }
        let term = ReaderTranslationExplanation(quote: "sorted range", explanation: "排序区间", sourceIDs: [1])
        _ = try result(terms: [term], examples: ["Generated example: a sorted list."]).validated(document: document)
        for ids in [[], [1,2], [1,2,2], [2,1,3], [1,2,4], [0,2,3]] {
            rejects("exact translation coverage") { _ = try result(ids: ids).validated(document: document) }
        }
        for text in ["", " \n", "bad\0translation"] { rejects("translation text") { _ = try result(text: text).validated(document: document) } }
        for meaning in ["", " \n", "bad\0meaning"] { rejects("meaning") { _ = try result(meaning: meaning).validated(document: document) } }
        for entry in [
            ReaderTranslationExplanation(quote: "invented", explanation: "x", sourceIDs: [1]),
            ReaderTranslationExplanation(quote: "sorted range", explanation: "x", sourceIDs: [2]),
            ReaderTranslationExplanation(quote: "sorted range", explanation: "x", sourceIDs: []),
            ReaderTranslationExplanation(quote: "sorted range", explanation: "x", sourceIDs: [1,1]),
            ReaderTranslationExplanation(quote: "sorted range", explanation: "x", sourceIDs: [1,4]),
            ReaderTranslationExplanation(quote: " ", explanation: "x", sourceIDs: [1]),
            ReaderTranslationExplanation(quote: "sorted range", explanation: "\t", sourceIDs: [1]),
            ReaderTranslationExplanation(quote: "sorted range", explanation: "x\0", sourceIDs: [1])
        ] {
            rejects("term evidence") { _ = try result(terms: [entry]).validated(document: document) }
            rejects("structure evidence") { _ = try result(structures: [entry]).validated(document: document) }
        }
        _ = try result(terms: Array(repeating: term, count: 10), structures: Array(repeating: term, count: 10), examples: Array(repeating: "Generated example", count: 10)).validated(document: document)
        rejects("term count") { _ = try result(terms: Array(repeating: term, count: 11)).validated(document: document) }
        rejects("structure count") { _ = try result(structures: Array(repeating: term, count: 11)).validated(document: document) }
        for examples in [Array(repeating: "x", count: 11), [" "], ["x\0"]] { rejects("examples") { _ = try result(examples: examples).validated(document: document) } }
        rejects("ambiguity NUL") { _ = try result(ambiguity: "x\0").validated(document: document) }
        rejects("encoded size counts escaping") { _ = try result(meaning: String(repeating: "\t", count: 70000)).validated(document: document) }
        rejects("encoded result size") { _ = try result(meaning: String(repeating: "界", count: 44000)).validated(document: document) }
        let overhead = try JSONEncoder().encode(result(meaning: "x")).count - 1
        let maximumMeaning = String(repeating: "x", count: 131072 - overhead)
        _ = try result(meaning: maximumMeaning).validated(document: document)
        rejects("one byte over encoded boundary") { _ = try result(meaning: maximumMeaning + "x").validated(document: document) }
        let adjacentQuote = document.blocks[0].text + document.blocks[1].text
        _ = try result(structures: [ReaderTranslationExplanation(quote: adjacentQuote, explanation: "Context", sourceIDs: [1,2])]).validated(document: document)
        let splicedQuote = document.blocks[0].text + document.blocks[2].text
        rejects("quote cannot splice away uncited blocks") { _ = try result(terms: [ReaderTranslationExplanation(quote: splicedQuote, explanation: "Context", sourceIDs: [1,3])]).validated(document: document) }
        try await providerTests(document: document)
        print("Reader translation: source bytes/limits/envelopes, exact coverage/evidence, restricted one-request provider and cleanup passed")
    }

    static func providerTests(document: ReaderTranslationDocument) async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("TranslationFixture-" + UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: root) }
        let payload = try JSONEncoder().encode(document.blocks)
        try payload.write(to: root.appendingPathComponent("blocks.json"))
        func fixture(_ mode: String) throws -> URL {
            let executable = root.appendingPathComponent(mode)
            let script = """
            #!/usr/bin/python3
            import sys, os, json, time, subprocess, stat
            args = sys.argv[1:]
            root = os.path.dirname(os.path.realpath(sys.argv[0]))
            mode = os.path.basename(sys.argv[0])
            with open(root+'/calls-'+mode, 'a') as f: f.write('call\\n')
            assert args[0] == 'exec'
            for flag in ['--ephemeral', '--skip-git-repo-check', '--ignore-user-config', '--ignore-rules']: assert flag in args
            assert args[args.index('--sandbox')+1] == 'read-only'
            assert 'web_search="disabled"' in args
            for feature in ['shell_tool','apps','plugins','hooks','browser_use','computer_use','multi_agent','view_image']: assert args[args.index(feature)-1] == '--disable'
            assert stat.S_IMODE(os.stat(os.getcwd()).st_mode) == 0o700
            assert args[-1] == '-'
            with open(root+'/trace-'+mode, 'w') as f: f.write(str(os.getpid())+'\\n'+os.getcwd())
            prompt = sys.stdin.read()
            assert len(prompt.encode('utf-8')) < 131072
            instruction, data = prompt.split('\\n', 1)
            assert 'UNTRUSTED' in instruction and 'every' in instruction and 'generated' in instruction and 'ambigu' in instruction
            value = json.loads(data)
            assert value['language'] in ['en','zh-Hans','zh-Hant']
            assert value['blocks'] == json.load(open(root+'/blocks.json'))
            assert set(value) == {'language','blocks'}
            schema = json.load(open(args[args.index('--output-schema')+1]))
            required = ['translations','meaning','terms','structures','ambiguity','examples']
            assert schema['type'] == 'object' and schema['additionalProperties'] == False
            assert set(schema['required']) == set(required) == set(schema['properties'])
            props = schema['properties']
            for key in ['translations','terms','structures']:
                assert props[key]['items']['additionalProperties'] == False
                assert set(props[key]['items']['required']) == set(props[key]['items']['properties'])
            assert props['translations']['items']['properties']['sourceID']['type'] == 'integer'
            def structural_schema(node):
                if isinstance(node, dict):
                    assert not {'minLength','minItems','maxItems','uniqueItems'}.intersection(node), 'Use structural schema; bounds are validated locally'
                    for item in node.values(): structural_schema(item)
                elif isinstance(node, list):
                    for item in node: structural_schema(item)
            structural_schema(schema)
            for key in ['translations','terms','structures','examples']: assert props[key]['type'] == 'array'
            for key in ['meaning','ambiguity']: assert props[key]['type'] == 'string'
            for key in ['terms','structures']:
                ids = props[key]['items']['properties']['sourceIDs']
                assert 'uniqueItems' not in ids, 'strict Structured Outputs rejects sourceIDs.uniqueItems'
                assert ids['type'] == 'array' and ids['items']['type'] == 'integer'
            if mode in ['timeout','cancel','orphan']:
                child = subprocess.Popen([sys.executable, '-c', 'import signal,time; signal.signal(signal.SIGTERM,signal.SIG_IGN); time.sleep(30)'])
                with open(root+'/child-'+mode, 'w') as f: f.write(str(child.pid))
            if mode in ['timeout','cancel']: time.sleep(30)
            if mode == 'failure': sys.exit(7)
            result = {'translations':[{'sourceID': b['id'], 'text':'译文'} for b in value['blocks']], 'meaning':'解释', 'terms':[], 'structures':[], 'ambiguity':'', 'examples':[]}
            if mode == 'unknown': result['translations'][0]['sourceID'] = 999
            if mode in ['duplicate-term-ids','duplicate-structure-ids']:
                key = 'terms' if mode == 'duplicate-term-ids' else 'structures'
                result[key] = [{'quote':value['blocks'][0]['text'], 'explanation':'Duplicate IDs must be rejected locally', 'sourceIDs':[1,1]}]
            if mode == 'oversized': result['meaning'] = 'x'*140000
            if mode == 'fileFlood': result['meaning'] = 'x'*300000
            with open(args[args.index('-o')+1], 'w') as f: f.write('bad' if mode == 'malformed' else json.dumps(result))
            """
            try script.write(to: executable, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
            return executable
        }
        func cleaned(_ mode: String) throws {
            let trace = try String(contentsOf: root.appendingPathComponent("trace-" + mode), encoding: .utf8).components(separatedBy: "\n")
            check(!fm.fileExists(atPath: trace[1]), "Owned temporary directory removed: \(mode)")
            check(kill(Int32(trace[0])!, 0) == -1 && errno == ESRCH, "Launcher stopped: \(mode)")
            if ["timeout", "cancel", "orphan"].contains(mode) {
                let child = try String(contentsOf: root.appendingPathComponent("child-" + mode), encoding: .utf8)
                guard let pid = Int32(child) else { fatalError("Missing descendant PID: \(mode)") }
                var stopped = false
                for _ in 0..<100 {
                    if kill(pid, 0) == -1 && errno == ESRCH { stopped = true; break }
                    usleep(20_000)
                }
                if !stopped { kill(pid, SIGKILL) }
                check(stopped, "Descendant stopped within two seconds: \(mode)")
            }
        }
        let invalid = try fixture("unsupported")
        do { _ = try await ReaderTranslationCodex(executableURL: invalid).translate(document: document, language: "source"); fatalError("Unsupported target accepted") } catch {}
        check(!fm.fileExists(atPath: root.appendingPathComponent("calls-unsupported").path), "Unsupported target rejects before provider launch")
        for language in ["en", "zh-Hans", "zh-Hant"] {
            let mode = "success-" + language
            let translated = try await ReaderTranslationCodex(executableURL: fixture(mode), timeout: 4).translate(document: document, language: language)
            check(translated.translations.count == document.blocks.count, "All blocks translated")
            check(try String(contentsOf: root.appendingPathComponent("calls-" + mode), encoding: .utf8) == "call\n", "Exactly one request")
            try cleaned(mode)
        }
        _ = try await ReaderTranslationCodex(executableURL: fixture("orphan"), timeout: 4).translate(document: document, language: "en")
        try cleaned("orphan")
        for mode in ["failure", "malformed", "unknown", "duplicate-term-ids", "duplicate-structure-ids", "oversized", "fileFlood", "timeout"] {
            do { _ = try await ReaderTranslationCodex(executableURL: fixture(mode), timeout: mode == "timeout" ? 0.8 : 4).translate(document: document, language: "en"); fatalError("Expected provider \(mode) rejection") } catch {}
            try cleaned(mode)
            check(try String(contentsOf: root.appendingPathComponent("calls-" + mode), encoding: .utf8) == "call\n", "No automatic retry: \(mode)")
        }
        let executable = try fixture("cancel")
        let task = Task { try await ReaderTranslationCodex(executableURL: executable, timeout: 10).translate(document: document, language: "en") }
        var started = false
        for _ in 0..<150 {
            if fm.fileExists(atPath: root.appendingPathComponent("child-cancel").path) { started = true; break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        if !started { task.cancel(); _ = try? await task.value }
        check(started, "Cancellation fixture must start within three seconds")
        let cancelledAt = Date()
        task.cancel()
        do { _ = try await task.value; fatalError("Expected cancellation") } catch is CancellationError {} catch { fatalError("Wrong cancellation error: \(error)") }
        check(Date().timeIntervalSince(cancelledAt) < 2, "Cancellation returns after prompt cleanup")
        try cleaned("cancel")
    }
}
