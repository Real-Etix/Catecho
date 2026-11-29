import SwiftUI

/// Compact operation controls inside the incumbent LCD. The paper has its own
/// immutable result metadata; these controls describe the current operation.
struct ReaderRadioView: View {
    @ObservedObject var actions: ReaderRadioActions
    @ObservedObject var presentation: ReaderPresentationModel
    @ObservedObject var model: ReaderModel
    @ObservedObject var book: ReaderBookModel
    @ObservedObject var translation: ReaderTranslationModel
    let localize: (String) -> String
    init(actions: ReaderRadioActions, localize: @escaping (String) -> String) {
        self.actions = actions; self.localize = localize
        presentation = actions.presentation; model = actions.controller.model
        book = actions.controller.book; translation = actions.controller.translation
    }
    @ViewBuilder var body: some View {
        if let snapshot = presentation.expandedReceipt {
            RadioReceiptDetail(controller: actions.controller, snapshot: snapshot, localize: localize)
                .id(snapshot.id)
        } else if presentation.showsWorkspaceInRadio {
            actions.controller.workspaceView(inRadio: true)
        } else { operationControls }
    }
    private var operationControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(actions.isChoosingInput ? localize("Start a reading") : (actions.sourceTitle ?? localize(actions.title)))
                .font(.system(size: 23, weight: .medium, design: .serif)).lineLimit(2)
            Text(localize(actions.isChoosingInput ? actions.inputHint : (actions.busy || actions.retiring ? actions.status : actions.context)))
                .font(.system(size: 12)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.updatesFrequently)
            if let progress = book.progress, actions.operationDestination == .book, book.isBusy {
                Text("\(progress.completedRequests) / \(progress.estimatedRequests)").font(.system(size: 10, design: .monospaced))
            }
            Spacer(minLength: 0)
            ReaderChoice(title: localize("Source"), selection: Binding(get: { actions.displayedSource }, set: actions.stageSource),
                         options: actions.sources.map { ($0, localize($0.caption)) })
                .disabled(actions.busy || actions.retiring)
            if actions.displayedSource == .video {
                TextField(localize("Paste a YouTube or Bilibili BV link"), text: $actions.videoLink)
                    .accessibilityLabel(localize("Video link"))
                    .onSubmit { if !actions.videoLink.isEmpty && !actions.busy && !actions.retiring { actions.performHomeAction() } }
                    .onAppear { ReaderMediaInput.ensureEditingMenu() }
            }
            HStack {
                Text(localize("Output language")).font(.system(size: 10, weight: .medium, design: .monospaced))
                ReaderLanguageControl(value: actions.outputLanguage, allowsSource: actions.allowsSourceLanguage,
                                      localize: localize, select: actions.stageLanguage)
                    .disabled(actions.busy || actions.retiring)
            }
            HStack(spacing: 8) {
                Menu {
                    if presentation.receipt != nil {
                        Button(localize("Open result")) { actions.controller.expandReceipt() }
                    }
                    Text(localize("Chrome pages use Read with Catecho"))
                    Button(localize("Operation controls")) { actions.openControls(actions.operationDestination) }
                    if model.pendingCount > 0 {
                        Button(localize("Read waiting capture") + " (\(model.pendingCount))") { actions.controller.nextCapture() }
                            .disabled(actions.busy || actions.retiring)
                    }
                    if translation.pendingCount > 0 {
                        Button(localize("Waiting translations") + " (\(translation.pendingCount))") { actions.openControls(.translation) }
                        Button(localize("Clear waiting translations")) { actions.controller.clearWaitingTranslations() }
                    }
                } label: {
                    Text(localize("Options"))
                }.readerMenuSurface()
                Button { actions.performHomeAction() } label: {
                    Text(localize(actions.homeActionLabel)).font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 32).contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .background(Color.radioInk, in: RoundedRectangle(cornerRadius: 5)).foregroundStyle(Color.radioCream)
                    .disabled(actions.retiring || (actions.displayedSource == .video && !actions.busy && actions.videoLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
            }
            if actions.layout.style == .displayOnly, presentation.receipt != nil, actions.homeActionLabel != "Open result" {
                Button(localize("Open result")) { actions.controller.expandReceipt() }.buttonStyle(.link).font(.system(size: 11))
            }
        }.foregroundStyle(Color.radioInk)
    }
}

private struct RadioReceiptDetail: View {
    let controller: ReaderController
    let snapshot: ReaderReceiptSnapshot
    let localize: (String) -> String
    @ObservedObject var workspace: ReaderWorkspaceState
    @ObservedObject var library: ReaderLibraryModel
    @ObservedObject var books: ReaderBookLibraryModel
    init(controller: ReaderController, snapshot: ReaderReceiptSnapshot, localize: @escaping (String) -> String) {
        self.controller = controller; self.snapshot = snapshot; self.localize = localize
        workspace = controller.workspace; library = controller.library; books = controller.books
    }
    var body: some View {
        ReaderSnapshotDetail(snapshot: snapshot, presentation: controller.presentation, localize: localize,
            feedback: workspace.saveFeedback(for: snapshot), saving: library.isBusy || books.isBusy,
            operationError: snapshot.kind == .bookSummary && snapshot.id == controller.presentation.receipt?.id && !controller.presentation.isShowingPreviousReceipt ? controller.book.error : nil,
            onCopy: { controller.copyReceipt(snapshot) }, onSave: { controller.saveReceipt(snapshot) },
            onControls: controller.closeWorkspace, inRadio: true)
    }
}
