// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore

/// NSButton that also reports right-clicks (used for tab context menus).
final class RightClickButton: NSButton {
    var onRightClick: (() -> Void)?

    override func rightMouseDown(with event: NSEvent) {
        if let onRightClick {
            onRightClick()
        } else {
            super.rightMouseDown(with: event)
        }
    }
}

/// Small modal prompts used for folder / snippet management.
enum AlertPrompt {
    static func text(title: String, message: String, placeholder: String, initial: String, confirmTitle: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: confirmTitle)
        alert.addButton(withTitle: L("Cancel", "取消"))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = initial
        field.placeholderString = placeholder
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return field.stringValue
    }

    static func shortcut(title: String, message: String, spec: HotkeySpec?) -> (saved: Bool, spec: HotkeySpec?) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: L("Save", "保存"))
        alert.addButton(withTitle: L("Cancel", "取消"))
        let recorder = ShortcutRecorderButton(spec: spec)
        alert.accessoryView = recorder
        let response = alert.runModal()
        recorder.stopRecording()
        return (response == .alertFirstButtonReturn, recorder.spec)
    }
}
