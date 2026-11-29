import SwiftUI

/// Radio-only presentation adapter. All work still goes through ReaderController.
@MainActor final class ReaderRadioActions: ObservableObject {
    enum Source: CaseIterable {
        case selection, clipboard, screen, video, media, book, translation
        var label: String {
            switch self {
            case .selection: "Selected text"
            case .clipboard: "Clipboard summary"
            case .screen: "Screen area"
            case .video: "Video link…"
            case .media: "Audio / video file…"
            case .book: "PDF / EPUB book…"
            case .translation: "Translate clipboard"
            }
        }
        var caption: String {
            switch self {
            case .selection: "Selection"
            case .clipboard: "Clipboard"
            case .screen: "Screen area"
            case .video: "Video link"
            case .media: "Media file"
            case .book: "PDF / EPUB"
            case .translation: "Translation"
            }
        }
    }
    let controller: ReaderController
    let openControls: (ReaderPresentationModel.Destination) -> Void
    var presentation: ReaderPresentationModel { controller.presentation }
    @Published private(set) var selectedSource: Source = .selection
    @Published var faceState = ReaderRadioFaceState()
    private var sourceStaged = false
    @Published var videoLink = ""
    var sources: [Source] { controller.liveInputPreview ? [.clipboard, .video] : Source.allCases }
    var sourceIndex: Int { sources.firstIndex(of: displayedSource) ?? 0 }
    var sourceLabel: String { displayedSource.label }
    var sourceCaption: String { displayedSource.caption }
    // The action adapter survives radio host replacement. It is the authority
    // for generations, so an obsolete view cannot complete a newer host's face.
    func beginFaceTransition() -> UInt64 { faceState.beginTransition() }
    @discardableResult func completeFace(token: UInt64, front: Bool) -> Bool { faceState.complete(token: token, front: front) }
    func invalidateFace(front: Bool = false) { faceState.invalidate(front: front) }
    private var selectedDestination: ReaderPresentationModel.Destination {
        switch selectedSource { case .book: .book; case .translation: .translation; default: .summary }
    }
    // Input staging is independent of the active operation's Cancel ownership.
    private var inputDestination: ReaderPresentationModel.Destination {
        sourceStaged ? selectedDestination : operationDestination
    }
    var displayedSource: Source {
        switch inputDestination {
        case .book: .book
        case .translation: .translation
        default: selectedDestination == .summary ? selectedSource : .selection
        }
    }
    var controlDestination: ReaderPresentationModel.Destination {
        controller.workspace.operationDestination ?? (sourceStaged ? selectedDestination : presentation.destination)
    }
    func stageSource(_ source: Source) {
        sourceStaged = true
        selectedSource = source
    }
    func stepSource(_ step: Int) {
        stageSource(sources[((sourceIndex + step) % sources.count + sources.count) % sources.count])
    }
    @Published var layout: ReaderReceiptLayout
    init(controller: ReaderController, layout: ReaderReceiptLayout? = nil,
         openControls: ((ReaderPresentationModel.Destination) -> Void)? = nil) {
        self.controller = controller
        if controller.liveInputPreview { selectedSource = .clipboard }
        self.openControls = openControls ?? { controller.showExpanded(destination: $0) }
        self.layout = layout ?? ReaderReceiptLayout(anchor: .zero, visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 900), left: false, hasReceipt: false)
    }
    func detachReceipt(_ snapshot: ReaderReceiptSnapshot, screenFrame: CGRect? = nil) {
        guard faceState.frontReady else { return }
        controller.detachReceipt(snapshot, layout: layout, screenFrame: screenFrame)
    }
    var libraryOpen: Bool {
        presentation.showsWorkspaceInRadio && presentation.destination == .library && presentation.expandedReceipt == nil
    }
    func setMode(_ mode: ReaderPresentationModel.Mode) {
        if mode == .reader && libraryOpen { controller.closeWorkspace() }
        presentation.setMode(mode)
    }
    func stageLanguage(_ value: String) {
        switch inputDestination {
        case .translation: controller.translation.changeTarget(value)
        case .book: controller.book.changeLanguage(value)
        default: controller.model.stageLanguage(value)
        }
    }
    func chooseSource(_ source: Source) {
        selectedSource = source
        sourceStaged = false
        switch source {
        case .selection: controller.readSelection()
        case .clipboard: controller.readClipboard()
        case .screen: controller.readScreen()
        case .video: controller.readVideo()
        case .media: controller.readMediaFile()
        case .book: controller.readBook()
        case .translation: controller.translateClipboard()
        }
    }
    var operationDestination: ReaderPresentationModel.Destination { controller.workspace.operationDestination ?? presentation.destination }
    func consumePrint(visible: Bool, reduceMotion: Bool) -> Bool {
        guard visible, faceState.frontReady, layout.style != .hidden, presentation.consumePrintRevision() != nil else { return false }
        return !reduceMotion && layout.style != .displayOnly
    }
}

extension ReaderRadioActions {
    var busy: Bool { presentation.isBusy || controller.book.isImporting }
    var retiring: Bool { !busy && presentation.hasPendingWork }
    private var showsCapture: Bool {
        presentation.captureState == .active || (presentation.captureState == .retiring && !busy)
    }
    var error: String? {
        switch operationDestination {
        case .translation: controller.translation.error
        case .book: controller.book.pane == .ask ? controller.book.questions.error : (controller.book.error ?? controller.book.preflightError)
        case .summary: controller.model.error
        case .library: nil
        }
    }
    var sourceTitle: String? {
        if showsCapture || sourceStaged { return nil }
        return switch operationDestination {
        case .translation: controller.translation.displayDocument?.selection.title
        case .book: controller.book.document?.title
        case .summary: controller.model.document?.capture.title
        case .library: nil
        }
    }
    var title: String {
        if showsCapture { return "Screen area" }
        if sourceStaged { return sourceLabel }
        return switch operationDestination {
        case .translation: controller.translation.displayDocument?.selection.title ?? "What are you reading?"
        case .book: controller.book.document?.title ?? "Choose a book"
        case .summary: controller.model.document?.capture.title ?? (controller.model.isPreparingMedia ? "Media transcript" : "What are you reading?")
        case .library: "Your saved readings"
        }
    }
    var status: String {
        if presentation.captureState == .active { return "Capturing screen area…" }
        if controller.model.isPreparingMedia { return "Preparing transcript…" }
        if controller.book.isImporting { return "Extracting book text…" }
        if retiring { return "Finishing cancellation…" }
        if busy {
            switch operationDestination {
            case .translation: return "Translating selected text…"
            case .book: return controller.book.questions.isBusy
                    ? (controller.book.questions.progress?.stage ?? "Reading book evidence…")
                    : (controller.book.progress?.stage ?? "Reading book scope…")
            default: return "Reading this excerpt…"
            }
        }
        if error != nil { return "Needs attention" }
        return presentation.receipt == nil ? "Choose a source" : "Ready to read"
    }
    var context: String {
        if showsCapture { return "Screen area" }
        if let error { return error }
        switch operationDestination {
        case .translation: return controller.translation.displayDocument.map { $0.selection.kind == .clipboard ? "Copied text only" : "Selected text only" } ?? "Choose selected or copied text"
        case .book: return controller.book.selectionTitle
        case .library: return "Readings and books saved on this Mac"
        case .summary: return controller.model.document.map { $0.capture.kind == .transcript ? "Transcript only · visual frames excluded" : $0.capture.kind.rawValue.capitalized } ?? "Chrome pages use Read with Catecho"
        }
    }
    var isChoosingInput: Bool {
        !busy && !retiring && (sourceStaged || (presentation.receipt == nil && error == nil && controller.model.document == nil && controller.book.document == nil && controller.translation.document == nil))
    }
    var inputHint: String {
        switch displayedSource {
        case .selection: "Select a passage in another app, then read it here."
        case .clipboard: "Copy a passage, then read it here."
        case .screen: "Choose an area of the screen to read."
        case .video: "Use a video link to read its transcript."
        case .media: "Choose a local audio or video file."
        case .book: "Open a PDF or EPUB and choose what to read."
        case .translation: "Copy a passage and choose its translation language."
        }
    }
    private var canOpenCurrentResult: Bool {
        !sourceStaged && !busy && !retiring && error == nil && controller.model.pendingCount == 0 && presentation.receipt != nil && !presentation.isShowingPreviousReceipt
    }
    var homeActionLabel: String {
        if !busy && !retiring && displayedSource == .video { return "Read transcript" }
        if !busy && !retiring && displayedSource == .clipboard && controller.sampleTextCapture == nil { return "Read clipboard" }
        if canOpenCurrentResult { return "Open result" }
        guard isChoosingInput else { return primaryLabel }
        switch displayedSource {
        case .selection: return "Read selected text"
        case .clipboard: return "Read clipboard"
        case .screen: return "Select screen area"
        case .video: return "Enter video link"
        case .media: return "Choose media file"
        case .book: return "Open book"
        case .translation: return "Translate clipboard"
        }
    }
    func performHomeAction() {
        if !busy && !retiring && displayedSource == .video {
            sourceStaged = false
            controller.readVideoLink(videoLink)
        } else if !busy && !retiring && displayedSource == .clipboard && controller.sampleTextCapture == nil {
            chooseSource(.clipboard)
        } else if canOpenCurrentResult { controller.expandReceipt() }
        else if isChoosingInput { chooseSource(displayedSource) }
        else { performPrimary() }
    }
    var allowsSourceLanguage: Bool { inputDestination != .translation }
    var outputLanguage: String {
        switch inputDestination {
        case .translation: controller.translation.target
        case .book: controller.book.language
        default: controller.model.language
        }
    }
    var primaryLabel: String {
        if busy { return "Cancel" }
        if retiring { return "Finishing cancellation…" }
        if sourceStaged { return selectedSource == .translation ? "Translate" : selectedSource == .book ? "Choose scope" : "Read" }
        if operationDestination == .library { return "Open Library" }
        if operationDestination == .book { return "Choose scope" }
        if operationDestination == .translation { return error == nil ? "Translate" : "Retry" }
        if controller.model.pendingCount > 0 { return "Read waiting capture" }
        if error != nil && !controller.model.canRetry { return "Operation controls" }
        return error == nil ? "Read" : "Retry"
    }
    func performPrimary() {
        if busy {
            switch operationDestination {
            case .translation: controller.cancelTranslation()
            case .book: controller.book.cancel(); controller.book.questions.cancel()
            default: controller.cancel()
            }
        } else if !retiring {
            if sourceStaged {
                if selectedSource == .book, controller.book.document != nil {
                    sourceStaged = false; openControls(.book)
                } else { chooseSource(selectedSource) }
                return
            }
            switch operationDestination {
            case .library: openControls(.library)
            case .book: openControls(.book)
            case .translation:
                if controller.translation.document != nil { controller.retryTranslation() }
                else { controller.translateClipboard() }
            case .summary:
                if controller.model.pendingCount > 0 { controller.nextCapture() }
                else if controller.model.canRetry { controller.retryReading() }
                else if error != nil { openControls(.summary) }
                else { controller.readSelection() }
            }
        }
    }
}
