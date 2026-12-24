// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore
import Carbon.HIToolbox

final class AppDelegate: NSObject, NSApplicationDelegate, HotkeyCenterDelegate {
    let model = AppModel.shared
    private var monitor: ClipboardMonitor!
    private var hotkeys: HotkeyCenter!
    private var pasteEngine: PasteEngine!
    private var popup: PopupPanelController!
    private var preview: PreviewPanelController!
    private var notesManager: NotesManager!
    private var stack: StackPanelController!
    private var capture: CaptureController!
    private var statusBar: StatusBarController!
    private var settingsWindow: SettingsWindowController?
    private var quickBar: QuickBarController!
    private var onboardingController: OnboardingWindowController?
    private var guideWindow: GuideWindowController?
    private var challengesWindow: ChallengesWindowController?
    private var whatsNewWindow: WhatsNewWindowController?
    private var accessibilityTimer: Timer?
    private var editKeyMonitor: Any?

    // Hold-to-paste state
    private var holdFromHotkey = false
    private var holdFromDoubleTap = false
    private var popupHoldFlags: CGEventFlags?

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A menu-bar clipboard manager must stay alive with no visible windows.
        ProcessInfo.processInfo.disableAutomaticTermination("SmartPaste is a menu-bar clipboard manager")
        Localization.configure(model.settings.string(.language))
        DragTempFiles.cleanupAll()
        installEditKeyMonitor()

        pasteEngine = PasteEngine(storage: model.storage, settings: model.settings)
        notesManager = NotesManager()
        stack = StackPanelController(pasteEngine: pasteEngine)

        monitor = ClipboardMonitor(storage: model.storage, settings: model.settings)
        monitor.transformsProvider = { AppModel.shared.customTransforms }
        monitor.stackOpenProvider = { [weak self] in self?.stack.isOpen ?? false }
        monitor.onNewCopyForStack = { [weak self] item in self?.stack.add(item: item, fromMonitor: true) }
        monitor.start()
        pasteEngine.onWritePasteboard = { [weak monitor] in monitor?.markSelfWrite() }
        pasteEngine.onBeginOwnCopy = { [weak monitor] in monitor?.beginOwnCopy() }
        pasteEngine.onFinishOwnCopy = { [weak monitor] captured in monitor?.finishOwnCopy(captured: captured) }

        capture = CaptureController(settings: model.settings)
        capture.onWritePasteboard = { [weak monitor] in monitor?.markSelfWrite() }
        capture.sendCopyKey = { [weak pasteEngine] in
            pasteEngine?.sendKey(keyCode: UInt16(kVK_ANSI_C), flags: .maskCommand)
        }
        capture.beginOwnCopy = { [weak monitor] in monitor?.beginOwnCopy() }
        capture.finishOwnCopy = { [weak monitor] captured in monitor?.finishOwnCopy(captured: captured) }
        capture.onOpenPreview = { [weak self] item, screen, targetApp in
            self?.popup.hide()
            self?.preview.show(entry: .history(item), nextTo: nil, on: screen, targetApp: targetApp)
        }

        popup = PopupPanelController(pasteEngine: pasteEngine)
        preview = PreviewPanelController(pasteEngine: pasteEngine)
        popup.onOpenPreview = { [weak self] entry in
            self?.preview.show(entry: entry, nextTo: self?.popup.panelFrame, targetApp: self?.popup.pasteTargetApp)
        }
        popup.onClosePreview = { [weak self] in self?.preview.close() }
        popup.onPreviewIsOpen = { [weak self] in self?.preview.isOpen ?? false }
        preview.onDismissOutside = { [weak self] in self?.popup.hide() }
        preview.onPasteRequested = { [weak self] item, plain, targetApp in
            guard let self else { return }
            self.preview.close()
            self.popup.pasteFromPreview(item: item, plain: plain, targetApp: targetApp)
        }
        preview.onAddToFavorites = { [weak self] entry in
            self?.popup.addToFavorites(entry: entry)
        }
        preview.onEditAsNote = { [weak self] text in
            self?.editTextAsNote(text)
        }
        popup.onOpenNote = { [weak self] note in
            self?.notesManager.open(noteID: note.id)
        }
        popup.onOpenStack = { [weak self] st in
            self?.stack.open(record: st)
        }
        popup.onSplitToStack = { [weak self] items in
            self?.stack.addAndShow(items: items)
        }
        popup.onOpenSettings = { [weak self] in
            self?.openSettingsWindow()
        }
        NotificationCenter.default.addObserver(forName: .clipcatStackAddItem, object: nil, queue: .main) { [weak self] note in
            guard let item = note.object as? ClipItem, let self else { return }
            self.popup.hide()
            self.stack.addAndShow(item: item)
        }

        hotkeys = HotkeyCenter()
        hotkeys.delegate = self
        hotkeys.reload(settings: model.settings)
        _ = hotkeys.start()

        setupStatusBar()

        quickBar = QuickBarController(settings: model.settings)
        quickBar.onOpenHistory = { [weak self] in self?.popup.show() }
        quickBar.onOpenFavorites = { [weak self] in
            guard let self, let id = try? self.model.storage.favoritesFolderID() else { return }
            self.popup.show(tab: .folder(id))
        }
        quickBar.onOpenNotes = { [weak self] in self?.popup.show(tab: .notes) }
        quickBar.onNewNote = { [weak self] in self?.createNewNote() }
        quickBar.onCaptureText = { [weak self] in self?.startCapture(translate: false) }
        quickBar.onCaptureTranslate = { [weak self] in self?.startCapture(translate: true) }
        quickBar.onOpenSettings = { [weak self] in self?.openSettingsWindow() }

        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged), name: .clipcatSettingsChanged, object: nil)
        NotificationCenter.default.addObserver(forName: .clipcatIgnoreNextCopy, object: nil, queue: .main) { [weak self] _ in
            self?.monitor.ignoreNextCopy = true
        }

        WindowPrivacy.applyAll()

        seedWelcomeIfNeeded()
        presentFirstRunOrWhatsNew()
        if model.settings.bool(.showNotifications), model.settings.bool(.didCompleteOnboarding) {
            SystemNotifier.requestAuthorizationIfNeeded()
        }

        // Prompt for Accessibility (needed for global shortcuts and pasting into other apps).
        if !AXIsProcessTrusted() {
            promptAccessibility()
            let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
                guard let self else { return }
                if AXIsProcessTrusted() {
                    self.accessibilityTimer?.invalidate()
                    self.accessibilityTimer = nil
                    _ = self.hotkeys.start()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            accessibilityTimer = timer
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if model.settings.bool(.clearHistoryOnQuit) {
            try? model.storage.clearHistory(includingPinned: false)
        }
        if model.settings.bool(.clearSystemClipboardOnClear) && model.settings.bool(.clearHistoryOnQuit) {
            NSPasteboard.general.clearContents()
        }
        notesManager?.saveAll()
        stack?.close()
        hotkeys?.stop()
        ProcessRunner.terminateAll()
        DragTempFiles.cleanupAll()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Reopening from Applications/Spotlight: bring an open note forward, otherwise show the popup.
        if let noteWindow = notesManager?.frontmostNoteWindow() {
            NSApp.activate(ignoringOtherApps: true)
            noteWindow.makeKeyAndOrderFront(nil)
            return true
        }
        popup?.show()
        return true
    }

    // MARK: - Status bar

    private func setupStatusBar() {
        statusBar = StatusBarController(settings: model.settings)
        statusBar.onOpenPopup = { [weak self] in self?.popup.show() }
        statusBar.onCaptureText = { [weak self] in self?.startCapture(translate: false) }
        statusBar.onCaptureTranslate = { [weak self] in self?.startCapture(translate: true) }
        statusBar.onOpenSettings = { [weak self] in self?.openSettingsWindow() }
        statusBar.onOpenGuide = { [weak self] in self?.openGuide() }
        statusBar.onOpenChallenges = { [weak self] in self?.openChallenges() }
        statusBar.onOpenWhatsNew = { [weak self] in self?.openWhatsNew() }
        statusBar.onToggleIgnoreEvents = { [weak self] in
            guard let self else { return }
            let current = self.model.settings.bool(.ignoreEvents)
            self.model.settings.set(.ignoreEvents, !current)
            self.model.notifyDataChanged()
            NotificationCenter.default.post(name: .clipcatSettingsChanged, object: nil)
        }
        statusBar.onIgnoreNextCopy = { [weak self] in
            self?.monitor.ignoreNextCopy = true
        }
        statusBar.onQuit = { NSApp.terminate(nil) }
        statusBar.shortcutsProvider = { [weak self] in
            self?.shortcutReference() ?? []
        }
        statusBar.ignoreEventsProvider = { [weak self] in
            self?.model.settings.bool(.ignoreEvents) ?? false
        }
        NotificationCenter.default.addObserver(forName: .clipcatDidCopyItem, object: nil, queue: .main) { [weak self] _ in
            self?.statusBar.updateVisibility()
        }
    }

    private func shortcutReference() -> [(String, String)] {
        var result: [(String, String)] = []
        for (action, key) in HotkeyCenter.actionForKey {
            if let spec = HotkeySpec.parse(model.settings.string(key)) {
                result.append((actionTitle(action), spec.displayString))
            }
        }
        return result
    }

    private func actionTitle(_ action: HotkeyAction) -> String {
        switch action {
        case .popup: return L("Open SmartPaste", "打开 SmartPaste")
        case .pastePlain: return L("Paste as plain text", "纯文本粘贴")
        case .favorite: return L("Save to Favorites", "添加到收藏")
        case .preview: return L("Toggle preview", "切换预览")
        case .stack: return L("Open/Close Stack", "打开/关闭 Stack")
        case .stackAdd: return L("Add to Stack", "加入 Stack")
        case .stackPaste: return L("Paste from Stack", "从 Stack 粘贴")
        case .stackKeyModeToggle: return L("Toggle Stack keys", "切换 Stack 按键模式")
        case .stackAfterCycle: return L("Cycle after-paste action", "切换 Stack 后续动作")
        case .captureText: return L("Capture text from screen", "屏幕取字")
        case .captureTranslate: return L("Capture and translate", "截图翻译")
        case .newNote: return L("New note", "新建笔记")
        case .delete: return L("Delete item", "删除选中项")
        case .pin: return L("Pin popup", "固定弹窗")
        case .copyTranslate: return L("Copy and translate", "复制并翻译")
        case .openSettings: return L("Open Settings", "打开设置")
        case .openFavorites: return L("Open Favorites", "打开收藏页")
        case .openNotes: return L("Open Notes", "打开笔记页")
        case .toggleQuickBar: return L("Toggle Quick Bar", "显示/隐藏悬浮球")
        case .toggleIgnore: return L("Pause / resume capture", "暂停/恢复剪贴板记录")
        }
    }

    // MARK: - Accessibility

    private func promptAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        AXIsProcessTrustedWithOptions(options)
    }

    @objc private func settingsChanged() {
        hotkeys.reload(settings: model.settings)
        model.applyLanguageSetting()
        statusBar.updateVisibility()
        popup?.applySettings()
        preview?.applySettings()
        stack?.applySettings()
        notesManager?.applySettings()
        settingsWindow?.applyTheme()
        quickBar?.applySettings()
        WindowPrivacy.applyAll()
    }

    // MARK: - HotkeyCenterDelegate

    func hotkeyDown(_ action: HotkeyAction, spec: HotkeySpec) -> Bool {
        switch action {
        case .popup:
            if popup.isShown {
                popup.hide()
                return true
            }
            if model.settings.bool(.hotkeyHoldMode) {
                popupHoldFlags = cgFlags(from: spec.modifiers)
                holdFromHotkey = true
                popup.show(hold: true)
            } else {
                popup.show(hold: false)
            }
            return true

        case .pastePlain:
            pasteEngine.pasteLatestPlain()
            return true

        case .favorite:
            if popup.isShown {
                popup.addSelectedToFavorites()
                return true
            }
            return false

        case .preview:
            if popup.isShown {
                popup.togglePreviewForSelected()
                return true
            }
            return false

        case .stack:
            toggleStackPanel()
            return true

        case .stackAdd:
            addSelectionToStack()
            return true

        case .stackPaste:
            pasteFromStackOrOrder()
            return true

        case .stackKeyModeToggle:
            if stack.isOpen {
                stack.toggleKeysMode()
                return true
            }
            return false

        case .stackAfterCycle:
            if stack.isOpen {
                stack.cycleAfterAction()
                return true
            }
            return false

        case .captureText:
            startCapture(translate: false)
            return true

        case .captureTranslate:
            startCapture(translate: true)
            return true

        case .newNote:
            createNewNote()
            return true

        case .delete:
            if popup.isShown {
                popup.deleteSelected()
                return true
            }
            return false

        case .pin:
            if popup.isShown {
                popup.pinCurrent()
                return true
            }
            return false

        case .copyTranslate:
            capture.copyAndTranslate()
            return true

        case .openSettings:
            openSettingsWindow()
            return true

        case .openFavorites:
            if let fav = try? model.storage.favoritesFolderID() {
                popup.show(tab: .folder(fav))
            }
            return true

        case .openNotes:
            popup.show(tab: .notes)
            return true

        case .toggleQuickBar:
            let enabled = !model.settings.bool(.showQuickBar)
            model.settings.set(.showQuickBar, enabled)
            NotificationCenter.default.post(name: .clipcatSettingsChanged, object: nil)
            Toast.show(enabled ? L("Quick Bar enabled", "悬浮球已开启") : L("Quick Bar closed", "悬浮球已关闭"), duration: 1.6)
            return true

        case .toggleIgnore:
            let current = model.settings.bool(.ignoreEvents)
            model.settings.set(.ignoreEvents, !current)
            model.notifyDataChanged()
            NotificationCenter.default.post(name: .clipcatSettingsChanged, object: nil)
            Toast.show(current ? L("Clipboard capture resumed", "已恢复记录剪贴板") : L("Clipboard capture paused", "已暂停记录剪贴板"), duration: 1.8)
            return true
        }
    }

    private func endPopupHold() {
        holdFromHotkey = false
        popupHoldFlags = nil
        guard popup.isShown else { return }
        if model.settings.bool(.keepOpenOnModifierRelease) {
            popup.convertToStayOpen()
        } else {
            popup.endHold()
        }
    }

    func hotkeyUp(_ action: HotkeyAction) {
        if action == .popup, holdFromHotkey {
            endPopupHold()
        }
    }

    func holdModeKeyDown(keyCode: UInt32, flags: CGEventFlags, isRepeat: Bool) -> Bool {
        popup.handleHoldKey(keyCode: keyCode, flags: flags, isRepeat: isRepeat)
    }

    func stackKeyDown(keyCode: UInt32, flags: CGEventFlags, isRepeat: Bool) -> Bool {
        stack.handleKeyDown(keyCode: keyCode, flags: flags, isRepeat: isRepeat)
    }

    func modifierFlagsChanged(_ flags: CGEventFlags) {
        if holdFromHotkey, let required = popupHoldFlags, !flags.isSuperset(of: required) {
            endPopupHold()
        }
    }

    func modifierDoubleTapPressBegan(_ modifier: String) {
        guard modifier == model.settings.string(.doubleTapModifier) else { return }
        guard !popup.isShown else { return }
        holdFromDoubleTap = true
        popup.show(hold: true)
    }

    func modifierDoubleTapReleased(_ modifier: String, heldLong: Bool) {
        if holdFromDoubleTap && modifier == model.settings.string(.doubleTapModifier) {
            holdFromDoubleTap = false
            if heldLong {
                popup.endHold()
            } else {
                popup.convertToStayOpen()
            }
            return
        }
        if !heldLong {
            _ = triggerTransformShortcut("double:\(modifier)")
        }
    }

    func capsLockDoubleTapped() {
        _ = triggerTransformShortcut("double:caps")
    }

    func shortcutMatched(spec: HotkeySpec) -> Bool {
        if triggerTransformShortcut("key:\(spec.storageValue)") { return true }
        if let folders = try? model.storage.folders(),
           let folder = folders.first(where: { $0.shortcut == spec.storageValue }) {
            popup.show(tab: .folder(folder.id))
            return true
        }
        return false
    }

    /// Handles standard text-editing shortcuts without installing an NSApp.mainMenu.
    /// Assigning the main menu makes macOS load SwiftUI/Vision/ScreenCaptureKit menu services
    /// and adds ~30 MB RSS, so SmartPaste edits through this lightweight local monitor instead.
    private func installEditKeyMonitor() {
        editKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleEditShortcut(event)
        }
    }

    private func handleEditShortcut(_ event: NSEvent) -> NSEvent? {
        if ShortcutRecorderButton.isRecordingAnywhere { return event }
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard mods == [.command] || mods == [.command, .shift] else { return event }
        let keyWindow = NSApp.keyWindow
        let key = (event.charactersIgnoringModifiers ?? "").lowercased()

        if key == "q", mods == [.command] {
            NSApp.terminate(nil)
            return nil
        }
        if key == "w", mods == [.command] {
            // Preview, Stack and Popup handle their own window close/visibility.
            if keyWindow is PreviewPanel || keyWindow is StackPanel || keyWindow is PopupPanel { return event }
            keyWindow?.performClose(nil)
            return nil
        }

        guard let responder = keyWindow?.firstResponder as? NSTextView else { return event }
        let keyWindowHandlesItsOwnKeys = keyWindow is PreviewPanel || keyWindow is StackPanel || keyWindow is PopupPanel
        if !responder.isEditable {
            // Read-only selectable text views (Guide, What's New, Notes translation) still need
            // copy/select-all; Preview/Stack/Popup keep their own key handling.
            guard responder.isSelectable, !keyWindowHandlesItsOwnKeys else { return event }
            switch (key, mods) {
            case ("a", [.command]):
                NSApp.sendAction(#selector(NSText.selectAll(_:)), to: responder, from: nil)
                return nil
            case ("c", [.command]):
                NSApp.sendAction(#selector(NSText.copy(_:)), to: responder, from: nil)
                return nil
            default:
                return event
            }
        }
        switch (key, mods) {
        case ("a", [.command]):
            NSApp.sendAction(#selector(NSText.selectAll(_:)), to: responder, from: nil)
            return nil
        case ("c", [.command]):
            NSApp.sendAction(#selector(NSText.copy(_:)), to: responder, from: nil)
            return nil
        case ("v", [.command]):
            NSApp.sendAction(#selector(NSText.paste(_:)), to: responder, from: nil)
            return nil
        case ("x", [.command]):
            NSApp.sendAction(#selector(NSText.cut(_:)), to: responder, from: nil)
            return nil
        case ("z", [.command]):
            responder.undoManager?.undo()
            return nil
        case ("z", [.command, .shift]):
            responder.undoManager?.redo()
            return nil
        default:
            return event
        }
    }

    private func triggerTransformShortcut(_ key: String) -> Bool {
        guard let transform = model.customTransforms.first(where: { $0.shortcut == key }) else { return false }
        pasteEngine.transformSelection { text in
            TransformEngine.apply(transform, to: text)
        }
        return true
    }

    private func cgFlags(from carbon: UInt32) -> CGEventFlags {
        var flags: CGEventFlags = []
        if carbon & HotkeySpec.cmd != 0 { flags.insert(.maskCommand) }
        if carbon & HotkeySpec.shift != 0 { flags.insert(.maskShift) }
        if carbon & HotkeySpec.option != 0 { flags.insert(.maskAlternate) }
        if carbon & HotkeySpec.control != 0 { flags.insert(.maskControl) }
        return flags
    }

    // MARK: - Feature hooks

    func toggleStackPanel() {
        stack.toggle()
    }

    func addSelectionToStack() {
        if popup.isShown {
            popup.hide()
            popup.sendSelectedToStack()
            return
        }
        let pb = NSPasteboard.general
        let before = pb.changeCount
        monitor.beginOwnCopy()
        pasteEngine.sendKey(keyCode: UInt16(kVK_ANSI_C), flags: .maskCommand)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            guard let self else { return }
            let didCopy = pb.changeCount != before
            self.monitor.finishOwnCopy(captured: didCopy)
            if didCopy, let s = pb.string(forType: .string), !s.isEmpty {
                let item = ClipItem(kind: ContentClassifier.classifyText(s), text: s)
                self.stack.addAndShow(item: item)
            } else if let latest = (try? self.model.storage.items(limit: 1))?.first {
                self.stack.addAndShow(item: latest)
            } else {
                NSSound.beep()
            }
        }
    }

    func pasteFromStackOrOrder() {
        stack.pasteFromShortcut()
    }

    func startCapture(translate: Bool) {
        capture.start(translate: translate)
    }

    func createNewNote() {
        if popup.isShown {
            if popup.selectedEntryIsMasked {
                Toast.show(L("Masked items cannot be edited as notes", "掩码条目不能编辑为笔记"), duration: 2.0)
                return
            }
            if let text = popup.selectedEntryForNote(), !text.isEmpty {
                popup.hide()
                notesManager.newNote(text: text)
                return
            }
        }
        // Try to capture the current selection of the frontmost app (like ⌘C, ignored by history).
        let pb = NSPasteboard.general
        let before = pb.changeCount
        monitor.beginOwnCopy()
        pasteEngine.sendKey(keyCode: UInt16(kVK_ANSI_C), flags: .maskCommand)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            guard let self else { return }
            let didCopy = pb.changeCount != before
            self.monitor.finishOwnCopy(captured: didCopy)
            var captured = ""
            if didCopy, let s = pb.string(forType: .string), !s.isEmpty {
                captured = s
            }
            self.notesManager.newNote(text: captured)
        }
    }

    func editTextAsNote(_ text: String) {
        popup.hide()
        notesManager.newNote(text: text)
    }

    private func ensureSettingsWindow() -> SettingsWindowController {
        if let existing = settingsWindow { return existing }
        let controller = SettingsWindowController()
        controller.onOpenGuide = { [weak self] in self?.openGuide() }
        controller.onOpenChallenges = { [weak self] in self?.openChallenges() }
        controller.onOpenWhatsNew = { [weak self] in self?.openWhatsNew() }
        controller.onShowOnboarding = { [weak self] in self?.showOnboarding() }
        controller.onCheckUpdates = { [weak self] in self?.checkForUpdates() }
        settingsWindow = controller
        return controller
    }

    func openSettingsWindow() {
        ensureSettingsWindow().open()
    }

    func openGuide() {
        if guideWindow == nil { guideWindow = GuideWindowController() } else { guideWindow?.reload() }
        guideWindow?.open()
    }

    func openChallenges() {
        if challengesWindow == nil { challengesWindow = ChallengesWindowController() }
        challengesWindow?.open()
    }

    func openWhatsNew() {
        if whatsNewWindow == nil { whatsNewWindow = WhatsNewWindowController() } else { whatsNewWindow?.reload() }
        whatsNewWindow?.open()
        model.settings.set(.lastSeenVersion, ClipCatInfo.version)
    }

    func showOnboarding() {
        if onboardingController == nil {
            let controller = OnboardingWindowController()
            controller.onFinish = { [weak self] in
                guard let self else { return }
                self.model.settings.set(.didCompleteOnboarding, true)
                self.model.settings.set(.lastSeenVersion, ClipCatInfo.version)
                self.onboardingController = nil
                if self.model.settings.bool(.showNotifications) {
                    SystemNotifier.requestAuthorizationIfNeeded()
                }
            }
            onboardingController = controller
        }
        onboardingController?.open()
    }

    /// Adds a small welcome note and snippet once (never touches clipboard history).
    private func seedWelcomeIfNeeded() {
        guard !model.settings.bool(.didSeedWelcome) else { return }
        model.settings.set(.didSeedWelcome, true)
        let noteContent = L(
            "# Welcome to SmartPaste\n\nSmartPaste keeps everything you copy close at hand.\n\n- Press **⌥⌘V** to open your clipboard history\n- Start a list with `- ` and mark items done with `- [ ]`\n- Press **⌘L** to translate this note side by side\n- Press **⌥⌘X** to turn any selection into a new note\n\nEverything stays on this Mac.",
            "# 欢迎使用 SmartPaste\n\nSmartPaste 把您复制的所有内容整理在手边。\n\n- 按 **⌥⌘V** 打开剪贴板历史\n- 输入 `- ` 创建列表，输入 `- [ ]` 创建检查清单\n- 按 **⌘L** 并排翻译这篇笔记\n- 按 **⌥⌘X** 把选中的内容变成新笔记\n\n所有数据都只保存在本机。"
        )
        if ((try? model.storage.notes())?.isEmpty ?? false) {
            _ = try? model.storage.addNote(title: L("Welcome to SmartPaste", "欢迎使用 SmartPaste"), content: noteContent)
        }
        if let fav = try? model.storage.favoritesFolderID(),
           ((try? model.storage.snippetCount(folderID: fav)) ?? 0) == 0 {
            let snippetText = L("Hello from SmartPaste! This is a sample favorite snippet — edit or delete it in Settings → Snippets.",
                                "你好，这是来自 SmartPaste 的示例片段！可以在 设置 → 收藏与片段 中编辑或删除。")
            _ = try? model.storage.addSnippet(folderID: fav, name: L("Welcome snippet", "欢迎片段"), text: snippetText, kind: .plainText)
        }
        model.notifyDataChanged()
    }

    private func presentFirstRunOrWhatsNew() {
        let version = ClipCatInfo.version
        if !model.settings.bool(.didCompleteOnboarding) {
            showOnboarding()
            return
        }
        let lastSeen = model.settings.string(.lastSeenVersion)
        if lastSeen.isEmpty {
            model.settings.set(.lastSeenVersion, version)
        } else if lastSeen != version {
            openWhatsNew()
        }
    }

    func checkForUpdates() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.1.0"
        let alert = NSAlert()
        alert.messageText = L("SmartPaste \(version)", "SmartPaste \(version)")
        alert.informativeText = L("You are running the latest version. SmartPaste has no built-in auto-updater — new releases are published on the project's source code page.",
                                  "当前已是最新版本。SmartPaste 不内置自动更新，新版本会在项目源码主页发布。")
        alert.addButton(withTitle: L("OK", "好"))
        alert.runModal()
    }
}
