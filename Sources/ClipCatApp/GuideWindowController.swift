// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore

/// Read-only scrollable text window used by the Guide, Challenges and What's New screens.
class InfoWindowController: NSWindowController {
    private var textView: NSTextView!

    init(title fallbackTitle: String, width: CGFloat = 700, height: CGFloat = 580) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = fallbackTitle
        window.minSize = NSSize(width: 460, height: 320)
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        buildUI()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func buildUI() {
        guard let window else { return }
        let root = NSView()
        window.contentView = root

        let effect = NSVisualEffectView()
        effect.material = .windowBackground
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(effect)
        NSLayoutConstraint.activate([
            effect.topAnchor.constraint(equalTo: root.topAnchor),
            effect.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            effect.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            effect.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        effect.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: effect.topAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 8),
            scroll.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -8),
            scroll.bottomAnchor.constraint(equalTo: effect.bottomAnchor, constant: -8),
        ])

        textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 20, height: 20)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        scroll.documentView = textView
    }

    func setMarkdownish(_ text: String, title: String) {
        window?.title = title
        let out = NSMutableAttributedString()
        let lines = text.components(separatedBy: "\n")
        for (index, line) in lines.enumerated() {
            let para = NSMutableParagraphStyle()
            para.paragraphSpacing = line.isEmpty ? 4 : 3
            para.lineSpacing = 3
            var attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13),
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: para,
            ]
            var content = line
            if line.hasPrefix("## ") {
                content = String(line.dropFirst(3))
                attrs[.font] = NSFont.systemFont(ofSize: 16, weight: .bold)
            } else if line.hasPrefix("# ") {
                content = String(line.dropFirst(2))
                attrs[.font] = NSFont.systemFont(ofSize: 22, weight: .bold)
            } else if line.hasPrefix("### ") {
                content = String(line.dropFirst(4))
                attrs[.font] = NSFont.systemFont(ofSize: 13, weight: .semibold)
            } else if line.hasPrefix("- ") || line.hasPrefix("• ") {
                content = "• " + line.dropFirst(2)
            } else if line.hasPrefix("  ") {
                attrs[.foregroundColor] = NSColor.secondaryLabelColor
                attrs[.font] = NSFont.systemFont(ofSize: 12)
            }
            out.append(NSAttributedString(string: content + (index < lines.count - 1 ? "\n" : ""), attributes: attrs))
        }
        textView.textStorage?.setAttributedString(out)
        textView.scrollToBeginningOfDocument(nil)
    }

    func open() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        WindowPrivacy.apply(to: window)
    }
}

final class GuideWindowController: InfoWindowController {
    init() {
        super.init(title: L("SmartPaste Guide", "SmartPaste 使用指南"))
        reload()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func reload() {
        let text = L(
"""
# SmartPaste Guide

## Opening the popup
- Press ⌥⌘V to open clipboard history. Hold the shortcut (with "Hold mode" enabled) or enable the optional double-tap modifier gesture in Settings → Shortcuts.
- Type to search. Use ↑/↓ to move, Enter to paste, ⇧Enter to paste as plain text, Shift or right-click to preview, Esc to close.
- Press 1–9 to paste one of the first nine items directly.
- Press Tab / ⇧Tab to jump down / up eight rows, ⌘← / ⌘→ to switch tabs, Shift← / Shift→ to cycle content filters.
- By default the popup always opens History; in Settings → Appearance you can choose to remember the last used page (including folders, Notes and Stack) across restarts. Every global hotkey can be customized in Settings → Shortcuts.

## Favorites & Snippets
- Press ⌥⌘C to save the selected item to Favorites. Snippets live in folders; right-click tabs to rename, delete or assign shortcuts.
- Folder shortcuts open that folder directly from anywhere.

## Preview & Transforms
- The preview panel shows metadata, syntax highlighting, find & replace and one-click transforms (chips).
- Add your own transforms and automatic rules in Settings → Transforms & Rules. Rules run on copy and keep the original text for plain pasting.

## Stack
- ⌥⌘S toggles Stack mode, ⌃⌘S adds selected text to the Stack, ⌃⌘V pastes the next item.
- While Stack is open, copies are collected automatically. Save stacks to reuse later; choose an "After" action to advance between fields.

## Notes
- ⌥⌘X creates a new note from the current selection. Notes support Markdown styling, checklists, find & replace, export and translation (⌘L).

## Screen text capture & translation
- ⇧⌘2 captures text from a selected screen region using on-device OCR (Space snaps to a window, Esc cancels).
- ⇧⌘1 captures a region, recognizes the text and translates it. Customize the source and target languages in Settings → Capture & Translate.
- Copy & Translate can be assigned a shortcut in Settings → Shortcuts.

## Quick Bar
- Optional floating pill at the top of the screen (off by default; enable it in Settings → Appearance).
- Hover it to expand quick actions: History, Favorites, Notes, New Note, Capture and Capture & Translate.
- Drag it to move it. Right-click it to hide for 1 hour, close it, or open Settings.

## Privacy
- Everything stays on your Mac. SmartPaste has no telemetry and only uses Apple's on-device frameworks.
""",
"""
# SmartPaste 使用指南

## 打开弹窗
- 按 ⌥⌘V 打开剪贴板历史。开启“长按模式”后按住快捷键松开即可粘贴；也可以在 设置 → 快捷键 → 手势 中开启可选的双击修饰键手势。
- 直接输入即可搜索；↑/↓ 移动，Enter 粘贴，⇧Enter 纯文本粘贴，Shift 或右键预览，Esc 关闭。
- 按 1–9 可直接粘贴前九项。
- Tab / ⇧Tab 向下 / 向上跳 8 行，⌘← / ⌘→ 切换标签，Shift← / Shift→ 切换内容筛选。
- 默认每次打开都会回到历史页；可在 设置 → 外观 中改为记住上次打开的页面（包括文件夹、笔记和 Stack，重启后仍保留）。所有全局快捷键都可以在 设置 → 快捷键 中自定义。

## 收藏与片段
- 按 ⌥⌘C 把选中条目加入收藏。片段保存在文件夹中；右键标签可重命名、删除或设置快捷键。
- 设置文件夹快捷键后，可在任意位置直接打开该文件夹。

## 预览与变换
- 预览面板提供元数据、语法高亮、查找替换和一键变换按钮。
- 在 设置 → 变换与规则 中可以新建自定义变换和自动规则。规则会在复制时自动运行，并保留原文供纯文本粘贴使用。

## Stack
- ⌥⌘S 打开/关闭 Stack 模式，⌃⌘S 把选中文本加入 Stack，⌃⌘V 粘贴下一条。
- Stack 打开时，新复制的内容会自动收集。可以把 Stack 保存下来重复使用，也可以设置“后续动作”在字段间连续粘贴。

## 笔记
- ⌥⌘X 用当前选中的内容新建笔记。笔记支持 Markdown 样式、检查清单、查找替换、导出文件以及并排翻译（⌘L）。

## 屏幕取字与翻译
- ⇧⌘2 框选屏幕区域并用本机 OCR 识别文字（空格吸附窗口，Esc 取消）。
- ⇧⌘1 框选区域、识别文字并翻译。源语言和目标语言可在 设置 → 截图与翻译 中修改。
- “复制并翻译”可以在 设置 → 快捷键 中分配全局快捷键。

## Quick Bar
- 可选的屏幕顶部悬浮气泡（默认关闭，可在 设置 → 外观 中开启）。
- 将鼠标悬停在悬浮气泡上可展开快捷操作：历史、收藏、笔记、新建笔记、屏幕取字、截图翻译。
- 拖动气泡可以移动位置；右键可隐藏 1 小时、关闭悬浮球或打开设置。

## 隐私
- 所有数据都保存在本机，没有遥测，仅使用 Apple 的本地框架。
""")
        setMarkdownish(text, title: L("SmartPaste Guide", "SmartPaste 使用指南"))
    }
}
