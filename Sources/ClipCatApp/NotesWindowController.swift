// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore
import UniformTypeIdentifiers

// MARK: - Markdown live styling

enum NoteMarkdownStyler {

    static func italicFont(ofSize size: CGFloat) -> NSFont {
        let base = NSFont.systemFont(ofSize: size)
        let desc = base.fontDescriptor.withSymbolicTraits(.italic)
        return NSFont(descriptor: desc, size: size) ?? base
    }

    static func baseAttributes(fontSize: CGFloat) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        return [
            .font: NSFont.systemFont(ofSize: fontSize),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph,
        ]
    }

    /// Re-applies Markdown styling to the whole text (small notes) or a paragraph range (large notes).
    static func restyle(textStorage: NSTextStorage, selection: NSRange, fontSize: CGFloat) {
        let full = textStorage.string as NSString
        let total = full.length
        guard total > 0 else { return }
        var range: NSRange
        if total <= 30_000 {
            range = NSRange(location: 0, length: total)
        } else {
            let loc = min(max(0, selection.location), total)
            let len = min(selection.length, total - loc)
            range = full.paragraphRange(for: NSRange(location: loc, length: len))
        }
        textStorage.beginEditing()
        textStorage.setAttributes(baseAttributes(fontSize: fontSize), range: range)
        var loc = range.location
        let end = range.location + range.length
        while loc < end {
            let lineRange = full.lineRange(for: NSRange(location: loc, length: 0))
            let line = full.substring(with: lineRange)
            styleLine(line, at: lineRange.location, storage: textStorage, fontSize: fontSize)
            if lineRange.length == 0 { break }
            loc = lineRange.location + lineRange.length
        }
        textStorage.endEditing()
    }

    private static func styleLine(_ line: String, at base: Int, storage: NSTextStorage, fontSize: CGFloat) {
        let ns = line as NSString
        let lineLen = ns.length
        guard lineLen > 0 else { return }

        // Headings
        if let re = regex("^(#{1,6})\\s+"), let m = re.firstMatch(in: line, options: [], range: NSRange(location: 0, length: lineLen)) {
            let level = min(6, m.range(at: 1).length)
            let sizes: [CGFloat] = [1.75, 1.5, 1.3, 1.15, 1.08, 1.0]
            let font = NSFont.systemFont(ofSize: fontSize * sizes[level - 1], weight: .bold)
            storage.addAttributes([
                .font: font,
                .foregroundColor: NSColor.labelColor,
            ], range: NSRange(location: base, length: lineLen))
            storage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor,
                                 range: NSRange(location: base + m.range(at: 0).location, length: m.range(at: 0).length))
            return
        }

        // Blockquote
        if line.hasPrefix(">") {
            storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: NSRange(location: base, length: lineLen))
        }

        // Checklist / list markers
        if let re = regex("^(\\s*)- \\[([ xX])\\] "), let m = re.firstMatch(in: line, options: [], range: NSRange(location: 0, length: lineLen)) {
            let checkChar = ns.substring(with: m.range(at: 2))
            let checked = checkChar == "x" || checkChar == "X"
            let checkGlobal = NSRange(location: base + m.range(at: 2).location, length: 1)
            storage.addAttribute(.foregroundColor, value: checked ? NSColor.systemGreen : NSColor.tertiaryLabelColor, range: checkGlobal)
            if checked {
                let restStart = base + m.range(at: 0).length
                if restStart < base + lineLen {
                    storage.addAttributes([
                        .foregroundColor: NSColor.secondaryLabelColor,
                        .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                    ], range: NSRange(location: restStart, length: base + lineLen - restStart))
                }
            }
        } else if let re = regex("^(\\s*)([-*+]|\\d+\\.) "), let m = re.firstMatch(in: line, options: [], range: NSRange(location: 0, length: lineLen)) {
            storage.addAttribute(.foregroundColor, value: NSColor.controlAccentColor,
                                 range: NSRange(location: base + m.range(at: 0).location, length: m.range(at: 0).length))
        }

        // Inline styles
        let boldFont = NSFont.systemFont(ofSize: fontSize, weight: .bold)
        let italicFont = italicFont(ofSize: fontSize)
        inline("\\*\\*(.+?)\\*\\*", line: line, base: base, storage: storage, attrs: [.font: boldFont, .foregroundColor: NSColor.labelColor])
        inline("__(.+?)__", line: line, base: base, storage: storage, attrs: [.font: boldFont, .foregroundColor: NSColor.labelColor])
        inline("(?<!\\*)\\*([^*]+)\\*(?!\\*)", line: line, base: base, storage: storage, attrs: [.font: italicFont, .foregroundColor: NSColor.labelColor])
        inline("(?<!_)_([^_]+)_(?!_)", line: line, base: base, storage: storage, attrs: [.font: italicFont, .foregroundColor: NSColor.labelColor])
        inline("~~(.+?)~~", line: line, base: base, storage: storage, attrs: [
            .strikethroughStyle: NSUnderlineStyle.single.rawValue,
            .foregroundColor: NSColor.secondaryLabelColor,
        ])
        inline("==(.+?)==", line: line, base: base, storage: storage, attrs: [
            .backgroundColor: NSColor.systemYellow.withAlphaComponent(0.35),
        ])
        inline("<u>(.+?)</u>", line: line, base: base, storage: storage, attrs: [
            .underlineStyle: NSUnderlineStyle.single.rawValue,
        ])
        inline("`([^`]+)`", line: line, base: base, storage: storage, attrs: [
            .font: NSFont.monospacedSystemFont(ofSize: fontSize * 0.95, weight: .regular),
            .backgroundColor: NSColor.quaternaryLabelColor,
        ])
        inline("\\[([^\\]]+)\\]\\(([^)]+)\\)", line: line, base: base, storage: storage, group: 1, attrs: [
            .foregroundColor: NSColor.linkColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
        ])
        inline("\\[([^\\]]+)\\]\\(([^)]+)\\)", line: line, base: base, storage: storage, group: 2, attrs: [
            .foregroundColor: NSColor.tertiaryLabelColor,
        ])
        inline("(?<![\\w/#])#([\\p{L}\\p{N}_/-]+)", line: line, base: base, storage: storage, attrs: [
            .foregroundColor: NSColor.systemPurple,
        ])
    }

    private static func regex(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: [])
    }

    private static func inline(_ pattern: String, line: String, base: Int, storage: NSTextStorage, group: Int = 1, attrs: [NSAttributedString.Key: Any]) {
        guard let re = regex(pattern) else { return }
        let len = (line as NSString).length
        re.enumerateMatches(in: line, options: [], range: NSRange(location: 0, length: len)) { match, _, _ in
            guard let match else { return }
            let r = match.range(at: group)
            guard r.location != NSNotFound, r.length > 0 else { return }
            storage.addAttributes(attrs, range: NSRange(location: base + r.location, length: r.length))
        }
    }
}

// MARK: - Note text view

final class NoteTextView: NSTextView {
    var onShortcut: ((NSEvent) -> Bool)?
    var onToggleChecklist: ((Int) -> Void)?

    override func mouseDown(with event: NSEvent) {
        if toggleChecklistIfClicked(event) { return }
        super.mouseDown(with: event)
    }

    private func toggleChecklistIfClicked(_ event: NSEvent) -> Bool {
        guard let lm = layoutManager, let tc = textContainer else { return false }
        let ns = string as NSString
        guard ns.length > 0 else { return false }
        let point = convert(event.locationInWindow, from: nil)
        let containerPoint = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        var fraction: CGFloat = 0
        let glyphIndex = lm.glyphIndex(for: containerPoint, in: tc, fractionOfDistanceThroughGlyph: &fraction)
        let charIndex = lm.characterIndexForGlyph(at: glyphIndex)
        let safeIndex = min(charIndex, ns.length - 1)
        let lineRange = ns.lineRange(for: NSRange(location: safeIndex, length: 0))
        let line = ns.substring(with: lineRange)
        guard let re = try? NSRegularExpression(pattern: "^\\s*- \\[[ xX]\\] ") else { return false }
        guard let m = re.firstMatch(in: line, options: [], range: NSRange(location: 0, length: (line as NSString).length)) else { return false }
        let checkboxStart = lineRange.location + m.range.location
        let checkboxEnd = checkboxStart + m.range.length
        guard charIndex >= checkboxStart, charIndex < checkboxEnd else { return false }
        let prefix = ns.substring(to: lineRange.location)
        let lineIndex = prefix.components(separatedBy: "\n").count - 1
        onToggleChecklist?(lineIndex)
        return true
    }

    override func keyDown(with event: NSEvent) {
        if hasMarkedText() {
            super.keyDown(with: event)
            return
        }
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = event.keyCode

        if mods.isEmpty && (key == 36 || key == 76) {
            if handleReturnInList() { return }
            super.keyDown(with: event)
            return
        }
        if key == 48 && (mods.isEmpty || mods == [.shift]) {
            if handleTab(indent: mods.isEmpty) { return }
            super.keyDown(with: event)
            return
        }
        if !mods.isEmpty, onShortcut?(event) == true { return }
        super.keyDown(with: event)
    }

    private static let listPrefixRegex: NSRegularExpression? =
        try? NSRegularExpression(pattern: "^(\\s*)(- \\[[ xX]\\] |- |\\* |\\+ |(\\d+)\\. )(.*)$")

    private func handleReturnInList() -> Bool {
        let ns = string as NSString
        let sel = selectedRange()
        guard sel.length == 0 else { return false }
        let loc = min(sel.location, ns.length)
        let lineRange = ns.lineRange(for: NSRange(location: loc, length: 0))
        var line = ns.substring(with: lineRange)
        if line.hasSuffix("\n") { line.removeLast() }
        guard let re = NoteTextView.listPrefixRegex,
              let m = re.firstMatch(in: line, options: [], range: NSRange(location: 0, length: (line as NSString).length)) else {
            return false
        }
        let lineNS = line as NSString
        let indent = lineNS.substring(with: m.range(at: 1))
        let marker = lineNS.substring(with: m.range(at: 2))
        let rest = lineNS.substring(with: m.range(at: 4))

        if rest.trimmingCharacters(in: .whitespaces).isEmpty {
            // Empty list item — clear the marker and end the list.
            let newLine = indent
            let replaceRange = NSRange(location: lineRange.location, length: lineNS.length)
            insertText(newLine, replacementRange: replaceRange)
            setSelectedRange(NSRange(location: lineRange.location + (newLine as NSString).length, length: 0))
            return true
        }

        var nextMarker = marker
        let numRange = m.range(at: 3)
        if numRange.location != NSNotFound, let n = Int(lineNS.substring(with: numRange)) {
            nextMarker = "\(n + 1). "
        } else if marker.hasPrefix("- [") {
            nextMarker = "- [ ] "
        }
        let insertion = "\n" + indent + nextMarker
        insertText(insertion, replacementRange: sel)
        return true
    }

    /// Handles Tab (indent) and ⇧Tab (outdent) inside the note editor.
    private func handleTab(indent: Bool) -> Bool {
        let ns = string as NSString
        let sel = selectedRange()
        let lineRange = ns.lineRange(for: NSRange(location: min(sel.location, ns.length), length: 0))
        let line = ns.substring(with: lineRange)
        if indent {
            if NoteTextView.listPrefixRegex?.firstMatch(in: line, options: [], range: NSRange(location: 0, length: (line as NSString).length)) != nil {
                insertText("  ", replacementRange: NSRange(location: lineRange.location, length: 0))
                setSelectedRange(NSRange(location: sel.location + 2, length: sel.length))
                return true
            }
            insertText("  ", replacementRange: sel)
            return true
        } else {
            if line.hasPrefix("\t") {
                insertText("", replacementRange: NSRange(location: lineRange.location, length: 1))
                setSelectedRange(NSRange(location: max(lineRange.location, sel.location - 1), length: sel.length))
                return true
            }
            if line.hasPrefix("  ") {
                insertText("", replacementRange: NSRange(location: lineRange.location, length: 2))
                setSelectedRange(NSRange(location: max(lineRange.location, sel.location - 2), length: sel.length))
                return true
            } else if line.hasPrefix(" ") {
                insertText("", replacementRange: NSRange(location: lineRange.location, length: 1))
                setSelectedRange(NSRange(location: max(lineRange.location, sel.location - 1), length: sel.length))
                return true
            }
            return false
        }
    }
}

// MARK: - Note window

final class NoteWindowController: NSWindowController, NSTextViewDelegate, NSWindowDelegate {

    private let model = AppModel.shared
    private var note: Note
    private var isDeleting = false
    private var saveTimer: Timer?
    private var keyMonitor: Any?

    var onClosed: ((Int64) -> Void)?

    private var visualEffect: NSVisualEffectView!
    private var topBar: NSView!
    private var titleLabel: NSTextField!
    private var pinButton: NSButton!
    private var exportButton: NSButton!
    private var collapseButton: NSButton!
    private var translateButton: NSButton!
    private var scrollView: NSScrollView!
    private var textView: NoteTextView!
    private var scrollTrailingConstraint: NSLayoutConstraint!
    private var scrollNarrowTrailingConstraint: NSLayoutConstraint!
    private var translationScroll: NSScrollView!
    private var translationTextView: NSTextView!
    private var translationHeaderBar: NSView!
    private var translationHeaderLabel: NSTextField!
    private var translationDivider: NSView!
    private var translationVisible = false
    private var translationText = ""
    private var translationToken = 0
    private var findBar: NSStackView!
    private var findField: NSSearchField!
    private var replaceField: NSTextField!
    private var footerLabel: NSTextField!

    private var findVisible = false
    private var isCollapsed = false
    private var expandedFrame: NSRect = .zero
    private var pinned = true

    private var fontSize: CGFloat {
        CGFloat(max(100, min(175, model.settings.int(.textSize)))) / 100.0 * 14.0
    }

    init(note: Note) {
        self.note = note
        let panel = NotePanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 420),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.minSize = NSSize(width: 280, height: 200)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        super.init(window: panel)
        panel.delegate = self
        buildUI()
        let restored = panel.setFrameUsingName("ClipCatNoteWindow")
        if !restored || panel.frame.width < 280 {
            panel.setContentSize(NSSize(width: 460, height: 420))
            panel.center()
        } else {
            let clamped = ScreenGeometry.clamp(frame: panel.frame, to: NSScreen.screens.map(\.visibleFrame))
            if clamped != panel.frame {
                panel.setFrame(clamped, display: false)
            }
        }
        panel.setFrameAutosaveName("ClipCatNoteWindow")
        reloadContent()
        applyTheme()
        WindowPrivacy.apply(to: panel)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // MARK: UI

    private func buildUI() {
        guard let window else { return }
        let root = NSView()
        window.contentView = root
        visualEffect = NSVisualEffectView()
        visualEffect.material = .popover
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(visualEffect)
        NSLayoutConstraint.activate([
            visualEffect.topAnchor.constraint(equalTo: root.topAnchor),
            visualEffect.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            visualEffect.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            visualEffect.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])

        topBar = NSView()
        topBar.translatesAutoresizingMaskIntoConstraints = false
        visualEffect.addSubview(topBar)

        titleLabel = NSTextField(labelWithString: "")
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 12)
        titleLabel.textColor = .secondaryLabelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        topBar.addSubview(titleLabel)

        pinButton = makeBarButton("pin.fill", #selector(togglePin))
        exportButton = makeBarButton("square.and.arrow.up", #selector(exportNote))
        collapseButton = makeBarButton("rectangle.compress.vertical", #selector(toggleCollapse))
        translateButton = makeBarButton("character.bubble", #selector(translateTapped))
        topBar.addSubview(pinButton)
        topBar.addSubview(exportButton)
        topBar.addSubview(collapseButton)
        topBar.addSubview(translateButton)

        textView = NoteTextView()
        textView.isRichText = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 12, height: 10)
        textView.textContainer?.widthTracksTextView = true
        textView.delegate = self
        textView.focusRingType = .none

        scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        visualEffect.addSubview(scrollView)

        // Side-by-side translation pane (hidden until ⌘L)
        translationDivider = NSView()
        translationDivider.translatesAutoresizingMaskIntoConstraints = false
        translationDivider.wantsLayer = true
        translationDivider.layer?.backgroundColor = NSColor.separatorColor.cgColor
        translationDivider.isHidden = true
        visualEffect.addSubview(translationDivider)

        translationHeaderBar = NSView()
        translationHeaderBar.translatesAutoresizingMaskIntoConstraints = false
        translationHeaderBar.isHidden = true
        visualEffect.addSubview(translationHeaderBar)

        translationHeaderLabel = NSTextField(labelWithString: L("Translation", "译文"))
        translationHeaderLabel.translatesAutoresizingMaskIntoConstraints = false
        translationHeaderLabel.font = .systemFont(ofSize: 11, weight: .medium)
        translationHeaderLabel.textColor = .secondaryLabelColor
        translationHeaderBar.addSubview(translationHeaderLabel)

        let swapButton = NSButton()
        swapButton.translatesAutoresizingMaskIntoConstraints = false
        swapButton.isBordered = false
        swapButton.setButtonType(.momentaryChange)
        swapButton.focusRingType = .none
        swapButton.target = self
        swapButton.action = #selector(swapTranslation)
        swapButton.image = NSImage(systemSymbolName: "arrow.left.arrow.right", accessibilityDescription: L("Swap", "互换"))
        if let image = swapButton.image {
            swapButton.image = image.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .regular))
        }
        swapButton.contentTintColor = .secondaryLabelColor
        swapButton.toolTip = L("Swap original and translation", "互换原文与译文")
        translationHeaderBar.addSubview(swapButton)

        translationTextView = NSTextView()
        translationTextView.isEditable = false
        translationTextView.isSelectable = true
        translationTextView.drawsBackground = false
        translationTextView.isVerticallyResizable = true
        translationTextView.isHorizontallyResizable = false
        translationTextView.autoresizingMask = [.width]
        translationTextView.textContainerInset = NSSize(width: 12, height: 10)
        translationTextView.textContainer?.widthTracksTextView = true
        translationTextView.font = NSFont.systemFont(ofSize: fontSize)

        translationScroll = NSScrollView()
        translationScroll.translatesAutoresizingMaskIntoConstraints = false
        translationScroll.documentView = translationTextView
        translationScroll.hasVerticalScroller = true
        translationScroll.autohidesScrollers = true
        translationScroll.drawsBackground = false
        translationScroll.borderType = .noBorder
        translationScroll.isHidden = true
        visualEffect.addSubview(translationScroll)

        findField = NSSearchField()
        findField.translatesAutoresizingMaskIntoConstraints = false
        findField.placeholderString = L("Find", "查找")
        findField.font = .systemFont(ofSize: 12)
        replaceField = NSTextField()
        replaceField.translatesAutoresizingMaskIntoConstraints = false
        replaceField.placeholderString = L("Replace with", "替换为")
        replaceField.font = .systemFont(ofSize: 12)
        let replaceButton = NSButton(title: L("Replace", "替换"), target: self, action: #selector(replaceOne))
        replaceButton.bezelStyle = .rounded
        replaceButton.controlSize = .small
        replaceButton.font = .systemFont(ofSize: 11)
        let replaceAllButton = NSButton(title: L("All", "全部"), target: self, action: #selector(replaceAll))
        replaceAllButton.bezelStyle = .rounded
        replaceAllButton.controlSize = .small
        replaceAllButton.font = .systemFont(ofSize: 11)
        findBar = NSStackView(views: [findField, replaceField, replaceButton, replaceAllButton])
        findBar.orientation = .horizontal
        findBar.spacing = 4
        findBar.translatesAutoresizingMaskIntoConstraints = false
        findBar.isHidden = true
        visualEffect.addSubview(findBar)
        findField.widthAnchor.constraint(equalToConstant: 110).isActive = true
        replaceField.widthAnchor.constraint(equalToConstant: 110).isActive = true

        footerLabel = NSTextField(labelWithString: "")
        footerLabel.translatesAutoresizingMaskIntoConstraints = false
        footerLabel.font = .systemFont(ofSize: 10)
        footerLabel.textColor = .tertiaryLabelColor
        visualEffect.addSubview(footerLabel)

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: visualEffect.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 36),

            titleLabel.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 78),
            titleLabel.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),

            collapseButton.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -8),
            collapseButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            collapseButton.widthAnchor.constraint(equalToConstant: 24),
            exportButton.trailingAnchor.constraint(equalTo: collapseButton.leadingAnchor, constant: -2),
            exportButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            exportButton.widthAnchor.constraint(equalToConstant: 24),
            pinButton.trailingAnchor.constraint(equalTo: exportButton.leadingAnchor, constant: -2),
            pinButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            pinButton.widthAnchor.constraint(equalToConstant: 24),
            translateButton.trailingAnchor.constraint(equalTo: pinButton.leadingAnchor, constant: -2),
            translateButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            translateButton.widthAnchor.constraint(equalToConstant: 24),

            scrollView.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: findBar.topAnchor, constant: -2),

            translationDivider.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 6),
            translationDivider.bottomAnchor.constraint(equalTo: findBar.topAnchor, constant: -6),
            translationDivider.centerXAnchor.constraint(equalTo: visualEffect.centerXAnchor),
            translationDivider.widthAnchor.constraint(equalToConstant: 1),

            translationHeaderBar.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            translationHeaderBar.leadingAnchor.constraint(equalTo: visualEffect.centerXAnchor, constant: 2),
            translationHeaderBar.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor, constant: -6),
            translationHeaderBar.heightAnchor.constraint(equalToConstant: 24),
            translationHeaderLabel.leadingAnchor.constraint(equalTo: translationHeaderBar.leadingAnchor, constant: 12),
            translationHeaderLabel.centerYAnchor.constraint(equalTo: translationHeaderBar.centerYAnchor),
            swapButton.trailingAnchor.constraint(equalTo: translationHeaderBar.trailingAnchor, constant: -6),
            swapButton.centerYAnchor.constraint(equalTo: translationHeaderBar.centerYAnchor),
            swapButton.widthAnchor.constraint(equalToConstant: 22),
            swapButton.heightAnchor.constraint(equalToConstant: 20),

            translationScroll.topAnchor.constraint(equalTo: translationHeaderBar.bottomAnchor),
            translationScroll.leadingAnchor.constraint(equalTo: visualEffect.centerXAnchor, constant: 2),
            translationScroll.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor, constant: -6),
            translationScroll.bottomAnchor.constraint(equalTo: findBar.topAnchor, constant: -2),

            findBar.bottomAnchor.constraint(equalTo: footerLabel.topAnchor, constant: -2),
            findBar.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: 12),
            findBar.heightAnchor.constraint(equalToConstant: 24),

            footerLabel.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: 14),
            footerLabel.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor, constant: -14),
            footerLabel.bottomAnchor.constraint(equalTo: visualEffect.bottomAnchor, constant: -8),
            footerLabel.heightAnchor.constraint(equalToConstant: 14),

        ])
        scrollTrailingConstraint = scrollView.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor)
        scrollTrailingConstraint.isActive = true
        scrollNarrowTrailingConstraint = scrollView.trailingAnchor.constraint(equalTo: visualEffect.centerXAnchor, constant: -2)
        scrollNarrowTrailingConstraint.isActive = false
        titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: translateButton.leadingAnchor, constant: -8).isActive = true
        textView.onShortcut = { [weak self] event in self?.handleShortcut(event) ?? false }
        textView.onToggleChecklist = { [weak self] line in self?.toggleChecklist(line: line) }
        updatePinButton()
    }

    private func makeBarButton(_ symbol: String, _ action: Selector) -> NSButton {
        let button = NSButton()
        button.translatesAutoresizingMaskIntoConstraints = false
        button.isBordered = false
        button.setButtonType(.momentaryChange)
        button.focusRingType = .none
        button.target = self
        button.action = action
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        if let image = button.image {
            let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
            button.image = image.withSymbolConfiguration(config)
        }
        button.contentTintColor = .secondaryLabelColor
        return button
    }

    private func applyTheme() {
        switch model.settings.string(.theme) {
        case "light": window?.appearance = NSAppearance(named: .aqua)
        case "dark": window?.appearance = NSAppearance(named: .darkAqua)
        default: window?.appearance = nil
        }
    }

    // MARK: Content & saving

    private func reloadContent() {
        textView.string = note.content
        textView.font = NSFont.systemFont(ofSize: fontSize)
        textView.typingAttributes = NoteMarkdownStyler.baseAttributes(fontSize: fontSize)
        restyleAll()
        updateTitleAndFooter()
    }

    private func restyleAll() {
        guard let storage = textView.textStorage else { return }
        if model.settings.bool(.notesFormatting) {
            NoteMarkdownStyler.restyle(textStorage: storage, selection: textView.selectedRange(), fontSize: fontSize)
        } else if storage.length > 0 {
            storage.beginEditing()
            storage.setAttributes(NoteMarkdownStyler.baseAttributes(fontSize: fontSize),
                                  range: NSRange(location: 0, length: storage.length))
            storage.endEditing()
        }
        textView.font = NSFont.systemFont(ofSize: fontSize)
        textView.typingAttributes = NoteMarkdownStyler.baseAttributes(fontSize: fontSize)
    }

    /// Applies theme and text-scale / formatting setting changes to an open note window.
    func applySettings() {
        applyTheme()
        restyleAll()
        translationTextView?.font = NSFont.systemFont(ofSize: fontSize)
        updateTitleAndFooter()
    }

    private func updateTitleAndFooter() {
        let content = textView.string
        let title = NotesMarkdown.title(from: content)
        let display = title.isEmpty ? L("Untitled note", "无标题笔记") : title
        titleLabel.stringValue = display
        window?.title = display
        footerLabel.stringValue = L("\(content.count) chars · \(NotesMarkdown.lineCount(content)) lines · saved",
                                    "\(content.count) 字符 · \(NotesMarkdown.lineCount(content)) 行 · 已保存")
    }

    func textDidChange(_ notification: Notification) {
        guard !textView.hasMarkedText() else { return }
        restyleAll()
        updateTitleAndFooter()
        scheduleSave()
    }

    private func scheduleSave() {
        saveTimer?.invalidate()
        let timer = Timer(timeInterval: 0.45, repeats: false) { [weak self] _ in
            self?.saveNow()
        }
        RunLoop.main.add(timer, forMode: .common)
        saveTimer = timer
    }

    func saveNow() {
        saveTimer?.invalidate()
        saveTimer = nil
        guard !isDeleting else { return }
        let content = textView.string
        note.content = content
        note.title = NotesMarkdown.title(from: content)
        do {
            try model.storage.updateNote(note)
            note.updatedAt = Date()
            model.notifyDataChanged()
        } catch {
            NSLog("ClipCat: note save failed: %@", String(describing: error))
        }
    }

    // MARK: Window lifecycle

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        installMonitor()
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(textView)
    }

    func windowWillClose(_ notification: Notification) {
        saveNow()
        removeMonitor()
        onClosed?(note.id)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        applyTheme()
    }

    private func installMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = self.window, window.isKeyWindow else { return event }
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            if event.keyCode == 53 {
                if let editor = window.firstResponder as? NSTextView, editor.hasMarkedText() {
                    return event
                }
                if self.findVisible { self.toggleFindBar(); return nil }
            }
            if mods == [.command, .option], event.keyCode == 3 { // ⌥⌘F
                self.toggleFindBar(); return nil
            }
            return event
        }
    }

    private func removeMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    // MARK: Shortcuts & formatting

    private func handleShortcut(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = event.keyCode

        if mods == [.command] {
            switch key {
            case 8: textView.copy(nil); return true
            case 9: textView.paste(nil); return true
            case 0: textView.selectAll(nil); return true
            case 6: textView.undoManager?.undo(); return true
            case 18: applyHeading(level: 1); return true
            case 19: applyHeading(level: 2); return true
            case 20: applyHeading(level: 3); return true
            case 29: applyHeading(level: 0); return true
            case 11: toggleWrap(open: "**", close: "**"); return true
            case 34: toggleWrap(open: "*", close: "*"); return true
            case 32: toggleWrap(open: "<u>", close: "</u>"); return true
            case 14: toggleWrap(open: "`", close: "`"); return true
            case 40: insertLink(); return true
            case 3: toggleFindBar(); return true
            case 37: translateNote(); return true
            case 1: exportNote(); return true
            case 13: window?.performClose(nil); return true
            case 7: textView.cut(nil); return true
            default: return false
            }
        }
        if mods == [.command, .shift] {
            switch key {
            case 6: textView.undoManager?.redo(); return true
            case 7: toggleWrap(open: "~~", close: "~~"); return true
            case 4: toggleWrap(open: "==", close: "=="); return true
            case 28: toggleLinePrefix(.bulleted); return true
            case 26: toggleLinePrefix(.numbered); return true
            case 37: toggleLinePrefix(.checklist); return true
            default: return false
            }
        }
        if mods == [.command, .option] {
            switch key {
            case 3: toggleFindBar(); return true
            case 51: deleteNote(); return true
            default: return false
            }
        }
        return false
    }

    private func replaceRange(_ range: NSRange, with text: String, select: NSRange? = nil) {
        guard textView.shouldChangeText(in: range, replacementString: text) else { return }
        textView.textStorage?.replaceCharacters(in: range, with: text)
        textView.didChangeText()
        if let select {
            textView.setSelectedRange(select)
        }
    }

    private func applyHeading(level: Int) {
        let ns = textView.string as NSString
        let sel = textView.selectedRange()
        let lineRange = ns.lineRange(for: NSRange(location: min(sel.location, ns.length), length: 0))
        var line = ns.substring(with: lineRange)
        let hadNewline = line.hasSuffix("\n")
        if hadNewline { line.removeLast() }
        let stripped = line.replacingOccurrences(of: "^#{1,6}\\s+", with: "", options: .regularExpression)
        let newLine: String
        if level == 0 {
            newLine = stripped
        } else {
            newLine = String(repeating: "#", count: level) + " " + stripped
        }
        let replacement = newLine + (hadNewline ? "\n" : "")
        let targetRange = NSRange(location: lineRange.location, length: (line as NSString).length + (hadNewline ? 1 : 0))
        let newCursor = min(lineRange.location + (newLine as NSString).length, max(0, (ns.length - (hadNewline ? 1 : 0))))
        replaceRange(targetRange, with: replacement, select: NSRange(location: newCursor, length: 0))
    }

    private func toggleWrap(open: String, close: String) {
        let ns = textView.string as NSString
        let sel = textView.selectedRange()
        guard sel.length > 0 else {
            // Empty selection: insert markers and place the cursor between them.
            replaceRange(sel, with: open + close, select: NSRange(location: sel.location + (open as NSString).length, length: 0))
            return
        }
        let inner = ns.substring(with: sel)
        let before = ns.substring(to: sel.location)
        let after = ns.substring(from: sel.location + sel.length)
        if before.hasSuffix(open) && after.hasPrefix(close) {
            let openLen = (open as NSString).length
            let closeLen = (close as NSString).length
            let start = sel.location - openLen
            let fullRange = NSRange(location: start, length: openLen + sel.length + closeLen)
            replaceRange(fullRange, with: inner, select: NSRange(location: start, length: (inner as NSString).length))
        } else if inner.hasPrefix(open) && inner.hasSuffix(close) && (inner as NSString).length >= (open as NSString).length + (close as NSString).length {
            let un = String(inner.dropFirst(open.count).dropLast(close.count))
            replaceRange(sel, with: un, select: NSRange(location: sel.location, length: (un as NSString).length))
        } else {
            replaceRange(sel, with: open + inner + close, select: NSRange(location: sel.location + (open as NSString).length, length: (inner as NSString).length))
        }
    }

    private func insertLink() {
        let sel = textView.selectedRange()
        let ns = textView.string as NSString
        let label = sel.length > 0 ? ns.substring(with: sel) : "link"
        let insertion = "[\(label)](url)"
        let urlStart = sel.location + 1 + (label as NSString).length + 2
        replaceRange(sel, with: insertion, select: NSRange(location: urlStart, length: 3))
    }

    private enum LinePrefixKind { case bulleted, numbered, checklist }

    private func toggleLinePrefix(_ kind: LinePrefixKind) {
        let ns = textView.string as NSString
        let sel = textView.selectedRange()
        let fullLineRange = ns.lineRange(for: sel)
        var lines = ns.substring(with: fullLineRange).components(separatedBy: "\n")
        let endsWithNewline = lines.last == ""
        if endsWithNewline { lines.removeLast() }

        let matchesKind: (String) -> Bool = { line in
            switch kind {
            case .bulleted: return line.range(of: "^\\s*[-*+] (?!\\[)", options: .regularExpression) != nil
            case .numbered: return line.range(of: "^\\s*\\d+\\. ", options: .regularExpression) != nil
            case .checklist: return line.range(of: "^\\s*- \\[[ xX]\\] ", options: .regularExpression) != nil
            }
        }
        let allMatch = lines.allSatisfy { matchesKind($0) && !$0.trimmingCharacters(in: .whitespaces).isEmpty }

        var counter = 1
        var newLines: [String] = []
        for line in lines {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                newLines.append(line)
                continue
            }
            // strip any existing list marker
            let stripped = line.replacingOccurrences(of: "^\\s*(?:[-*+] (?:\\[[ xX]\\] )?|\\d+\\. )", with: "", options: .regularExpression)
            let indent = String(line.prefix { $0 == " " || $0 == "\t" })
            if allMatch {
                newLines.append(indent + stripped)
            } else {
                switch kind {
                case .bulleted: newLines.append(indent + "- " + stripped)
                case .checklist: newLines.append(indent + "- [ ] " + stripped)
                case .numbered:
                    newLines.append(indent + "\(counter). " + stripped)
                    counter += 1
                }
            }
        }
        var newText = newLines.joined(separator: "\n")
        if endsWithNewline { newText += "\n" }
        replaceRange(fullLineRange, with: newText, select: NSRange(location: fullLineRange.location, length: (newText as NSString).length))
    }

    private func toggleChecklist(line lineIndex: Int) {
        let content = textView.string
        let toggled = NotesMarkdown.toggleChecklistLine(in: content, line: lineIndex)
        guard toggled != content else { return }
        // Replace only the marker on the affected line to keep the insertion point and undo small.
        let oldLines = content.components(separatedBy: "\n")
        let newLines = toggled.components(separatedBy: "\n")
        guard oldLines.indices.contains(lineIndex), newLines.indices.contains(lineIndex) else { return }
        let newLine = newLines[lineIndex]
        var offset = 0
        for i in 0..<lineIndex {
            offset += (oldLines[i] as NSString).length + 1
        }
        let ns = content as NSString
        let lineRange = ns.lineRange(for: NSRange(location: min(offset, ns.length), length: 0))
        let replacement = newLine + (ns.substring(with: lineRange).hasSuffix("\n") ? "\n" : "")
        replaceRange(lineRange, with: replacement)
        saveNow()
    }

    // MARK: Find & replace

    private func toggleFindBar() {
        findVisible.toggle()
        findBar.isHidden = !findVisible
        if findVisible {
            if replaceField.stringValue.isEmpty,
               let last = model.settings.defaults.string(forKey: "previewLastReplace") {
                replaceField.stringValue = last
            }
            window?.makeFirstResponder(findField)
        } else {
            window?.makeFirstResponder(textView)
        }
    }

    @objc private func replaceOne() {
        let find = findField.stringValue
        guard !find.isEmpty else { return }
        model.settings.defaults.set(replaceField.stringValue, forKey: "previewLastReplace")
        let ns = textView.string as NSString
        let r = ns.range(of: find, options: [.caseInsensitive])
        guard r.location != NSNotFound else { return }
        replaceRange(r, with: replaceField.stringValue, select: NSRange(location: r.location + (replaceField.stringValue as NSString).length, length: 0))
    }

    @objc private func replaceAll() {
        let find = findField.stringValue
        guard !find.isEmpty else { return }
        model.settings.defaults.set(replaceField.stringValue, forKey: "previewLastReplace")
        let old = textView.string as NSString
        let replacement = replaceField.stringValue
        var result = ""
        var rest = textView.string[...]
        var changed = false
        while let r = rest.range(of: find, options: [.caseInsensitive]) {
            result += rest[..<r.lowerBound] + replacement
            rest = rest[r.upperBound...]
            changed = true
        }
        result += rest
        guard changed else { return }
        replaceRange(NSRange(location: 0, length: old.length), with: result, select: NSRange(location: 0, length: 0))
    }

    // MARK: Actions

    // MARK: - Translation

    @objc private func translateTapped() {
        translateNote()
    }

    private func translateNote() {
        let original = textView.string
        guard !original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        translationToken += 1
        let token = translationToken
        let source = model.settings.string(.translateSource)
        let target = model.settings.string(.translateTarget)
        translateButton.isEnabled = false
        translateButton.contentTintColor = .systemOrange
        Translator.shared.translate(original, source: source, target: target) { [weak self] result in
            guard let self, self.translationToken == token, self.window != nil else { return }
            self.translateButton.isEnabled = true
            self.translateButton.contentTintColor = .secondaryLabelColor
            switch result {
            case .success(let translated):
                let cleaned = translated.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !cleaned.isEmpty else { return }
                self.showTranslationPane(cleaned)
            case .failure(let error):
                Toast.show(L("Translation failed: ", "翻译失败：") + error.localizedDescription, duration: 2.8, on: self.window?.screen)
            }
        }
    }

    private func showTranslationPane(_ translated: String) {
        translationText = translated
        translationTextView.string = translated
        translationTextView.font = NSFont.systemFont(ofSize: fontSize)
        translationHeaderLabel.stringValue = L("Translation", "译文")
        if isCollapsed { toggleCollapse() }
        if let window, window.frame.width < 760 {
            var frame = window.frame
            frame.size.width = 760
            frame = ScreenGeometry.clamp(frame: frame, to: NSScreen.screens.map(\.visibleFrame))
            window.setFrame(frame, display: true, animate: true)
        }
        translationVisible = true
        translationScroll.isHidden = false
        translationHeaderBar.isHidden = false
        translationDivider.isHidden = false
        scrollTrailingConstraint.isActive = false
        scrollNarrowTrailingConstraint.isActive = true
        visualEffect.layoutSubtreeIfNeeded()
    }

    private func hideTranslationPane() {
        translationVisible = false
        translationScroll.isHidden = true
        translationHeaderBar.isHidden = true
        translationDivider.isHidden = true
        scrollNarrowTrailingConstraint.isActive = false
        scrollTrailingConstraint.isActive = true
    }

    @objc private func swapTranslation() {
        guard translationVisible else { return }
        let original = textView.string
        let translated = translationText
        replaceRange(NSRange(location: 0, length: (original as NSString).length), with: translated,
                     select: NSRange(location: 0, length: 0))
        translationText = original
        translationTextView.string = original
        translationTextView.font = NSFont.systemFont(ofSize: fontSize)
        saveNow()
        Toast.show(L("Swapped", "已互换"), on: window?.screen)
    }

    @objc private func togglePin() {
        pinned.toggle()
        window?.level = pinned ? .floating : .normal
        updatePinButton()
    }

    private func updatePinButton() {
        pinButton.image = NSImage(systemSymbolName: pinned ? "pin.fill" : "pin", accessibilityDescription: nil)
        if let image = pinButton.image {
            pinButton.image = image.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12, weight: .regular))
        }
        pinButton.contentTintColor = pinned ? .controlAccentColor : .secondaryLabelColor
    }

    @objc private func toggleCollapse() {
        guard let window else { return }
        if !isCollapsed {
            saveNow()
            expandedFrame = window.frame
            let collapsedHeight: CGFloat = 40
            let collapsedWidth: CGFloat = max(260, window.frame.width * 0.6)
            let newFrame = NSRect(x: window.frame.minX, y: window.frame.maxY - collapsedHeight, width: collapsedWidth, height: collapsedHeight)
            isCollapsed = true
            scrollView.isHidden = true
            translationScroll.isHidden = true
            translationHeaderBar.isHidden = true
            translationDivider.isHidden = true
            findBar.isHidden = true
            footerLabel.isHidden = true
            window.setFrame(newFrame, display: true, animate: true)
            collapseButton.image = NSImage(systemSymbolName: "rectangle.expand.vertical", accessibilityDescription: nil)
        } else {
            isCollapsed = false
            scrollView.isHidden = false
            translationScroll.isHidden = !translationVisible
            translationHeaderBar.isHidden = !translationVisible
            translationDivider.isHidden = !translationVisible
            findBar.isHidden = !findVisible
            footerLabel.isHidden = false
            let frame = expandedFrame.width > 0 ? expandedFrame : NSRect(x: window.frame.minX, y: window.frame.maxY - 420, width: 460, height: 420)
            window.setFrame(frame, display: true, animate: true)
            collapseButton.image = NSImage(systemSymbolName: "rectangle.compress.vertical", accessibilityDescription: nil)
            window.makeFirstResponder(textView)
        }
        if let image = collapseButton.image {
            collapseButton.image = image.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12, weight: .regular))
        }
    }

    @objc private func exportNote() {
        saveNow()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText, .plainText]
        let title = NotesMarkdown.title(from: textView.string)
        let name = title.isEmpty ? "Note" : title.replacingOccurrences(of: "/", with: "-")
        panel.nameFieldStringValue = name + ".md"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try textView.string.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            NSSound.beep()
        }
    }

    private func deleteNote() {
        let alert = NSAlert()
        alert.messageText = L("Delete this note?", "删除这篇笔记？")
        alert.informativeText = L("You can't undo this action.", "此操作无法撤销。")
        alert.addButton(withTitle: L("Delete", "删除"))
        alert.addButton(withTitle: L("Cancel", "取消"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        isDeleting = true
        try? model.storage.deleteNote(id: note.id)
        model.notifyDataChanged()
        window?.close()
    }
}

final class NotePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

// MARK: - Manager

final class NotesManager {
    private let model = AppModel.shared
    private var controllers: [Int64: NoteWindowController] = [:]

    func open(noteID: Int64) {
        if let existing = controllers[noteID] {
            existing.showWindow(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        guard let found = (try? model.storage.note(id: noteID)) ?? nil else { return }
        let controller = NoteWindowController(note: found)
        controller.onClosed = { [weak self] id in self?.controllers.removeValue(forKey: id) }
        controllers[noteID] = controller
        controller.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @discardableResult
    func newNote(text: String = "") -> Note? {
        let title = NotesMarkdown.title(from: text)
        guard let note = try? model.storage.addNote(title: title, content: text) else { return nil }
        try? model.storage.incrementStat("notesCreated")
        model.notifyDataChanged()
        open(noteID: note.id)
        return note
    }

    /// Refreshes theme, formatting and text scale in every open note window.
    func applySettings() {
        for controller in controllers.values {
            controller.applySettings()
        }
    }

    /// Saves and closes all open note windows (used when quitting).
    func saveAll() {
        for controller in controllers.values {
            controller.saveNow()
        }
    }

    /// A visible note window to bring forward when the app is reopened.
    func frontmostNoteWindow() -> NSWindow? {
        controllers.values.compactMap(\.window).first(where: { $0.isVisible })
    }
}
