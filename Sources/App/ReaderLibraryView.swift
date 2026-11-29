import SwiftUI

struct ReaderLibraryView: View {
    @ObservedObject var model: ReaderLibraryModel
    @ObservedObject var reader: ReaderModel
    var onClose: () -> Void = {}
    var onBooks: () -> Void = {}
    var externalBusy = false
    var onOpen: ((ReaderLibraryItem) -> Bool)? = nil
    @State private var pendingRemoval: ReaderLibraryItem?
    @FocusState private var searchFocused: Bool
    @Environment(\.readerRadioLayout) var inRadio
    @Environment(\.readerText) var t
    var embedded = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !embedded {
            HStack {
                Button { model.dismiss() } label: { Label(t("Reader"), systemImage: "chevron.left") }
                    .keyboardShortcut("[", modifiers: .command)
                Spacer()
                Text(t("Library")).font(.system(size: 19, weight: .semibold, design: .serif))
                Spacer()
                Button(action: onClose) { Image(systemName: "xmark").frame(width: 22, height: 22) }
                    .accessibilityLabel(t("Close reader")).keyboardShortcut(.escape, modifiers: [])
            }
            HStack { Text(t("Readings")).font(.system(size: 13, weight: .semibold)); Button(t("Books"), action: onBooks); Spacer() }
            }
            if !inRadio {
                HStack(spacing: 8) {
                    TextField(t("Search saved readings"), text: $model.query)
                        .focused($searchFocused).onSubmit { model.search() }
                        .accessibilityLabel(t("Search saved readings"))
                    Button(t("Search")) { model.search() }.keyboardShortcut(.return, modifiers: .command)
                }
            }
            if model.isBusy {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text(t("Updating Library…")).font(.system(size: 12)) }
            }
            if let error = model.error {
                VStack(alignment: .leading, spacing: 6) {
                    Text(t(error)).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                    Button(t("Try again")) { model.search() }
                }.accessibilityElement(children: .contain)
            }
            if model.unreadableCount > 0 {
                Text(String(format: t("%ld saved reading(s) could not be read. Their files are still on this Mac."), model.unreadableCount))
                    .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            }
            if reader.isBusy || externalBusy {
                Text(t("Finish or cancel the current reading before opening a saved item.")).font(.system(size: 12))
            }
            if model.items.isEmpty && !model.isBusy && model.error == nil {
                VStack(alignment: .leading, spacing: 12) {
                    Text(t(model.query.isEmpty ? "Keep a reading close." : "No matching readings."))
                        .font(.system(size: 24, design: .serif))
                    Text(t(model.query.isEmpty ? "Choose Save after a summary finishes. Its text, sources and language stay on this Mac." : "Try a title, source, or words from the captured text or summary."))
                        .font(.system(size: 14)).lineSpacing(4)
                }.padding(.top, inRadio ? 8 : 28)
                Spacer()
            } else {
                ReaderPaneScroll {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(model.items) { item in
                            VStack(alignment: .leading, spacing: 8) {
                                Button { if let onOpen { _ = onOpen(item) } else { model.open(item, reader: reader) } } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(item.capture.title.isEmpty ? t("Captured excerpt") : item.capture.title)
                                            .font(.system(size: 16, weight: .semibold, design: .serif)).lineLimit(2)
                                        Text(item.summary.tldr).font(.system(size: 13)).lineLimit(2).lineSpacing(2)
                                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                                }.buttonStyle(.plain).disabled(reader.isBusy || externalBusy || model.isBusy)
                                    .accessibilityLabel(String(format: t("Open saved reading: %@"), item.capture.title.isEmpty ? t("Captured excerpt") : item.capture.title))
                                HStack(alignment: .firstTextBaseline) {
                                    Text(item.savedAt, format: .dateTime.year().month(.abbreviated).day())
                                    Text("· " + t(item.capture.kind.rawValue.capitalized))
                                    Spacer(minLength: 6)
                                    Button(t("Remove…"), role: .destructive) { pendingRemoval = item }
                                        .disabled(model.isBusy)
                                        .accessibilityLabel(String(format: t("Remove saved reading: %@"), item.capture.title.isEmpty ? t("Captured excerpt") : item.capture.title))
                                }.font(.system(size: 11)).foregroundStyle(Color.radioInk.opacity(0.8))
                                Divider().padding(.top, 5)
                            }.padding(.vertical, 12)
                        }
                    }
                }
            }
            if let status = model.status { Text(t(status)).font(.system(size: 12)).accessibilityAddTraits(.updatesFrequently) }
            Text(t("Saved on this Mac · newest first")).font(.system(size: 11)).foregroundStyle(Color.radioInk.opacity(0.75))
        }
        .padding(inRadio ? 2 : 20).frame(width: embedded ? nil : 470, height: embedded ? nil : 650).frame(maxWidth: embedded ? .infinity : nil, maxHeight: embedded ? .infinity : nil)
        .foregroundStyle(Color.radioInk).background(inRadio ? Color.clear : Color.radioCream)
        .tint(Color(red: 0.27, green: 0.36, blue: 0.25)).preferredColorScheme(.light)
        .onAppear { if !embedded { searchFocused = true } }
        .confirmationDialog(t("Remove this saved reading?"), isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }), titleVisibility: .visible) {
            if let item = pendingRemoval {
                Button(t("Remove saved text and summary"), role: .destructive) { model.remove(item); pendingRemoval = nil }
            }
            Button(t("Cancel"), role: .cancel) { pendingRemoval = nil }
        } message: {
            Text(t("This removes the saved text and summary from this Mac. The original source is kept."))
        }
    }
}
