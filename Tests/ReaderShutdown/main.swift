import Foundation
import AppKit

@main struct ShutdownTests {
    @MainActor static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let provider = ReaderCodex(executableURL: root.appendingPathComponent("fake-cli"))
        #if SHUTDOWN_BASELINE
        let model = ReaderModel(provider: provider)
        let source = ReaderCapture(schemaVersion: 1, kind: .selection, title: "Synthetic", text: "Synthetic source only.", sourceURL: nil)
        model.accept(source)
        await wait(root.appendingPathComponent("cli-1"))
        model.cancel()
        return
        #else
        let cancelled = try await ReaderNativeCapture.screenRegion(executableURL: root.appendingPathComponent("fake-cancelled-capture"), requiresPermission: false)
        precondition(cancelled == nil, "Escape/nonzero selector exit must remain normal cancellation")
        let controller = ReaderController(provider: provider, captureScreen: {
            try Task.checkCancellation()
            let result: Result<ReaderCapture?, Error>
            do { result = .success(try await ReaderNativeCapture.screenRegion(executableURL: root.appendingPathComponent("fake-capture"), requiresPermission: false)) }
            catch { result = .failure(error) }
            // Keep cancelled/replaced ownership observably outstanding through
            // Quit, independently of how quickly the OS kills the fixture process.
            await Task.detached { try? await Task.sleep(for: .milliseconds(350)) }.value
            try Data().write(to: root.appendingPathComponent("capture-finished-" + UUID().uuidString))
            return try result.get()
        }, integrationEnabled: false)
        let capture = ReaderCapture(schemaVersion: 1, kind: .selection, title: "Synthetic", text: "Synthetic source only.", sourceURL: nil)
        controller.readScreen()
        controller.cancel() // Cancel before the scheduled operation can launch.
        controller.model.accept(capture)
        await wait(root.appendingPathComponent("cli-1"))
        controller.model.cancel() // Retired work must remain owned until cleanup ends.
        controller.model.accept(capture)
        await wait(root.appendingPathComponent("cli-2"))
        controller.readScreen()
        await wait(root.appendingPathComponent("capture-1"))
        controller.cancel()
        controller.readScreen()
        await wait(root.appendingPathComponent("capture-2"))
        controller.model.accept(capture)
        await wait(root.appendingPathComponent("cli-3"))
        let ocr = ReaderController(provider: provider, captureScreen: {
            try await ReaderNativeCapture.screenRegion(executableURL: root.appendingPathComponent("fake-finished-capture"),
                                                       requiresPermission: false, ocrExecutableURL: root.appendingPathComponent("fake-ocr"))
        }, integrationEnabled: false)
        ocr.readScreen()
        await wait(root.appendingPathComponent("ocr-1"))
        let media = ReaderModel(provider: provider)
        media.readMedia(ReaderMediaRequest(schemaVersion: 1, kind: "url", value: "https://youtu.be/abcdefghijk"),
                        using: ReaderMediaProcess(pythonURL: root.appendingPathComponent("fake-media"), workerURL: root.appendingPathComponent("unused"), runtimeURL: root))
        await wait(root.appendingPathComponent("media-1"))
        media.cancel()
        let extraction = ReaderController(provider: provider, integrationEnabled: false,
            bookExtractor: ReaderBookImporter(executableURL: root.appendingPathComponent("fake-extract")))
        let input = root.appendingPathComponent("synthetic.epub")
        try Data("synthetic archive snapshot".utf8).write(to: input)
        extraction.book.importBook(input)
        await wait(root.appendingPathComponent("extract-1"))
        extraction.book.cancel()
        extraction.book.importBook(input)
        await wait(root.appendingPathComponent("extract-2"))
        let bookAI = ReaderController(provider: provider, integrationEnabled: false,
            bookExtractor: ShutdownBookExtractor(), bookProvider: ReaderBookCodex(executableURL: root.appendingPathComponent("fake-book")))
        bookAI.book.importBook(input)
        for _ in 0..<1000 { if !bookAI.book.isBusy { break }; try await Task.sleep(for: .milliseconds(2)) }
        precondition(bookAI.book.document != nil)
        bookAI.book.summarizeSelection()
        await wait(root.appendingPathComponent("book-1"))
        bookAI.book.cancel()
        bookAI.book.summarizeSelection()
        await wait(root.appendingPathComponent("book-2"))
        let questionAI = ReaderController(provider: provider, integrationEnabled: false,
            bookExtractor: ShutdownBookExtractor(), questionProvider: ReaderBookQuestionCodex(executableURL: root.appendingPathComponent("fake-question")))
        questionAI.book.importBook(input)
        for _ in 0..<1000 { if !questionAI.book.isBusy { break }; try await Task.sleep(for: .milliseconds(2)) }
        questionAI.book.questions.updateQuestion("What does the synthetic source establish?")
        questionAI.askBookSelection()
        await wait(root.appendingPathComponent("question-1"))
        questionAI.book.questions.cancel()
        // A retired cancelled real process remains owned; a fresh request is
        // admitted only when every cleanup wrapper has drained.
        for _ in 0..<1000 { if !questionAI.book.questions.hasPendingWork { break }; try await Task.sleep(for: .milliseconds(2)) }
        questionAI.askBookSelection()
        await wait(root.appendingPathComponent("question-2"))
        let translationAI = ReaderController(provider: provider, integrationEnabled: false,
            translationProvider: ReaderTranslationCodex(executableURL: root.appendingPathComponent("fake-translation")))
        let selected = ReaderTranslationSelection(kind: .selection, title: "Synthetic", text: "Synthetic source only.", sourceURL: nil)
        try translationAI.submitTranslation(selected)
        await wait(root.appendingPathComponent("translation-1"))
        translationAI.cancelTranslation()
        try translationAI.submitTranslation(selected)
        await wait(root.appendingPathComponent("translation-2"))
        let started = Date()
        await controller.shutdown()
        await ocr.shutdown()
        await media.shutdown()
        await extraction.shutdown()
        await bookAI.shutdown()
        await questionAI.shutdown()
        await translationAI.shutdown()
        do { try translationAI.submitTranslation(selected); preconditionFailure("Translation shutdown admitted input") } catch {}
        precondition(!translationAI.translation.hasPendingWork && translationAI.translation.pendingCount == 0)
        await controller.shutdown() // Idempotent.
        controller.model.accept(capture)
        controller.readScreen()
        try await Task.sleep(for: .milliseconds(100))
        precondition(Date().timeIntervalSince(started) < 5, "Shutdown must be bounded")
        precondition(!FileManager.default.fileExists(atPath: root.appendingPathComponent("cli-4").path))
        precondition(!FileManager.default.fileExists(atPath: root.appendingPathComponent("capture-3").path))
        let finished = try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix("capture-finished-") }
        precondition(finished.count == 2, "Shutdown must drain replaced capture continuations, not only the current generation")
        print("PASS production shutdown contract, retired capture/book extraction/provider/question/translation work, admission closed")
        #endif
        // Parent exits now; external verifier checks owned launchers, descendants and private files.
    }
    static func wait(_ url: URL) async {
        for _ in 0..<1000 {
            if FileManager.default.fileExists(atPath: url.path) { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        fatalError("Synthetic launcher did not start: \(url.path)")
    }
}

private struct ShutdownBookExtractor: ReaderBookExtracting {
    func extract(url: URL) async throws -> ReaderBookDocument {
        .init(schemaVersion: 1, format: .epub, title: "Synthetic shutdown", sections: [.init(id: 1, title: "Fixture")], units: [.init(id: 1, sectionID: 1, locator: "Section 1", pageNumber: nil)], sources: [.init(id: 1, unitID: 1, text: "Synthetic source only.")])
    }
}
