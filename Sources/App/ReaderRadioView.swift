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
        VStack(alignment: .leading, spacing: 7) {
            Text(localize(actions.status)).font(.system(size: 9, weight: .medium, design: .monospaced))
                .accessibilityAddTraits(.updatesFrequently)
            Text(actions.sourceTitle ?? localize(actions.title)).font(.system(size: 25, weight: .medium, design: .serif))
                .lineLimit(2).minimumScaleFactor(0.75).frame(maxWidth: .infinity, alignment: .leading)
            Text(localize(actions.context)).font(.system(size: 11)).lineLimit(2).help(localize(actions.context))
            if let progress = book.progress, actions.operationDestination == .book, book.isBusy {
                Text("\(progress.completedRequests) / \(progress.estimatedRequests)").font(.system(size: 10, design: .monospaced))
            }
            Spacer(minLength: 0)
            Rectangle().fill(Color.radioInk.opacity(0.3)).frame(height: 0.6)
            HStack(spacing: 7) {
                Menu(localize("Source")) {
                    ForEach(ReaderRadioActions.Source.allCases, id: \.self) { source in
                        Button(localize(source.label)) { actions.chooseSource(source) }.disabled(actions.busy || actions.retiring)
                    }
                    Divider()
                    Text(localize("Chrome pages use Read with Catecho"))
                    Button(localize("Operation controls")) { actions.openControls(actions.operationDestination) }
                    if translation.pendingCount > 0 {
                        Button(localize("Waiting translations") + " (\(translation.pendingCount))") { actions.openControls(.translation) }
                        Button(localize("Clear waiting translations")) { actions.controller.clearWaitingTranslations() }
                    }
                }.fixedSize().menuStyle(.borderlessButton).frame(width: 76)
                Button(localize(actions.primaryLabel)) { actions.performPrimary() }
                    .buttonStyle(.plain).font(.system(size: 11, weight: .medium))
                    .frame(maxWidth: .infinity, minHeight: 30)
                    .background(Color.radioInk, in: RoundedRectangle(cornerRadius: 5)).foregroundStyle(Color.radioCream)
                    .disabled(actions.retiring)
            }
            HStack(spacing: 4) {
                Text(localize("Output")).font(.system(size: 9))
                Spacer(minLength: 0)
                Picker(localize("Output language"), selection: Binding(get: { actions.outputLanguage }, set: actions.stageLanguage)) {
                    if actions.operationDestination != .translation { Text(localize("Source language")).tag("source") }
                    Text("English").tag("en")
                    Text("简体中文").tag("zh-Hans")
                    Text("繁體中文").tag("zh-Hant")
                }.labelsHidden().pickerStyle(.menu).controlSize(.mini).fixedSize().disabled(actions.busy || actions.retiring)
            }
            if actions.layout.style == .displayOnly, presentation.receipt != nil {
                Button(localize("Open result")) { actions.controller.expandReceipt() }.buttonStyle(.link).font(.system(size: 11))
            }
        }.foregroundStyle(Color.radioInk)
    }
}
