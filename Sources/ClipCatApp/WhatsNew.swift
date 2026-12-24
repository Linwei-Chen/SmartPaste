// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore

final class WhatsNewWindowController: InfoWindowController {
    init() {
        super.init(title: L("What's New", "更新内容"))
        reload()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func reload() {
        let text = L(
"""
# What's New in SmartPaste \(ClipCatInfo.version)

## Clipboard history
- Searchable history with exact, fuzzy, regex and mixed search modes, syntax-free highlighting and per-type filters.
- Rich preview with metadata, find & replace and 36 built-in one-click transforms.
- Favorites, snippet folders with custom shortcuts, and Markdown notes with checklists and live styling.
- Stack mode for collecting and pasting multiple items in sequence, with saved stacks and after-paste actions.

## Screen text capture & translation
- On-device OCR text capture (⇧⌘2) with window snapping and clickable notifications.
- Capture & Translate (⇧⌘1) and Copy & Translate using Apple's on-device Translation framework.
- Side-by-side translation in Notes (⌘L) and a Translate button in the preview panel.

## Customization
- Full Settings hub with 13 sections: shortcuts, appearance, snippets, custom transforms and rules, privacy, storage and more.
- Quick Bar (off by default): a draggable pill at the top of the screen that expands on hover with your most-used actions; enable it in Settings → Appearance.
- Nine small Challenges help you discover features; all progress stays on your Mac.

## Privacy & open source
- 100% local, no accounts, no telemetry, no network access.
- MIT licensed, reproducible builds and an original, fully auditable implementation.
""",
"""
# SmartPaste \(ClipCatInfo.version) 更新内容

## 剪贴板历史
- 可搜索的历史记录，支持精确、模糊、正则和混合搜索，匹配高亮与按类型筛选。
- 预览面板提供元数据、查找替换和 36 个内置一键变换。
- 收藏、带自定义快捷键的片段文件夹，以及支持检查清单和实时 Markdown 样式的笔记。
- Stack 模式可连续收集和粘贴多条内容，支持保存 Stack 与后续动作。

## 屏幕取字与翻译
- 本机 OCR 屏幕取字（⇧⌘2），支持空格吸附窗口和可点击通知。
- 截图翻译（⇧⌘1）与复制并翻译，使用 Apple 的本地翻译框架。
- 笔记并排翻译（⌘L）与预览面板的翻译按钮。

## 个性化
- 完整的设置中心，共 13 个分栏：快捷键、外观、片段、自定义变换与规则、隐私、存储等。
- Quick Bar（默认关闭）：屏幕顶部可拖动的悬浮气泡，悬停展开常用操作；可在 设置 → 外观 中开启。
- 9 个小挑战帮助您发现功能，所有进度只保存在本机。

## 隐私与开源
- 100% 本地运行，无账号、无遥测、不访问网络。
- MIT 开源协议，可复现构建，原创且完全可审计的实现。
""")
        setMarkdownish(text, title: L("What's New", "更新内容"))
    }
}
