import SwiftUI

struct ReaderBookView: View {
    @ObservedObject var model: ReaderBookModel
    @ObservedObject var library: ReaderBookLibraryModel
    var onChoose: () -> Void = {}
    var onBack: () -> Void = {}
    var onLibrary: () -> Void = {}
    var onClose: () -> Void = {}
    var externalBusy = false
    var onSave: (() -> Void)? = nil
    var saveFeedback: (() -> String?)? = nil
    var libraryFeedback: String? {
        if let saveFeedback { return saveFeedback() }
        return library.feedback(for: model)
    }
    @MainActor func saveIfAvailable() {
        guard !library.isBusy, !model.isBusy, !model.questions.isBusy, !externalBusy else { return }
        if let onSave { onSave() } else { library.save(book: model) }
    }
    var onSummarizeSelection: (() -> Void)? = nil
    var onSummarizeBook: (() -> Void)? = nil
    var onAskSelection: (() -> Void)? = nil
    var onAskBook: (() -> Void)? = nil
    @MainActor func summarizeSelectionIfAvailable() {
        guard !externalBusy, !model.isBusy, !model.questions.hasPendingWork else { return }
        if let onSummarizeSelection { onSummarizeSelection() } else { model.summarizeSelection() }
    }
    @MainActor func summarizeBookIfAvailable() {
        guard !externalBusy, !model.isBusy, !model.questions.hasPendingWork else { return }
        if let onSummarizeBook { onSummarizeBook() } else { model.summarizeBook() }
    }
    var firstPageDraft: Binding<String>? = nil
    var lastPageDraft: Binding<String>? = nil
    private var firstPageBinding: Binding<String> { firstPageDraft ?? $firstPage }
    private var lastPageBinding: Binding<String> { lastPageDraft ?? $lastPage }
    @State private var firstPage = "1"
    @State private var lastPage = "1"
    @State private var sourcesExpanded = false
    @State private var missingExpanded = false
    var onSource: ((Int) -> Void)? = nil
    @Environment(\.readerText) var radioText
    @Environment(\.readerRadioLayout) var inRadio
    var embedded = false
    var accessibilityActive = true
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !embedded {
            HStack {
                Button(action: onBack) { Label("Reader", systemImage: "chevron.left") }.keyboardShortcut("[", modifiers: .command)
                Spacer()
                Text("Book Reader").font(.system(size: 19, weight: .semibold, design: .serif))
                Spacer()
                Button("Library", action: onLibrary).keyboardShortcut("l", modifiers: .command)
                Button(action: onClose) { Image(systemName: "xmark").frame(width: 18, height: 22) }
                    .accessibilityLabel("Close reader").keyboardShortcut(.escape, modifiers: [])
            }
            }
            HStack {
                Button("Book…", action: onChoose).disabled(model.isBusy || model.questions.isBusy || externalBusy)
                Spacer()
                if inRadio {
                    ReaderChoice(title: radioText("Output language"), selection: Binding(get: { model.language }, set: model.changeLanguage), options: [("source", radioText("Source language"))] + [("en", "English"), ("zh-Hans", "简体中文"), ("zh-Hant", "繁體中文")])
                        .disabled(model.isBusy || externalBusy || model.questions.isBusy)
                } else {
                    Picker(selection: Binding(get: { model.language }, set: { model.changeLanguage($0) })) {
                        Text("Source language").tag("source"); Text("English").tag("en")
                        Text("简体中文").tag("zh-Hans"); Text("繁體中文").tag("zh-Hant")
                    } label: { Text(accessibilityActive ? "Output" : "").accessibilityHidden(!accessibilityActive) }
                    .accessibilityHidden(!accessibilityActive).frame(width: 230).disabled(model.isBusy || model.questions.isBusy || externalBusy)
                }
            }
            if inRadio {
                ReaderChoice(title: radioText("Book mode"), selection: Binding(get: { model.pane }, set: model.selectPane),
                    options: [(.summary, radioText("Summary")), (.ask, radioText("Ask"))])
                    .disabled(model.isBusy || model.questions.isBusy)
            } else {
                Picker(selection: Binding(get: { model.pane }, set: { model.selectPane($0) })) {
                    Text("Summary").tag(ReaderBookModel.Pane.summary)
                    Text("Ask").tag(ReaderBookModel.Pane.ask)
                } label: { Text(accessibilityActive ? "Book mode" : "").accessibilityHidden(!accessibilityActive) }
                .accessibilityHidden(!accessibilityActive).pickerStyle(.segmented).disabled(model.isBusy || model.questions.isBusy)
            }
            if externalBusy { Text("Finish or cancel the current reading before starting book work.").font(.system(size: 12)) }
            ReaderPaneScroll {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if let document = model.document {
                        Text(document.title).font(.system(size: 22, weight: .semibold, design: .serif)).fixedSize(horizontal: false, vertical: true)
                        coverage(document)
                        scope(document)
                        if model.pane == .summary {
                        if let whole = model.bookPlan {
                            Text("Whole book: \(document.sources.count) extracted passages · up to \(whole.estimatedRequests) AI requests").font(.system(size: 11))
                        }
                        if let error = model.bookPreflightError { Text("Whole book: " + error).font(.system(size: 11)) }
                        if let estimate = model.estimate, model.selectedUnitIDs != document.units.map(\.id) {
                            Text("Selected: \(model.selectionTitle) · \(model.selectedSources.count) extracted passages · up to \(estimate) AI request\(estimate == 1 ? "" : "s")")
                                .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                        } else if let error = model.preflightError { Text(error).font(.system(size: 12)) }
                        }
                        if model.pane == .ask {
                            ReaderBookQuestionView(model: model.questions, document: document, selectionTitle: model.selectionTitle, onSource: onSource)
                        }
                    }
                    if model.isBusy && (model.isImporting || model.pane == .summary) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack { ProgressView().controlSize(.small); Text(model.isImporting ? "Extracting local text…" : model.progress?.stage ?? "Preparing summary…").font(.system(size: 13)); Spacer(); Button("Cancel") { model.cancel() } }
                            if let progress = model.progress { Text("\(progress.completedRequests) of up to \(progress.estimatedRequests) requests").font(.system(size: 12)) }
                            Text(model.isImporting ? "Local extraction only. AI starts when you choose Summarize or Ask." : "Only the selected extracted text and section notes are sent to Codex.").font(.system(size: 12))
                        }.padding(10).background(Color(red: 0.86, green: 0.89, blue: 0.80), in: RoundedRectangle(cornerRadius: 6))
                    }
                    if let error = model.error, model.pane == .summary || model.document == nil {
                        VStack(alignment: .leading, spacing: 7) {
                            Text(error).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                            if model.document != nil { Button("Retry summary", action: summarizeSelectionIfAvailable).disabled(model.isBusy || model.questions.isBusy || externalBusy) }
                            else { Button("Choose book again…", action: onChoose) }
                        }
                    }
                    if let result = model.result, let document = model.document, model.pane == .summary {
                        resultView(result, document: document)
                    } else if model.document == nil && !model.isBusy && model.error == nil {
                        Text("Make room for a book.").font(.system(size: 25, design: .serif)).padding(.top, 24)
                        Text("Choose a PDF or EPUB, inspect its extracted text, then summarize or ask about a chapter, page range, or book.").font(.system(size: 14)).lineSpacing(4)
                        Text("Import is local. Summarize and Save are separate choices. Image-only pages, diagrams and formulas may have no readable text.").font(.system(size: 12)).lineSpacing(3)
                    }
                    if model.document != nil {
                        Divider()
                        DisclosureGroup("Original extracted passages", isExpanded: $sourcesExpanded) {
                            if sourcesExpanded {
                                LazyVStack(alignment: .leading, spacing: 14) {
                                    ForEach(model.selectedSources) { source in
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text("[\(source.id)] " + (model.document?.units[source.unitID - 1].locator ?? "")).font(.system(size: 11, weight: .semibold))
                                            Text(source.text).font(.system(size: 13)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                }.padding(.top, 8)
                            }
                        }.font(.system(size: 13, weight: .semibold))
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8).textSelection(.enabled)
            }
            Divider()
            if model.pane == .summary {
            if let feedback = libraryFeedback { Text(feedback).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if model.result != nil { Button("Save", action: saveIfAvailable).keyboardShortcut("s", modifiers: .command).disabled(library.isBusy || model.isBusy || model.questions.isBusy || externalBusy) }
                Spacer()
                Button(model.result?.isComplete == false && !model.restoredPartial ? "Retry selection" : "Summarize selection", action: summarizeSelectionIfAvailable).disabled(model.isBusy || model.questions.isBusy || externalBusy || model.estimate == nil)
                Button("Summarize book", action: summarizeBookIfAvailable).disabled(model.isBusy || model.questions.isBusy || externalBusy || model.bookPlan == nil)
            }.controlSize(.small)
            } else {
                ReaderBookQuestionActions(model: model.questions, externalBusy: externalBusy || model.isBusy || model.hasPendingSummaryWork,
                    onAskSelection: {
                        guard !externalBusy, !model.isBusy, !model.hasPendingSummaryWork else { return }
                        if let onAskSelection { onAskSelection() } else { model.questions.ask() }
                    }, onAskBook: {
                        guard !externalBusy, !model.hasPendingWork, !model.isBusy else { return }
                        if let onAskBook { onAskBook() } else { model.selectBook(); model.questions.ask() }
                    })
            }
        }.padding(inRadio ? 2 : 20).frame(width: embedded ? nil : 470, height: embedded ? nil : 650).frame(maxWidth: embedded ? .infinity : nil, maxHeight: embedded ? .infinity : nil)
            .foregroundStyle(Color.radioInk).background(inRadio ? Color.clear : Color.radioCream)
            .tint(Color(red: 0.27, green: 0.36, blue: 0.25)).preferredColorScheme(.light)
            .onAppear(perform: restorePageDraft)
            .onChange(of: model.documentRevision) { _, _ in restorePageDraft(); sourcesExpanded = false }
            .onChange(of: model.selectedUnitIDs) { _, ids in if !ids.isEmpty { restorePageDraft() } }
    }
    @MainActor private func restorePageDraft() {
        let draft = ReaderBookPageRangeDraft(book: model)
        firstPageBinding.wrappedValue = draft.firstPage; lastPageBinding.wrappedValue = draft.lastPage
    }
    @ViewBuilder private func coverage(_ document: ReaderBookDocument) -> some View {
        let readable = document.units.count - document.unreadableUnitIDs.count
        Text("\(document.format.rawValue.uppercased()) · \(readable) of \(document.units.count) \(document.format == .pdf ? "physical pages" : "sections") contain extracted text")
            .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
        if !model.missingLocations.isEmpty {
            DisclosureGroup("Missing readable text: \(model.missingLocations.count) location(s)", isExpanded: $missingExpanded) {
                if missingExpanded { LazyVStack(alignment: .leading, spacing: 5) { ForEach(Array(model.missingLocations.enumerated()), id: \.offset) { _, locator in Text(locator).font(.system(size: 12)) } } }
            }.font(.system(size: 12))
        }
        Text("Extracted text only · images and diagrams are excluded.").font(.system(size: 11)).foregroundStyle(Color.radioInk.opacity(0.8))
    }
    @ViewBuilder private func scope(_ document: ReaderBookDocument) -> some View {
        if document.format == .epub {
            if inRadio {
                ReaderChoice(title: radioText("Chapter"), selection: Binding(get: {
                model.selectedUnitIDs == document.units.map(\.id) ? 0 : document.units.first(where: { model.selectedUnitIDs.contains($0.id) })?.sectionID ?? 0
            }, set: { if $0 == 0 { model.selectBook() } else { model.selectSection($0) } }),
                    options: [(0, radioText("Whole book"))] + document.sections.map { ($0.id, $0.title) })
                    .disabled(model.isBusy || model.questions.isBusy || externalBusy)
            } else {
                Picker("Chapter", selection: Binding(get: {
                    model.selectedUnitIDs == document.units.map(\.id) ? 0 : document.units.first(where: { model.selectedUnitIDs.contains($0.id) })?.sectionID ?? 0
                }, set: { if $0 == 0 { model.selectBook() } else { model.selectSection($0) } })) {
                    Text("Whole book").tag(0)
                    ForEach(document.sections) { section in Text(section.title).tag(section.id) }
                }.disabled(model.isBusy || model.questions.isBusy || externalBusy)
            }
        } else {
            HStack {
                Text("Physical pages").font(.system(size: 12))
                TextField("First", text: firstPageBinding).frame(width: 42).accessibilityLabel("First physical page")
                Text("to").font(.system(size: 12))
                TextField("Last", text: lastPageBinding).frame(width: 42).accessibilityLabel("Last physical page")
                Button("Use range") { model.selectPages(first: Int(firstPageBinding.wrappedValue) ?? 0, last: Int(lastPageBinding.wrappedValue) ?? 0) }
                Button("All") { model.selectBook(); firstPageBinding.wrappedValue = "1"; lastPageBinding.wrappedValue = String(document.units.count) }
            }.controlSize(.small).disabled(model.isBusy || model.questions.isBusy || externalBusy)
        }
    }
    @ViewBuilder private func resultView(_ result: ReaderBookResult, document: ReaderBookDocument) -> some View {
        Text(result.isComplete ? (document.unreadableUnitIDs.contains(where: { result.unitIDs.contains($0) }) ? "Summary complete · extraction incomplete" : "Summary complete") : "Partial summary · completed sections only")
            .font(.system(size: 12, weight: .semibold))
        if model.restoredPartial { Text("Saved partial result. Choose Summarize selection for a fresh summary from retained text; session retry cache is unavailable after reopening.").font(.system(size: 12)) }
        if let overview = result.overview {
            Text("Overview").font(.system(size: 14, weight: .semibold))
            Text("Synthesized from extracted sections.").font(.system(size: 11))
            note(overview)
        }
        ForEach(result.chunks, id: \.chunk.id) { chunk in
            DisclosureGroup(chunkTitle(chunk, document: document)) { note(chunk.summary).padding(.top, 6) }
                .font(.system(size: 13, weight: .semibold))
        }
    }
    private func chunkTitle(_ chunk: ReaderBookChunkResult, document: ReaderBookDocument) -> String {
        let locators = chunk.chunk.sourceIDs.map { document.units[document.sources[$0 - 1].unitID - 1].locator }
        return locators.first == locators.last ? locators.first ?? "Extracted section" : "\(locators.first ?? "") — \(locators.last ?? "")"
    }
    @ViewBuilder private func note(_ summary: ReaderSummary) -> some View {
        Text(summary.tldr).font(.system(size: 17, design: .serif)).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
        ForEach(Array(summary.points.enumerated()), id: \.offset) { _, point in
            Text(point.text).font(.system(size: 13)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            ReaderSourceLinks(ids: point.sourceIDs, onSource: onSource)
        }
    }
}

// Page fields are drafts until Use range. A remount/restoration initializes them
// from the retained physical selection; unrelated progress/language updates do not.
struct ReaderBookPageRangeDraft: Equatable {
    var firstPage = "1"
    var lastPage = "1"
    @MainActor init(book: ReaderBookModel) {
        guard let document = book.document, document.format == .pdf else { return }
        firstPage = String(book.selectedUnitIDs.first ?? 1)
        lastPage = String(book.selectedUnitIDs.last ?? document.units.count)
    }
}
