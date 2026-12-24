// SPDX-License-Identifier: MIT
import Foundation

/// All clipboard content kinds ClipCat recognises.
public enum ContentKind: String, Codable, CaseIterable, Sendable {
    case plainText
    case richText
    case markdown
    case code
    case command
    case json
    case html
    case css
    case number
    case card
    case phone
    case password
    case image
    case document
    case spreadsheet
    case link
    case email
    case color
    case video
    case music
    case file
    case folder
    case figma
    case encoded

    /// True when transforms can operate on a text representation of the item.
    public var isTextual: Bool {
        switch self {
        case .image, .video, .music, .file, .folder:
            return false
        default:
            return true
        }
    }

    /// The filter tab this kind belongs to in the popup.
    public var filterGroup: FilterGroup {
        switch self {
        case .image: return .images
        case .link, .figma: return .links
        case .email: return .email
        case .color: return .colors
        case .code, .command, .json, .html, .css: return .code
        case .file, .document, .spreadsheet, .video, .music, .folder: return .files
        case .number, .card: return .numbers
        case .password: return .passwords
        default: return .text
        }
    }

    /// SF Symbol used to draw the type icon.
    public var symbolName: String {
        switch self {
        case .plainText: return "doc.plaintext"
        case .richText: return "doc.richtext"
        case .markdown: return "text.alignleft"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .command: return "terminal"
        case .json: return "curlybraces"
        case .html: return "chevron.left.slash.chevron.right"
        case .css: return "paintbrush"
        case .number: return "number"
        case .card: return "creditcard"
        case .phone: return "phone"
        case .password: return "lock"
        case .image: return "photo"
        case .document: return "doc"
        case .spreadsheet: return "tablecells"
        case .link: return "link"
        case .email: return "envelope"
        case .color: return "paintpalette"
        case .video: return "film"
        case .music: return "music.note"
        case .file: return "doc.on.doc"
        case .folder: return "folder"
        case .figma: return "square.on.square"
        case .encoded: return "textformat.abc"
        }
    }
}

/// Popup quick filters.
public enum FilterGroup: String, Codable, CaseIterable, Sendable {
    case all, text, images, links, email, colors, code, files, numbers, passwords

    public func matches(kind: ContentKind) -> Bool {
        switch self {
        case .all: return true
        case .text: return kind.filterGroup == .text
        default: return kind.filterGroup == self
        }
    }
}

/// A clipboard history entry.
public struct ClipItem: Equatable, Identifiable, Sendable, Codable {
    public var id: Int64
    public var kind: ContentKind
    public var text: String?
    /// Original text before an auto-applied rule transformed it (plain paste uses this).
    public var originalText: String?
    public var rtf: Data?
    public var html: Data?
    public var imagePath: String?
    public var fileURLs: [String]?
    public var colorHex: String?
    public var sourceAppBundle: String?
    public var sourceAppName: String?
    public var sourceURL: String?
    public var createdAt: Date
    public var lastCopiedAt: Date
    public var isPinned: Bool
    public var isMasked: Bool
    public var ocrText: String?

    public init(
        id: Int64 = 0,
        kind: ContentKind = .plainText,
        text: String? = nil,
        originalText: String? = nil,
        rtf: Data? = nil,
        html: Data? = nil,
        imagePath: String? = nil,
        fileURLs: [String]? = nil,
        colorHex: String? = nil,
        sourceAppBundle: String? = nil,
        sourceAppName: String? = nil,
        sourceURL: String? = nil,
        createdAt: Date = Date(),
        lastCopiedAt: Date = Date(),
        isPinned: Bool = false,
        isMasked: Bool = false,
        ocrText: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.originalText = originalText
        self.rtf = rtf
        self.html = html
        self.imagePath = imagePath
        self.fileURLs = fileURLs
        self.colorHex = colorHex
        self.sourceAppBundle = sourceAppBundle
        self.sourceAppName = sourceAppName
        self.sourceURL = sourceURL
        self.createdAt = createdAt
        self.lastCopiedAt = lastCopiedAt
        self.isPinned = isPinned
        self.isMasked = isMasked
        self.ocrText = ocrText
    }

    /// True when the item must be treated as masked for privacy-sensitive actions.
    /// `isMasked` is permanent (sensitive apps / concealed); password-kind items follow the toggle.
    public func isEffectivelyMasked(maskPasswords: Bool) -> Bool {
        isMasked || (maskPasswords && kind == .password)
    }

    /// One-line preview used in the popup list.
    public func previewLine(maskPasswords: Bool = true) -> String {
        if kind == .image { return "" }
        if isEffectivelyMasked(maskPasswords: maskPasswords) {
            let sample = text ?? fileURLs?.first.map { URL(fileURLWithPath: $0).lastPathComponent } ?? ""
            return String(repeating: "•", count: min(12, max(6, sample.count)))
        }
        if let urls = fileURLs, !urls.isEmpty {
            return urls.map { URL(fileURLWithPath: $0).lastPathComponent }.joined(separator: ", ")
        }
        guard let text else { return "" }
        let firstLine = text.split(separator: "\n", omittingEmptySubsequences: false).first.map(String.init) ?? text
        return firstLine
    }
}

/// A snippet folder (built-in Favorites uses `kind == "favorites"`).
public struct Folder: Equatable, Identifiable, Sendable {
    public var id: Int64
    public var name: String
    public var sortOrder: Int
    public var shortcut: String?
    public var kind: String   // "favorites" | "custom"

    public init(id: Int64 = 0, name: String, sortOrder: Int = 0, shortcut: String? = nil, kind: String = "custom") {
        self.id = id
        self.name = name
        self.sortOrder = sortOrder
        self.shortcut = shortcut
        self.kind = kind
    }
}

/// A saved snippet (also used for Favorites entries).
public struct Snippet: Equatable, Identifiable, Sendable {
    public var id: Int64
    public var folderID: Int64
    public var name: String?
    public var text: String
    public var kind: ContentKind
    public var sortOrder: Int
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: Int64 = 0,
        folderID: Int64,
        name: String? = nil,
        text: String,
        kind: ContentKind = .plainText,
        sortOrder: Int = 0,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.folderID = folderID
        self.name = name
        self.text = text
        self.kind = kind
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// An editable note.
public struct Note: Equatable, Identifiable, Sendable {
    public var id: Int64
    public var title: String
    public var content: String
    public var createdAt: Date
    public var updatedAt: Date
    public var isPinned: Bool
    public var sortOrder: Int

    public init(
        id: Int64 = 0,
        title: String = "",
        content: String = "",
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        isPinned: Bool = false,
        sortOrder: Int = 0
    ) {
        self.id = id
        self.title = title
        self.content = content
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isPinned = isPinned
        self.sortOrder = sortOrder
    }
}

/// What happens after each Stack paste.
public enum AfterAction: Equatable, Sendable {
    case none
    case down
    case right
    case tab
    case enter
    case shiftEnter
    case esc
    case space
    case comma
    case semicolon
    case custom(String)

    public static let cycle: [AfterAction] = [
        .none, .down, .right, .tab, .enter, .shiftEnter, .esc, .space, .comma, .semicolon,
    ]

    public var storageValue: String {
        switch self {
        case .none: return "none"
        case .down: return "down"
        case .right: return "right"
        case .tab: return "tab"
        case .enter: return "enter"
        case .shiftEnter: return "shiftEnter"
        case .esc: return "esc"
        case .space: return "space"
        case .comma: return "comma"
        case .semicolon: return "semicolon"
        case .custom(let text): return "custom:" + text
        }
    }

    public static func from(storageValue raw: String) -> AfterAction {
        if raw.hasPrefix("custom:") { return .custom(String(raw.dropFirst(7))) }
        switch raw {
        case "down": return .down
        case "right": return .right
        case "tab": return .tab
        case "enter": return .enter
        case "shiftEnter": return .shiftEnter
        case "esc": return .esc
        case "space": return .space
        case "comma": return .comma
        case "semicolon": return .semicolon
        default: return .none
        }
    }

    public func next() -> AfterAction {
        let list = AfterAction.cycle
        if case .custom = self { return .none }
        guard let idx = list.firstIndex(of: self) else { return .none }
        return list[(idx + 1) % list.count]
    }
}

/// A Stack (open or saved): an ordered list of clipboard items waiting to be pasted.
public struct StackRecord: Equatable, Identifiable, Sendable {
    public var id: Int64
    public var name: String?
    public var createdAt: Date
    public var updatedAt: Date
    public var afterAction: AfterAction
    public var isSaved: Bool
    public var entries: [ClipItem]

    public init(
        id: Int64 = 0,
        name: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        afterAction: AfterAction = .none,
        isSaved: Bool = false,
        entries: [ClipItem] = []
    ) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.afterAction = afterAction
        self.isSaved = isSaved
        self.entries = entries
    }
}

/// One step in a custom transformation.
public enum TransformStep: Codable, Equatable, Sendable {
    case regex(pattern: String, template: String, ignoreCase: Bool)
    case builtin(id: String)
}

/// Conditions describing when a rule applies.
public struct TransformConditions: Codable, Equatable, Sendable {
    /// Empty = any. Values are ContentKind raw values.
    public var types: [String]
    /// Bundle identifiers. Empty = any app.
    public var apps: [String]
    /// Host names (e.g. "github.com"). Empty = any site.
    public var sites: [String]
    /// "any" | "contains" | "regex" | "minLines"
    public var contentMode: String
    public var contentValue: String

    public init(
        types: [String] = [],
        apps: [String] = [],
        sites: [String] = [],
        contentMode: String = "any",
        contentValue: String = ""
    ) {
        self.types = types
        self.apps = apps
        self.sites = sites
        self.contentMode = contentMode
        self.contentValue = contentValue
    }

    public var isEmpty: Bool {
        types.isEmpty && apps.isEmpty && sites.isEmpty && (contentMode == "any" || contentValue.isEmpty)
    }
}

/// A user-defined transformation (can also be a rule that applies on copy).
public struct CustomTransform: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var description: String
    public var steps: [TransformStep]
    public var conditions: TransformConditions
    public var isAuto: Bool
    public var isEnabled: Bool
    /// Content types this chip shows for. Empty or ["*"] = all textual types.
    public var types: [String]
    /// Optional global shortcut storage string, e.g. "key:9:2304" or "double:cmd".
    public var shortcut: String?

    public init(
        id: String = UUID().uuidString,
        name: String,
        description: String = "",
        steps: [TransformStep] = [],
        conditions: TransformConditions = TransformConditions(),
        isAuto: Bool = false,
        isEnabled: Bool = true,
        types: [String] = [],
        shortcut: String? = nil
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.steps = steps
        self.conditions = conditions
        self.isAuto = isAuto
        self.isEnabled = isEnabled
        self.types = types
        self.shortcut = shortcut
    }
}

/// Context passed to custom-transform condition matching.
public struct TransformContext: Sendable {
    public var kind: ContentKind
    public var appBundleID: String?
    public var sourceURL: String?
    public var text: String

    public init(kind: ContentKind, appBundleID: String? = nil, sourceURL: String? = nil, text: String) {
        self.kind = kind
        self.appBundleID = appBundleID
        self.sourceURL = sourceURL
        self.text = text
    }
}
