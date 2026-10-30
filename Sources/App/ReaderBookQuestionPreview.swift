import AppKit
import SwiftUI

actor ReaderPreviewQuestionProvider: ReaderBookQuestionGenerating {
    private var failed = false
    func answer(prompt: ReaderBookQuestionPrompt) async throws -> ReaderBookAnswer {
        // Markers exist only in this injected synthetic provider, never in production.
        try await Task.sleep(for: .milliseconds(prompt.question.contains("PREVIEW_SLOW") ? 6500 : 1200))
        if prompt.question.contains("PREVIEW_FAIL_ONCE"), !failed { failed = true; throw ReaderError("Synthetic interruption. Choose Retry question; the question is retained.") }
        let insufficient = prompt.question.contains("PREVIEW_INSUFFICIENT")
        let chinese = prompt.language.hasPrefix("zh") || prompt.question.contains("PREVIEW_CHINESE")
        let answer = insufficient ? "The extracted text does not establish that claim. Missing readable text cannot supply evidence." : chinese ? String(repeating: "二分查找通过比较中间值缩小有序区间；循环不变量帮助说明目标仍在剩余范围内。", count: 12) : "Each comparison narrows the sorted interval while the invariant keeps the target, if present, in the remaining range."
        return .init(status: insufficient ? .insufficient : .supported, answer: answer,
            points: insufficient ? [] : [.init(text: chinese ? "原始段落保留代码缩进和出处，可展开核对。" : "The interval shrinks without losing the target under the stated invariant.", sourceIDs: prompt.sourceIDs)])
    }
}

enum ReaderBookQuestionPreview {
    @MainActor static func model(_ state: String) -> ReaderBookModel {
        let book = ReaderBookPreview.model(state == "import" ? "import" : state == "selection" ? "selection" : "result")
        if state == "chinese" { book.changeLanguage("zh-Hans") }
        book.selectPane(.ask)
        book.questions.setPreviewState(state)
        return book
    }
    @MainActor static func render(to directory: URL, render: (AnyView, URL) -> Void) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for state in ["import", "empty-question", "selection", "supported", "insufficient", "partial", "progress", "error", "chinese"] {
            let book = model(state)
            render(AnyView(ReaderWorkspaceView(reader: ReaderModel.preview("idle"), library: ReaderLibraryModel.preview("reader"), book: book,
                books: ReaderBookLibraryModel.preview("reader", book: book), showingBook: true)), directory.appendingPathComponent("questions-\(state).png"))
        }
        print("Rendered nine synthetic Ask states; no capture, inbox, preferences, disk library or inference")
    }
    @MainActor static func run() { ReaderBookPreview.run(questions: true) }
}
