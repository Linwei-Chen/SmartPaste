// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore

/// Shared shortcut ownership check used by global hotkeys, folders, transforms and the double-tap setting.
enum ShortcutConflict {
    static func owner(for shortcut: String,
                      excludingAction: HotkeyAction? = nil,
                      excludingFolderID: Int64? = nil,
                      excludingTransformID: String? = nil,
                      includeDoubleTapSetting: Bool = true) -> String? {
        let app = AppModel.shared
        if shortcut.hasPrefix("key:") {
            let raw = String(shortcut.dropFirst(4))
            if !raw.isEmpty {
                for (action, key) in HotkeyCenter.actionForKey where action != excludingAction {
                    if app.settings.string(key) == raw {
                        return actionTitle(action)
                    }
                }
                if let folders = try? app.storage.folders(),
                   let folder = folders.first(where: { $0.id != excludingFolderID && $0.shortcut == raw }) {
                    return folder.kind == "favorites" ? L("Favorites", "收藏") : folder.name
                }
            }
        } else if shortcut.hasPrefix("double:") {
            let modifier = String(shortcut.dropFirst(7))
            if includeDoubleTapSetting, app.settings.string(.doubleTapModifier) == modifier {
                return L("Open SmartPaste", "打开 SmartPaste")
            }
        }
        if let other = app.customTransforms.first(where: { $0.id != excludingTransformID && $0.shortcut == shortcut }) {
            return other.name
        }
        return nil
    }

    static func presentConflict(_ owner: String) {
        let alert = NSAlert()
        alert.messageText = L("Shortcut already in use", "快捷键已被占用")
        alert.informativeText = L("This shortcut is already assigned to “\(owner)”. Choose another one.",
                                  "该快捷键已分配给“\(owner)”，请换一个。")
        alert.runModal()
    }

    static func actionTitle(_ action: HotkeyAction) -> String {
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
}
