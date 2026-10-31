import AppKit
import SwiftUI

/// Session-only ownership. Closing a panel never changes suppression or a Library
/// record. The canonical snapshot remains available to the expanded Reader.
@MainActor final class ReaderDetachedReceipts: NSObject, NSWindowDelegate {
    struct Entry {
        let snapshot: ReaderReceiptSnapshot
        let panel: NSPanel
    }
    private(set) var entries: [String: Entry] = [:]
    @discardableResult func detach(_ snapshot: ReaderReceiptSnapshot, layout: ReaderReceiptLayout,
                                  screenFrame: CGRect, controller: ReaderController) -> NSPanel {
        // A Library reopen can explicitly reattach this same identity while its
        // slip is still open. Every detach suppresses paper, including a raise.
        controller.presentation.suppressAttachedReceipt(snapshot)
        if let entry = entries[snapshot.id] { entry.panel.makeKeyAndOrderFront(nil); return entry.panel }
        let frame = Self.clampedFrame(screenFrame, screens: NSScreen.screens.map(\.visibleFrame))
        let panel = ReaderDetachedPanel(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        panel.title = snapshot.title; panel.level = .floating
        panel.isReleasedWhenClosed = false; panel.hidesOnDeactivate = false
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: ReaderDetachedReceiptView(snapshot: snapshot,
            layout: layout, controller: controller,
            onClose: { [weak self] in self?.close(snapshot.id) },
            onMove: { [weak self] in self?.clamp(snapshot.id) }))
        entries[snapshot.id] = Entry(snapshot: snapshot, panel: panel)
        panel.makeKeyAndOrderFront(nil)
        return panel
    }
    func close(_ id: String) { entries[id]?.panel.close() }
    func closeAll() { for entry in Array(entries.values) { entry.panel.close() }; entries.removeAll() }
    func windowWillClose(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel,
              let id = entries.first(where: { $0.value.panel === panel })?.key else { return }
        entries.removeValue(forKey: id)
    }
    private func clamp(_ id: String) {
        guard let panel = entries[id]?.panel else { return }
        panel.setFrame(Self.clampedFrame(panel.frame, screens: NSScreen.screens.map(\.visibleFrame)), display: true)
    }
    static func clampedFrame(_ frame: CGRect, screens: [CGRect]) -> CGRect {
        guard !screens.isEmpty else { return frame }
        // Largest overlap, then nearest screen for a fully offscreen starting frame.
        let screen = screens.max { a, b in
            func score(_ screen: CGRect) -> CGFloat {
                let overlap = frame.intersection(screen)
                if !overlap.isNull { return overlap.width * overlap.height }
                return -hypot(frame.midX - screen.midX, frame.midY - screen.midY)
            }
            return score(a) < score(b)
        }!
        let size = CGSize(width: min(frame.width, screen.width), height: min(frame.height, screen.height))
        return CGRect(x: min(max(frame.minX, screen.minX), screen.maxX - size.width),
                      y: min(max(frame.minY, screen.minY), screen.maxY - size.height), width: size.width, height: size.height)
    }
}
private final class ReaderDetachedPanel: NSPanel { override var canBecomeKey: Bool { true } }

enum ReaderReceiptTear {
    static let threshold: CGFloat = 32
    static func shouldDetach(downward: CGFloat, cancelled: Bool = false) -> Bool {
        !cancelled && downward.isFinite && downward > threshold
    }
}

/// Only the top-right 56 × 24 points intercept pointer input. Source links and
/// trailing actions retain their normal hit testing. Escape cancels the tear.
struct ReaderReceiptTearHandle: NSViewRepresentable {
    let surfaceSize: CGSize
    let label: String
    let onDetach: (CGRect) -> Void
    func makeNSView(context: Context) -> ReaderReceiptTearHandleView { let view = ReaderReceiptTearHandleView(); configure(view); return view }
    func updateNSView(_ view: ReaderReceiptTearHandleView, context: Context) { configure(view) }
    private func configure(_ view: ReaderReceiptTearHandleView) {
        view.surfaceSize = surfaceSize; view.onDetach = onDetach
        view.toolTip = label; view.setAccessibilityElement(true); view.setAccessibilityRole(.button); view.setAccessibilityLabel(label)
    }
}
final class ReaderReceiptTearHandleView: NSView {
    var surfaceSize = CGSize.zero
    var onDetach: ((CGRect) -> Void)?
    private var start: CGPoint?
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) { start = window?.convertPoint(toScreen: event.locationInWindow); window?.makeFirstResponder(self) }
    override func mouseDragged(with event: NSEvent) { /* Detach only on a completed downward tear. */ }
    override func mouseUp(with event: NSEvent) {
        defer { start = nil }
        guard let start, let window else { return }
        let downward = start.y - window.convertPoint(toScreen: event.locationInWindow).y
        if ReaderReceiptTear.shouldDetach(downward: downward) { detach() }
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { start = nil }
        else if event.keyCode == 36 || event.keyCode == 49 { detach() }
        else { super.keyDown(with: event) }
    }
    override func accessibilityPerformPress() -> Bool { detach(); return true }
    private func detach() {
        guard let window else { return }
        let corner = window.convertToScreen(convert(bounds, to: nil))
        onDetach?(CGRect(x: corner.maxX - surfaceSize.width, y: corner.maxY - surfaceSize.height,
                         width: surfaceSize.width, height: surfaceSize.height))
    }
}
