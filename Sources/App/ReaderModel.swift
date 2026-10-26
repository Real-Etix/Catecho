import Foundation
import Combine

@MainActor final class ReaderModel: ObservableObject {
    @Published private(set) var document: ReaderDocument?
    @Published private(set) var summary: ReaderSummary?
    @Published private(set) var isBusy = false
    @Published private(set) var error: String?
    @Published private(set) var language = "source"
    @Published var pendingCount = 0
    @Published var notice: String?
    private let provider: any ReaderSummarizing
    private var task: Task<Void, Never>?
    private var generation = UUID()
    init(provider: any ReaderSummarizing) { self.provider = provider }
    func accept(_ capture: ReaderCapture) {
        cancel()
        summary = nil; error = nil
        do { document = try ReaderDocument(capture: capture); retry() }
        catch { document = nil; self.error = error.localizedDescription }
    }
    func cancel() {
        generation = UUID(); task?.cancel(); task = nil; isBusy = false
    }
    func retry() {
        guard let document else { return }
        cancel(); error = nil; summary = nil; isBusy = true
        let id = generation, language = language, provider = provider
        task = Task { [weak self] in
            do {
                let result = try await provider.summarize(document: document, language: language)
                try result.validate(document: document)
                guard let self, self.generation == id, !Task.isCancelled else { return }
                self.summary = result; self.isBusy = false; self.task = nil
            } catch {
                guard let self, self.generation == id, !Task.isCancelled else { return }
                self.error = error.localizedDescription; self.isBusy = false; self.task = nil
            }
        }
    }
    func changeLanguage(_ value: String) {
        guard ["source", "en", "zh-Hans", "zh-Hant"].contains(value), value != language else { return }
        language = value
        if document != nil { retry() }
    }
    func showError(_ message: String) {
        cancel(); document = nil; summary = nil; error = message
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
