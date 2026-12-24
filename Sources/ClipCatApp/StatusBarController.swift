// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore

/// Menu bar icon + menu. Supports ⌥-click (toggle ignoreEvents) and ⌥⇧-click (ignore next copy).
final class StatusBarController: NSObject {
    private var statusItem: NSStatusItem?
    private let settings: SettingsStore

    var onOpenPopup: (() -> Void)?
    var onCaptureText: (() -> Void)?
    var onCaptureTranslate: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onOpenGuide: (() -> Void)?
    var onOpenChallenges: (() -> Void)?
    var onOpenWhatsNew: (() -> Void)?
    var onToggleIgnoreEvents: (() -> Void)?
    var onIgnoreNextCopy: (() -> Void)?
    var onQuit: (() -> Void)?
    var shortcutsProvider: (() -> [(String, String)])?
    var ignoreEventsProvider: (() -> Bool)?

    init(settings: SettingsStore) {
        self.settings = settings
        super.init()
        setup()
        NotificationCenter.default.addObserver(self, selector: #selector(didCopy(_:)), name: .clipcatDidCopyItem, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged), name: .clipcatSettingsChanged, object: nil)
    }

    private func setup() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let description = L("SmartPaste clipboard history", "SmartPaste 剪贴板历史")
            let symbol = NSImage(systemSymbolName: "list.clipboard.fill", accessibilityDescription: description)
                ?? NSImage(systemSymbolName: "doc.on.clipboard.fill", accessibilityDescription: description)
                ?? NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: description)
            symbol?.isTemplate = true
            button.image = symbol
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(buttonClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = L("SmartPaste — clipboard history (click to open, or press ⌥⌘V)",
                               "SmartPaste 剪贴板历史（点击打开，或按 ⌥⌘V）")
        }
        statusItem = item
        updateVisibility()
    }

    func updateVisibility() {
        statusItem?.isVisible = settings.bool(.showMenuIcon)
    }

    private func updateRecentTitle(_ text: String?) {
        guard let button = statusItem?.button else { return }
        if settings.bool(.showRecentCopyInMenuBar), let text, !text.isEmpty {
            let oneLine = text.replacingOccurrences(of: "\n", with: " ")
            button.title = " " + String(oneLine.prefix(18))
        } else {
            button.title = ""
        }
    }

    @objc private func didCopy(_ note: Notification) {
        guard let item = note.object as? ClipItem else { return }
        if item.kind == .image {
            updateRecentTitle(L("Image", "图片"))
        } else {
            updateRecentTitle(item.previewLine(maskPasswords: settings.bool(.maskPasswords)))
        }
    }

    @objc private func settingsChanged() {
        updateVisibility()
        if !settings.bool(.showRecentCopyInMenuBar) { updateRecentTitle(nil) }
    }

    @objc private func buttonClicked(_ sender: Any?) {
        let flags = NSApp.currentEvent?.modifierFlags ?? []
        if flags.contains(.option) && flags.contains(.shift) {
            onIgnoreNextCopy?()
            return
        }
        if flags.contains(.option) {
            onToggleIgnoreEvents?()
            return
        }
        let menu = buildMenu()
        statusItem?.menu = menu
        statusItem?.button?.performClick(nil)
        statusItem?.menu = nil
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        @discardableResult
        func add(_ title: String, _ sel: Selector?, key: String = "") -> NSMenuItem {
            let item = NSMenuItem(title: title, action: sel, keyEquivalent: key)
            item.target = self
            menu.addItem(item)
            return item
        }

        let openTitle: String
        if let spec = HotkeySpec.parse(settings.string(.hotkeyPopup)) {
            openTitle = L("Open Clipboard History", "打开剪贴板历史") + "  (\(spec.displayString))"
        } else {
            openTitle = L("Open Clipboard History", "打开剪贴板历史")
        }
        add(openTitle, #selector(mOpenPopup), key: "")
        add(L("Capture Text", "屏幕取字"), #selector(mCaptureText))
        add(L("Capture & Translate", "截图翻译"), #selector(mCaptureTranslate))
        menu.addItem(.separator())

        let shortcutsItem = add(L("Shortcuts", "快捷键"), nil)
        let shortcutsMenu = NSMenu(title: L("Shortcuts", "快捷键"))
        shortcutsMenu.autoenablesItems = false
        for (title, combo) in shortcutsProvider?() ?? [] {
            let it = NSMenuItem(title: "\(title)   \(combo)", action: nil, keyEquivalent: "")
            it.isEnabled = false
            shortcutsMenu.addItem(it)
        }
        shortcutsItem.submenu = shortcutsMenu

        add(L("Guide", "使用指南"), #selector(mOpenGuide))
        add(L("Challenges", "挑战"), #selector(mOpenChallenges))
        add(L("What's New", "更新内容"), #selector(mOpenWhatsNew))
        menu.addItem(.separator())

        if ignoreEventsProvider?() == true {
            let busy = NSMenuItem(title: L("Ignoring new copies (click to resume)", "正在忽略新复制（点击恢复）"), action: #selector(mOpenPopup), keyEquivalent: "")
            busy.target = self
            busy.isEnabled = false
            menu.addItem(busy)
            menu.addItem(.separator())
        }

        add(L("Settings…", "设置…"), #selector(mOpenSettings), key: ",")
        add(L("About SmartPaste", "关于 SmartPaste"), #selector(mAbout))
        menu.addItem(.separator())
        add(L("Quit SmartPaste", "退出 SmartPaste"), #selector(mQuit), key: "q")
        return menu
    }

    @objc private func mOpenPopup() { onOpenPopup?() }
    @objc private func mCaptureText() { onCaptureText?() }
    @objc private func mCaptureTranslate() { onCaptureTranslate?() }
    @objc private func mOpenSettings() { onOpenSettings?() }
    @objc private func mOpenGuide() { onOpenGuide?() }
    @objc private func mOpenChallenges() { onOpenChallenges?() }
    @objc private func mOpenWhatsNew() { onOpenWhatsNew?() }
    @objc private func mQuit() { onQuit?() }
    @objc private func mAbout() {
        let alert = NSAlert()
        alert.messageText = "SmartPaste"
        alert.informativeText = L("SmartPaste \(ClipCatInfo.version)\nA fast, private clipboard manager for macOS.\nMIT License · no telemetry · everything stays on your Mac.",
                                  "SmartPaste \(ClipCatInfo.version)\n极速、私密的 macOS 剪贴板管理器。\nMIT 协议 · 无遥测 · 所有数据都留在你的 Mac 上。")
        alert.runModal()
    }
}
