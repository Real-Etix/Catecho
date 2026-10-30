import Foundation
import Combine

@MainActor final class ReaderModel: ObservableObject {
    @Published private(set) var document: ReaderDocument?
    @Published private(set) var summary: ReaderSummary?
    @Published private(set) var isBusy = false
    @Published private(set) var isPreparingMedia = false
    private var mediaRetry: (ReaderMediaRequest, any ReaderMediaReading)?
    @Published private(set) var error: String?
    @Published private(set) var language = "source"
    // The displayed result keeps the language captured when its request began.
    @Published private(set) var resultLanguage: String?
    @Published var pendingCount = 0
    @Published var notice: String?
    private let provider: any ReaderSummarizing
    private let work = ReaderOwnedWork()
    // Changes before replacement or retry, including a retry with identical output.
    @Published private(set) var revision = UUID()
    init(provider: any ReaderSummarizing) {
        self.provider = provider
        work.pendingWorkDidChange = { [weak self] in self?.objectWillChange.send() }
    }
    func accept(_ capture: ReaderCapture) {
        guard !work.isShuttingDown else { return }
        cancel()
        summary = nil; resultLanguage = nil; error = nil; mediaRetry = nil
        do { document = try ReaderDocument(capture: capture); retry() }
        catch { document = nil; self.error = error.localizedDescription }
    }
    // Restoration validates everything before replacing the current reading and
    // deliberately bypasses capture, media extraction and the summary provider.
    func restore(capture: ReaderCapture, summary: ReaderSummary, language: String) throws {
        let document = try ReaderDocument(capture: capture)
        try summary.validate(document: document)
        guard ["source", "en", "zh-Hans", "zh-Hant"].contains(language) else {
            throw ReaderError("This saved reading has an unsupported output language.")
        }
        guard !work.isShuttingDown else { throw ReaderError("The reader is closing.") }
        cancel()
        mediaRetry = nil; error = nil; notice = nil
        self.document = document; self.summary = summary; self.language = language; self.resultLanguage = language
    }
    func cancel() {
        revision = UUID(); work.cancel(); isBusy = false; isPreparingMedia = false
    }
    func readMedia(_ request: ReaderMediaRequest, using reader: any ReaderMediaReading) {
        guard !work.isShuttingDown else { return }
        cancel(); document = nil; summary = nil; resultLanguage = nil; error = nil; mediaRetry = nil
        let validated: ReaderMediaRequest
        do { validated = try request.validated() }
        catch { self.error = error.localizedDescription; return }
        mediaRetry = (validated, reader)
        isBusy = true; isPreparingMedia = true
        let id = revision, language = language, provider = provider
        work.start { [weak self] in
            do {
                let capture = try await reader.read(validated)
                let document = try ReaderDocument(capture: capture)
                guard let self, self.revision == id, !Task.isCancelled else { return }
                self.document = document; self.isPreparingMedia = false
                let result = try await provider.summarize(document: document, language: language)
                try result.validate(document: document)
                guard self.revision == id, !Task.isCancelled else { return }
                self.summary = result; self.resultLanguage = language; self.isBusy = false
            } catch {
                guard let self, self.revision == id, !Task.isCancelled else { return }
                self.error = error.localizedDescription; self.isBusy = false; self.isPreparingMedia = false
            }
        }
    }
    var hasPendingWork: Bool { work.hasPendingWork }
    var canRetry: Bool { document != nil || mediaRetry != nil }
    func retry() {
        if document == nil, let (request, reader) = mediaRetry { readMedia(request, using: reader); return }
        guard !work.isShuttingDown, let document else { return }
        cancel(); error = nil; summary = nil; resultLanguage = nil; isBusy = true
        let id = revision, language = language, provider = provider
        work.start { [weak self] in
            do {
                let result = try await provider.summarize(document: document, language: language)
                try result.validate(document: document)
                guard let self, self.revision == id, !Task.isCancelled else { return }
                self.summary = result; self.resultLanguage = language; self.isBusy = false
            } catch {
                guard let self, self.revision == id, !Task.isCancelled else { return }
                self.error = error.localizedDescription; self.isBusy = false
            }
        }
    }
    func beginShutdown() { work.beginShutdown(); cancel() }
    func shutdown() async { beginShutdown(); await work.shutdown() }
    func stageLanguage(_ value: String) {
        guard !work.isShuttingDown, ["source", "en", "zh-Hans", "zh-Hant"].contains(value) else { return }
        language = value
    }
    func changeLanguage(_ value: String) {
        guard ["source", "en", "zh-Hans", "zh-Hant"].contains(value), value != language else { return }
        language = value
        if canRetry { retry() }
    }
    func showError(_ message: String) {
        cancel(); mediaRetry = nil; document = nil; summary = nil; resultLanguage = nil; error = message
    }
    var copyText: String {
        guard let summary else { return "" }
        return ([summary.tldr] + summary.points.map { $0.text + " [" + $0.sourceIDs.map(String.init).joined(separator: ", ") + "]" }).joined(separator: "\n\n")
    }
    // Fixtures only: no provider invocation or preference access.
    static func preview(_ state: String) -> ReaderModel {
        let model = ReaderModel(provider: ReaderPreviewProvider())
        if state != "idle" {
            model.document = try? ReaderDocument(capture: ReaderCapture(schemaVersion: 1, kind: .selection, title: "A quieter way to read", text: "A finite edition gives readers a clear stopping point. It gathers a few useful stories and leaves room to think.\n\nSelected excerpts retain their source passages so readers can check what a summary refers to.", sourceURL: nil))
        }
        if state == "loading" { model.isBusy = true }
        if state == "error" { model.error = "Codex could not finish. Check your CLI sign-in, then retry." }
        if state == "result" {
            model.summary = ReaderSummary(tldr: "A small, finite edition leaves room to think and keeps its sources close.", points: [ReaderPoint(text: "A clear stopping point makes the reading experience finite.", sourceIDs: [1]), ReaderPoint(text: "Numbered source passages let you check each key point.", sourceIDs: [2])])
            model.pendingCount = 2
        }
        if state.hasPrefix("media-") {
            model.document = try? ReaderDocument(capture: ReaderCapture(schemaVersion: 1, kind: .transcript, title: "A finite edition · captions", text: "[00:00:00–00:00:12] A finite edition gives readers a clear stopping point.\n\n[00:00:35–00:00:48] Numbered transcript passages keep sources close.", sourceURL: "https://www.youtube.com/watch?v=abcdefghijk"))
            if state == "media-loading" { model.document = nil; model.isBusy = true; model.isPreparingMedia = true }
            if state == "media-error" { model.document = nil; model.error = "Media transcription needs one-time setup. Run in Terminal:\n\n" + "bash '/Applications/Catecho.app/Contents/Resources/setup-reader-media.sh'" }
            if state == "media-result" { model.summary = ReaderSummary(tldr: "A finite edition leaves room to think.", points: [ReaderPoint(text: "A clear stopping point keeps reading finite.", sourceIDs: [1])]) }
        }
        if model.summary != nil { model.resultLanguage = model.language }
        return model
    }
}
private struct ReaderPreviewProvider: ReaderSummarizing {
    func summarize(document: ReaderDocument, language: String) async throws -> ReaderSummary { throw ReaderError("Preview does not run inference.") }
}

// A new explicit browser request reveals the retained reader once. An unchanged
// queue never reopens a panel the user deliberately hid.
struct ReaderInboxArrival {
    private var previousCount = 0
    mutating func observe(_ count: Int) -> Bool {
        defer { previousCount = count }
        return count > previousCount
    }
}

// Cancellation is a request, not completion. Retain every operation (including
// replaced generations) until its provider/capture cleanup has actually returned.
@MainActor final class ReaderOwnedWork {
    private var tasks: [UUID: Task<Void, Never>] = [:]
    private(set) var isShuttingDown = false
    var hasPendingWork: Bool { !tasks.isEmpty }
    // Owners forward only changes in admission state, including stale/cancelled
    // task completion that deliberately publishes no result or busy-state change.
    var pendingWorkDidChange: (@MainActor () -> Void)?
    func start(_ operation: @escaping @MainActor () async -> Void) {
        guard !isShuttingDown else { return }
        let wasPending = hasPendingWork
        let id = UUID()
        tasks[id] = Task { [weak self] in
            await operation()
            guard let self else { return }
            self.tasks[id] = nil
            if !self.hasPendingWork { self.pendingWorkDidChange?() }
        }
        if !wasPending { pendingWorkDidChange?() }
    }
    func cancel() { for task in tasks.values { task.cancel() } }
    func beginShutdown() { isShuttingDown = true; cancel() }
    func shutdown() async {
        beginShutdown()
        let pending = Array(tasks.values)
        for task in pending { await task.value }
    }
}
