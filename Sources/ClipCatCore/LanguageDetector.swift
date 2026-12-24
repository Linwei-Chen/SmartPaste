// SPDX-License-Identifier: MIT
import Foundation
import NaturalLanguage

/// Detects the dominant language of a piece of text and normalizes it to the
/// language identifiers used by the translation settings.
public enum LanguageDetector {
    public static func detect(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(trimmed)
        guard let raw = recognizer.dominantLanguage?.rawValue else { return nil }
        return normalize(raw)
    }

    public static func normalize(_ raw: String) -> String {
        let lower = raw.lowercased()
        if lower.hasPrefix("zh") {
            if lower.contains("hant") || lower.contains("-tw") || lower.contains("-hk") || lower.contains("-mo") {
                return "zh-Hant"
            }
            return "zh-Hans"
        }
        if lower.hasPrefix("en") { return "en" }
        if lower.hasPrefix("ja") { return "ja" }
        if lower.hasPrefix("ko") { return "ko" }
        if lower.hasPrefix("fr") { return "fr" }
        if lower.hasPrefix("de") { return "de" }
        if lower.hasPrefix("es") { return "es" }
        if lower.hasPrefix("it") { return "it" }
        if lower.hasPrefix("pt") { return "pt" }
        if lower.hasPrefix("ru") { return "ru" }
        if lower.hasPrefix("ar") { return "ar" }
        if lower.hasPrefix("nl") { return "nl" }
        if lower.hasPrefix("pl") { return "pl" }
        if lower.hasPrefix("tr") { return "tr" }
        if lower.hasPrefix("th") { return "th" }
        if lower.hasPrefix("vi") { return "vi" }
        return raw
    }
}
