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
actor FakeMedia: ReaderMediaReading {
    var continuation: CheckedContinuation<ReaderCapture, Error>?
    var calls = 0
    func read(_ request: ReaderMediaRequest) async throws -> ReaderCapture {
        calls += 1
        return try await withCheckedThrowingContinuation { continuation = $0 }
    }
    func count() -> Int { calls }
    func fail() { continuation?.resume(throwing: ReaderError("Synthetic media failure")); continuation = nil }
    func finish(_ capture: ReaderCapture) { continuation?.resume(returning: capture); continuation = nil }
}
@main struct Tests {
    @MainActor static func main() async throws {
        let runtimeFixture = FileManager.default.temporaryDirectory.appendingPathComponent("CatechoRuntimeFixture-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: runtimeFixture) }
        try FileManager.default.createDirectory(at: runtimeFixture.appendingPathComponent("venv/bin"), withIntermediateDirectories: true)
        let pythonFixture = runtimeFixture.appendingPathComponent("venv/bin/python3")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: pythonFixture)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: pythonFixture.path)
        precondition(!ReaderMediaInput.runtimeIsReady(runtimeFixture), "Interrupted setup must not be ready with Python alone")
        let configFixture = runtimeFixture.appendingPathComponent("config.json")
        try FileManager.default.createDirectory(at: configFixture, withIntermediateDirectories: false)
        precondition(!ReaderMediaInput.runtimeIsReady(runtimeFixture), "Config must be a regular file")
        try FileManager.default.removeItem(at: configFixture)
        try Data("{}".utf8).write(to: configFixture)
        precondition(ReaderMediaInput.runtimeIsReady(runtimeFixture))
        print("PASS media runtime preflight: Python alone/directory config rejected; regular config admitted")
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
        let media = FakeMedia(), mediaProvider = FakeReader()
        let mediaModel = ReaderModel(provider: mediaProvider)
        mediaModel.readMedia(ReaderMediaRequest(schemaVersion: 1, kind: "url", value: "https://youtu.be/abcdefghijk"), using: media)
        await until { await media.count() == 1 }
        precondition(mediaModel.isPreparingMedia && mediaModel.document == nil)
        let before = await mediaProvider.count()
        precondition(before == 0)
        await media.finish(capture)
        await until { await mediaProvider.count() == 1 }
        precondition(!mediaModel.isPreparingMedia && mediaModel.isBusy)
        await mediaProvider.finish(0)
        await until { await MainActor.run { mediaModel.summary != nil } }
        mediaModel.readMedia(ReaderMediaRequest(schemaVersion: 1, kind: "url", value: "https://invalid.example/video"), using: media)
        precondition(mediaModel.document == nil && mediaModel.error != nil)
        mediaModel.retry()
        let after = await mediaProvider.count()
        precondition(after == 1)
        let failingMedia = FakeMedia(), retryProvider = FakeReader()
        let retryMedia = ReaderModel(provider: retryProvider)
        retryMedia.changeLanguage("zh-Hans")
        retryMedia.readMedia(ReaderMediaRequest(schemaVersion: 1, kind: "url", value: "https://youtu.be/abcdefghijk"), using: failingMedia)
        await until { await failingMedia.count() == 1 }
        await failingMedia.fail()
        await until { await MainActor.run { retryMedia.error != nil } }
        precondition(!retryMedia.isBusy && retryMedia.canRetry)
        retryMedia.retry()
        await until { await failingMedia.count() == 2 }
        await failingMedia.finish(capture)
        await until { await retryProvider.count() == 1 }
        let mediaLanguage = await retryProvider.language(0)
        precondition(mediaLanguage == "zh-Hans")
        await retryProvider.finish(0)
        await until { await MainActor.run { retryMedia.summary != nil } }
        let retiringMedia = FakeMedia(), retiringMediaProvider = FakeReader()
        let mediaRetired = ReaderModel(provider: retiringMediaProvider)
        mediaRetired.readMedia(ReaderMediaRequest(schemaVersion: 1, kind: "url", value: "https://youtu.be/abcdefghijk"), using: retiringMedia)
        await until { await retiringMedia.count() == 1 }
        mediaRetired.cancel()
        var mediaDrained = false
        let mediaShutdown = Task { await mediaRetired.shutdown(); mediaDrained = true }
        for _ in 0..<10 { await Task.yield() }
        precondition(!mediaDrained, "Cancelled extraction remains owned until it returns")
        await retiringMedia.finish(capture)
        await mediaShutdown.value
        let staleSummaryCalls = await retiringMediaProvider.count()
        precondition(mediaDrained && staleSummaryCalls == 0 && mediaRetired.document == nil)
        print("PASS media model: preparation precedes summary, invalid input clears retry, cancelled extraction drains without stale inference")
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
