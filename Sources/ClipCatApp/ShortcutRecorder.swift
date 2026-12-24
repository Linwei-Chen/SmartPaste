// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore

/// A button that records a key combination when clicked. Esc cancels, Backspace clears.
final class ShortcutRecorderButton: NSButton {
    var spec: HotkeySpec? { didSet { updateTitle() } }
    var onChange: ((HotkeySpec?) -> Void)?
    var placeholder: String = L("Click to record", "点击录制")
    private var monitor: Any?
    private(set) var isRecording = false
    /// Number of active recorders across the app. Global hotkeys are bypassed while recording.
    private static var activeRecorders = 0
    private static let allRecorders = NSHashTable<ShortcutRecorderButton>.weakObjects()
    static var isRecordingAnywhere: Bool { activeRecorders > 0 }

    init(spec: HotkeySpec?) {
        super.init(frame: NSRect(x: 0, y: 0, width: 190, height: 26))
        self.spec = spec
        self.bezelStyle = .rounded
        self.target = self
        self.action = #selector(clicked)
        self.focusRingType = .none
        Self.allRecorders.add(self)
        updateTitle()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        if isRecording {
            isRecording = false
            Self.activeRecorders = max(0, Self.activeRecorders - 1)
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
    }

    /// Stops any recorder inside a view hierarchy before it is replaced or a window closes.
    static func stopAll(in view: NSView?) {
        guard let view else { return }
        if let recorder = view as? ShortcutRecorderButton {
            recorder.stopRecording()
        }
        for subview in view.subviews {
            stopAll(in: subview)
        }
    }

    override var intrinsicContentSize: NSSize { NSSize(width: 190, height: 26) }

    private func updateTitle() {
        if isRecording {
            title = L("Press shortcut… (Esc cancels)", "请按快捷键…（Esc 取消）")
        } else if let spec {
            title = spec.displayString
        } else {
            title = placeholder
        }
    }

    @objc private func clicked() {
        if isRecording { stopRecording() } else { startRecording() }
    }

    private func startRecording() {
        guard !isRecording else { return }
        for other in Self.allRecorders.allObjects where other !== self && other.isRecording {
            other.stopRecording()
        }
        isRecording = true
        Self.activeRecorders += 1
        updateTitle()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self, self.isRecording else { return event }
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let key = UInt16(event.keyCode)
            if key == 53 { // Esc — cancel
                self.stopRecording()
                return nil
            }
            if key == 51 || key == 117 { // Delete / Forward-delete — clear
                if mods.isEmpty {
                    self.spec = nil
                    self.onChange?(nil)
                    self.stopRecording()
                    return nil
                }
            }
            let carbon = self.carbonModifiers(from: mods)
            guard carbon != 0 else { return nil } // ignore bare keys
            self.spec = HotkeySpec(keyCode: UInt32(key), modifiers: carbon)
            self.onChange?(self.spec)
            self.stopRecording()
            return nil
        }
    }

    func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        Self.activeRecorders = max(0, Self.activeRecorders - 1)
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        updateTitle()
    }

    private func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.command) { m |= HotkeySpec.cmd }
        if flags.contains(.shift) { m |= HotkeySpec.shift }
        if flags.contains(.option) { m |= HotkeySpec.option }
        if flags.contains(.control) { m |= HotkeySpec.control }
        return m
    }
}
