// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore

final class PreviewPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// The detail panel opened by Shift / right-click in the popup: preview, transforms,
/// find & replace, counters and contextual actions.

/// Image view that supports dragging its image (or backing file) out to other apps and Finder.
final class DraggableImageView: NSImageView, NSDraggingSource {
    var dragSourceURL: URL?
    private var mouseDownEvent: NSEvent?

    override func mouseDown(with event: NSEvent) {
        mouseDownEvent = event
    }

    override func mouseUp(with event: NSEvent) {
        mouseDownEvent = nil
    }

    override func mouseDragged(with event: NSEvent) {
        guard let down = mouseDownEvent else { return }
        let dx = event.locationInWindow.x - down.locationInWindow.x
        let dy = event.locationInWindow.y - down.locationInWindow.y
        guard abs(dx) + abs(dy) > 3 else { return }
        mouseDownEvent = nil
        let writer: NSPasteboardWriting?
        if let dragSourceURL, let dest = DragTempFiles.exportImage(from: dragSourceURL) {
            writer = dest as NSURL
        } else if let image {
            let pbItem = NSPasteboardItem()
            if let tiff = image.tiffRepresentation { pbItem.setData(tiff, forType: .tiff) }
            writer = pbItem
        } else {
            writer = nil
        }
        guard let writer else { return }
        let item = NSDraggingItem(pasteboardWriter: writer)
        item.setDraggingFrame(bounds, contents: image)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
}

/// Lays out preview transform chips in up to three wrapping rows so the panel keeps its width.
final class ChipFlowView: NSView {
    private var items: [NSView] = []
    private let hSpacing: CGFloat = 6
    private let vSpacing: CGFloat = 2
    private let maxRows = 3

    override var isFlipped: Bool { true }

    func setItems(_ views: [NSView]) {
        for old in items { old.removeFromSuperview() }
        items = views
        for view in views {
            addSubview(view)
            view.frame = NSRect(origin: .zero, size: view.fittingSize)
        }
        needsLayout = true
    }

    func requiredHeight(forWidth width: CGFloat) -> CGFloat {
        guard !items.isEmpty else { return 20 }
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var rows = 1
        for view in items {
            let size = view.fittingSize
            if x > 0 && x + size.width > width {
                rows += 1
                if rows > maxRows { break }
                x = 0
                y += rowHeight + vSpacing
                rowHeight = 0
            }
            x += size.width + hSpacing
            rowHeight = max(rowHeight, size.height)
        }
        return max(20, y + rowHeight)
    }

    override func layout() {
        let width = max(1, bounds.width)
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var rows = 1
        for view in items {
            let size = view.fittingSize
            if x > 0 && x + size.width > width {
                rows += 1
                x = 0
                y += rowHeight + vSpacing
                rowHeight = 0
            }
            if rows > maxRows {
                view.isHidden = true
                continue
            }
            view.isHidden = false
            view.frame = NSRect(x: x, y: y, width: size.width, height: size.height)
            x += size.width + hSpacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

final class PreviewPanelController: NSObject, NSWindowDelegate {

    private let model = AppModel.shared
    private let pasteEngine: PasteEngine

    // Callbacks wired by AppController
    var onClose: (() -> Void)?
    /// Called when the preview is dismissed because another app/window took focus.
    var onDismissOutside: (() -> Void)?
    var onPasteRequested: ((ClipItem, Bool, NSRunningApplication?) -> Void)?
    var onEditAsNote: ((String) -> Void)?
    var onAddToFavorites: ((PopupEntry) -> Void)?

    private var panel: PreviewPanel!
    private var visualEffect: NSVisualEffectView!

    private var titleLabel: NSTextField!
    private var metaLabel: NSTextField!
    private var closeButton: NSButton!
    private var actionStack: NSStackView!
    private var chipsFlow: ChipFlowView!
    private var chipsHeightConstraint: NSLayoutConstraint!
    private var contentContainer: NSView!
    private var textScroll: NSScrollView!
    private var textView: NSTextView!
    private var imageView: DraggableImageView!
    private var colorSwatch: NSView!
    private var colorLabel: NSTextField!
    private var findBar: NSStackView!
    private var findField: NSSearchField!
    private var replaceField: NSTextField!
    private var counterLabel: NSTextField!
    private var hintLabel: NSTextField!

    private var copyButton: NSButton!
    private var pasteButton: NSButton!
    private var openButton: NSButton!
    private var favoriteButton: NSButton!
    private var editButton: NSButton!
    private var applyButton: NSButton!
    private var translateButton: NSButton!

    private var keyMonitor: Any?
    private var currentEntry: PopupEntry?
    private var historyItem: ClipItem?
    private var pasteTargetApp: NSRunningApplication?
    private var baseText = ""
    private var displayText = ""
    private var htmlSource: String?
    private var currentKind: ContentKind = .plainText
    private var undoStack: [String] = []
    private var redoStack: [String] = []
    private var findVisible = false
    private var translateToken = 0
    private var ocrToken = 0

    var isOpen: Bool { panel?.isVisible ?? false }

    init(pasteEngine: PasteEngine) {
        self.pasteEngine = pasteEngine
        super.init()
    }

    private func ensurePanel() {
        if panel == nil { buildPanel() }
    }

    private static func scale() -> CGFloat {
        CGFloat(max(100, min(175, AppModel.shared.settings.int(.textSize)))) / 100.0
    }

    // MARK: - Build UI

    private func buildPanel() {
        let settings = model.settings
        let compact = settings.bool(.compactWindows)
        let width: CGFloat = compact ? 420 : 480
        let height: CGFloat = compact ? 480 : 580
        panel = PreviewPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                             styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.delegate = self

        let container = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        container.wantsLayer = true
        container.layer?.cornerRadius = settings.bool(.compactCorners) ? 6 : 12
        container.layer?.cornerCurve = .continuous
        container.layer?.masksToBounds = true
        panel.contentView = container

        visualEffect = NSVisualEffectView(frame: container.bounds)
        visualEffect.material = .popover
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(visualEffect)
        NSLayoutConstraint.activate([
            visualEffect.topAnchor.constraint(equalTo: container.topAnchor),
            visualEffect.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            visualEffect.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            visualEffect.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        let pad: CGFloat = settings.bool(.compactPadding) ? 8 : 12

        titleLabel = NSTextField(labelWithString: "")
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 13 * Self.scale(), weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingTail

        metaLabel = NSTextField(labelWithString: "")
        metaLabel.translatesAutoresizingMaskIntoConstraints = false
        metaLabel.font = .systemFont(ofSize: 10.5 * Self.scale())
        metaLabel.textColor = .secondaryLabelColor
        metaLabel.lineBreakMode = .byTruncatingTail

        closeButton = NSButton(title: "✕", target: self, action: #selector(closeClicked))
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.isBordered = false
        closeButton.font = .systemFont(ofSize: 12 * Self.scale())
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.focusRingType = .none

        actionStack = NSStackView()
        actionStack.orientation = .horizontal
        actionStack.spacing = 4
        actionStack.translatesAutoresizingMaskIntoConstraints = false

        copyButton = makeActionButton(L("Copy", "复制"), #selector(copyClicked))
        pasteButton = makeActionButton(L("Paste", "粘贴"), #selector(pasteClicked))
        openButton = makeActionButton(L("Open", "打开"), #selector(openClicked))
        favoriteButton = makeActionButton(L("♡ Favorite", "♡ 收藏"), #selector(favoriteClicked))
        editButton = makeActionButton(L("Edit", "编辑"), #selector(editClicked))
        applyButton = makeActionButton(L("Apply", "应用"), #selector(applyClicked))
        translateButton = makeActionButton(L("Translate", "翻译"), #selector(translateClicked))
        for b in [copyButton, pasteButton, openButton, favoriteButton, editButton, applyButton, translateButton] {
            actionStack.addArrangedSubview(b!)
        }

        chipsFlow = ChipFlowView()
        chipsFlow.translatesAutoresizingMaskIntoConstraints = false

        contentContainer = NSView()
        contentContainer.translatesAutoresizingMaskIntoConstraints = false

        textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true

        textScroll = NSScrollView()
        textScroll.translatesAutoresizingMaskIntoConstraints = false
        textScroll.documentView = textView
        textScroll.drawsBackground = false
        textScroll.hasVerticalScroller = true
        textScroll.autohidesScrollers = true
        textScroll.borderType = .noBorder

        imageView = DraggableImageView()
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.isHidden = true

        colorSwatch = NSView()
        colorSwatch.translatesAutoresizingMaskIntoConstraints = false
        colorSwatch.wantsLayer = true
        colorSwatch.layer?.cornerRadius = 8
        colorSwatch.layer?.borderWidth = 1
        colorSwatch.layer?.borderColor = NSColor.separatorColor.cgColor
        colorSwatch.isHidden = true

        colorLabel = NSTextField(labelWithString: "")
        colorLabel.translatesAutoresizingMaskIntoConstraints = false
        colorLabel.font = .monospacedSystemFont(ofSize: 13 * Self.scale(), weight: .regular)
        colorLabel.isHidden = true

        findBar = NSStackView()
        findBar.orientation = .horizontal
        findBar.spacing = 4
        findBar.translatesAutoresizingMaskIntoConstraints = false
        findBar.isHidden = true
        findField = NSSearchField()
        findField.translatesAutoresizingMaskIntoConstraints = false
        findField.placeholderString = L("Find", "查找")
        findField.font = .systemFont(ofSize: 12)
        replaceField = NSTextField()
        replaceField.translatesAutoresizingMaskIntoConstraints = false
        replaceField.placeholderString = L("Replace with (optional)", "替换为（可选）")
        replaceField.font = .systemFont(ofSize: 12)
        let replaceButton = makeActionButton(L("Replace", "替换"), #selector(replaceOneClicked))
        let replaceAllButton = makeActionButton(L("All", "全部"), #selector(replaceAllClicked))
        findBar.addArrangedSubview(findField)
        findBar.addArrangedSubview(replaceField)
        findBar.addArrangedSubview(replaceButton)
        findBar.addArrangedSubview(replaceAllButton)
        findField.widthAnchor.constraint(equalToConstant: 110).isActive = true
        replaceField.widthAnchor.constraint(equalToConstant: 110).isActive = true

        counterLabel = NSTextField(labelWithString: "")
        counterLabel.translatesAutoresizingMaskIntoConstraints = false
        counterLabel.font = .systemFont(ofSize: 10 * Self.scale())
        counterLabel.textColor = .secondaryLabelColor

        hintLabel = NSTextField(labelWithString: "")
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        hintLabel.font = .systemFont(ofSize: 10 * Self.scale())
        hintLabel.textColor = .tertiaryLabelColor
        hintLabel.alignment = .right

        for v in [titleLabel!, metaLabel!, closeButton!, actionStack!, chipsFlow!, contentContainer!, findBar!, counterLabel!, hintLabel!] {
            visualEffect.addSubview(v)
        }
        contentContainer.addSubview(textScroll)
        contentContainer.addSubview(imageView)
        contentContainer.addSubview(colorSwatch)
        contentContainer.addSubview(colorLabel)

        chipsHeightConstraint = chipsFlow.heightAnchor.constraint(equalToConstant: 20)
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: visualEffect.topAnchor, constant: pad),
            titleLabel.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: pad),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: closeButton.leadingAnchor, constant: -6),

            closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            closeButton.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor, constant: -pad),
            closeButton.widthAnchor.constraint(equalToConstant: 22),

            metaLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            metaLabel.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: pad),
            metaLabel.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor, constant: -pad),

            actionStack.topAnchor.constraint(equalTo: metaLabel.bottomAnchor, constant: 8),
            actionStack.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: pad),
            actionStack.trailingAnchor.constraint(lessThanOrEqualTo: visualEffect.trailingAnchor, constant: -pad),
            actionStack.heightAnchor.constraint(equalToConstant: 22),

            chipsFlow.topAnchor.constraint(equalTo: actionStack.bottomAnchor, constant: 6),
            chipsFlow.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: pad),
            chipsFlow.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor, constant: -pad),
            chipsHeightConstraint,

            contentContainer.topAnchor.constraint(equalTo: chipsFlow.bottomAnchor, constant: 6),
            contentContainer.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: pad),
            contentContainer.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor, constant: -pad),
            contentContainer.bottomAnchor.constraint(equalTo: findBar.topAnchor, constant: -4),

            textScroll.topAnchor.constraint(equalTo: contentContainer.topAnchor),
            textScroll.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            textScroll.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            textScroll.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),

            imageView.centerXAnchor.constraint(equalTo: contentContainer.centerXAnchor),
            imageView.centerYAnchor.constraint(equalTo: contentContainer.centerYAnchor),
            imageView.widthAnchor.constraint(lessThanOrEqualTo: contentContainer.widthAnchor),
            imageView.heightAnchor.constraint(lessThanOrEqualTo: contentContainer.heightAnchor),

            colorSwatch.topAnchor.constraint(equalTo: contentContainer.topAnchor, constant: 12),
            colorSwatch.centerXAnchor.constraint(equalTo: contentContainer.centerXAnchor),
            colorSwatch.widthAnchor.constraint(equalToConstant: 64),
            colorSwatch.heightAnchor.constraint(equalToConstant: 64),
            colorLabel.topAnchor.constraint(equalTo: colorSwatch.bottomAnchor, constant: 8),
            colorLabel.centerXAnchor.constraint(equalTo: contentContainer.centerXAnchor),

            findBar.bottomAnchor.constraint(equalTo: counterLabel.topAnchor, constant: -4),
            findBar.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: pad),
            findBar.heightAnchor.constraint(equalToConstant: 22),

            counterLabel.bottomAnchor.constraint(equalTo: visualEffect.bottomAnchor, constant: -pad),
            counterLabel.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: pad),
            counterLabel.trailingAnchor.constraint(equalTo: hintLabel.leadingAnchor, constant: -6),

            hintLabel.centerYAnchor.constraint(equalTo: counterLabel.centerYAnchor),
            hintLabel.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor, constant: -pad),
        ])
        hintLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    private func makeActionButton(_ title: String, _ action: Selector) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.isBordered = false
        b.font = .systemFont(ofSize: 11 * Self.scale())
        b.contentTintColor = .labelColor
        b.setButtonType(.momentaryChange)
        b.focusRingType = .none
        return b
    }

    // MARK: - Show / close

    func show(entry: PopupEntry, nextTo popupFrame: NSRect?, on preferredScreen: NSScreen? = nil, targetApp: NSRunningApplication? = nil) {
        if case .history(let item) = entry,
           item.isEffectivelyMasked(maskPasswords: model.settings.bool(.maskPasswords)) {
            Toast.show(L("Masked items cannot be previewed", "掩码条目无法预览"), on: preferredScreen ?? panel?.screen)
            return
        }
        ensurePanel()
        currentEntry = entry
        pasteTargetApp = targetApp
        translateToken += 1
        ocrToken += 1
        undoStack.removeAll()
        redoStack.removeAll()
        findVisible = false
        findBar.isHidden = true
        findField.stringValue = ""
        replaceField.stringValue = ""

        historyItem = nil
        htmlSource = nil
        switch entry {
        case .history(let item):
            historyItem = item
            currentKind = item.kind
            baseText = item.text ?? ""
            displayText = baseText
            if let htmlData = item.html {
                htmlSource = String(data: htmlData, encoding: .utf8)
            }
        case .snippet(let s):
            currentKind = s.kind
            baseText = s.text
            displayText = baseText
        case .note(let n):
            currentKind = .markdown
            baseText = n.content
            displayText = baseText
        case .stack:
            return
        }

        configureHeader(entry)
        configureActionButtons(entry)
        rebuildChips()
        renderContent()
        updateApplyButtonState()

        position(nextTo: popupFrame, preferredScreen: preferredScreen)
        applyAppearance()
        WindowPrivacy.apply(to: panel)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(textView)
        installMonitor()
    }

    /// Rebuilds the panel so theme, size, compact mode and text scale changes apply immediately.
    func applySettings() {
        guard panel != nil else { return }
        let entry = currentEntry
        let wasVisible = panel.isVisible
        let screen = panel.screen
        let frame = panel.frame
        let targetApp = pasteTargetApp
        if wasVisible {
            panel.orderOut(nil)
            removeMonitor()
        }
        buildPanel()
        applyAppearance()
        if wasVisible, let entry {
            show(entry: entry, nextTo: frame, on: screen, targetApp: targetApp)
        }
    }

    func close() {
        guard let panel, panel.isVisible else { return }
        translateToken += 1
        ocrToken += 1
        panel.orderOut(nil)
        removeMonitor()
        pasteTargetApp = nil
        onClose?()
    }

    func windowDidResignKey(_ notification: Notification) {
        if TestMode.noAutoHide { return }
        // Close when focus moves to another app/window; keep open when returning to the popup.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.panel.isVisible, !self.panel.isKeyWindow else { return }
            if !(NSApp.keyWindow is PopupPanel) {
                let wasVisible = self.panel.isVisible
                self.close()
                if wasVisible { self.onDismissOutside?() }
            }
        }
    }

    private func applyAppearance() {
        switch model.settings.string(.theme) {
        case "light": panel.appearance = NSAppearance(named: .aqua)
        case "dark": panel.appearance = NSAppearance(named: .darkAqua)
        default: panel.appearance = nil
        }
    }

    private func position(nextTo popupFrame: NSRect?, preferredScreen: NSScreen?) {
        let size = panel.frame.size
        var origin: NSPoint
        if let f = popupFrame, let screen = NSScreen.screens.first(where: { $0.frame.contains(NSPoint(x: f.midX, y: f.midY)) }) ?? NSScreen.main {
            let visible = screen.visibleFrame
            if f.maxX + 8 + size.width <= visible.maxX {
                origin = NSPoint(x: f.maxX + 8, y: f.maxY - size.height)
            } else if f.minX - 8 - size.width >= visible.minX {
                origin = NSPoint(x: f.minX - 8 - size.width, y: f.maxY - size.height)
            } else {
                origin = NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2)
            }
        } else {
            // Prefer the explicit screen (capture source), then the screen under the mouse, then main.
            let mouse = NSEvent.mouseLocation
            let screen = preferredScreen?.visibleFrame
                ?? NSScreen.screens.first(where: { $0.frame.contains(mouse) })?.visibleFrame
                ?? NSScreen.main?.visibleFrame
                ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            origin = NSPoint(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2)
        }
        let clamped = ScreenGeometry.clamp(frame: CGRect(origin: origin, size: size),
                                           to: NSScreen.screens.map(\.visibleFrame))
        origin = clamped.origin
        panel.setFrameOrigin(origin)
    }

    // MARK: - Header & buttons

    private func configureHeader(_ entry: PopupEntry) {
        switch entry {
        case .history(let item):
            titleLabel.stringValue = Strings.kindName(item.kind)
            var parts: [String] = []
            if let app = item.sourceAppName { parts.append(app) }
            parts.append(relativeTime(item.lastCopiedAt))
            metaLabel.stringValue = parts.joined(separator: " · ")
        case .snippet(let s):
            titleLabel.stringValue = L("Snippet", "收藏片段")
            metaLabel.stringValue = relativeTime(s.updatedAt)
        case .note(let n):
            titleLabel.stringValue = L("Note", "笔记")
            metaLabel.stringValue = relativeTime(n.updatedAt)
        case .stack:
            titleLabel.stringValue = L("Stack", "Stack")
            metaLabel.stringValue = ""
        }
    }

    private func configureActionButtons(_ entry: PopupEntry) {
        let kind = currentKind
        copyButton.isHidden = false
        pasteButton.isHidden = false
        editButton.isHidden = false
        favoriteButton.isHidden = false
        applyButton.isHidden = true
        translateButton.isHidden = !kind.isTextual
        translateButton.isEnabled = true
        translateButton.title = L("Translate", "翻译")
        editButton.isEnabled = true

        switch entry {
        case .history(let item):
            if kind == .link || kind == .figma {
                openButton.title = L("Open", "打开")
                openButton.isHidden = false
            } else if kind == .command {
                openButton.title = L("Terminal", "终端")
                openButton.isHidden = false
            } else if kind == .email {
                openButton.title = L("Compose", "写邮件")
                openButton.isHidden = false
            } else if let urls = item.fileURLs, !urls.isEmpty {
                openButton.title = L("In Finder", "访达中显示")
                openButton.isHidden = false
            } else {
                openButton.isHidden = true
            }
            favoriteButton.title = L("♡ Favorite", "♡ 收藏")
            applyButton.isHidden = true

        case .snippet, .note:
            openButton.isHidden = true
            favoriteButton.isHidden = true
            applyButton.isHidden = false
        case .stack:
            break
        }

        if kind == .image {
            editButton.title = L("Extract text", "提取文字")
        } else {
            editButton.title = L("Edit", "编辑")
        }
    }

    // MARK: - Chips

    private func rebuildChips() {
        guard currentKind.isTextual else {
            chipsFlow.setItems([])
            chipsHeightConstraint.constant = 20
            return
        }
        let chips = model.chips(for: currentKind)
        var views: [NSView] = []

        if !undoStack.isEmpty || !redoStack.isEmpty {
            if !undoStack.isEmpty {
                let undo = NSButton(title: L("↶ Undo", "↶ 撤销"), target: self, action: #selector(undoClicked))
                undo.isBordered = false
                undo.font = .systemFont(ofSize: 11 * Self.scale())
                undo.contentTintColor = .systemOrange
                undo.setButtonType(.momentaryChange)
                undo.focusRingType = .none
                views.append(undo)
            }
            if !redoStack.isEmpty {
                let redo = NSButton(title: L("↷ Redo", "↷ 重做"), target: self, action: #selector(redoClicked))
                redo.isBordered = false
                redo.font = .systemFont(ofSize: 11 * Self.scale())
                redo.contentTintColor = .systemOrange
                redo.setButtonType(.momentaryChange)
                redo.focusRingType = .none
                views.append(redo)
            }
            let sep = NSTextField(labelWithString: "│")
            sep.textColor = .tertiaryLabelColor
            sep.font = .systemFont(ofSize: 11 * Self.scale())
            views.append(sep)
        }

        for chip in chips {
            let b = NSButton(title: chip.title, target: self, action: #selector(chipClicked(_:)))
            b.isBordered = false
            b.font = .systemFont(ofSize: 11 * Self.scale(), weight: chip.isCustom ? .medium : .regular)
            b.contentTintColor = chip.isCustom ? .systemIndigo : .controlAccentColor
            b.setButtonType(.momentaryChange)
            b.focusRingType = .none
            b.identifier = NSUserInterfaceItemIdentifier(chip.id)
            views.append(b)
        }
        chipsFlow.setItems(views)
        let pad: CGFloat = model.settings.bool(.compactPadding) ? 8 : 12
        let width = max(80, (panel?.frame.width ?? 480) - pad * 2)
        chipsHeightConstraint.constant = chipsFlow.requiredHeight(forWidth: width)
    }

    @objc private func chipClicked(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        let input: String
        if let html = htmlSource, id == "htmlToMarkdown" || id == "stripHTML" {
            input = html
        } else {
            input = displayText
        }
        let transformed = TransformEngine.applyChip(id: id, to: input, custom: model.customTransforms)
        guard transformed != displayText else { return }
        undoStack.append(displayText)
        redoStack.removeAll()
        displayText = transformed
        try? model.storage.incrementStat("transforms")
        renderContent()
        rebuildChips()
        updateApplyButtonState()
    }

    @objc private func undoClicked() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(displayText)
        displayText = prev
        renderContent()
        rebuildChips()
        updateApplyButtonState()
    }

    @objc private func redoClicked() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(displayText)
        displayText = next
        renderContent()
        rebuildChips()
        updateApplyButtonState()
    }

    private func updateApplyButtonState() {
        applyButton.isEnabled = displayText != baseText
    }

    // MARK: - Content rendering

    private func renderContent() {
        let kind = currentKind
        let scale = Self.scale()

        let showImage = kind == .image
        textScroll.isHidden = showImage || kind == .color
        imageView.isHidden = true
        colorSwatch.isHidden = true
        colorLabel.isHidden = true

        imageView.dragSourceURL = nil
        if showImage {
            if let path = historyItem?.imagePath {
                let source = model.storage.imageURL(for: path)
                if let data = try? Data(contentsOf: source), let image = NSImage(data: data) {
                    imageView.image = image
                    imageView.dragSourceURL = source
                    imageView.isHidden = false
                }
            }
        } else if kind == .color {
            let hex = historyItem?.colorHex ?? displayText
            colorSwatch.layer?.backgroundColor = NSColor(hexString: hex)?.cgColor
            colorSwatch.isHidden = false
            colorLabel.stringValue = hex
            colorLabel.isHidden = false
        } else {
            let attributed = SyntaxHighlighter.attributed(text: displayText, kind: kind, fontSize: 13 * scale)
            textView.textStorage?.setAttributedString(attributed)
        }
        updateCounters()
    }

    private func updateCounters() {
        let text = displayText
        let chars = text.count
        let words = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
        let lines = text.isEmpty ? 0 : text.components(separatedBy: "\n").count
        let tokens = Int((Double(chars) / 4.0).rounded(.up))
        counterLabel.stringValue = L("Chars \(chars) · Words \(words) · Lines \(lines) · Tokens \(tokens)",
                                    "字符 \(chars) · 词 \(words) · 行 \(lines) · Tokens \(tokens)")
        if currentKind == .image {
            hintLabel.stringValue = L("Enter paste · ⇧Enter extract text · Esc close", "Enter 粘贴 · ⇧Enter 提取文字 · Esc 关闭")
        } else {
            hintLabel.stringValue = L("Enter paste · ⌘Z undo · ⌥⌘F find · Esc close", "Enter 粘贴 · ⌘Z 撤销 · ⌥⌘F 查找 · Esc 关闭")
        }
    }

    // MARK: - Actions

    @objc private func closeClicked() {
        close()
    }

    @objc private func copyClicked() {
        let pb = NSPasteboard.general
        pb.clearContents()
        if currentKind == .image, let path = historyItem?.imagePath,
           let data = try? Data(contentsOf: model.storage.imageURL(for: path)), let image = NSImage(data: data) {
            pb.writeObjects([image])
        } else {
            pb.setString(displayText, forType: .string)
        }
        pasteEngine.onWritePasteboard?()
    }

    @objc private func pasteClicked() {
        let item: ClipItem
        if let history = historyItem, displayText == baseText {
            item = history
        } else {
            item = ClipItem(kind: currentKind, text: displayText)
        }
        onPasteRequested?(item, false, pasteTargetApp)
    }

    @objc private func openClicked() {
        switch currentKind {
        case .link, .figma:
            if let url = URL(string: displayText) { NSWorkspace.shared.open(url) }
        case .email:
            if let url = URL(string: "mailto:\(displayText)") { NSWorkspace.shared.open(url) }
        case .command:
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(displayText, forType: .string)
            pasteEngine.onWritePasteboard?()
            if let term = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") {
                NSWorkspace.shared.openApplication(at: term, configuration: NSWorkspace.OpenConfiguration()) { _, _ in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                        self?.pasteEngine.sendPasteKeystroke()
                    }
                }
            }
        default:
            if let urls = historyItem?.fileURLs {
                NSWorkspace.shared.activateFileViewerSelecting(urls.map { URL(fileURLWithPath: $0) })
            }
        }
    }

    @objc private func favoriteClicked() {
        if let entry = currentEntry { onAddToFavorites?(entry) }
    }

    @objc private func editClicked() {
        if let historyItem, historyItem.isEffectivelyMasked(maskPasswords: model.settings.bool(.maskPasswords)) {
            Toast.show(L("Masked items cannot be edited as notes", "掩码条目不能编辑为笔记"), on: panel.screen)
            return
        }
        if currentKind == .image {
            performImageOCR(openAsNote: true)
        } else {
            onEditAsNote?(displayText)
        }
    }

    private func performImageOCR(openAsNote: Bool) {
        guard currentKind == .image, let path = historyItem?.imagePath else { return }
        let url = model.storage.imageURL(for: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            Toast.show(L("Image file not found", "找不到图片文件"), on: panel.screen)
            return
        }
        ocrToken += 1
        let token = ocrToken
        editButton.isEnabled = false
        editButton.title = L("Recognizing…", "识别中…")
        ScreenOCR.recognizeImage(at: url.path, languages: model.settings.stringArray(.ocrLanguages)) { [weak self] text in
            guard let self, self.ocrToken == token, self.panel.isVisible else { return }
            self.editButton.isEnabled = true
            self.editButton.title = L("Extract text", "提取文字")
            guard let text else {
                Toast.show(L("Image text recognition failed", "图片文字识别失败"), duration: 2.4, on: self.panel.screen)
                return
            }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                Toast.show(L("No text found in image", "图片中未识别到文字"), duration: 2.4, on: self.panel.screen)
                return
            }
            if openAsNote {
                self.onEditAsNote?(trimmed)
            } else {
                self.onPasteRequested?(ClipItem(kind: .plainText, text: trimmed), true, self.pasteTargetApp)
            }
        }
    }

    @objc private func translateClicked() {
        guard currentKind.isTextual else { return }
        let text = displayText
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        translateToken += 1
        let token = translateToken
        let source = model.settings.string(.translateSource)
        let target = model.settings.string(.translateTarget)
        translateButton.isEnabled = false
        translateButton.title = L("Translating…", "翻译中…")
        Translator.shared.translate(text, source: source, target: target) { [weak self] result in
            guard let self, self.translateToken == token, self.panel.isVisible else { return }
            self.translateButton.isEnabled = true
            self.translateButton.title = L("Translate", "翻译")
            switch result {
            case .success(let translated):
                let cleaned = translated.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !cleaned.isEmpty, cleaned != self.displayText else { return }
                self.undoStack.append(self.displayText)
                self.redoStack.removeAll()
                self.displayText = cleaned
                self.currentKind = ContentClassifier.classifyText(cleaned)
                if let entry = self.currentEntry {
                    self.configureHeader(entry)
                    self.configureActionButtons(entry)
                }
                self.rebuildChips()
                self.renderContent()
                self.updateApplyButtonState()
                try? self.model.storage.incrementStat("transforms")
                Toast.show(L("Translated", "已翻译"), on: self.panel.screen)
            case .failure(let error):
                Toast.show(L("Translation failed: ", "翻译失败：") + error.localizedDescription, duration: 2.8, on: self.panel.screen)
            }
        }
    }

    @objc private func applyClicked() {
        guard let entry = currentEntry, displayText != baseText else { return }
        switch entry {
        case .snippet(var s):
            s.text = displayText
            s.kind = ContentClassifier.classifyText(displayText)
            try? model.storage.updateSnippet(s)
            baseText = displayText
            model.notifyDataChanged()
        case .note(var n):
            n.content = displayText
            n.title = NotesMarkdown.title(from: displayText)
            try? model.storage.updateNote(n)
            baseText = displayText
            model.notifyDataChanged()
        default:
            break
        }
        updateApplyButtonState()
    }

    // MARK: - Find & replace

    private func toggleFindBar() {
        findVisible.toggle()
        findBar.isHidden = !findVisible
        if findVisible {
            if replaceField.stringValue.isEmpty,
               let last = model.settings.defaults.string(forKey: "previewLastReplace") {
                replaceField.stringValue = last
            }
            panel.makeFirstResponder(findField)
        } else {
            panel.makeFirstResponder(textView)
        }
    }

    private func rememberReplacement() {
        model.settings.defaults.set(replaceField.stringValue, forKey: "previewLastReplace")
    }

    @objc private func replaceOneClicked() {
        rememberReplacement()
        let find = findField.stringValue
        guard !find.isEmpty else { return }
        guard let r = displayText.range(of: find, options: [.caseInsensitive]) else { return }
        undoStack.append(displayText)
        redoStack.removeAll()
        displayText.replaceSubrange(r, with: replaceField.stringValue)
        renderContent()
        rebuildChips()
        updateApplyButtonState()
    }

    @objc private func replaceAllClicked() {
        rememberReplacement()
        let find = findField.stringValue
        guard !find.isEmpty else { return }
        var result = ""
        var rest = displayText[...]
        let replacement = replaceField.stringValue
        var changed = false
        while let r = rest.range(of: find, options: [.caseInsensitive]) {
            result += rest[..<r.lowerBound] + replacement
            rest = rest[r.upperBound...]
            changed = true
        }
        if changed {
            result += rest
            undoStack.append(displayText)
            redoStack.removeAll()
            displayText = result
            renderContent()
            rebuildChips()
            updateApplyButtonState()
        }
    }

    // MARK: - Key monitor

    private func installMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isVisible, self.panel.isKeyWindow else { return event }
            return self.handleKey(event) ? nil : event
        }
    }

    private func removeMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = event.keyCode
        let keyChar = (event.charactersIgnoringModifiers ?? "").lowercased()
        let responder = panel.firstResponder as? NSTextView
        let editableField = responder?.isEditable == true

        // While an input method has uncommitted marked text in the find/replace field,
        // let the field editor handle Enter/Esc/arrows/Space itself.
        if let responder, responder.hasMarkedText(), !mods.contains(.command) {
            return false
        }

        if key == 53 { // Esc
            if findVisible { toggleFindBar() } else { close() }
            return true
        }
        if editableField {
            if mods == [.command], keyChar == "f" { toggleFindBar(); return true }
            if mods == [.command, .option], keyChar == "f" { toggleFindBar(); return true }
            if mods == [.command], keyChar == "w" { close(); return true }
            return false
        }
        if mods == [.command] && keyChar == "z" { // ⌘Z
            undoClicked(); return true
        }
        if mods == [.command, .shift] && keyChar == "z" { // ⇧⌘Z
            redoClicked(); return true
        }
        if mods == [.command] && keyChar == "f" { // ⌘F
            toggleFindBar(); return true
        }
        if mods == [.command, .option] && keyChar == "f" { // ⌥⌘F
            toggleFindBar(); return true
        }
        if mods == [.command] && keyChar == "e" { // ⌘E
            editClicked(); return true
        }
        if mods == [.command] && keyChar == "a" { // ⌘A
            textView.selectAll(nil); return true
        }
        if mods == [.command] && keyChar == "c" { // ⌘C
            if currentKind.isTextual, textView.selectedRange().length > 0 {
                textView.copy(nil)
            } else {
                copyClicked()
            }
            return true
        }
        if mods == [.command] && keyChar == "w" { // ⌘W
            close(); return true
        }
        if key == 36 && mods == [.shift] { // ⇧Enter: plain paste, or OCR then paste for images
            if currentKind == .image {
                performImageOCR(openAsNote: false)
            } else if currentKind.isTextual {
                onPasteRequested?(ClipItem(kind: currentKind, text: displayText), true, pasteTargetApp)
            }
            return true
        }
        if key == 36 && mods.isEmpty { // Enter
            pasteClicked(); return true
        }
        return false
    }
}
