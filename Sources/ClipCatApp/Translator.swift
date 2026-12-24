// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore
import Foundation

enum TranslatorError: LocalizedError {
    case unsupportedOS
    case unsupportedPair
    case notDownloaded
    case cannotIdentify
    case timedOut
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedOS:
            return L("On-device translation requires macOS 15 or later.", "离线翻译需要 macOS 15 或更高版本。")
        case .unsupportedPair:
            return L("This language pair is not supported.", "不支持该语言组合。")
        case .notDownloaded:
            return L("Language pack not downloaded. Open System Settings → General → Language & Region → Translation to download it.", "语言包未下载。请到 系统设置 → 通用 → 语言与地区 → 翻译 中下载语言包。")
        case .cannotIdentify:
            return L("Could not detect the text's language.", "无法识别文本的语言。")
        case .timedOut:
            return L("Translation timed out. Please try again.", "翻译超时，请重试。")
        case .failed(let message):
            return message
        }
    }
}

enum TranslationAvailabilityStatus {
    case installed
    case supported
    case unsupported
    case checkFailed
}

/// Runs a completion at most once (protects against timeout + late callbacks).
final class OnceFlag {
    private var done = false
    func perform(_ body: () -> Void) {
        guard !done else { return }
        done = true
        body()
    }
}

enum TranslationLanguage {
    /// Common languages offered in pickers / defaults.
    static let presets: [(code: String, name: String)] = [
        ("zh-Hans", "简体中文"),
        ("zh-Hant", "繁體中文"),
        ("en", "English"),
        ("ja", "日本語"),
        ("ko", "한국어"),
        ("fr", "Français"),
        ("de", "Deutsch"),
        ("es", "Español"),
        ("it", "Italiano"),
        ("pt", "Português"),
        ("ru", "Русский"),
        ("ar", "العربية"),
        ("nl", "Nederlands"),
        ("pl", "Polski"),
        ("tr", "Türkçe"),
        ("th", "ไทย"),
        ("vi", "Tiếng Việt"),
    ]

    static func displayName(for code: String) -> String {
        if code == "auto" { return L("Auto detect", "自动检测") }
        return presets.first(where: { $0.code == code })?.name ?? code
    }
}

/// On-device translation via Apple's Translation framework (macOS 15+).
/// The SwiftUI/Translation bridge runs in an out-of-process helper (`ClipCatTranslateTool`)
/// so the main app does not load SwiftUI or Translation at idle.
final class Translator {
    static let shared = Translator()

    /// Whether the Translation framework is usable on this OS.
    var isSupported: Bool {
        if #available(macOS 15.0, *) { return true }
        return false
    }

    private func helperURL() -> URL? {
        let fm = FileManager.default
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/ClipCatTranslateTool")
        if fm.isExecutableFile(atPath: bundled.path) { return bundled }
        if let exe = Bundle.main.executableURL {
            let sibling = exe.deletingLastPathComponent().appendingPathComponent("ClipCatTranslateTool")
            if fm.isExecutableFile(atPath: sibling.path) { return sibling }
        }
        return nil
    }

    private func runHelper(_ arguments: [String], stdin: Data? = nil, timeout: TimeInterval) -> ProcessRunResult? {
        guard let url = helperURL() else { return nil }
        return ProcessRunner.run(executable: url, arguments: arguments, stdin: stdin, timeout: timeout)
    }

    /// Checks whether a language pack is installed/supported for a pair (used by Settings UI).
    func availability(source: String, target: String, completion: @escaping (TranslationAvailabilityStatus) -> Void) {
        guard #available(macOS 15.0, *) else {
            DispatchQueue.main.async { completion(.unsupported) }
            return
        }
        let resolvedSource = LanguageDetector.normalize(source)
        let resolvedTarget = LanguageDetector.normalize(target)
        DispatchQueue.global(qos: .userInitiated).async {
            let status: TranslationAvailabilityStatus
            if let result = self.runHelper(["status", resolvedSource, resolvedTarget], timeout: 8),
               result.launched, !result.timedOut, result.status == 0 {
                switch result.stdoutString.trimmingCharacters(in: .whitespacesAndNewlines) {
                case "installed": status = .installed
                case "supported": status = .supported
                case "unsupported": status = .unsupported
                default: status = .checkFailed
                }
            } else {
                status = .checkFailed
            }
            DispatchQueue.main.async { completion(status) }
        }
    }

    func translate(_ text: String, source: String, target: String, completion: @escaping (Result<String, Error>) -> Void) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            completion(.success(text))
            return
        }
        guard #available(macOS 15.0, *) else {
            completion(.failure(TranslatorError.unsupportedOS))
            return
        }
        let once = OnceFlag()
        let finish: (Result<String, Error>) -> Void = { result in
            DispatchQueue.main.async {
                once.perform { completion(result) }
            }
        }
        // Outer guard above the inner status + translate budgets so slow helpers report a real timeout.
        DispatchQueue.main.asyncAfter(deadline: .now() + 25) {
            finish(.failure(TranslatorError.timedOut))
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let normalizedTarget = LanguageDetector.normalize(target)
            let resolvedSource: String
            if source == "auto" {
                guard let detected = LanguageDetector.detect(trimmed) else {
                    finish(.failure(TranslatorError.cannotIdentify))
                    return
                }
                resolvedSource = detected
            } else {
                resolvedSource = LanguageDetector.normalize(source)
            }
            if resolvedSource == normalizedTarget {
                finish(.success(text))
                return
            }
            guard let statusResult = self.runHelper(["status", resolvedSource, normalizedTarget], timeout: 6) else {
                finish(.failure(TranslatorError.failed(L("Could not start the translation helper.", "无法启动翻译辅助进程。"))))
                return
            }
            guard statusResult.launched else {
                finish(.failure(TranslatorError.failed(L("Could not start the translation helper.", "无法启动翻译辅助进程。"))))
                return
            }
            if statusResult.timedOut {
                finish(.failure(TranslatorError.timedOut))
                return
            }
            guard statusResult.status == 0 else {
                let message = statusResult.stderrString.trimmingCharacters(in: .whitespacesAndNewlines)
                finish(.failure(TranslatorError.failed(message.isEmpty ? L("Translation service failed.", "翻译服务失败。") : message)))
                return
            }
            switch statusResult.stdoutString.trimmingCharacters(in: .whitespacesAndNewlines) {
            case "installed":
                break
            case "supported":
                finish(.failure(TranslatorError.notDownloaded))
                return
            case "unsupported":
                finish(.failure(TranslatorError.unsupportedPair))
                return
            default:
                finish(.failure(TranslatorError.failed(L("Translation service returned an unexpected response.", "翻译服务返回了异常结果。"))))
                return
            }
            guard let translated = self.runHelper(["translate", resolvedSource, normalizedTarget],
                                                  stdin: Data(trimmed.utf8), timeout: 17) else {
                finish(.failure(TranslatorError.failed(L("Could not start the translation helper.", "无法启动翻译辅助进程。"))))
                return
            }
            guard translated.launched else {
                finish(.failure(TranslatorError.failed(L("Could not start the translation helper.", "无法启动翻译辅助进程。"))))
                return
            }
            if translated.timedOut {
                finish(.failure(TranslatorError.timedOut))
                return
            }
            if translated.status == 0 {
                finish(.success(translated.stdoutString))
            } else {
                let message = translated.stderrString.trimmingCharacters(in: .whitespacesAndNewlines)
                finish(.failure(TranslatorError.failed(message.isEmpty ? L("Translation failed.", "翻译失败。") : message)))
            }
        }
    }
}
