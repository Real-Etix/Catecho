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
}
