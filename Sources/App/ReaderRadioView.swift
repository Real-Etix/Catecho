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
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(localize(actions.status)).font(.system(size: 9, weight: .medium, design: .monospaced))
                .accessibilityAddTraits(.updatesFrequently)
            Text(actions.sourceTitle ?? localize(actions.title)).font(.system(size: 25, weight: .medium, design: .serif))
                .lineLimit(2).minimumScaleFactor(0.75).frame(maxWidth: .infinity, alignment: .leading)
            Text(localize(actions.context)).font(.system(size: 11)).lineLimit(1).help(localize(actions.context))
            if let progress = book.progress, actions.operationDestination == .book, book.isBusy {
                Text("\(progress.completedRequests) / \(progress.estimatedRequests)").font(.system(size: 10, design: .monospaced))
            }
            Spacer(minLength: 0)
            Rectangle().fill(Color.radioInk.opacity(0.3)).frame(height: 0.6)
            HStack(spacing: 7) {
                Text(localize("Source") + ": " + localize(actions.sourceLabel)).font(.system(size: 10, weight: .medium, design: .monospaced))
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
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
                    Image(systemName: "slider.horizontal.3").frame(width: 20, height: 24)
                }.menuStyle(.borderlessButton).fixedSize()
                    .help(localize("Operation controls")).accessibilityLabel(localize("Operation controls"))
            }
            ReaderLanguageControl(value: actions.outputLanguage, allowsSource: actions.allowsSourceLanguage,
                                  localize: localize, select: actions.stageLanguage)
                .disabled(actions.busy || actions.retiring)
            Button { actions.performPrimary() } label: {
                Text(localize(actions.primaryLabel)).font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 30).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .background(Color.radioInk, in: RoundedRectangle(cornerRadius: 5)).foregroundStyle(Color.radioCream)
                .disabled(actions.retiring)
            if actions.layout.style == .displayOnly, presentation.receipt != nil {
                Button(localize("Open result")) { actions.controller.expandReceipt() }.buttonStyle(.link).font(.system(size: 11))
            }
        }.foregroundStyle(Color.radioInk)
    }
}
