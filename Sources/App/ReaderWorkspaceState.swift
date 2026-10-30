import AppKit
import Combine

/// Retained presentation and local drafts. Navigation never owns or cancels jobs.
@MainActor final class ReaderWorkspaceState: ObservableObject {
    @Published private(set) var localizationRevision: UInt64 = 0
    func localizationDidChange() { localizationRevision &+= 1 }
    @Published private(set) var savingSnapshotID: String?
    func recordSave(of snapshot: ReaderReceiptSnapshot) { savingSnapshotID = snapshot.id }
    func saveFeedback(for snapshot: ReaderReceiptSnapshot) -> String? {
        guard savingSnapshotID == snapshot.id else { return nil }
        return snapshot.kind == .bookSummary ? (books.error ?? books.status) : (library.error ?? library.status)
    }
    @Published var firstPage = "1"
    @Published var lastPage = "1"
    let presentation: ReaderPresentationModel
    private let reader: ReaderModel
    private let library: ReaderLibraryModel
    private let book: ReaderBookModel
    private let books: ReaderBookLibraryModel
    private let translation: ReaderTranslationModel
    init(presentation: ReaderPresentationModel, reader: ReaderModel, library: ReaderLibraryModel,
         book: ReaderBookModel, books: ReaderBookLibraryModel, translation: ReaderTranslationModel) {
        self.presentation = presentation; self.reader = reader; self.library = library
        self.book = book; self.books = books; self.translation = translation
        restorePageDraft()
    }
    var operationDestination: ReaderPresentationModel.Destination? {
        if reader.isBusy || reader.hasPendingWork { return .summary }
        if book.isBusy || book.hasPendingWork { return .book }
        if translation.isBusy || translation.hasPendingWork { return .translation }
        return nil
    }
    func navigate(_ destination: ReaderPresentationModel.Destination) {
        presentation.route(to: destination)
    }
    func showLibrary(category: ReaderPresentationModel.LibraryCategory? = nil) {
        presentation.showLibrary(category: category)
        loadLibraryCategory()
    }
    func selectLibraryCategory(_ category: ReaderPresentationModel.LibraryCategory) {
        presentation.selectLibraryCategory(category); loadLibraryCategory()
    }
    private func loadLibraryCategory() {
        if presentation.libraryCategory == .readings { library.show(); books.dismiss() }
        else { books.show(); library.dismiss() }
    }
    /// Arrival may reveal counts, but may not displace another lane's controls.
    func revealIncoming(_ destination: ReaderPresentationModel.Destination) {
        guard !reader.isBusy, !reader.hasPendingWork, !book.isBusy, !book.hasPendingWork,
              !translation.isBusy, !translation.hasPendingWork else { return }
        navigate(destination)
    }
    func focusSource(_ id: Int, in destination: ReaderPresentationModel.Destination) {
        guard let snapshot = presentation.snapshotForDestination(destination),
              snapshot.sources.contains(where: { $0.id == id }) else { return }
        presentation.expandReceipt(snapshot); presentation.focusSource(id)
    }
    func restorePageDraft() {
        let draft = ReaderBookPageRangeDraft(book: book)
        firstPage = draft.firstPage; lastPage = draft.lastPage
    }
    static func windowFrame(visibleFrame: CGRect, radioFrame: CGRect?) -> CGRect {
        let size = CGSize(width: min(620, visibleFrame.width), height: min(690, visibleFrame.height))
        var origin = CGPoint(x: visibleFrame.midX - size.width / 2, y: visibleFrame.midY - size.height / 2)
        if let radioFrame {
            if radioFrame.maxX + 16 + size.width <= visibleFrame.maxX { origin.x = radioFrame.maxX + 16 }
            else if radioFrame.minX - 16 - size.width >= visibleFrame.minX { origin.x = radioFrame.minX - 16 - size.width }
            origin.y = radioFrame.maxY - size.height
        }
        origin.x = min(max(origin.x, visibleFrame.minX), visibleFrame.maxX - size.width)
        origin.y = min(max(origin.y, visibleFrame.minY), visibleFrame.maxY - size.height)
        return CGRect(origin: origin, size: size)
    }
}
