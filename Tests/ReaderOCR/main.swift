import Foundation
import CoreGraphics
import CoreText
import ImageIO

@main struct ReaderOCRTests {
    static func image(at url: URL, lines: [String]) throws {
        let context = CGContext(data: nil, width: 1000, height: 300, bitsPerComponent: 8, bytesPerRow: 4000,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 1, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: 1000, height: 300))
        let font = CTFontCreateWithName("PingFang SC" as CFString, 34, nil)
        for (index, text) in lines.enumerated() {
            let attributes = [NSAttributedString.Key(kCTFontAttributeName as String): font,
                              NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1)] as [NSAttributedString.Key: Any]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
            context.textPosition = CGPoint(x: 30, y: 220 - index * 75)
            CTLineDraw(line, context)
        }
        let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(destination))
    }
    static func main() throws {
        if ReaderTextRecognition.runHelperIfRequested() { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("CatechoOCR-" + UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: url) }
        try image(at: url, lines: ["Binary search needs a sorted collection.", "二分查找要求有序数组。"])
        let text = try ReaderTextRecognition.read(imageURL: url)
        precondition(text.lowercased().contains("sorted"), "English OCR failed: \(text)")
        precondition(text.contains("二分") && text.contains("有序"), "Chinese OCR failed: \(text)")
        print("PASS local OCR recognizes synthetic English and Chinese text")
        let output = url.deletingPathExtension().appendingPathExtension("txt")
        defer { try? FileManager.default.removeItem(at: output) }
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        helper.arguments = ["--reader-ocr", url.path, output.path]
        try helper.run(); helper.waitUntilExit()
        precondition(helper.terminationStatus == 0)
        let helperText = try String(contentsOf: output, encoding: .utf8)
        precondition(helperText.lowercased().contains("sorted") && helperText.contains("二分"))
        print("PASS local OCR helper dispatch recognizes only synthetic file input")
        try image(at: url, lines: [])
        do { _ = try ReaderTextRecognition.read(imageURL: url); fatalError("Blank image should not produce a summary source") } catch {}
        print("PASS local OCR rejects a blank region")
    }
}
