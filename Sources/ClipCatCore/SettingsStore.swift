// SPDX-License-Identifier: MIT
import Foundation

/// Every user-facing setting key, with its storage default.
public enum SettingKey: String, CaseIterable, Sendable {
    // General
    case launchAtLogin
    case checkForUpdates
    case showNotifications
    case showOCRNotifications
    case playSounds
    case language
    case searchMode
    case pasteWithoutFormatting
    case ignoreConcealed
    case collectScreenshotsInStack
    case closeStackOnLastPaste
    case duplicateToHistoryWhileStacking
    case keepOpenOnModifierRelease
    case hotkeyHoldMode
    case doubleTapModifier

    // Global hotkeys ("keyCode:modifiers", empty = disabled)
    case hotkeyPopup
    case hotkeyPastePlain
    case hotkeyFavorite
    case hotkeyPreview
    case hotkeyStack
    case hotkeyStackAdd
    case hotkeyStackPaste
    case hotkeyStackKeyModeToggle
    case hotkeyStackAfterCycle
    case hotkeyCaptureText
    case hotkeyCaptureTranslate
    case hotkeyNewNote
    case hotkeyDelete
    case hotkeyPin
    case hotkeyCopyTranslate
    case hotkeyOpenSettings
    case hotkeyOpenFavorites
    case hotkeyOpenNotes
    case hotkeyToggleQuickBar
    case hotkeyToggleIgnore

    // Appearance
    case popupPosition
    case popupInitialTab
    case popupLastTab
    case theme
    case compactPadding
    case compactCorners
    case compactWindows
    case textSize
    case imagePreviewHeight
    case stackImageHeight
    case previewDelay
    case highlightMatchColor
    case highlightMatchBold
    case highlightMatchItalic
    case highlightMatchUnderline
    case showSpecialSymbols
    case bareDigits
    case showMenuIcon
    case showRecentCopyInMenuBar
    case showApplicationIcons
    case showTypeIcons
    case maskPasswords
    case hideEmptyFolders
    case notesOrder
    case notesFormatting

    // Storage
    case saveText
    case saveImages
    case saveFiles
    case quickAccessSize
    case totalLimit
    case maxAgeDays
    case maxStorageMB
    case storageDedupe

    // Advanced
    case clearHistoryOnQuit
    case clearSystemClipboardOnClear
    case confirmClearHistory
    case confirmDeleteSnippet

    // Privacy / ignore
    case hideFromScreenCapture
    case ignoredApps
    case ignoreAllExceptListed
    case ignoredPasteboardTypes
    case ignoredRegexps
    case sensitiveApps

    // Misc
    case showChallenges
    case showQuickBar
    case quickBarX
    case quickBarY
    case quickBarHiddenUntil
    case didCompleteOnboarding
    case didSeedWelcome
    case ignoreEvents
    case lastSeenVersion
    case activeFolderShortcutPrefix
    case previewHoverOpen
    case ocrLanguages
    case ocrFixText
    case translateSource
    case translateTarget

    public var defaultObject: Any? {
        switch self {
        // General
        case .launchAtLogin: return false
        case .checkForUpdates: return true
        case .showNotifications: return true
        case .showOCRNotifications: return true
        case .playSounds: return true
        case .language: return "system"
        case .searchMode: return "mixed"
        case .pasteWithoutFormatting: return false
        case .ignoreConcealed: return false
        case .collectScreenshotsInStack: return true
        case .closeStackOnLastPaste: return true
        case .duplicateToHistoryWhileStacking: return false
        case .keepOpenOnModifierRelease: return false
        case .hotkeyHoldMode: return false
        // Off by default: double-tapping Command is easy to trigger accidentally in normal macOS use.
        case .doubleTapModifier: return "off"

        // Hotkeys — defaults follow the familiar Mac shortcuts.
        // format "keyCode:carbonModifiers" (cmd=256, shift=512, opt=2048, ctrl=4096)
        case .hotkeyPopup: return "9:2304"            // ⌥⌘V
        case .hotkeyPastePlain: return "9:768"        // ⇧⌘V
        case .hotkeyFavorite: return "8:2304"         // ⌥⌘C
        case .hotkeyPreview: return "49:2304"         // ⌥⌘Space
        case .hotkeyStack: return "1:2304"            // ⌥⌘S
        case .hotkeyStackAdd: return "1:4352"         // ⌃⌘S
        case .hotkeyStackPaste: return "9:4352"       // ⌃⌘V
        case .hotkeyStackKeyModeToggle: return ""
        case .hotkeyStackAfterCycle: return ""
        case .hotkeyCaptureText: return "19:768"      // ⇧⌘2
        case .hotkeyCaptureTranslate: return "18:768" // ⇧⌘1
        case .hotkeyNewNote: return "7:2304"          // ⌥⌘X
        case .hotkeyDelete: return "51:256"           // ⌘⌫
        case .hotkeyPin: return "35:2304"             // ⌥⌘P
        case .hotkeyCopyTranslate: return ""
        case .hotkeyOpenSettings: return ""
        case .hotkeyOpenFavorites: return ""
        case .hotkeyOpenNotes: return ""
        case .hotkeyToggleQuickBar: return ""
        case .hotkeyToggleIgnore: return ""

        // Appearance
        case .popupPosition: return "cursor"
        case .popupInitialTab: return "history"
        case .popupLastTab: return "history"
        case .theme: return "system"
        case .compactPadding: return false
        case .compactCorners: return false
        case .compactWindows: return false
        case .textSize: return 100
        case .imagePreviewHeight: return 40
        case .stackImageHeight: return 80
        case .previewDelay: return 0
        case .highlightMatchColor: return "#FFD60A"
        case .highlightMatchBold: return true
        case .highlightMatchItalic: return false
        case .highlightMatchUnderline: return false
        case .showSpecialSymbols: return false
        case .bareDigits: return true
        case .showMenuIcon: return true
        case .showRecentCopyInMenuBar: return false
        case .showApplicationIcons: return true
        case .showTypeIcons: return true
        case .maskPasswords: return true
        case .hideEmptyFolders: return true
        case .notesOrder: return "manual"
        case .notesFormatting: return true

        // Storage
        case .saveText: return true
        case .saveImages: return true
        case .saveFiles: return true
        case .quickAccessSize: return 200
        case .totalLimit: return 200
        case .maxAgeDays: return 0
        case .maxStorageMB: return 0
        case .storageDedupe: return true

        // Advanced
        case .clearHistoryOnQuit: return false
        case .clearSystemClipboardOnClear: return false
        case .confirmClearHistory: return true
        case .confirmDeleteSnippet: return true

        // Privacy
        case .hideFromScreenCapture: return true
        case .ignoredApps: return [String]()
        case .ignoreAllExceptListed: return false
        case .ignoredPasteboardTypes: return [String]()
        case .ignoredRegexps: return [String]()
        case .sensitiveApps: return [String]()

        // Misc
        case .showChallenges: return true
        case .showQuickBar: return false
        case .quickBarX: return nil
        case .quickBarY: return nil
        case .quickBarHiddenUntil: return 0.0
        case .didCompleteOnboarding: return false
        case .didSeedWelcome: return false
        case .ignoreEvents: return false
        case .lastSeenVersion: return ""
        case .activeFolderShortcutPrefix: return ""
        case .previewHoverOpen: return false

        // Text capture & translation
        case .ocrLanguages: return ["zh-Hans", "en-US"]
        case .ocrFixText: return true
        case .translateSource: return "auto"
        case .translateTarget: return SettingsStore.systemTranslationTarget
        }
    }
}

/// Thin typed wrapper over UserDefaults.
public final class SettingsStore {
    public let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        SettingsStore.registerDefaults(in: defaults)
    }

    /// Best default translation target: Chinese systems keep their script (Simplified/Traditional), otherwise English.
    public static var systemTranslationTarget: String {
        let pref = Locale.preferredLanguages.first ?? "en"
        if pref.hasPrefix("zh") {
            let traditional = pref.hasPrefix("zh-Hant") || pref.hasPrefix("zh-TW") || pref.hasPrefix("zh-HK") || pref.hasPrefix("zh-MO")
            return traditional ? "zh-Hant" : "zh-Hans"
        }
        if pref.hasPrefix("en") { return "en" }
        return pref
    }

    public static func registerDefaults(in defaults: UserDefaults) {
        var values: [String: Any] = [:]
        for key in SettingKey.allCases {
            if let def = key.defaultObject { values[key.rawValue] = def }
        }
        defaults.register(defaults: values)
    }

    public func bool(_ key: SettingKey) -> Bool {
        defaults.bool(forKey: key.rawValue)
    }

    public func int(_ key: SettingKey) -> Int {
        defaults.integer(forKey: key.rawValue)
    }

    public func double(_ key: SettingKey) -> Double {
        defaults.double(forKey: key.rawValue)
    }

    public func string(_ key: SettingKey) -> String {
        defaults.string(forKey: key.rawValue) ?? (key.defaultObject as? String ?? "")
    }

    public func stringArray(_ key: SettingKey) -> [String] {
        defaults.stringArray(forKey: key.rawValue) ?? (key.defaultObject as? [String] ?? [])
    }

    public func set(_ key: SettingKey, _ value: Any?) {
        if let value {
            defaults.set(value, forKey: key.rawValue)
        } else {
            defaults.removeObject(forKey: key.rawValue)
        }
    }

    public func reset(_ key: SettingKey) {
        defaults.removeObject(forKey: key.rawValue)
    }
}

/// A global hotkey: a virtual key code plus Carbon-style modifier flags
/// (cmd = 256, shift = 512, option = 2048, control = 4096).
public struct HotkeySpec: Equatable, Hashable, Sendable {
    public var keyCode: UInt32
    public var modifiers: UInt32

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public static let cmd: UInt32 = 256
    public static let shift: UInt32 = 512
    public static let option: UInt32 = 2048
    public static let control: UInt32 = 4096

    /// Parses "keyCode:modifiers". Returns nil for empty or malformed strings,
    /// or for a hotkey without modifiers / unknown modifier bits / out-of-range key codes.
    public static func parse(_ raw: String) -> HotkeySpec? {
        let parts = raw.split(separator: ":")
        guard parts.count == 2, let code = UInt32(parts[0]), let mods = UInt32(parts[1]) else { return nil }
        let knownModifiers = cmd | shift | option | control
        guard code <= 127, mods != 0, mods & ~knownModifiers == 0 else { return nil }
        return HotkeySpec(keyCode: code, modifiers: mods)
    }

    public var storageValue: String { "\(keyCode):\(modifiers)" }

    /// Human readable, e.g. "⌥⌘V". Best-effort using the ANSI key map.
    public var displayString: String {
        var s = ""
        if modifiers & HotkeySpec.control != 0 { s += "⌃" }
        if modifiers & HotkeySpec.option != 0 { s += "⌥" }
        if modifiers & HotkeySpec.shift != 0 { s += "⇧" }
        if modifiers & HotkeySpec.cmd != 0 { s += "⌘" }
        s += HotkeySpec.keyName(for: keyCode)
        return s
    }

    public static func keyName(for code: UInt32) -> String {
        let map: [UInt32: String] = [
            0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
            11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
            18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9",
            26: "7", 27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[",
            34: "I", 35: "P", 36: "↩", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";",
            42: "\\", 43: ",", 44: "/", 45: "N", 46: "M", 47: ".", 48: "⇥", 49: "Space", 50: "`",
            51: "⌫", 53: "⎋", 96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9",
            109: "F10", 103: "F11", 111: "F12", 123: "←", 124: "→", 125: "↓", 126: "↑",
        ]
        return map[code] ?? "key\(code)"
    }
}
