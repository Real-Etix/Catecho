import AppKit

@MainActor final class ReaderTranslationService: NSObject {
    private let receive: @MainActor (ReaderTranslationSelection) throws -> Void
    init(receive: @escaping @MainActor (ReaderTranslationSelection) throws -> Void) { self.receive = receive }

    @objc(translateSelection:userData:error:)
    func translateSelection(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        do {
            guard let text = pasteboard.string(forType: .string) else { throw ReaderError("Select text first, then choose Translate & Explain with Catecho.") }
            let selection = try ReaderTranslationSelection(kind: .selection, title: "Selected text", text: text, sourceURL: nil).validated()
            // Admission is synchronous; inference is scheduled by the controller.
            try receive(selection)
        } catch let failure { error.pointee = failure.localizedDescription as NSString }
    }
}
