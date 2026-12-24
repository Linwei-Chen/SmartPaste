// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore

/// Polls the general pasteboard and records new copies.
final class ClipboardMonitor {
    private let storage: Storage
    private let settings: SettingsStore
    private var timer: Timer?
    private var lastChangeCount = 0

    /// Skip all changes while true (synthetic copy+paste sequences).
    var suppressAll = false
    /// Ignore only the next copy (⌥⇧-click on the menu bar icon).
    var ignoreNextCopy = false
    /// Count of in-flight synthetic ⌘C captures (new note, stack add, copy & translate, transform).
    private var ownCopyCount = 0

    var stackOpenProvider: (() -> Bool)?
    var onNewCopyForStack: ((ClipItem) -> Void)?
    var transformsProvider: (() -> [CustomTransform])?

    init(storage: Storage, settings: SettingsStore) {
        self.storage = storage
        self.settings = settings
    }

    func start() {
        lastChangeCount = NSPasteboard.general.changeCount
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.checkNow()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func checkNow() {
        let pb = NSPasteboard.general
        let count = pb.changeCount
        guard count != lastChangeCount else { return }
        lastChangeCount = count
        if suppressAll { return }
        if ownCopyCount > 0 { return }
        if settings.bool(.ignoreEvents) { return }
        if ignoreNextCopy { ignoreNextCopy = false; return }
        guard let payload = readPayload(from: pb) else { return }
        process(payload)
    }

    /// Call immediately after ClipCat itself writes to the pasteboard on the main thread.
    func markSelfWrite() {
        lastChangeCount = NSPasteboard.general.changeCount
    }

    /// Starts tracking a synthetic ⌘C issued by ClipCat for its own use.
    func beginOwnCopy() {
        ownCopyCount += 1
    }

    /// Ends a synthetic copy attempt; always syncs past a captured change even if a timer tick
    /// happened during the capture window or another own-copy overlapped.
    func finishOwnCopy(captured: Bool) {
        if ownCopyCount > 0 { ownCopyCount -= 1 }
        if captured { lastChangeCount = NSPasteboard.general.changeCount }
    }

    // MARK: - Reading

    private func readPayload(from pb: NSPasteboard) -> ClipboardPayload? {
        let types = pb.types ?? []
        let typeNames = types.map(\.rawValue)
        guard !types.isEmpty else { return nil }

        // Ignored pasteboard types (exact match or prefix e.g. "com.foo.").
        let ignoredTypes = settings.stringArray(.ignoredPasteboardTypes)
        if !ignoredTypes.isEmpty {
            for ignored in ignoredTypes where !ignored.isEmpty {
                if typeNames.contains(where: { $0.hasPrefix(ignored) }) { return nil }
            }
        }

        let concealed = typeNames.contains("org.nspasteboard.ConcealedType")
        if concealed && settings.bool(.ignoreConcealed) { return nil }

        let frontApp = NSWorkspace.shared.frontmostApplication
        let bundle = frontApp?.bundleIdentifier
        let appName = frontApp?.localizedName ?? frontApp?.bundleIdentifier

        // Ignored applications
        let ignoredApps = settings.stringArray(.ignoredApps)
        if settings.bool(.ignoreAllExceptListed) {
            guard let bundle, ignoredApps.contains(bundle) else { return nil }
        } else if let bundle, ignoredApps.contains(bundle) {
            return nil
        }

        // File URLs
        var fileURLs: [String]?
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            fileURLs = urls.map(\.path)
        }

        let text = pb.string(forType: .string)

        // Ignored regular expressions (text only)
        if let text {
            for pattern in settings.stringArray(.ignoredRegexps) where !pattern.isEmpty {
                if SearchEngine.regexMatch(query: pattern, in: text) { return nil }
            }
        }

        let rtf = pb.data(forType: .rtf)
        let html = pb.data(forType: .html)

        var imageData: Data?
        if fileURLs == nil, types.contains(.tiff) || types.contains(.png) {
            if let image = NSImage(pasteboard: pb), let png = ClipboardMonitor.pngData(from: image) {
                imageData = png
            }
        }

        var colorHex: String?
        if types.contains(.color) || typeNames.contains("com.apple.cocoa.pasteboard.color") {
            if let color = NSColor(from: pb) { colorHex = color.hexString }
        }

        let sourceURL = pb.string(forType: NSPasteboard.PasteboardType("org.chromium.source-url"))

        if text == nil && rtf == nil && html == nil && imageData == nil && fileURLs == nil && colorHex == nil {
            return nil
        }

        return ClipboardPayload(
            text: text,
            rtf: rtf,
            html: html,
            imageData: imageData,
            colorHex: colorHex,
            fileURLs: fileURLs,
            sourceAppBundle: bundle,
            sourceAppName: appName,
            sourceURL: sourceURL,
            isConcealed: concealed,
            pasteboardTypes: typeNames
        )
    }

    static func pngData(from image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:]) ?? tiff
    }

    // MARK: - Processing

    private func process(_ rawPayload: ClipboardPayload) {
        var payload = rawPayload
        let kind = ContentClassifier.classify(payload)

        // Storage type switches
        if kind == .image && !settings.bool(.saveImages) { return }
        if [.file, .folder, .video, .music, .document, .spreadsheet].contains(kind) && !settings.bool(.saveFiles) { return }
        if kind.isTextual && !settings.bool(.saveText) { return }

        // Auto-apply rules (textual kinds)
        var originalText: String?
        if kind.isTextual, let text = payload.text, !text.isEmpty,
           let transforms = transformsProvider?(), !transforms.isEmpty {
            let ctx = TransformContext(kind: kind, appBundleID: payload.sourceAppBundle, sourceURL: payload.sourceURL, text: text)
            if let rule = TransformEngine.autoApplyRule(in: transforms, context: ctx) {
                let transformed = TransformEngine.apply(rule, to: text)
                if transformed != text {
                    originalText = text
                    payload.text = transformed
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(transformed, forType: .string)
                    lastChangeCount = pb.changeCount
                }
            }
        }

        try? storage.incrementStat("challengeCopies")
        let sensitive = payload.sourceAppBundle.map { settings.stringArray(.sensitiveApps).contains($0) } ?? false
        let stackOpen = stackOpenProvider?() ?? false
        let collectToStack = stackOpen && !(kind == .image && !settings.bool(.collectScreenshotsInStack))

        // While the Stack is open, copies land in the Stack. The setting controls whether
        // they ALSO go to History.
        if collectToStack && !settings.bool(.duplicateToHistoryWhileStacking) {
            var imagePath: String?
            if let data = payload.imageData { imagePath = try? storage.saveImage(data: data) }
            let transient = ClipItem(
                kind: kind, text: payload.text, originalText: originalText,
                rtf: payload.rtf, html: payload.html, imagePath: imagePath,
                fileURLs: payload.fileURLs, colorHex: payload.colorHex,
                sourceAppBundle: payload.sourceAppBundle, sourceAppName: payload.sourceAppName,
                sourceURL: payload.sourceURL, createdAt: Date(), lastCopiedAt: Date(),
                isPinned: false, isMasked: sensitive || payload.isConcealed, ocrText: nil
            )
            onNewCopyForStack?(transient)
            return
        }

        guard let item = try? storage.recordCopy(payload, dedupe: settings.bool(.storageDedupe), originalText: originalText, masked: sensitive) else { return }
        try? storage.applyRetention(settings)

        NotificationCenter.default.post(name: .clipcatDidCopyItem, object: item)
        NotificationCenter.default.post(name: .clipcatDataChanged, object: nil)
        if collectToStack { onNewCopyForStack?(item) }
    }
}
