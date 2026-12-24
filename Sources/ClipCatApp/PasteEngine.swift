// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore
import Carbon.HIToolbox

/// Writes items to the pasteboard and synthesises key events.
final class PasteEngine {
    private let storage: Storage
    private let settings: SettingsStore

    /// Called after ClipCat writes to the pasteboard so the monitor can sync its changeCount.
    var onWritePasteboard: (() -> Void)?
    /// Called around a synthetic ⌘C used to read the current selection.
    var onBeginOwnCopy: (() -> Void)?
    var onFinishOwnCopy: ((Bool) -> Void)?

    /// Marker stored in `.eventSourceUserData` on synthesized events so HotkeyCenter skips them.
    static let syntheticEventTag: Int64 = 0x434C4950 // "CLIP"

    init(storage: Storage, settings: SettingsStore) {
        self.storage = storage
        self.settings = settings
    }

    // MARK: - Pasteboard

    @discardableResult
    func writeToPasteboard(item: ClipItem, plain: Bool) -> Bool {
        let pb = NSPasteboard.general
        let plainText = item.originalText ?? item.text
        let plainHasText = plainText != nil
        var wrote = false

        func beginIfNeeded() {
            if !wrote {
                pb.clearContents()
                wrote = true
            }
        }

        switch item.kind {
        case .image:
            if !(plain && plainHasText), let path = item.imagePath,
               let data = try? Data(contentsOf: storage.imageURL(for: path)),
               let image = NSImage(data: data) {
                beginIfNeeded()
                pb.writeObjects([image])
            }
            if let text = (plain && plainHasText) ? plainText : item.text {
                beginIfNeeded()
                pb.setString(text, forType: .string)
            }

        case .file, .folder, .document, .spreadsheet, .video, .music:
            if !(plain && plainHasText), let urls = item.fileURLs, !urls.isEmpty {
                beginIfNeeded()
                pb.writeObjects(urls.map { NSURL(fileURLWithPath: $0) })
                if let text = item.text { pb.setString(text, forType: .string) }
            } else if let text = (plain && plainHasText) ? plainText : (item.text ?? plainText) {
                beginIfNeeded()
                pb.setString(text, forType: .string)
            }

        case .color:
            if !(plain && plainHasText), let hex = item.colorHex, let color = NSColor(hexString: hex) {
                beginIfNeeded()
                pb.writeObjects([color])
            }
            if let text = (plain && plainHasText) ? plainText : item.text {
                beginIfNeeded()
                pb.setString(text, forType: .string)
            }

        default:
            guard let text = plain ? (plainText ?? item.text) : item.text else { return false }
            beginIfNeeded()
            pb.setString(text, forType: .string)
            if !plain {
                if let rtf = item.rtf { pb.setData(rtf, forType: .rtf) }
                if let html = item.html { pb.setData(html, forType: .html) }
            }
        }
        guard wrote else { return false }
        onWritePasteboard?()
        return true
    }

    /// Writes the item and presses ⌘V in the currently frontmost app.
    func paste(item: ClipItem, plain: Bool = false) {
        guard writeToPasteboard(item: item, plain: plain) else {
            NSSound.beep()
            return
        }
        try? storage.incrementStat("pastes")
        if plain { try? storage.incrementStat("plainPastes") }
        sendPasteKeystroke()
    }

    /// Plain-paste hotkey (⇧⌘V): paste the newest item that has text, without formatting.
    func pasteLatestPlain() {
        guard let latest = (try? storage.latestTextItem()) ?? nil else {
            NSSound.beep()
            return
        }
        paste(item: latest, plain: true)
    }

    // MARK: - Key events

    func sendPasteKeystroke() {
        sendKey(keyCode: UInt16(kVK_ANSI_V), flags: .maskCommand)
    }

    func sendKey(keyCode: UInt16, flags: CGEventFlags = []) {
        let source = CGEventSource(stateID: .combinedSessionState)
        if let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true) {
            down.flags = flags
            down.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
            down.post(tap: .cghidEventTap)
        }
        usleep(8000)
        if let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) {
            up.flags = flags
            up.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
            up.post(tap: .cghidEventTap)
        }
    }

    /// Types arbitrary text into the frontmost app using unicode key events.
    func typeText(_ text: String) {
        guard !text.isEmpty else { return }
        let source = CGEventSource(stateID: .combinedSessionState)
        let units = Array(text.utf16)
        var index = 0
        while index < units.count {
            let chunk = Array(units[index..<min(index + 20, units.count)])
            if let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true) {
                down.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                down.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
                down.post(tap: .cghidEventTap)
            }
            if let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) {
                up.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                up.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
                up.post(tap: .cghidEventTap)
            }
            index += 20
        }
    }

    /// Sends the Stack's "After" key/text action after a paste.
    func performAfterAction(_ action: AfterAction) {
        switch action {
        case .none:
            break
        case .down:
            sendKey(keyCode: UInt16(kVK_DownArrow))
        case .right:
            sendKey(keyCode: UInt16(kVK_RightArrow))
        case .tab:
            sendKey(keyCode: UInt16(kVK_Tab))
        case .enter:
            sendKey(keyCode: UInt16(kVK_Return))
        case .shiftEnter:
            sendKey(keyCode: UInt16(kVK_Return), flags: .maskShift)
        case .esc:
            sendKey(keyCode: UInt16(kVK_Escape))
        case .space:
            sendKey(keyCode: UInt16(kVK_Space))
        case .comma:
            typeText(",")
        case .semicolon:
            typeText(";")
        case .custom(let text):
            typeText(text)
        }
    }

    private struct PasteboardSnapshot {
        let items: [[(NSPasteboard.PasteboardType, Data)]]
    }

    private func snapshotPasteboard(_ pb: NSPasteboard) -> PasteboardSnapshot {
        var result: [[(NSPasteboard.PasteboardType, Data)]] = []
        for item in pb.pasteboardItems ?? [] {
            var entries: [(NSPasteboard.PasteboardType, Data)] = []
            for type in item.types {
                if let data = item.data(forType: type) { entries.append((type, data)) }
            }
            if !entries.isEmpty { result.append(entries) }
        }
        return PasteboardSnapshot(items: result)
    }

    private func restorePasteboard(_ snapshot: PasteboardSnapshot, to pb: NSPasteboard) {
        pb.clearContents()
        let items: [NSPasteboardItem] = snapshot.items.map { entries in
            let item = NSPasteboardItem()
            for (type, data) in entries { item.setData(data, forType: type) }
            return item
        }
        if !items.isEmpty { pb.writeObjects(items) }
        onWritePasteboard?()
    }

    /// Copies the selected text of the frontmost app, transforms it and pastes the result back.
    func transformSelection(_ transform: @escaping (String) -> String) {
        let pb = NSPasteboard.general
        let snapshot = snapshotPasteboard(pb)
        let before = pb.changeCount
        onBeginOwnCopy?()
        sendKey(keyCode: UInt16(kVK_ANSI_C), flags: .maskCommand)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            guard let self else { return }
            let didCopy = pb.changeCount != before
            self.onFinishOwnCopy?(didCopy)
            guard didCopy, let copied = pb.string(forType: .string), !copied.isEmpty else {
                if didCopy { self.restorePasteboard(snapshot, to: pb) }
                NSSound.beep()
                return
            }
            let transformed = transform(copied)
            if transformed == copied {
                NSSound.beep()
                self.restorePasteboard(snapshot, to: pb)
                return
            }
            pb.clearContents()
            pb.setString(transformed, forType: .string)
            self.onWritePasteboard?()
            let writtenCount = pb.changeCount
            self.sendPasteKeystroke()
            try? self.storage.incrementStat("transforms")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self else { return }
                // Don't overwrite a newer copy the user or another app made meanwhile.
                if pb.changeCount == writtenCount {
                    self.restorePasteboard(snapshot, to: pb)
                }
            }
        }
    }
}

extension NSColor {
    /// Creates a color from "#RRGGBB", "#RGB" or "#RRGGBBAA".
    convenience init?(hexString: String) {
        guard let c = BuiltinTransforms.parseHexColor(hexString) else { return nil }
        self.init(srgbRed: CGFloat(c.r) / 255, green: CGFloat(c.g) / 255, blue: CGFloat(c.b) / 255, alpha: CGFloat(c.a))
    }

    var hexString: String {
        guard let rgb = usingColorSpace(.sRGB) else { return "#000000" }
        let r = Int((rgb.redComponent * 255).rounded())
        let g = Int((rgb.greenComponent * 255).rounded())
        let b = Int((rgb.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
