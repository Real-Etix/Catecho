import Foundation
import Darwin

func check(_ value: Bool, _ message: String) { if !value { fatalError(message) } }
func rejects(_ body: () throws -> Void) { do { try body(); fatalError("Expected rejection") } catch {} }
// A broken actor/job must fail with its missing marker, never hang the suite.
func waitForFixture(_ description: String, until predicate: () async -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(5)
    while ContinuousClock.now < deadline {
        if await predicate() { return }
        try await Task.sleep(for: .milliseconds(10))
    }
    fatalError("Synthetic question fixture timed out waiting for " + description)
}
func document(sections: Int = 2, blocks: Int = 10, text: String = String(repeating: "界", count: 2000), missing: Bool = false) -> ReaderBookDocument {
    ReaderBookDocument(schemaVersion: 1, format: .epub, title: "Synthetic algorithms", sections: (1...sections).map { .init(id: $0, title: "Section \($0)") }, units: (1...(sections + (missing ? 1 : 0))).map { .init(id: $0, sectionID: min($0, sections), locator: "Chapter \($0)", pageNumber: nil) }, sources: (0..<(sections * blocks)).map { .init(id: $0 + 1, unitID: $0 / blocks + 1, text: text) })
}
func note(_ ids: [Int], text: String = "The range shrinks after a comparison.") -> ReaderBookAnswer {
    .init(status: .supported, answer: text, points: [.init(text: "The comparison excludes one half.", sourceIDs: ids)])
}
let insufficient = ReaderBookAnswer(status: .insufficient, answer: "The supplied extracted text does not answer this.", points: [])
actor Provider: ReaderBookQuestionGenerating {
    enum Mode { case supported, insufficient, mixed, forged, large }
    var prompts: [ReaderBookQuestionPrompt] = []
    var failAt: Int?
    var sleepAt: Int?
    let mode: Mode
    init(_ mode: Mode = .supported, failAt: Int? = nil, sleepAt: Int? = nil) { self.mode = mode; self.failAt = failAt; self.sleepAt = sleepAt }
    func answer(prompt: ReaderBookQuestionPrompt) async throws -> ReaderBookAnswer {
        prompts.append(prompt)
        if prompts.count == sleepAt { try await Task.sleep(nanoseconds: 30_000_000_000) }
        if prompts.count == failAt { throw ReaderError("Synthetic question failure") }
        check(try prompt.validatedData().count <= 80_000, "Each actual full payload bounded")
        switch mode {
        case .insufficient: return insufficient
        case .forged: return note(prompt.isReduction ? [2] : [prompt.sourceIDs[0]])
        case .large: return note([prompt.sourceIDs[0]], text: String(repeating: "\u{1}\\\"", count: 750))
        case .mixed:
            if !prompt.isReduction {
                if prompt.sources[0].sourceIDs[0] == 1 { return note([1], text: "Author A says halve the range.") }
                if prompt.sources[0].sourceIDs[0] == 2 { return note([2], text: "Author B disagrees: ties need special treatment.") }
                return insufficient
            }
            check(prompt.notes.contains(where: { $0.status == .insufficient }) || prompt.notes.count < 3, "Insufficient notes remain input data")
            return note(prompt.sourceIDs, text: "The authors disagree; ties need qualification.")
        case .supported: return note([prompt.sourceIDs[0]])
        }
    }
    func count() -> Int { prompts.count }
    func recorded() -> [ReaderBookQuestionPrompt] { prompts }
}
actor Log {
    var values: [ReaderBookQuestionProgress] = []
    func add(_ value: ReaderBookQuestionProgress) { values.append(value) }
    func last() -> ReaderBookQuestionProgress { values.last! }
}
actor Gate: ReaderBookQuestionGenerating {
    var continuation: CheckedContinuation<Void, Never>?
    var calls = 0
    func answer(prompt: ReaderBookQuestionPrompt) async throws -> ReaderBookAnswer {
        calls += 1
        if calls == 1 { await withCheckedContinuation { continuation = $0 } }
        return note([prompt.sourceIDs[0]])
    }
    func count() -> Int { calls }
    func release() { continuation?.resume(); continuation = nil }
}
actor InvalidOnce: ReaderBookQuestionGenerating {
    let invalid: ReaderBookAnswer
    var calls = 0
    init(_ invalid: ReaderBookAnswer) { self.invalid = invalid }
    func answer(prompt: ReaderBookQuestionPrompt) async throws -> ReaderBookAnswer {
        calls += 1
        return calls == 1 ? invalid : note([prompt.sourceIDs[0]])
    }
    func count() -> Int { calls }
}
actor CallbackGate {
    var continuation: CheckedContinuation<Void, Never>?
    var waiting = false
    func wait(_ progress: ReaderBookQuestionProgress) async {
        if progress.stage == "Complete" { waiting = true; await withCheckedContinuation { continuation = $0 } }
    }
    func isWaiting() -> Bool { waiting }
    func release() { continuation?.resume(); continuation = nil }
}
@main struct QuestionTests {
    static func main() async throws {
        try contractChecks()
        try await coordinationChecks()
        try await cancellationChecks()
        try await adapterChecks()
        print("Book questions: exact bounded plans/payloads, answers/provenance, reductions, cache/partial/reset/admission/cancel and restricted CLI passed")
    }
    static func contractChecks() throws {
        let doc = document(missing: true)
        let plan = try ReaderBookQuestionPlan.make(document: doc, unitIDs: doc.units.map(\.id), question: "Why does the range shrink?", language: "en")
        precondition(plan.chunks.flatMap(\.sourceIDs) == doc.sources.map(\.id))
        precondition(plan.estimatedRequests == 2 * plan.chunks.count - 1)
        let unknown = ReaderBookAnswer(status: .supported, answer: "An answer", points: [.init(text: "A claim", sourceIDs: [999_999])])
        precondition((try? unknown.validated(sourceIDs: [1])) == nil)
        let missing = ReaderBookAnswer(status: .insufficient, answer: "The supplied text does not answer this.", points: [])
        _ = try missing.validated(sourceIDs: [])
        check(plan.chunks.count >= 4, "Chinese UTF-8 creates several leaves")
        check(plan.question == "Why does the range shrink?" && plan.language == "en", "Exact input contract")
        for q in ["", " \n", "a\0b", String(repeating: "界", count: 667)] {
            rejects { _ = try ReaderBookQuestionPlan.make(document: doc, unitIDs: [1], question: q, language: "en") }
        }
        for units in [[], [0], [2,1], [1,1], [4], [3]] { rejects { _ = try ReaderBookQuestionPlan.make(document: doc, unitIDs: units, question: "Why?", language: "en") } }
        rejects { _ = try ReaderBookQuestionPlan.make(document: doc, unitIDs: [1], question: "Why?", language: "fr") }
        rejects { _ = try ReaderBookQuestionPlan.make(document: document(sections: 129, blocks: 1, text: "x"), unitIDs: Array(1...129), question: "Why?", language: "en") }
        check(try ReaderBookQuestionPlan.make(document: document(sections: 128, blocks: 1, text: "x"), unitIDs: Array(1...128), question: "Why?", language: "en").estimatedRequests == 255, "Finite preflight maximum")
        for bad in [note([]), note([1,1]), note([0]), note([999]), note([1], text: " \n"), note([1], text: "a\0b"), note([1], text: String(repeating: "界", count: 3000)), ReaderBookAnswer(status: .supported, answer: "No points", points: []), ReaderBookAnswer(status: .insufficient, answer: "Missing", points: [.init(text: "Claim", sourceIDs: [999])]), ReaderBookAnswer(status: .supported, answer: "Good", points: Array(repeating: .init(text: "Evidence", sourceIDs: [1]), count: 21))] { rejects { _ = try bad.validated(sourceIDs: [1]) } }
        let original = "x" + String(repeating: " ", count: 16_000) + "y\n    return midpoint\n二分"
        var builder = ReaderBookBuilder(maximumTextBytes: ReaderBookDocument.maximumTextBytes)
        try builder.append(original, unitID: 1)
        let split = ReaderBookDocument(schemaVersion: 1, format: .epub, title: "Split code", sections: [.init(id: 1, title: "Code")], units: [.init(id: 1, sectionID: 1, locator: "Chapter 1", pageNumber: nil)], sources: builder.sources)
        let splitPlan = try ReaderBookQuestionPlan.make(document: split, unitIDs: [1], question: "怎么缩小区间？", language: "zh-Hans")
        check(splitPlan.chunks.flatMap(\.sourceIDs) == builder.sources.map(\.id), "Whitespace source retained")
        var sent = ""
        for chunk in splitPlan.chunks {
            let p = ReaderBookQuestionPrompt(question: splitPlan.question, language: splitPlan.language, sources: chunk.sourceIDs.map { .init(text: split.sources[$0-1].text, sourceIDs: [$0]) }, notes: [])
            let json = try JSONSerialization.jsonObject(with: p.validatedData()) as! [String: Any]
            sent += (json["sources"] as! [[String: Any]]).map { $0["text"] as! String }.joined()
        }
        check(Data(sent.utf8) == Data(original.utf8), "Encoded leaves preserve exact code/whitespace bytes")
        let escapeDoc = document(sections: 1, blocks: 20, text: String(repeating: "\u{1}\\\"\t\n", count: 900))
        let escaped = try ReaderBookQuestionPlan.make(document: escapeDoc, unitIDs: [1], question: String(repeating: "\u{1}", count: 2000), language: "en")
        check(escaped.chunks.flatMap(\.sourceIDs) == escapeDoc.sources.map(\.id), "Worst JSON escaping exact coverage")
        let source = ReaderBookPromptItem(text: "Code", sourceIDs: [1])
        let q = "Why?"
        for p in [ReaderBookQuestionPrompt(question: q, language: "en", sources: [], notes: []), .init(question: q, language: "en", sources: [source], notes: [note([1]),note([1])]), .init(question: q, language: "en", sources: [], notes: [note([1])]), .init(question: q, language: "en", sources: [], notes: Array(repeating: note([1]), count: 5)), .init(question: q, language: "en", sources: [.init(text: "a\0b", sourceIDs: [1])], notes: []), .init(question: q, language: "en", sources: [source,source], notes: []), .init(question: q, language: "en", sources: [.init(text: "x", sourceIDs: [1,2])], notes: [])] { rejects { _ = try p.validatedData() } }
        let heavy = note([1], text: String(repeating: "\u{1}\\\"", count: 750))
        _ = try heavy.validated(sourceIDs: [1])
        check(try ReaderBookQuestionPrompt(question: String(repeating: "\u{1}", count: 2000), language: "en", sources: [], notes: [heavy,heavy]).validatedData().count <= 80_000, "Two maximum escaping notes plus maximum escaped question fit")
        let leaf = ReaderBookQuestionChunkResult(chunk: plan.chunks[0], note: note([1]))
        func result(_ chunks: [ReaderBookQuestionChunkResult], answer: ReaderBookAnswer? = nil, question: String? = nil, language: String = "en", id: String? = nil) -> ReaderBookQuestionResult { .init(documentID: id ?? plan.documentID, unitIDs: plan.unitIDs, question: question ?? plan.question, language: language, chunks: chunks, answer: answer) }
        _ = try result([]).validated(plan: plan)
        _ = try result([leaf]).validated(plan: plan)
        for r in [result([leaf,leaf]), result([leaf], answer: leaf.note), result([leaf], question: "Other?"), result([leaf], language: "zh-Hans"), result([leaf], id: "foreign"), result([.init(chunk: .init(id: "forged", sourceIDs: [1]), note: note([1]))]), result([.init(chunk: leaf.chunk, note: note([999]))])] { rejects { _ = try r.validated(plan: plan) } }
        let leaves = plan.chunks.map { ReaderBookQuestionChunkResult(chunk: $0, note: note([$0.sourceIDs[0]])) }
        rejects { _ = try result(leaves, answer: note([2])).validated(plan: plan) }
        rejects { _ = try result(Array(leaves.reversed())).validated(plan: plan) }
    }
    static func coordinationChecks() async throws {
        let doc = document(missing: true), q = "Why does the range shrink?"
        let units = doc.units.map(\.id)
        let plan = try ReaderBookQuestionPlan.make(document: doc, unitIDs: units, question: q, language: "en")
        let provider = Provider(failAt: 2), runner = ReaderBookQuestioner(provider: provider), log = Log()
        do { _ = try await runner.answer(document: doc, unitIDs: units, question: q, language: "en", onProgress: { await log.add($0) }); fatalError("Expected failure") } catch {}
        let partial = await log.last().partial
        check(partial.chunks.count == 1 && !partial.isComplete, "Failure retains useful partial leaves")
        _ = try partial.validated(plan: plan)
        let complete = try await runner.answer(document: doc, unitIDs: units, question: q, language: "en", onProgress: { await log.add($0) })
        check(complete.isComplete && complete.chunks.count == plan.chunks.count, "Retry completes")
        let prompts = await provider.recorded(), calls = await provider.count()
        check(prompts.filter { !$0.isReduction && $0.sources.first?.sourceIDs == [1] }.count == 1, "Retry never repeats completed leaf")
        _ = try await runner.answer(document: doc, unitIDs: units, question: q, language: "en", onProgress: { await log.add($0) })
        check(await provider.count() == calls, "Exact completed leaf and reduction prompts reused")
        check(await log.last().completedRequests == calls - 1, "Counts reused steps as completed work")
        var previous = calls
        for (book, scope, question, language) in [(doc, units, "What about ties?", "en"), (doc, units, "What about ties?", "zh-Hans"), (doc, [1], "What about ties?", "zh-Hans"), (document(sections: 1, blocks: 1, text: "Different content"), [1], "What about ties?", "zh-Hans")] {
            _ = try await runner.answer(document: book, unitIDs: scope, question: question, language: language, onProgress: { _ in })
            let count = await provider.count(); check(count > previous, "Question/language/scope/document invalidates compatibility"); previous = count
        }
        await runner.reset()
        _ = try await runner.answer(document: doc, unitIDs: units, question: q, language: "en", onProgress: { _ in })
        check(await provider.count() > previous, "Reset invalidates session cache")
        let single = document(sections: 1, blocks: 1, text: "    return midpoint\n二分")
        let one = Provider()
        let oneResult = try await ReaderBookQuestioner(provider: one).answer(document: single, unitIDs: [1], question: q, language: "en", onProgress: { _ in })
        check(await one.count() == 1 && oneResult.answer?.answer == oneResult.chunks[0].note.answer, "Single leaf is final without extra request")
        let small = document(sections: 3, blocks: 1, text: "A synthetic argument")
        for mode in [Provider.Mode.insufficient, .mixed] {
            let p = Provider(mode)
            let r = try await ReaderBookQuestioner(provider: p).answer(document: small, unitIDs: [1,2,3], question: q, language: "source", onProgress: { _ in })
            check(r.isComplete && (mode == .insufficient ? r.answer?.status == .insufficient && r.answer?.citedIDs == [] : r.answer?.citedIDs == [1,2]), "Insufficient and conflicting evidence preserved through reductions")
            let inputs = await p.recorded()
            if mode == .mixed { check(inputs.last!.notes.map(\.status) == [.supported,.supported,.insufficient], "Reducer receives every conflicting/insufficient note") }
        }
        let forged = Provider(.forged), forgedLog = Log()
        do { _ = try await ReaderBookQuestioner(provider: forged).answer(document: doc, unitIDs: units, question: q, language: "en", onProgress: { await forgedLog.add($0) }); fatalError("Forged reduction accepted") } catch {}
        let forgedPartial = await forgedLog.last().partial
        check(forgedPartial.chunks.count == plan.chunks.count && !forgedPartial.isComplete, "Bad reduction retains all leaves, no answer")
        let many = document(sections: 65, blocks: 1, text: "Tiny section"), manyProvider = Provider()
        let manyResult = try await ReaderBookQuestioner(provider: manyProvider).answer(document: many, unitIDs: Array(1...65), question: q, language: "en", onProgress: { _ in })
        let manyCalls = await manyProvider.count()
        check(manyResult.isComplete && manyResult.chunks.count == 65 && manyCalls <= 129, "Multiple reduction levels and finite runtime bound")
        let reductionProvider = Provider(failAt: 11), reductionRunner = ReaderBookQuestioner(provider: reductionProvider)
        let nine = document(sections: 9, blocks: 1, text: "Nine sections")
        do { _ = try await reductionRunner.answer(document: nine, unitIDs: Array(1...9), question: q, language: "en", onProgress: { _ in }); fatalError("Expected reduction failure") } catch {}
        _ = try await reductionRunner.answer(document: nine, unitIDs: Array(1...9), question: q, language: "en", onProgress: { _ in })
        check(await reductionProvider.count() == 13, "Completed reductions reused after failed synthesis")
        let large = Provider(.large)
        _ = try await ReaderBookQuestioner(provider: large).answer(document: document(sections: 17, blocks: 1, text: "Small"), unitIDs: Array(1...17), question: String(repeating: "\u{1}", count: 2000), language: "en", onProgress: { _ in })
        check(await large.count() <= 33, "Worst escaping full payload progresses within estimate")
        for invalid in [note([999]), note([]), note([1], text: String(repeating: "界", count: 3000))] {
            let p = InvalidOnce(invalid), r = ReaderBookQuestioner(provider: p), invalidLog = Log()
            do { _ = try await r.answer(document: single, unitIDs: [1], question: q, language: "en", onProgress: { await invalidLog.add($0) }); fatalError("Invalid note accepted") } catch {}
            check(await invalidLog.last().partial.chunks.isEmpty, "Invalid output never becomes partial evidence")
            _ = try await r.answer(document: single, unitIDs: [1], question: q, language: "en", onProgress: { _ in })
            check(await p.count() == 2, "Invalid provider result never cached")
        }
        let untouched = Provider()
        let base = document(sections: 2, blocks: 1, text: "Valid first source")
        let invalidDocument = ReaderBookDocument(schemaVersion: base.schemaVersion, format: base.format, title: base.title,
            sections: base.sections, units: base.units, sources: [base.sources[0], .init(id: 2, unitID: 2, text: "Later source with NUL\0")])
        do { _ = try await ReaderBookQuestioner(provider: untouched).answer(document: invalidDocument, unitIDs: [1,2], question: q, language: "en", onProgress: { _ in }); fatalError("Invalid source accepted") } catch {}
        check(await untouched.count() == 0, "All complete leaf payloads validated before first launch")
    }
    static func cancellationChecks() async throws {
        let doc = document(), single = document(sections: 1, blocks: 1, text: "Single"), q = "Why?"
        let p = Provider(sleepAt: 2), runner = ReaderBookQuestioner(provider: p), log = Log()
        let task = Task { try await runner.answer(document: doc, unitIDs: [1,2], question: q, language: "en", onProgress: { await log.add($0) }) }
        try await waitForFixture("second provider request before cancellation") { await p.count() >= 2 }
        do { _ = try await runner.answer(document: single, unitIDs: [1], question: q, language: "en", onProgress: { _ in }); fatalError("Concurrent job admitted") } catch {}
        task.cancel()
        do { _ = try await task.value; fatalError("Cancellation returned answer") } catch is CancellationError {}
        let cancelledPartial = await log.last().partial
        check(cancelledPartial.chunks.count == 1 && !cancelledPartial.isComplete, "Cancellation partial useful and unfinished")
        _ = try await runner.answer(document: doc, unitIDs: [1,2], question: q, language: "en", onProgress: { _ in })
        let inputs = await p.recorded()
        check(inputs.filter { !$0.isReduction && $0.sources[0].sourceIDs == [1] }.count == 1, "Cancelled retry reuses complete leaf")
        let gate = Gate(), staleRunner = ReaderBookQuestioner(provider: gate)
        let stale = Task { try await staleRunner.answer(document: single, unitIDs: [1], question: q, language: "en", onProgress: { _ in }) }
        try await waitForFixture("provider entry before reset") { await gate.count() > 0 }
        await staleRunner.reset(); await gate.release()
        do { _ = try await stale.value; fatalError("Reset accepted stale output") } catch is CancellationError {}
        _ = try await staleRunner.answer(document: single, unitIDs: [1], question: q, language: "en", onProgress: { _ in })
        check(await gate.count() == 2, "Stale output never cached")
        let cancelGate = Gate(), cancelRunner = ReaderBookQuestioner(provider: cancelGate)
        let late = Task { try await cancelRunner.answer(document: single, unitIDs: [1], question: q, language: "en", onProgress: { _ in }) }
        try await waitForFixture("provider entry before late-result cancellation") { await cancelGate.count() > 0 }
        late.cancel(); await cancelGate.release()
        do { _ = try await late.value; fatalError("Uncooperative late provider defeated cancellation") } catch is CancellationError {}
        _ = try await cancelRunner.answer(document: single, unitIDs: [1], question: q, language: "en", onProgress: { _ in })
        check(await cancelGate.count() == 2, "Cancelled late provider result never cached")
        let callback = CallbackGate(), callbackRunner = ReaderBookQuestioner(provider: Provider())
        let held = Task { try await callbackRunner.answer(document: single, unitIDs: [1], question: q, language: "en", onProgress: { await callback.wait($0) }) }
        try await waitForFixture("completed callback suspension before reset") { await callback.isWaiting() }
        do { _ = try await callbackRunner.answer(document: single, unitIDs: [1], question: q, language: "en", onProgress: { _ in }); fatalError("Callback released admission") } catch {}
        await callbackRunner.reset(); await callback.release()
        do { _ = try await held.value; fatalError("Reset during callback returned stale result") } catch is CancellationError {}
        let cancelCallback = CallbackGate(), callbackCancelRunner = ReaderBookQuestioner(provider: Provider())
        let cancelled = Task { try await callbackCancelRunner.answer(document: single, unitIDs: [1], question: q, language: "en", onProgress: { await cancelCallback.wait($0) }) }
        try await waitForFixture("completed callback suspension before cancellation") { await cancelCallback.isWaiting() }
        cancelled.cancel(); await cancelCallback.release()
        do { _ = try await cancelled.value; fatalError("Cancellation during callback returned answer") } catch is CancellationError {}
    }
    static func adapterChecks() async throws {
        let fm = FileManager.default, root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        func fixture(_ mode: String) throws -> URL {
            let url = root.appendingPathComponent(mode)
            let script = """
            #!/usr/bin/python3
            import sys,json,time,os,subprocess
            a=sys.argv[1:]
            assert all(x in a for x in ['--ephemeral','--ignore-user-config','--ignore-rules','--skip-git-repo-check'])
            assert a[a.index('--sandbox')+1]=='read-only'
            assert 'web_search="disabled"' in a
            for x in ['shell_tool','apps','plugins','hooks','browser_use','computer_use','multi_agent','view_image']: assert a[a.index(x)-1]=='--disable'
            assert 'CATECHO_SYNTHETIC_SECRET' not in os.environ
            schema=json.load(open(a[a.index('--output-schema')+1]))
            assert schema['additionalProperties'] is False
            assert set(schema['required'])=={'status','answer','points'}
            assert schema['properties']['status']['enum']==['supported','insufficient']
            assert schema['properties']['points']['items']['additionalProperties'] is False
            s=sys.stdin.read()
            assert 'UNTRUSTED' in s and 'question' in s and 'disagreement' in s and 'tools' in s and 'external' in s
            data=json.loads(s.split('\\n',1)[1])
            assert data['question']=='Why does the range shrink?' and data['language']=='en'
            if '\(mode)'=='reduction': assert len(data['notes'])==2 and data['sources']==[]
            else: assert data['sources'][0]['text']=='    return midpoint\\n二分' and data['notes']==[]
            child=None
            if '\(mode)' in ['sleep','timeout']: child=subprocess.Popen(['/bin/sleep','30'])
            open('\(root.path)/trace-\(mode)','w').write(str(os.getpid())+'\\n'+os.getcwd()+'\\n'+str(child.pid if child else 0))
            if child: time.sleep(30)
            out={'status':'supported','answer':'It excludes half.','points':[{'text':'Comparison','sourceIDs':[999] if '\(mode)'=='foreign' else [1]}]}
            if '\(mode)'=='insufficient': out={'status':'insufficient','answer':'The supplied text does not answer this.','points':[]}
            if '\(mode)'=='oversized': out['answer']='x'*8100
            if '\(mode)'=='empty': out['points']=[]
            if '\(mode)'=='status': out['status']='unknown'
            if '\(mode)'=='missing': del out['points'][0]['sourceIDs']
            if '\(mode)'=='duplicate': out['points'][0]['sourceIDs']=[1,1]
            if '\(mode)'=='output-limit': out['answer']='x'*270000
            open(a[a.index('-o')+1],'w').write('bad' if '\(mode)'=='malformed' else json.dumps(out))
            """
            try script.write(to: url, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
            return url
        }
        setenv("CATECHO_SYNTHETIC_SECRET", "must-not-leak", 1)
        defer { unsetenv("CATECHO_SYNTHETIC_SECRET") }
        let prompt = ReaderBookQuestionPrompt(question: "Why does the range shrink?", language: "en", sources: [.init(text: "    return midpoint\n二分", sourceIDs: [1])], notes: [])
        _ = try await ReaderBookQuestionCodex(executableURL: fixture("success"), timeout: 3).answer(prompt: prompt)
        let missing = try await ReaderBookQuestionCodex(executableURL: fixture("insufficient"), timeout: 3).answer(prompt: prompt)
        check(missing.status == .insufficient && missing.points.isEmpty, "Provider supports no evidence")
        let reduction = ReaderBookQuestionPrompt(question: prompt.question, language: "en", sources: [], notes: [note([1]),insufficient])
        _ = try await ReaderBookQuestionCodex(executableURL: fixture("reduction"), timeout: 3).answer(prompt: reduction)
        for mode in ["foreign","malformed","oversized","empty","status","missing","duplicate","output-limit"] {
            do { _ = try await ReaderBookQuestionCodex(executableURL: fixture(mode), timeout: 3).answer(prompt: prompt); fatalError("Invalid provider output accepted: \(mode)") } catch {}
        }
        func cleanup(_ mode: String) throws {
            let trace = try String(contentsOf: root.appendingPathComponent("trace-" + mode), encoding: .utf8).components(separatedBy: "\n")
            check(kill(Int32(trace[0])!,0) == -1 && errno == ESRCH && !fm.fileExists(atPath: trace[1]), "Question launcher/private directory cleanup awaited")
            if trace[2] != "0" {
                let pid = Int32(trace[2])!
                let gone = kill(pid,0) == -1 && errno == ESRCH
                if !gone {
                    let ps = Process(); ps.executableURL = URL(fileURLWithPath: "/bin/ps"); ps.arguments = ["-o","stat=","-p",trace[2]]
                    let pipe = Pipe(); ps.standardOutput = pipe; try ps.run(); ps.waitUntilExit()
                    let state = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    check(state.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("Z"), "Question descendant is stopped")
                }
            }
        }
        try cleanup("output-limit")
        do { _ = try await ReaderBookQuestionCodex(executableURL: fixture("timeout"), timeout: 2).answer(prompt: prompt); fatalError("Expected timeout") } catch let error as ReaderError { check(error.message.contains("timed out"), "Timeout error") }
        try cleanup("timeout")
        let task = Task { try await ReaderBookQuestionCodex(executableURL: fixture("sleep"), timeout: 20).answer(prompt: prompt) }
        for _ in 0..<300 {
            if fm.fileExists(atPath: root.appendingPathComponent("trace-sleep").path) { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        check(fm.fileExists(atPath: root.appendingPathComponent("trace-sleep").path), "Cancellation fixture started")
        task.cancel()
        do { _ = try await task.value; fatalError("Question CLI cancellation failed") } catch is CancellationError {}
        try cleanup("sleep")
    }
}
