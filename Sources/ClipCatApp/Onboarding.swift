// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore

/// Three-step first-run wizard. Calls `onFinish` on the last page or when skipped.
final class OnboardingWindowController: NSWindowController {
    var onFinish: (() -> Void)?
    private var pageIndex = 0
    private var titleLabel: NSTextField!
    private var bodyLabel: NSTextField!
    private var statusLabel: NSTextField!
    private var permissionsStack: NSStackView!
    private var stepLabel: NSTextField!
    private var backButton: NSButton!
    private var nextButton: NSButton!
    private var skipButton: NSButton!
    private var launchSwitch: NSSwitch!
    private var launchRow: NSStackView!
    private var refreshTimer: Timer?

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 410),
                              styleMask: [.titled, .closable],
                              backing: .buffered, defer: false)
        window.title = L("Welcome to SmartPaste", "欢迎使用 SmartPaste")
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        buildUI()
        showPage(0)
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

        titleLabel = NSTextField(labelWithString: "")
        titleLabel.font = .systemFont(ofSize: 22, weight: .bold)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(titleLabel)

        bodyLabel = NSTextField(wrappingLabelWithString: "")
        bodyLabel.font = .systemFont(ofSize: 13)
        bodyLabel.textColor = .secondaryLabelColor
        bodyLabel.translatesAutoresizingMaskIntoConstraints = false
        bodyLabel.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        effect.addSubview(bodyLabel)

        statusLabel = NSTextField(wrappingLabelWithString: "")
        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(statusLabel)

        let makePermButton = { (title: String, sel: Selector) -> NSButton in
            let b = ActionButton(title: title, style: .rounded) {}
            b.target = self
            b.action = sel
            b.translatesAutoresizingMaskIntoConstraints = false
            return b
        }
        let accButton = makePermButton(L("Open Accessibility settings", "打开辅助功能设置"), #selector(openAccessibility))
        let screenButton = makePermButton(L("Open Screen Recording settings", "打开录屏权限设置"), #selector(openScreenRecording))
        permissionsStack = NSStackView(views: [accButton, screenButton])
        permissionsStack.orientation = .horizontal
        permissionsStack.spacing = 8
        permissionsStack.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(permissionsStack)

        launchSwitch = NSSwitch()
        launchSwitch.controlSize = .small
        launchSwitch.state = LaunchAtLogin.isEnabled ? .on : .off
        launchSwitch.target = self
        launchSwitch.action = #selector(launchToggled)
        launchSwitch.translatesAutoresizingMaskIntoConstraints = false
        let launchLabel = NSTextField(labelWithString: L("Launch SmartPaste at login", "登录时自动启动 SmartPaste"))
        launchLabel.font = .systemFont(ofSize: 12)
        launchLabel.translatesAutoresizingMaskIntoConstraints = false
        launchRow = NSStackView(views: [launchSwitch, launchLabel])
        launchRow.orientation = .horizontal
        launchRow.spacing = 8
        launchRow.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(launchRow)

        stepLabel = NSTextField(labelWithString: "")
        stepLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        stepLabel.textColor = .tertiaryLabelColor
        stepLabel.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(stepLabel)

        skipButton = ActionButton(title: L("Skip", "跳过"), style: .rounded) { [weak self] in self?.finish() }
        backButton = ActionButton(title: L("Back", "上一步"), style: .rounded) { [weak self] in self?.step(-1) }
        nextButton = ActionButton(title: L("Next", "下一步"), style: .rounded) { [weak self] in self?.next() }
        let bar = NSStackView(views: [skipButton, NSView(), backButton, nextButton])
        bar.orientation = .horizontal
        bar.spacing = 8
        bar.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(bar)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: effect.topAnchor, constant: 28),
            titleLabel.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 28),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: effect.trailingAnchor, constant: -28),

            bodyLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 14),
            bodyLabel.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 28),
            bodyLabel.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -28),
            bodyLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 110),

            statusLabel.topAnchor.constraint(equalTo: bodyLabel.bottomAnchor, constant: 12),
            statusLabel.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 28),
            statusLabel.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -28),

            permissionsStack.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 10),
            permissionsStack.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 28),

            launchRow.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 28),
            launchRow.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -18),

            bar.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 28),
            bar.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -28),
            bar.bottomAnchor.constraint(equalTo: effect.bottomAnchor, constant: -22),
            bar.heightAnchor.constraint(equalToConstant: 26),

            stepLabel.centerXAnchor.constraint(equalTo: effect.centerXAnchor),
            stepLabel.bottomAnchor.constraint(equalTo: effect.bottomAnchor, constant: -18),
        ])
    }

    func open() {
        showPage(0)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        WindowPrivacy.apply(to: window)
        refreshTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.refreshPermissionStatus()
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    private func showPage(_ index: Int) {
        pageIndex = max(0, min(2, index))
        switch pageIndex {
        case 0:
            titleLabel.stringValue = L("Welcome to SmartPaste", "欢迎使用 SmartPaste")
            bodyLabel.stringValue = L(
                "SmartPaste keeps everything you copy close at hand — fast, lightweight and completely private. Nothing leaves your Mac.\n\n• Press ⌥⌘V to open your clipboard history\n• Hold the hotkey (or ⌘⌘) and release to paste\n• Shift or right-click an item to preview and transform it\n• Capture text from anywhere on screen with ⇧⌘2",
                "SmartPaste 把您复制的所有内容整理在手边 —— 快速、轻量、完全私密，所有数据都留在本机。\n\n• 按 ⌥⌘V 打开剪贴板历史\n• 按住快捷键（或双击 ⌘）松开即可粘贴\n• 按 Shift 或右键可预览与变换条目\n• 按 ⇧⌘2 可从屏幕任意位置取字"
            )
            statusLabel.stringValue = ""
            permissionsStack.isHidden = true
            launchRow.isHidden = false
        case 1:
            titleLabel.stringValue = L("Permissions", "权限设置")
            bodyLabel.stringValue = L(
                "SmartPaste needs Accessibility access to listen for global shortcuts and paste into other apps. Screen Recording is only needed for Capture Text and Capture & Translate.",
                "SmartPaste 需要“辅助功能”权限来监听全局快捷键并粘贴到其他应用；“录屏与系统录音”权限仅用于屏幕取字和截图翻译。"
            )
            permissionsStack.isHidden = false
            launchRow.isHidden = true
            refreshPermissionStatus()
        default:
            titleLabel.stringValue = L("You're all set", "一切就绪")
            bodyLabel.stringValue = L(
                "Open SmartPaste with ⌥⌘V or the menu bar icon; you can also enable the optional Quick Bar in Settings. You can change any shortcut, appearance or storage option in Settings at any time.\n\nTip: Press ⌘, from the popup or choose Settings from the menu bar icon.",
                "使用 ⌥⌘V 或菜单栏图标都可以随时打开 SmartPaste；也可以在设置中开启可选的悬浮球（Quick Bar）。快捷键、外观和存储等选项都可以在“设置”中随时调整。\n\n小提示：在弹窗中按 ⌘,，或点击菜单栏图标中的“设置…”。"
            )
            statusLabel.stringValue = ""
            permissionsStack.isHidden = true
            launchRow.isHidden = true
        }
        stepLabel.stringValue = "\(pageIndex + 1) / 3"
        backButton.isEnabled = pageIndex > 0
        nextButton.title = pageIndex == 2 ? L("Get Started", "开始使用") : L("Next", "下一步")
    }

    private func refreshPermissionStatus() {
        guard pageIndex == 1 else { return }
        let ax = AXIsProcessTrusted()
        let sr = CGPreflightScreenCaptureAccess()
        let axText = ax ? L("Accessibility: granted", "辅助功能：已授权") : L("Accessibility: not granted", "辅助功能：未授权")
        let srText = sr ? L("Screen Recording: granted", "录屏权限：已授权") : L("Screen Recording: not granted", "录屏权限：未授权")
        statusLabel.stringValue = axText + "     " + srText
        statusLabel.textColor = (ax && sr) ? .systemGreen : .systemOrange
    }

    private func next() {
        if pageIndex >= 2 { finish() } else { showPage(pageIndex + 1) }
    }

    private func step(_ delta: Int) { showPage(pageIndex + delta) }

    private func finish() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        onFinish?()
        close()
    }

    @objc private func openAccessibility() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openScreenRecording() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func launchToggled() {
        let enabled = launchSwitch.state == .on
        if LaunchAtLogin.set(enabled) != nil {
            launchSwitch.state = enabled ? .off : .on
        } else {
            AppModel.shared.settings.set(.launchAtLogin, enabled)
            NotificationCenter.default.post(name: .clipcatSettingsChanged, object: nil)
        }
    }
}

extension OnboardingWindowController: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        refreshTimer?.invalidate()
        refreshTimer = nil
        // Closing the window explicitly counts as finishing onboarding.
        if !AppModel.shared.settings.bool(.didCompleteOnboarding) {
            onFinish?()
        }
    }
}
