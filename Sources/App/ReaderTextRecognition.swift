import Foundation
import Vision

/// Local image-to-text processing, separated from permission and capture UI.
enum ReaderTextRecognition {
    static func read(imageURL: URL) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(url: imageURL).perform([request])
        let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n\n")
        guard !text.isEmpty else { throw ReaderError("No text was found in that screen area. Try a larger text region or Read Clipboard. Diagrams and images are not summarized.") }
        return text
    }
    // Run only in the owned OCR child, before creating NSApplication or readers.
    static func runHelperIfRequested() -> Bool {
        let arguments = CommandLine.arguments
        guard arguments.count == 4, arguments[1] == "--reader-ocr" else { return false }
        do {
            let text = try read(imageURL: URL(fileURLWithPath: arguments[2]))
            guard text.utf8.count <= 256 * 1024 else { throw ReaderError("OCR text exceeded the safety limit.") }
            try text.write(to: URL(fileURLWithPath: arguments[3]), atomically: true, encoding: .utf8)
            return true
        } catch {
            // Never print captured text or image paths in helper diagnostics.
            exit(1)
        }
    }
}
