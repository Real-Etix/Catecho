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
    private var status: String? {
        var parts: [String] = []
        if previous { parts.append(localize("Previous result")) }
        if !snapshot.completeness.isComplete {
            parts.append(localize("Incomplete result") + " \(snapshot.completeness.processedSources)/\(snapshot.completeness.totalSources)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
    private var missing: String? {
        let count = snapshot.completeness.missingLocations.count
        return count == 0 ? nil : localize("Missing readable text") + ": \(count)"
    }
    private var previewLines: Int {
        // Reserve the facts first, including a second scope line for long ranges.
        let metadata = 28 + (compact ? 0 : 12) + (status == nil ? 0 : 14) + (missing == nil ? 0 : 14)
        let fixed = metadata + (short ? 0 : 52) + (compact ? 16 : 70)
        return min(ReaderReceiptLayout.previewLineLimit, max(0, Int((layout.paperHeight - CGFloat(fixed)) / 18)))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !short {
                Text("CATECHO").font(.system(size: 17, weight: .semibold, design: .monospaced)).tracking(3)
                    .frame(maxWidth: .infinity).padding(.bottom, 10)
                rule.padding(.bottom, 8)
            }
            VStack(alignment: .leading, spacing: compact ? 2 : 4) {
                HStack(spacing: 4) {
                    Text(localize(kind)).fontWeight(.semibold)
                    Spacer(minLength: 2)
                    Text(language)
                }.font(.system(size: 10, design: .monospaced))
                Text(scope).lineLimit(compact ? 1 : 2)
                if let status { Text(status).lineLimit(1) }
                if let missing { Text(missing).lineLimit(1) }
            }.font(.system(size: 9, design: .monospaced))
                .fixedSize(horizontal: false, vertical: true).layoutPriority(1)
            if previewLines > 0 {
                if !short {
                    Text(localize(snapshot.kind == .bookAnswer ? "Book answer" : snapshot.kind == .translation ? "Translation" : "TLDR"))
                        .font(.system(size: 10, weight: .medium, design: .monospaced)).padding(.top, 8)
                }
                Text(snapshot.preview).font(.custom("Menlo", size: compact ? 12 : 13)).lineSpacing(compact ? 0 : 4).lineLimit(previewLines)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, compact ? 4 : 8)
            }
            if !compact {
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
                }.font(.system(size: 10, design: .monospaced)).padding(.top, 7)
                if !short { Text(localize("End of preview")).font(.system(size: 9, design: .monospaced)).tracking(1).frame(maxWidth: .infinity).padding(.top, 10) }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, compact ? 8 : 16)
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
        case .capture(let kind): return localize(kind == .transcript ? "Transcript only · visual frames excluded" : kind.rawValue.capitalized)
        case .translation(let kind): return localize(kind == .clipboard ? "Copied text only" : "Selected text only")
        case .book(let unitIDs, let locations):
            let document: ReaderBookDocument
            switch snapshot.detail {
            case .book(let value, _), .question(let value, _): document = value
            default: return locations.joined(separator: " · ")
            }
            // Numeric ranges preserve the actual selected locations without long
            // chapter titles crowding coverage off the short paper. Full locators
            // remain available unchanged in the immutable expanded detail.
            return localize(document.format == .pdf ? "Physical pages" : "Sections") + " " + ranges(unitIDs)
        }
    }
    private func ranges(_ ids: [Int]) -> String {
        var groups: [ClosedRange<Int>] = []
        for id in ids {
            if let last = groups.last, last.upperBound + 1 == id {
                groups[groups.count - 1] = last.lowerBound...id
            } else { groups.append(id...id) }
        }
        return groups.map { $0.lowerBound == $0.upperBound ? "\($0.lowerBound)" : "\($0.lowerBound)–\($0.upperBound)" }.joined(separator: ", ")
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
        .opacity(visible && actions.faceState.frontReady ? 1 : 0)
        .allowsHitTesting(visible && actions.faceState.frontReady).accessibilityHidden(!visible || !actions.faceState.frontReady)
        .task(id: "\(presentation.printRevision):\(visible):\(actions.faceState.frontReady):\(layout.paperHeight):\(layout.style)") { await presentPaper() }
        .onChange(of: reduceMotion) { _, value in if value { progress = 1 } }
    }
    @MainActor private func presentPaper() async {
        guard feedProgress == nil, visible, actions.faceState.frontReady else { return }
        let animate = actions.consumePrint(visible: visible, reduceMotion: reduceMotion)
        guard animate else { return }
        var transaction = Transaction(); transaction.disablesAnimations = true
        withTransaction(transaction) { progress = 0 }
        await Task.yield()
        guard !Task.isCancelled else { progress = 1; return }
        withAnimation(.linear(duration: ReaderReceiptLayout.printDuration)) { progress = 1 }
    }
}
