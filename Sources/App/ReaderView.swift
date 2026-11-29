import SwiftUI
import AppKit

struct ReaderView: View {
    @ObservedObject var model: ReaderModel
    @ObservedObject var library: ReaderLibraryModel
    var onSelection: () -> Void = {}
    var onClipboard: () -> Void = {}
    var onScreen: () -> Void = {}
    var onVideo: () -> Void = {}
    var onMediaFile: () -> Void = {}
    var onNext: () -> Void = {}
    var onCancel: () -> Void = {}
    var onClose: () -> Void = {}
    var onBook: () -> Void = {}
    var onBooksLibrary: () -> Void = {}
    var externalBusy = false
    var onRetry: (() -> Void)? = nil
    private let sage = Color(red: 0.86, green: 0.89, blue: 0.80)
    var onSave: (() -> Void)? = nil
    var saveFeedback: (() -> String?)? = nil
    var libraryFeedback: String? {
        if let saveFeedback { return saveFeedback() }
        return library.error ?? library.status(for: model)
    }
    @MainActor func saveIfAvailable() {
        guard !library.isBusy, !model.isBusy else { return }
        if let onSave { onSave() } else { library.save(reader: model) }
    }
    @MainActor func retryIfAvailable() {
        guard !externalBusy, !model.isBusy else { return }
        if let onRetry { onRetry() } else { model.retry() }
    }
    var onSource: ((Int) -> Void)? = nil
    @Environment(\.readerText) var radioText
    @Environment(\.readerRadioLayout) var inRadio
    var embedded = false
    var accessibilityActive = true
    var localize: (String) -> String = { $0 }
    var body: some View {
        Group {
            if library.isPresented && !embedded { ReaderLibraryView(model: library, reader: model, onClose: onClose, onBooks: onBooksLibrary, externalBusy: externalBusy) }
            else { readerContent }
        }
    }
    private var readerContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !embedded {
            HStack {
                Text("Context Reader").font(.system(size: 19, weight: .semibold, design: .serif))
                Spacer()
                Button("Library") { library.show() }.keyboardShortcut("l", modifiers: .command)
                Button(action: onClose) { Image(systemName: "xmark").frame(width: 22, height: 22) }
                    .accessibilityLabel("Close reader").keyboardShortcut(.escape, modifiers: [])
            }.padding(.bottom, 14)
            HStack(spacing: 8) {
                Button("Selection", action: onSelection).help("Read selected text · ⌘⌥R")
                Button("Clipboard", action: onClipboard)
                Button("Screen Area", action: onScreen)
            }.disabled(model.isBusy || externalBusy).padding(.bottom, 12)
            HStack(spacing: 8) {
                Button("Book…", action: onBook)
                Button("Video link…", action: onVideo)
                Button("Audio / video file…", action: onMediaFile)
            }.disabled(model.isBusy || externalBusy).padding(.bottom, 12)
            }
            HStack {
                if !inRadio { Text(model.document?.capture.kind.rawValue.capitalized ?? (model.isPreparingMedia ? "Media transcript" : "Choose an excerpt"))
                    .font(.system(size: 11, weight: .semibold)).textCase(.uppercase)
                Spacer() }
                if inRadio {
                    ReaderChoice(title: radioText("Output language"), selection: Binding(get: { model.language }, set: model.stageLanguage), options: [("source", radioText("Source language"))] + [("en", "English"), ("zh-Hans", "简体中文"), ("zh-Hant", "繁體中文")])
                        .disabled(model.isBusy || externalBusy)
                } else {
                    Picker(selection: Binding(get: { model.language }, set: { model.stageLanguage($0) })) {
                        Text("Source language").tag("source")
                        Text("English").tag("en")
                        Text("简体中文").tag("zh-Hans")
                        Text("繁體中文").tag("zh-Hant")
                    } label: { Text(accessibilityActive ? "Output" : "").accessibilityHidden(!accessibilityActive) }
                    .accessibilityHidden(!accessibilityActive).frame(width: 195).disabled(model.isBusy || externalBusy)
                }
            }.padding(10).background(sage, in: RoundedRectangle(cornerRadius: 6))
            ReaderPaneScroll {
                VStack(alignment: .leading, spacing: 14) {
                    if let document = model.document {
                        Text(document.capture.title.isEmpty ? "Captured excerpt" : document.capture.title)
                            .font(.system(size: 17, weight: .semibold, design: .serif))
                        if let sourceURL = document.capture.sourceURL, let url = URL(string: sourceURL) {
                            Link(sourceURL, destination: url).font(.system(size: 11)).lineLimit(2)
                        }
                    }
                    if model.isBusy {
                        HStack(spacing: 10) { ProgressView().controlSize(.small); Text(model.isPreparingMedia ? "Preparing transcript…" : "Reading this excerpt…"); Spacer(); Button("Cancel", action: onCancel) }
                        Text("Only captured text is sent to Codex.").font(.system(size: 12)).foregroundStyle(Color.radioInk.opacity(0.75))
                    }
                    if let error = model.error {
                        Text(error).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                        if model.canRetry { Button("Retry", action: retryIfAvailable).disabled(model.isBusy || externalBusy) }
                    }
                    if let summary = model.summary {
                        Text(localize("Result language") + ": " + (model.resultLanguage == "source" ? localize("Source language") : ReaderTranslationPreview.languageName(model.resultLanguage ?? model.language)))
                            .font(.system(size: 12, weight: .semibold))
                        if model.language != model.resultLanguage {
                            Text(localize("New target selected. Choose Retry to generate a new result.")).font(.system(size: 12))
                        }
                        Text("TLDR").font(.system(size: 11, weight: .bold)).padding(.top, 2)
                        Text(summary.tldr).font(.system(size: 17, design: .serif)).lineSpacing(4)
                        Text("Key points").font(.system(size: 13, weight: .semibold)).padding(.top, 5)
                        ForEach(Array(summary.points.enumerated()), id: \.offset) { _, point in
                            Text(point.text).font(.system(size: 14)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                            ReaderSourceLinks(ids: point.sourceIDs, onSource: onSource)
                        }
                    }
                    if let document = model.document {
                        Divider().overlay(Color.radioInk.opacity(0.15))
                        Text("Source passages").font(.system(size: 13, weight: .semibold))
                        Text(document.capture.kind == .transcript ? "Transcript only · captions or locally transcribed speech; visual frames are excluded." : "Captured excerpt only · references identify passages, not a fact check.")
                            .font(.system(size: 11)).foregroundStyle(Color.radioInk.opacity(0.75))
                        ForEach(document.passages) { passage in
                            HStack(alignment: .top, spacing: 10) {
                                Text("[\(passage.id)]").font(.system(size: 11, weight: .semibold)).frame(width: 24, alignment: .leading)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(passage.text).font(.system(size: 13)).lineSpacing(3)
                                    if let url = ReaderMediaTimestamp.link(for: passage, in: document) {
                                        Link("Open at this timestamp ↗", destination: url).font(.system(size: 11))
                                    }
                                }
                            }
                        }
                    } else if model.error == nil && !model.isBusy {
                        Text("Keep a little room to think.").font(.system(size: 24, design: .serif)).padding(.top, 28)
                        Text("Select text in another app, read copied text, or choose a screen area. Your summary stays here until you choose the next excerpt.")
                            .font(.system(size: 14)).lineSpacing(4)
                        Text("Screen areas use local text recognition. Images and diagrams are not uploaded.")
                            .font(.system(size: 12)).foregroundStyle(Color.radioInk.opacity(0.75))
                    }
                    if let notice = model.notice { Text(notice).font(.system(size: 12)).foregroundStyle(Color.radioInk.opacity(0.8)) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 16).textSelection(.enabled)
            }
            Divider()
            if let feedback = libraryFeedback {
                Text(feedback).font(.system(size: 12)).padding(.top, 8).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if model.summary != nil {
                    Button("Save", action: saveIfAvailable).disabled(library.isBusy || model.isBusy).keyboardShortcut("s", modifiers: .command)
                    Button("Copy summary") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(model.copyText, forType: .string) }
                    Button("Retry", action: retryIfAvailable).disabled(model.isBusy || externalBusy)
                } else if model.canRetry && !model.isBusy && model.error == nil {
                    Button(model.document == nil ? "Retry transcript" : "Summarize", action: retryIfAvailable).disabled(externalBusy)
                }
                Spacer()
                if model.pendingCount > 0 { Button("Next capture (\(model.pendingCount))", action: onNext).disabled(model.isBusy || externalBusy) }
            }.padding(.top, 12).frame(minHeight: 30)
        }
        .padding(inRadio ? 2 : 20).frame(width: embedded ? nil : 470, height: embedded ? nil : 650).frame(maxWidth: embedded ? .infinity : nil, maxHeight: embedded ? .infinity : nil)
        .foregroundStyle(Color.radioInk).background(inRadio ? Color.clear : Color.radioCream)
        .tint(Color(red: 0.27, green: 0.36, blue: 0.25)).preferredColorScheme(.light)
    }
}
