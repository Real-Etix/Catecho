import SwiftUI

/// Snapshot and callbacks remain bound to the slip for the entire panel lifetime.
struct ReaderDetachedReceiptView: View {
    let snapshot: ReaderReceiptSnapshot
    let layout: ReaderReceiptLayout
    private weak var controller: ReaderController?
    @ObservedObject private var workspace: ReaderWorkspaceState
    @ObservedObject private var library: ReaderLibraryModel
    @ObservedObject private var books: ReaderBookLibraryModel
    let onClose: () -> Void
    let onMove: () -> Void
    init(snapshot: ReaderReceiptSnapshot, layout: ReaderReceiptLayout, controller: ReaderController,
         onClose: @escaping () -> Void, onMove: @escaping () -> Void) {
        self.snapshot = snapshot; self.layout = layout; self.controller = controller
        workspace = controller.workspace; library = controller.library; books = controller.books
        self.onClose = onClose; self.onMove = onMove
    }
    var body: some View {
        ReaderReceiptSurface(snapshot: snapshot, layout: layout, localize: localize, feedProgress: 1, tornTop: true,
            saveFeedback: workspace.saveFeedback(for: snapshot), saveDisabled: library.isBusy || books.isBusy,
            onCopy: { controller?.copyReceipt($0) }, onSave: { controller?.saveReceipt($0) },
            onExpand: { controller?.expandReceipt($0, sourceID: $1) })
            .overlay(alignment: .top) {
                HStack(spacing: 0) {
                    WindowDragHandle(hint: localize("Drag to move receipt"), onFinished: onMove)
                        .accessibilityLabel(localize("Drag to move receipt"))
                    Button(action: onClose) { Image(systemName: "xmark").font(.system(size: 9)).frame(width: 24, height: 20) }
                        .buttonStyle(.plain).help(localize("Close receipt")).accessibilityLabel(localize("Close receipt"))
                }.frame(height: layout.paperHeight < 230 ? 20 : 34, alignment: .top)
            }
            .onExitCommand(perform: onClose)
            .preferredColorScheme(.light)
    }
    private func localize(_ value: String) -> String { controller?.localize(value) ?? value }
}
