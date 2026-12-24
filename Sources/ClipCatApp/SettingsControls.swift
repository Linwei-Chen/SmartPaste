// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore

/// Flipped container so settings panes lay out from the top.
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class ActionButton: NSButton {
    var handler: (() -> Void)?

    convenience init(title: String, style: NSButton.BezelStyle = .rounded, handler: @escaping () -> Void) {
        self.init(title: title, target: nil, action: nil)
        self.bezelStyle = style
        self.target = self
        self.action = #selector(fire)
        self.handler = handler
        self.controlSize = .small
        self.font = .systemFont(ofSize: 12)
        self.focusRingType = .none
    }

    @objc private func fire() { handler?() }
}

final class ActionSwitch: NSSwitch {
    var handler: ((Bool) -> Void)?

    convenience init(isOn: Bool, handler: @escaping (Bool) -> Void) {
        self.init(frame: .zero)
        self.state = isOn ? .on : .off
        self.target = self
        self.action = #selector(fire)
        self.handler = handler
        self.controlSize = .small
        self.focusRingType = .none
    }

    @objc private func fire() { handler?(state == .on) }
}

final class ActionPopUp: NSPopUpButton {
    var handler: ((String) -> Void)?

    convenience init(options: [(String, String)], selected: String, handler: @escaping (String) -> Void) {
        self.init(frame: .zero, pullsDown: false)
        self.controlSize = .small
        self.font = .systemFont(ofSize: 12)
        for (value, label) in options {
            addItem(withTitle: label)
            lastItem?.representedObject = value
        }
        if let idx = itemArray.firstIndex(where: { ($0.representedObject as? String) == selected }) {
            selectItem(at: idx)
        }
        self.target = self
        self.action = #selector(fire)
        self.handler = handler
    }

    @objc private func fire() {
        if let value = selectedItem?.representedObject as? String { handler?(value) }
    }

    func select(value: String) {
        if let idx = itemArray.firstIndex(where: { ($0.representedObject as? String) == value }) {
            selectItem(at: idx)
        }
    }
}

final class ActionSlider: NSSlider {
    var handler: ((Double) -> Void)?

    convenience init(value: Double, min: Double, max: Double, step: Double, handler: @escaping (Double) -> Void) {
        self.init(value: value, minValue: min, maxValue: max, target: nil, action: nil)
        self.isContinuous = true
        self.allowsTickMarkValuesOnly = false
        self.controlSize = .small
        self.target = self
        self.action = #selector(fire)
        self.handler = handler
        if step > 0 {
            self.numberOfTickMarks = Int(((max - min) / step).rounded()) + 1
            self.allowsTickMarkValuesOnly = true
        }
    }

    @objc private func fire() { handler?(doubleValue) }
}

final class ActionTextField: NSTextField, NSTextFieldDelegate {
    var onCommit: ((String) -> Void)?
    private var lastCommitted = ""

    convenience init(value: String, placeholder: String = "", width: CGFloat = 200, onCommit: @escaping (String) -> Void) {
        self.init(frame: .zero)
        self.stringValue = value
        self.lastCommitted = value
        self.placeholderString = placeholder
        self.font = .systemFont(ofSize: 12)
        self.controlSize = .small
        self.delegate = self
        self.translatesAutoresizingMaskIntoConstraints = false
        self.widthAnchor.constraint(equalToConstant: width).isActive = true
        self.target = self
        self.action = #selector(commit)
        self.onCommit = onCommit
    }

    @objc private func commit() {
        let value = stringValue
        guard value != lastCommitted else { return }
        lastCommitted = value
        onCommit?(value)
        // Handlers may clamp/normalize the displayed value; keep tracking that value.
        lastCommitted = stringValue
    }

    func controlTextDidEndEditing(_ obj: Notification) { commit() }
}

final class ActionColorWell: NSColorWell {
    var handler: ((String) -> Void)?
    private var lastCommitted = ""

    convenience init(hex: String, handler: @escaping (String) -> Void) {
        self.init(frame: .zero)
        self.translatesAutoresizingMaskIntoConstraints = false
        self.widthAnchor.constraint(equalToConstant: 44).isActive = true
        self.heightAnchor.constraint(equalToConstant: 22).isActive = true
        self.color = NSColor(hexString: hex) ?? .systemYellow
        self.lastCommitted = hex
        self.target = self
        self.action = #selector(fire)
        self.handler = handler
    }

    @objc private func fire() {
        let hex = color.hexString
        guard hex != lastCommitted else { return }
        lastCommitted = hex
        handler?(hex)
    }
}

/// Edits a list of strings (ignored apps, pasteboard types, regexps...).
final class TokenListEditor: NSView {
    private let title: String
    private var values: [String]
    private let placeholder: String
    private let onChange: ([String]) -> Void
    private let validate: ((String) -> String?)?
    private let listStack = NSStackView()
    private let inputField = NSTextField()
    private let canPickRunningApp: Bool

    init(title: String, values: [String], placeholder: String, validate: ((String) -> String?)? = nil, canPickRunningApp: Bool = false, onChange: @escaping ([String]) -> Void) {
        self.title = title
        self.values = values
        self.placeholder = placeholder
        self.onChange = onChange
        self.validate = validate
        self.canPickRunningApp = canPickRunningApp
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setup()
        rebuild()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setup() {
        let heading = NSTextField(labelWithString: title)
        heading.font = .systemFont(ofSize: 12, weight: .semibold)
        heading.translatesAutoresizingMaskIntoConstraints = false

        listStack.orientation = .vertical
        listStack.alignment = .leading
        listStack.spacing = 4
        listStack.translatesAutoresizingMaskIntoConstraints = false

        inputField.placeholderString = placeholder
        inputField.font = .systemFont(ofSize: 12)
        inputField.controlSize = .small
        inputField.translatesAutoresizingMaskIntoConstraints = false

        let addButton = ActionButton(title: L("Add", "添加")) { [weak self] in self?.addFromField() }
        addButton.translatesAutoresizingMaskIntoConstraints = false

        let row = NSStackView(views: [inputField, addButton])
        row.orientation = .horizontal
        row.spacing = 6
        row.translatesAutoresizingMaskIntoConstraints = false
        inputField.widthAnchor.constraint(equalToConstant: 260).isActive = true

        let outer = NSStackView(views: [heading, listStack, row])
        outer.orientation = .vertical
        outer.alignment = .leading
        outer.spacing = 6
        outer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(outer)
        NSLayoutConstraint.activate([
            outer.topAnchor.constraint(equalTo: topAnchor),
            outer.leadingAnchor.constraint(equalTo: leadingAnchor),
            outer.trailingAnchor.constraint(equalTo: trailingAnchor),
            outer.bottomAnchor.constraint(equalTo: bottomAnchor),
            listStack.widthAnchor.constraint(equalTo: outer.widthAnchor),
        ])

        if canPickRunningApp {
            let apps = NSWorkspace.shared.runningApplications
                .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil }
                .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
            let options = [(String, String)]()
            _ = options
            let popup = NSPopUpButton(frame: .zero, pullsDown: false)
            popup.controlSize = .small
            popup.font = .systemFont(ofSize: 12)
            popup.addItem(withTitle: L("Add running app…", "添加正在运行的应用…"))
            popup.lastItem?.representedObject = ""
            for app in apps {
                let name = app.localizedName ?? app.bundleIdentifier ?? ""
                popup.addItem(withTitle: "\(name)  (\(app.bundleIdentifier ?? ""))")
                popup.lastItem?.representedObject = app.bundleIdentifier ?? ""
            }
            popup.target = self
            popup.action = #selector(pickRunningApp(_:))
            popup.translatesAutoresizingMaskIntoConstraints = false
            outer.insertArrangedSubview(popup, at: 2)
        }
    }

    private func addFromField() {
        let value = inputField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !values.contains(value) else { return }
        if let error = validate?(value) {
            let alert = NSAlert()
            alert.messageText = error
            alert.informativeText = value
            alert.runModal()
            return
        }
        values.append(value)
        inputField.stringValue = ""
        rebuild()
        onChange(values)
    }

    @objc private func pickRunningApp(_ sender: NSPopUpButton) {
        defer { sender.selectItem(at: 0) }
        guard let bundle = sender.selectedItem?.representedObject as? String, !bundle.isEmpty, !values.contains(bundle) else { return }
        values.append(bundle)
        rebuild()
        onChange(values)
    }

    private func remove(at index: Int) {
        guard values.indices.contains(index) else { return }
        values.remove(at: index)
        rebuild()
        onChange(values)
    }

    private func rebuild() {
        for v in listStack.arrangedSubviews { listStack.removeArrangedSubview(v); v.removeFromSuperview() }
        if values.isEmpty {
            let empty = NSTextField(labelWithString: L("None", "无"))
            empty.font = .systemFont(ofSize: 11)
            empty.textColor = .tertiaryLabelColor
            listStack.addArrangedSubview(empty)
            return
        }
        for (index, value) in values.enumerated() {
            let label = NSTextField(labelWithString: value)
            label.font = .systemFont(ofSize: 12)
            label.lineBreakMode = .byTruncatingMiddle
            label.translatesAutoresizingMaskIntoConstraints = false
            let removeButton = ActionButton(title: "✕") { [weak self] in self?.remove(at: index) }
            removeButton.translatesAutoresizingMaskIntoConstraints = false
            let row = NSStackView(views: [label, removeButton])
            row.orientation = .horizontal
            row.spacing = 6
            row.translatesAutoresizingMaskIntoConstraints = false
            label.widthAnchor.constraint(lessThanOrEqualToConstant: 320).isActive = true
            listStack.addArrangedSubview(row)
        }
    }
}

/// Small builder for one settings pane (vertical stack of rows).
final class SettingsPane {
    let settings: SettingsStore
    let stack = NSStackView()
    private let onChanged: () -> Void

    init(settings: SettingsStore, onChanged: @escaping () -> Void) {
        self.settings = settings
        self.onChanged = onChanged
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
    }

    func notify() {
        onChanged()
    }

    func set(_ key: SettingKey, _ value: Any?) {
        settings.set(key, value)
        notify()
    }

    @discardableResult
    private func addRow(_ view: NSView) -> NSView {
        stack.addArrangedSubview(view)
        view.translatesAutoresizingMaskIntoConstraints = false
        view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return view
    }

    func heading(_ text: String) {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 18, weight: .bold)
        addRow(label)
    }

    func section(_ text: String) {
        let label = NSTextField(labelWithString: text.uppercased())
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .secondaryLabelColor
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 8),
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -2),
        ])
        addRow(container)
    }

    func note(_ text: String) {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        addRow(label)
    }

    func row(_ title: String, subtitle: String? = nil, control: NSView) -> NSView {
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 13)
        var labels: [NSView] = [titleLabel]
        if let subtitle, !subtitle.isEmpty {
            let sub = NSTextField(wrappingLabelWithString: subtitle)
            sub.font = .systemFont(ofSize: 11)
            sub.textColor = .secondaryLabelColor
            labels.append(sub)
        }
        let labelStack = NSStackView(views: labels)
        labelStack.orientation = .vertical
        labelStack.alignment = .leading
        labelStack.spacing = 2
        labelStack.translatesAutoresizingMaskIntoConstraints = false
        labelStack.setContentHuggingPriority(.defaultLow, for: .horizontal)
        labelStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        control.translatesAutoresizingMaskIntoConstraints = false
        control.setContentHuggingPriority(.required, for: .horizontal)
        control.setContentCompressionResistancePriority(.required, for: .horizontal)
        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        spacer.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        spacer.heightAnchor.constraint(equalToConstant: 1).isActive = true
        let row = NSStackView(views: [labelStack, spacer, control])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.distribution = .fill
        row.spacing = 12
        row.translatesAutoresizingMaskIntoConstraints = false
        addRow(row)
        return row
    }

    func toggle(_ title: String, _ subtitle: String? = nil, key: SettingKey, onChange: ((Bool) -> Void)? = nil) {
        let sw = ActionSwitch(isOn: settings.bool(key)) { [weak self] value in
            self?.set(key, value)
            onChange?(value)
        }
        _ = row(title, subtitle: subtitle, control: sw)
    }

    func choice(_ title: String, _ subtitle: String? = nil, key: SettingKey, options: [(String, String)], onChange: ((String) -> Void)? = nil) {
        let popup = ActionPopUp(options: options, selected: settings.string(key)) { [weak self] value in
            self?.set(key, value)
            onChange?(value)
        }
        _ = row(title, subtitle: subtitle, control: popup)
    }

    func slider(_ title: String, key: SettingKey, range: ClosedRange<Double>, step: Double, suffix: String = "", format: ((Double) -> String)? = nil) {
        let valueLabel = NSTextField(labelWithString: "")
        valueLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        valueLabel.alignment = .right
        valueLabel.translatesAutoresizingMaskIntoConstraints = false
        valueLabel.widthAnchor.constraint(equalToConstant: 48).isActive = true
        let current = Double(settings.int(key))
        let display: (Double) -> String = { format?($0) ?? "\(Int($0))\(suffix)" }
        valueLabel.stringValue = display(current)
        let slider = ActionSlider(value: current, min: range.lowerBound, max: range.upperBound, step: step) { [weak self] value in
            valueLabel.stringValue = display(value)
            self?.set(key, Int(value))
        }
        let container = NSStackView(views: [slider, valueLabel])
        container.orientation = .horizontal
        container.spacing = 6
        slider.widthAnchor.constraint(equalToConstant: 180).isActive = true
        _ = row(title, control: container)
    }

    func number(_ title: String, _ subtitle: String? = nil, key: SettingKey, range: ClosedRange<Int>, suffix: String = "") {
        let current = settings.int(key)
        let field = ActionTextField(value: "\(current)", width: 80) { _ in }
        field.onCommit = { [weak self, weak field] text in
            guard let self else { return }
            let parsed = Int(text.trimmingCharacters(in: .whitespaces)) ?? current
            let clamped = min(max(parsed, range.lowerBound), range.upperBound)
            field?.stringValue = "\(clamped)"
            self.set(key, clamped)
        }
        let label = NSTextField(labelWithString: suffix)
        label.font = .systemFont(ofSize: 12)
        label.textColor = .secondaryLabelColor
        let container = NSStackView(views: [field, label])
        container.orientation = .horizontal
        container.spacing = 4
        _ = row(title, subtitle: subtitle, control: container)
    }

    func text(_ title: String, _ subtitle: String? = nil, key: SettingKey, placeholder: String = "", width: CGFloat = 220) {
        let field = ActionTextField(value: settings.string(key), placeholder: placeholder, width: width) { [weak self] value in
            self?.set(key, value)
        }
        _ = row(title, subtitle: subtitle, control: field)
    }

    func customRow(_ title: String, _ subtitle: String? = nil, control: NSView) -> NSView {
        row(title, subtitle: subtitle, control: control)
    }

    @discardableResult
    func button(_ title: String, style: NSButton.BezelStyle = .rounded, handler: @escaping () -> Void) -> NSButton {
        let button = ActionButton(title: title, style: style, handler: handler)
        button.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(button)
        return button
    }

    @discardableResult
    func fullWidthControl(_ control: NSView) -> NSView {
        addRow(control)
    }

    func spacer(_ height: CGFloat = 8) {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.heightAnchor.constraint(equalToConstant: height).isActive = true
        stack.addArrangedSubview(view)
    }
}
