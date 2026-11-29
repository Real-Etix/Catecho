import SwiftUI

struct ReaderBookLibraryView: View {
    @ObservedObject var model: ReaderBookLibraryModel
    @ObservedObject var book: ReaderBookModel
    var externalBusy = false
    var onReader: () -> Void = {}
    var onReadings: () -> Void = {}
    var onOpen: (ReaderBookLibraryItem) -> Void = { _ in }
    var onClose: () -> Void = {}
    @State private var pendingRemoval: ReaderBookLibraryItem?
    @FocusState private var searchFocused: Bool
    var hasPendingReading: Bool { book.isBusy || book.hasPendingWork || externalBusy }
    var canOpenBook: Bool { !hasPendingReading && !model.isBusy }
    func open(_ item: ReaderBookLibraryItem) {
        guard canOpenBook else { return }
        onOpen(item)
    }
    @Environment(\.readerRadioLayout) var inRadio
    @Environment(\.readerText) var t
    var embedded = false
    @Environment(\.locale) var locale
    private func languageName(_ code: String) -> String {
        code == "source" ? t("Source language") : (locale.localizedString(forIdentifier: code) ?? code)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !embedded {
            HStack {
                Button(action: onReader) { Label(t("Reader"), systemImage: "chevron.left") }.keyboardShortcut("[", modifiers: .command)
                Spacer(); Text(t("Library")).font(.system(size: 19, weight: .semibold, design: .serif)); Spacer()
                Button(action: onClose) { Image(systemName: "xmark").frame(width: 22, height: 22) }.accessibilityLabel(t("Close reader")).keyboardShortcut(.escape, modifiers: [])
            }
            HStack { Button(t("Readings"), action: onReadings); Text(t("Books")).font(.system(size: 13, weight: .semibold)); Spacer() }
            }
            if !inRadio {
                HStack(spacing: 8) {
                    TextField(t("Search saved books"), text: $model.query).focused($searchFocused).onSubmit { model.search() }
                    Button(t("Search")) { model.search() }.keyboardShortcut(.return, modifiers: .command)
                }
            }
            if model.isBusy { HStack { ProgressView().controlSize(.small); Text(t("Updating Books…")).font(.system(size: 12)) } }
            if let error = model.error { Text(t(error)).font(.system(size: 13)); Button(t("Try again")) { model.search() } }
            if model.unreadableCount > 0 { Text(String(format: t("%ld saved book(s) could not be read. Their files are still on this Mac."), model.unreadableCount)).font(.system(size: 12)) }
            if hasPendingReading { Text(t("Finish or cancel the current reading before opening a book.")).font(.system(size: 12)) }
            if model.items.isEmpty && !model.isBusy && model.error == nil {
                Text(t(model.query.isEmpty ? "Keep a book close." : "No matching books.")).font(.system(size: 24, design: .serif)).padding(.top, inRadio ? 8 : 28)
                Text(t(model.query.isEmpty ? "Save a useful complete or partial summary to retain its extracted text, sources and language on this Mac." : "Try a title or words from extracted text or summaries.")).font(.system(size: 14)).lineSpacing(4)
                Spacer()
            } else {
                ReaderPaneScroll {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(model.items) { item in
                            VStack(alignment: .leading, spacing: 8) {
                                Button {
                                    open(item)
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(item.document.title).font(.system(size: 17, weight: .semibold, design: .serif)).lineLimit(2)
                                        Text(item.result.overview?.tldr ?? item.result.chunks.first?.summary.tldr ?? t("Partial summary")).font(.system(size: 13)).lineLimit(2)
                                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                                }.buttonStyle(.plain).disabled(!canOpenBook)
                                Text("\(item.document.format.rawValue.uppercased()) · \(t(item.result.isComplete ? "Complete summary" : "Partial summary")) · \(languageName(item.result.language))").font(.system(size: 11))
                                HStack {
                                    Text(item.savedAt, format: .dateTime.year().month(.abbreviated).day())
                                    Spacer(); Button(t("Remove…"), role: .destructive) { pendingRemoval = item }.disabled(model.isBusy)
                                }.font(.system(size: 11))
                                Divider().padding(.top, 5)
                            }.padding(.vertical, 12)
                        }
                    }
                }
            }
            if let status = model.status { Text(t(status)).font(.system(size: 12)) }
            Text(t("Saved on this Mac · opens without the original file or AI")).font(.system(size: 11))
        }.padding(inRadio ? 2 : 20).frame(width: embedded ? nil : 470, height: embedded ? nil : 650).frame(maxWidth: embedded ? .infinity : nil, maxHeight: embedded ? .infinity : nil).foregroundStyle(Color.radioInk).background(inRadio ? Color.clear : Color.radioCream)
            .tint(Color(red: 0.27, green: 0.36, blue: 0.25)).preferredColorScheme(.light)
            .onAppear { if !embedded { searchFocused = true } }
            .confirmationDialog(t("Remove this saved book?"), isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }), titleVisibility: .visible) {
                if let item = pendingRemoval { Button(t("Remove saved text and summaries"), role: .destructive) { model.remove(item); pendingRemoval = nil } }
                Button(t("Cancel"), role: .cancel) { pendingRemoval = nil }
            } message: { Text(t("This removes the extracted text and summaries from this Mac. The original PDF or EPUB is kept.")) }
    }
}
