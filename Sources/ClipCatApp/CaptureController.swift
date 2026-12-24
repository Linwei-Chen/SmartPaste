// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore
import CoreGraphics

/// Coordinates screen text capture (OCR), capture & translate, and copy & translate.
final class CaptureController {
    private let model = AppModel.shared
    private let settings: SettingsStore

    private var session: SelectionSession?
    private var isCapturing = false
    /// App that was frontmost when capture started, so history shows the right source app.
    private var sourceAppBeforeCapture: NSRunningApplication?

    /// Called after we write captured text to the pasteboard so the monitor syncs changeCount.
    var onWritePasteboard: (() -> Void)?
    /// Simulates ⌘C to capture the current selection.
    var sendCopyKey: (() -> Void)?
    /// Marks the start/end of our synthetic ⌘C so the selected text is not recorded twice.
    var beginOwnCopy: (() -> Void)?
    var finishOwnCopy: ((Bool) -> Void)?
    /// Opens the preview panel for a captured / translated item on the screen where it was captured,
    /// passing the app that was frontmost before capture so Paste returns there.
    var onOpenPreview: ((ClipItem, NSScreen?, NSRunningApplication?) -> Void)?

    init(settings: SettingsStore) {
        self.settings = settings
    }

    private func playSoundIfNeeded() {
        guard settings.bool(.playSounds) else { return }
        NSSound(named: NSSound.Name("Tink"))?.play()
    }

    // MARK: - Screen capture entry points

    func start(translate: Bool) {
        guard !isCapturing else { return }
        guard CGPreflightScreenCaptureAccess() else {
            _ = CGRequestScreenCaptureAccess()
            Toast.show(L("Grant Screen Recording permission in System Settings → Privacy & Security, then try again",
                         "请在 系统设置 → 隐私与安全性 → 录屏与系统录音 中授权 SmartPaste 后重试"),
                       duration: 3.0)
            return
        }
        isCapturing = true
        sourceAppBeforeCapture = nil
        let front = NSWorkspace.shared.frontmostApplication
        if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            sourceAppBeforeCapture = front
        }
        let session = SelectionSession { [weak self] rect in
            guard let self else { return }
            self.session = nil
            guard let rect else {
                self.isCapturing = false
                return
            }
            // Remember the screen where the selection was made so async results open there.
            let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(NSPoint(x: rect.midX, y: rect.midY)) })
                ?? NSScreen.screens.first(where: { $0.frame.intersects(rect) })
            // Let the overlay windows disappear before taking the screenshot.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                let languages = self.settings.stringArray(.ocrLanguages)
                ScreenOCR.captureText(rect: rect, languages: languages) { [weak self] text in
                    guard let self else { return }
                    self.isCapturing = false
                    guard let text else {
                        Toast.show(L("Screen capture failed", "截屏失败"), on: targetScreen)
                        return
                    }
                    self.handleRecognized(text: text, translate: translate, screen: targetScreen)
                }
            }
        }
        self.session = session
        session.start()
    }

    private func handleRecognized(text: String, translate: Bool, screen: NSScreen?) {
        var recognized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !recognized.isEmpty else {
            Toast.show(L("No text found", "没有识别到文字"), on: screen)
            return
        }
        if settings.bool(.ocrFixText),
           let fixed = BuiltinTransforms.apply(id: "fixText", to: recognized) {
            recognized = fixed
        }
        if recognized.count > 100_000 {
            recognized = String(recognized.prefix(100_000))
        }
        playSoundIfNeeded()

        if translate {
            let source = settings.string(.translateSource)
            let target = settings.string(.translateTarget)
            Translator.shared.translate(recognized, source: source, target: target) { [weak self] result in
                guard let self else { return }
                switch result {
                case .success(let translated):
                    let item = self.store(text: translated, originalText: recognized, kind: .plainText)
                    try? self.model.storage.incrementStat("capturesTranslated")
                    SystemNotifier.post(title: L("Capture translated", "截图翻译完成"), body: String(translated.prefix(120)))
                    if let item {
                        self.onOpenPreview?(item, screen, self.sourceAppBeforeCapture)
                    } else {
                        Toast.show(L("Could not save the captured text", "保存识别结果失败"))
                    }
                case .failure(let error):
                    Toast.show(L("Translation failed: ", "翻译失败：") + error.localizedDescription, duration: 2.8, on: screen)
                }
            }
        } else {
            let kind = ContentClassifier.classifyText(recognized)
            let item = self.store(text: recognized, kind: kind)
            try? self.model.storage.incrementStat("captures")
            SystemNotifier.post(title: L("Text captured", "屏幕取字完成"), body: String(recognized.prefix(120)))
            if self.settings.bool(.showOCRNotifications), let item {
                Toast.show(L("Recognized \(recognized.count) characters — click to preview", "已识别 \(recognized.count) 个字符，点击预览"),
                           duration: 2.6,
                           on: screen,
                           onClick: { [weak self] in self?.onOpenPreview?(item, screen, self?.sourceAppBeforeCapture) })
            }
        }
    }

    // MARK: - Copy & translate

    func copyAndTranslate() {
        guard Translator.shared.isSupported else {
            Toast.show(TranslatorError.unsupportedOS.localizedDescription)
            return
        }
        sourceAppBeforeCapture = nil
        let front = NSWorkspace.shared.frontmostApplication
        if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            sourceAppBeforeCapture = front
        }
        let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
            ?? NSScreen.main
        let pb = NSPasteboard.general
        let before = pb.changeCount
        beginOwnCopy?()
        sendCopyKey?()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            guard let self else { return }
            let didCopy = pb.changeCount != before
            self.finishOwnCopy?(didCopy)
            let copied: String?
            if didCopy, let s = pb.string(forType: .string) {
                copied = s
            } else {
                copied = nil
            }
            guard let text = copied, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                Toast.show(L("Select some text first", "请先选中要翻译的文本"))
                return
            }
            let source = self.settings.string(.translateSource)
            let target = self.settings.string(.translateTarget)
            Translator.shared.translate(text, source: source, target: target) { [weak self] result in
                guard let self else { return }
                switch result {
                case .success(let translated):
                    let item = self.store(text: translated, originalText: text, kind: ContentClassifier.classifyText(translated))
                    try? self.model.storage.incrementStat("copyTranslate")
                    SystemNotifier.post(title: L("Copied & translated", "复制并翻译完成"), body: String(translated.prefix(120)))
                    if let item {
                        self.onOpenPreview?(item, targetScreen, self.sourceAppBeforeCapture)
                    } else {
                        Toast.show(L("Could not save the translated text", "保存翻译结果失败"))
                    }
                case .failure(let error):
                    Toast.show(L("Translation failed: ", "翻译失败：") + error.localizedDescription, duration: 2.8, on: targetScreen)
                }
            }
        }
    }

    // MARK: - Storing results

    @discardableResult
    private func store(text: String, originalText: String? = nil, kind: ContentKind) -> ClipItem? {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        onWritePasteboard?()
        var front = sourceAppBeforeCapture
        if front == nil,
           let current = NSWorkspace.shared.frontmostApplication,
           current.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            front = current
        }
        let payload = ClipboardPayload(
            text: text,
            sourceAppBundle: front?.bundleIdentifier,
            sourceAppName: front?.localizedName,
            pasteboardTypes: [NSPasteboard.PasteboardType.string.rawValue]
        )
        let sensitive = front?.bundleIdentifier.map { settings.stringArray(.sensitiveApps).contains($0) } ?? false
        guard let item = try? model.storage.recordCopy(payload, dedupe: settings.bool(.storageDedupe), originalText: originalText, masked: sensitive) else {
            return nil
        }
        try? model.storage.applyRetention(settings)
        NotificationCenter.default.post(name: .clipcatDidCopyItem, object: item)
        model.notifyDataChanged()
        return item
    }
}
