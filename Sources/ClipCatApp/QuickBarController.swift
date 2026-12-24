// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore

/// Small always-on-top pill that expands on hover into quick actions.
final class QuickBarPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Background view that supports dragging the bar, hover tracking and the context menu.
final class QuickBarBackgroundView: NSView {
    var onHoverChange: ((Bool) -> Void)?
    var onContextMenu: ((NSEvent) -> Void)?

    private var trackingArea: NSTrackingArea?

    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { onHoverChange?(true) }
    override func mouseExited(with event: NSEvent) { onHoverChange?(false) }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        onContextMenu?(event)
    }
}

/// Button container that lets clicks on empty space fall through to the drag view behind it.
final class QuickBarButtonsView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit is NSButton ? hit : nil
    }
}

final class QuickBarController: NSObject {
    private let settings: SettingsStore
    private var panel: QuickBarPanel!
    private var root: NSView!
    private var effect: NSVisualEffectView!
    private var dragView: QuickBarBackgroundView!
    private var buttonsStack: QuickBarButtonsView!
    private var expandedButtons: [NSButton] = []
    private var collapsedButton: NSButton!
    private var moveObserver: NSObjectProtocol?
    private var collapseTimer: Timer?
    private var revealTimer: Timer?
    private var isExpanded = false
    private var wasEnabled: Bool?
    /// Origin of the collapsed pill before expansion, so clamping the expanded bar near a
    /// screen edge does not permanently shift the collapsed bar after collapse.
    private var collapsedOrigin: NSPoint?

    private let collapsedSize = NSSize(width: 48, height: 44)
    private let expandedSize = NSSize(width: 348, height: 44)

    var onOpenHistory: (() -> Void)?
    var onOpenFavorites: (() -> Void)?
    var onOpenNotes: (() -> Void)?
    var onNewNote: (() -> Void)?
    var onCaptureText: (() -> Void)?
    var onCaptureTranslate: (() -> Void)?
    var onOpenSettings: (() -> Void)?

    init(settings: SettingsStore) {
        self.settings = settings
        super.init()
        build()
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged), name: .clipcatSettingsChanged, object: nil)
        refresh()
    }

    deinit {
        if let moveObserver { NotificationCenter.default.removeObserver(moveObserver) }
    }

    @objc private func settingsChanged() {
        refresh()
    }

    // MARK: - Build

    private func build() {
        panel = QuickBarPanel(contentRect: NSRect(origin: .zero, size: collapsedSize),
                              styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.isMovable = true
        panel.ignoresMouseEvents = false

        root = NSView(frame: NSRect(origin: .zero, size: collapsedSize))
        root.wantsLayer = true
        root.layer?.cornerRadius = 22
        root.layer?.cornerCurve = .continuous
        root.layer?.masksToBounds = true
        panel.contentView = root

        effect = NSVisualEffectView(frame: root.bounds)
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.autoresizingMask = [.width, .height]
        root.addSubview(effect)

        dragView = QuickBarBackgroundView(frame: root.bounds)
        dragView.autoresizingMask = [.width, .height]
        dragView.onHoverChange = { [weak self] inside in
            if inside { self?.expand() } else { self?.scheduleCollapse() }
        }
        dragView.onContextMenu = { [weak self] event in self?.showContextMenu(event) }
        root.addSubview(dragView)

        collapsedButton = makeButton(symbol: "list.clipboard.fill", tooltip: L("SmartPaste clipboard history — hover to expand, drag to move, right-click for options", "SmartPaste 剪贴板历史 —— 悬停展开、拖动移动、右键菜单")) { [weak self] in
            self?.perform { self?.onOpenHistory?() }
        }
        root.addSubview(collapsedButton)

        buttonsStack = QuickBarButtonsView()
        let specs: [(String, String, Selector?)] = [
            ("clock.arrow.circlepath", L("History", "历史"), #selector(historyClicked)),
            ("heart", L("Favorites", "收藏"), #selector(favoritesClicked)),
            ("note.text", L("Notes", "笔记"), #selector(notesClicked)),
            ("square.and.pencil", L("New Note", "新建笔记"), #selector(newNoteClicked)),
            ("text.viewfinder", L("Capture Text", "屏幕取字"), #selector(captureTextClicked)),
            ("character.bubble", L("Capture & Translate", "截图翻译"), #selector(captureTranslateClicked)),
        ]
        for (symbol, tip, sel) in specs {
            let b = makeButton(symbol: symbol, tooltip: tip, target: self, action: sel!)
            expandedButtons.append(b)
            buttonsStack.addSubview(b)
        }
        buttonsStack.isHidden = true
        root.addSubview(buttonsStack)

        moveObserver = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in
            self?.savePosition()
        }
        layoutContents(size: collapsedSize)
    }

    private func makeButton(symbol: String, tooltip: String, target: AnyObject? = nil, action: Selector? = nil, handler: (() -> Void)? = nil) -> NSButton {
        let b = QuickBarButton(title: "", target: target, action: action)
        if let handler {
            b.handler = handler
            b.target = b
            b.action = #selector(QuickBarButton.fire)
        }
        b.isBordered = false
        b.bezelStyle = .regularSquare
        b.imagePosition = .imageOnly
        b.toolTip = tooltip
        b.setButtonType(.momentaryChange)
        b.focusRingType = .none
        b.refusesFirstResponder = true
        var symbolImage = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)
        if symbolImage == nil, symbol == "list.clipboard.fill" {
            symbolImage = NSImage(systemSymbolName: "doc.on.clipboard.fill", accessibilityDescription: tooltip)
                ?? NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: tooltip)
        }
        let img = symbolImage?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 14, weight: .medium))
        img?.isTemplate = true
        b.image = img
        b.contentTintColor = .labelColor
        return b
    }

    private func layoutContents(size: NSSize) {
        root.frame = NSRect(origin: .zero, size: size)
        effect.frame = root.bounds
        dragView.frame = root.bounds
        // Both the collapsed pill and the expanded row are laid out by hand so the
        // icons are centered exactly and no Auto Layout constraints fight the frames.
        collapsedButton.frame = NSRect(x: (size.width - 32) / 2, y: (size.height - 32) / 2, width: 32, height: 32)
        buttonsStack.frame = NSRect(origin: .zero, size: size)
        let count = expandedButtons.count
        if count > 0 {
            let buttonWidth: CGFloat = 40
            let buttonHeight: CGFloat = 32
            let margin: CGFloat = 18
            let slot = (size.width - margin * 2) / CGFloat(count)
            for (index, button) in expandedButtons.enumerated() {
                let centerX = margin + slot * (CGFloat(index) + 0.5)
                button.frame = NSRect(x: centerX - buttonWidth / 2,
                                      y: (size.height - buttonHeight) / 2,
                                      width: buttonWidth, height: buttonHeight)
            }
        }
        root.layer?.cornerRadius = size.height / 2
    }

    /// Button subclass that can also run a closure.
    final class QuickBarButton: NSButton {
        var handler: (() -> Void)?
        override var acceptsFirstResponder: Bool { false }
        @objc func fire() { handler?() }
    }

    // MARK: - Visibility

    func applySettings() {
        refresh()
    }

    func refresh() {
        guard panel != nil else { return }
        let enabled = settings.bool(.showQuickBar)
        if enabled, wasEnabled == false {
            // Re-enabling Quick Bar should show it immediately, even if it was hidden for an hour.
            settings.defaults.set(0.0, forKey: SettingKey.quickBarHiddenUntil.rawValue)
        }
        wasEnabled = enabled
        if !enabled {
            revealTimer?.invalidate()
            revealTimer = nil
            hidePanel()
            return
        }
        let hiddenUntil = settings.defaults.double(forKey: SettingKey.quickBarHiddenUntil.rawValue)
        let now = Date().timeIntervalSince1970
        if hiddenUntil > now {
            hidePanel()
            scheduleReveal(after: hiddenUntil - now)
            return
        }
        revealTimer?.invalidate()
        revealTimer = nil
        WindowPrivacy.apply(to: panel)
        if !panel.isVisible {
            restorePosition()
            panel.orderFrontRegardless()
        }
    }

    /// Hides the panel in its collapsed state so re-showing never restores an expanded row.
    private func hidePanel() {
        collapseTimer?.invalidate()
        collapseTimer = nil
        if isExpanded { collapse() }
        panel.orderOut(nil)
    }

    private func scheduleReveal(after seconds: TimeInterval) {
        revealTimer?.invalidate()
        let timer = Timer(timeInterval: max(0.5, seconds), repeats: false) { [weak self] _ in
            self?.refresh()
        }
        RunLoop.main.add(timer, forMode: .common)
        revealTimer = timer
    }

    private func restorePosition() {
        let storedX = settings.defaults.object(forKey: SettingKey.quickBarX.rawValue) as? Double
        let storedY = settings.defaults.object(forKey: SettingKey.quickBarY.rawValue) as? Double
        let size = panel.frame.size
        let screen = NSScreen.main ?? NSScreen.screens.first!
        var frame: NSRect
        if let storedX, let storedY {
            frame = NSRect(x: storedX, y: storedY, width: size.width, height: size.height)
        } else {
            let v = screen.visibleFrame
            frame = NSRect(x: v.midX - size.width / 2, y: v.maxY - size.height - 10, width: size.width, height: size.height)
        }
        let clamped = ScreenGeometry.clamp(frame: frame, to: NSScreen.screens.map(\.visibleFrame))
        panel.setFrame(clamped, display: false)
        collapsedOrigin = clamped.origin
    }

    private func savePosition() {
        let origin = panel.frame.origin
        if isExpanded { collapsedOrigin = origin }
        settings.defaults.set(Double(origin.x), forKey: SettingKey.quickBarX.rawValue)
        settings.defaults.set(Double(origin.y), forKey: SettingKey.quickBarY.rawValue)
    }

    // MARK: - Expand / collapse

    private func expand() {
        collapseTimer?.invalidate()
        collapseTimer = nil
        guard !isExpanded else { return }
        isExpanded = true
        let old = panel.frame
        collapsedOrigin = old.origin
        let newSize = expandedSize
        var origin = NSPoint(x: old.origin.x, y: old.origin.y)
        // Keep the bar inside the visible frame of the screen it lives on.
        let center = NSPoint(x: old.midX, y: old.midY)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? NSScreen.main ?? NSScreen.screens.first!
        let visible = screen.visibleFrame
        if origin.x + newSize.width > visible.maxX {
            origin.x = visible.maxX - newSize.width
        }
        if origin.x < visible.minX { origin.x = visible.minX }
        origin.y = max(visible.minY, min(origin.y, visible.maxY - newSize.height))
        collapsedButton.isHidden = true
        buttonsStack.isHidden = false
        layoutContents(size: newSize)
        panel.setFrame(NSRect(origin: origin, size: newSize), display: true)
    }

    private func scheduleCollapse() {
        collapseTimer?.invalidate()
        let timer = Timer(timeInterval: 0.22, repeats: false) { [weak self] _ in
            self?.collapse()
        }
        RunLoop.main.add(timer, forMode: .common)
        collapseTimer = timer
    }

    private func collapse() {
        guard isExpanded else { return }
        isExpanded = false
        let old = panel.frame
        var origin = collapsedOrigin ?? old.origin
        let newSize = collapsedSize
        let center = NSPoint(x: origin.x + newSize.width / 2, y: origin.y + newSize.height / 2)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? NSScreen.main ?? NSScreen.screens.first!
        let visible = screen.visibleFrame
        origin.x = max(visible.minX, min(origin.x, visible.maxX - newSize.width))
        origin.y = max(visible.minY, min(origin.y, visible.maxY - newSize.height))
        collapsedOrigin = origin
        buttonsStack.isHidden = true
        collapsedButton.isHidden = false
        layoutContents(size: newSize)
        panel.setFrame(NSRect(origin: origin, size: newSize), display: true)
    }

    private func perform(_ action: @escaping () -> Void) {
        collapse()
        DispatchQueue.main.async { action() }
    }

    // MARK: - Actions

    @objc private func historyClicked() { perform { [weak self] in self?.onOpenHistory?() } }
    @objc private func favoritesClicked() { perform { [weak self] in self?.onOpenFavorites?() } }
    @objc private func notesClicked() { perform { [weak self] in self?.onOpenNotes?() } }
    @objc private func newNoteClicked() { perform { [weak self] in self?.onNewNote?() } }
    @objc private func captureTextClicked() { perform { [weak self] in self?.onCaptureText?() } }
    @objc private func captureTranslateClicked() { perform { [weak self] in self?.onCaptureTranslate?() } }

    private func showContextMenu(_ event: NSEvent) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let hideHour = NSMenuItem(title: L("Hide for 1 hour", "隐藏 1 小时"), action: #selector(hideOneHour), keyEquivalent: "")
        hideHour.target = self
        menu.addItem(hideHour)
        let hide = NSMenuItem(title: L("Close Quick Bar", "关闭悬浮球"), action: #selector(hideQuickBar), keyEquivalent: "")
        hide.target = self
        menu.addItem(hide)
        menu.addItem(.separator())
        let settingsItem = NSMenuItem(title: L("Open Settings…", "打开设置…"), action: #selector(openSettingsItem), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)
        NSMenu.popUpContextMenu(menu, with: event, for: root)
    }

    @objc private func hideOneHour() {
        let until = Date().timeIntervalSince1970 + 3600
        settings.defaults.set(until, forKey: SettingKey.quickBarHiddenUntil.rawValue)
        refresh()
    }

    @objc private func hideQuickBar() {
        settings.defaults.set(0.0, forKey: SettingKey.quickBarHiddenUntil.rawValue)
        settings.set(.showQuickBar, false)
        NotificationCenter.default.post(name: .clipcatSettingsChanged, object: nil)
    }

    @objc private func openSettingsItem() {
        onOpenSettings?()
    }
}
