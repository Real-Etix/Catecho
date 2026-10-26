import Foundation

actor FakeReader: ReaderSummarizing {
    var calls: [(String, CheckedContinuation<ReaderSummary, Error>)] = []
    func summarize(document: ReaderDocument, language: String) async throws -> ReaderSummary {
        try await withCheckedThrowingContinuation { calls.append((language, $0)) }
    }
    func count() -> Int { calls.count }
    func language(_ index: Int) -> String { calls[index].0 }
    func finish(_ index: Int, error: Bool = false) {
        if error { calls[index].1.resume(throwing: ReaderError("Synthetic failure")) }
        else { calls[index].1.resume(returning: ReaderSummary(tldr: "Summary \(index)", points: [ReaderPoint(text: "Point", sourceIDs: [1])])) }
    }
}
@main struct Tests {
    @MainActor static func main() async throws {
        let fake = FakeReader(), model = ReaderModel(provider: FakeReader())
        let capture = ReaderCapture(schemaVersion: 1, kind: .selection, title: "Fixture", text: "Synthetic passage.", sourceURL: nil)
        let tested = ReaderModel(provider: fake)
        tested.accept(capture)
        await until { await fake.count() == 1 }
        precondition(tested.isBusy)
        tested.cancel()
        precondition(!tested.isBusy && tested.summary == nil)
        tested.accept(capture)
        await until { await fake.count() == 2 }
        await fake.finish(0)
        await Task.yield()
        precondition(tested.summary == nil, "Stale result must be ignored")
        await fake.finish(1, error: true)
        await until { await MainActor.run { tested.error != nil } }
        precondition(!tested.isBusy && tested.error == "Synthetic failure")
        tested.retry()
        await until { await fake.count() == 3 }
        await fake.finish(2)
        await until { await MainActor.run { tested.summary != nil } }
        precondition(tested.summary?.tldr == "Summary 2")
        tested.changeLanguage("zh-Hant")
        await until { await fake.count() == 4 }
        let requestedLanguage = await fake.language(3)
        precondition(requestedLanguage == "zh-Hant")
        await fake.finish(3)
        await until { await MainActor.run { !tested.isBusy } }
        tested.changeLanguage("invalid")
        precondition(tested.language == "zh-Hant")
        tested.showError("No accessible selection")
        precondition(tested.document == nil && tested.summary == nil, "Failed capture must clear previous source")
        tested.retry()
        tested.changeLanguage("en")
        await Task.yield()
        let finalCallCount = await fake.count()
        precondition(finalCallCount == 4, "Retry/language must not summarize an old source after capture failure")
        var arrivals = ReaderInboxArrival()
        precondition(!arrivals.observe(0))
        precondition(arrivals.observe(1))
        precondition(!arrivals.observe(1), "Hiding must not reopen on unchanged polls")
        precondition(arrivals.observe(2))
        precondition(!arrivals.observe(1))
        precondition(arrivals.observe(2), "A new arrival after dequeue must reveal once")
        model.accept(ReaderCapture(schemaVersion: 1, kind: .clipboard, title: "", text: " ", sourceURL: nil))
        precondition(model.error != nil && !model.isBusy)
        let retiringProvider = FakeReader()
        let retiring = ReaderModel(provider: retiringProvider)
        retiring.accept(capture)
        await until { await retiringProvider.count() == 1 }
        retiring.cancel()
        var drained = false
        let shutdown = Task { await retiring.shutdown(); drained = true }
        for _ in 0..<10 { await Task.yield() }
        precondition(!drained, "Shutdown must wait for previously cancelled provider cleanup")
        await retiringProvider.finish(0)
        await shutdown.value
        retiring.accept(capture); retiring.retry()
        for _ in 0..<10 { await Task.yield() }
        let stoppedCount = await retiringProvider.count()
        precondition(drained && stoppedCount == 1, "Shutdown must close provider admission")
        print("PASS reader model: retired provider drained on shutdown and admission closed")
        print("PASS reader model: cancel, stale completion, failure, retry, language, invalid input, capture failure clears old source, queue arrival reveals once")
    }
    static func until(_ predicate: () async -> Bool) async {
        for _ in 0..<500 { if await predicate() { return }; try? await Task.sleep(for: .milliseconds(2)) }
        fatalError("Timed out waiting for fixture")
    }
}
