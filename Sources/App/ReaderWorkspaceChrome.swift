import SwiftUI
import AppKit

struct ReaderWorkspaceChrome: View {
    @ObservedObject var presentation: ReaderPresentationModel
    let localize: (String) -> String
    let onNavigate: (ReaderPresentationModel.Destination) -> Void
    let onLibrary: () -> Void
    let onClose: () -> Void
    let onSelection: () -> Void
    let onClipboard: () -> Void
    let onScreen: () -> Void
    let onVideo: () -> Void
    let onMediaFile: () -> Void
    let onBook: () -> Void
    let onTranslateClipboard: () -> Void
    let sourcesBusy: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Catecho Reader").font(.system(size: 21, weight: .semibold, design: .serif))
                Spacer()
                Menu(localize("Source")) {
                    ReaderSourceMenuItems(localize: localize, onSelection: onSelection, onClipboard: onClipboard,
                        onScreen: onScreen, onVideo: onVideo, onMediaFile: onMediaFile,
                        onBook: onBook, onTranslateClipboard: onTranslateClipboard)
                }.disabled(sourcesBusy).fixedSize()
                Button(localize("Library"), action: onLibrary).keyboardShortcut("l", modifiers: .command)
                Button(action: onClose) { Image(systemName: "xmark").frame(width: 22, height: 22) }
                    .accessibilityLabel(localize("Close reader")).keyboardShortcut(.escape, modifiers: [])
            }
            Picker(localize("Reader destination"), selection: Binding(get: { presentation.destination }, set: onNavigate)) {
                Text(localize("Summary")).tag(ReaderPresentationModel.Destination.summary)
                Text(localize("Book")).tag(ReaderPresentationModel.Destination.book)
                Text(localize("Translation")).tag(ReaderPresentationModel.Destination.translation)
                if presentation.destination == .library { Text(localize("Library")).tag(ReaderPresentationModel.Destination.library) }
            }.pickerStyle(.segmented)
        }.padding(.horizontal, 20).padding(.vertical, 16)
        Divider()
    }
}

struct ReaderSourceMenuItems: View {
    let localize: (String) -> String
    let onSelection, onClipboard, onScreen, onVideo, onMediaFile, onBook, onTranslateClipboard: () -> Void
    var body: some View {
        Button(localize("Selected text"), action: onSelection)
        Button(localize("Clipboard summary"), action: onClipboard)
        Button(localize("Screen area"), action: onScreen)
        Divider()
        Button(localize("Video link…"), action: onVideo)
        Button(localize("Audio / video file…"), action: onMediaFile)
        Button(localize("PDF / EPUB book…"), action: onBook)
        Divider()
        Button(localize("Translate clipboard"), action: onTranslateClipboard)
    }
}

/// Full immutable detail shares the receipt's exact typed payload and citations.
/// Operation controls remain an explicit route, independent of this older result.
struct ReaderSnapshotDetail: View {
    let snapshot: ReaderReceiptSnapshot
    @ObservedObject var presentation: ReaderPresentationModel
    let localize: (String) -> String
    let feedback: String?
    let saving: Bool
    let operationError: String?
    let onCopy: () -> Void
    let onSave: () -> Void
    let onControls: () -> Void
    var inRadio = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(localize(snapshot.id != presentation.receipt?.id ? "Retained result" : (presentation.isShowingPreviousReceipt ? "Previous result" : "Result"))).font(.system(size: 12, weight: .semibold))
                Spacer()
                Button(localize(inRadio ? "Back to Reader" : "Operation controls"), action: onControls)
            }.padding(.bottom, inRadio ? 3 : 12)
            if let operationError {
                Text(operationError).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true).padding(.bottom, 10)
                Button(localize("Retry / operation controls"), action: onControls).padding(.bottom, 10)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        Text(snapshot.title).font(.system(size: 25, weight: .semibold, design: .serif)).fixedSize(horizontal: false, vertical: true)
                        if inRadio && snapshot.completeness.isComplete { detail }
                        Text(localize("Result language") + ": " + languageName).font(.system(size: 12))
                        Text(scope).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                        Text(localize(snapshot.completeness.isComplete ? "Complete result · extracted text only" : "Incomplete result · completed evidence only"))
                            .font(.system(size: 12, weight: .semibold))
                        if case .book = snapshot.scope {
                            Text(localize("Processed passages") + ": \(snapshot.completeness.processedSources) / \(snapshot.completeness.totalSources)").font(.system(size: 12))
                            if !snapshot.completeness.missingLocations.isEmpty {
                                Text(localize("Missing readable text") + ": " + snapshot.completeness.missingLocations.joined(separator: "; ")).font(.system(size: 12))
                            }
                        }
                        if !inRadio || !snapshot.completeness.isComplete { detail }
                        Divider()
                        Text(localize("Original passages")).font(.system(size: 14, weight: .semibold))
                        ForEach(snapshot.sources) { source in
                            VStack(alignment: .leading, spacing: 6) {
                                Text("[\(source.id)] " + (source.location ?? "")).font(.system(size: 12, weight: .semibold))
                                Text(source.text).font(.system(size: 14, design: source.text.contains("    ") ? .monospaced : .default))
                                    .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                            }.id("original-source:\(source.id)")
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8).textSelection(.enabled)
                }
                .onAppear { if let id = presentation.focusedSourceID { proxy.scrollTo("original-source:\(id)", anchor: .top) } }
                .onChange(of: presentation.sourceFocusRevision) { _, _ in
                    if let id = presentation.focusedSourceID { proxy.scrollTo("original-source:\(id)", anchor: .top) }
                }
            }
            Divider()
            if let feedback, snapshot.savePayload != nil { Text(localize(feedback)).font(.system(size: 12)).padding(.top, 8).accessibilityAddTraits(.updatesFrequently) }
            HStack {
                if snapshot.savePayload != nil { Button(localize("Save"), action: onSave).disabled(saving).keyboardShortcut("s", modifiers: .command) }
                if let translation = snapshot.translationText {
                    Button(localize("Copy translation")) { copy(translation) }
                }
                Spacer()
                Button(localize(snapshot.translationText == nil ? "Copy result" : "Copy all"), action: onCopy)
            }.padding(.top, inRadio ? 3 : 12)
        }.controlSize(inRadio ? .small : .regular).padding(inRadio ? 0 : 20).background(inRadio ? Color.clear : Color.radioCream)
    }
    private var languageName: String { ["source": localize("Source language"), "en": "English", "zh-Hans": "简体中文", "zh-Hant": "繁體中文"][snapshot.language] ?? snapshot.language }
    private var scope: String {
        switch snapshot.scope {
        case .capture(let kind): return localize("Captured scope") + ": " + localize(kind.rawValue.capitalized)
        case .translation(let kind): return localize("Captured scope") + ": " + localize(kind == .clipboard ? "Copied text only" : "Selected text only")
        case .book(_, let locations): return localize("Covered scope") + ": " + locations.joined(separator: "; ")
        }
    }
    @ViewBuilder private var detail: some View {
        switch snapshot.detail {
        case .reading(let document, let result):
            if document.capture.kind == .transcript { Text(localize("Transcript only · visual frames excluded")).font(.system(size: 12)) }
            summary(result)
            if let url = document.capture.sourceURL, let destination = URL(string: url) { Link(url, destination: destination).font(.system(size: 12)).buttonStyle(.link) }
        case .book(_, let result):
            if let overview = result.overview { Text(localize("Overview")).font(.system(size: 14, weight: .semibold)); summary(overview) }
            ForEach(result.chunks, id: \.chunk.id) { chunk in
                Text(chunk.chunk.sourceIDs.compactMap { id in snapshot.sources.first { $0.id == id }?.location }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: "; "))
                    .font(.system(size: 13, weight: .semibold))
                summary(chunk.summary)
            }
        case .question(_, let result):
            Text(result.question).font(.system(size: 15, weight: .semibold))
            if let answer = result.answer { question(answer) }
            else { ForEach(result.chunks, id: \.chunk.id) { question($0.note) } }
            Text(localize("Q&A stays in this session")).font(.system(size: 12))
        case .translation(let document, let result):
            Text(localize("Translation")).font(.system(size: 14, weight: .semibold))
            ForEach(result.translations, id: \.sourceID) { passage in
                prose(passage.text); citations([passage.sourceID])
            }
            Text(localize("Meaning")).font(.system(size: 14, weight: .semibold)); prose(result.meaning)
            explanations("Terms", result.terms)
            explanations("Structure", result.structures)
            if !result.ambiguity.isEmpty { Text(localize("Ambiguity")).font(.system(size: 14, weight: .semibold)); prose(result.ambiguity) }
            if !result.examples.isEmpty {
                Text(localize("Generated examples · not source text")).font(.system(size: 14, weight: .semibold))
                ForEach(Array(result.examples.enumerated()), id: \.offset) { prose($0.element) }
            }
            if let source = document.selection.sourceURL, let url = URL(string: source) { Link(source, destination: url).font(.system(size: 12)) }
        }
    }
    @ViewBuilder private func summary(_ summary: ReaderSummary) -> some View {
        prose(summary.tldr)
        ForEach(Array(summary.points.enumerated()), id: \.offset) { _, point in
            Text(point.text).font(.system(size: 14)).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            citations(point.sourceIDs)
        }
    }
    @ViewBuilder private func question(_ answer: ReaderBookAnswer) -> some View {
        Text(localize(answer.status == .supported ? "Supported by extracted text" : "Insufficient evidence in extracted text")).font(.system(size: 12, weight: .semibold))
        prose(answer.answer)
        ForEach(Array(answer.points.enumerated()), id: \.offset) { _, point in
            Text(point.text).font(.system(size: 14)).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            citations(point.sourceIDs)
        }
    }
    @ViewBuilder private func explanations(_ title: String, _ values: [ReaderTranslationExplanation]) -> some View {
        if !values.isEmpty {
            Text(localize(title)).font(.system(size: 14, weight: .semibold))
            ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                Text(value.quote).font(.system(size: 14, weight: .medium)); citations(value.sourceIDs); prose(value.explanation)
            }
        }
    }
    private func prose(_ text: String) -> some View { Text(text).font(.system(size: 17, design: .serif)).lineSpacing(5).fixedSize(horizontal: false, vertical: true) }
    private func citations(_ ids: [Int]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), alignment: .leading)], alignment: .leading) { ForEach(ids, id: \.self) { id in
            Button("[\(id)]") { presentation.focusSource(id) }.buttonStyle(.link)
                .accessibilityLabel(localize("Open source passage") + " \(id)")
        } }
    }
    private func copy(_ text: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
}

struct ReaderSourceLinks: View {
    let ids: [Int]
    let onSource: ((Int) -> Void)?
    var body: some View {
        if let onSource {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), alignment: .leading)], alignment: .leading) { ForEach(ids, id: \.self) { id in Button("[\(id)]") { onSource(id) }.buttonStyle(.link) } }
        } else {
            Text("[" + ids.map(String.init).joined(separator: ", ") + "]").font(.system(size: 12))
        }
    }
}
