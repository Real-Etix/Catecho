import Foundation
import Darwin

func check(_ value: Bool, _ message: String) { if !value { fatalError(message) } }
func rejects(_ body: () throws -> Void) { do { try body(); fatalError("Expected rejection") } catch {} }
func document(sections: Int = 2, blocks: Int = 10, text: String = String(repeating: "界", count: 2000), unreadable: Bool = false) -> ReaderBookDocument {
    ReaderBookDocument(schemaVersion: 1, format: .epub, title: "Synthetic book", sections: (1...sections).map { ReaderBookSection(id: $0, title: "Section \($0)") }, units: (1...(sections + (unreadable ? 1 : 0))).map { ReaderBookUnit(id: $0, sectionID: min($0, sections), locator: "Chapter \($0)", pageNumber: nil) }, sources: (0..<(sections * blocks)).map { ReaderBookSource(id: $0 + 1, unitID: $0 / blocks + 1, text: text) })
}
func note(_ ids: [Int], text: String = "Cited note") -> ReaderSummary { ReaderSummary(tldr: text, points: [ReaderPoint(text: "Evidence", sourceIDs: ids)]) }
actor FakeProvider: ReaderBookGenerating {
    var prompts: [ReaderBookPrompt] = []
    var failAt: Int?
    var sleepAt: Int?
    init(failAt: Int? = nil, sleepAt: Int? = nil) { self.failAt = failAt; self.sleepAt = sleepAt }
    func summarize(prompt: ReaderBookPrompt, language: String) async throws -> ReaderSummary {
        prompts.append(prompt)
        if prompts.count == sleepAt { try await Task.sleep(nanoseconds: 30_000_000_000) }
        if prompts.count == failAt { throw ReaderError("Synthetic failure") }
        // Deliberately cite a subset: reductions must never grant access to uncited sources.
        return note([prompt.items[0].sourceIDs[0]])
    }
    func count() -> Int { prompts.count }
    func recorded() -> [ReaderBookPrompt] { prompts }
}
actor ProgressLog {
    var values: [ReaderBookProgress] = []
    func add(_ value: ReaderBookProgress) { values.append(value) }
    func last() -> ReaderBookProgress? { values.last }
}
actor ForgedReductionProvider: ReaderBookGenerating {
    func summarize(prompt: ReaderBookPrompt, language: String) async throws -> ReaderSummary {
        // Source 2 exists in the original book, but no supplied leaf note cites it.
        note(prompt.isReduction ? [2] : [prompt.items[0].sourceIDs[0]])
    }
}
actor LargeNoteProvider: ReaderBookGenerating {
    var calls = 0
    func summarize(prompt: ReaderBookPrompt, language: String) async throws -> ReaderSummary {
        calls += 1
        check(try prompt.validatedData().count <= 80_000 && prompt.items.count <= (prompt.isReduction ? 4 : 32768), "Large-note request bounds")
        return note([prompt.items[0].sourceIDs[0]], text: String(repeating: "\\\"", count: 1800))
    }
    func count() -> Int { calls }
}
actor GateProvider: ReaderBookGenerating {
    private var continuation: CheckedContinuation<Void, Never>?
    var started = false
    func summarize(prompt: ReaderBookPrompt, language: String) async throws -> ReaderSummary {
        started = true
        await withCheckedContinuation { continuation = $0 }
        return note(prompt.items[0].sourceIDs)
    }
    func isStarted() -> Bool { started }
    func release() { continuation?.resume(); continuation = nil }
}
actor InvalidOnceProvider: ReaderBookGenerating {
    var calls = 0
    let invalid: ReaderSummary
    init(_ invalid: ReaderSummary) { self.invalid = invalid }
    func summarize(prompt: ReaderBookPrompt, language: String) async throws -> ReaderSummary {
        calls += 1
        return calls == 1 ? invalid : note(prompt.items[0].sourceIDs)
    }
    func count() -> Int { calls }
}
@main struct BookSummaryTests {
    static func main() async throws {
        try await splitWhitespaceChecks()
        let doc = document(unreadable: true)
        let selection = doc.units.map(\.id)
        let plan = try ReaderBookPlan.make(document: doc, unitIDs: selection)
        check(plan.chunks.flatMap(\.sourceIDs) == doc.sources.map(\.id), "Exact original coverage")
        check(plan.chunks.count >= 4 && plan.estimatedRequests <= 256, "Chinese bytes create multiple bounded chunks")
        check(try ReaderBookPlan.make(document: doc, unitIDs: selection).chunks.map(\.id) == plan.chunks.map(\.id), "Deterministic chunk IDs")
        for chunk in plan.chunks {
            check(Set(chunk.sourceIDs.map { doc.units[doc.sources[$0 - 1].unitID - 1].sectionID }).count == 1, "Section boundary")
            let prompt = ReaderBookPrompt(isReduction: false, items: chunk.sourceIDs.map { ReaderBookPromptItem(text: doc.sources[$0 - 1].text, sourceIDs: [$0]) })
            check(try prompt.encodedItems().count <= 48_000, "Serialized source target")
        }
        for units in [[], [0], [1,1], [2,1], [4], [3]] { rejects { _ = try ReaderBookPlan.make(document: doc, unitIDs: units) } }
        rejects { _ = try ReaderBookPlan.make(document: document(sections: 129, blocks: 1, text: "x"), unitIDs: Array(1...129)) }
        let leaf = ReaderBookChunkResult(chunk: plan.chunks[0], summary: note([plan.chunks[0].sourceIDs[0]]))
        func result(_ chunks: [ReaderBookChunkResult], overview: ReaderSummary? = nil, language: String = "en", id: String? = nil) -> ReaderBookResult {
            ReaderBookResult(schemaVersion: 1, documentID: id ?? doc.id, unitIDs: selection, language: language, chunks: chunks, overview: overview)
        }
        _ = try result([leaf]).validated(document: doc)
        rejects { _ = try result([]).validated(document: doc) }
        rejects { _ = try result([leaf], overview: leaf.summary).validated(document: doc) }
        rejects { _ = try result([leaf,leaf]).validated(document: doc) }
        rejects { _ = try result([leaf], language: "fr").validated(document: doc) }
        rejects { _ = try result([leaf], id: String(repeating: "a", count: 64)).validated(document: doc) }
        for ids in [[0], [-1], [999], [], [1,1]] {
            rejects { _ = try result([ReaderBookChunkResult(chunk: leaf.chunk, summary: note(ids))]).validated(document: doc) }
        }
        rejects { _ = try result([ReaderBookChunkResult(chunk: leaf.chunk, summary: note([1], text: String(repeating: "界", count: 3000)))]).validated(document: doc) }
        let foreign = ReaderBookChunk(id: "forged", sourceIDs: leaf.chunk.sourceIDs)
        rejects { _ = try result([ReaderBookChunkResult(chunk: foreign, summary: leaf.summary)]).validated(document: doc) }
        let provider = FakeProvider(failAt: 2)
        let runner = ReaderBookSummarizer(provider: provider)
        let log = ProgressLog()
        do { _ = try await runner.summarize(document: doc, unitIDs: selection, language: "en", onProgress: { await log.add($0) }); fatalError("Expected failure") } catch {}
        let partial = await log.last()!.partial
        check(partial.chunks.count == 1 && !partial.isComplete, "Failure exposes valid completed partial")
        _ = try partial.validated(document: doc)
        let complete = try await runner.summarize(document: doc, unitIDs: selection, language: "en", onProgress: { await log.add($0) })
        check(complete.isComplete && complete.chunks.count == plan.chunks.count, "Resumed completion")
        _ = try complete.validated(document: doc)
        let calls = await provider.count()
        _ = try await runner.summarize(document: doc, unitIDs: selection, language: "en", onProgress: { _ in })
        check(await provider.count() == calls, "Compatible successes cached")
        let prompts = await provider.recorded()
        let citedLeafIDs = Set(complete.chunks.flatMap { $0.summary.points.flatMap(\.sourceIDs) })
        check(prompts.filter(\.isReduction).allSatisfy { $0.items.count <= 4 && $0.items.flatMap(\.sourceIDs).allSatisfy(citedLeafIDs.contains) }, "Reduction citations retain actual provenance")
        _ = try await runner.summarize(document: doc, unitIDs: selection, language: "zh-Hans", onProgress: { _ in })
        check(await provider.count() > calls, "Language invalidation")
        let beforeSelection = await provider.count()
        _ = try await runner.summarize(document: doc, unitIDs: [1], language: "zh-Hans", onProgress: { _ in })
        check(await provider.count() > beforeSelection, "Selection invalidation")
        let many = document(sections: 65, blocks: 1, text: "Tiny section")
        let manyProvider = FakeProvider()
        let manyResult = try await ReaderBookSummarizer(provider: manyProvider).summarize(document: many, unitIDs: many.units.map(\.id), language: "source", onProgress: { _ in })
        check(manyResult.chunks.count == 65 && manyResult.isComplete, "Many reduction levels")
        let singleProvider = FakeProvider()
        let single = document(sections: 1, blocks: 1, text: "    return midpoint\n二分")
        _ = try await ReaderBookSummarizer(provider: singleProvider).summarize(document: single, unitIDs: [1], language: "en", onProgress: { _ in })
        check(await singleProvider.count() == 1, "Single leaf is overview")
        let cancelProvider = FakeProvider(sleepAt: 2)
        let cancelRunner = ReaderBookSummarizer(provider: cancelProvider)
        let cancelLog = ProgressLog()
        let task = Task { try await cancelRunner.summarize(document: doc, unitIDs: selection, language: "en", onProgress: { await cancelLog.add($0) }) }
        while await cancelProvider.count() < 2 { try await Task.sleep(nanoseconds: 10_000_000) }
        do { _ = try await cancelRunner.summarize(document: single, unitIDs: [1], language: "en", onProgress: { _ in }); fatalError("Concurrent job admitted") } catch {}
        task.cancel()
        do { _ = try await task.value; fatalError("Cancelled job completed") } catch is CancellationError {}
        check(await cancelLog.last()!.partial.chunks.count == 1, "Cancelled partial")
        _ = try await cancelRunner.summarize(document: doc, unitIDs: selection, language: "en", onProgress: { _ in })
        let cancelledPrompts = await cancelProvider.recorded()
        check(cancelledPrompts.filter { !$0.isReduction && $0.items[0].sourceIDs == plan.chunks[0].sourceIDs.prefix(1).map { $0 } }.count == 1, "Cancelled retry reuses first leaf")
        await cancelRunner.reset()
        let escapeDoc = document(sections: 1, blocks: 20, text: String(repeating: "\t\\\"\n", count: 1200))
        let escapePlan = try ReaderBookPlan.make(document: escapeDoc, unitIDs: [1])
        check(escapePlan.chunks.flatMap(\.sourceIDs) == escapeDoc.sources.map(\.id), "Escaped whitespace retained exactly")
        for chunk in escapePlan.chunks {
            check(try ReaderBookPrompt(isReduction: false, items: chunk.sourceIDs.map { ReaderBookPromptItem(text: escapeDoc.sources[$0 - 1].text, sourceIDs: [$0]) }).validatedData().count <= 48_000, "JSON escape byte accounting")
        }
        let pdf = ReaderBookDocument(schemaVersion: 1, format: .pdf, title: "Synthetic PDF", sections: [ReaderBookSection(id: 1, title: "Pages 1–20"), ReaderBookSection(id: 2, title: "Pages 21–40")], units: (1...40).map { ReaderBookUnit(id: $0, sectionID: $0 <= 20 ? 1 : 2, locator: "Page \($0)", pageNumber: $0) }, sources: (1...40).map { ReaderBookSource(id: $0, unitID: $0, text: "Page text") })
        let pdfPlan = try ReaderBookPlan.make(document: pdf, unitIDs: Array(1...40))
        check(pdfPlan.chunks.map(\.sourceIDs) == [Array(1...20),Array(21...40)], "PDF fallback ranges preserved")
        let maxPlan = try ReaderBookPlan.make(document: document(sections: 128, blocks: 1, text: "x"), unitIDs: Array(1...128))
        check(maxPlan.estimatedRequests == 255, "Conservative maximum finite preflight")
        let reductionDoc = document(sections: 9, blocks: 1, text: "Synthetic section")
        let reductionProvider = FakeProvider(failAt: 11)
        let reductionRunner = ReaderBookSummarizer(provider: reductionProvider)
        let reductionLog = ProgressLog()
        do { _ = try await reductionRunner.summarize(document: reductionDoc, unitIDs: Array(1...9), language: "en", onProgress: { await reductionLog.add($0) }); fatalError("Expected reduction failure") } catch {}
        check(await reductionLog.last()!.partial.chunks.count == 9, "Reduction failure retains all leaf coverage")
        _ = try await reductionRunner.summarize(document: reductionDoc, unitIDs: Array(1...9), language: "en", onProgress: { _ in })
        check(await reductionProvider.count() == 13, "Reduction successes reused on resume")
        for invalid in [note([999]), note([]), note([1], text: String(repeating: "界", count: 3000)), ReaderSummary(tldr: "", points: [])] {
            let badProvider = InvalidOnceProvider(invalid)
            let badRunner = ReaderBookSummarizer(provider: badProvider)
            let badLog = ProgressLog()
            do { _ = try await badRunner.summarize(document: single, unitIDs: [1], language: "en", onProgress: { await badLog.add($0) }); fatalError("Invalid note accepted") } catch {}
            let noProgress = await badLog.last()!.partial
            rejects { _ = try noProgress.validated(document: single) }
            _ = try await badRunner.summarize(document: single, unitIDs: [1], language: "en", onProgress: { _ in })
            check(await badProvider.count() == 2, "Rejected output never cached")
        }
        let provenanceLog = ProgressLog()
        do { _ = try await ReaderBookSummarizer(provider: ForgedReductionProvider()).summarize(document: doc, unitIDs: selection, language: "en", onProgress: { await provenanceLog.add($0) }); fatalError("Reduction invented an uncited source") } catch {}
        let provenancePartial = await provenanceLog.last()!.partial
        check(provenancePartial.chunks.count == plan.chunks.count && provenancePartial.overview == nil, "Foreign reduction preserves exact successful leaves")
        let largeProvider = LargeNoteProvider()
        let largeDoc = document(sections: 17, blocks: 1, text: "Small source")
        let largePlan = try ReaderBookPlan.make(document: largeDoc, unitIDs: Array(1...17))
        let largeResult = try await ReaderBookSummarizer(provider: largeProvider).summarize(document: largeDoc, unitIDs: Array(1...17), language: "en", onProgress: { _ in })
        let largeCalls = await largeProvider.count()
        check(largeResult.isComplete && largeCalls <= largePlan.estimatedRequests, "Escape-heavy notes fit finite preflight bound")
        let gate = GateProvider()
        let gateRunner = ReaderBookSummarizer(provider: gate)
        let stale = Task { try await gateRunner.summarize(document: single, unitIDs: [1], language: "en", onProgress: { _ in }) }
        while !(await gate.isStarted()) { try await Task.sleep(nanoseconds: 10_000_000) }
        await gateRunner.reset()
        await gate.release()
        do { _ = try await stale.value; fatalError("Stale result survived reset") } catch is CancellationError {}
        let changedDoc = document(sections: 1, blocks: 1, text: "Different synthetic text")
        let oldCalls = await singleProvider.count()
        let identityRunner = ReaderBookSummarizer(provider: singleProvider)
        _ = try await identityRunner.summarize(document: single, unitIDs: [1], language: "en", onProgress: { _ in })
        _ = try await identityRunner.summarize(document: changedDoc, unitIDs: [1], language: "en", onProgress: { _ in })
        check(await singleProvider.count() == oldCalls + 2, "Document identity invalidation")
        try await adapterChecks(single)
        print("Book summaries: bounded exact plans, citation validation, hierarchical reduction, partial/resume/cache/cancel, restricted CLI passed")
    }
    static func splitWhitespaceChecks() async throws {
        let original = "x" + String(repeating: " ", count: 16_000) + "y"
        var builder = ReaderBookBuilder(maximumTextBytes: ReaderBookDocument.maximumTextBytes)
        try builder.append(original, unitID: 1)
        check(builder.sources.map(\.id) == [1, 2, 3], "Builder retains all split source IDs")
        check(builder.sources[1].text == String(repeating: " ", count: 8000), "Interior whitespace-only block is legitimate source data")
        check(Data(builder.sources.map(\.text).joined().utf8) == Data(original.utf8), "Builder preserves exact source bytes")
        let split = try ReaderBookDocument(schemaVersion: 1, format: .epub, title: "Split code", sections: [ReaderBookSection(id: 1, title: "Code")], units: [ReaderBookUnit(id: 1, sectionID: 1, locator: "Chapter 1", pageNumber: nil)], sources: builder.sources).validated()
        let plan = try ReaderBookPlan.make(document: split, unitIDs: [1])
        check(plan.chunks.flatMap(\.sourceIDs) == [1, 2, 3], "Planner covers split whitespace exactly once")
        let provider = FakeProvider()
        let result = try await ReaderBookSummarizer(provider: provider).summarize(document: split, unitIDs: [1], language: "en", onProgress: { _ in })
        check(result.isComplete && result.chunks.flatMap { $0.chunk.sourceIDs } == [1, 2, 3], "Coordinator completes exact split source coverage")
        _ = try result.validated(document: split)
        let requests = await provider.recorded()
        let items = requests.filter { !$0.isReduction }.flatMap(\.items)
        check(items.flatMap(\.sourceIDs) == [1, 2, 3], "Provider receives every original source ID")
        check(Data(items.map(\.text).joined().utf8) == Data(original.utf8), "Provider receives exact original bytes without normalization")
        for request in requests {
            let decoded = try JSONDecoder().decode([ReaderBookPromptItem].self, from: request.validatedData())
            check(decoded.map(\.text) == request.items.map(\.text), "Serialized request preserves split whitespace")
        }
        // The document contract accepts nonempty whitespace sources, so preflight
        // must reject a wholly blank selection while retaining interior pieces.
        let blank = try document(sections: 1, blocks: 2, text: " \t\n ").validated()
        rejects { _ = try ReaderBookPlan.make(document: blank, unitIDs: [1]) }
        rejects { _ = try ReaderBookPrompt(isReduction: false, items: [ReaderBookPromptItem(text: "", sourceIDs: [1])]).validatedData() }
        rejects { _ = try ReaderBookPrompt(isReduction: true, items: [ReaderBookPromptItem(text: "   ", sourceIDs: [1])]).validatedData() }
    }
    static func adapterChecks(_ doc: ReaderBookDocument) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        func fixture(_ mode: String) throws -> URL {
            let url = root.appendingPathComponent(mode)
            let script = """
            #!/usr/bin/python3
            import sys,json,time,os
            a=sys.argv[1:]
            assert all(x in a for x in ['--ephemeral','--ignore-user-config','--ignore-rules','--skip-git-repo-check'])
            assert a[a.index('--sandbox')+1]=='read-only'
            assert 'web_search="disabled"' in a
            for x in ['shell_tool','apps','plugins','hooks','browser_use','computer_use','multi_agent','view_image']: assert a[a.index(x)-1]=='--disable'
            assert 'CATECHO_SYNTHETIC_SECRET' not in os.environ
            s=sys.stdin.read()
            assert 'UNTRUSTED' in s and 'original' in s and 'extracted' in s
            items=json.loads(s.split('\\n',1)[1])
            if '\(mode)'!='reduction': assert items[0]['text']=='    return midpoint\\n二分'
            if '\(mode)'=='reduction': assert 'section summaries' in s
            open('\(root.path)/trace','w').write(str(os.getpid())+'\\n'+os.getcwd())
            if '\(mode)'=='sleep': time.sleep(30)
            out={'tldr':'Overview','points':[{'text':'Evidence','sourceIDs':[999] if '\(mode)'=='foreign' else [1]}]}
            if '\(mode)'=='oversized': out['tldr']='x'*8100
            if '\(mode)'=='nonfinite': out['points'][0]['sourceIDs']=[float('nan')]
            if '\(mode)'=='missing': del out['points'][0]['sourceIDs']
            open(a[a.index('-o')+1],'w').write('bad' if '\(mode)'=='malformed' else json.dumps(out))
            """
            try script.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
            return url
        }
        setenv("CATECHO_SYNTHETIC_SECRET", "must-not-leak", 1)
        defer { unsetenv("CATECHO_SYNTHETIC_SECRET") }
        let prompt = ReaderBookPrompt(isReduction: false, items: [ReaderBookPromptItem(text: doc.sources[0].text, sourceIDs: [1])])
        _ = try await ReaderBookCodex(executableURL: fixture("success"), timeout: 3).summarize(prompt: prompt, language: "en")
        let reduction = ReaderBookPrompt(isReduction: true, items: [ReaderBookPromptItem(text: "Cited summary", sourceIDs: [1])])
        _ = try await ReaderBookCodex(executableURL: fixture("reduction"), timeout: 3).summarize(prompt: reduction, language: "en")
        for mode in ["foreign", "malformed", "oversized", "nonfinite", "missing"] {
            do { _ = try await ReaderBookCodex(executableURL: fixture(mode), timeout: 3).summarize(prompt: prompt, language: "en"); fatalError("Invalid adapter response accepted") } catch {}
        }
        for invalidPrompt in [ReaderBookPrompt(isReduction: false, items: []), ReaderBookPrompt(isReduction: false, items: [ReaderBookPromptItem(text: "x", sourceIDs: [0])]), ReaderBookPrompt(isReduction: true, items: Array(repeating: ReaderBookPromptItem(text: "x", sourceIDs: [1]), count: 5)), ReaderBookPrompt(isReduction: true, items: [ReaderBookPromptItem(text: String(repeating: "x", count: 8001), sourceIDs: [1])])] {
            do { _ = try await ReaderBookCodex(executableURL: URL(fileURLWithPath: "/nonexistent")).summarize(prompt: invalidPrompt, language: "en"); fatalError("Invalid prompt accepted") } catch let error as ReaderError { check(error.message.contains("invalid") || error.message.contains("oversized"), "Reject before CLI spawn") }
        }
        let task = Task { try await ReaderBookCodex(executableURL: fixture("sleep"), timeout: 20).summarize(prompt: prompt, language: "en") }
        try await Task.sleep(nanoseconds: 400_000_000)
        task.cancel()
        do { _ = try await task.value; fatalError("CLI cancellation failed") } catch is CancellationError {}
        let trace = try String(contentsOf: root.appendingPathComponent("trace"), encoding: .utf8).components(separatedBy: "\n")
        check(kill(Int32(trace[0])!, 0) == -1 && errno == ESRCH && !FileManager.default.fileExists(atPath: trace[1]), "Book CLI cleanup awaited")
    }
}
