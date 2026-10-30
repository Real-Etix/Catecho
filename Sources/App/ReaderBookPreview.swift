import AppKit
import SwiftUI
import PDFKit
import ZIPFoundation

// All preview files are freshly generated synthetic books. The preview extractor
// admits only these URLs, so a chooser cannot accidentally read personal content.
enum ReaderBookPreview {
    static func document(format: ReaderBookFormat = .epub) -> ReaderBookDocument {
        .init(schemaVersion: 1, format: format, title: "A small book of algorithms · 示例", sections: [.init(id: 1, title: "Binary search"), .init(id: 2, title: "A loop invariant"), .init(id: 3, title: "Image-only appendix")], units: (1...3).map { .init(id: $0, sectionID: $0, locator: format == .pdf ? "Physical page \($0)" : "Section \($0) · " + ["Binary search", "A loop invariant", "Image-only appendix"][$0 - 1], pageNumber: format == .pdf ? $0 : nil) }, sources: [.init(id: 1, unitID: 1, text: "Binary search halves the remaining sorted range.\n\nwhile low < high:\n    mid = (low + high) // 2\n    compare(values[mid], target)"), .init(id: 2, unitID: 2, text: "二分查找 keeps a shrinking interval. A loop invariant explains why the target, if present, stays inside the remaining range.")])
    }
    @MainActor static func generateFixtures() throws -> URL {
        let root = URL(fileURLWithPath: "/private/tmp/CatechoBooks-SyntheticPreview", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        for name in ["Algorithms", "Partial-Retry", "Slow-Cancel"] {
            let pdf = PDFDocument()
            for (index, text) in ["Binary search halves a sorted range.\nwhile low < high:\n    mid = (low + high) / 2", "A loop invariant keeps the target in the interval. " + (name == "Partial-Retry" ? "PREVIEW_FAIL_ONCE" : "") + (name == "Slow-Cancel" ? "PREVIEW_SLOW" : ""), ""].enumerated() {
                let data = NSMutableData()
                let consumer = CGDataConsumer(data: data)!
                var media = CGRect(x: 0, y: 0, width: 400, height: 500)
                let context = CGContext(consumer: consumer, mediaBox: &media, nil)!
                context.beginPDFPage(nil)
                let attributed = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 14)])
                let graphics = NSGraphicsContext(cgContext: context, flipped: false)
                NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = graphics
                attributed.draw(in: CGRect(x: 30, y: 100, width: 340, height: 350))
                NSGraphicsContext.restoreGraphicsState(); context.endPDFPage(); context.closePDF()
                if let page = PDFDocument(data: data as Data)?.page(at: 0) { pdf.insert(page, at: index) }
            }
            pdf.documentAttributes = [PDFDocumentAttribute.titleAttribute: name + " · Synthetic algorithms"]
            guard pdf.write(to: root.appendingPathComponent(name + ".pdf")) else { throw ReaderError("Could not create synthetic PDF") }
            let epub = root.appendingPathComponent(name + ".epub")
            // Regeneration replaces only our fixed generated fixture names.
            if FileManager.default.fileExists(atPath: epub.path) { try FileManager.default.removeItem(at: epub) }
            let archive = try Archive(url: epub, accessMode: .create)
            let entries: [(String, String)] = [
                ("mimetype", "application/epub+zip"),
                ("META-INF/container.xml", "<container><rootfiles><rootfile full-path=\"book.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>"),
                ("book.opf", "<package version=\"3.0\"><metadata><title>\(name) · Synthetic algorithms</title></metadata><manifest><item id=\"a\" href=\"a.xhtml\" media-type=\"application/xhtml+xml\"/><item id=\"b\" href=\"b.xhtml\" media-type=\"application/xhtml+xml\"/><item id=\"c\" href=\"c.xhtml\" media-type=\"application/xhtml+xml\"/></manifest><spine><itemref idref=\"a\"/><itemref idref=\"b\"/><itemref idref=\"c\"/></spine></package>"),
                ("a.xhtml", "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><h1>Binary search</h1><p>Binary search halves a sorted range.</p><pre>while low &lt; high:\n    mid = (low + high) // 2\n    compare(values[mid], target)</pre></body></html>"),
                ("b.xhtml", "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><h1>A loop invariant · 循环不变量</h1><p>二分查找 keeps the target inside a shrinking interval. \(name == "Partial-Retry" ? "PREVIEW_FAIL_ONCE" : "") \(name == "Slow-Cancel" ? "PREVIEW_SLOW" : "")</p></body></html>"),
                ("c.xhtml", "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><img src=\"diagram.png\" alt=\"\"/></body></html>")]
            for (path, text) in entries {
                let data = Data(text.utf8)
                try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count), compressionMethod: .none) { position, count in data.subdata(in: Int(position)..<Int(position) + count) }
            }
        }
        return root
    }
    @MainActor static func model(_ state: String) -> ReaderBookModel {
        let model = ReaderBookModel(extractor: ReaderPreviewBookExtractor(allowedRoot: URL(fileURLWithPath: "/private/tmp/CatechoBooks-SyntheticPreview")), provider: ReaderPreviewBookProvider())
        model.setPreviewState(state)
        return model
    }
}
struct ReaderPreviewBookExtractor: ReaderBookExtracting {
    let allowedRoot: URL
    func extract(url: URL) async throws -> ReaderBookDocument {
        let allowed = ["Algorithms", "Partial-Retry", "Slow-Cancel"].flatMap { [$0 + ".pdf", $0 + ".epub"] }
        guard url.deletingLastPathComponent().standardizedFileURL == allowedRoot.standardizedFileURL, allowed.contains(url.lastPathComponent) else {
            throw ReaderError("Synthetic preview accepts only generated fixtures in /private/tmp/CatechoBooks-SyntheticPreview.")
        }
        try await Task.sleep(for: .milliseconds(550))
        return try await Task.detached { try ReaderBookExtraction.extract(url: url) }.value
    }
}
actor ReaderPreviewBookProvider: ReaderBookGenerating {
    private var calls = 0
    private var failed = false
    func summarize(prompt: ReaderBookPrompt, language: String) async throws -> ReaderSummary {
        calls += 1
        try await Task.sleep(for: .milliseconds(prompt.items.contains(where: { $0.text.contains("PREVIEW_SLOW") }) ? 4500 : 1300))
        // The selected fixture's book metadata is not in a prompt. A synthetic
        // source cue keeps deterministic behavior scoped to its extracted content.
        if prompt.items.contains(where: { $0.text.contains("PREVIEW_FAIL_ONCE") }), !failed { failed = true; throw ReaderError("Synthetic interruption. Choose Retry summary to resume completed sections.") }
        let ids = Array(Set(prompt.items.flatMap(\.sourceIDs))).sorted()
        let chinese = language.hasPrefix("zh")
        return .init(tldr: chinese ? "二分查找逐步缩小搜索范围，并用循环不变量说明每一步。" : "Binary search narrows a sorted range while an invariant explains each step.", points: [.init(text: chinese ? "保留原始来源，检查算法与代码。" : "Keep original passages close when checking the algorithm and code.", sourceIDs: ids)])
    }
}

extension ReaderBookPreview {
    @MainActor static func render(to directory: URL, render: (AnyView, URL) -> Void) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for state in ["import", "selection", "loading", "result", "partial", "error", "saved", "library", "library-empty", "library-no-match", "library-loading", "library-error"] {
            let book = model(state.hasPrefix("library") ? "result" : state)
            let books = ReaderBookLibraryModel.preview(state, book: book)
            let view = ReaderWorkspaceView(reader: ReaderModel.preview("idle"), library: ReaderLibraryModel.preview("reader"), book: book, books: books, showingBook: true)
            render(AnyView(view), directory.appendingPathComponent("books-\(state).png"))
        }
        print("Rendered synthetic books: import, selection, progress, complete/partial, errors, saved and Library; no account, inbox or preferences")
    }
    @MainActor static func run(questions: Bool = false) {
        do {
            let directory = try generateFixtures()
            let controller = ReaderController(provider: nil, integrationEnabled: false,
                bookExtractor: ReaderPreviewBookExtractor(allowedRoot: directory), bookProvider: ReaderPreviewBookProvider(),
                questionProvider: questions ? ReaderPreviewQuestionProvider() : nil)
            let app = NSApplication.shared
            app.setActivationPolicy(.regular)
            let delegate = ReaderBooksPreviewDelegate(controller: controller)
            app.delegate = delegate
            ReaderMediaInput.ensureEditingMenu()
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 470, height: 650), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = questions ? "Catecho Ask · Synthetic preview" : "Catecho Books · Synthetic preview"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: ReaderWorkspaceView(reader: controller.model, library: controller.library, book: controller.book, books: controller.books,
                onBook: {
                    guard !controller.isBookBusy, !controller.model.isBusy, !controller.model.hasPendingWork, !controller.hasPendingCaptureWork else { return }
                    controller.book.importBook(ReaderBookInput.choose(directory: directory))
                }, onClose: { window.orderOut(nil) }, onRetry: { controller.retryReading() },
                onSummarizeSelection: { controller.summarizeBookSelection() }, onSummarizeBook: { controller.summarizeWholeBook() },
                onAskSelection: { controller.askBookSelection() }, onAskBook: { controller.askWholeBook() },
                onOpenBook: { controller.openSavedBook($0) }, showingBook: true))
            window.center(); window.makeKeyAndOrderFront(nil); app.activate(ignoringOtherApps: true)
            if questions {
                controller.book.selectPane(.ask)
                print("Ask fixtures: type PREVIEW_FAIL_ONCE for a one-time error, PREVIEW_SLOW for a 6.5-second cancellation pause, PREVIEW_INSUFFICIENT or PREVIEW_CHINESE. Markers are synthetic-provider-only. Import a generated PDF/EPUB, then choose Ask.")
            }
            print("Synthetic fixtures: \(directory.path). Partial-Retry fails once on section 2; Slow-Cancel pauses before section 2.")
            withExtendedLifetime((window, controller, delegate)) { app.run() }
        } catch { print("Synthetic preview fixtures could not be created.") }
    }

}
@MainActor private final class ReaderBooksPreviewDelegate: NSObject, NSApplicationDelegate {
    private let controller: ReaderController
    private var terminating = false
    init(controller: ReaderController) { self.controller = controller }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !terminating else { return .terminateLater }
        terminating = true
        Task { await controller.shutdown(); sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
}
