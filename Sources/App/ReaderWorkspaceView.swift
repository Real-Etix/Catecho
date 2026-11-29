import SwiftUI

struct ReaderWorkspaceView: View {
    @ObservedObject var reader: ReaderModel
    @ObservedObject var library: ReaderLibraryModel
    @ObservedObject var book: ReaderBookModel
    @ObservedObject var books: ReaderBookLibraryModel
    @ObservedObject var translation: ReaderTranslationModel
    @ObservedObject var presentation: ReaderPresentationModel
    @ObservedObject var state: ReaderWorkspaceState
    var inRadio: Bool
    var localize: (String) -> String = { $0 }
    var onBook: () -> Void = {}
    var onSelection: () -> Void = {}
    var onClipboard: () -> Void = {}
    var onScreen: () -> Void = {}
    var onVideo: () -> Void = {}
    var onMediaFile: () -> Void = {}
    var onNext: () -> Void = {}
    var onCancel: () -> Void = {}
    var onClose: () -> Void = {}
    var onRetry: (() -> Void)? = nil
    var onSummarizeSelection: (() -> Void)? = nil
    var onSummarizeBook: (() -> Void)? = nil
    var onAskSelection: (() -> Void)? = nil
    var onAskBook: (() -> Void)? = nil
    var onOpenBook: ((ReaderBookLibraryItem) -> Bool)? = nil
    var onOpenReading: ((ReaderLibraryItem) -> Bool)? = nil
    var onTranslate: () -> Void = {}
    var onTranslateClipboard: () -> Void = {}
    var onCancelTranslation: () -> Void = {}
    var onClearWaiting: () -> Void = {}
    var onCopyReceipt: () -> Void = {}
    var onSaveReceipt: () -> Void = {}
    var onSaveSnapshot: ((ReaderReceiptSnapshot) -> Void)? = nil
    @MainActor init(reader: ReaderModel, library: ReaderLibraryModel, book: ReaderBookModel, books: ReaderBookLibraryModel,
         translation: ReaderTranslationModel? = nil,
         presentation: ReaderPresentationModel? = nil, state: ReaderWorkspaceState? = nil,
         localize: @escaping (String) -> String = { $0 },
         onBook: @escaping () -> Void = {},
         onSelection: @escaping () -> Void = {},
         onClipboard: @escaping () -> Void = {},
         onScreen: @escaping () -> Void = {},
         onVideo: @escaping () -> Void = {},
         onMediaFile: @escaping () -> Void = {},
         onNext: @escaping () -> Void = {},
         onCancel: @escaping () -> Void = {},
         onClose: @escaping () -> Void = {},
         onRetry: (() -> Void)? = nil,
         onSummarizeSelection: (() -> Void)? = nil,
         onSummarizeBook: (() -> Void)? = nil,
         onAskSelection: (() -> Void)? = nil,
         onAskBook: (() -> Void)? = nil,
         onOpenBook: ((ReaderBookLibraryItem) -> Bool)? = nil,
         onOpenReading: ((ReaderLibraryItem) -> Bool)? = nil,
         onTranslate: @escaping () -> Void = {},
         onTranslateClipboard: @escaping () -> Void = {},
         onCancelTranslation: @escaping () -> Void = {},
         onClearWaiting: @escaping () -> Void = {},
         onCopyReceipt: @escaping () -> Void = {},
         onSaveReceipt: @escaping () -> Void = {},
         onSaveSnapshot: ((ReaderReceiptSnapshot) -> Void)? = nil,
         showingBook: Bool = false, inRadio: Bool = false) {
        self.inRadio = inRadio
        let translation = translation ?? ReaderTranslationModel()
        self.reader = reader; self.library = library; self.book = book; self.books = books; self.translation = translation
        let resolved = presentation ?? ReaderPresentationModel(reader: reader, book: book, translation: translation)
        self.presentation = resolved
        self.state = state ?? ReaderWorkspaceState(presentation: resolved, reader: reader, library: library, book: book, books: books, translation: translation)
        if presentation == nil {
            if books.isPresented { resolved.showLibrary(category: .books) }
            else if library.isPresented { resolved.showLibrary(category: .readings) }
            else { resolved.route(to: showingBook ? .book : .summary) }
        }
        self.localize = localize
        self.onBook = onBook
        self.onSelection = onSelection
        self.onClipboard = onClipboard
        self.onScreen = onScreen
        self.onVideo = onVideo
        self.onMediaFile = onMediaFile
        self.onNext = onNext
        self.onCancel = onCancel
        self.onClose = onClose
        self.onRetry = onRetry
        self.onSummarizeSelection = onSummarizeSelection
        self.onSummarizeBook = onSummarizeBook
        self.onAskSelection = onAskSelection
        self.onAskBook = onAskBook
        self.onOpenBook = onOpenBook
        self.onOpenReading = onOpenReading
        self.onTranslate = onTranslate
        self.onTranslateClipboard = onTranslateClipboard
        self.onCancelTranslation = onCancelTranslation
        self.onClearWaiting = onClearWaiting
        self.onCopyReceipt = onCopyReceipt
        self.onSaveReceipt = onSaveReceipt
        self.onSaveSnapshot = onSaveSnapshot
    }
    private var externalReadingBusy: Bool { presentation.captureState != .idle || book.isBusy || book.hasPendingWork || translation.hasPendingWork }
    private var externalBookBusy: Bool { presentation.captureState != .idle || reader.isBusy || reader.hasPendingWork || translation.hasPendingWork }
    var body: some View {
        VStack(spacing: 0) {
            if inRadio && presentation.destination != .library {
                HStack {
                    Menu {
                        ForEach([ReaderPresentationModel.Destination.summary, .book, .translation, .library], id: \.self) { destination in
                            Button(localize(title(destination))) {
                                if destination == .library { state.showLibrary() } else { state.navigate(destination) }
                            }
                        }
                        Divider()
                        ReaderSourceMenuItems(localize: localize, onSelection: onSelection, onClipboard: onClipboard,
                            onScreen: onScreen, onVideo: onVideo, onMediaFile: onMediaFile,
                            onBook: { state.navigate(.book); onBook() }, onTranslateClipboard: onTranslateClipboard)
                            .disabled(reader.isBusy || externalReadingBusy)
                    } label: { Text(localize(title(presentation.destination))) }.readerMenuSurface()
                    Spacer()
                    Button(localize("Back to Reader"), action: onClose)
                }.padding(.bottom, 4)
            } else if !inRadio {
                ReaderWorkspaceChrome(presentation: presentation, localize: localize,
                    onNavigate: state.navigate, onLibrary: { state.showLibrary() }, onClose: onClose,
                    onSelection: onSelection, onClipboard: onClipboard, onScreen: onScreen, onVideo: onVideo,
                    onMediaFile: onMediaFile, onBook: { state.navigate(.book); onBook() }, onTranslateClipboard: onTranslateClipboard,
                    sourcesBusy: reader.isBusy || externalReadingBusy)
            }
            if presentation.captureState != .idle {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(localize(presentation.captureState == .active ? "Capturing screen area…" : "Finishing cancellation…"))
                        .accessibilityAddTraits(.updatesFrequently)
                    Spacer()
                    if presentation.captureState == .active { Button(localize("Cancel"), action: onCancel) }
                }.font(.system(size: 12)).padding(.horizontal, 20).padding(.vertical, 10)
            }
            if presentation.destination == .library {
                if inRadio {
                    libraryHeader
                } else {
                    Picker(localize("Library"), selection: Binding(get: { presentation.libraryCategory }, set: state.selectLibraryCategory)) {
                        Text(localize("Readings")).tag(ReaderPresentationModel.LibraryCategory.readings)
                        Text(localize("Books")).tag(ReaderPresentationModel.LibraryCategory.books)
                    }.pickerStyle(.segmented).padding(.horizontal, 20).padding(.top, 12)
                }
            }
            if inRadio {
                ScrollView { panes }.id(presentation.destination).clipped()
            } else { panes }

        }.environment(\.readerText, localize).environment(\.readerRadioLayout, inRadio).controlSize(inRadio ? .small : .regular)
            .background(inRadio ? Color.clear : Color.radioCream).foregroundStyle(Color.radioInk)
            .tint(Color(red: 0.27, green: 0.36, blue: 0.25)).preferredColorScheme(.light)
    }
    private var libraryHeader: some View {
        let readings = presentation.libraryCategory == .readings
        return VStack(spacing: 6) {
            HStack(spacing: 2) {
                ForEach([ReaderPresentationModel.LibraryCategory.readings, .books], id: \.self) { category in
                    let selected = category == presentation.libraryCategory
                    Button { if !selected { state.selectLibraryCategory(category) } } label: {
                        Text(localize(category == .readings ? "Readings" : "Books"))
                            .font(.system(size: 12, weight: selected ? .semibold : .regular))
                            .frame(maxWidth: .infinity, minHeight: 25)
                            .background(selected ? Color.radioCream : .clear, in: RoundedRectangle(cornerRadius: 3))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                }
            }.padding(2).background(Color.radioInk.opacity(0.10), in: RoundedRectangle(cornerRadius: 5))
            HStack(spacing: 6) {
                TextField(localize(readings ? "Search saved readings" : "Search saved books"),
                    text: readings ? $library.query : $books.query)
                    .onSubmit { if readings { library.search() } else { books.search() } }
                Button(localize("Search")) { if readings { library.search() } else { books.search() } }
                    .fixedSize().keyboardShortcut(.return, modifiers: .command)
            }
        }.padding(.bottom, 5)
    }
    private func title(_ destination: ReaderPresentationModel.Destination) -> String {
        switch destination {
        case .summary: "Summary"
        case .book: "Book"
        case .translation: "Translation"
        case .library: "Library"
        }
    }
    private var panes: some View {
        ZStack {
                readingControls.workspaceDestination(isActive(.summary))
                bookControls.workspaceDestination(isActive(.book))
                ReaderTranslationView(model: translation, onTranslate: onTranslate, onClipboard: onTranslateClipboard,
                    onCancel: onCancelTranslation, onClearWaiting: onClearWaiting, onClose: onClose, onSource: { state.focusSource($0, in: .translation) }, embedded: true)
                    .workspaceDestination(isActive(.translation))
                ReaderLibraryView(model: library, reader: reader, onClose: onClose, externalBusy: externalReadingBusy,
                    onOpen: onOpenReading, embedded: true)
                    .workspaceDestination(presentation.destination == .library && presentation.libraryCategory == .readings)
                ReaderBookLibraryView(model: books, book: book, externalBusy: externalBookBusy,
                    onOpen: { _ = onOpenBook?($0) }, onClose: onClose, embedded: true)
                    .workspaceDestination(presentation.destination == .library && presentation.libraryCategory == .books)
                if let snapshot = presentation.expandedReceipt, presentation.destination != .library {
                    ReaderSnapshotDetail(snapshot: snapshot, presentation: presentation, localize: localize,
                        feedback: state.saveFeedback(for: snapshot),
                        saving: library.isBusy || books.isBusy,
                        operationError: snapshot.id == presentation.receipt?.id && !presentation.isShowingPreviousReceipt && snapshot.kind == .bookSummary ? book.error : nil, onCopy: onCopyReceipt, onSave: onSaveReceipt,
                        onControls: { state.navigate(state.operationDestination ?? presentation.destination) })
                        .id(snapshot.id)
                }
            }
    }
    var readingControls: ReaderView {
        ReaderView(model: reader, library: library, onSelection: onSelection, onClipboard: onClipboard,
                    onScreen: onScreen, onVideo: onVideo, onMediaFile: onMediaFile, onNext: onNext,
                    onCancel: onCancel, onClose: onClose, onBook: onBook, externalBusy: externalReadingBusy, onRetry: onRetry, onSave: embeddedSave(.summary), saveFeedback: embeddedFeedback(.summary), onSource: { state.focusSource($0, in: .summary) }, embedded: true, accessibilityActive: isActive(.summary), localize: localize)

    }
    var bookControls: ReaderBookView {
        ReaderBookView(model: book, library: books, onChoose: onBook,
                    onBack: { state.navigate(.summary) }, onLibrary: { state.showLibrary(category: .books) }, onClose: onClose,
                    externalBusy: externalBookBusy, onSave: embeddedSave(.book), saveFeedback: embeddedFeedback(.book), onSummarizeSelection: onSummarizeSelection, onSummarizeBook: onSummarizeBook,
                    onAskSelection: onAskSelection, onAskBook: onAskBook,
                    firstPageDraft: $state.firstPage, lastPageDraft: $state.lastPage, onSource: { state.focusSource($0, in: .book) }, embedded: true, accessibilityActive: isActive(.book))

    }
    private func embeddedSave(_ destination: ReaderPresentationModel.Destination) -> (() -> Void)? {
        guard let onSaveSnapshot else { return nil }
        return { if let snapshot = presentation.snapshotForDestination(destination) { onSaveSnapshot(snapshot) } }
    }
    private func embeddedFeedback(_ destination: ReaderPresentationModel.Destination) -> (() -> String?)? {
        guard onSaveSnapshot != nil else { return nil }
        return { presentation.snapshotForDestination(destination).flatMap { state.saveFeedback(for: $0) } }
    }
    private func isActive(_ destination: ReaderPresentationModel.Destination) -> Bool {
        presentation.destination == destination && presentation.expandedReceipt == nil
    }
}
private extension View {
    func workspaceDestination(_ active: Bool) -> some View {
        modifier(ReaderDestinationVisibility(active: active))
    }
}

private struct ReaderDestinationVisibility: ViewModifier {
    @Environment(\.readerRadioLayout) var inRadio
    let active: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if inRadio {
            if active { content }
        } else {
            content.opacity(active ? 1 : 0).allowsHitTesting(active).disabled(!active).accessibilityHidden(!active)
        }
    }
}

private struct ReaderRadioLayoutKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var readerRadioLayout: Bool {
        get { self[ReaderRadioLayoutKey.self] }
        set { self[ReaderRadioLayoutKey.self] = newValue }
    }
}

struct ReaderPaneScroll<Content: View>: View {
    @Environment(\.readerRadioLayout) var inRadio
    @ViewBuilder var content: () -> Content
    var body: some View {
        if inRadio { content() } else { ScrollView { content() } }
    }
}
