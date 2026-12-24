// SPDX-License-Identifier: MIT
import Foundation
import ClipCatCore

extension Notification.Name {
    /// History/snippets/notes/stacks changed — UI should refresh.
    static let clipcatDataChanged = Notification.Name("ClipCat.dataChanged")
    /// Settings changed — views should re-read.
    static let clipcatSettingsChanged = Notification.Name("ClipCat.settingsChanged")
    /// A clipboard item was just copied (object: ClipItem).
    static let clipcatDidCopyItem = Notification.Name("ClipCat.didCopyItem")
    /// Clipboard monitoring should be paused/resumed (stack paste, selection transforms).
    static let clipcatStackChanged = Notification.Name("ClipCat.stackChanged")
}

/// E2E-only switches driven by environment variables (never active in normal use).
enum TestMode {
    /// Keep popup/preview open when focus moves away, so automated checks are not disrupted by other apps.
    static let noAutoHide = ProcessInfo.processInfo.environment["CLIPCAT_TEST_MODE"] == "1"
}

/// Shared helpers for localized labels used in many places.
enum Strings {
    static func kindName(_ kind: ContentKind) -> String {
        switch kind {
        case .plainText: return L("Plain text", "纯文本")
        case .richText: return L("Rich text", "富文本")
        case .markdown: return L("Markdown", "Markdown")
        case .code: return L("Code", "代码")
        case .command: return L("Command", "命令")
        case .json: return L("JSON", "JSON")
        case .html: return L("HTML", "HTML")
        case .css: return L("CSS", "CSS")
        case .number: return L("Number", "数字")
        case .card: return L("Card", "卡号")
        case .phone: return L("Phone", "电话")
        case .password: return L("Password", "密码")
        case .image: return L("Image", "图片")
        case .document: return L("Document", "文档")
        case .spreadsheet: return L("Spreadsheet", "表格")
        case .link: return L("Link", "链接")
        case .email: return L("Email", "邮箱")
        case .color: return L("Color", "颜色")
        case .video: return L("Video", "视频")
        case .music: return L("Music", "音乐")
        case .file: return L("File", "文件")
        case .folder: return L("Folder", "文件夹")
        case .figma: return L("Figma", "Figma")
        case .encoded: return L("Encoded", "编码文本")
        }
    }

    static func filterName(_ group: FilterGroup) -> String {
        switch group {
        case .all: return L("All", "全部")
        case .text: return L("Text", "文本")
        case .images: return L("Images", "图片")
        case .links: return L("Links", "链接")
        case .email: return L("Email", "邮箱")
        case .colors: return L("Colors", "颜色")
        case .code: return L("Code", "代码")
        case .files: return L("Files", "文件")
        case .numbers: return L("Numbers", "数字")
        case .passwords: return L("Passwords", "密码")
        }
    }

    static func afterActionName(_ action: AfterAction) -> String {
        switch action {
        case .none: return L("None", "无")
        case .down: return "↓"
        case .right: return "→"
        case .tab: return "Tab"
        case .enter: return "Enter"
        case .shiftEnter: return "Shift+Enter"
        case .esc: return "Esc"
        case .space: return "Space"
        case .comma: return L(", (comma)", ", (逗号)")
        case .semicolon: return L("; (semicolon)", "; (分号)")
        case .custom(let text): return text
        }
    }
}
