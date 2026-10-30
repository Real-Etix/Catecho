import SwiftUI

/// Immutable printed preview. feedProgress is a deterministic 0…1 fixture input;
/// production passes the linear animation's current progress from its attachment.
struct ReaderReceiptView: View {
    let snapshot: ReaderReceiptSnapshot
    let layout: ReaderReceiptLayout
    var previous = false
    var localize: (String) -> String = { $0 }
    var onSource: (Int) -> Void = { _ in }
    var feedProgress: CGFloat = 1
    private var compact: Bool { layout.style == .compact }
    private var short: Bool { layout.paperHeight < 230 }
    private var previewLines: Int { compact ? 1 : min(ReaderReceiptLayout.previewLineLimit, max(1, Int((layout.paperHeight - 170) / 18))) }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if compact {
                HStack { Text("CATECHO").tracking(1); Spacer(); Text(localize(previous ? "Previous result" : kind)) }.font(.system(size: 10, weight: .semibold, design: .monospaced))
                Text(snapshot.preview).font(.custom("Menlo", size: 12)).lineLimit(1).padding(.top, 7)
                Text(language + " · " + scope).font(.system(size: 9, design: .monospaced)).lineLimit(1).padding(.top, 5)
            } else {
                VStack(spacing: 4) {
                    Text("CATECHO").font(.system(size: 17, weight: .semibold, design: .monospaced)).tracking(3)
                    Text(localize(previous ? "Previous result" : kind)).font(.system(size: 10, design: .monospaced)).tracking(0.8)
                }.frame(maxWidth: .infinity)
                if !short { Text(scope).font(.system(size: 9, design: .monospaced)).lineLimit(1).frame(maxWidth: .infinity).padding(.top, 8) }
                rule.padding(.top, 10)
                HStack {
                    Text(localize(snapshot.completeness.isComplete ? (snapshot.kind == .translation ? "Translation" : "TLDR") : "Incomplete result"))
                    Spacer(minLength: 4)
                    Text(language).lineLimit(1)
                }.font(.system(size: 10, weight: .medium, design: .monospaced)).padding(.vertical, 6)
                rule
                Text(snapshot.preview).font(.custom("Menlo", size: 13)).lineSpacing(4).lineLimit(previewLines)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
                Spacer(minLength: 6)
                rule
                HStack(spacing: 5) {
                    Text(localize("Sources"))
                    ForEach(Array(snapshot.citedSourceIDs.prefix(3)), id: \.self) { id in
                        Button("\(id)") { onSource(id) }.buttonStyle(.plain).underline()
                            .accessibilityLabel(localize("Open source passage") + " \(id)")
                    }
                    if snapshot.citedSourceIDs.count > 3 {
                        Menu("…") { ForEach(snapshot.citedSourceIDs, id: \.self) { id in Button("\(id)") { onSource(id) } } }.menuStyle(.borderlessButton).fixedSize()
                    }
                    Spacer(minLength: 0)
                    if !snapshot.completeness.isComplete { Text("\(snapshot.completeness.processedSources)/\(snapshot.completeness.totalSources)") }
                }.font(.system(size: 10, design: .monospaced)).padding(.top, 7)
                if !short { Text(localize("End of preview")).font(.system(size: 9, design: .monospaced)).tracking(1).frame(maxWidth: .infinity).padding(.top, 10) }
            }
        }
        .padding(.horizontal, 18).padding(.top, compact ? 10 : 19).padding(.bottom, compact ? 8 : 20)
        .frame(width: layout.paperFrame.width, height: layout.paperHeight, alignment: .topLeading)
        .foregroundStyle(Color(red: 0.20, green: 0.22, blue: 0.18))
        .background {
            Color(red: 0.98, green: 0.97, blue: 0.93)
                .overlay { ReceiptGrain().opacity(0.14) }
                .overlay(alignment: .leading) { Rectangle().fill(Color.radioInk.opacity(0.15)).frame(width: 0.7) }
                .overlay(alignment: .trailing) { Rectangle().fill(Color.radioInk.opacity(0.17)).frame(width: 0.7) }
        }
        .clipShape(ReceiptTear())
        .offset(y: -layout.paperHeight * (1 - min(1, max(0, feedProgress))))
        .frame(width: layout.paperFrame.width, height: layout.paperHeight, alignment: .top)
        .clipped()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(localize(previous ? "Previous result" : "Result") + ": " + snapshot.title)
    }
    private var rule: some View { Rectangle().fill(Color.radioInk.opacity(0.45)).frame(height: 0.6).mask { HStack(spacing: 2) { ForEach(0..<90) { _ in Rectangle().frame(width: 2) } } } }
    private var kind: String {
        switch snapshot.kind { case .summary: "Reading receipt"; case .transcript: "Transcript receipt"; case .bookSummary: "Book receipt"; case .bookAnswer: "Book answer"; case .translation: "Translation receipt" }
    }
    private var language: String { ["en": "English", "zh-Hans": "简体中文", "zh-Hant": "繁體中文", "source": localize("Source language")][snapshot.language] ?? snapshot.language }
    private var scope: String {
        switch snapshot.scope {
        case .capture(let kind): localize(kind == .transcript ? "Transcript only · visual frames excluded" : kind.rawValue.capitalized)
        case .translation(let kind): localize(kind == .clipboard ? "Copied text only" : "Selected text only")
        case .book(_, let locations): locations.joined(separator: " · ")
        }
    }
}
private struct ReceiptTear: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path(); path.move(to: .zero); path.addLine(to: CGPoint(x: rect.maxX, y: 0)); path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - 4))
        var x = rect.maxX
        while x > 0 { x = max(0, x - 4); path.addLine(to: CGPoint(x: x, y: rect.maxY - (Int(x / 4).isMultiple(of: 2) ? 1 : 4))) }
        path.closeSubpath(); return path
    }
}
private struct ReceiptGrain: View {
    var body: some View {
        Canvas { context, size in
            for index in 0..<2200 {
                let x = CGFloat((index * 73 + 19) % 997) / 997 * size.width
                let y = CGFloat((index * 127 + 53) % 991) / 991 * size.height
                context.fill(Path(CGRect(x: x, y: y, width: 0.45, height: 0.45)), with: .color(.radioInk.opacity(0.35)))
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct ReaderRadioAttachment: View {
    @ObservedObject var actions: ReaderRadioActions
    @ObservedObject var presentation: ReaderPresentationModel
    @ObservedObject var workspace: ReaderWorkspaceState
    @ObservedObject var library: ReaderLibraryModel
    @ObservedObject var books: ReaderBookLibraryModel
    let visible: Bool
    var localize: (String) -> String = { $0 }
    var feedProgress: CGFloat? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 1
    init(actions: ReaderRadioActions, visible: Bool, localize: @escaping (String) -> String, feedProgress: CGFloat? = nil) {
        self.actions = actions; self.visible = visible; self.localize = localize; self.feedProgress = feedProgress
        presentation = actions.presentation; workspace = actions.controller.workspace
        library = actions.controller.library; books = actions.controller.books
    }
    var body: some View {
        let layout = actions.layout
        ZStack(alignment: .topLeading) {
            if let snapshot = presentation.receipt, layout.paperHeight > 0 {
                // The aperture cavity is rendered in RadioView behind this layer.
                ReaderReceiptView(snapshot: snapshot, layout: layout, previous: presentation.isShowingPreviousReceipt, localize: localize, onSource: { actions.controller.expandReceipt(sourceID: $0) }, feedProgress: feedProgress ?? progress)
                    .position(x: layout.paperFrame.midX, y: layout.paperFrame.midY)
                if let frame = layout.actionsFrame {
                    HStack(spacing: 7) {
                        Button { actions.controller.copyReceipt() } label: { Label(localize("Copy"), systemImage: "doc.on.doc") }
                        if snapshot.savePayload != nil {
                            Button { actions.controller.saveReceipt() } label: {
                                Label(localize(workspace.saveFeedback(for: snapshot) == "Saved to Library." || workspace.saveFeedback(for: snapshot) == "Saved to Books." ? "Saved" : "Save"), systemImage: "bookmark")
                            }.disabled(library.isBusy || books.isBusy)
                        }
                        Spacer(minLength: 0)
                        Button { actions.controller.expandReceipt() } label: { Label(localize("Expand"), systemImage: "arrow.up.right.and.arrow.down.left") }
                            .tint(Color.radioInk).buttonStyle(.borderedProminent)
                    }.buttonStyle(.bordered).controlSize(.small).font(.system(size: 11))
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                        .accessibilityElement(children: .contain)
                        .help(workspace.saveFeedback(for: snapshot).map(localize) ?? localize("Expand for the complete result"))
                }
                // A separate single-point lip contacts the paper. No blur at joint.
                Rectangle().fill(Color.radioInk).frame(width: layout.contactLip.width, height: 1)
                    .position(x: layout.contactLip.midX, y: layout.contactLip.midY).allowsHitTesting(false)
            }
        }.frame(width: 374, height: layout.presentationFrame.height, alignment: .topLeading)
        .opacity(visible ? 1 : 0).allowsHitTesting(visible).accessibilityHidden(!visible)
        .task(id: "\(presentation.printRevision):\(visible):\(layout.paperHeight):\(layout.style)") { await presentPaper() }
        .onChange(of: reduceMotion) { _, value in if value { progress = 1 } }
    }
    @MainActor private func presentPaper() async {
        guard feedProgress == nil, visible else { return }
        let animate = actions.consumePrint(visible: visible, reduceMotion: reduceMotion)
        guard animate else { return }
        var transaction = Transaction(); transaction.disablesAnimations = true
        withTransaction(transaction) { progress = 0 }
        await Task.yield()
        guard !Task.isCancelled else { progress = 1; return }
        withAnimation(.linear(duration: ReaderReceiptLayout.printDuration)) { progress = 1 }
    }
}
