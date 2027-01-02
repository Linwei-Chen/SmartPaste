// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore

/// One entry shown in the popup list.
enum PopupEntry {
    case history(ClipItem)
    case snippet(Snippet)
    case note(Note)
    case stack(StackRecord)

    var title: String {
        switch self {
        case .history(let item):
            if item.kind == .image { return L("[Image]", "[图片]") }
            if let urls = item.fileURLs, !urls.isEmpty {
                return urls.map { ($0 as NSString).lastPathComponent }.joined(separator: ", ")
            }
            return item.text ?? ""
        case .snippet(let s):
            return s.text
        case .note(let n):
            return NotesMarkdown.title(from: n.content)
        case .stack(let st):
            return st.name ?? L("Stack (\(st.entries.count) items)", "Stack（\(st.entries.count) 项）")
        }
    }

    var clipItem: ClipItem? {
        switch self {
        case .history(let item): return item
        case .snippet(let s): return ClipItem(kind: s.kind, text: s.text)
        case .note(let n): return ClipItem(kind: .markdown, text: n.content)
        case .stack: return nil
        }
    }
}

/// The floating list window (borderless NSPanel).
final class PopupPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        // Let empty background / labels drag the borderless window; controls and list rows keep their behavior.
        if event.type == .leftMouseDown,
           let contentView,
           let hit = contentView.hitTest(event.locationInWindow),
           Self.canStartWindowDrag(from: hit) {
            performDrag(with: event)
            return
        }
        super.sendEvent(event)
    }

    private static func canStartWindowDrag(from hit: NSView) -> Bool {
        var view: NSView? = hit
        while let current = view {
            if current is NSScrollView || current is NSTableView { return false }
            if let control = current as? NSControl {
                if let field = control as? NSTextField, !field.isEditable {
                    // Non-editable labels are draggable background.
                } else {
                    return false
                }
            }
            view = current.superview
        }
        return true
    }
}

final class PopupPanelController: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate, NSMenuDelegate, NSWindowDelegate {

    private static let snippetDragType = NSPasteboard.PasteboardType("app.clipcat.snippet-drag")

    struct Tab {
        enum Kind: Equatable {
            case history
            case folder(Int64)
            case notes
            case stacks
        }
        var kind: Kind
        var title: String
    }

    private let model = AppModel.shared
    private let pasteEngine: PasteEngine

    // Callbacks wired by AppController
    var onOpenPreview: ((PopupEntry) -> Void)?
    var onClosePreview: (() -> Void)?
    var onPreviewIsOpen: (() -> Bool)?
    var onOpenStack: ((StackRecord) -> Void)?
    var onOpenNote: ((Note) -> Void)?
    var onSplitToStack: (([ClipItem]) -> Void)?
    var onOpenSettings: (() -> Void)?

    // UI
    private var panel: PopupPanel!
    private var visualEffect: NSVisualEffectView!
    private var tabStack: NSStackView!
    private var filterStack: NSStackView!
    private var searchField: NSSearchField!
    private var scrollView: NSScrollView!
    private var tableView: NSTableView!
    private var footerLabel: NSTextField!
    private var emptyLabel: NSTextField!
    private var contextMenu: NSMenu!

    // State
    private(set) var isShown = false
    private(set) var holdMode = false
    private var holdMoved = false
    private var pinned = false
    private var previousApp: NSRunningApplication?
    private var lastExternalApp: NSRunningApplication?
    private var keyMonitor: Any?
    private var shiftDown = false
    private var shiftPreviewActive = false

    private var tabs: [Tab] = []
    private var currentTabIndex = 0
    private(set) var entries: [PopupEntry] = []
    private var filtered: [PopupEntry] = []
    private var selectedRow = 0
    private var filterGroup: FilterGroup = .all
    private var query = ""
    private var pendingContextRow = -1
    private var menuItems: [NSMenuItem] = []
    private var globalObserversInstalled = false
    private var hoverTimer: Timer?
    private var moveObserver: NSObjectProtocol?

    init(pasteEngine: PasteEngine) {
        self.pasteEngine = pasteEngine
        super.init()
        installGlobalObserversIfNeeded()
    }

    /// Builds the panel lazily so the app stays lightweight until the popup is first opened.
    private func ensurePanel() {
        if panel == nil { buildPanel() }
    }

    // MARK: - Build UI

    private static func scale() -> CGFloat {
        let pct = AppModel.shared.settings.int(.textSize)
        return CGFloat(max(100, min(175, pct))) / 100.0
    }

    private func buildPanel() {
        let settings = model.settings
        let compact = settings.bool(.compactWindows)
        let scale = Self.scale()
        let growth = 1 + (scale - 1) * 0.4
        let width: CGFloat = (compact ? 480 : 560) * growth
        let height: CGFloat = (compact ? 360 : 440) * growth
        panel = PopupPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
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
        panel.isMovable = true
        panel.animationBehavior = .utilityWindow
        if let moveObserver {
            NotificationCenter.default.removeObserver(moveObserver)
        }
        moveObserver = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in
            guard let self else { return }
            let origin = self.panel.frame.origin
            self.model.settings.defaults.set("\(origin.x),\(origin.y)", forKey: "popupLastPosition")
        }

        // Clip the visual effect inside a rounded container view so the window shadow
        // follows the rounded corners (a layer mask directly on the effect view leaks a square corner).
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

        tabStack = NSStackView()
        tabStack.orientation = .horizontal
        tabStack.spacing = 4
        tabStack.translatesAutoresizingMaskIntoConstraints = false

        filterStack = NSStackView()
        filterStack.orientation = .horizontal
        filterStack.spacing = 2
        filterStack.translatesAutoresizingMaskIntoConstraints = false

        searchField = NSSearchField()
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.font = .systemFont(ofSize: 13 * Self.scale())
        searchField.placeholderString = L("Search clipboard history…", "搜索剪贴板历史…")
        searchField.delegate = self
        searchField.sendsSearchStringImmediately = true
        searchField.sendsWholeSearchString = false

        tableView = NSTableView()
        tableView.headerView = nil
        tableView.rowHeight = 44
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.backgroundColor = .clear
        tableView.selectionHighlightStyle = .regular
        tableView.style = .plain
        tableView.allowsEmptySelection = true
        tableView.allowsMultipleSelection = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(tableClicked(_:))
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("main"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.setDraggingSourceOperationMask(.copy, forLocal: false)
        tableView.setDraggingSourceOperationMask(.move, forLocal: true)
        tableView.registerForDraggedTypes([Self.snippetDragType])

        scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = tableView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        footerLabel = NSTextField(labelWithString: "")
        footerLabel.translatesAutoresizingMaskIntoConstraints = false
        footerLabel.font = .systemFont(ofSize: 10 * Self.scale())
        footerLabel.textColor = .secondaryLabelColor
        footerLabel.alignment = .center
        footerLabel.lineBreakMode = .byTruncatingTail

        emptyLabel = NSTextField(labelWithString: L("History is empty", "还没有记录"))
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.isHidden = true

        visualEffect.addSubview(tabStack)
        visualEffect.addSubview(filterStack)
        visualEffect.addSubview(searchField)
        visualEffect.addSubview(scrollView)
        visualEffect.addSubview(footerLabel)
        visualEffect.addSubview(emptyLabel)

        let pad: CGFloat = (settings.bool(.compactPadding) ? 8 : 12) * (1 + (scale - 1) * 0.5)
        let gap: CGFloat = 6 * (1 + (scale - 1) * 0.5)
        let tabHeight = ceil(24 * scale)
        let filterHeight = ceil(20 * scale)
        let searchHeight = ceil(26 * scale)
        let footerHeight = ceil(16 * scale)
        emptyLabel.font = .systemFont(ofSize: 13 * scale)
        NSLayoutConstraint.activate([
            tabStack.topAnchor.constraint(equalTo: visualEffect.topAnchor, constant: pad),
            tabStack.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: pad),
            tabStack.trailingAnchor.constraint(lessThanOrEqualTo: visualEffect.trailingAnchor, constant: -pad),
            tabStack.heightAnchor.constraint(equalToConstant: tabHeight),

            filterStack.topAnchor.constraint(equalTo: tabStack.bottomAnchor, constant: gap),
            filterStack.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: pad),
            filterStack.trailingAnchor.constraint(lessThanOrEqualTo: visualEffect.trailingAnchor, constant: -pad),
            filterStack.heightAnchor.constraint(equalToConstant: filterHeight),

            searchField.topAnchor.constraint(equalTo: filterStack.bottomAnchor, constant: gap),
            searchField.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: pad),
            searchField.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor, constant: -pad),
            searchField.heightAnchor.constraint(equalToConstant: searchHeight),

            scrollView.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: gap),
            scrollView.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: footerLabel.topAnchor, constant: -4),

            footerLabel.bottomAnchor.constraint(equalTo: visualEffect.bottomAnchor, constant: -pad),
            footerLabel.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: pad),
            footerLabel.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor, constant: -pad),
            footerLabel.heightAnchor.constraint(equalToConstant: footerHeight),

            emptyLabel.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
        ])

        contextMenu = NSMenu()
        contextMenu.delegate = self
        tableView.menu = contextMenu
        panel.delegate = self

    }

    private func installGlobalObserversIfNeeded() {
        guard !globalObserversInstalled else { return }
        globalObserversInstalled = true
        NotificationCenter.default.addObserver(self, selector: #selector(dataChanged), name: .clipcatDataChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appResignedActive), name: NSApplication.didResignActiveNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            if app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                self?.lastExternalApp = app
            }
        }
    }

    @objc private func appResignedActive() {
        if TestMode.noAutoHide { return }
        if isShown && !pinned && !holdMode {
            hide()
        }
    }

    // MARK: - NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        if TestMode.noAutoHide { return }
        // Clicking another app / window dismisses the popup unless pinned or in a hold gesture.
        guard isShown && !pinned && !holdMode && onPreviewIsOpen?() != true else { return }
        // Keep the popup while a modal alert / panel (new folder, rename, save…) is showing.
        if NSApp.modalWindow != nil { return }
        hide()
    }

    @objc private func dataChanged() {
        if isShown {
            refreshTabs()
            reloadEntries(keepSelection: true)
        }
    }

    // MARK: - Tabs & filters

    private func refreshTabs() {
        let settings = model.settings
        let hideEmpty = settings.bool(.hideEmptyFolders)
        let previousKind = currentTab?.kind
        var result: [Tab] = [Tab(kind: .history, title: L("History", "历史"))]
        if let folders = try? model.storage.folders() {
            for folder in folders {
                if folder.kind == "favorites" {
                    let count = (try? model.storage.snippetCount(folderID: folder.id)) ?? 0
                    if hideEmpty && count == 0 { continue }
                    result.append(Tab(kind: .folder(folder.id), title: L("Favorites", "收藏")))
                } else {
                    let count = (try? model.storage.snippetCount(folderID: folder.id)) ?? 0
                    if hideEmpty && count == 0 { continue }
                    result.append(Tab(kind: .folder(folder.id), title: folder.name))
                }
            }
        }
        let noteCount = (try? model.storage.notes().count) ?? 0
        if !(hideEmpty && noteCount == 0) {
            result.append(Tab(kind: .notes, title: L("Notes", "笔记")))
        }
        let stackCount = ((try? model.storage.stacks()) ?? []).filter { !$0.entries.isEmpty }.count
        if !(hideEmpty && stackCount == 0) {
            result.append(Tab(kind: .stacks, title: L("Stacks", "Stack")))
        }
        tabs = result
        if let previousKind, let idx = tabs.firstIndex(where: { $0.kind == previousKind }) {
            currentTabIndex = idx
        }
        if currentTabIndex >= tabs.count { currentTabIndex = 0 }
        rebuildTabButtons()
        rebuildFilterButtons()
    }

    private func rebuildTabButtons() {
        for v in tabStack.arrangedSubviews { tabStack.removeArrangedSubview(v); v.removeFromSuperview() }
        for (index, tab) in tabs.enumerated() {
            let button = RightClickButton(title: tab.title, target: self, action: #selector(tabClicked(_:)))
            button.isBordered = false
            button.tag = index
            button.font = .systemFont(ofSize: 12 * Self.scale(), weight: index == currentTabIndex ? .semibold : .regular)
            button.contentTintColor = index == currentTabIndex ? .controlAccentColor : .secondaryLabelColor
            button.setButtonType(.momentaryChange)
            button.focusRingType = .none
            if case .folder = tab.kind {
                button.onRightClick = { [weak self, weak button] in
                    guard let self, let button else { return }
                    self.showFolderMenu(tab: tab, from: button)
                }
            } else if case .notes = tab.kind {
                button.onRightClick = { [weak self, weak button] in
                    guard let self, let button else { return }
                    self.showNotesOrderMenu(from: button)
                }
            }
            tabStack.addArrangedSubview(button)
        }
        let add = RightClickButton(title: "+", target: self, action: #selector(newFolderClicked))
        add.isBordered = false
        add.font = .systemFont(ofSize: 13 * Self.scale(), weight: .regular)
        add.contentTintColor = .secondaryLabelColor
        add.toolTip = L("New folder", "新建文件夹")
        add.setButtonType(.momentaryChange)
        add.focusRingType = .none
        tabStack.addArrangedSubview(add)
    }

    private func rebuildFilterButtons() {
        for v in filterStack.arrangedSubviews { filterStack.removeArrangedSubview(v); v.removeFromSuperview() }
        for (index, group) in FilterGroup.allCases.enumerated() {
            let button = NSButton(title: Strings.filterName(group), target: self, action: #selector(filterClicked(_:)))
            button.isBordered = false
            button.tag = index
            button.font = .systemFont(ofSize: 10.5 * Self.scale(), weight: group == filterGroup ? .semibold : .regular)
            button.contentTintColor = group == filterGroup ? .controlAccentColor : .tertiaryLabelColor
            button.setButtonType(.momentaryChange)
            filterStack.addArrangedSubview(button)
        }
    }

    @objc private func tabClicked(_ sender: NSButton) {
        selectTab(at: sender.tag)
    }

    @objc private func filterClicked(_ sender: NSButton) {
        let groups = FilterGroup.allCases
        guard groups.indices.contains(sender.tag) else { return }
        filterGroup = groups[sender.tag]
        rebuildFilterButtons()
        reloadEntries()
    }

    // MARK: - Loading entries

    private var currentTab: Tab? {
        tabs.indices.contains(currentTabIndex) ? tabs[currentTabIndex] : nil
    }

    private func tabStorageKey(_ kind: Tab.Kind) -> String {
        switch kind {
        case .history: return "history"
        case .folder(let id): return "folder:\(id)"
        case .notes: return "notes"
        case .stacks: return "stacks"
        }
    }

    private func kindFromStorage(_ value: String) -> Tab.Kind? {
        if value == "history" { return .history }
        if value == "notes" { return .notes }
        if value == "stacks" { return .stacks }
        if value.hasPrefix("folder:"), let id = Int64(value.dropFirst(7)) { return .folder(id) }
        return nil
    }

    private func rememberCurrentTab() {
        guard let tab = currentTab else { return }
        model.settings.set(.popupLastTab, tabStorageKey(tab.kind))
    }

    /// Selects a tab, refreshes its content and remembers it for the “last used page” option.
    private func selectTab(at index: Int) {
        guard tabs.indices.contains(index) else { return }
        currentTabIndex = index
        filterGroup = .all
        rebuildTabButtons()
        rebuildFilterButtons()
        reloadEntries()
        rememberCurrentTab()
    }

    private func searchMode() -> SearchMode {
        SearchMode(rawValue: model.settings.string(.searchMode)) ?? .mixed
    }

    private func matches(_ fields: [String]) -> Bool {
        SearchEngine.matches(query: query, fields: fields, mode: searchMode())
    }

    private func cancelHoverTimer() {
        hoverTimer?.invalidate()
        hoverTimer = nil
    }

    private func rowHover(row: Int, inside: Bool) {
        cancelHoverTimer()
        guard inside, isShown, !holdMode, model.settings.bool(.previewHoverOpen) else { return }
        guard onPreviewIsOpen?() != true else { return }
        guard filtered.indices.contains(row), case .history(let item) = filtered[row],
              !item.isEffectivelyMasked(maskPasswords: model.settings.bool(.maskPasswords)) else { return }
        let delay = max(0.05, Double(model.settings.int(.previewDelay)))
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            guard let self, self.isShown, self.filtered.indices.contains(row), self.onPreviewIsOpen?() != true,
                  case .history(let item) = self.filtered[row],
                  !item.isEffectivelyMasked(maskPasswords: self.model.settings.bool(.maskPasswords)) else { return }
            self.selectRow(row)
            self.openPreviewForSelected()
        }
        RunLoop.main.add(timer, forMode: .common)
        hoverTimer = timer
    }

    func reloadEntries(keepSelection: Bool = false) {
        cancelHoverTimer()
        let previousID = keepSelection ? selectedEntry.map { "\($0)" } : nil
        guard let tab = currentTab else {
            entries = []
            filtered = []
            tableView.reloadData()
            return
        }
        switch tab.kind {
        case .history: searchField.placeholderString = L("Search clipboard history…", "搜索剪贴板历史…")
        case .folder: searchField.placeholderString = L("Search snippets…", "搜索片段…")
        case .notes: searchField.placeholderString = L("Search notes…", "搜索笔记…")
        case .stacks: searchField.placeholderString = L("Search stacks…", "搜索 Stack…")
        }
        let scale = Self.scale()
        _ = scale
        switch tab.kind {
        case .history:
            let limit = max(1, model.settings.int(.quickAccessSize))
            let items = (try? model.storage.items(limit: limit)) ?? []
            entries = items
                .filter { filterGroup.matches(kind: $0.kind) }
                .filter { item in
                    if query.isEmpty { return true }
                    var fields: [String] = []
                    if let t = item.text { fields.append(t) }
                    if let o = item.originalText { fields.append(o) }
                    if let ocr = item.ocrText { fields.append(ocr) }
                    if let urls = item.fileURLs { fields.append(contentsOf: urls.map { ($0 as NSString).lastPathComponent }) }
                    if let app = item.sourceAppName { fields.append(app) }
                    return matches(fields)
                }
                .map { PopupEntry.history($0) }

        case .folder(let id):
            let snippets = (try? model.storage.snippets(folderID: id)) ?? []
            entries = snippets
                .filter { query.isEmpty || matches([$0.name ?? "", $0.text]) }
                .map { PopupEntry.snippet($0) }

        case .notes:
            let notes = (try? model.storage.notes(orderByRecent: model.settings.string(.notesOrder) == "recent")) ?? []
            entries = notes
                .filter { query.isEmpty || matches([$0.title, $0.content]) }
                .map { PopupEntry.note($0) }

        case .stacks:
            let stacks = ((try? model.storage.stacks()) ?? []).filter { !$0.entries.isEmpty }
            entries = stacks
                .filter { query.isEmpty || matches([$0.name ?? ""]) }
                .map { PopupEntry.stack($0) }
        }
        filtered = entries

        tableView.reloadData()
        if filtered.isEmpty {
            selectedRow = -1
            emptyLabel.isHidden = false
            emptyLabel.stringValue = query.isEmpty ? emptyStateTitle(for: tab) : L("No matches found", "没有匹配的结果")
        } else {
            emptyLabel.isHidden = true
            let row = keepSelection ? (filtered.firstIndex(where: { "\($0)" == previousID }) ?? 0) : 0
            selectRow(row)
        }
        updateFooter()
    }

    private func emptyStateTitle(for tab: Tab) -> String {
        switch tab.kind {
        case .history: return L("History is empty", "还没有剪贴板记录")
        case .folder: return L("No favorites yet", "还没有收藏或片段")
        case .notes: return L("No notes yet", "还没有笔记")
        case .stacks: return L("No stacks yet", "还没有 Stack")
        }
    }

    private var selectedEntry: PopupEntry? {
        filtered.indices.contains(selectedRow) ? filtered[selectedRow] : nil
    }

    private func selectRow(_ row: Int) {
        guard !filtered.isEmpty else { selectedRow = -1; return }
        selectedRow = max(0, min(filtered.count - 1, row))
        tableView.selectRowIndexes(IndexSet(integer: selectedRow), byExtendingSelection: false)
        tableView.scrollRowToVisible(selectedRow)
    }

    private func moveSelection(by delta: Int) {
        guard !filtered.isEmpty else { return }
        var row = selectedRow + delta
        if row < 0 { row = filtered.count - 1 }
        if row >= filtered.count { row = 0 }
        selectRow(row)
    }

    private func updateFooter() {
        if holdMode {
            footerLabel.stringValue = L("V / ↑↓ choose · release to paste · Esc cancel", "V / ↑↓ 选择 · 松开粘贴 · Esc 取消")
        } else if currentTab?.kind == .notes {
            footerLabel.stringValue = L("Type to search · ↑↓ move · Enter open note · ⇧Enter paste plain · Esc close",
                                        "输入搜索 · ↑↓ 移动 · Enter 打开笔记 · ⇧回车粘贴内容 · Esc 关闭")
        } else {
            footerLabel.stringValue = L("Type to search · ↑↓ move · Enter paste · ⇧Enter plain · Shift preview · Esc close",
                                        "输入搜索 · ↑↓ 移动 · Enter 粘贴 · ⇧Enter 纯文本 · Shift 预览 · Esc 关闭")
        }
    }

    // MARK: - Show / hide

    func show(tab tabKind: Tab.Kind? = nil, hold: Bool = false, activate: Bool = true) {
        ensurePanel()
        refreshTabs()
        let requestedKind: Tab.Kind
        if let tabKind {
            requestedKind = tabKind
        } else if model.settings.string(.popupInitialTab) == "last",
                  let last = kindFromStorage(model.settings.string(.popupLastTab)) {
            requestedKind = last
        } else {
            requestedKind = .history
        }
        if let idx = tabs.firstIndex(where: { $0.kind == requestedKind }) {
            currentTabIndex = idx
        } else {
            currentTabIndex = 0
        }
        rebuildTabButtons()
        rememberCurrentTab()
        if !isShown {
            previousApp = NSWorkspace.shared.frontmostApplication
        }
        holdMode = hold
        holdMoved = false
        pinned = false
        filterGroup = .all
        query = ""
        searchField.stringValue = ""
        rebuildFilterButtons()
        reloadEntries()
        applyAppearance()
        WindowPrivacy.apply(to: panel)
        positionPanel()
        isShown = true
        installMonitor()
        if hold {
            panel.orderFrontRegardless()
        } else {
            if activate {
                // Nonactivating panel: become key and take keyboard input without activating
                // the accessory app, so the previous app and the menu bar stay responsive.
                panel.makeKeyAndOrderFront(nil)
                panel.makeFirstResponder(searchField)
            } else {
                panel.orderFrontRegardless()
            }
        }
        updateFooter()
    }

    func hide() {
        guard isShown || (panel?.isVisible ?? false) else { return }
        isShown = false
        holdMode = false
        pinned = false
        shiftPreviewActive = false
        cancelHoverTimer()
        if onPreviewIsOpen?() == true { onClosePreview?() }
        panel?.orderOut(nil)
        removeMonitor()
        if let previousApp, NSApp.isActive {
            previousApp.activate(options: [])
        }
    }

    private func applyAppearance() {
        let theme = model.settings.string(.theme)
        switch theme {
        case "light": panel.appearance = NSAppearance(named: .aqua)
        case "dark": panel.appearance = NSAppearance(named: .darkAqua)
        default: panel.appearance = nil
        }
    }

    /// Rebuilds the panel so size, compact mode, text scale, theme and corner changes apply immediately.
    func applySettings() {
        guard panel != nil else { return }
        let wasShown = isShown
        let wasKey = panel.isKeyWindow
        let oldFrame = panel.frame
        if wasShown { removeMonitor() }
        buildPanel()
        applyAppearance()
        if wasShown {
            searchField.stringValue = query
            refreshTabs()
            rebuildTabButtons()
            rebuildFilterButtons()
            let size = panel.frame.size
            let screen = NSScreen.screens.first(where: { $0.frame.contains(NSPoint(x: oldFrame.midX, y: oldFrame.midY)) })
                ?? NSScreen.main ?? NSScreen.screens.first!
            let visible = screen.visibleFrame
            let x = max(visible.minX, min(oldFrame.origin.x, visible.maxX - size.width))
            let y = max(visible.minY, min(oldFrame.origin.y, visible.maxY - size.height))
            panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: false)
            if wasKey {
                panel.makeKeyAndOrderFront(nil)
                panel.makeFirstResponder(searchField)
            } else {
                panel.orderFrontRegardless()
            }
            reloadEntries(keepSelection: true)
            updateFooter()
            installMonitor()
        }
    }

    func toggle() {
        if isShown { hide() } else { show() }
    }

    func pinCurrent() {
        if holdMode {
            convertToStayOpen()
        } else {
            pinned = true
        }
    }

    /// Switches a hold-mode panel into the regular (key, stays open) mode.
    func convertToStayOpen() {
        guard isShown else { return }
        holdMode = false
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(searchField)
        updateFooter()
    }

    // MARK: - Positioning

    private func positionPanel() {
        let settings = model.settings
        let size = panel.frame.size
        let mouse = NSEvent.mouseLocation
        let mouseScreen = NSScreen.screens.first(where: { $0.frame.contains(mouse) })
        let screen = mouseScreen ?? NSScreen.main ?? NSScreen.screens.first!
        let visible = screen.visibleFrame

        var origin: NSPoint
        switch settings.string(.popupPosition) {
        case "screenCenter":
            origin = NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2)
        case "windowCenter":
            if let center = frontmostWindowCenter() {
                origin = NSPoint(x: center.x - size.width / 2, y: center.y - size.height / 2)
            } else {
                origin = NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2)
            }
        case "lastPosition":
            if let saved = settings.defaults.string(forKey: "popupLastPosition") {
                let parts = saved.split(separator: ",").compactMap { Double($0) }
                if parts.count == 2 {
                    origin = NSPoint(x: parts[0], y: parts[1])
                } else {
                    origin = defaultCursorOrigin(size: size, mouse: mouse)
                }
            } else {
                origin = defaultCursorOrigin(size: size, mouse: mouse)
            }
        default: // cursor
            origin = defaultCursorOrigin(size: size, mouse: mouse)
        }

        // Clamp into the screen
        origin.x = max(visible.minX, min(origin.x, visible.maxX - size.width))
        origin.y = max(visible.minY, min(origin.y, visible.maxY - size.height))
        panel.setFrameOrigin(origin)
        settings.defaults.set("\(origin.x),\(origin.y)", forKey: "popupLastPosition")
    }

    /// Center of the frontmost regular window belonging to another app, in Cocoa screen coordinates.
    private func frontmostWindowCenter() -> NSPoint? {
        let mainHeight = CGDisplayBounds(CGMainDisplayID()).height
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        let selfPID = ProcessInfo.processInfo.processIdentifier
        for info in list {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0 else { continue }
            if let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid == selfPID { continue }
            if let alpha = info[kCGWindowAlpha as String] as? Double, alpha <= 0.01 { continue }
            guard let bounds = info[kCGWindowBounds as String] as? NSDictionary else { continue }
            var cgRect = CGRect.zero
            guard CGRectMakeWithDictionaryRepresentation(bounds as CFDictionary, &cgRect),
                  cgRect.width > 60, cgRect.height > 60 else { continue }
            let cocoa = ScreenGeometry.cocoaRect(fromCG: cgRect, mainHeight: mainHeight)
            return NSPoint(x: cocoa.midX, y: cocoa.midY)
        }
        return nil
    }

    private func defaultCursorOrigin(size: NSSize, mouse: NSPoint) -> NSPoint {
        NSPoint(x: mouse.x - 20, y: mouse.y - size.height / 2)
    }

    // MARK: - Local key monitor

    private func installMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self, self.isShown else { return event }
            if event.type == .flagsChanged {
                self.handleFlagsChanged(event)
                return event
            }
            // While the preview panel is key, let its own monitor handle keys.
            guard self.panel.isKeyWindow else { return event }
            return self.handleLocalKeyDown(event) ? nil : event
        }
    }

    private func removeMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    private func focusSearch() {
        panel.makeFirstResponder(searchField)
    }

    private static func digit(for keyCode: UInt16) -> Int? {
        let map: [UInt16: Int] = [18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9]
        return map[keyCode]
    }

    private func handleFlagsChanged(_ event: NSEvent) {
        let shift = event.modifierFlags.contains(.shift)
        if shift && !shiftDown {
            shiftDown = true
            // While typing in the search field, Shift belongs to uppercase input and IME switching.
            // hold-Shift preview remains available when the list itself has focus.
            guard searchField.currentEditor() == nil else { return }
            if !holdMode, onPreviewIsOpen?() != true {
                shiftPreviewActive = true
                openPreviewForSelected()
            }
        } else if !shift && shiftDown {
            shiftDown = false
            if shiftPreviewActive {
                shiftPreviewActive = false
                onClosePreview?()
            }
        }
    }

    private func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.command) { m |= HotkeySpec.cmd }
        if flags.contains(.shift) { m |= HotkeySpec.shift }
        if flags.contains(.option) { m |= HotkeySpec.option }
        if flags.contains(.control) { m |= HotkeySpec.control }
        return m
    }

    private func configuredAction(key: UInt16, mods: NSEvent.ModifierFlags) -> HotkeyAction? {
        let spec = HotkeySpec(keyCode: UInt32(key), modifiers: carbonModifiers(from: mods))
        for (action, actionSpec) in HotkeyCenter.loadSpecs(settings: model.settings) where actionSpec == spec {
            return action
        }
        return nil
    }

    /// Handles actions that also make sense fallback-wise inside the popup when the global
    /// event tap is unavailable, respecting the user's customized bindings.
    private func handleLocalConfiguredAction(_ action: HotkeyAction) -> Bool {
        switch action {
        case .popup:
            hide()
            return true
        case .favorite:
            addSelectedToFavorites()
            return true
        case .preview:
            togglePreviewForSelected()
            return true
        case .delete:
            deleteSelected()
            return true
        case .pin:
            pinCurrent()
            return true
        case .stackAdd:
            sendSelectedToStack()
            return true
        case .openSettings:
            hide()
            DispatchQueue.main.async { [weak self] in self?.onOpenSettings?() }
            return true
        case .openFavorites:
            if let fav = try? model.storage.favoritesFolderID(),
               let idx = tabs.firstIndex(where: { $0.kind == .folder(fav) }) {
                selectTab(at: idx)
            }
            return true
        case .openNotes:
            if let idx = tabs.firstIndex(where: { $0.kind == .notes }) {
                selectTab(at: idx)
            }
            return true
        default:
            return false
        }
    }

    private func handleLocalKeyDown(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = event.keyCode

        // Let the search field editor finish IME composition (Enter/Esc/arrows/Space) itself,
        // but keep Command shortcuts working while composing.
        if let editor = panel.firstResponder as? NSTextView, editor.hasMarkedText(), !mods.contains(.command) {
            return false
        }

        // Dynamic fallback: configured global hotkeys replace the old hard-coded defaults.
        if let action = configuredAction(key: key, mods: mods), handleLocalConfiguredAction(action) {
            return true
        }

        if mods.contains(.command) {
            if mods == [.command] {
                if let n = PopupPanelController.digit(for: key) { pasteNumber(n); return true }
                switch key {
                case 123: switchTab(by: -1); return true
                case 124: switchTab(by: 1); return true
                case 3: focusSearch(); return true
                case 43: // ⌘, — open Settings (local convenience; global binding can also be set)
                    hide()
                    DispatchQueue.main.async { [weak self] in self?.onOpenSettings?() }
                    return true
                default: break
                }
            }
            return false
        }

        switch key {
        case 126: moveSelection(by: -1); return true
        case 125: moveSelection(by: 1); return true
        case 36:
            pasteSelected(plain: mods.contains(.shift))
            return true
        case 53:
            hide()
            return true
        case 48:
            moveSelection(by: mods.contains(.shift) ? -8 : 8)
            return true
        case 49:
            if query.isEmpty { togglePreviewForSelected(); return true }
            return false
        case 123 where mods == [.shift]:
            cycleFilter(by: -1); return true
        case 124 where mods == [.shift]:
            cycleFilter(by: 1); return true
        default:
            if mods.isEmpty, let n = PopupPanelController.digit(for: key), query.isEmpty, model.settings.bool(.bareDigits) {
                pasteNumber(n)
                return true
            }
            if mods.isEmpty || mods == [.shift] {
                if searchField.currentEditor() == nil { focusSearch() }
            }
            return false
        }
    }

    // MARK: - Actions

    func togglePreviewForSelected() {
        if onPreviewIsOpen?() == true {
            onClosePreview?()
        } else {
            openPreviewForSelected()
        }
    }

    private func openPreviewForSelected() {
        guard let entry = selectedEntry else { return }
        onOpenPreview?(entry)
    }

    /// Current popup frame (nil when hidden) so the preview can anchor beside it.
    var panelFrame: NSRect? {
        panel?.isVisible == true ? panel.frame : nil
    }

    /// App that should receive a paste originating from the current popup.
    var pasteTargetApp: NSRunningApplication? { previousApp }

    /// Pastes an item produced by the preview panel (possibly transformed).
    func pasteFromPreview(item: ClipItem, plain: Bool, targetApp: NSRunningApplication? = nil) {
        performPaste(item: item, plain: plain, explicitTarget: targetApp, fromPreview: true)
    }

    private func switchTab(by delta: Int) {
        guard !tabs.isEmpty else { return }
        var idx = currentTabIndex + delta
        if idx < 0 { idx = tabs.count - 1 }
        if idx >= tabs.count { idx = 0 }
        selectTab(at: idx)
    }

    private func cycleFilter(by delta: Int) {
        let groups = FilterGroup.allCases
        guard let idx = groups.firstIndex(of: filterGroup) else { return }
        var next = idx + delta
        if next < 0 { next = groups.count - 1 }
        if next >= groups.count { next = 0 }
        filterGroup = groups[next]
        rebuildFilterButtons()
        reloadEntries()
    }

    func pasteNumber(_ n: Int) {
        let row = n - 1
        guard filtered.indices.contains(row) else { return }
        selectRow(row)
        pasteSelected(plain: false)
    }

    func pasteSelected(plain: Bool) {
        guard let entry = selectedEntry else { return }
        switch entry {
        case .history(let item):
            performPaste(item: item, plain: plain)
        case .snippet(let s):
            performPaste(item: ClipItem(kind: s.kind, text: s.text), plain: plain)
        case .note(let n):
            if !plain, currentTab?.kind == .notes {
                hide()
                onOpenNote?(n)
            } else {
                performPaste(item: ClipItem(kind: .markdown, text: n.content), plain: plain)
            }
        case .stack(let stack):
            let target = previousApp
            hide()
            target?.activate(options: [])
            onOpenStack?(stack)
        }
    }

    /// Whether the current selection is a masked history item.
    var selectedEntryIsMasked: Bool {
        if case .history(let item) = selectedEntry {
            return item.isEffectivelyMasked(maskPasswords: model.settings.bool(.maskPasswords))
        }
        return false
    }

    /// Text of the selected entry (used by the "new note" hotkey while the popup is open).
    func selectedEntryForNote() -> String? {
        guard let entry = selectedEntry else { return nil }
        switch entry {
        case .history(let item):
            guard !item.isEffectivelyMasked(maskPasswords: model.settings.bool(.maskPasswords)) else { return nil }
            return item.text ?? item.originalText
        case .snippet(let s): return s.text
        case .note(let n): return n.content
        case .stack: return nil
        }
    }

    private func performPaste(item: ClipItem, plain: Bool, explicitTarget: NSRunningApplication? = nil, fromPreview: Bool = false) {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        var target: NSRunningApplication?
        if fromPreview {
            target = explicitTarget
            if target == nil,
               let front = NSWorkspace.shared.frontmostApplication,
               front.processIdentifier != selfPID {
                target = front
            }
            if target == nil { target = lastExternalApp }
        } else {
            target = previousApp ?? lastExternalApp
        }
        if let p = target, p.processIdentifier == selfPID { target = nil }
        hide()
        if let target {
            target.activate(options: [])
        }
        pasteWhenActive(target: target, item: item, plain: plain, attempt: 0)
    }

    /// Waits until the target app is frontmost again before sending ⌘V (activation is async).
    private func pasteWhenActive(target: NSRunningApplication?, item: ClipItem, plain: Bool, attempt: Int) {
        let front = NSWorkspace.shared.frontmostApplication
        let ready = target == nil
            || front?.processIdentifier == target?.processIdentifier
            || attempt >= 15
        if ready {
            let effectivePlain = plain || (model.settings.bool(.pasteWithoutFormatting) && item.kind.isTextual)
            pasteEngine.paste(item: item, plain: effectivePlain)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.pasteWhenActive(target: target, item: item, plain: plain, attempt: attempt + 1)
        }
    }

    // MARK: - Hold-to-paste (driven by HotkeyCenter event tap)

    /// Returns true when the key was consumed by the hold gesture.
    func handleHoldKey(keyCode: UInt32, flags: CGEventFlags, isRepeat: Bool) -> Bool {
        guard isShown, holdMode else { return false }
        switch keyCode {
        case 9: // V — step down
            if isRepeat { return true }
            holdMoved = true
            moveSelection(by: 1)
            return true
        case 125: // ↓
            holdMoved = true
            moveSelection(by: 1)
            return true
        case 126: // ↑
            holdMoved = true
            moveSelection(by: -1)
            return true
        case 36: // Enter — commit
            commitHold(plain: flags.contains(.maskShift))
            return true
        case 53, 7: // Esc / X — cancel
            hide()
            return true
        default:
            return false
        }
    }

    private func commitHold(plain: Bool) {
        if let entry = selectedEntry {
            switch entry {
            case .history(let item): performPaste(item: item, plain: plain)
            case .snippet(let s): performPaste(item: ClipItem(kind: s.kind, text: s.text), plain: plain)
            case .note(let n): performPaste(item: ClipItem(kind: .markdown, text: n.content), plain: plain)
            case .stack(let st):
                let target = previousApp
                hide(); target?.activate(options: [])
                onOpenStack?(st)
            }
        } else {
            hide()
        }
    }

    /// Called when the hold gesture's keys are released.
    func endHold() {
        guard isShown, holdMode else { return }
        if holdMoved, let entry = selectedEntry {
            switch entry {
            case .history(let item): performPaste(item: item, plain: false)
            case .snippet(let s): performPaste(item: ClipItem(kind: s.kind, text: s.text), plain: false)
            case .note(let n): performPaste(item: ClipItem(kind: .markdown, text: n.content), plain: false)
            case .stack(let st):
                let target = previousApp
                hide(); target?.activate(options: [])
                onOpenStack?(st)
            }
        } else {
            hide()
        }
    }

    // MARK: - Item actions

    func addSelectedToFavorites() {
        guard let entry = selectedEntry else { return }
        addToFavorites(entry: entry)
    }

    func addToFavorites(entry: PopupEntry) {
        switch entry {
        case .history(let item):
            if item.isEffectivelyMasked(maskPasswords: model.settings.bool(.maskPasswords)) {
                Toast.show(L("Masked items cannot be saved to Favorites", "掩码条目不能添加到收藏"), duration: 2.0)
                return
            }
            guard let fav = try? model.storage.favoritesFolderID() else { return }
            let text = item.text ?? item.originalText ?? item.previewLine(maskPasswords: false)
            guard !text.isEmpty else {
                Toast.show(L("Only text items can be saved as snippets", "只有文本条目可以保存为片段"), duration: 2.0)
                return
            }
            guard (try? model.storage.addSnippet(folderID: fav, name: nil, text: text)) != nil else { return }
            try? model.storage.incrementStat("favorites")
            model.notifyDataChanged()
        case .snippet(let s):
            guard let fav = try? model.storage.favoritesFolderID() else { return }
            guard (try? model.storage.addSnippet(folderID: fav, name: s.name, text: s.text, kind: s.kind)) != nil else { return }
            model.notifyDataChanged()
        case .note(let n):
            guard let fav = try? model.storage.favoritesFolderID() else { return }
            let title = n.title.isEmpty ? nil : n.title
            guard (try? model.storage.addSnippet(folderID: fav, name: title, text: n.content, kind: .markdown)) != nil else { return }
            model.notifyDataChanged()
        case .stack:
            return
        }
        Toast.show(L("Added to Favorites", "已添加到收藏"))
    }

    func sendSelectedToStack() {
        guard let entry = selectedEntry, let item = entry.clipItem else { return }
        NotificationCenter.default.post(name: .clipcatStackAddItem, object: item)
    }

    func deleteSelected() {
        guard let entry = selectedEntry else { return }
        let settings = model.settings
        switch entry {
        case .history(let item):
            try? model.storage.deleteItem(id: item.id)
        case .snippet(let s):
            if settings.bool(.confirmDeleteSnippet) {
                let alert = NSAlert()
                alert.messageText = L("Delete this snippet?", "删除这个收藏片段？")
                alert.informativeText = L("You can't undo this action.", "此操作无法撤销。")
                alert.addButton(withTitle: L("Delete", "删除"))
                alert.addButton(withTitle: L("Cancel", "取消"))
                guard alert.runModal() == .alertFirstButtonReturn else { return }
            }
            try? model.storage.deleteSnippet(id: s.id)
        case .note(let n):
            try? model.storage.deleteNote(id: n.id)
        case .stack(let st):
            try? model.storage.deleteStack(id: st.id)
        }
        model.notifyDataChanged()
        reloadEntries(keepSelection: true)
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int {
        filtered.count
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard filtered.indices.contains(row) else { return nil }
        let entry = filtered[row]
        switch entry {
        case .history(let item):
            if item.isEffectivelyMasked(maskPasswords: model.settings.bool(.maskPasswords)) { return nil }
            if let urls = item.fileURLs, let first = urls.first {
                return URL(fileURLWithPath: first) as NSURL
            }
            if item.kind == .image, let path = item.imagePath {
                let source = model.storage.imageURL(for: path)
                if let dest = DragTempFiles.exportImage(from: source) {
                    return dest as NSURL
                }
                if let data = try? Data(contentsOf: source), let png = DragTempFiles.pngData(from: data) {
                    let pbItem = NSPasteboardItem()
                    pbItem.setData(png, forType: .png)
                    return pbItem
                }
                return nil
            }
            let pbItem = NSPasteboardItem()
            let text = item.text ?? item.originalText ?? item.previewLine(maskPasswords: true)
            pbItem.setString(text, forType: .string)
            if let rtf = item.rtf { pbItem.setData(rtf, forType: .rtf) }
            if let html = item.html { pbItem.setData(html, forType: .html) }
            return pbItem
        case .snippet(let snippet):
            let pbItem = NSPasteboardItem()
            pbItem.setString(snippet.text, forType: .string)
            pbItem.setString(String(snippet.id), forType: Self.snippetDragType)
            return pbItem
        case .note(let note):
            let pbItem = NSPasteboardItem()
            pbItem.setString(note.content, forType: .string)
            return pbItem
        case .stack:
            return nil
        }
    }

    private var canReorderSnippets: Bool {
        guard case .folder = currentTab?.kind else { return false }
        return query.isEmpty && filtered.count == entries.count
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        guard dropOperation == .above,
              let source = info.draggingSource as? NSTableView, source === tableView,
              canReorderSnippets,
              let raw = info.draggingPasteboard.string(forType: Self.snippetDragType),
              Int64(raw) != nil else { return [] }
        return .move
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
                   dropOperation: NSTableView.DropOperation) -> Bool {
        guard dropOperation == .above,
              let source = info.draggingSource as? NSTableView, source === tableView,
              canReorderSnippets,
              let raw = info.draggingPasteboard.string(forType: Self.snippetDragType),
              let id = Int64(raw),
              case .folder(let folderID) = currentTab?.kind,
              var list = try? model.storage.snippets(folderID: folderID),
              let from = list.firstIndex(where: { $0.id == id }) else { return false }
        var to = row
        if from < to { to -= 1 }
        to = max(0, min(list.count - 1, to))
        guard from != to else { return false }
        let moved = list.remove(at: from)
        list.insert(moved, at: to)
        do {
            try model.storage.reorderSnippets(ids: list.map(\.id))
        } catch {
            return false
        }
        model.notifyDataChanged()
        selectRow(to)
        return true
    }

    private func addSplitSubmenu(to menu: NSMenu) {
        let root = NSMenuItem(title: L("Split", "拆分"), action: nil, keyEquivalent: "")
        let rootMenu = NSMenu()
        let destinations: [(String, String, String)] = [
            ("stack", L("Split to Stack", "拆分到 Stack"), L("Split to Stack", "拆分到 Stack")),
            ("history", L("Split to History", "拆分到历史"), L("Split to History", "拆分到历史")),
        ]
        for (dest, titleEN, _) in destinations {
            let destItem = NSMenuItem(title: titleEN, action: nil, keyEquivalent: "")
            let submenu = NSMenu()
            for (index, rule) in SplitRule.allStandard.enumerated() {
                let mi = NSMenuItem(title: L(rule.titleEN, rule.titleZH), action: #selector(contextSplitStandard(_:)), keyEquivalent: "")
                mi.target = self
                mi.representedObject = "\(dest)|\(index)"
                submenu.addItem(mi)
            }
            let custom = NSMenuItem(title: L("Custom…", "自定义…"), action: #selector(contextSplitCustom(_:)), keyEquivalent: "")
            custom.target = self
            custom.representedObject = "\(dest)|custom"
            submenu.addItem(custom)
            destItem.submenu = submenu
            rootMenu.addItem(destItem)
        }
        root.submenu = rootMenu
        menu.addItem(root)
    }

    @objc private func contextSplitStandard(_ sender: NSMenuItem) {
        guard let spec = sender.representedObject as? String else { return }
        let parts = spec.split(separator: "|").map(String.init)
        guard parts.count == 2, let index = Int(parts[1]), SplitRule.allStandard.indices.contains(index) else { return }
        performSplit(rule: SplitRule.allStandard[index], toStack: parts[0] == "stack")
    }

    @objc private func contextSplitCustom(_ sender: NSMenuItem) {
        guard let spec = sender.representedObject as? String else { return }
        let dest = spec.split(separator: "|").first.map(String.init) ?? "stack"
        guard let sep = AlertPrompt.text(title: L("Custom Separator", "自定义分隔符"),
                                         message: L("Enter the separator text", "输入分隔符文本"),
                                         placeholder: L("Separator", "分隔符"),
                                         initial: "",
                                         confirmTitle: L("Split", "拆分")), !sep.isEmpty else { return }
        performSplit(rule: .custom(sep), toStack: dest == "stack")
    }

    private func performSplit(rule: SplitRule, toStack: Bool) {
        guard let entry = selectedEntry, case .history(let item) = entry,
              !item.isEffectivelyMasked(maskPasswords: model.settings.bool(.maskPasswords)),
              let text = item.text else { return }
        let parts = rule.split(text)
        guard parts.count > 1 else {
            Toast.show(L("Nothing to split", "没有可拆分的文本"), duration: 2.0)
            return
        }
        let maxParts = 1000
        guard parts.count <= maxParts else {
            Toast.show(L("Too many items to split (max \(maxParts))", "拆分条数过多（最多 \(maxParts) 条）"), duration: 2.4)
            return
        }
        let created = parts.map { ClipItem(kind: ContentClassifier.classifyText($0), text: $0) }
        if toStack {
            var items: [ClipItem] = []
            for cell in created {
                var copy = cell
                copy.sourceAppBundle = item.sourceAppBundle
                copy.sourceAppName = item.sourceAppName
                copy.sourceURL = item.sourceURL
                items.append(copy)
            }
            hide()
            onSplitToStack?(items)
        } else {
            let now = Date()
            var items: [ClipItem] = []
            for (index, cell) in created.enumerated() {
                var copy = cell
                let stamp = now.addingTimeInterval(Double(created.count - index) * 0.001)
                copy.createdAt = stamp
                copy.lastCopiedAt = stamp
                copy.sourceAppBundle = item.sourceAppBundle
                copy.sourceAppName = item.sourceAppName
                copy.sourceURL = item.sourceURL
                items.append(copy)
            }
            do {
                try model.storage.insertItems(items)
                try model.storage.applyRetention(model.settings)
                model.notifyDataChanged()
                reloadEntries()
                Toast.show(L("Split into \(items.count) items", "已拆分为 \(items.count) 条历史"), duration: 2.0)
            } catch {
                Toast.show(L("Could not split the text", "拆分失败"), duration: 2.4)
            }
        }
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard filtered.indices.contains(row) else { return nil }
        let identifier = NSUserInterfaceItemIdentifier("PopupRowView")
        let view: PopupRowView
        if let reused = tableView.makeView(withIdentifier: identifier, owner: self) as? PopupRowView {
            view = reused
        } else {
            view = PopupRowView(frame: .zero)
            view.identifier = identifier
        }
        let settings = model.settings
        let scale = Self.scale()
        let entry = filtered[row]
        let maskPasswords = settings.bool(.maskPasswords)
        view.onHover = { [weak self] inside in self?.rowHover(row: row, inside: inside) }
        var rowModel = PopupRowView.Model(
            index: row < 9 ? row + 1 : nil,
            symbolName: "doc.plaintext",
            title: "",
            detail: "",
            isImage: false,
            image: nil,
            scale: scale,
            imageHeight: CGFloat(settings.int(.imagePreviewHeight)),
            showTypeIcon: settings.bool(.showTypeIcons)
        )

        switch entry {
        case .history(let item):
            rowModel.symbolName = item.kind.symbolName
            var title = item.previewLine(maskPasswords: maskPasswords)
            if title.isEmpty { title = Strings.kindName(item.kind) }
            rowModel.title = Self.displayTitle(title, showSymbols: settings.bool(.showSpecialSymbols))
            rowModel.isPinned = item.isPinned
            if item.kind == .image, !item.isMasked, let path = item.imagePath,
               let data = try? Data(contentsOf: model.storage.imageURL(for: path)),
               let image = NSImage(data: data) {
                rowModel.image = image
                rowModel.isImage = true
            }
            if item.kind == .color, let hex = item.colorHex { rowModel.colorSwatch = NSColor(hexString: hex) }
            var parts: [String] = []
            if settings.bool(.showApplicationIcons), let app = item.sourceAppName { parts.append(app) }
            parts.append(relativeTime(item.lastCopiedAt))
            rowModel.detail = parts.joined(separator: " · ")

        case .snippet(let s):
            rowModel.symbolName = "heart"
            rowModel.title = Self.displayTitle(s.name ?? s.text, showSymbols: settings.bool(.showSpecialSymbols))
            rowModel.isFavorite = true
            rowModel.detail = relativeTime(s.updatedAt)

        case .note(let n):
            rowModel.symbolName = "note.text"
            let title = n.title.isEmpty ? NotesMarkdown.title(from: n.content) : n.title
            let shown = title.isEmpty ? L("Untitled note", "无标题笔记") : title
            rowModel.title = Self.displayTitle(shown, showSymbols: settings.bool(.showSpecialSymbols))
            rowModel.detail = relativeTime(n.updatedAt)

        case .stack(let st):
            rowModel.symbolName = "square.stack.3d.up"
            rowModel.title = st.name ?? L("Stack (\(st.entries.count) items)", "Stack（\(st.entries.count) 项）")
            var detail = L("\(st.entries.count) items", "\(st.entries.count) 项")
            if !st.isSaved { detail += " · " + L("unsaved", "未保存") }
            rowModel.detail = detail
        }

        if !query.isEmpty {
            let mode = searchMode()
            rowModel.highlightRanges = SearchEngine.highlightRanges(query: query, in: rowModel.title, mode: mode)
            rowModel.highlightColor = NSColor(hexString: settings.string(.highlightMatchColor)) ?? .systemYellow
            rowModel.highlightBold = settings.bool(.highlightMatchBold)
            rowModel.highlightItalic = settings.bool(.highlightMatchItalic)
            rowModel.highlightUnderline = settings.bool(.highlightMatchUnderline)
        }
        view.configure(rowModel)
        return view
    }

    private static func displayTitle(_ title: String, showSymbols: Bool) -> String {
        guard showSymbols else { return title }
        return title
            .replacingOccurrences(of: "\t", with: "⇥")
            .replacingOccurrences(of: " ", with: "␣")
            .replacingOccurrences(of: "\n", with: "↵")
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        let scale = Self.scale()
        let baseHeight = max(42, ceil(20 * scale) + 16)
        guard filtered.indices.contains(row) else { return baseHeight }
        if case .history(let item) = filtered[row], item.kind == .image {
            return max(baseHeight, CGFloat(model.settings.int(.imagePreviewHeight)) + 14)
        }
        return baseHeight
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = tableView.selectedRow
        if row >= 0 && row < filtered.count {
            selectedRow = row
        }
    }

    @objc private func tableClicked(_ sender: Any?) {
        let row = tableView.clickedRow
        guard row >= 0, row < filtered.count else { return }
        selectRow(row)
        let event = NSApp.currentEvent
        let shift = event?.modifierFlags.contains(.shift) ?? false
        if case .note(let n) = filtered[row] {
            if shift {
                pasteSelected(plain: true)
            } else {
                hide()
                onOpenNote?(n)
            }
            return
        }
        if let event, event.clickCount >= 2 {
            pasteSelected(plain: shift)
        } else if shift {
            pasteSelected(plain: true)
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        if let field = obj.object as? NSSearchField {
            if let editor = field.currentEditor() as? NSTextView, editor.hasMarkedText() { return }
            query = field.stringValue
            reloadEntries()
        }
    }

    // MARK: - Context menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        pendingContextRow = tableView.clickedRow
        guard pendingContextRow >= 0, pendingContextRow < filtered.count else { return }
        selectRow(pendingContextRow)
        let add: (String, Selector) -> Void = { [weak self] title, sel in
            let item = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        add(L("Paste", "粘贴"), #selector(contextPaste))
        add(L("Paste without formatting", "纯文本粘贴"), #selector(contextPastePlain))
        add(L("Preview", "预览"), #selector(contextPreview))
        menu.addItem(.separator())
        if let entry = selectedEntry {
            switch entry {
            case .history:
                add(L("Add to Favorites", "添加到收藏"), #selector(contextFavorite))
                add(L("Send to Stack", "加入 Stack"), #selector(contextSendToStack))
                if case .history(let hist) = entry, hist.kind.isTextual,
                   !hist.isEffectivelyMasked(maskPasswords: model.settings.bool(.maskPasswords)),
                   let t = hist.text, !t.isEmpty {
                    addSplitSubmenu(to: menu)
                }
                addFolderSubmenu(to: menu, entry: entry)
                menu.addItem(.separator())
            case .snippet(let s):
                add(L("Rename…", "重命名…"), #selector(contextRenameSnippet))
                if query.isEmpty {
                    add(L("Move Up", "上移"), #selector(contextSnippetUp))
                    add(L("Move Down", "下移"), #selector(contextSnippetDown))
                }
                addSnippetMoveSubmenu(to: menu, snippet: s)
                menu.addItem(.separator())
            case .note:
                add(L("Open Note", "打开笔记"), #selector(contextOpenNote))
                addFolderSubmenu(to: menu, entry: entry)
                menu.addItem(.separator())
            case .stack:
                add(L("Open Stack", "打开 Stack"), #selector(contextOpenStack))
                menu.addItem(.separator())
            }
        }
        add(L("Delete", "删除"), #selector(contextDelete))
    }

    @objc private func contextPaste() { pasteSelected(plain: false) }
    @objc private func contextPastePlain() { pasteSelected(plain: true) }
    @objc private func contextPreview() { openPreviewForSelected() }
    @objc private func contextFavorite() { addSelectedToFavorites() }
    @objc private func contextSendToStack() { sendSelectedToStack() }
    @objc private func contextDelete() { deleteSelected() }
    @objc private func contextOpenStack() {
        if let entry = selectedEntry, case .stack(let st) = entry {
            hide()
            onOpenStack?(st)
        }
    }

    // MARK: - Folders & snippets management

    private func folder(forTab tab: Tab) -> Folder? {
        guard case .folder(let id) = tab.kind else { return nil }
        return (try? model.storage.folders())?.first(where: { $0.id == id })
    }

    private func showFolderMenu(tab: Tab, from button: NSButton) {
        guard let folder = folder(forTab: tab) else { return }
        let menu = NSMenu()
        let isFavorites = folder.kind == "favorites"
        if !isFavorites {
            let rename = NSMenuItem(title: L("Rename…", "重命名…"), action: #selector(folderRenameClicked(_:)), keyEquivalent: "")
            rename.target = self
            rename.representedObject = NSNumber(value: folder.id)
            menu.addItem(rename)
        }
        let shortcut = NSMenuItem(title: L("Shortcut…", "快捷键…"), action: #selector(folderShortcutClicked(_:)), keyEquivalent: "")
        shortcut.target = self
        shortcut.representedObject = NSNumber(value: folder.id)
        menu.addItem(shortcut)
        menu.addItem(.separator())
        let left = NSMenuItem(title: L("Move Left", "左移"), action: #selector(folderMoveClicked(_:)), keyEquivalent: "")
        left.target = self
        left.representedObject = NSNumber(value: folder.id)
        left.tag = -1
        menu.addItem(left)
        let right = NSMenuItem(title: L("Move Right", "右移"), action: #selector(folderMoveClicked(_:)), keyEquivalent: "")
        right.target = self
        right.representedObject = NSNumber(value: folder.id)
        right.tag = 1
        menu.addItem(right)
        if !isFavorites {
            menu.addItem(.separator())
            let del = NSMenuItem(title: L("Delete Folder", "删除文件夹"), action: #selector(folderDeleteClicked(_:)), keyEquivalent: "")
            del.target = self
            del.representedObject = NSNumber(value: folder.id)
            menu.addItem(del)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    @objc private func newFolderClicked() {
        guard let name = AlertPrompt.text(title: L("New Folder", "新建文件夹"),
                                          message: L("Name your folder", "输入文件夹名称"),
                                          placeholder: L("Folder name", "文件夹名称"),
                                          initial: "",
                                          confirmTitle: L("Create", "创建")) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let folder = try? model.storage.createFolder(name: trimmed) else { return }
        model.notifyDataChanged()
        refreshTabs()
        if let idx = tabs.firstIndex(where: { $0.kind == .folder(folder.id) }) {
            selectTab(at: idx)
        }
    }

    @objc private func folderRenameClicked(_ sender: NSMenuItem) {
        guard let id = (sender.representedObject as? NSNumber)?.int64Value,
              let folder = (try? model.storage.folders())?.first(where: { $0.id == id }) else { return }
        guard let name = AlertPrompt.text(title: L("Rename Folder", "重命名文件夹"),
                                          message: "",
                                          placeholder: "",
                                          initial: folder.name,
                                          confirmTitle: L("Rename", "重命名")) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try? model.storage.renameFolder(id: id, name: trimmed)
        model.notifyDataChanged()
        refreshTabs()
        rebuildTabButtons()
    }

    @objc private func folderShortcutClicked(_ sender: NSMenuItem) {
        guard let id = (sender.representedObject as? NSNumber)?.int64Value,
              let folder = (try? model.storage.folders())?.first(where: { $0.id == id }) else { return }
        let current = folder.shortcut.flatMap { HotkeySpec.parse($0) }
        let result = AlertPrompt.shortcut(title: L("Folder Shortcut", "文件夹快捷键"),
                                          message: L("Click the field, then press a key combination (Backspace clears).",
                                                     "点击输入框后按下快捷键（退格键清除）。"),
                                          spec: current)
        guard result.saved else { return }
        if let spec = result.spec,
           let owner = ShortcutConflict.owner(for: "key:\(spec.storageValue)", excludingFolderID: id) {
            ShortcutConflict.presentConflict(owner)
            return
        }
        try? model.storage.setFolderShortcut(id: id, shortcut: result.spec?.storageValue)
        model.notifyDataChanged()
    }

    @objc private func folderMoveClicked(_ sender: NSMenuItem) {
        guard let id = (sender.representedObject as? NSNumber)?.int64Value else { return }
        guard var folders = try? model.storage.folders(), let idx = folders.firstIndex(where: { $0.id == id }) else { return }
        let target = idx + sender.tag
        guard folders.indices.contains(target) else { return }
        folders.swapAt(idx, target)
        try? model.storage.reorderFolders(ids: folders.map(\.id))
        model.notifyDataChanged()
        refreshTabs()
        if let newIdx = tabs.firstIndex(where: { $0.kind == .folder(id) }) {
            selectTab(at: newIdx)
        }
    }

    @objc private func folderDeleteClicked(_ sender: NSMenuItem) {
        guard let id = (sender.representedObject as? NSNumber)?.int64Value,
              let folder = (try? model.storage.folders())?.first(where: { $0.id == id }),
              folder.kind != "favorites" else { return }
        let count = (try? model.storage.snippetCount(folderID: id)) ?? 0
        let alert = NSAlert()
        alert.messageText = L("Delete folder “\(folder.name)”?", "删除文件夹“\(folder.name)”？")
        alert.informativeText = L("\(count) snippet(s) inside will be deleted. You can't undo this.",
                                  "其中的 \(count) 个片段也会被删除，此操作无法撤销。")
        alert.addButton(withTitle: L("Delete", "删除"))
        alert.addButton(withTitle: L("Cancel", "取消"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        try? model.storage.deleteFolder(id: id)
        model.notifyDataChanged()
        refreshTabs()
        selectTab(at: 0)
    }

    private func showNotesOrderMenu(from button: NSButton) {
        let menu = NSMenu()
        let manual = NSMenuItem(title: L("Manual order", "手动排序"), action: #selector(notesOrderClicked(_:)), keyEquivalent: "")
        manual.target = self
        manual.tag = 0
        manual.state = model.settings.string(.notesOrder) == "manual" ? .on : .off
        menu.addItem(manual)
        let recent = NSMenuItem(title: L("Recently edited", "最近编辑"), action: #selector(notesOrderClicked(_:)), keyEquivalent: "")
        recent.target = self
        recent.tag = 1
        recent.state = model.settings.string(.notesOrder) == "recent" ? .on : .off
        menu.addItem(recent)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    @objc private func notesOrderClicked(_ sender: NSMenuItem) {
        model.settings.set(.notesOrder, sender.tag == 1 ? "recent" : "manual")
        model.notifyDataChanged()
        reloadEntries()
    }

    private func addFolderSubmenu(to menu: NSMenu, entry: PopupEntry) {
        let item = NSMenuItem(title: L("Add to Folder", "添加到文件夹"), action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        let folders = (try? model.storage.folders()) ?? []
        for folder in folders {
            let title = folder.kind == "favorites" ? L("Favorites", "收藏") : folder.name
            let mi = NSMenuItem(title: title, action: #selector(contextAddToFolder(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = NSNumber(value: folder.id)
            submenu.addItem(mi)
        }
        if !folders.isEmpty { submenu.addItem(.separator()) }
        let newItem = NSMenuItem(title: L("New Folder…", "新建文件夹…"), action: #selector(contextNewFolderForEntry), keyEquivalent: "")
        newItem.target = self
        submenu.addItem(newItem)
        item.submenu = submenu
        menu.addItem(item)
    }

    private func addSnippetMoveSubmenu(to menu: NSMenu, snippet: Snippet) {
        let item = NSMenuItem(title: L("Move to Folder", "移动到文件夹"), action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        for folder in (try? model.storage.folders()) ?? [] where folder.id != snippet.folderID {
            let title = folder.kind == "favorites" ? L("Favorites", "收藏") : folder.name
            let mi = NSMenuItem(title: title, action: #selector(contextMoveSnippetToFolder(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = NSNumber(value: folder.id)
            submenu.addItem(mi)
        }
        item.submenu = submenu
        menu.addItem(item)
    }

    @objc private func contextOpenNote() {
        if let entry = selectedEntry, case .note(let n) = entry {
            hide()
            onOpenNote?(n)
        }
    }

    @objc private func contextAddToFolder(_ sender: NSMenuItem) {
        guard let entry = selectedEntry, let id = (sender.representedObject as? NSNumber)?.int64Value else { return }
        addEntryToFolder(entry: entry, folderID: id)
    }

    @objc private func contextNewFolderForEntry() {
        guard let entry = selectedEntry else { return }
        guard let name = AlertPrompt.text(title: L("New Folder", "新建文件夹"),
                                          message: "",
                                          placeholder: L("Folder name", "文件夹名称"),
                                          initial: "",
                                          confirmTitle: L("Create", "创建")) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let folder = try? model.storage.createFolder(name: trimmed) else { return }
        addEntryToFolder(entry: entry, folderID: folder.id)
    }

    func addEntryToFolder(entry: PopupEntry, folderID: Int64) {
        let text: String
        var name: String? = nil
        switch entry {
        case .history(let item):
            if item.isEffectivelyMasked(maskPasswords: model.settings.bool(.maskPasswords)) {
                Toast.show(L("Masked items cannot be saved to folders", "掩码条目不能保存到文件夹"), duration: 2.0)
                return
            }
            text = item.text ?? item.originalText ?? item.previewLine(maskPasswords: false)
            guard !text.isEmpty else {
                Toast.show(L("Only text items can be saved as snippets", "只有文本条目可以保存为片段"), duration: 2.0)
                return
            }
        case .snippet(let s): text = s.text; name = s.name
        case .note(let n): text = n.content; name = n.title.isEmpty ? nil : n.title
        case .stack: return
        }
        guard (try? model.storage.addSnippet(folderID: folderID, name: name, text: text)) != nil else { return }
        try? model.storage.incrementStat("favorites")
        model.notifyDataChanged()
        refreshTabs()
        let isFavorites = ((try? model.storage.folders()) ?? []).first(where: { $0.id == folderID })?.kind == "favorites"
        Toast.show(isFavorites ? L("Added to Favorites", "已添加到收藏") : L("Added to folder", "已添加到文件夹"))
    }

    @objc private func contextRenameSnippet() {
        guard let entry = selectedEntry, case .snippet(var s) = entry else { return }
        guard let name = AlertPrompt.text(title: L("Rename Snippet", "重命名片段"),
                                          message: "",
                                          placeholder: L("Name (optional)", "名称（可选）"),
                                          initial: s.name ?? "",
                                          confirmTitle: L("Rename", "重命名")) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        s.name = trimmed.isEmpty ? nil : trimmed
        try? model.storage.updateSnippet(s)
        model.notifyDataChanged()
        reloadEntries(keepSelection: true)
    }

    @objc private func contextMoveSnippetToFolder(_ sender: NSMenuItem) {
        guard let entry = selectedEntry, case .snippet(var s) = entry,
              let id = (sender.representedObject as? NSNumber)?.int64Value else { return }
        guard let existing = try? model.storage.snippets(folderID: id) else { return }
        s.folderID = id
        s.sortOrder = (existing.map(\.sortOrder).max() ?? -1) + 1
        try? model.storage.updateSnippet(s)
        model.notifyDataChanged()
        refreshTabs()
        reloadEntries(keepSelection: true)
    }

    @objc private func contextSnippetUp() { moveSnippetRow(by: -1) }
    @objc private func contextSnippetDown() { moveSnippetRow(by: 1) }

    private func moveSnippetRow(by delta: Int) {
        guard let entry = selectedEntry, case .snippet(let s) = entry else { return }
        guard var list = try? model.storage.snippets(folderID: s.folderID),
              let idx = list.firstIndex(where: { $0.id == s.id }) else { return }
        let target = idx + delta
        guard list.indices.contains(target) else { return }
        list.swapAt(idx, target)
        try? model.storage.reorderSnippets(ids: list.map(\.id))
        model.notifyDataChanged()
        reloadEntries(keepSelection: true)
    }
}

/// Relative time helper used by the popup and preview.
func relativeTime(_ date: Date) -> String {
    let delta = Date().timeIntervalSince(date)
    if delta < 60 { return L("just now", "刚刚") }
    if delta < 3600 { return L("\(Int(delta / 60)) min ago", "\(Int(delta / 60)) 分钟前") }
    if delta < 86400 { return L("\(Int(delta / 3600)) h ago", "\(Int(delta / 3600)) 小时前") }
    if delta < 86400 * 7 { return L("\(Int(delta / 86400)) d ago", "\(Int(delta / 86400)) 天前") }
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.timeStyle = .none
    return formatter.string(from: date)
}

extension Notification.Name {
    /// A ClipItem should be added to the open Stack (object: ClipItem).
    static let clipcatStackAddItem = Notification.Name("ClipCat.stackAddItem")
}
