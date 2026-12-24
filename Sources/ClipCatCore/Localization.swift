// SPDX-License-Identifier: MIT
import Foundation

public enum AppLanguage: String, Sendable {
    case en
    case zhHans
}

/// Tiny two-language helper (the app ships Simplified Chinese + English).
public enum Localization {
    /// Current UI language; set at launch and whenever the user changes the setting.
    public static var language: AppLanguage = deviceDefault()

    public static func deviceDefault() -> AppLanguage {
        let pref = Locale.preferredLanguages.first ?? "en"
        return pref.lowercased().hasPrefix("zh") ? .zhHans : .en
    }

    /// Applies a stored "system" / "zh" / "en" setting.
    public static func configure(_ setting: String) {
        let lower = setting.lowercased()
        if lower == "zh" || lower.hasPrefix("zh-") || lower.hasPrefix("zh_") {
            language = .zhHans
        } else if lower == "en" || lower.hasPrefix("en-") || lower.hasPrefix("en_") {
            language = .en
        } else {
            language = deviceDefault()
        }
    }

    public static func pick(en: String, zh: String) -> String {
        language == .zhHans ? zh : en
    }
}

/// Shorthand used across the app: `L("Hello", "你好")`.
public func L(_ en: String, _ zh: String) -> String {
    Localization.pick(en: en, zh: zh)
}
