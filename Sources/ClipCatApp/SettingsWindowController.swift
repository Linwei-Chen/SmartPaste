// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore

enum SettingsTab: Int, CaseIterable {
    case general, appearance, shortcuts, clipboardNotes, snippets, transforms, preview, textCapture, captureTranslate, advanced, storage, ignore, about

    var title: String {
        switch self {
        case .general: return L("General", "通用")
        case .appearance: return L("Appearance", "外观")
        case .shortcuts: return L("Shortcuts", "快捷键")
        case .clipboardNotes: return L("Clipboard & Notes", "剪贴板与笔记")
        case .snippets: return L("Snippets", "收藏与片段")
        case .transforms: return L("Transforms & Rules", "变换与规则")
        case .preview: return L("Preview", "预览")
        case .textCapture: return L("Text Capture", "屏幕取字")
        case .captureTranslate: return L("Capture & Translate", "截图与翻译")
        case .advanced: return L("Advanced & Privacy", "高级与隐私")
        case .storage: return L("Storage", "存储")
        case .ignore: return L("Ignore", "忽略")
        case .about: return L("About", "关于")
        }
    }
}

final class SettingsWindowController: NSWindowController {
    let model = AppModel.shared
    var settings: SettingsStore { model.settings }

    private(set) var currentTab: SettingsTab = .general
    private var sidebarButtons: [SettingsTab: ActionButton] = [:]
    private var scrollView: NSScrollView!
    private var sidebarEffect: NSVisualEffectView!
    private var keyMonitor: Any?
    private var currentPane: SettingsPane?

    // Hooks wired by AppDelegate
    var onOpenGuide: (() -> Void)?
    var onOpenChallenges: (() -> Void)?
    var onOpenWhatsNew: (() -> Void)?
    var onShowOnboarding: (() -> Void)?
    var onCheckUpdates: (() -> Void)?
    var selectedSnippetFolderID: Int64?
    var selectedQuickKindRaw: String = ContentKind.plainText.rawValue
    var transformEditor: TransformEditorController?

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 880, height: 620),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = L("SmartPaste Settings", "SmartPaste 设置")
        window.minSize = NSSize(width: 720, height: 480)
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        buildUI()
        window.delegate = self
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func applyTheme() {
        switch settings.string(.theme) {
        case "light": window?.appearance = NSAppearance(named: .aqua)
        case "dark": window?.appearance = NSAppearance(named: .darkAqua)
        default: window?.appearance = nil
        }
    }

    func open(tab: SettingsTab = .general) {
        applyTheme()
        select(tab)
        if window?.isVisible != true {
            window?.center()
        }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        WindowPrivacy.apply(to: window)
    }

    private func buildUI() {
        guard let window else { return }
        let root = NSView()
        window.contentView = root

        sidebarEffect = NSVisualEffectView()
        sidebarEffect.material = .sidebar
        sidebarEffect.blendingMode = .behindWindow
        sidebarEffect.state = .active
        sidebarEffect.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(sidebarEffect)

        let sidebarStack = NSStackView()
        sidebarStack.orientation = .vertical
        sidebarStack.alignment = .leading
        sidebarStack.spacing = 2
        sidebarStack.translatesAutoresizingMaskIntoConstraints = false
        sidebarEffect.addSubview(sidebarStack)

        for tab in SettingsTab.allCases {
            let btn = ActionButton(title: tab.title, style: .inline) { [weak self] in self?.select(tab) }
            btn.isBordered = false
            btn.alignment = .left
            btn.font = .systemFont(ofSize: 13)
            btn.contentTintColor = .labelColor
            btn.refusesFirstResponder = true
            btn.wantsLayer = true
            btn.layer?.cornerRadius = 6
            btn.translatesAutoresizingMaskIntoConstraints = false
            btn.heightAnchor.constraint(equalToConstant: 28).isActive = true
            btn.widthAnchor.constraint(equalToConstant: 168).isActive = true
            sidebarButtons[tab] = btn
            sidebarStack.addArrangedSubview(btn)
        }

        let separator = NSView()
        separator.wantsLayer = true
        separator.layer?.backgroundColor = NSColor.separatorColor.cgColor
        separator.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(separator)

        scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        root.addSubview(scrollView)

        NSLayoutConstraint.activate([
            sidebarEffect.topAnchor.constraint(equalTo: root.topAnchor),
            sidebarEffect.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sidebarEffect.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sidebarEffect.widthAnchor.constraint(equalToConstant: 190),
            sidebarStack.topAnchor.constraint(equalTo: sidebarEffect.topAnchor, constant: 16),
            sidebarStack.leadingAnchor.constraint(equalTo: sidebarEffect.leadingAnchor, constant: 11),
            sidebarStack.trailingAnchor.constraint(equalTo: sidebarEffect.trailingAnchor, constant: -11),
            separator.leadingAnchor.constraint(equalTo: sidebarEffect.trailingAnchor),
            separator.topAnchor.constraint(equalTo: root.topAnchor),
            separator.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            separator.widthAnchor.constraint(equalToConstant: 1),
            scrollView.leadingAnchor.constraint(equalTo: separator.trailingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: root.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
    }

    func select(_ tab: SettingsTab) {
        currentTab = tab
        for (t, btn) in sidebarButtons {
            btn.layer?.backgroundColor = (t == tab ? NSColor.controlAccentColor.withAlphaComponent(0.18) : NSColor.clear).cgColor
            btn.contentTintColor = (t == tab ? .controlAccentColor : .labelColor)
            btn.font = .systemFont(ofSize: 13, weight: t == tab ? .medium : .regular)
        }
        reloadCurrentPane()
    }

    func reloadCurrentPane() {
        ShortcutRecorderButton.stopAll(in: scrollView.documentView)
        window?.makeFirstResponder(nil)
        let pane = makePane(for: currentTab)
        present(pane)
    }

    private func present(_ pane: SettingsPane) {
        currentPane = pane
        let doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = doc
        doc.addSubview(pane.stack)
        pane.stack.setContentHuggingPriority(.required, for: .vertical)
        pane.stack.setContentCompressionResistancePriority(.required, for: .vertical)
        let minHeight = doc.heightAnchor.constraint(greaterThanOrEqualTo: scrollView.contentView.heightAnchor)
        minHeight.priority = NSLayoutConstraint.Priority(250)
        NSLayoutConstraint.activate([
            doc.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),
            pane.stack.topAnchor.constraint(equalTo: doc.topAnchor, constant: 20),
            pane.stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor, constant: 24),
            pane.stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor, constant: -24),
            pane.stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor, constant: -24),
            minHeight,
        ])
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: 0))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func makePane(for tab: SettingsTab) -> SettingsPane {
        let pane = SettingsPane(settings: settings) {
            NotificationCenter.default.post(name: .clipcatSettingsChanged, object: nil)
            WindowPrivacy.applyAll()
        }
        switch tab {
        case .general: buildGeneral(pane)
        case .appearance: buildAppearance(pane)
        case .shortcuts: buildShortcuts(pane)
        case .clipboardNotes: buildClipboardNotes(pane)
        case .snippets: buildSnippets(pane)
        case .transforms: buildTransforms(pane)
        case .preview: buildPreview(pane)
        case .textCapture: buildTextCapture(pane)
        case .captureTranslate: buildCaptureTranslate(pane)
        case .advanced: buildAdvanced(pane)
        case .storage: buildStorage(pane)
        case .ignore: buildIgnore(pane)
        case .about: buildAbout(pane)
        }
        return pane
    }

    // MARK: - General

    private func buildGeneral(_ p: SettingsPane) {
        p.heading(L("General", "通用"))

        p.section(L("Startup & Notifications", "启动与通知"))
        let loginSwitch = ActionSwitch(isOn: settings.bool(.launchAtLogin)) { _ in }
        loginSwitch.handler = { [weak self, weak loginSwitch] value in
            guard let self else { return }
            if let error = LaunchAtLogin.set(value) {
                self.settings.set(.launchAtLogin, false)
                loginSwitch?.state = .off
                let alert = NSAlert()
                alert.messageText = L("Could not update login item", "无法更新开机启动")
                alert.informativeText = error
                alert.runModal()
            } else {
                self.settings.set(.launchAtLogin, value)
                NotificationCenter.default.post(name: .clipcatSettingsChanged, object: nil)
            }
        }
        _ = p.customRow(L("Launch at login", "登录时自动启动"), L("Open SmartPaste automatically when you log in.", "登录 Mac 后自动打开 SmartPaste。"), control: loginSwitch)
        let notifSwitch = ActionSwitch(isOn: settings.bool(.showNotifications)) { [weak self] value in
            self?.settings.set(.showNotifications, value)
            if value { SystemNotifier.requestAuthorizationIfNeeded() }
            NotificationCenter.default.post(name: .clipcatSettingsChanged, object: nil)
        }
        _ = p.customRow(L("System notifications", "系统通知"), L("Show system notifications for captured text and results.", "取字完成等结果通过系统通知提醒。"), control: notifSwitch)
        p.toggle(L("Capture notifications (HUD)", "取字结果提示（HUD）"), L("Show the clickable HUD after capturing text.", "取字后显示可点击预览的顶部提示。"), key: .showOCRNotifications)
        p.toggle(L("Play sounds", "播放提示音"), L("Play a sound after screen text capture.", "屏幕取字成功后播放提示音。"), key: .playSounds)

        p.section(L("Language", "语言"))
        p.choice(L("Interface language", "界面语言"), L("Reopen SmartPaste to apply the new language.", "切换语言后需要重新打开 SmartPaste 生效。"),
                 key: .language,
                 options: [("system", L("Follow system", "跟随系统")), ("zh-Hans", "简体中文"), ("en", "English")])

        p.section(L("Search & Paste", "搜索与粘贴"))
        p.choice(L("Search mode", "搜索模式"), L("How typed queries match clipboard entries.", "输入关键词时使用的匹配方式。"),
                 key: .searchMode,
                 options: [("mixed", L("Mixed (smart)", "混合（智能）")), ("exact", L("Exact", "精确")), ("fuzzy", L("Fuzzy", "模糊")), ("regex", L("Regular expression", "正则表达式"))])
        p.toggle(L("Paste as plain text by default", "默认纯文本粘贴"), L("Paste strips formatting and uses the original text when a rule changed it.", "粘贴时去掉格式；若规则改写过内容则使用原文。"), key: .pasteWithoutFormatting)
        p.toggle(L("Hold mode for popup shortcut", "弹窗快捷键长按模式"), L("Hold the popup hotkey and release to paste the selected item.", "按住弹窗快捷键、松开即粘贴选中项。"), key: .hotkeyHoldMode)
        p.toggle(L("Keep popup open on modifier release", "松开修饰键时保持弹窗打开"), nil, key: .keepOpenOnModifierRelease)

        p.section(L("Statistics", "使用统计"))
        let stats = (try? model.storage.allStats()) ?? [:]
        let lines: [(String, String)] = [
            ("pastes", L("Pastes", "粘贴次数")),
            ("plainPastes", L("Plain-text pastes", "纯文本粘贴")),
            ("stackPastes", L("Stack pastes", "Stack 粘贴")),
            ("transforms", L("Transforms", "变换")),
            ("captures", L("Text captures", "屏幕取字")),
            ("capturesTranslated", L("Capture translations", "截图翻译")),
            ("copyTranslate", L("Copy translations", "复制并翻译")),
            ("favorites", L("Favorites", "收藏")),
        ]
        let statText = lines.map { "\($0.1): \(stats[$0.0] ?? 0)" }.joined(separator: "   ·   ")
        p.note(statText)
    }

    // MARK: - Appearance

    private func buildAppearance(_ p: SettingsPane) {
        p.heading(L("Appearance", "外观"))
        p.section(L("Popup", "弹窗"))
        p.choice(L("Popup position", "弹窗出现位置"), nil, key: .popupPosition,
                 options: [("cursor", L("At mouse cursor", "鼠标光标处")),
                           ("screenCenter", L("Center of screen", "屏幕中心")),
                           ("windowCenter", L("Center of screen (front window)", "屏幕中心（窗口）")),
                           ("lastPosition", L("Last position", "上次位置"))])
        p.choice(L("Default page when opening", "打开弹窗时默认页面"),
                 L("Always start on History, or remember the last tab you used (including folders, Notes and Stack).",
                   "每次打开都回到历史，或记住上次停留的标签页（包括文件夹、笔记和 Stack）。"),
                 key: .popupInitialTab,
                 options: [("history", L("History", "历史")),
                           ("last", L("Last used page", "上次打开的页面"))])
        p.choice(L("Theme", "主题"), nil, key: .theme,
                 options: [("system", L("Follow system", "跟随系统")), ("light", L("Light", "浅色")), ("dark", L("Dark", "深色"))])
        p.toggle(L("Show Quick Bar", "显示悬浮球"), L("Floating pill at the top of the screen that expands on hover (off by default; right-click it to close).", "屏幕顶部可悬停展开的悬浮快捷气泡（默认关闭；右键可关闭）。"), key: .showQuickBar)
        p.toggle(L("Compact windows", "紧凑窗口"), L("Smaller popup and preview windows.", "弹窗与预览使用更小尺寸。"), key: .compactWindows)
        p.toggle(L("Compact corners", "紧凑圆角"), L("Less rounded corners.", "使用更小的窗口圆角。"), key: .compactCorners)
        p.toggle(L("Compact padding", "紧凑边距"), L("Reduce inner spacing.", "减少窗口内边距。"), key: .compactPadding)
        p.slider(L("Text size", "字号"), key: .textSize, range: 100...175, step: 5) { "\(Int($0))%" }
        p.number(L("Image preview height", "图片预览高度"), L("Points (20–160).", "点（20–160）。"), key: .imagePreviewHeight, range: 20...160, suffix: "pt")

        p.section(L("List", "列表"))
        p.number(L("Stack image height", "Stack 图片高度"), nil, key: .stackImageHeight, range: 20...240, suffix: "pt")
        p.toggle(L("Show application icons", "显示应用图标"), nil, key: .showApplicationIcons)
        p.toggle(L("Show type icons", "显示类型图标"), nil, key: .showTypeIcons)
        p.toggle(L("Show special symbols", "显示特殊符号"), L("Reveal spaces and newlines in list titles.", "在列表标题中显示空格/换行等符号。"), key: .showSpecialSymbols)
        p.toggle(L("Bare digit shortcuts (1–9)", "裸数字快捷键（1–9）"), L("Paste the first nine items by pressing 1–9 directly.", "在弹窗中直接按 1–9 粘贴前九项。"), key: .bareDigits)
        p.toggle(L("Mask passwords", "密码掩码"), L("Hide password content in the list.", "列表中用圆点隐藏密码内容。"), key: .maskPasswords)
        p.toggle(L("Hide empty folders", "隐藏空文件夹"), nil, key: .hideEmptyFolders)

        p.section(L("Menu Bar & Notes", "菜单栏与笔记"))
        p.toggle(L("Show menu bar icon", "显示菜单栏图标"), nil, key: .showMenuIcon)
        p.toggle(L("Show recent copy next to icon", "菜单栏显示最近复制"), L("Display a short preview of the latest copy beside the menu bar icon.", "在菜单栏图标旁显示最近复制内容摘要。"), key: .showRecentCopyInMenuBar)
        p.choice(L("Notes order", "笔记排序"), nil, key: .notesOrder,
                 options: [("manual", L("Manual", "手动")), ("recent", L("Recently edited", "最近编辑"))])
        p.toggle(L("Markdown formatting in notes", "笔记 Markdown 样式"), L("Render headings, bold, lists and checklists while editing.", "编辑时实时显示标题、加粗、列表与检查清单样式。"), key: .notesFormatting)
    }

    // MARK: - Shortcuts

    private func buildShortcuts(_ p: SettingsPane) {
        p.heading(L("Shortcuts", "快捷键"))
        p.section(L("Global Hotkeys", "全局快捷键"))
        p.note(L("Click a shortcut button, then press the new key combination. Esc cancels; Delete clears (disables). Changes take effect immediately.",
                 "点击快捷键按钮后按下新的组合键；Esc 取消，Delete 清空（停用）。修改后立即生效。"))
        for (action, key) in HotkeyCenter.actionForKey {
            let oldRaw = settings.string(key)
            let recorder = ShortcutRecorderButton(spec: HotkeySpec.parse(oldRaw))
            recorder.onChange = { [weak self, weak recorder] spec in
                guard let self else { return }
                let newRaw = spec?.storageValue ?? ""
                if !newRaw.isEmpty,
                   let owner = ShortcutConflict.owner(for: "key:\(newRaw)", excludingAction: action) {
                    self.reportShortcutConflict(owner)
                    recorder?.spec = HotkeySpec.parse(self.settings.string(key))
                    return
                }
                self.settings.set(key, newRaw)
                NotificationCenter.default.post(name: .clipcatSettingsChanged, object: nil)
            }
            _ = p.customRow(ShortcutConflict.actionTitle(action), control: recorder)
        }

        p.section(L("Gestures", "手势"))
        let doubleTap = ActionPopUp(options: [("cmd", "⌘ Command"), ("opt", "⌥ Option"), ("ctrl", "⌃ Control"),
                                             ("shift", "⇧ Shift"), ("off", L("Off", "关闭"))],
                                    selected: settings.string(.doubleTapModifier)) { _ in }
        doubleTap.handler = { [weak self, weak doubleTap] value in
            guard let self else { return }
            if value != "off",
               let owner = ShortcutConflict.owner(for: "double:\(value)", includeDoubleTapSetting: false) {
                self.reportShortcutConflict(owner)
                doubleTap?.select(value: self.settings.string(.doubleTapModifier))
                return
            }
            self.settings.set(.doubleTapModifier, value)
            NotificationCenter.default.post(name: .clipcatSettingsChanged, object: nil)
        }
        _ = p.row(L("Double-tap modifier to open popup", "双击修饰键打开弹窗"),
                  subtitle: L("Choose “Off” to disable.", "选择“关闭”可禁用。"), control: doubleTap)

        p.section(L("Preview & Folder Shortcuts", "预览与文件夹快捷键"))
        p.note(L("Folder shortcuts can be assigned by right-clicking a folder tab in the popup. Custom transform shortcuts are configured in Transforms & Rules.", "文件夹快捷键可在弹窗中右键文件夹标签设置；自定义变换快捷键在“变换与规则”中配置。"))
        p.button(L("Reset all hotkeys to defaults", "恢复全部默认快捷键")) { [weak self] in
            guard let self else { return }
            for (_, key) in HotkeyCenter.actionForKey { self.settings.reset(key) }
            self.settings.reset(.doubleTapModifier)
            NotificationCenter.default.post(name: .clipcatSettingsChanged, object: nil)
            self.reloadCurrentPane()
        }
    }

    private func reportShortcutConflict(_ owner: String) {
        ShortcutConflict.presentConflict(owner)
    }

    // MARK: - Clipboard & Notes

    private func buildClipboardNotes(_ p: SettingsPane) {
        p.heading(L("Clipboard & Notes", "剪贴板与笔记"))
        p.section(L("Stack", "Stack"))
        p.toggle(L("Collect images in Stack", "Stack 收集图片"), nil, key: .collectScreenshotsInStack)
        p.toggle(L("Close Stack after pasting the last item", "粘贴最后一项后关闭 Stack"), nil, key: .closeStackOnLastPaste)
        p.toggle(L("Also save Stack copies to history", "Stack 中的复制同时存入历史"), nil, key: .duplicateToHistoryWhileStacking)
        p.section(L("Notes", "笔记"))
        p.choice(L("Notes order", "笔记排序"), nil, key: .notesOrder,
                 options: [("manual", L("Manual", "手动")), ("recent", L("Recently edited", "最近编辑"))])
        p.toggle(L("Markdown formatting in notes", "笔记 Markdown 样式"), L("Turn off for plain-text editing.", "关闭后按纯文本编辑。"), key: .notesFormatting)
        p.toggle(L("Confirm before deleting snippets", "删除片段前确认"), nil, key: .confirmDeleteSnippet)
    }

    // MARK: - Preview

    private func buildPreview(_ p: SettingsPane) {
        p.heading(L("Preview", "预览"))
        p.section(L("Behavior", "行为"))
        p.number(L("Preview delay", "预览延迟"), L("Seconds before hover preview opens (0–5).", "悬停预览打开前等待秒数（0–5）。"), key: .previewDelay, range: 0...5, suffix: "s")
        p.toggle(L("Open preview on hover", "悬停打开预览"), L("Show the preview after hovering a row for the delay above.", "鼠标悬停在列表项上一段时间后打开预览。"), key: .previewHoverOpen)

        p.section(L("Search Match Highlight", "搜索匹配高亮"))
        let colorWell = ActionColorWell(hex: settings.string(.highlightMatchColor)) { [weak self] hex in
            self?.settings.set(.highlightMatchColor, hex)
            NotificationCenter.default.post(name: .clipcatSettingsChanged, object: nil)
        }
        _ = p.customRow(L("Highlight color", "高亮颜色"), nil, control: colorWell)
        p.toggle(L("Bold matches", "匹配加粗"), nil, key: .highlightMatchBold)
        p.toggle(L("Italic matches", "匹配斜体"), nil, key: .highlightMatchItalic)
        p.toggle(L("Underline matches", "匹配下划线"), nil, key: .highlightMatchUnderline)

        p.section(L("Find & Replace", "查找与替换"))
        p.note(L("Preview find bar opens with ⌥⌘F. The last replacement text is remembered automatically.", "预览中按 ⌥⌘F 打开查找替换，最近一次替换内容会自动记住。"))
    }

    // MARK: - Text Capture

    private func buildTextCapture(_ p: SettingsPane) {
        p.heading(L("Text Capture", "屏幕取字"))
        p.note(L("Press ⇧⌘2 to drag-select a screen region (Space snaps to the window under the mouse, Esc cancels). Recognized text is copied and saved to history.", "按 ⇧⌘2 拖拽选择屏幕区域（空格吸附鼠标下的窗口，Esc 取消）；识别结果写入剪贴板并保存到历史。"))
        p.toggle(L("Fix line breaks automatically", "自动修复断行/连字"), L("Apply the Fix Text transform to recognized text.", "对识别结果应用“修复断行/连字”变换。"), key: .ocrFixText)
        p.toggle(L("Show capture HUD notification", "显示取字结果提示"), L("Clickable HUD; click to open the preview.", "可点击的顶部提示，点击打开预览。"), key: .showOCRNotifications)
        p.toggle(L("Play sound after capture", "取字后播放提示音"), nil, key: .playSounds)

        p.section(L("OCR Languages", "OCR 识别语言"))
        let editor = TokenListEditor(title: L("Recognition languages (BCP-47)", "识别语言（BCP-47 代码）"),
                                     values: settings.stringArray(.ocrLanguages),
                                     placeholder: "zh-Hans, en-US, ja-JP") { [weak self] values in
            self?.settings.set(.ocrLanguages, values)
            NotificationCenter.default.post(name: .clipcatSettingsChanged, object: nil)
        }
        p.fullWidthControl(editor)
        p.note(L("Examples: zh-Hans (Simplified Chinese), zh-Hant (Traditional Chinese), en-US, ja-JP, ko-KR.", "示例：zh-Hans（简体中文）、zh-Hant（繁体中文）、en-US、ja-JP、ko-KR。"))
        p.note(L("Screen Recording permission is required for capture. Toggle SmartPaste under System Settings → Privacy & Security → Screen Recording.", "屏幕取字需要“屏幕录制”权限：系统设置 → 隐私与安全性 → 录屏与系统录音 中开启 SmartPaste。"))
    }

    // MARK: - Capture & Translate

    private func buildCaptureTranslate(_ p: SettingsPane) {
        p.heading(L("Capture & Translate", "截图与翻译"))
        p.note(L("SmartPaste uses Apple's on-device Translation framework (macOS 15 or later). Language packs are managed in System Settings → General → Language & Region → Translation.", "SmartPaste 使用 Apple 设备端翻译框架（macOS 15 及以上）；语言包在 系统设置 → 通用 → 语言与地区 → 翻译 中管理。"))
        let presets = TranslationLanguage.presets.map { ($0.code, $0.name) }
        p.choice(L("Source language", "源语言"), nil, key: .translateSource,
                 options: [("auto", L("Auto detect", "自动检测"))] + presets)
        p.choice(L("Target language", "目标语言"), nil, key: .translateTarget, options: presets)

        p.section(L("Shortcuts", "快捷键"))
        let key = SettingKey.hotkeyCopyTranslate
        let oldRaw = settings.string(key)
        let recorder = ShortcutRecorderButton(spec: HotkeySpec.parse(oldRaw))
        recorder.onChange = { [weak self, weak recorder] spec in
            guard let self else { return }
            let newRaw = spec?.storageValue ?? ""
            if !newRaw.isEmpty,
               let owner = ShortcutConflict.owner(for: "key:\(newRaw)", excludingAction: .copyTranslate) {
                self.reportShortcutConflict(owner)
                recorder?.spec = HotkeySpec.parse(self.settings.string(key))
                return
            }
            self.settings.set(key, newRaw)
            NotificationCenter.default.post(name: .clipcatSettingsChanged, object: nil)
        }
        _ = p.customRow(L("Copy and translate", "复制并翻译"), L("Translates the selected text of the frontmost app.", "翻译当前应用选中的文本。"), control: recorder)
        p.note(L("⇧⌘1 captures a screen region, recognizes and translates it in one step. Translation results are saved with the original text.", "⇧⌘1 一步完成截图、识别与翻译；结果会连同原文一起保存。"))

        p.section(L("Language Packs", "语言包"))
        let statusLabel = NSTextField(labelWithString: "")
        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
        updateLanguagePackStatus(statusLabel)
        p.fullWidthControl(statusLabel)
        p.button(L("Open Language & Region settings", "打开“语言与地区”设置")) {
            if let url = URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    private func updateLanguagePackStatus(_ label: NSTextField) {
        let source = settings.string(.translateSource)
        let target = settings.string(.translateTarget)
        if #available(macOS 15.0, *) {
            if source == "auto" {
                label.stringValue = L("Auto-detect uses NaturalLanguage to identify the source, then needs that language's pack.", "自动检测先用 NaturalLanguage 识别源语言，再使用对应语言包。")
                return
            }
            label.stringValue = L("Checking language pack…", "正在检查语言包…")
            Translator.shared.availability(source: source, target: target) { status in
                switch status {
                case .installed:
                    label.stringValue = L("Language pack is installed and ready.", "语言包已安装，可离线翻译。")
                    label.textColor = .systemGreen
                case .supported:
                    label.stringValue = L("Language pack not downloaded yet. Download it in System Settings → General → Language & Region → Translation.", "语言包尚未下载，请在 系统设置 → 通用 → 语言与地区 → 翻译 中下载。")
                    label.textColor = .systemOrange
                case .unsupported:
                    label.stringValue = L("This language pair is not supported.", "不支持该语言组合。")
                    label.textColor = .systemRed
                case .checkFailed:
                    label.stringValue = L("Could not check the language pack. Try again later.", "无法检查语言包状态，请稍后重试。")
                    label.textColor = .systemOrange
                }
            }
        } else {
            label.stringValue = L("Translation requires macOS 15 or later.", "翻译需要 macOS 15 或更高版本。")
        }
    }

    // MARK: - Advanced

    private func buildAdvanced(_ p: SettingsPane) {
        p.heading(L("Advanced & Privacy", "高级与隐私"))
        p.section(L("Privacy", "隐私"))
        p.toggle(L("Hide SmartPaste from screen capture", "在录屏/截图中隐藏 SmartPaste"), L("SmartPaste windows will not appear in screenshots or screen recordings.", "SmartPaste 的窗口不会出现在截图和录屏中。"), key: .hideFromScreenCapture)
        p.toggle(L("Ignore concealed clipboard content", "忽略标记为隐藏的剪贴板内容"), L("Skip pasteboard items marked concealed (e.g. password managers).", "跳过被密码管理器等标记为 concealed 的内容。"), key: .ignoreConcealed)

        p.section(L("Ignored Applications", "忽略的应用"))
        p.toggle(L("Only keep copies from listed apps (whitelist)", "仅保留列表中的应用（白名单）"), nil, key: .ignoreAllExceptListed)
        let ignored = TokenListEditor(title: L("Ignored app bundle IDs", "忽略的 App Bundle ID"),
                                      values: settings.stringArray(.ignoredApps),
                                      placeholder: "com.example.app",
                                      canPickRunningApp: true) { [weak self] values in
            self?.settings.set(.ignoredApps, values)
            NotificationCenter.default.post(name: .clipcatSettingsChanged, object: nil)
        }
        p.fullWidthControl(ignored)
        let sensitive = TokenListEditor(title: L("Sensitive apps (mask content)", "敏感应用（内容掩码）"),
                                        values: settings.stringArray(.sensitiveApps),
                                        placeholder: "com.example.bank",
                                        canPickRunningApp: true) { [weak self] values in
            self?.settings.set(.sensitiveApps, values)
            NotificationCenter.default.post(name: .clipcatSettingsChanged, object: nil)
        }
        p.fullWidthControl(sensitive)

        p.section(L("Ignored Pasteboard Content", "忽略的剪贴板内容"))
        let types = TokenListEditor(title: L("Ignored pasteboard types", "忽略的 Pasteboard 类型"),
                                    values: settings.stringArray(.ignoredPasteboardTypes),
                                    placeholder: "org.nspasteboard.TransientType") { [weak self] values in
            self?.settings.set(.ignoredPasteboardTypes, values)
            NotificationCenter.default.post(name: .clipcatSettingsChanged, object: nil)
        }
        p.fullWidthControl(types)
        let regexps = TokenListEditor(title: L("Ignored regular expressions", "忽略的正则表达式"),
                                      values: settings.stringArray(.ignoredRegexps),
                                      placeholder: "^\\s*$",
                                      validate: { pattern in
            (try? NSRegularExpression(pattern: pattern)) == nil ? L("Invalid regular expression", "正则表达式无效") : nil
        }) { [weak self] values in
            self?.settings.set(.ignoredRegexps, values)
            NotificationCenter.default.post(name: .clipcatSettingsChanged, object: nil)
        }
        p.fullWidthControl(regexps)
    }

    // MARK: - Storage

    private func buildStorage(_ p: SettingsPane) {
        p.heading(L("Storage", "存储"))
        p.section(L("What to Save", "保存内容"))
        p.toggle(L("Save text", "保存文本"), nil, key: .saveText)
        p.toggle(L("Save images", "保存图片"), nil, key: .saveImages)
        p.toggle(L("Save files", "保存文件"), nil, key: .saveFiles)
        p.toggle(L("Merge duplicate copies", "合并重复复制"), L("Move an existing item to the top instead of adding a duplicate.", "重复复制时把已有条目移到最前面，而不是新增一条。"), key: .storageDedupe)

        p.section(L("Limits", "保留限制"))
        p.number(L("Quick access size", "快速访问条数"), nil, key: .quickAccessSize, range: 10...5000, suffix: L("items", "条"))
        p.number(L("Total limit", "总条数上限"), L("0 = unlimited. Default: 200.", "0 表示不限制；默认 200 条。"), key: .totalLimit, range: 0...100000, suffix: L("items", "条"))
        p.number(L("Maximum age", "最长保留天数"), L("0 = keep forever.", "0 表示永久保留。"), key: .maxAgeDays, range: 0...3650, suffix: L("days", "天"))
        p.number(L("Disk limit", "磁盘上限"), L("0 = unlimited. Oldest unpinned images are evicted first.", "0 表示不限制；超出时优先清理最旧的未置顶图片。"), key: .maxStorageMB, range: 0...100000, suffix: "MB")

        p.section(L("History Cleanup", "清理历史"))
        p.toggle(L("Clear history on quit", "退出时清空历史"), nil, key: .clearHistoryOnQuit)
        p.toggle(L("Also clear the system clipboard", "同时清空系统剪贴板"), nil, key: .clearSystemClipboardOnClear)
        p.toggle(L("Confirm before clearing history", "清空历史前确认"), nil, key: .confirmClearHistory)

        let usageLabel = NSTextField(labelWithString: "")
        usageLabel.font = .systemFont(ofSize: 12)
        usageLabel.textColor = .secondaryLabelColor
        func refreshUsage() {
            let bytes = (try? model.storage.diskUsageBytes()) ?? 0
            let count = (try? model.storage.itemCount()) ?? 0
            let sizeText = bytes < 1024 * 1024 ? "\(max(1, bytes / 1024)) KB" : String(format: "%.1f MB", Double(bytes) / (1024 * 1024))
            usageLabel.stringValue = L("History: \(count) items · Using \(sizeText) (database + images)", "历史：\(count) 条 · 占用 \(sizeText)（数据库 + 图片）")
        }
        refreshUsage()
        p.fullWidthControl(usageLabel)
        p.button(L("Clear history…", "清空历史…")) { [weak self] in
            guard let self else { return }
            if self.settings.bool(.confirmClearHistory) {
                let alert = NSAlert()
                alert.messageText = L("Clear all clipboard history?", "清空全部剪贴板历史？")
                alert.informativeText = L("This cannot be undone. Pinned items and saved snippets/notes are handled separately.", "此操作无法撤销；置顶项、片段与笔记不受影响。")
                alert.addButton(withTitle: L("Clear", "清空"))
                alert.addButton(withTitle: L("Cancel", "取消"))
                guard alert.runModal() == .alertFirstButtonReturn else { return }
            }
            try? self.model.storage.clearHistory(includingPinned: true)
            if self.settings.bool(.clearSystemClipboardOnClear) {
                NSPasteboard.general.clearContents()
            }
            self.model.notifyDataChanged()
            refreshUsage()
        }
        p.button(L("Show data folder in Finder", "在访达中显示数据文件夹")) {
            NSWorkspace.shared.activateFileViewerSelecting([self.model.storage.directory])
        }
    }

    // MARK: - Ignore

    private func buildIgnore(_ p: SettingsPane) {
        p.heading(L("Ignore", "忽略"))
        p.note(L("When ignoring is active, new copies are not recorded. You can also ⌥-click the menu bar icon to toggle ignoring, or ⌥⇧-click to ignore just the next copy.", "开启忽略后，新的复制不会被记录。也可以按住 ⌥ 点击菜单栏图标切换忽略，或按住 ⌥⇧ 点击忽略下一次复制。"))
        let sw = ActionSwitch(isOn: settings.bool(.ignoreEvents)) { [weak self] value in
            self?.settings.set(.ignoreEvents, value)
            NotificationCenter.default.post(name: .clipcatSettingsChanged, object: nil)
        }
        _ = p.customRow(L("Ignore new copies", "忽略新的复制"), nil, control: sw)
        p.button(L("Ignore the next copy once", "仅忽略下一次复制")) {
            NotificationCenter.default.post(name: .clipcatIgnoreNextCopy, object: nil)
            Toast.show(L("The next copy will be ignored", "已忽略下一次复制"))
        }
    }

    // MARK: - About

    private func buildAbout(_ p: SettingsPane) {
        p.heading("SmartPaste")
        let version = NSTextField(labelWithString: L("Version \(ClipCatInfo.version)", "版本 \(ClipCatInfo.version)"))
        p.fullWidthControl(version)
        p.note(L("A fast, lightweight, private clipboard manager for macOS.\nMIT License · No telemetry · No account · All data stays on your Mac.", "极速、轻量、私密的 macOS 剪贴板管理器。\nMIT 协议 · 无遥测 · 无账号 · 所有数据都留在本机。"))
        p.section(L("Data", "数据"))
        p.note(model.storage.directory.path)
        p.button(L("Show data folder in Finder", "在访达中显示数据文件夹")) {
            NSWorkspace.shared.activateFileViewerSelecting([self.model.storage.directory])
        }
        p.section(L("Help & Info", "帮助与信息"))
        p.button(L("Open Guide", "打开使用指南")) { [weak self] in self?.onOpenGuide?() }
        p.button(L("Challenges", "挑战")) { [weak self] in self?.onOpenChallenges?() }
        p.button(L("What's New", "更新内容")) { [weak self] in self?.onOpenWhatsNew?() }
        p.button(L("Show Onboarding Again", "重新显示欢迎引导")) { [weak self] in
            self?.settings.set(.didCompleteOnboarding, false)
            self?.onShowOnboarding?()
        }
        p.section(L("Updates", "更新"))
        p.button(L("Check for Updates…", "检查更新…")) { [weak self] in self?.onCheckUpdates?() }
    }
}

extension SettingsWindowController: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        // Stop any active shortcut recorder when the window closes.
        ShortcutRecorderButton.stopAll(in: window?.contentView)
        window?.makeFirstResponder(nil)
    }
}
