import SwiftUI

struct ReaderWorkspaceView: View {
    @ObservedObject var reader: ReaderModel
    @ObservedObject var library: ReaderLibraryModel
    @ObservedObject var book: ReaderBookModel
    @ObservedObject var books: ReaderBookLibraryModel
    @ObservedObject var translation = ReaderTranslationModel()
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
    @State var showingBook = false
    var body: some View {
        Group {
            if books.isPresented {
                ReaderBookLibraryView(model: books, book: book, externalBusy: reader.isBusy || reader.hasPendingWork || translation.hasPendingWork,
                    onReader: { books.dismiss() }, onReadings: { books.dismiss(); library.show(); showingBook = false },
                    onOpen: { item in
                        if onOpenBook?(item) ?? false { showingBook = true }
                    }, onClose: onClose)
            } else if showingBook {
                ReaderBookView(model: book, library: books, onChoose: onBook,
                    onBack: { book.cancel(); book.questions.cancel(); showingBook = false }, onLibrary: { books.show() }, onClose: onClose, externalBusy: reader.isBusy || reader.hasPendingWork || translation.hasPendingWork, onSummarizeSelection: onSummarizeSelection, onSummarizeBook: onSummarizeBook, onAskSelection: onAskSelection, onAskBook: onAskBook)
            } else {
                ReaderView(model: reader, library: library, onSelection: onSelection, onClipboard: onClipboard,
                    onScreen: onScreen, onVideo: onVideo, onMediaFile: onMediaFile, onNext: onNext,
                    onCancel: onCancel, onClose: onClose, onBook: { showingBook = true; onBook() },
                    onBooksLibrary: { library.dismiss(); showingBook = true; books.show() }, externalBusy: book.isBusy || book.hasPendingWork || translation.hasPendingWork, onRetry: onRetry)
            }
        }.onChange(of: reader.revision) { _, _ in
            if reader.isBusy { showingBook = false; books.dismiss() }
        }
    }
}
