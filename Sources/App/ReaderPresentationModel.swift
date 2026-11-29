import Foundation
import Combine
import CryptoKit

/// Presentation only: observing, routing and retaining results never starts a job.
@MainActor final class ReaderPresentationModel: ObservableObject {
    enum Mode { case feed, reader }
    enum Destination { case summary, book, translation, library }
    enum LibraryCategory { case readings, books }
    /// A projection of controller-owned capture work, never a second job owner.
    enum CaptureState { case idle, active, retiring }
    @Published private(set) var captureState: CaptureState = .idle
    @Published var showsWorkspaceInRadio = false
    @Published private(set) var mode: Mode = .feed
    @Published private(set) var destination: Destination = .summary
    @Published private(set) var libraryCategory: LibraryCategory = .readings
    @Published private(set) var receipt: ReaderReceiptSnapshot?
    @Published private(set) var expandedReceipt: ReaderReceiptSnapshot?
    @Published private(set) var printRevision: UInt64 = 0
    @Published private(set) var pendingPrintRevision: UInt64?
    @Published private(set) var isBusy = false
    @Published private(set) var hasPendingWork = false
    @Published private(set) var isShowingPreviousReceipt = false
    @Published private(set) var focusedSourceID: Int?
    @Published private(set) var sourceFocusRevision = UUID()
    @Published private(set) var suppressedReceiptIDs: Set<String> = []
    var attachedReceipt: ReaderReceiptSnapshot? { receipt.flatMap { suppressedReceiptIDs.contains($0.id) ? nil : $0 } }
    func suppressAttachedReceipt(_ snapshot: ReaderReceiptSnapshot) { suppressedReceiptIDs.insert(snapshot.id) }
    var presentationDidChange: (@MainActor () -> Void)?

    private enum Lane: String, CaseIterable { case reading, book, question, translation }
    private let reader: ReaderModel
    private let book: ReaderBookModel
    private let translation: ReaderTranslationModel
    private var subscriptions: Set<AnyCancellable> = []
    private var generations: [Lane: UUID] = [:]
    private var seen: [Lane: String] = [:]
    private var receiptLane: Lane?
    private var latestRequestLane: Lane?
    // Keep the retained result previous after selector cancellation or failure,
    // without assigning a new result identity before capture succeeds.
    private var awaitingCaptureResult = false
    private var invalidKeys = Set(Lane.allCases)
    private var cachedKeys: [Lane: String] = [:]
    private var dirty: [Lane] = []
    private var scheduled = false

    init(reader: ReaderModel, book: ReaderBookModel, translation: ReaderTranslationModel) {
        self.reader = reader; self.book = book; self.translation = translation
        for lane in Lane.allCases { generations[lane] = UUID() }
        observe(reader, busy: reader.$isBusy, lane: .reading)
        observe(book, busy: book.$isBusy, lane: .book)
        observe(book.questions, busy: book.questions.$isBusy, lane: .question)
        observe(translation, busy: translation.$isBusy, lane: .translation)
        invalidate(reader.$summary, lane: .reading)
        invalidate(reader.$document, lane: .reading)
        invalidate(reader.$resultLanguage, lane: .reading)
        invalidate(book.$result, lane: .book)
        invalidate(book.questions.$result, lane: .question)
        invalidate(translation.$result, lane: .translation)
        invalidate(translation.$document, lane: .translation)
        invalidate(translation.$resultLanguage, lane: .translation)
        refresh(Lane.allCases, printing: false)
    }
    private func observe<T: ObservableObject>(_ model: T, busy: Published<Bool>.Publisher, lane: Lane) where T.ObjectWillChangePublisher == ObservableObjectPublisher {
        model.objectWillChange.sink { [weak self] _ in self?.schedule(lane) }.store(in: &subscriptions)
        // Published's supplied value is safe to use before assignment. Only the
        // request generation changes here; all multi-field snapshots happen later.
        busy.removeDuplicates().sink { [weak self] value in
            if value {
                self?.generations[lane] = UUID(); self?.invalidKeys.insert(lane)
                self?.latestRequestLane = lane; self?.awaitingCaptureResult = false
            }
        }.store(in: &subscriptions)
    }
    private func invalidate<T>(_ publisher: Published<T>.Publisher, lane: Lane) {
        publisher.sink { [weak self] _ in self?.invalidKeys.insert(lane) }.store(in: &subscriptions)
    }
    private func schedule(_ lane: Lane) {
        if !dirty.contains(lane) { dirty.append(lane) }
        guard !scheduled else { return }; scheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            let lanes = self.dirty; self.dirty = []; self.scheduled = false
            self.refresh(lanes, printing: true)
        }
    }
    /// Called by the controller on activity changes and final owned-work drain.
    /// Capture alone cannot invalidate a result identity or create a print.
    func updateCaptureState(_ value: CaptureState) {
        guard captureState != value else { return }
        captureState = value
        if value == .active { awaitingCaptureResult = true; latestRequestLane = .reading }
        updateOperationState(); presentationDidChange?()
    }
    func setMode(_ value: Mode) { mode = value; presentationDidChange?() }
    func route(to value: Destination) {
        mode = .reader; destination = value; expandedReceipt = nil; focusedSourceID = nil
        presentationDidChange?()
    }
    func showLibrary(category: LibraryCategory? = nil) {
        if let category { libraryCategory = category }
        route(to: .library)
    }
    func selectLibraryCategory(_ value: LibraryCategory) { libraryCategory = value; presentationDidChange?() }
    /// Read-only adapter access preserves a lane's canonical result identity even
    /// when another lane currently owns the paper. It never publishes or prints.
    func snapshotForDestination(_ destination: Destination) -> ReaderReceiptSnapshot? {
        let lane: Lane
        switch destination {
        case .summary: lane = .reading
        case .book: lane = book.pane == .ask ? .question : .book
        case .translation: lane = .translation
        case .library: return nil
        }
        guard !busy(lane), let id = key(lane) else { return nil }
        if receipt?.id == id { return receipt }
        if expandedReceipt?.id == id { return expandedReceipt }
        return snapshot(lane, id: id)
    }
    func expandReceipt(_ snapshot: ReaderReceiptSnapshot? = nil) {
        guard let receipt = snapshot ?? receipt else { return }
        mode = .reader; destination = Self.destination(for: receipt.kind); expandedReceipt = receipt
        focusedSourceID = nil; presentationDidChange?()
    }
    func focusSource(_ id: Int) {
        guard (expandedReceipt ?? receipt)?.sources.contains(where: { $0.id == id }) == true else { return }
        if expandedReceipt == nil { expandReceipt() }
        focusedSourceID = id; sourceFocusRevision = UUID(); presentationDidChange?()
    }
    /// Consume centrally so reveal, settings and a newly mounted view cannot replay.
    @discardableResult func consumePrintRevision() -> UInt64? {
        let value = pendingPrintRevision; pendingPrintRevision = nil; return value
    }
    /// Call synchronously after the existing validated model restore succeeds.
    /// This records its current lane identity before deferred observation runs.
    func presentRestoredReading(_ item: ReaderLibraryItem) {
        guard let snapshot = try? ReaderReceiptSnapshot.reading(id: key(.reading) ?? "saved-reading:" + item.id,
            document: ReaderDocument(capture: item.capture), summary: item.summary, language: item.language) else { return }
        presentRestored(snapshot, lane: .reading)
    }
    func presentRestoredBook(_ item: ReaderBookLibraryItem) {
        guard let snapshot = try? ReaderReceiptSnapshot.book(id: key(.book) ?? "saved-book:" + item.id,
            document: item.document, result: item.result) else { return }
        presentRestored(snapshot, lane: .book)
    }
    private func presentRestored(_ snapshot: ReaderReceiptSnapshot, lane: Lane) {
        awaitingCaptureResult = false
        suppressedReceiptIDs.remove(snapshot.id)
        seen[lane] = key(lane); receipt = snapshot; receiptLane = lane; latestRequestLane = lane
        expandedReceipt = snapshot; mode = .reader; destination = Self.destination(for: snapshot.kind)
        focusedSourceID = nil; pendingPrintRevision = nil; updateOperationState(); presentationDidChange?()
    }
    private func refresh(_ lanes: [Lane], printing: Bool) {
        for lane in lanes {
            guard !busy(lane), let id = key(lane), seen[lane] != id, let snapshot = snapshot(lane, id: id) else { continue }
            awaitingCaptureResult = false
            seen[lane] = id; receipt = snapshot; receiptLane = lane
            if printing {
                printRevision += 1; pendingPrintRevision = printRevision
                mode = .reader
            }
        }
        updateOperationState(); presentationDidChange?()
    }
    private func updateOperationState() {
        isBusy = captureState == .active || reader.isBusy || book.isBusy || book.questions.isBusy || translation.isBusy
        hasPendingWork = captureState != .idle || reader.hasPendingWork || book.hasPendingWork || translation.hasPendingWork
        isShowingPreviousReceipt = receipt.map { value in
            receiptLane.map { lane in
                isBusy || awaitingCaptureResult || (latestRequestLane.map { $0 != lane } ?? false) || key(lane) != value.id
            } ?? false
        } ?? false
    }
    private func busy(_ lane: Lane) -> Bool {
        switch lane { case .reading: reader.isBusy; case .book: book.isBusy; case .question: book.questions.isBusy; case .translation: translation.isBusy }
    }
    private func key(_ lane: Lane) -> String? {
        guard invalidKeys.contains(lane) else { return cachedKeys[lane] }
        invalidKeys.remove(lane)
        let value = computeKey(lane); cachedKeys[lane] = value
        return value
    }
    private func computeKey(_ lane: Lane) -> String? {
        let identity: String
        switch lane {
        case .reading:
            guard let summary = reader.summary, let document = reader.document, let language = reader.resultLanguage,
                  let data = try? ReaderBookEncoding.encode(summary), let capture = try? ReaderBookEncoding.encode(document.capture) else { return nil }
            identity = digest(data + capture) + language
        case .book:
            guard let result = book.result, let data = try? ReaderBookEncoding.encode(result) else { return nil }
            identity = digest(data)
        case .question:
            guard let result = book.questions.result, let text = book.questions.copyText() else { return nil }
            identity = result.documentID + digest(Data(text.utf8))
        case .translation:
            guard let result = translation.result, let document = translation.document, let language = translation.resultLanguage,
                  let data = try? ReaderBookEncoding.encode(result), let selection = try? ReaderBookEncoding.encode(document.selection) else { return nil }
            identity = digest(data + selection) + language
        }
        return lane.rawValue + ":" + generations[lane]!.uuidString + ":" + identity
    }
    private func snapshot(_ lane: Lane, id: String) -> ReaderReceiptSnapshot? {
        switch lane {
        case .reading:
            guard let document = reader.document, let summary = reader.summary, let language = reader.resultLanguage else { return nil }
            return try? .reading(id: id, document: document, summary: summary, language: language)
        case .book:
            guard let document = book.document, let result = book.result else { return nil }
            return try? .book(id: id, document: document, result: result)
        case .question:
            guard let document = book.document, let result = book.questions.result, let text = book.questions.copyText() else { return nil }
            return try? .question(id: id, document: document, result: result, copyText: text)
        case .translation:
            guard let document = translation.document, let result = translation.result, let language = translation.resultLanguage else { return nil }
            return try? .translation(id: id, document: document, result: result, language: language, copyText: translation.copyAll)
        }
    }
    private func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    private static func destination(for kind: ReaderReceiptSnapshot.Kind) -> Destination {
        switch kind { case .summary, .transcript: .summary; case .bookSummary, .bookAnswer: .book; case .translation: .translation }
    }
}
