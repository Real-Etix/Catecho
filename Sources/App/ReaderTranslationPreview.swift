import AppKit
import SwiftUI

actor ReaderPreviewTranslationProvider: ReaderTranslating {
    private var failed = false
    func translate(document: ReaderTranslationDocument, language: String) async throws -> ReaderTranslationResult {
        try await Task.sleep(for: .milliseconds(document.selection.text.contains("PREVIEW_SLOW") ? 6500 : 600))
        if document.selection.text.contains("PREVIEW_FAIL_ONCE"), !failed { failed = true; throw ReaderError("Synthetic interruption. Choose Retry to try this excerpt again.") }
        return ReaderTranslationPreview.result(document, language: language)
    }
}
enum ReaderTranslationPreview {
    static func languageName(_ value: String) -> String { ["en": "English", "zh-Hans": "简体中文", "zh-Hant": "繁體中文"][value] ?? value }
    static let excerpt = "A loop invariant remains true before and after each iteration.\n\n    while low < high:\n        mid = (low + high) // 2\n\nNarrow the interval without losing the target."
    static func result(_ document: ReaderTranslationDocument, language: String) -> ReaderTranslationResult {
        let chinese = language.hasPrefix("zh")
        return .init(translations: document.blocks.map { .init(sourceID: $0.id, text: chinese ? ($0.id == 2 ? $0.text : "循环不变量在每次迭代前后都成立；缩小区间的同时，确保目标仍在保留范围内。") : "The invariant holds as the search interval becomes smaller.") },
            meaning: chinese ? "这段文字说明如何用循环不变量理解二分查找。每次比较缩小查找范围，但不会排除可能存在的目标。" : "The passage explains how an invariant supports binary search.",
            terms: [.init(quote: String(document.blocks[0].text.prefix(16)), explanation: chinese ? "这里指每次循环都保持成立的条件。" : "A condition preserved by each iteration.", sourceIDs: [1])],
            structures: [], ambiguity: chinese ? "节选没有说明区间边界是闭区间还是半开区间，需要结合完整实现判断。" : "The excerpt does not specify the interval boundary convention.",
            examples: [chinese ? "生成示例：在有序列表中查找数字 8，每次只保留可能包含 8 的一半。" : "Generated example: search for 8 in a sorted list by keeping the relevant half."])
    }
    @MainActor static func render(to directory: URL, render: (AnyView, URL) -> Void) async {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for state in ["empty", "result", "chinese", "waiting", "error", "progress"] {
            let model = ReaderTranslationModel(provider: ReaderPreviewTranslationProvider())
            if state != "empty" {
                model.changeTarget(state == "result" ? "en" : "zh-Hans")
                let text = state == "progress" ? "PREVIEW_SLOW\n\n" + excerpt : state == "error" ? "PREVIEW_FAIL_ONCE\n\n" + excerpt : excerpt
                try? model.enqueue(.init(kind: .selection, title: "Understanding a loop invariant", text: text, sourceURL: "https://example.test/fixture"))
                if state != "waiting" { model.startNext() }
                if state != "progress" && state != "waiting" {
                    for _ in 0..<200 { if !model.hasPendingWork { break }; try? await Task.sleep(for: .milliseconds(10)) }
                }
                if state == "waiting" { try? model.enqueue(.init(kind: .clipboard, title: "Copied fixture", text: "第二段合成文字。", sourceURL: nil)) }
            }
            render(AnyView(ReaderTranslationView(model: model)), directory.appendingPathComponent("translation-\(state).png"))
            await model.shutdown()
        }
        print("Rendered six synthetic translation states; no clipboard reads, inbox, preferences, account or Services registration")
    }
    @MainActor static func run() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        ReaderMediaInput.ensureEditingMenu()
        let controller = ReaderController(provider: nil, integrationEnabled: false, translationProvider: ReaderPreviewTranslationProvider())
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 470, height: 850), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Catecho · Synthetic Translation Preview"
        window.contentView = NSHostingView(rootView: TranslationPreviewInput(controller: controller))
        window.center(); window.makeKeyAndOrderFront(nil); app.activate(ignoringOtherApps: true)
        withExtendedLifetime((window, controller)) { app.run() }
    }
}
private struct TranslationPreviewInput: View {
    let controller: ReaderController
    @State private var input = ReaderTranslationPreview.excerpt
    var body: some View {
        VStack(spacing: 8) {
            Text("Synthetic input · PREVIEW_SLOW / PREVIEW_FAIL_ONCE").font(.system(size: 11))
            TextEditor(text: $input).frame(height: 100).padding(.horizontal, 20)
            Button("Translate synthetic input") { try? controller.submitTranslation(.init(kind: .clipboard, title: "Synthetic input", text: input, sourceURL: nil)) }
            ReaderTranslationView(model: controller.translation, onTranslate: { controller.retryTranslation() },
                onClipboard: { input = ReaderTranslationPreview.excerpt }, onCancel: { controller.cancelTranslation() },
                onClearWaiting: { controller.clearWaitingTranslations() }, onClose: { NSApp.keyWindow?.orderOut(nil) })
        }.background(Color.radioCream)
    }
}
