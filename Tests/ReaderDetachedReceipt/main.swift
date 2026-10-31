import AppKit
import SwiftUI

actor DetachedProvider: ReaderSummarizing {
    var calls = 0
    func summarize(document: ReaderDocument, language: String) async throws -> ReaderSummary {
        calls += 1
        return .init(tldr: "Synthetic " + document.capture.title, points: [.init(text: "Exact evidence", sourceIDs: [1])])
    }
}
@main struct DetachedReceiptTests {
    @MainActor static func main() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let directory = URL(fileURLWithPath: "/private/tmp", isDirectory: true).appendingPathComponent("DetachedReceiptTests-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ReaderLibraryStore(root: directory.appendingPathComponent("readings"))
        let provider = DetachedProvider()
        var captures = 0
        let controller = ReaderController(provider: provider, captureScreen: { captures += 1; return nil }, integrationEnabled: false, libraryStore: store,
            bookStore: ReaderBookStore(root: directory.appendingPathComponent("books")))
        let anchor = CGRect(x: -54, y: 80, width: 54, height: 126)
        let layout = ReaderReceiptLayout(anchor: anchor, visibleFrame: CGRect(x: -1440, y: -200, width: 1440, height: 700), left: false, hasReceipt: true)
        controller.model.accept(capture("Old slip")); await until { controller.presentation.receipt != nil }
        let old = controller.presentation.receipt!
        let panel = controller.detachedReceipts.detach(old, layout: layout,
            screenFrame: CGRect(x: 80, y: 160, width: 286, height: layout.clipFrame.height), controller: controller)
        precondition(controller.presentation.receipt?.id == old.id && controller.presentation.attachedReceipt == nil)
        let duplicate = controller.detachedReceipts.detach(old, layout: layout, screenFrame: .zero, controller: controller)
        precondition(duplicate === panel && controller.detachedReceipts.entries.count == 1)
        if case .reading(let capture, let summary, let language) = old.savePayload {
            let reopened = try ReaderLibraryItem(capture: capture, summary: summary, language: language)
            precondition(controller.openSavedReading(reopened)); await settle()
            precondition(controller.presentation.attachedReceipt?.id == old.id)
            let raised = controller.detachedReceipts.detach(old, layout: layout, screenFrame: .zero, controller: controller)
            precondition(raised === panel && controller.presentation.attachedReceipt == nil,
                "Duplicate detach after explicit Library reopen must raise the same panel and suppress the restored paper")
        }

        precondition(layout.anchor == anchor && layout.presentationFrame == ReaderReceiptLayout(anchor: anchor,
            visibleFrame: CGRect(x: -1440, y: -200, width: 1440, height: 700), left: false,
            hasReceipt: controller.presentation.receipt != nil).presentationFrame,
            "Suppression must reserve canonical receipt height so a clamped radio never jumps during tear")
        let beforeSave = try await store.list(query: "").items
        precondition(beforeSave.isEmpty, "Detach cannot auto-save")
        controller.model.accept(capture("New slip")); await until { controller.presentation.receipt?.id != old.id }
        let current = controller.presentation.receipt!
        precondition(controller.presentation.attachedReceipt?.id == current.id)
        precondition(controller.detachedReceipts.entries[old.id]?.snapshot.copyText == old.copyText)
        controller.copyReceipt(old)
        precondition(NSPasteboard.general.string(forType: .string) == old.copyText)
        controller.expandReceipt(old, sourceID: 1)
        precondition(controller.presentation.expandedReceipt?.id == old.id && controller.presentation.focusedSourceID == 1,
            "Old slip citation must expand its immutable document after a newer result")
        precondition(controller.presentation.expandedReceipt?.sources.first?.text.contains("Old slip") == true)
        precondition(controller.presentation.receipt?.id == current.id)
        controller.saveReceipt(old); await until { !controller.library.isBusy }
        let saved = try await store.list(query: "").items
        precondition(saved.count == 1 && saved[0].capture.title == old.title && saved[0].language == old.language)
        precondition(controller.workspace.saveFeedback(for: old) == "Saved to Library." && controller.workspace.saveFeedback(for: current) == nil)
        let calls = await provider.calls; precondition(calls == 2 && captures == 0, "Detach, Copy, Expand and Save never capture or infer")
        print("PASS immutable old slip Copy/Save/source/Expand, exact feedback, duplicate ownership and new attached result without work or implicit Save")
        controller.detachReceipt(current, layout: layout)
        precondition(controller.detachedReceipts.entries.count == 2)
        controller.detachedReceipts.close(old.id)
        precondition(controller.detachedReceipts.entries[old.id] == nil && controller.detachedReceipts.entries[current.id] != nil)
        controller.detachedReceipts.close(current.id)
        precondition(controller.presentation.attachedReceipt == nil && controller.presentation.receipt?.id == current.id)
        controller.expandReceipt()
        precondition(controller.presentation.expandedReceipt?.id == current.id)
        precondition(controller.openSavedReading(saved[0])); await settle()
        precondition(controller.presentation.attachedReceipt != nil, "Explicit Library restore may attach again")
        print("PASS independent close keeps canonical expanded result suppressed, placement reserved, explicit Library reopen restores")
        precondition(!ReaderReceiptTear.shouldDetach(downward: 31.9))
        precondition(!ReaderReceiptTear.shouldDetach(downward: 32))
        precondition(ReaderReceiptTear.shouldDetach(downward: 32.1))
        precondition(!ReaderReceiptTear.shouldDetach(downward: 70, cancelled: true))
        precondition(!ReaderReceiptTear.shouldDetach(downward: -.infinity))
        try await mountedTear(controller: controller, layout: layout)
        for frame in [CGRect(x: -3000, y: -900, width: 286, height: 314), CGRect(x: 2800, y: 1400, width: 286, height: 314)] {
            let screens = [CGRect(x: -1440, y: -100, width: 1440, height: 850), CGRect(x: 0, y: 25, width: 1440, height: 850)]
            let clamped = ReaderDetachedReceipts.clampedFrame(frame, screens: screens)
            precondition(screens.contains { $0.contains(clamped) })
        }
        print("PASS bounded native mounted corner tear threshold/cancel/accessibility, cross-screen drag/clamp and unchanged radio anchor")
        let latest = controller.presentation.receipt!
        controller.detachReceipt(latest, layout: layout)
        let windows = controller.detachedReceipts.entries.values.map(\.panel)
        weak var weakOwner = controller.detachedReceipts
        await controller.shutdown()
        precondition(weakOwner != nil && controller.detachedReceipts.entries.isEmpty && windows.allSatisfy { !$0.isVisible })
        controller.detachReceipt(latest, layout: layout)
        precondition(controller.detachedReceipts.entries.isEmpty, "Shutdown must reject new windows")
        let afterShutdown = try await store.list(query: "").items
        precondition(afterShutdown.count == 1)
        print("PASS shutdown closes every owned panel and rejects detached-window admission without deleting saved content")
    }
    @MainActor static func mountedTear(controller: ReaderController, layout: ReaderReceiptLayout) async throws {
        let snapshot = controller.presentation.receipt!
        let host = NSHostingView(rootView: ReaderReceiptTearHandle(surfaceSize: layout.clipFrame.size, label: "Detach receipt") {
            controller.detachReceipt(snapshot, layout: layout, screenFrame: $0)
        }.frame(width: 56, height: 24))
        let window = NSWindow(contentRect: CGRect(x: 200, y: 250, width: 56, height: 24), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = host; window.orderFront(nil)
        defer { window.close() }
        await settle(); host.layoutSubtreeIfNeeded()
        func find<T: NSView>(_ root: NSView, _: T.Type) -> T? { if let value = root as? T { return value }; return root.subviews.compactMap { find($0, T.self) }.first }
        let handle = find(host, ReaderReceiptTearHandleView.self)!
        func event(_ type: NSEvent.EventType, _ y: CGFloat, key: UInt16 = 0) -> NSEvent {
            if type == .keyDown { return NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: key)! }
            return NSEvent.mouseEvent(with: type, location: CGPoint(x: 20, y: y), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        handle.mouseDown(with: event(.leftMouseDown, 20)); handle.mouseUp(with: event(.leftMouseUp, -11))
        precondition(controller.detachedReceipts.entries.isEmpty)
        handle.mouseDown(with: event(.leftMouseDown, 20)); handle.keyDown(with: event(.keyDown, 0, key: 53)); handle.mouseUp(with: event(.leftMouseUp, -60))
        precondition(controller.detachedReceipts.entries.isEmpty)
        handle.mouseDown(with: event(.leftMouseDown, 20)); handle.mouseDragged(with: event(.leftMouseDragged, -14)); handle.mouseUp(with: event(.leftMouseUp, -14))
        precondition(controller.detachedReceipts.entries.count == 1)
        let panel = controller.detachedReceipts.entries[snapshot.id]!.panel
        await settle(); panel.contentView!.layoutSubtreeIfNeeded()
        let drag = find(panel.contentView!, WindowDragHandleView.self)!
        let initial = panel.frame
        drag.mouseDown(with: event(.leftMouseDown, 10)); drag.mouseDragged(with: event(.leftMouseDragged, 70)); drag.mouseUp(with: event(.leftMouseUp, 10))
        precondition(panel.frame.origin != initial.origin)
        precondition(layout.anchor == CGRect(x: -54, y: 80, width: 54, height: 126))
        controller.detachedReceipts.close(snapshot.id)
        precondition(handle.accessibilityPerformPress() && controller.detachedReceipts.entries.count == 1)
        controller.detachedReceipts.closeAll()
    }
    static func capture(_ title: String) -> ReaderCapture { .init(schemaVersion: 1, kind: .selection, title: title, text: "Generated evidence for \(title).", sourceURL: nil) }
    @MainActor static func settle() async { for _ in 0..<10 { await Task.yield() }; try? await Task.sleep(for: .milliseconds(30)) }
    @MainActor static func until(_ condition: () -> Bool) async {
        for _ in 0..<500 { if condition() { return }; try? await Task.sleep(for: .milliseconds(10)) }
        preconditionFailure("Detached fixture timed out")
    }
}
