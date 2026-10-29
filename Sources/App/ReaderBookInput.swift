import AppKit
import UniformTypeIdentifiers

@MainActor enum ReaderBookInput {
    static func choose(directory: URL? = nil) -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Choose a PDF or EPUB"
        panel.allowedContentTypes = [.pdf, UTType(filenameExtension: "epub")!]
        panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        panel.directoryURL = directory
        return panel.runModal() == .OK ? panel.url : nil
    }
}
