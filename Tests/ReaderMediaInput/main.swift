import AppKit

// Exercise the real dialog and responder chain without reading or changing the
// user's clipboard. Only the field editor's clipboard storage is substituted.
@MainActor final class FixtureEditor: NSTextView {
    var fixtureClipboard = "https://www.youtube.com/watch?v=abcdefghijk"
    var pasteCount = 0
    override func paste(_ sender: Any?) {
        pasteCount += 1
        insertText(fixtureClipboard, replacementRange: selectedRange())
    }
    override func copy(_ sender: Any?) {
        fixtureClipboard = (string as NSString).substring(with: selectedRange())
    }
    override func cut(_ sender: Any?) {
        copy(sender)
        insertText("", replacementRange: selectedRange())
    }
}

@MainActor final class FixtureWindowDelegate: NSObject, NSWindowDelegate {
    let editor = FixtureEditor()
    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
        editor.isFieldEditor = true
        return editor
    }
}

@main struct MediaInputTests {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        app.mainMenu = nil // Matches Catecho's menu-less accessory-app startup.
        var failures: [String] = []
        func check(_ condition: Bool, _ message: String) {
            if !condition { failures.append(message) }
        }
        func editableField(_ view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable { return field }
            return view.subviews.compactMap(editableField).first
        }
        func key(_ character: String, code: UInt16, window: NSWindow) {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero,
                modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber,
                context: nil, characters: character, charactersIgnoringModifiers: character,
                isARepeat: false, keyCode: code)!
            app.sendEvent(event)
        }

        for shouldRead in [true, false] {
            let fixture = FixtureWindowDelegate()
            let url = fixture.editor.fixtureClipboard
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                guard let window = app.modalWindow, let content = window.contentView,
                      let field = editableField(content) else {
                    failures.append("Video dialog did not expose its link field")
                    app.abortModal()
                    return
                }
                window.makeFirstResponder(nil)
                window.delegate = fixture
                window.makeKeyAndOrderFront(nil)
                app.activate(ignoringOtherApps: true)
                window.makeFirstResponder(field)
                check(field.currentEditor() === fixture.editor, "Fixture field editor was not installed")
                key("v", code: 9, window: window)
                check(fixture.editor.string == url, "Command-V did not paste into the video link field")
                check(fixture.editor.pasteCount == 1, "Paste was not dispatched exactly once")
                key("a", code: 0, window: window)
                check(fixture.editor.selectedRange().length == (url as NSString).length, "Command-A did not select the link")
                fixture.editor.fixtureClipboard = ""
                key("c", code: 8, window: window)
                check(fixture.editor.fixtureClipboard == url, "Command-C did not copy the selected link")
                key("x", code: 7, window: window)
                check(fixture.editor.string.isEmpty, "Command-X did not cut the selected link")
                key("v", code: 9, window: window)
                check(fixture.editor.string == url, "Cut/copied link could not be pasted again")
                window.makeFirstResponder(nil)
                app.stopModal(withCode: shouldRead ? .alertFirstButtonReturn : .alertSecondButtonReturn)
                window.orderOut(nil)
            }
            let result = ReaderMediaInput.videoLink()
            check(result == (shouldRead ? url : nil), "Read/cancel result did not preserve explicit submission")
            withExtendedLifetime(fixture) {}
        }
        if !failures.isEmpty {
            failures.forEach { print("FAIL \($0)") }
            exit(1)
        }
        print("PASS real video-link modal: Command-V/A/C/X responder routing, committed input and cancel; no system clipboard access")
    }
}
