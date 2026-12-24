// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore

private final class ChallengesDocumentView: NSView {
    override var isFlipped: Bool { true }
}

/// Tracks lightweight usage goals. All progress is derived from persisted database statistics,
/// so it survives restarts without a separate progress store.
final class ChallengesWindowController: NSWindowController {
    private let model = AppModel.shared
    private var rowsStack: NSStackView!
    private var summaryLabel: NSTextField!

    struct Challenge {
        let title: String
        let detail: String
        let current: Int
        let target: Int
        var done: Bool { current >= target }
    }

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 500),
                              styleMask: [.titled, .closable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = L("Challenges", "挑战")
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        buildUI()
        window.delegate = self
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func buildUI() {
        guard let window else { return }
        let root = NSView()
        window.contentView = root
        let effect = NSVisualEffectView()
        effect.material = .windowBackground
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(effect)
        NSLayoutConstraint.activate([
            effect.topAnchor.constraint(equalTo: root.topAnchor),
            effect.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            effect.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            effect.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])

        let title = NSTextField(labelWithString: L("Challenges", "挑战"))
        title.font = .systemFont(ofSize: 22, weight: .bold)
        title.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(title)

        let subtitle = NSTextField(wrappingLabelWithString: L(
            "Small goals to help you discover SmartPaste. Progress is saved automatically on this Mac.",
            "通过一些小目标熟悉 SmartPaste。进度会自动保存在本机。"))
        subtitle.font = .systemFont(ofSize: 12)
        subtitle.textColor = .secondaryLabelColor
        subtitle.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(subtitle)

        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        effect.addSubview(scrollView)

        let documentView = ChallengesDocumentView()
        documentView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = documentView
        let clipView = scrollView.contentView

        rowsStack = NSStackView()
        rowsStack.orientation = .vertical
        rowsStack.alignment = .leading
        rowsStack.spacing = 12
        rowsStack.translatesAutoresizingMaskIntoConstraints = false
        documentView.addSubview(rowsStack)

        summaryLabel = NSTextField(labelWithString: "")
        summaryLabel.font = .systemFont(ofSize: 12, weight: .medium)
        summaryLabel.textColor = .secondaryLabelColor
        summaryLabel.translatesAutoresizingMaskIntoConstraints = false
        documentView.addSubview(summaryLabel)

        let showSwitch = NSSwitch()
        showSwitch.controlSize = .small
        showSwitch.state = model.settings.bool(.showChallenges) ? .on : .off
        showSwitch.target = self
        showSwitch.action = #selector(showChallengesToggled(_:))
        showSwitch.translatesAutoresizingMaskIntoConstraints = false
        let showLabel = NSTextField(labelWithString: L("Show challenge suggestions", "显示挑战提示"))
        showLabel.font = .systemFont(ofSize: 12)
        showLabel.translatesAutoresizingMaskIntoConstraints = false
        let showRow = NSStackView(views: [showSwitch, showLabel])
        showRow.orientation = .horizontal
        showRow.spacing = 8
        showRow.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(showRow)

        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: effect.topAnchor, constant: 24),
            title.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 24),
            subtitle.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 6),
            subtitle.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 24),
            subtitle.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -24),
            scrollView.topAnchor.constraint(equalTo: subtitle.bottomAnchor, constant: 12),
            scrollView.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: showRow.topAnchor, constant: -12),

            documentView.topAnchor.constraint(equalTo: clipView.topAnchor),
            documentView.leadingAnchor.constraint(equalTo: clipView.leadingAnchor),
            documentView.trailingAnchor.constraint(equalTo: clipView.trailingAnchor),
            documentView.widthAnchor.constraint(equalTo: clipView.widthAnchor),

            rowsStack.topAnchor.constraint(equalTo: documentView.topAnchor, constant: 8),
            rowsStack.leadingAnchor.constraint(equalTo: documentView.leadingAnchor, constant: 24),
            rowsStack.trailingAnchor.constraint(equalTo: documentView.trailingAnchor, constant: -24),
            summaryLabel.topAnchor.constraint(equalTo: rowsStack.bottomAnchor, constant: 18),
            summaryLabel.leadingAnchor.constraint(equalTo: documentView.leadingAnchor, constant: 24),
            summaryLabel.trailingAnchor.constraint(lessThanOrEqualTo: documentView.trailingAnchor, constant: -24),
            summaryLabel.bottomAnchor.constraint(equalTo: documentView.bottomAnchor, constant: -8),

            showRow.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 24),
            showRow.bottomAnchor.constraint(equalTo: effect.bottomAnchor, constant: -20),
        ])
    }

    private func computeChallenges() -> [Challenge] {
        let stats = (try? model.storage.allStats()) ?? [:]
        let noteCount = stats["notesCreated"] ?? 0
        return [
            Challenge(title: L("Add 5 items to Favorites", "收藏 5 项"),
                      detail: L("Press ⌥⌘C in the popup or click the heart in the preview.", "在弹窗中按 ⌥⌘C，或点击预览中的收藏按钮。"),
                      current: stats["favorites"] ?? 0, target: 5),
            Challenge(title: L("Paste 10 times", "粘贴 10 次"),
                      detail: L("Open the popup with ⌥⌘V and press Enter, or double-tap ⌘ and hold V.", "按 ⌥⌘V 打开弹窗后按 Enter，或双击 ⌘ 并按住 V 选择粘贴。"),
                      current: stats["pastes"] ?? 0, target: 10),
            Challenge(title: L("Paste without formatting", "纯文本粘贴一次"),
                      detail: L("Press ⇧⌘V, or ⇧Enter / ⇧-click inside the popup.", "按 ⇧⌘V，或在弹窗中按 ⇧Enter / ⇧ 点击。"),
                      current: stats["plainPastes"] ?? 0, target: 1),
            Challenge(title: L("Paste from the Stack", "从 Stack 粘贴一次"),
                      detail: L("Open Stack with ⌥⌘S, copy with ⌘C and paste with ⌘V.", "按 ⌥⌘S 打开 Stack，用 ⌘C 收集内容并按 ⌘V 逐个粘贴。"),
                      current: stats["stackPastes"] ?? 0, target: 1),
            Challenge(title: L("Transform text", "使用一次变换"),
                      detail: L("Open Preview (Shift / right-click) and click a transform chip.", "打开预览（Shift 或右键）并点击任意变换按钮。"),
                      current: stats["transforms"] ?? 0, target: 1),
            Challenge(title: L("Paste in order", "按顺序粘贴 3 次"),
                      detail: L("Press ⌃⌘V three times to paste three Stack items in sequence.", "连续按三次 ⌃⌘V，依次粘贴三条 Stack 内容。"),
                      current: stats["stackPastes"] ?? 0, target: 3),
            Challenge(title: L("Capture text", "屏幕取字一次"),
                      detail: L("Press ⇧⌘2 and drag over some text.", "按 ⇧⌘2 并框选一段文字。"),
                      current: stats["captures"] ?? 0, target: 1),
            Challenge(title: L("Capture & Translate", "截图翻译一次"),
                      detail: L("Press ⇧⌘1, drag over text, and let SmartPaste translate it.", "按 ⇧⌘1，框选文字并完成翻译。"),
                      current: stats["capturesTranslated"] ?? 0, target: 1),
            Challenge(title: L("Write 5 notes", "写 5 篇笔记"),
                      detail: L("Press ⌥⌘X to turn a selection into a note.", "按 ⌥⌘X 把选中的内容变成笔记。"),
                      current: noteCount, target: 5),
        ]
    }

    private func reloadRows() {
        for v in rowsStack.arrangedSubviews {
            rowsStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        let challenges = computeChallenges()
        for item in challenges {
            let mark = NSTextField(labelWithString: item.done ? "✓" : "○")
            mark.font = .systemFont(ofSize: 15, weight: .semibold)
            mark.textColor = item.done ? .systemGreen : .tertiaryLabelColor
            mark.alignment = .center
            mark.translatesAutoresizingMaskIntoConstraints = false
            mark.widthAnchor.constraint(equalToConstant: 22).isActive = true

            let title = NSTextField(labelWithString: item.title)
            title.font = .systemFont(ofSize: 13, weight: .medium)
            let detail = NSTextField(labelWithString: item.detail)
            detail.font = .systemFont(ofSize: 11)
            detail.textColor = .secondaryLabelColor
            let textStack = NSStackView(views: [title, detail])
            textStack.orientation = .vertical
            textStack.alignment = .leading
            textStack.spacing = 2
            textStack.setContentHuggingPriority(.defaultLow, for: .horizontal)

            let progress = NSTextField(labelWithString: "\(min(item.current, item.target)) / \(item.target)")
            progress.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            progress.textColor = item.done ? .systemGreen : .secondaryLabelColor
            progress.alignment = .right
            progress.translatesAutoresizingMaskIntoConstraints = false
            progress.widthAnchor.constraint(equalToConstant: 56).isActive = true

            let row = NSView()
            row.translatesAutoresizingMaskIntoConstraints = false
            mark.translatesAutoresizingMaskIntoConstraints = false
            textStack.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(mark)
            row.addSubview(textStack)
            row.addSubview(progress)
            textStack.setContentHuggingPriority(.defaultLow, for: .horizontal)
            textStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            NSLayoutConstraint.activate([
                mark.leadingAnchor.constraint(equalTo: row.leadingAnchor),
                mark.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                textStack.leadingAnchor.constraint(equalTo: mark.trailingAnchor, constant: 10),
                textStack.trailingAnchor.constraint(lessThanOrEqualTo: progress.leadingAnchor, constant: -8),
                textStack.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                progress.trailingAnchor.constraint(equalTo: row.trailingAnchor),
                progress.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                row.heightAnchor.constraint(greaterThanOrEqualTo: textStack.heightAnchor),
                row.heightAnchor.constraint(greaterThanOrEqualTo: mark.heightAnchor),
            ])
            rowsStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: rowsStack.widthAnchor).isActive = true
        }
        let doneCount = challenges.filter(\.done).count
        summaryLabel.stringValue = L("Completed \(doneCount) of \(challenges.count)", "已完成 \(doneCount) / \(challenges.count)")
    }

    func open() {
        reloadRows()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        WindowPrivacy.apply(to: window)
    }

    @objc private func showChallengesToggled(_ sender: NSSwitch) {
        model.settings.set(.showChallenges, sender.state == .on)
        NotificationCenter.default.post(name: .clipcatSettingsChanged, object: nil)
    }
}

extension ChallengesWindowController: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        // Progress is stored in the database; nothing extra to save.
    }
}
