// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore

// MARK: - Snippets pane

extension SettingsWindowController {
    func buildSnippets(_ p: SettingsPane) {
        p.heading(L("Snippets", "收藏与片段"))
        let folders = (try? model.storage.folders()) ?? []
        p.section(L("Folders", "文件夹"))
        if folders.isEmpty {
            p.note(L("No folders yet.", "还没有文件夹。"))
        }
        for folder in folders {
            let nameLabel = NSTextField(labelWithString: folder.kind == "favorites" ? L("Favorites (built-in)", "收藏（内置）") : folder.name)
            nameLabel.font = .systemFont(ofSize: 13)
            nameLabel.lineBreakMode = .byTruncatingTail
            nameLabel.translatesAutoresizingMaskIntoConstraints = false
            nameLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 220).isActive = true
            let rename = ActionButton(title: L("Rename", "重命名")) { [weak self] in
                guard let self, let newName = AlertPrompt.text(title: L("Rename folder", "重命名文件夹"), message: "", placeholder: L("Folder name", "文件夹名称"), initial: folder.name, confirmTitle: L("Rename", "重命名")) else { return }
                let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                try? self.model.storage.renameFolder(id: folder.id, name: trimmed)
                self.model.notifyDataChanged()
                self.reloadCurrentPane()
            }
            let del = ActionButton(title: L("Delete", "删除")) { [weak self] in
                guard let self else { return }
                if folder.kind == "favorites" {
                    let alert = NSAlert()
                    alert.messageText = L("The Favorites folder cannot be deleted.", "内置收藏文件夹不能删除。")
                    alert.runModal()
                    return
                }
                let alert = NSAlert()
                alert.messageText = L("Delete folder “\(folder.name)” and its snippets?", "删除文件夹“\(folder.name)”及其中的所有片段？")
                alert.addButton(withTitle: L("Delete", "删除"))
                alert.addButton(withTitle: L("Cancel", "取消"))
                guard alert.runModal() == .alertFirstButtonReturn else { return }
                try? self.model.storage.deleteFolder(id: folder.id)
                self.model.notifyDataChanged()
                self.reloadCurrentPane()
            }
            del.isEnabled = folder.kind != "favorites"
            let row = NSStackView(views: [nameLabel, rename, del])
            row.orientation = .horizontal
            row.spacing = 6
            row.alignment = .centerY
            let wrapper = NSView()
            wrapper.translatesAutoresizingMaskIntoConstraints = false
            row.translatesAutoresizingMaskIntoConstraints = false
            wrapper.addSubview(row)
            NSLayoutConstraint.activate([
                row.topAnchor.constraint(equalTo: wrapper.topAnchor),
                row.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor),
                row.trailingAnchor.constraint(lessThanOrEqualTo: wrapper.trailingAnchor),
                row.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor),
            ])
            p.fullWidthControl(wrapper)
        }
        p.button(L("New folder…", "新建文件夹…")) { [weak self] in
            guard let self, let name = AlertPrompt.text(title: L("New folder", "新建文件夹"), message: "", placeholder: L("Folder name", "文件夹名称"), initial: "", confirmTitle: L("Create", "创建")) else { return }
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            _ = try? self.model.storage.createFolder(name: trimmed)
            self.model.notifyDataChanged()
            self.reloadCurrentPane()
        }

        p.section(L("Snippets", "片段"))
        guard !folders.isEmpty else { return }
        let selectedID = selectedSnippetFolderID ?? folders.first?.id
        let selectedFolder = folders.first(where: { $0.id == selectedID }) ?? folders[0]
        let folderPopup = ActionPopUp(options: folders.map { ("\($0.id)", $0.name) }, selected: "\(selectedFolder.id)") { [weak self] value in
            self?.selectedSnippetFolderID = Int64(value)
            self?.reloadCurrentPane()
        }
        _ = p.customRow(L("Folder", "文件夹"), nil, control: folderPopup)

        let snippets = (try? model.storage.snippets(folderID: selectedFolder.id)) ?? []
        if snippets.isEmpty {
            p.note(L("No snippets in this folder yet.", "这个文件夹里还没有片段。"))
        }
        for (index, snippet) in snippets.enumerated() {
            let title = snippet.name?.isEmpty == false ? snippet.name! : String(snippet.text.prefix(40)).replacingOccurrences(of: "\n", with: " ")
            let titleLabel = NSTextField(labelWithString: title)
            titleLabel.font = .systemFont(ofSize: 12)
            titleLabel.lineBreakMode = .byTruncatingTail
            titleLabel.translatesAutoresizingMaskIntoConstraints = false
            titleLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 210).isActive = true
            let up = ActionButton(title: "↑") { [weak self] in
                guard let self, index > 0 else { return }
                var ids = snippets.map(\.id)
                ids.swapAt(index, index - 1)
                try? self.model.storage.reorderSnippets(ids: ids)
                self.model.notifyDataChanged()
                self.reloadCurrentPane()
            }
            up.isEnabled = index > 0
            let down = ActionButton(title: "↓") { [weak self] in
                guard let self, index < snippets.count - 1 else { return }
                var ids = snippets.map(\.id)
                ids.swapAt(index, index + 1)
                try? self.model.storage.reorderSnippets(ids: ids)
                self.model.notifyDataChanged()
                self.reloadCurrentPane()
            }
            down.isEnabled = index < snippets.count - 1
            let edit = ActionButton(title: L("Edit", "编辑")) { [weak self] in
                guard let self else { return }
                SnippetEditor.present(name: snippet.name ?? "", text: snippet.text, title: L("Edit Snippet", "编辑片段")) { name, text in
                    var updated = snippet
                    updated.name = name
                    updated.text = text
                    updated.kind = ContentClassifier.classifyText(text)
                    try? self.model.storage.updateSnippet(updated)
                    self.model.notifyDataChanged()
                    self.reloadCurrentPane()
                }
            }
            let del = ActionButton(title: L("Delete", "删除")) { [weak self] in
                guard let self else { return }
                if self.settings.bool(.confirmDeleteSnippet) {
                    let alert = NSAlert()
                    alert.messageText = L("Delete this snippet?", "删除这个片段？")
                    alert.addButton(withTitle: L("Delete", "删除"))
                    alert.addButton(withTitle: L("Cancel", "取消"))
                    guard alert.runModal() == .alertFirstButtonReturn else { return }
                }
                try? self.model.storage.deleteSnippet(id: snippet.id)
                self.model.notifyDataChanged()
                self.reloadCurrentPane()
            }
            let row = NSStackView(views: [titleLabel, up, down, edit, del])
            row.orientation = .horizontal
            row.spacing = 4
            row.alignment = .centerY
            let wrapper = NSView()
            wrapper.translatesAutoresizingMaskIntoConstraints = false
            row.translatesAutoresizingMaskIntoConstraints = false
            wrapper.addSubview(row)
            NSLayoutConstraint.activate([
                row.topAnchor.constraint(equalTo: wrapper.topAnchor),
                row.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor),
                row.trailingAnchor.constraint(lessThanOrEqualTo: wrapper.trailingAnchor),
                row.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor),
            ])
            p.fullWidthControl(wrapper)
        }
        p.button(L("Add snippet…", "添加片段…")) { [weak self] in
            guard let self else { return }
            SnippetEditor.present(name: "", text: "", title: L("New Snippet", "新建片段")) { name, text in
                _ = try? self.model.storage.addSnippet(folderID: selectedFolder.id, name: name.isEmpty ? nil : name, text: text)
                self.model.notifyDataChanged()
                self.reloadCurrentPane()
            }
        }
    }
}

enum SnippetEditor {
    static func present(name: String, text: String, title: String, onSave: @escaping (String, String) -> Void) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = L("Give the snippet a name (optional) and its text content.", "可填写片段名称（可选）和文本内容。")
        alert.addButton(withTitle: L("Save", "保存"))
        alert.addButton(withTitle: L("Cancel", "取消"))
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 240))
        let nameField = NSTextField(frame: NSRect(x: 0, y: 212, width: 420, height: 24))
        nameField.placeholderString = L("Name (optional)", "名称（可选）")
        nameField.stringValue = name
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 420, height: 200))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 200))
        textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.isRichText = false
        textView.string = text
        scroll.documentView = textView
        container.addSubview(nameField)
        container.addSubview(scroll)
        alert.accessoryView = container
        alert.window.initialFirstResponder = textView
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let content = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return }
        onSave(nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines), content)
    }
}

// MARK: - Transforms & Rules pane

extension SettingsWindowController {
    func buildTransforms(_ p: SettingsPane) {
        p.heading(L("Transforms & Rules", "变换与规则"))
        p.note(L("Transforms appear as chips in the preview. Rules run automatically when a copy matches their conditions (the original text is kept for plain pasting).", "变换会作为预览中的快捷按钮出现；规则在复制内容满足条件时自动执行（原文保留，可用于纯文本粘贴）。"))
        p.section(L("Custom Transforms & Rules", "自定义变换与规则"))
        let transforms = model.customTransforms
        if transforms.isEmpty {
            p.note(L("No custom transforms yet.", "还没有自定义变换。"))
        }
        for transform in transforms {
            let title = NSTextField(labelWithString: transform.name)
            title.font = .systemFont(ofSize: 13, weight: .medium)
            var tags: [String] = []
            if transform.isAuto { tags.append(L("Rule", "规则")) } else { tags.append(L("Chip", "快捷变换")) }
            if transform.conditions.isEmpty == false { tags.append(L("conditional", "有条件")) }
            if let shortcut = transform.shortcut, !shortcut.isEmpty { tags.append(shortcut) }
            if !transform.isEnabled { tags.append(L("disabled", "已停用")) }
            let sub = NSTextField(labelWithString: tags.joined(separator: " · ") + (transform.description.isEmpty ? "" : " — " + transform.description))
            sub.font = .systemFont(ofSize: 11)
            sub.textColor = .secondaryLabelColor
            sub.lineBreakMode = .byTruncatingTail
            let labels = NSStackView(views: [title, sub])
            labels.orientation = .vertical
            labels.alignment = .leading
            labels.spacing = 1
            labels.setContentHuggingPriority(.defaultLow, for: .horizontal)

            let toggle = ActionSwitch(isOn: transform.isEnabled) { [weak self] value in
                guard let self else { return }
                var updated = transform
                updated.isEnabled = value
                self.model.saveCustomTransform(updated)
                self.reloadCurrentPane()
            }
            let edit = ActionButton(title: L("Edit", "编辑")) { [weak self] in
                self?.openTransformEditor(transform)
            }
            let dup = ActionButton(title: L("Duplicate", "复制")) { [weak self] in
                guard let self else { return }
                var copy = transform
                copy.id = UUID().uuidString
                copy.name = transform.name + L(" Copy", " 副本")
                self.model.saveCustomTransform(copy)
                self.reloadCurrentPane()
            }
            let del = ActionButton(title: L("Delete", "删除")) { [weak self] in
                guard let self else { return }
                let alert = NSAlert()
                alert.messageText = L("Delete “\(transform.name)”?", "删除“\(transform.name)”？")
                alert.addButton(withTitle: L("Delete", "删除"))
                alert.addButton(withTitle: L("Cancel", "取消"))
                guard alert.runModal() == .alertFirstButtonReturn else { return }
                self.model.deleteCustomTransform(id: transform.id)
                self.reloadCurrentPane()
            }
            let controls = NSStackView(views: [toggle, edit, dup, del])
            controls.orientation = .horizontal
            controls.spacing = 4
            controls.alignment = .centerY
            let row = NSStackView(views: [labels, controls])
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 10
            row.translatesAutoresizingMaskIntoConstraints = false
            labels.widthAnchor.constraint(lessThanOrEqualToConstant: 260).isActive = true
            p.fullWidthControl(row)
        }
        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = 8
        buttons.addArrangedSubview(ActionButton(title: L("New Transform…", "新建变换…")) { [weak self] in
            self?.openTransformEditor(nil, isAuto: false)
        })
        buttons.addArrangedSubview(ActionButton(title: L("New Rule…", "新建规则…")) { [weak self] in
            self?.openTransformEditor(nil, isAuto: true)
        })
        p.fullWidthControl(buttons)

        p.section(L("Quick Buttons per Content Type", "各内容类型的快捷按钮"))
        let kinds = ContentKind.allCases.filter { $0.isTextual }
        if !kinds.contains(where: { $0.rawValue == selectedQuickKindRaw }) {
            selectedQuickKindRaw = ContentKind.plainText.rawValue
        }
        let kindPopup = ActionPopUp(options: kinds.map { ($0.rawValue, Strings.kindName($0)) }, selected: selectedQuickKindRaw) { [weak self] value in
            self?.selectedQuickKindRaw = value
            self?.reloadCurrentPane()
        }
        _ = p.customRow(L("Content type", "内容类型"), nil, control: kindPopup)
        let kind = ContentKind(rawValue: selectedQuickKindRaw) ?? .plainText
        let ids = model.quickButtons(for: kind)
        if ids.isEmpty {
            p.note(L("No quick buttons for this type.", "该类型没有快捷按钮。"))
        }
        for (index, id) in ids.enumerated() {
            let name = BuiltinTransforms.definition(id: id)?.title ?? id
            let label = NSTextField(labelWithString: name)
            label.font = .systemFont(ofSize: 12)
            label.translatesAutoresizingMaskIntoConstraints = false
            label.widthAnchor.constraint(equalToConstant: 170).isActive = true
            let up = ActionButton(title: "↑") { [weak self] in
                guard let self, index > 0 else { return }
                var newIDs = ids
                newIDs.swapAt(index, index - 1)
                self.model.setQuickButtons(newIDs, for: kind)
                self.model.notifyDataChanged()
                self.reloadCurrentPane()
            }
            up.isEnabled = index > 0
            let down = ActionButton(title: "↓") { [weak self] in
                guard let self, index < ids.count - 1 else { return }
                var newIDs = ids
                newIDs.swapAt(index, index + 1)
                self.model.setQuickButtons(newIDs, for: kind)
                self.model.notifyDataChanged()
                self.reloadCurrentPane()
            }
            down.isEnabled = index < ids.count - 1
            let remove = ActionButton(title: "✕") { [weak self] in
                guard let self else { return }
                var newIDs = ids
                newIDs.remove(at: index)
                self.model.setQuickButtons(newIDs, for: kind)
                self.model.notifyDataChanged()
                self.reloadCurrentPane()
            }
            let row = NSStackView(views: [label, up, down, remove])
            row.orientation = .horizontal
            row.spacing = 4
            row.alignment = .centerY
            p.fullWidthControl(row)
        }
        let applicable = BuiltinTransforms.all.filter { BuiltinTransforms.isApplicable(id: $0.id, kind: kind) && !ids.contains($0.id) }
        if !applicable.isEmpty {
            let addPopup = NSPopUpButton(frame: .zero, pullsDown: false)
            addPopup.controlSize = .small
            addPopup.font = .systemFont(ofSize: 12)
            addPopup.addItem(withTitle: L("Add quick button…", "添加快捷按钮…"))
            for def in applicable {
                addPopup.addItem(withTitle: def.title)
                addPopup.lastItem?.representedObject = def.id
            }
            addPopup.target = self
            addPopup.action = #selector(quickButtonAddPicked(_:))
            addPopup.translatesAutoresizingMaskIntoConstraints = false
            p.fullWidthControl(addPopup)
        }
        let reset = ActionButton(title: L("Reset to defaults", "恢复默认快捷按钮")) { [weak self] in
            self?.model.resetQuickButtons(for: kind)
            self?.model.notifyDataChanged()
            self?.reloadCurrentPane()
        }
        p.fullWidthControl(reset)
    }

    @objc private func quickButtonAddPicked(_ sender: NSPopUpButton) {
        defer { sender.selectItem(at: 0) }
        guard let id = sender.selectedItem?.representedObject as? String else { return }
        let kind = ContentKind(rawValue: selectedQuickKindRaw) ?? .plainText
        var ids = model.quickButtons(for: kind)
        guard !ids.contains(id) else { return }
        ids.append(id)
        model.setQuickButtons(ids, for: kind)
        model.notifyDataChanged()
        reloadCurrentPane()
    }

    func openTransformEditor(_ transform: CustomTransform?, isAuto: Bool = false) {
        let editor = TransformEditorController(transform: transform, isAuto: isAuto) { [weak self] saved in
            guard let self else { return }
            if let saved {
                self.model.saveCustomTransform(saved)
            }
            self.transformEditor = nil
            self.reloadCurrentPane()
        }
        transformEditor = editor
        editor.showWindow(nil)
        editor.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

// MARK: - Transform editor

final class TransformEditorController: NSWindowController {
    private let original: CustomTransform?
    private let onDone: (CustomTransform?) -> Void
    private var steps: [TransformStep] = []
    private let stepsStack = NSStackView()
    private let nameField = NSTextField()
    private let descField = NSTextField()
    private let chipTypesField = NSTextField()
    private let condTypesField = NSTextField()
    private let condAppsField = NSTextField()
    private let condSitesField = NSTextField()
    private let condValueField = NSTextField()
    private let condMode = NSPopUpButton()
    private let autoSwitch = NSSwitch()
    private let enabledSwitch = NSSwitch()
    private let doublePopup = NSPopUpButton()
    private(set) var shortcutRecorder: ShortcutRecorderButton!
    private var patternFields: [Int: NSTextField] = [:]
    private var templateFields: [Int: NSTextField] = [:]
    private var ignoreChecks: [Int: NSButton] = [:]
    private var didFinish = false

    init(transform: CustomTransform?, isAuto: Bool, onDone: @escaping (CustomTransform?) -> Void) {
        self.original = transform
        self.onDone = onDone
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 700),
                              styleMask: [.titled, .closable, .resizable],
                              backing: .buffered, defer: false)
        window.title = transform == nil
            ? (isAuto ? L("New Rule", "新建规则") : L("New Transform", "新建变换"))
            : L("Edit Transform", "编辑变换")
        window.minSize = NSSize(width: 600, height: 480)
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        build(isAuto: isAuto)
        if let transform {
            load(transform)
        } else {
            autoSwitch.state = isAuto ? .on : .off
            enabledSwitch.state = .on
            steps = [.regex(pattern: "", template: "", ignoreCase: false)]
            rebuildSteps()
        }
        window.delegate = self
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func makeField(_ placeholder: String) -> NSTextField {
        let f = NSTextField()
        f.placeholderString = placeholder
        f.font = .systemFont(ofSize: 12)
        f.translatesAutoresizingMaskIntoConstraints = false
        return f
    }

    private func label(_ text: String, size: CGFloat = 12, secondary: Bool = false) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.font = .systemFont(ofSize: size, weight: secondary ? .regular : .medium)
        l.textColor = secondary ? .secondaryLabelColor : .labelColor
        return l
    }

    private func build(isAuto: Bool) {
        guard let window else { return }
        let root = NSView()
        window.contentView = root
        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        root.addSubview(scroll)
        let doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = doc
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(stack)
        let minH = doc.heightAnchor.constraint(greaterThanOrEqualTo: scroll.contentView.heightAnchor)
        minH.priority = .defaultLow

        let footer = NSStackView()
        footer.orientation = .horizontal
        footer.spacing = 8
        let cancel = ActionButton(title: L("Cancel", "取消"), style: .rounded) { [weak self] in self?.cancel() }
        let save = ActionButton(title: L("Save", "保存"), style: .rounded) { [weak self] in self?.save() }
        save.keyEquivalent = "\r"
        footer.addArrangedSubview(cancel)
        footer.addArrangedSubview(save)
        footer.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(footer)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: root.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -8),
            footer.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            footer.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),
            footer.heightAnchor.constraint(equalToConstant: 28),
            doc.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            stack.topAnchor.constraint(equalTo: doc.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor, constant: -16),
            minH,
        ])

        func addLabeled(_ title: String, _ control: NSView) {
            let l = label(title, secondary: true)
            let row = NSStackView(views: [l, control])
            row.orientation = .horizontal
            row.spacing = 8
            row.alignment = .centerY
            row.translatesAutoresizingMaskIntoConstraints = false
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        }
        func addRow(_ view: NSView) {
            view.translatesAutoresizingMaskIntoConstraints = false
            stack.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        nameField.placeholderString = L("Name", "名称")
        nameField.font = .systemFont(ofSize: 13)
        descField.placeholderString = L("Description (optional)", "描述（可选）")
        descField.font = .systemFont(ofSize: 12)
        addLabeled(L("Name", "名称"), nameField)
        addLabeled(L("Description", "描述"), descField)

        let switches = NSStackView()
        switches.orientation = .horizontal
        switches.spacing = 16
        autoSwitch.controlSize = .small
        enabledSwitch.controlSize = .small
        switches.addArrangedSubview(label(L("Run automatically on copy (Rule)", "复制时自动运行（规则）"), secondary: true))
        switches.addArrangedSubview(autoSwitch)
        switches.addArrangedSubview(label(L("Enabled", "启用"), secondary: true))
        switches.addArrangedSubview(enabledSwitch)
        addRow(switches)

        chipTypesField.placeholderString = L("plainText, json … (empty = all textual types)", "plainText, json …（留空 = 所有文本类型）")
        chipTypesField.font = .systemFont(ofSize: 12)
        addLabeled(L("Chip applies to", "快捷按钮适用类型"), chipTypesField)

        addRow(label(L("Conditions", "生效条件"), size: 13))
        condTypesField.placeholderString = L("Content types (comma-separated raw values)", "内容类型（逗号分隔 rawValue）")
        condAppsField.placeholderString = L("App bundle IDs (comma-separated)", "应用 Bundle ID（逗号分隔）")
        condSitesField.placeholderString = L("Sites / hosts (comma-separated)", "站点/域名（逗号分隔）")
        condValueField.placeholderString = L("Value", "值")
        for (title, field) in [(L("Types", "类型"), condTypesField), (L("Apps", "应用"), condAppsField), (L("Sites", "站点"), condSitesField)] {
            field.font = .systemFont(ofSize: 12)
            addLabeled(title, field)
        }
        condMode.controlSize = .small
        for (value, title) in [("any", L("Any content", "任意内容")), ("contains", L("Contains", "包含")), ("regex", L("Matches regex", "匹配正则")), ("minLines", L("Minimum lines", "最少行数"))] {
            condMode.addItem(withTitle: title)
            condMode.lastItem?.representedObject = value
        }
        condMode.selectItem(at: 0)
        let condRow = NSStackView(views: [condMode, condValueField])
        condRow.orientation = .horizontal
        condRow.spacing = 8
        condRow.translatesAutoresizingMaskIntoConstraints = false
        addLabeled(L("Content", "内容"), condRow)

        addRow(label(L("Global Shortcut", "全局快捷键"), size: 13))
        shortcutRecorder = ShortcutRecorderButton(spec: nil)
        addLabeled(L("Key shortcut", "按键快捷键"), shortcutRecorder)
        doublePopup.controlSize = .small
        for (value, title) in [("", L("None", "无")), ("double:cmd", "⌘⌘"), ("double:opt", "⌥⌥"), ("double:ctrl", "⌃⌃"), ("double:shift", "⇧⇧"), ("double:caps", L("Caps Lock ×2", "Caps Lock 双击"))] {
            doublePopup.addItem(withTitle: title)
            doublePopup.lastItem?.representedObject = value
        }
        doublePopup.selectItem(at: 0)
        addLabeled(L("Double-tap trigger", "双击触发"), doublePopup)
        addRow(label(L("Steps", "步骤"), size: 13))
        stepsStack.orientation = .vertical
        stepsStack.alignment = .leading
        stepsStack.spacing = 8
        addRow(stepsStack)
        let stepButtons = NSStackView()
        stepButtons.orientation = .horizontal
        stepButtons.spacing = 8
        stepButtons.addArrangedSubview(ActionButton(title: L("+ Regex step", "+ 正则步骤")) { [weak self] in
            self?.steps.append(.regex(pattern: "", template: "", ignoreCase: false))
            self?.rebuildSteps()
        })
        stepButtons.addArrangedSubview(ActionButton(title: L("+ Built-in step", "+ 内置步骤")) { [weak self] in
            self?.steps.append(.builtin(id: BuiltinTransforms.all.first?.id ?? "fixText"))
            self?.rebuildSteps()
        })
        addRow(stepButtons)
    }

    private func load(_ t: CustomTransform) {
        nameField.stringValue = t.name
        descField.stringValue = t.description
        autoSwitch.state = t.isAuto ? .on : .off
        enabledSwitch.state = t.isEnabled ? .on : .off
        chipTypesField.stringValue = t.types.joined(separator: ", ")
        condTypesField.stringValue = t.conditions.types.joined(separator: ", ")
        condAppsField.stringValue = t.conditions.apps.joined(separator: ", ")
        condSitesField.stringValue = t.conditions.sites.joined(separator: ", ")
        condValueField.stringValue = t.conditions.contentValue
        if let idx = condMode.itemArray.firstIndex(where: { ($0.representedObject as? String) == t.conditions.contentMode }) {
            condMode.selectItem(at: idx)
        }
        let shortcut = t.shortcut ?? ""
        if shortcut.hasPrefix("key:") {
            shortcutRecorder.spec = HotkeySpec.parse(String(shortcut.dropFirst(4)))
        } else if shortcut.hasPrefix("double:") {
            if let idx = doublePopup.itemArray.firstIndex(where: { ($0.representedObject as? String) == shortcut }) {
                doublePopup.selectItem(at: idx)
            }
        }
        steps = t.steps
        rebuildSteps()
    }

    private func rebuildSteps() {
        for v in stepsStack.arrangedSubviews { stepsStack.removeArrangedSubview(v); v.removeFromSuperview() }
        patternFields.removeAll()
        templateFields.removeAll()
        ignoreChecks.removeAll()
        if steps.isEmpty {
            stepsStack.addArrangedSubview(label(L("No steps — the transform returns the text unchanged.", "还没有步骤 —— 变换不会改变文本。"), secondary: true))
            return
        }
        for (index, step) in steps.enumerated() {
            let box = NSStackView()
            box.orientation = .vertical
            box.alignment = .leading
            box.spacing = 4
            box.translatesAutoresizingMaskIntoConstraints = false
            let header = NSStackView()
            header.orientation = .horizontal
            header.spacing = 4
            let typePopup = NSPopUpButton(frame: .zero, pullsDown: false)
            typePopup.controlSize = .small
            typePopup.addItem(withTitle: L("Regex replace", "正则替换"))
            typePopup.addItem(withTitle: L("Built-in transform", "内置变换"))
            typePopup.selectItem(at: { if case .builtin = step { return 1 }; return 0 }())
            typePopup.target = self
            typePopup.tag = index
            typePopup.action = #selector(stepTypeChanged(_:))
            let up = ActionButton(title: "↑") { [weak self] in
                guard let self, index > 0 else { return }
                self.steps.swapAt(index, index - 1)
                self.rebuildSteps()
            }
            up.isEnabled = index > 0
            let down = ActionButton(title: "↓") { [weak self] in
                guard let self, index < self.steps.count - 1 else { return }
                self.steps.swapAt(index, index + 1)
                self.rebuildSteps()
            }
            down.isEnabled = index < steps.count - 1
            let remove = ActionButton(title: "✕") { [weak self] in
                guard let self else { return }
                self.steps.remove(at: index)
                self.rebuildSteps()
            }
            header.addArrangedSubview(typePopup)
            header.addArrangedSubview(up)
            header.addArrangedSubview(down)
            header.addArrangedSubview(remove)
            box.addArrangedSubview(header)
            switch step {
            case .regex(let pattern, let template, let ignoreCase):
                let patternField = makeField(L("Regular expression", "正则表达式"))
                patternField.stringValue = pattern
                patternField.tag = index
                patternField.target = self
                patternField.action = #selector(patternChanged(_:))
                patternField.delegate = self
                patternFields[index] = patternField
                let templateField = makeField(L("Replacement ($1, $2 …)", "替换文本（$1, $2 …）"))
                templateField.stringValue = template
                templateField.tag = index
                templateField.target = self
                templateField.action = #selector(templateChanged(_:))
                templateField.delegate = self
                templateFields[index] = templateField
                let ignore = NSButton(checkboxWithTitle: L("Ignore case", "忽略大小写"), target: self, action: #selector(ignoreCaseChanged(_:)))
                ignore.state = ignoreCase ? .on : .off
                ignore.tag = index
                ignore.controlSize = .small
                ignoreChecks[index] = ignore
                let row = NSStackView(views: [patternField, templateField, ignore])
                row.orientation = .horizontal
                row.spacing = 6
                patternField.widthAnchor.constraint(equalToConstant: 190).isActive = true
                templateField.widthAnchor.constraint(equalToConstant: 190).isActive = true
                box.addArrangedSubview(row)
            case .builtin(let id):
                let popup = NSPopUpButton(frame: .zero, pullsDown: false)
                popup.controlSize = .small
                popup.font = .systemFont(ofSize: 12)
                for def in BuiltinTransforms.all {
                    popup.addItem(withTitle: def.title)
                    popup.lastItem?.representedObject = def.id
                }
                if let idx = popup.itemArray.firstIndex(where: { ($0.representedObject as? String) == id }) {
                    popup.selectItem(at: idx)
                }
                popup.tag = index
                popup.target = self
                popup.action = #selector(builtinChanged(_:))
                box.addArrangedSubview(popup)
            }
            stepsStack.addArrangedSubview(box)
            box.widthAnchor.constraint(equalTo: stepsStack.widthAnchor).isActive = true
        }
    }

    @objc private func stepTypeChanged(_ sender: NSPopUpButton) {
        guard steps.indices.contains(sender.tag) else { return }
        if sender.indexOfSelectedItem == 1 {
            steps[sender.tag] = .builtin(id: BuiltinTransforms.all.first?.id ?? "fixText")
        } else {
            steps[sender.tag] = .regex(pattern: "", template: "", ignoreCase: false)
        }
        rebuildSteps()
    }

    @objc private func patternChanged(_ sender: NSTextField) {
        guard steps.indices.contains(sender.tag), case .regex(_, let template, let ic) = steps[sender.tag] else { return }
        steps[sender.tag] = .regex(pattern: sender.stringValue, template: template, ignoreCase: ic)
    }

    @objc private func templateChanged(_ sender: NSTextField) {
        guard steps.indices.contains(sender.tag), case .regex(let pattern, _, let ic) = steps[sender.tag] else { return }
        steps[sender.tag] = .regex(pattern: pattern, template: sender.stringValue, ignoreCase: ic)
    }

    @objc private func ignoreCaseChanged(_ sender: NSButton) {
        guard steps.indices.contains(sender.tag), case .regex(let pattern, let template, _) = steps[sender.tag] else { return }
        steps[sender.tag] = .regex(pattern: pattern, template: template, ignoreCase: sender.state == .on)
    }

    @objc private func builtinChanged(_ sender: NSPopUpButton) {
        guard steps.indices.contains(sender.tag), let id = sender.selectedItem?.representedObject as? String else { return }
        steps[sender.tag] = .builtin(id: id)
    }

    private func splitList(_ raw: String) -> [String] {
        raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    private func save() {
        // Pull the latest values from the step editors even if a field is still being edited.
        window?.makeFirstResponder(nil)
        for index in 0..<steps.count {
            if case .regex(_, let template, let ic) = steps[index] {
                steps[index] = .regex(pattern: patternFields[index]?.stringValue ?? "",
                                      template: templateFields[index]?.stringValue ?? template,
                                      ignoreCase: ignoreChecks[index].map { $0.state == .on } ?? ic)
            }
        }
        let name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            let alert = NSAlert()
            alert.messageText = L("Please enter a name.", "请填写名称。")
            alert.runModal()
            return
        }
        // Validate regex steps
        for step in steps {
            if case .regex(let pattern, _, _) = step, !pattern.isEmpty {
                if (try? NSRegularExpression(pattern: pattern)) == nil {
                    let alert = NSAlert()
                    alert.messageText = L("Invalid regular expression", "正则表达式无效")
                    alert.informativeText = pattern
                    alert.runModal()
                    return
                }
            }
        }
        let shortcutDouble = doublePopup.selectedItem?.representedObject as? String ?? ""
        let shortcut: String?
        if !shortcutDouble.isEmpty {
            shortcut = shortcutDouble
        } else if let spec = shortcutRecorder.spec {
            shortcut = "key:\(spec.storageValue)"
        } else {
            shortcut = nil
        }
        if let shortcut, let owner = shortcutConflictOwner(shortcut) {
            let alert = NSAlert()
            alert.messageText = L("Shortcut already in use", "快捷键已被占用")
            alert.informativeText = L("This shortcut is already assigned to “\(owner)”. Choose another one.", "该快捷键已分配给“\(owner)”，请换一个。")
            alert.runModal()
            return
        }
        let mode = condMode.selectedItem?.representedObject as? String ?? "any"
        let conditions = TransformConditions(types: splitList(condTypesField.stringValue),
                                             apps: splitList(condAppsField.stringValue),
                                             sites: splitList(condSitesField.stringValue),
                                             contentMode: mode,
                                             contentValue: condValueField.stringValue)
        var transform = original ?? CustomTransform(name: name)
        transform.name = name
        transform.description = descField.stringValue
        transform.steps = steps
        transform.conditions = conditions
        transform.isAuto = autoSwitch.state == .on
        transform.isEnabled = enabledSwitch.state == .on
        transform.types = splitList(chipTypesField.stringValue)
        transform.shortcut = shortcut
        complete(transform)
    }

    private func complete(_ transform: CustomTransform?) {
        guard !didFinish else { return }
        didFinish = true
        close()
        onDone(transform)
    }

    private func cancel() {
        complete(nil)
    }

    private func shortcutConflictOwner(_ shortcut: String) -> String? {
        ShortcutConflict.owner(for: shortcut, excludingTransformID: original?.id)
    }
}

extension TransformEditorController: NSTextFieldDelegate, NSWindowDelegate {
    func controlTextDidEndEditing(_ obj: Notification) {
        guard let field = obj.object as? NSTextField else { return }
        if patternFields.values.contains(where: { $0 === field }) {
            patternChanged(field)
        } else if templateFields.values.contains(where: { $0 === field }) {
            templateChanged(field)
        }
    }

    func windowWillClose(_ notification: Notification) {
        shortcutRecorder?.stopRecording()
        if !didFinish {
            didFinish = true
            onDone(nil)
        }
    }
}
