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

## No more surprise popups
- The optional double-tap modifier gesture is now off by default, and mouse clicks or scrolling no longer leave a modifier gesture pending. Your clipboard popup will only open when you ask for it (⌥⌘V, the menu bar icon, or the Quick Bar).
- Still want double-tap? Enable it in Settings → Shortcuts → Gestures.

## Smarter shortcuts
- Every global action can be rebound in Settings → Shortcuts: click a shortcut button and press the new combination (Esc cancels, Delete clears). Changes take effect immediately and replace the old binding everywhere.
- New bindable actions: Open Favorites, Open Notes, Toggle Quick Bar, and Pause / Resume clipboard capture.

## Opens on the page you expect
- The popup now opens History by default every time.
- Prefer to continue where you left off? In Settings → Appearance → “Default page when opening”, choose “Last used page” to remember the last tab (folders, Notes and Stack included) — even across app restarts.

## Everything else you love
- Searchable clipboard history with 24 content types, exact/fuzzy/regex/mixed search and type filters.
- Rich preview, 36 built-in transforms, custom transforms and automatic rules.
- Favorites, snippet folders, Markdown notes and Stack sequential paste.
- On-device OCR screen text capture (⇧⌘2) and translation (⇧⌘1, Copy & Translate, Notes ⌘L).
- Optional Quick Bar (off by default), 13-section Settings hub, onboarding, guide and challenges.
- 100% local storage, no accounts, no telemetry, no network; windows hidden from screen capture by default.
- MIT licensed, pure Swift + AppKit, zero third-party dependencies, ~2.7 MB app.
""",
"""
# SmartPaste \(ClipCatInfo.version) 更新内容

## 不再意外弹出
- 可选的“双击修饰键打开弹窗”手势现在默认关闭；鼠标点击、右键和滚动也会清除修饰键手势状态。剪贴板弹窗只会在你主动呼出时出现（⌥⌘V、菜单栏图标或悬浮球）。
- 想继续使用双击手势？可在 设置 → 快捷键 → 手势 中开启。

## 快捷键更自由
- 所有全局动作都可以在 设置 → 快捷键 中重新绑定：点击快捷键按钮后按下新的组合键（Esc 取消，Delete 清空）。修改立即生效，并替换旧快捷键，不再残留。
- 新增可绑定动作：打开收藏页、打开笔记页、显示/隐藏悬浮球、暂停/恢复剪贴板记录。

## 打开页面更懂你
- 弹窗现在默认每次都从历史页打开。
- 如果希望接着上次的页面继续，可在 设置 → 外观 → 打开弹窗时默认页面 选择「上次打开的页面」，自动记住上次停留的标签页（包括文件夹、笔记和 Stack），重启应用后也保留。

## 一如既往的核心体验
- 支持 24 种内容类型、精确/模糊/正则/混合搜索与类型筛选的剪贴板历史。
- 预览面板、36 个内置变换、自定义变换与自动规则。
- 收藏、片段文件夹、Markdown 笔记与 Stack 顺序粘贴。
- 本机 OCR 屏幕取字（⇧⌘2）与翻译（⇧⌘1、复制并翻译、笔记 ⌘L）。
- 可选悬浮球 Quick Bar（默认关闭）、13 分栏设置中心、引导、指南与挑战。
- 100% 本地存储，无账号、无遥测、不联网；窗口默认对录屏与截图隐藏。
- MIT 开源，纯 Swift + AppKit，零第三方依赖，应用仅约 2.7 MB。
""")
        setMarkdownish(text, title: L("What's New", "更新内容"))
    }
}
