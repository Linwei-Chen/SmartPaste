// SPDX-License-Identifier: MIT
import AppKit

final class ToastPanel: NSPanel {
    var onClick: (() -> Void)?

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, let handler = onClick {
            onClick = nil
            handler()
            return
        }
        super.sendEvent(event)
    }
}

/// Small transient HUD message (e.g. "Added to Favorites"). Optionally clickable.
enum Toast {
    private static var current: ToastPanel?
    private static var hideWork: DispatchWorkItem?

    static func show(_ message: String, duration: TimeInterval = 1.2, on preferredScreen: NSScreen? = nil, onClick: (() -> Void)? = nil) {
        hideWork?.cancel()
        current?.orderOut(nil)

        let label = NSTextField(labelWithString: message)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .labelColor
        label.alignment = .center
        label.sizeToFit()
        let width = max(80, label.frame.width + 36)
        let height: CGFloat = 34

        let panel = ToastPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                               styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = onClick == nil
        panel.onClick = onClick
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        WindowPrivacy.apply(to: panel)

        let container = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        container.wantsLayer = true
        container.layer?.cornerRadius = height / 2
        container.layer?.masksToBounds = true
        let effect = NSVisualEffectView(frame: container.bounds)
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.autoresizingMask = [.width, .height]
        container.addSubview(effect)
        label.frame = NSRect(x: (width - label.frame.width) / 2, y: (height - label.frame.height) / 2,
                             width: label.frame.width, height: label.frame.height)
        effect.addSubview(label)
        panel.contentView = container

        let mouse = NSEvent.mouseLocation
        let keyScreen = NSApp.keyWindow?.screen ?? NSApp.mainWindow?.screen
        let screen = preferredScreen ?? keyScreen
            ?? NSScreen.screens.first(where: { $0.frame.contains(mouse) })
            ?? NSScreen.main ?? NSScreen.screens.first!
        let visible = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: visible.midX - width / 2, y: visible.maxY - height - 60))
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        current = panel

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 1
        }
        let work = DispatchWorkItem { [weak panel] in
            guard let panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.25
                panel.animator().alphaValue = 0
            }, completionHandler: {
                panel.orderOut(nil)
                if Toast.current === panel { Toast.current = nil }
            })
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }
}
