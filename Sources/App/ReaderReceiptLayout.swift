import AppKit

/// Local rectangles use SwiftUI's top-down coordinates. Only presentationFrame
/// and anchor are global AppKit rectangles. Keep the persisted anchor unchanged.
struct ReaderReceiptLayout {
    enum Style { case hidden, paper, compact, displayOnly }
    let anchor: CGRect
    let presentationFrame: CGRect
    let bodyFrame: CGRect
    let slot: CGRect
    let paperFrame: CGRect
    let clipFrame: CGRect
    let contactLip: CGRect
    let actionsFrame: CGRect?
    let style: Style
    var paperOriginY: CGFloat { slot.midY }
    var paperHeight: CGFloat { paperFrame.height }
    static let previewLineLimit = 5
    static let printDuration: TimeInterval = 1.8

    init(anchor: CGRect, visibleFrame: CGRect, left: Bool, hasReceipt: Bool, preferredPaperHeight: CGFloat = 280) {
        self.anchor = anchor
        // Match existing 374 × 416 panel padding around the 350 × 392 radio.
        bodyFrame = CGRect(x: 12, y: 12, width: 350, height: 392)
        slot = CGRect(x: 33, y: 386, width: 308, height: 12)
        contactLip = CGRect(x: 33, y: slot.midY - 1, width: 308, height: 1)
        let available = max(0, visibleFrame.height - slot.midY - 40 - 12)
        let paperHeight: CGFloat
        if !hasReceipt { style = .hidden; paperHeight = 0 }
        else if available >= 170 { style = .paper; paperHeight = min(320, max(170, preferredPaperHeight.isFinite ? preferredPaperHeight : 280), available) }
        else if available >= 72 { style = .compact; paperHeight = min(96, available) }
        else { style = .displayOnly; paperHeight = 0 }
        paperFrame = CGRect(x: 44, y: slot.midY, width: 286, height: paperHeight)
        clipFrame = CGRect(x: 33, y: slot.midY, width: 308, height: paperHeight)
        actionsFrame = paperHeight > 0 ? CGRect(x: 44, y: paperFrame.maxY + 4, width: 286, height: 36) : nil
        let height = max(416, (actionsFrame?.maxY ?? 404) + 12)
        let original = RadioPlacement.expandedFrame(anchor: anchor, visible: visibleFrame, left: left)
        // Grow downward from the radio's original top, then clamp only the shown
        // frame. Never derive a replacement antenna anchor from the tall frame.
        presentationFrame = RadioPlacement.clamp(CGRect(x: original.minX, y: original.maxY - height, width: 374, height: height), visible: visibleFrame)
    }
}
