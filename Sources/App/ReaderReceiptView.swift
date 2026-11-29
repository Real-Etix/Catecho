import SwiftUI

/// Immutable printed content. ReaderReceiptSurface owns the joined paper/tools
/// translation and its fixed outlet clip.
struct ReaderReceiptView: View {
    let snapshot: ReaderReceiptSnapshot
    let layout: ReaderReceiptLayout
    var tornTop = false
    var previous = false
    var localize: (String) -> String = { $0 }
    var onSource: (Int) -> Void = { _ in }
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
        return min(ReaderReceiptLayout.previewLineLimit, max(0, Int((layout.paperHeight - CGFloat(fixed) - (short ? 14 : 0)) / 18)))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                if !short { Text("CATECHO").font(.system(size: 13, weight: .semibold, design: .monospaced)).tracking(2) }
                Spacer()
                Label(localize(tornTop ? "Drag to move" : "Pull down to tear"), systemImage: tornTop ? "hand.draw" : "arrow.down")
                    .font(.system(size: 9, weight: .medium))
            }.padding(.trailing, tornTop ? 12 : 0)
            if !short {
                rule.padding(.vertical, 6)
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
struct ReceiptTear: Shape {
    var tornTop = false
    func path(in rect: CGRect) -> Path {
        var path = Path(); path.move(to: CGPoint(x: 0, y: tornTop ? 1 : 0))
        if tornTop {
            var x: CGFloat = 0
            while x < rect.maxX {
                x = min(rect.maxX, x + 4)
                path.addLine(to: CGPoint(x: x, y: Int(x / 4).isMultiple(of: 2) ? 1 : 4))
            }
        } else { path.addLine(to: CGPoint(x: rect.maxX, y: 0)) }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - 4))
        var x = rect.maxX
        while x > 0 { x = max(0, x - 4); path.addLine(to: CGPoint(x: x, y: rect.maxY - (Int(x / 4).isMultiple(of: 2) ? 1 : 4))) }
        path.closeSubpath(); return path
    }
}
struct ReceiptGrain: View {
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
            if let snapshot = presentation.attachedReceipt, layout.paperHeight > 0 {
                ReaderReceiptSurface(snapshot: snapshot, layout: layout,
                    previous: presentation.isShowingPreviousReceipt, localize: localize,
                    feedProgress: feedProgress ?? progress,
                    saveFeedback: workspace.saveFeedback(for: snapshot), saveDisabled: library.isBusy || books.isBusy,
                    onCopy: actions.controller.copyReceipt, onSave: actions.controller.saveReceipt,
                    onExpand: { actions.controller.expandReceipt($0, sourceID: $1) })
                    .overlay(alignment: .topTrailing) {
                        ReaderReceiptTearHandle(surfaceSize: layout.clipFrame.size, label: localize("Detach receipt")) {
                            actions.detachReceipt(snapshot, screenFrame: $0)
                        }.frame(width: 112, height: layout.paperHeight < 230 ? 24 : 34)
                    }
                    .contextMenu {
                        Button(localize("Detach receipt")) { actions.detachReceipt(snapshot) }
                            .keyboardShortcut("d", modifiers: [.command, .shift])
                    }
                    .accessibilityAction(named: Text(localize("Detach receipt"))) { actions.detachReceipt(snapshot) }
                    .position(x: layout.clipFrame.midX, y: layout.clipFrame.midY)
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
