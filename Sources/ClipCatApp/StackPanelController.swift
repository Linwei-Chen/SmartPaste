// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore

final class StackPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

// MARK: - Row views

final class StackRowView: NSTableCellView {
    private let indexLabel = NSTextField(labelWithString: "")
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "")
    private let thumbView = NSImageView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        indexLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        indexLabel.textColor = .secondaryLabelColor
        indexLabel.alignment = .center
        indexLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(indexLabel)

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleProportionallyDown
        addSubview(iconView)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.lineBreakMode = .byTruncatingTail
        addSubview(titleLabel)

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.alignment = .right
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(statusLabel)

        thumbView.translatesAutoresizingMaskIntoConstraints = false
        thumbView.imageScaling = .scaleProportionallyDown
        thumbView.isHidden = true
        addSubview(thumbView)

        NSLayoutConstraint.activate([
            indexLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            indexLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            indexLabel.widthAnchor.constraint(equalToConstant: 20),

            iconView.leadingAnchor.constraint(equalTo: indexLabel.trailingAnchor, constant: 6),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18),

            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: statusLabel.leadingAnchor, constant: -6),

            statusLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            statusLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            statusLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 48),

            thumbView.trailingAnchor.constraint(equalTo: statusLabel.leadingAnchor, constant: -8),
            thumbView.centerYAnchor.constraint(equalTo: centerYAnchor),
            thumbView.widthAnchor.constraint(equalToConstant: 60),
            thumbView.heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(item: ClipItem, index: Int, isNext: Bool, isDone: Bool, image: NSImage?, scale: CGFloat) {
        indexLabel.stringValue = "\(index + 1)"
        indexLabel.font = .monospacedDigitSystemFont(ofSize: 11 * scale, weight: isNext ? .bold : .regular)
        indexLabel.textColor = isNext ? .controlAccentColor : .secondaryLabelColor
        iconView.image = NSImage(systemSymbolName: item.kind.symbolName, accessibilityDescription: nil)
        iconView.contentTintColor = isNext ? .controlAccentColor : .secondaryLabelColor
        if isNext {
            iconView.isHidden = true
            thumbView.isHidden = true
        } else {
            iconView.isHidden = false
            thumbView.isHidden = true
        }
        if item.kind == .image, let image {
            thumbView.image = image
            thumbView.isHidden = false
            iconView.isHidden = true
        }
        let maskedTitle = item.previewLine(maskPasswords: AppModel.shared.settings.bool(.maskPasswords))
        titleLabel.stringValue = maskedTitle.isEmpty ? Strings.kindName(item.kind) : maskedTitle
        titleLabel.font = .systemFont(ofSize: 12 * scale, weight: isNext ? .semibold : .regular)
        titleLabel.textColor = isDone ? .tertiaryLabelColor : .labelColor
        statusLabel.font = .systemFont(ofSize: 10 * scale)
        if isNext {
            statusLabel.stringValue = L("Next", "下一个")
            statusLabel.textColor = .controlAccentColor
        } else if isDone {
            statusLabel.stringValue = L("Pasted", "已粘贴")
            statusLabel.textColor = .tertiaryLabelColor
        } else {
            statusLabel.stringValue = ""
        }
    }
}

final class StackGridItem: NSCollectionViewItem {
    static let reuseIdentifier = NSUserInterfaceItemIdentifier("StackGridItem")

    private let indexLabel = NSTextField(labelWithString: "")
    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let thumbView = NSImageView()

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 140, height: 96))
        root.wantsLayer = true
        root.layer?.cornerRadius = 8
        root.layer?.masksToBounds = true
        view = root

        indexLabel.translatesAutoresizingMaskIntoConstraints = false
        indexLabel.font = .monospacedDigitSystemFont(ofSize: 10, weight: .bold)
        indexLabel.textColor = .secondaryLabelColor
        root.addSubview(indexLabel)

        iconView.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(iconView)

        thumbView.translatesAutoresizingMaskIntoConstraints = false
        thumbView.imageScaling = .scaleProportionallyUpOrDown
        root.addSubview(thumbView)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 10)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 2
        root.addSubview(titleLabel)

        NSLayoutConstraint.activate([
            indexLabel.topAnchor.constraint(equalTo: root.topAnchor, constant: 5),
            indexLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 6),

            iconView.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: root.centerYAnchor, constant: -6),
            iconView.widthAnchor.constraint(equalToConstant: 26),
            iconView.heightAnchor.constraint(equalToConstant: 26),

            thumbView.topAnchor.constraint(equalTo: root.topAnchor, constant: 4),
            thumbView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 4),
            thumbView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -4),
            thumbView.bottomAnchor.constraint(equalTo: titleLabel.topAnchor, constant: -2),

            titleLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 6),
            titleLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -6),
            titleLabel.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -5),
        ])
    }

    func configure(item: ClipItem, index: Int, isNext: Bool, isDone: Bool, image: NSImage?, isSelected: Bool) {
        indexLabel.stringValue = "\(index + 1)"
        indexLabel.textColor = isNext ? .controlAccentColor : .secondaryLabelColor
        iconView.image = NSImage(systemSymbolName: item.kind.symbolName, accessibilityDescription: nil)
        iconView.contentTintColor = isNext ? .controlAccentColor : .secondaryLabelColor
        if item.kind == .image, let image {
            thumbView.image = image
            thumbView.isHidden = false
            iconView.isHidden = true
        } else {
            thumbView.isHidden = true
            iconView.isHidden = false
        }
        titleLabel.stringValue = item.previewLine(maskPasswords: AppModel.shared.settings.bool(.maskPasswords))
        titleLabel.textColor = isDone ? .tertiaryLabelColor : .labelColor
        view.layer?.backgroundColor = (isNext ? NSColor.controlAccentColor.withAlphaComponent(0.15) : NSColor.clear).cgColor
        view.layer?.borderWidth = isSelected ? 2 : 0
        view.layer?.borderColor = NSColor.controlAccentColor.cgColor
    }
}

// MARK: - Drop view

final class StackDropView: NSView {
    var onDropFiles: (([String]) -> Void)?
    var onDropStrings: (([String]) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL, .string, .png, .tiff])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pb = sender.draggingPasteboard
        // Our own table drags carry .string too; don't treat internal moves as drops.
        if sender.draggingSource != nil { return false }
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            onDropFiles?(urls.map { $0.path })
            return true
        }
        if let strings = pb.readObjects(forClasses: [NSString.self], options: nil) as? [String], !strings.isEmpty {
            onDropStrings?(strings)
            return true
        }
        return false
    }
}

// MARK: - Stack panel controller

final class StackPanelController: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate, NSCollectionViewDataSource, NSCollectionViewDelegate, NSWindowDelegate {

    private let model = AppModel.shared
    private let pasteEngine: PasteEngine

    private var panel: StackPanel!
    private var visualEffect: NSVisualEffectView!
    private var titleLabel: NSTextField!
    private var afterButton: NSButton!
    private var viewButton: NSButton!
    private var saveButton: NSButton!
    private var moreButton: NSButton!
    private var clearButton: NSButton!
    private var closeButton: NSButton!
    private var scrollView: NSScrollView!
    private var tableView: NSTableView!
    private var gridScrollView: NSScrollView!
    private var collectionView: NSCollectionView!
    private var emptyLabel: NSTextField!
    private var footerLabel: NSTextField!
    private var contextMenu: NSMenu!
    private var keyMonitor: Any?

    private var currentStack: StackRecord?
    private var engine = StackEngine()
    private var lastExternalApp: NSRunningApplication?
    private var isGrid = false
    private var gridSelectedIndex = 0
    private var activityToken: NSObjectProtocol?

    /// "cmd" (⌘C/⌘V) or "controlCmd" (⌃⌘C/⌃⌘V).
    var keysMode: String {
        get { model.settings.defaults.string(forKey: "stackKeyMode") ?? "cmd" }
        set { model.settings.defaults.set(newValue, forKey: "stackKeyMode") }
    }

    /// True while the panel is briefly hidden so a paste/after-action key event reaches the target app.
    private var isYieldingPanel = false

    var isOpen: Bool { (panel?.isVisible == true || isYieldingPanel) && currentStack != nil }

    init(pasteEngine: PasteEngine) {
        self.pasteEngine = pasteEngine
        super.init()
        activityToken = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            if app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                self?.lastExternalApp = app
            }
        }
    }

    deinit {
        if let activityToken {
            NSWorkspace.shared.notificationCenter.removeObserver(activityToken)
        }
    }

    private static func scale() -> CGFloat {
        CGFloat(max(100, min(175, AppModel.shared.settings.int(.textSize)))) / 100.0
    }

    // MARK: - Build UI

    private func buildPanel() {
        let settings = model.settings
        let width: CGFloat = 440
        let height: CGFloat = 380
        panel = StackPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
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

        let container = StackDropView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        container.wantsLayer = true
        container.layer?.cornerRadius = settings.bool(.compactCorners) ? 6 : 12
        container.layer?.cornerCurve = .continuous
        container.layer?.masksToBounds = true
        container.onDropFiles = { [weak self] paths in
            guard let self else { return }
            for path in paths {
                let url = URL(fileURLWithPath: path)
                let kind = ContentClassifier.kind(forFileExtension: url.pathExtension.lowercased())
                let item = ClipItem(kind: kind, text: path, fileURLs: [path])
                self.append(item)
            }
            self.toast(L("Added to Stack", "已加入 Stack"))
        }
        container.onDropStrings = { [weak self] strings in
            guard let self else { return }
            for text in strings {
                let item = ClipItem(kind: ContentClassifier.classifyText(text), text: text)
                self.append(item)
            }
            self.toast(L("Added to Stack", "已加入 Stack"))
        }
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

        let pad: CGFloat = 12
        titleLabel = NSTextField(labelWithString: L("Stack", "Stack"))
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 13 * Self.scale(), weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingTail

        afterButton = makeBarButton(title: L("After: —", "后续：—"), action: #selector(afterButtonClicked(_:)))
        viewButton = makeIconButton("square.grid.2x2", #selector(toggleView))
        saveButton = makeBarButton(title: L("Save", "保存"), action: #selector(saveClicked))
        moreButton = makeIconButton("ellipsis.circle", #selector(moreClicked(_:)))
        clearButton = makeIconButton("arrow.counterclockwise", #selector(resetCursorClicked))
        closeButton = makeIconButton("xmark", #selector(closeClicked))

        scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        tableView = NSTableView()
        tableView.headerView = nil
        tableView.backgroundColor = .clear
        tableView.rowHeight = 34
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.selectionHighlightStyle = .regular
        tableView.style = .plain
        tableView.allowsEmptySelection = true
        tableView.allowsMultipleSelection = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(tableDoubleClicked(_:))
        tableView.registerForDraggedTypes([.string])
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("main"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        scrollView.documentView = tableView

        let layout = NSCollectionViewFlowLayout()
        layout.itemSize = NSSize(width: 132, height: 96)
        layout.minimumInteritemSpacing = 8
        layout.minimumLineSpacing = 8
        layout.sectionInset = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        collectionView = NSCollectionView()
        collectionView.collectionViewLayout = layout
        collectionView.backgroundColors = [.clear]
        collectionView.isSelectable = true
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(StackGridItem.self, forItemWithIdentifier: StackGridItem.reuseIdentifier)
        gridScrollView = NSScrollView()
        gridScrollView.translatesAutoresizingMaskIntoConstraints = false
        gridScrollView.drawsBackground = false
        gridScrollView.hasVerticalScroller = true
        gridScrollView.autohidesScrollers = true
        gridScrollView.borderType = .noBorder
        gridScrollView.documentView = collectionView
        gridScrollView.isHidden = true

        emptyLabel = NSTextField(labelWithString: L("Copy something to add it to the Stack", "复制内容即可加入 Stack"))
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.font = .systemFont(ofSize: 12)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center

        footerLabel = NSTextField(labelWithString: "")
        footerLabel.translatesAutoresizingMaskIntoConstraints = false
        footerLabel.font = .systemFont(ofSize: 10 * Self.scale())
        footerLabel.textColor = .secondaryLabelColor
        footerLabel.alignment = .center
        footerLabel.lineBreakMode = .byTruncatingTail

        for v in [titleLabel!, afterButton!, viewButton!, saveButton!, moreButton!, clearButton!, closeButton!, scrollView!, gridScrollView!, emptyLabel!, footerLabel!] {
            visualEffect.addSubview(v)
        }

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: visualEffect.topAnchor, constant: pad),
            titleLabel.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: pad),
            titleLabel.heightAnchor.constraint(equalToConstant: 22),

            closeButton.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor, constant: -pad),
            closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 22),
            moreButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -4),
            moreButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            moreButton.widthAnchor.constraint(equalToConstant: 22),
            clearButton.trailingAnchor.constraint(equalTo: moreButton.leadingAnchor, constant: -4),
            clearButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            clearButton.widthAnchor.constraint(equalToConstant: 22),
            viewButton.trailingAnchor.constraint(equalTo: clearButton.leadingAnchor, constant: -4),
            viewButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            viewButton.widthAnchor.constraint(equalToConstant: 22),
            saveButton.trailingAnchor.constraint(equalTo: viewButton.leadingAnchor, constant: -6),
            saveButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            afterButton.trailingAnchor.constraint(equalTo: saveButton.leadingAnchor, constant: -6),
            afterButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            afterButton.heightAnchor.constraint(equalToConstant: 22),
            afterButton.leadingAnchor.constraint(greaterThanOrEqualTo: titleLabel.trailingAnchor, constant: 8),

            scrollView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
            scrollView.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: footerLabel.topAnchor, constant: -4),

            gridScrollView.topAnchor.constraint(equalTo: scrollView.topAnchor),
            gridScrollView.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            gridScrollView.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
            gridScrollView.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),

            footerLabel.bottomAnchor.constraint(equalTo: visualEffect.bottomAnchor, constant: -pad),
            footerLabel.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: pad),
            footerLabel.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor, constant: -pad),
            footerLabel.heightAnchor.constraint(equalToConstant: 14),
        ])

        contextMenu = NSMenu()
        contextMenu.delegate = self
        tableView.menu = contextMenu
        panel.delegate = self
    }

    private func makeBarButton(title: String, action: Selector) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.translatesAutoresizingMaskIntoConstraints = false
        b.isBordered = false
        b.setButtonType(.momentaryChange)
        b.focusRingType = .none
        b.font = .systemFont(ofSize: 11 * Self.scale())
        b.contentTintColor = .controlAccentColor
        return b
    }

    private func makeIconButton(_ symbol: String, _ action: Selector) -> NSButton {
        let b = NSButton()
        b.translatesAutoresizingMaskIntoConstraints = false
        b.isBordered = false
        b.setButtonType(.momentaryChange)
        b.focusRingType = .none
        b.target = self
        b.action = action
        let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
        b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config)
        b.contentTintColor = .secondaryLabelColor
        return b
    }

    private func toast(_ message: String) {
        Toast.show(message)
    }

    // MARK: - Open / close

    /// Toggle the panel from the global shortcut.
    func toggle() {
        if isOpen {
            close()
        } else {
            openResume()
        }
    }

    func openResume() {
        if let stack = currentStack, (try? model.storage.stack(id: stack.id)) != nil {
            currentStack = try? model.storage.stack(id: stack.id)
            engine.entries = currentStack?.entries ?? []
            if engine.cursor > engine.entries.count { engine.cursor = engine.entries.count }
            if engine.finished { engine.reset() }
        } else if let latest = try? model.storage.stacks().first(where: { !$0.entries.isEmpty }) {
            currentStack = latest
            engine = StackEngine(entries: latest.entries, cursor: 0)
        } else {
            ensureStack()
        }
        showPanel()
    }

    /// Open a specific stack (e.g. from the popup Stacks tab).
    func open(record: StackRecord) {
        let fresh: StackRecord?
        if let stored = try? model.storage.stack(id: record.id) {
            fresh = stored
        } else if record.id == 0 {
            fresh = try? model.storage.createStack(name: record.name, isSaved: record.isSaved, entries: record.entries, afterAction: record.afterAction)
        } else {
            fresh = record
        }
        currentStack = fresh ?? record
        engine = StackEngine(entries: currentStack?.entries ?? [], cursor: 0)
        showPanel()
    }

    private func ensureStack() {
        if currentStack != nil { return }
        if let created = try? model.storage.createStack(name: nil, isSaved: false, entries: [], afterAction: .none) {
            currentStack = created
            engine = StackEngine(entries: [], cursor: 0)
        }
    }

    private func showPanel() {
        guard currentStack != nil else { return }
        if panel == nil { buildPanel() }
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            lastExternalApp = front
        }
        applyTheme()
        WindowPrivacy.apply(to: panel)
        if !panel.setFrameUsingName("ClipCatStackWindow") {
            positionDefault()
        }
        panel.setFrameAutosaveName("ClipCatStackWindow")
        panel.makeKeyAndOrderFront(nil)
        panel.makeKey()
        panel.makeFirstResponder(tableView)
        installMonitor()
        reloadUI()
    }

    private func positionDefault() {
        let size = panel.frame.size
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? NSScreen.screens.first!
        let v = screen.visibleFrame
        let origin = NSPoint(x: v.maxX - size.width - 24, y: v.maxY - size.height - 24)
        panel.setFrameOrigin(origin)
    }

    func close() {
        guard panel != nil else { return }
        isYieldingPanel = false
        panel?.orderOut(nil)
        removeMonitor()
        saveCurrent()
        if let stack = currentStack, stack.entries.isEmpty, !stack.isSaved {
            try? model.storage.deleteStack(id: stack.id)
            currentStack = nil
            engine = StackEngine()
        }
        if NSApp.isActive, let target = lastExternalApp,
           target.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            target.activate(options: [])
        }
        model.notifyDataChanged()
    }

    @objc private func closeClicked() { close() }

    /// Rebuilds the panel so theme, corners and text scale changes apply immediately.
    func applySettings() {
        guard panel != nil else { return }
        let wasVisible = panel.isVisible
        let wasKey = panel.isKeyWindow
        let frame = panel.frame
        if wasVisible {
            panel.orderOut(nil)
            removeMonitor()
        }
        buildPanel()
        panel.setFrame(frame, display: false)
        applyTheme()
        if wasVisible {
            if wasKey {
                panel.makeKeyAndOrderFront(nil)
            } else {
                panel.orderFrontRegardless()
            }
            installMonitor()
            reloadUI()
        }
    }


    private func applyTheme() {
        switch model.settings.string(.theme) {
        case "light": panel.appearance = NSAppearance(named: .aqua)
        case "dark": panel.appearance = NSAppearance(named: .darkAqua)
        default: panel.appearance = nil
        }
    }

    // MARK: - Stack mutations

    private func saveCurrent() {
        guard var stack = currentStack else { return }
        stack.entries = engine.entries
        currentStack = stack
        try? model.storage.updateStack(stack)
        model.notifyDataChanged()
    }

    /// Gives Stack image entries their own blob so history deletion or retention cannot
    /// remove an image that this live or saved Stack still needs.
    private func prepareForStack(_ item: ClipItem, discardOriginalIfUnreferenced: Bool = false) -> ClipItem {
        guard item.kind == .image, let path = item.imagePath,
              let copyPath = model.storage.makeIndependentImageCopy(forStack: path) else { return item }
        if discardOriginalIfUnreferenced {
            model.storage.discardImageIfUnreferenced(path)
        }
        var copy = item
        copy.imagePath = copyPath
        return copy
    }

    /// Adds a clipboard item (from the monitor while open, or manual sources).
    func add(item: ClipItem, fromMonitor: Bool = false) {
        if fromMonitor, item.kind == .image, !model.settings.bool(.collectScreenshotsInStack) { return }
        ensureStack()
        engine.add(prepareForStack(item, discardOriginalIfUnreferenced: fromMonitor))
        saveCurrent()
        if isOpen { reloadUI() }
        NotificationCenter.default.post(name: .clipcatStackChanged, object: nil)
    }

    /// Adds several items at once (e.g. splitting text into cells) and opens the panel.
    func addAndShow(items: [ClipItem]) {
        guard !items.isEmpty else { return }
        ensureStack()
        for item in items { engine.add(prepareForStack(item)) }
        saveCurrent()
        if !isOpen {
            showPanel()
        } else {
            reloadUI()
        }
        toast(L("Split into \(items.count) items", "已拆分为 \(items.count) 项"))
        NotificationCenter.default.post(name: .clipcatStackChanged, object: nil)
    }

    /// Adds via an explicit user action: opens the panel if needed.
    func addAndShow(item: ClipItem) {
        ensureStack()
        engine.add(prepareForStack(item))
        saveCurrent()
        if !isOpen {
            showPanel()
        } else {
            reloadUI()
        }
        toast(L("Added to Stack", "已加入 Stack"))
    }

    private func append(_ item: ClipItem) {
        ensureStack()
        engine.add(prepareForStack(item))
        saveCurrent()
        reloadUI()
    }

    /// Global shortcut handler for plain ⌘V while the Stack is open in ⌘ mode.
    func handleKeyDown(keyCode: UInt32, flags: CGEventFlags, isRepeat: Bool) -> Bool {
        guard isOpen, keysMode == "cmd" else { return false }
        guard keyCode == 9 else { return false } // V
        let allowed: CGEventFlags = [.maskCommand]
        let relevant = flags.intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl])
        guard relevant == allowed else { return false }
        if !isRepeat { pasteNext() }
        return true
    }

    /// Paste from global shortcut (⌃⌘V): pastes next, or opens the panel when closed.
    func pasteFromShortcut() {
        if isOpen {
            pasteNext()
        } else {
            openResume()
        }
    }

    func cycleAfterAction() {
        guard var stack = currentStack else { return }
        stack.afterAction = stack.afterAction.next()
        currentStack = stack
        saveCurrent()
        reloadUI()
        toast(L("After: ", "后续动作：") + Strings.afterActionName(stack.afterAction))
    }

    func toggleKeysMode() {
        keysMode = keysMode == "cmd" ? "controlCmd" : "cmd"
        reloadUI()
        toast(keysMode == "cmd"
              ? L("Stack keys: ⌘C collect · ⌘V paste", "Stack 按键：⌘C 收集 · ⌘V 粘贴")
              : L("Stack keys: ⌃⌘C collect · ⌃⌘V paste", "Stack 按键：⌃⌘C 收集 · ⌃⌘V 粘贴"))
    }

    /// Pastes the next stack item and advances the cursor.
    func pasteNext() {
        guard let item = engine.popNext() else {
            toast(L("Stack is empty", "Stack 已空"))
            return
        }
        let finished = engine.finished
        reloadUI()
        performPaste(item: item)
        if finished && model.settings.bool(.closeStackOnLastPaste) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.close()
            }
        }
    }

    private func paste(at index: Int) {
        guard engine.entries.indices.contains(index) else { return }
        engine.cursor = index
        pasteNext()
    }

    private func performPaste(item: ClipItem) {
        let action = currentStack?.afterAction ?? .none
        let target = externalTargetApp()
        var yieldedKey = false
        if let target, target.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            // The non-activating Stack panel may currently own keyboard focus. Hide it briefly so
            // ⌘V and after-action keys go to the target app, then restore it in a non-key state.
            if panel.isKeyWindow {
                panel.orderOut(nil)
                isYieldingPanel = true
                yieldedKey = true
            }
            target.activate(options: [])
        }
        pasteWhenActive(target: target, item: item, action: action, attempt: 0, yieldedKey: yieldedKey)
    }

    private func pasteWhenActive(target: NSRunningApplication?, item: ClipItem, action: AfterAction, attempt: Int, yieldedKey: Bool) {
        let front = NSWorkspace.shared.frontmostApplication
        let settle = yieldedKey && attempt == 0
        let ready = !settle && (target == nil
            || front?.processIdentifier == target?.processIdentifier
            || attempt >= 15)
        if ready {
            pasteEngine.paste(item: item, plain: false)
            try? model.storage.incrementStat("stackPastes")
            let restore: () -> Void = { [weak self] in
                guard let self, yieldedKey, self.isYieldingPanel else { return }
                self.isYieldingPanel = false
                guard self.currentStack != nil, let panel = self.panel, !panel.isVisible else { return }
                panel.orderFrontRegardless()
            }
            if action != .none {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
                    guard let self else { return }
                    self.pasteEngine.performAfterAction(action)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { restore() }
                }
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { restore() }
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.pasteWhenActive(target: target, item: item, action: action, attempt: attempt + 1, yieldedKey: yieldedKey)
        }
    }

    private func externalTargetApp() -> NSRunningApplication? {
        let front = NSWorkspace.shared.frontmostApplication
        if let front, front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            lastExternalApp = front
            return front
        }
        return lastExternalApp
    }

    // MARK: - UI refresh

    private func reloadUI() {
        let entries = engine.entries
        let title = (currentStack?.name?.isEmpty == false ? currentStack?.name : nil) ?? L("Stack", "Stack")
        titleLabel.stringValue = "\(title) (\(entries.count))"
        let action = currentStack?.afterAction ?? .none
        afterButton.title = L("After: ", "后续：") + Strings.afterActionName(action)
        saveButton.title = (currentStack?.isSaved ?? false) ? L("Saved", "已保存") : L("Save", "保存")
        viewButton.image = NSImage(systemSymbolName: isGrid ? "list.bullet" : "square.grid.2x2", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12, weight: .regular))
        emptyLabel.isHidden = !entries.isEmpty
        scrollView.isHidden = isGrid || entries.isEmpty
        gridScrollView.isHidden = !isGrid || entries.isEmpty
        let keysHint = keysMode == "cmd" ? "⌘C / ⌘V" : "⌃⌘C / ⌃⌘V"
        footerLabel.stringValue = L("\(entries.count) items · \(engine.remaining) left · \(keysHint) · double-click to paste",
                                    "\(entries.count) 项 · 剩余 \(engine.remaining) · \(keysHint) · 双击粘贴")
        gridSelectedIndex = entries.isEmpty ? 0 : min(max(engine.cursor, 0), entries.count - 1)
        tableView.reloadData()
        if !entries.isEmpty, engine.cursor < entries.count, !isGrid {
            tableView.selectRowIndexes(IndexSet(integer: engine.cursor), byExtendingSelection: false)
        }
        collectionView.reloadData()
    }

    @objc private func toggleView() {
        isGrid.toggle()
        if isGrid, !engine.entries.isEmpty {
            gridSelectedIndex = min(max(engine.cursor, 0), engine.entries.count - 1)
        }
        reloadUI()
    }

    @objc private func resetCursorClicked() {
        engine.reset()
        saveCurrent()
        reloadUI()
        toast(L("Stack reset", "已重置 Stack"))
    }

    // MARK: - Save / more menu

    @objc private func saveClicked() {
        guard var stack = currentStack else { return }
        if !stack.isSaved || stack.name == nil {
            guard let name = AlertPrompt.text(title: L("Save Stack", "保存 Stack"),
                                              message: L("Give this stack a name", "为这个 Stack 起个名字"),
                                              placeholder: L("Stack name", "Stack 名称"),
                                              initial: stack.name ?? "",
                                              confirmTitle: L("Save", "保存")) else { return }
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            stack.name = trimmed.isEmpty ? L("Stack", "Stack") : trimmed
            stack.isSaved = true
            stack.entries = engine.entries
            currentStack = stack
            try? model.storage.updateStack(stack)
            model.notifyDataChanged()
            reloadUI()
            toast(L("Saved", "已保存"))
        } else {
            saveCurrent()
            reloadUI()
            toast(L("Saved", "已保存"))
        }
    }

    @objc private func moreClicked(_ sender: NSButton) {
        let menu = NSMenu()
        let add = { (title: String, sel: Selector) -> NSMenuItem in
            let item = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            item.target = self
            return item
        }
        menu.addItem(add(L("Save As…", "另存为…"), #selector(saveAsClicked)))
        if currentStack?.isSaved == true {
            menu.addItem(add(L("Rename…", "重命名…"), #selector(renameStackClicked)))
        }
        menu.addItem(add(L("Reset cursor", "光标归零"), #selector(resetCursorClicked)))
        menu.addItem(add(L("Split table into cells", "拆分表格为单元格"), #selector(splitTableMenuClicked)))
        menu.addItem(.separator())
        if currentStack?.isSaved == true {
            menu.addItem(add(L("Delete saved stack", "删除已保存的 Stack"), #selector(deleteStackClicked)))
        }
        menu.addItem(add(L("Clear entries", "清空列表"), #selector(clearEntriesClicked)))
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func saveAsClicked() {
        guard let name = AlertPrompt.text(title: L("Save Stack As", "另存为"),
                                          message: L("Give this stack a name", "为这个 Stack 起个名字"),
                                          placeholder: L("Stack name", "Stack 名称"),
                                          initial: currentStack?.name ?? "",
                                          confirmTitle: L("Save", "保存")) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmed.isEmpty ? L("Stack", "Stack") : trimmed
        if var created = try? model.storage.createStack(name: title, isSaved: true, entries: engine.entries, afterAction: currentStack?.afterAction ?? .none) {
            created.entries = engine.entries
            currentStack = created
            reloadUI()
            model.notifyDataChanged()
            toast(L("Saved", "已保存"))
        }
    }

    @objc private func renameStackClicked() {
        guard var stack = currentStack else { return }
        guard let name = AlertPrompt.text(title: L("Rename Stack", "重命名 Stack"), message: "",
                                          placeholder: L("Stack name", "Stack 名称"),
                                          initial: stack.name ?? "",
                                          confirmTitle: L("Rename", "重命名")) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        stack.name = trimmed
        currentStack = stack
        saveCurrent()
        reloadUI()
    }

    @objc private func deleteStackClicked() {
        guard let stack = currentStack else { return }
        try? model.storage.deleteStack(id: stack.id)
        currentStack = nil
        engine = StackEngine()
        panel.orderOut(nil)
        removeMonitor()
        model.notifyDataChanged()
        toast(L("Stack deleted", "已删除 Stack"))
    }

    @objc private func clearEntriesClicked() {
        engine = StackEngine()
        saveCurrent()
        reloadUI()
        toast(L("Stack cleared", "已清空 Stack"))
    }

    @objc private func splitTableMenuClicked() {
        let row = isGrid ? gridSelectedIndex : max(0, tableView.selectedRow)
        var targetRow = row
        if !engine.entries.indices.contains(targetRow) {
            // Fall back to the first text entry that contains tabs.
            targetRow = engine.entries.firstIndex(where: {
                ($0.text ?? "").contains("\t") && !$0.isEffectivelyMasked(maskPasswords: model.settings.bool(.maskPasswords))
            }) ?? -1
        }
        guard engine.entries.indices.contains(targetRow) else {
            toast(L("Select a table entry first", "请先选中一条包含制表符的表格内容"))
            return
        }
        splitTable(at: targetRow)
    }

    private func splitTable(at row: Int) {
        guard engine.entries.indices.contains(row) else { return }
        let item = engine.entries[row]
        guard !item.isEffectivelyMasked(maskPasswords: model.settings.bool(.maskPasswords)) else {
            toast(L("Masked entries cannot be split", "已掩码的条目不能拆分"))
            return
        }
        guard let text = item.text, text.contains("\t") else {
            toast(L("This entry has no tab-separated cells", "该条内容没有制表符分隔的单元格"))
            return
        }
        let rows = text.components(separatedBy: "\n").map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
        var cells: [ClipItem] = []
        for line in rows where !line.isEmpty {
            for cell in line.components(separatedBy: "\t") {
                let value = cell.trimmingCharacters(in: .whitespaces)
                guard !value.isEmpty else { continue }
                cells.append(ClipItem(kind: ContentClassifier.classifyText(value), text: value))
            }
        }
        guard cells.count > 1 else {
            toast(L("Nothing to split", "没有可拆分的单元格"))
            return
        }
        engine.entries.remove(at: row)
        engine.entries.insert(contentsOf: cells, at: row)
        if engine.cursor > row { engine.cursor += cells.count - 1 }
        saveCurrent()
        reloadUI()
        toast(L("Split into \(cells.count) cells", "已拆分为 \(cells.count) 个单元格"))
    }

    @objc private func afterButtonClicked(_ sender: NSButton) {
        let menu = NSMenu()
        let actions: [AfterAction] = AfterAction.cycle
        let current = currentStack?.afterAction ?? .none
        for (idx, action) in actions.enumerated() {
            let item = NSMenuItem(title: Strings.afterActionName(action), action: #selector(afterMenuItemClicked(_:)), keyEquivalent: "")
            item.target = self
            item.tag = idx
            item.state = action == current ? .on : .off
            menu.addItem(item)
        }
        if case .custom = current {
            let item = NSMenuItem(title: current.storageValue, action: nil, keyEquivalent: "")
            item.state = .on
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let custom = NSMenuItem(title: L("Custom text…", "自定义文本…"), action: #selector(afterCustomClicked), keyEquivalent: "")
        custom.target = self
        menu.addItem(custom)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func afterMenuItemClicked(_ sender: NSMenuItem) {
        let actions: [AfterAction] = AfterAction.cycle
        guard actions.indices.contains(sender.tag), var stack = currentStack else { return }
        stack.afterAction = actions[sender.tag]
        currentStack = stack
        saveCurrent()
        reloadUI()
    }

    @objc private func afterCustomClicked() {
        guard var stack = currentStack else { return }
        let initial: String
        if case .custom(let text) = stack.afterAction { initial = text } else { initial = "" }
        guard let text = AlertPrompt.text(title: L("Custom after-action text", "自定义后续动作文本"),
                                          message: L("Typed after each paste", "每次粘贴后自动输入"),
                                          placeholder: L("e.g. , or ; or →", "例如 , 或 ; 或 →"),
                                          initial: initial,
                                          confirmTitle: L("Set", "确定")) else { return }
        stack.afterAction = text.isEmpty ? .none : .custom(text)
        currentStack = stack
        saveCurrent()
        reloadUI()
    }

    // MARK: - Table data source / delegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        engine.entries.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard engine.entries.indices.contains(row) else { return nil }
        let id = NSUserInterfaceItemIdentifier("StackRowView")
        let view = (tableView.makeView(withIdentifier: id, owner: self) as? StackRowView) ?? {
            let v = StackRowView(frame: .zero)
            v.identifier = id
            return v
        }()
        let item = engine.entries[row]
        var image: NSImage?
        if item.kind == .image, !item.isEffectivelyMasked(maskPasswords: model.settings.bool(.maskPasswords)),
           let path = item.imagePath,
           let data = try? Data(contentsOf: model.storage.imageURL(for: path)) {
            image = NSImage(data: data)
        }
        view.configure(item: item, index: row, isNext: row == engine.cursor, isDone: row < engine.cursor, image: image, scale: Self.scale())
        return view
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        if engine.entries.indices.contains(row), engine.entries[row].kind == .image {
            return max(34, CGFloat(model.settings.int(.stackImageHeight)) * 0.5 + 16)
        }
        return 34
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard engine.entries.indices.contains(row) else { return nil }
        let item = engine.entries[row]
        if item.isEffectivelyMasked(maskPasswords: model.settings.bool(.maskPasswords)) { return nil }
        let pb = NSPasteboardItem()
        if let text = item.text { pb.setString(text, forType: .string) }
        if let urls = item.fileURLs, let first = urls.first {
            let url = URL(fileURLWithPath: first)
            pb.setString(url.absoluteString, forType: .fileURL)
        }
        if item.kind == .image, let path = item.imagePath,
           let data = try? Data(contentsOf: model.storage.imageURL(for: path)),
           let png = DragTempFiles.pngData(from: data) {
            pb.setData(png, forType: .png)
        }
        return pb
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        guard dropOperation == .above else { return [] }
        return .move
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard let source = info.draggingSource as? NSTableView, source === tableView else { return false }
        let from = tableView.selectedRow
        guard from >= 0 else { return false }
        var to = row
        if from < to { to -= 1 }
        guard engine.entries.indices.contains(from), to >= 0, to < engine.entries.count, from != to else { return false }
        engine.move(from: from, to: to)
        saveCurrent()
        reloadUI()
        return true
    }

    @objc private func tableDoubleClicked(_ sender: Any?) {
        let row = tableView.clickedRow
        guard row >= 0 else { return }
        paste(at: row)
    }

    // MARK: - Collection (grid) data source / delegate

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        engine.entries.count
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt at: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: StackGridItem.reuseIdentifier, for: at)
        guard let gridItem = item as? StackGridItem, engine.entries.indices.contains(at.item) else { return item }
        let entry = engine.entries[at.item]
        var image: NSImage?
        if entry.kind == .image, !entry.isEffectivelyMasked(maskPasswords: model.settings.bool(.maskPasswords)),
           let path = entry.imagePath,
           let data = try? Data(contentsOf: model.storage.imageURL(for: path)) {
            image = NSImage(data: data)
        }
        gridItem.configure(item: entry, index: at.item, isNext: at.item == engine.cursor, isDone: at.item < engine.cursor,
                           image: image, isSelected: at.item == gridSelectedIndex)
        return gridItem
    }

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        guard let idx = indexPaths.first?.item else { return }
        collectionView.deselectItems(at: indexPaths)
        paste(at: idx)
    }

    // MARK: - Context menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let row = tableView.clickedRow
        guard row >= 0, engine.entries.indices.contains(row) else { return }
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        let add: (String, Selector) -> Void = { [weak self] title, sel in
            let item = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        add(L("Paste", "粘贴"), #selector(contextPaste))
        add(L("Move Up", "上移"), #selector(contextMoveUp))
        add(L("Move Down", "下移"), #selector(contextMoveDown))
        if !engine.entries[row].isEffectivelyMasked(maskPasswords: model.settings.bool(.maskPasswords)),
           (engine.entries[row].text ?? "").contains("\t") {
            add(L("Split table into cells", "拆分表格为单元格"), #selector(contextSplitTable))
        }
        menu.addItem(.separator())
        add(L("Reset cursor here", "从这一项开始"), #selector(contextResetHere))
        add(L("Delete", "删除"), #selector(contextDelete))
    }

    private var contextRow: Int { tableView.clickedRow >= 0 ? tableView.clickedRow : tableView.selectedRow }

    @objc private func contextPaste() { paste(at: contextRow) }

    @objc private func contextMoveUp() {
        let row = contextRow
        guard row > 0, engine.entries.indices.contains(row) else { return }
        engine.move(from: row, to: row - 1)
        saveCurrent()
        reloadUI()
    }

    @objc private func contextMoveDown() {
        let row = contextRow
        guard engine.entries.indices.contains(row), row + 1 < engine.entries.count else { return }
        engine.move(from: row, to: row + 1)
        saveCurrent()
        reloadUI()
    }

    @objc private func contextSplitTable() {
        splitTable(at: contextRow)
    }

    @objc private func contextResetHere() {
        let row = contextRow
        guard engine.entries.indices.contains(row) else { return }
        engine.cursor = row
        saveCurrent()
        reloadUI()
    }

    @objc private func contextDelete() {
        let row = contextRow
        guard engine.entries.indices.contains(row) else { return }
        engine.remove(at: row)
        saveCurrent()
        reloadUI()
    }

    // MARK: - Key monitor

    private func installMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isVisible, self.panel.isKeyWindow else { return event }
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let key = event.keyCode
            if key == 53 && mods.isEmpty { // Esc
                self.close()
                return nil
            }
            if mods == [.command] && key == 13 { // ⌘W
                self.close()
                return nil
            }
            if mods.isEmpty && (key == 36 || key == 76) { // Enter — paste selected item
                let row = self.isGrid ? self.gridSelectedIndex : self.tableView.selectedRow
                if row >= 0 { self.paste(at: row) }
                return nil
            }
            if mods.isEmpty && (key == 51 || key == 117) { // Delete — remove selected item
                let row = self.isGrid ? self.gridSelectedIndex : self.tableView.selectedRow
                if row >= 0, self.engine.entries.indices.contains(row) {
                    self.engine.remove(at: row)
                    self.saveCurrent()
                    self.reloadUI()
                }
                return nil
            }
            if mods.isEmpty && key == 125 { // ↓
                if self.isGrid {
                    guard !self.engine.entries.isEmpty else { return nil }
                    self.gridSelectedIndex = min(self.engine.entries.count - 1, self.gridSelectedIndex + 1)
                    self.collectionView.reloadData()
                } else {
                    let row = min(self.engine.entries.count - 1, self.tableView.selectedRow + 1)
                    if row >= 0 { self.tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false) }
                }
                return nil
            }
            if mods.isEmpty && key == 126 { // ↑
                if self.isGrid {
                    guard !self.engine.entries.isEmpty else { return nil }
                    self.gridSelectedIndex = max(0, self.gridSelectedIndex - 1)
                    self.collectionView.reloadData()
                } else {
                    let row = max(0, self.tableView.selectedRow - 1)
                    if self.engine.entries.indices.contains(row) {
                        self.tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
                    }
                }
                return nil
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
}
