import SwiftUI

/// Reusable immutable slip in local coordinates (0,0), independent of its radio
/// placement. Content height is layout.paperHeight; the contiguous trailing strip
/// is toolsHeight. Attached and detached owners provide snapshot-specific actions.
/// Feed translates the entire surface downward through one fixed clip; the tool
/// strip shares the paper's displacement and is hidden above the outlet at zero.
struct ReaderReceiptSurface: View {
    let snapshot: ReaderReceiptSnapshot
    let layout: ReaderReceiptLayout
    var previous = false
    var localize: (String) -> String = { $0 }
    var feedProgress: CGFloat = 1
    var tornTop = false
    var saveFeedback: String?
    var saveDisabled = false
    var onCopy: (ReaderReceiptSnapshot) -> Void = { _ in }
    var onSave: (ReaderReceiptSnapshot) -> Void = { _ in }
    var onExpand: (ReaderReceiptSnapshot, Int?) -> Void = { _, _ in }

    private var saved: Bool { saveFeedback == "Saved to Library." || saveFeedback == "Saved to Books." }
    var body: some View {
        VStack(spacing: 0) {
            ReaderReceiptView(snapshot: snapshot, layout: layout, tornTop: tornTop, previous: previous, localize: localize,
                              onSource: { onExpand(snapshot, $0) })
            HStack(spacing: 0) {
                tool("Copy", icon: "doc.on.doc") { onCopy(snapshot) }
                if snapshot.savePayload != nil {
                    separator
                    tool(saved ? "Saved" : "Save", icon: saved ? "bookmark.fill" : "bookmark") { onSave(snapshot) }
                        .disabled(saveDisabled)
                }
                separator
                tool("Expand", icon: "arrow.up.right.and.arrow.down.left") { onExpand(snapshot, nil) }
            }
            .frame(height: ReaderReceiptLayout.toolsHeight)
            .background(Color(red: 0.97, green: 0.96, blue: 0.92).overlay { ReceiptGrain().opacity(0.10) })
            .overlay(alignment: .top) { Rectangle().fill(Color.radioInk.opacity(0.20)).frame(height: 0.6) }
            .help(saveFeedback.map(localize) ?? localize("Expand for the complete result"))
        }
        .frame(width: layout.paperFrame.width, height: layout.clipFrame.height, alignment: .top)
        .foregroundStyle(Color.radioInk)
        .clipShape(ReceiptTear(tornTop: tornTop))
        .offset(y: layout.feedOffset(progress: feedProgress))
        .frame(width: layout.paperFrame.width, height: layout.clipFrame.height, alignment: .top)
        .clipped()
        .allowsHitTesting(feedProgress >= 1)
        .accessibilityHidden(feedProgress < 1)
    }
    private var separator: some View { Rectangle().fill(Color.radioInk.opacity(0.18)).frame(width: 0.6, height: 18) }
    private func tool(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(localize(title), systemImage: icon)
                .font(.system(size: 11, weight: .medium)).frame(maxWidth: .infinity, minHeight: ReaderReceiptLayout.toolsHeight)
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
