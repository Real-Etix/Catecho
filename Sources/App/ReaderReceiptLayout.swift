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
    var paperOriginY: CGFloat { paperFrame.minY }
    var paperHeight: CGFloat { paperFrame.height }
    static let previewLineLimit = 5
    static let printDuration: TimeInterval = 1.8
    static let toolsHeight: CGFloat = 34
    /// The entire joined surface travels through one fixed outlet clip.
    func visibleSurfaceHeight(progress: CGFloat) -> CGFloat {
        clipFrame.height * (progress.isFinite ? min(1, max(0, progress)) : 0)
    }
    func feedOffset(progress: CGFloat) -> CGFloat { visibleSurfaceHeight(progress: progress) - clipFrame.height }

    init(anchor: CGRect, visibleFrame: CGRect, left: Bool, hasReceipt: Bool, preferredPaperHeight: CGFloat = 280) {
        self.anchor = anchor
        // Match existing 374 × 416 panel padding around the 350 × 392 radio.
        bodyFrame = CGRect(x: 12, y: 12, width: 350, height: 392)
        // The central relief is at body-local y=375; three points of paper
        // begin inside the case. These are geometry bounds, not a black slot.
        slot = CGRect(x: 40, y: 384, width: 294, height: 6)
        contactLip = CGRect(x: 40, y: 386, width: 294, height: 4)
        let available = max(0, visibleFrame.height - slot.minY - Self.toolsHeight - 12)
        let paperHeight: CGFloat
        if !hasReceipt { style = .hidden; paperHeight = 0 }
        else if available >= 170 { style = .paper; paperHeight = min(320, max(170, preferredPaperHeight.isFinite ? preferredPaperHeight : 280), available) }
        else if available >= 72 { style = .compact; paperHeight = min(96, available) }
        else { style = .displayOnly; paperHeight = 0 }
        paperFrame = CGRect(x: 44, y: slot.minY, width: 286, height: paperHeight)
        actionsFrame = paperHeight > 0 ? CGRect(x: 44, y: paperFrame.maxY, width: 286, height: Self.toolsHeight) : nil
        clipFrame = CGRect(x: paperFrame.minX, y: paperFrame.minY, width: paperFrame.width,
                           height: paperHeight > 0 ? paperHeight + Self.toolsHeight : 0)
        let height = max(416, (actionsFrame?.maxY ?? 404) + 12)
        let original = RadioPlacement.expandedFrame(anchor: anchor, visible: visibleFrame, left: left)
        // Grow downward from the radio's original top, then clamp only the shown
        // frame. Never derive a replacement antenna anchor from the tall frame.
        presentationFrame = RadioPlacement.clamp(CGRect(x: original.minX, y: original.maxY - height, width: 374, height: height), visible: visibleFrame)
    }
}
