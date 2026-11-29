import SwiftUI
import AppKit

struct ReaderTranslationView: View {
    @ObservedObject var model: ReaderTranslationModel
    var onTranslate: () -> Void = {}
    var onClipboard: () -> Void = {}
    var onCancel: () -> Void = {}
    var onClearWaiting: () -> Void = {}
    var onClose: () -> Void = {}
    @State private var copied: String?
    private let sage = Color(red: 0.86, green: 0.89, blue: 0.80)
    var onSource: ((Int) -> Void)? = nil
    @Environment(\.readerText) var radioText
    @Environment(\.readerRadioLayout) var inRadio
    var embedded = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !embedded {
            HStack {
                Text("Detailed Translation").font(.system(size: 19, weight: .semibold, design: .serif))
                Spacer()
                Button(action: onClose) { Image(systemName: "xmark").frame(width: 22, height: 22) }
                    .accessibilityLabel("Close translation").keyboardShortcut(.escape, modifiers: [])
            }.padding(.bottom, 14)
            }
            HStack {
                if inRadio {
                    ReaderChoice(title: radioText("Output language"), selection: Binding(get: { model.target }, set: model.changeTarget), options: [("en", "English"), ("zh-Hans", "简体中文"), ("zh-Hant", "繁體中文")])
                        .disabled(model.hasPendingWork)
                } else {
                    Picker("Translate to", selection: Binding(get: { model.target }, set: { model.changeTarget($0) })) {
                        Text("简体中文").tag("zh-Hans")
                        Text("English").tag("en")
                        Text("繁體中文").tag("zh-Hant")
                    }
                }
                Button(model.error == nil ? "Translate" : "Retry", action: onTranslate)
                    .disabled(model.document == nil || model.hasPendingWork || model.pendingCount > 0)
            }.padding(10).background(sage, in: RoundedRectangle(cornerRadius: 6))
            ReaderPaneScroll {
                VStack(alignment: .leading, spacing: 14) {
                    if let document = model.displayDocument {
                        Text(document.selection.title.isEmpty ? "Selected text" : document.selection.title)
                            .font(.system(size: 17, weight: .semibold, design: .serif))
                        Text(document.selection.kind == .clipboard ? "Copied text only · no surrounding context" : "Selected text only · no surrounding context")
                            .font(.system(size: 12)).foregroundStyle(Color.radioInk.opacity(0.75))
                        if let source = document.selection.sourceURL, let url = URL(string: source) {
                            Link(source, destination: url).font(.system(size: 12)).lineLimit(2)
                        }
                    }
                    if let progress = model.progress {
                        HStack { ProgressView().controlSize(.small); Text(progress); Spacer(); Button("Cancel", action: onCancel) }
                        Text("One request · only this excerpt is sent to Codex.").font(.system(size: 12))
                    }
                    if model.pendingCount > 0 {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("\(model.pendingCount) waiting").font(.system(size: 13, weight: .semibold))
                                Spacer(); Button("Clear waiting", action: onClearWaiting)
                            }
                            Text("Starts automatically when the current work finishes.").font(.system(size: 12))
                            ForEach(model.waiting) { request in
                                Text("\(ReaderTranslationPreview.languageName(request.language)) · \(request.document.selection.text)")
                                    .font(.system(size: 12)).lineLimit(2)
                            }
                            if model.inboxPendingCount > 0 { Text("\(model.inboxPendingCount) more in the browser inbox").font(.system(size: 12)) }
                            if !model.hasPendingWork { Button("Cancel waiting", action: onCancel) }
                        }.padding(10).background(sage.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
                    }
                    if let error = model.error { Text(error).font(.system(size: 13)).foregroundStyle(Color.radioInk).fixedSize(horizontal: false, vertical: true) }
                    if let result = model.result {
                        section("Translation · " + ReaderTranslationPreview.languageName(model.resultLanguage ?? "")) {
                            ForEach(result.translations, id: \.sourceID) { passage in
                                Text(passage.text).font(.system(size: 17, design: .serif)).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                                ReaderSourceLinks(ids: [passage.sourceID], onSource: onSource)
                            }
                        }
                        if model.target != model.resultLanguage { Text("New target selected. Choose Translate to generate a new result.").font(.system(size: 12)) }
                        section("Meaning") { prose(result.meaning) }
                        explanations("Terms", result.terms)
                        explanations("Structure", result.structures)
                        if !result.ambiguity.isEmpty { section("Ambiguity") { prose(result.ambiguity) } }
                        if !result.examples.isEmpty {
                            section("Generated examples · not source text") {
                                ForEach(Array(result.examples.enumerated()), id: \.offset) { _, text in prose(text) }
                            }
                        }
                    }
                    if let document = model.displayDocument {
                        Divider()
                        section("Original blocks") {
                            Text("References identify selected blocks; they do not verify translation accuracy.").font(.system(size: 12))
                            ForEach(document.blocks, id: \.id) { block in
                                Text("[\(block.id)]").font(.system(size: 11, weight: .semibold))
                                Text(block.text).font(.system(size: 13, design: block.text.contains("    ") ? .monospaced : .default))
                                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    } else {
                        Text("Read a passage more closely.").font(.system(size: 24, design: .serif)).padding(.top, 28)
                        prose("Select text in Chrome or Preview and choose Translate & Explain with Catecho, or translate text you have copied.")
                        Text("Up to 12,000 UTF-8 bytes. Translation and explanations stay in this session.").font(.system(size: 12))
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 16).textSelection(.enabled)
            }
            Divider()
            HStack {
                Button("Clipboard…", action: onClipboard)
                Spacer()
                Button("Copy translation") { copy(model.copyTranslation, label: "Translation copied") }.disabled(model.result == nil)
                Button("Copy all") { copy(model.copyAll, label: "Translation and details copied") }.disabled(model.result == nil)
            }.padding(.top, 12)
            if let copied { Text(copied).font(.system(size: 11)).padding(.top, 6).accessibilityAddTraits(.updatesFrequently) }
        }.padding(inRadio ? 2 : 20).frame(width: embedded ? nil : 470, height: embedded ? nil : 650).frame(maxWidth: embedded ? .infinity : nil, maxHeight: embedded ? .infinity : nil).background(inRadio ? Color.clear : Color.radioCream).foregroundStyle(Color.radioInk)
    }
    private func copy(_ text: String, label: String) {
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string); copied = label
    }
    private func prose(_ text: String) -> some View { Text(text).font(.system(size: 14)).lineSpacing(3).fixedSize(horizontal: false, vertical: true) }
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) { Text(title).font(.system(size: 13, weight: .semibold)); content() }
    }
    @ViewBuilder private func explanations(_ title: String, _ entries: [ReaderTranslationExplanation]) -> some View {
        if !entries.isEmpty {
            section(title) {
                ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                    Text(entry.quote + " [" + entry.sourceIDs.map(String.init).joined(separator: ", ") + "]").font(.system(size: 13, weight: .medium))
                    ReaderSourceLinks(ids: entry.sourceIDs, onSource: onSource)
                    prose(entry.explanation)
                }
            }
        }
    }
}
