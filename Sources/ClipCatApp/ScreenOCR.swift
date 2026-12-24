// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore
import CoreGraphics

// MARK: - Selection overlay

final class SelectionOverlayWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class SelectionView: NSView {
    weak var overlayWindow: NSWindow?
    var onComplete: ((NSRect?) -> Void)?

    private var startPoint: NSPoint?    // global Cocoa screen coordinates
    private var currentPoint: NSPoint?
    private var snappedRect: NSRect?    // global Cocoa screen coordinates

    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { false }

    // Allow starting a selection on a screen that does not own the key window (multi-monitor).
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    private func screenPoint(_ event: NSEvent) -> NSPoint {
        guard let window = overlayWindow ?? self.window else { return .zero }
        return window.convertPoint(toScreen: event.locationInWindow)
    }

    override func mouseDown(with event: NSEvent) {
        if let snapped = snappedRect {
            onComplete?(snapped)
            return
        }
        let p = screenPoint(event)
        startPoint = p
        currentPoint = p
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        currentPoint = screenPoint(event)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if let snapped = snappedRect {
            onComplete?(snapped)
            return
        }
        guard let s = startPoint else { onComplete?(nil); return }
        let c = screenPoint(event)
        let rect = ScreenGeometry.selectionRect(from: s, to: c)
        if rect.width < 5 || rect.height < 5 {
            onComplete?(nil)
        } else {
            onComplete?(rect)
        }
    }

    override func keyDown(with event: NSEvent) {
        let key = event.keyCode
        if key == 53 { // Esc
            onComplete?(nil)
            return
        }
        if key == 49 && event.modifierFlags.intersection([.command, .option, .control]).isEmpty { // Space — snap to window
            if let rect = Self.windowRectUnderMouse() {
                snappedRect = rect
                startPoint = nil
                currentPoint = nil
                needsDisplay = true
            }
            return
        }
        if (key == 36 || key == 76), let snapped = snappedRect {
            onComplete?(snapped)
            return
        }
    }

    private var selectionGlobalRect: NSRect? {
        if let snapped = snappedRect { return snapped }
        guard let s = startPoint, let c = currentPoint else { return nil }
        return ScreenGeometry.selectionRect(from: s, to: c)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let global = selectionGlobalRect, let window = overlayWindow ?? self.window else {
            NSColor.black.withAlphaComponent(0.28).setFill()
            bounds.fill()
            drawHint()
            return
        }
        let local = window.convertFromScreen(global)
        let path = NSBezierPath(rect: bounds)
        path.appendRect(local)
        path.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.28).setFill()
        path.fill()

        NSColor.white.setStroke()
        let border = NSBezierPath(rect: local.insetBy(dx: 0.5, dy: 0.5))
        border.lineWidth = 1
        border.stroke()

        // Dimension pill
        let dim = "\(Int(global.width)) × \(Int(global.height))"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let size = (dim as NSString).size(withAttributes: attrs)
        var textOrigin = NSPoint(x: local.minX + 4, y: local.maxY - size.height - 4)
        if textOrigin.y < local.minY { textOrigin.y = local.minY + 2 }
        NSColor.black.withAlphaComponent(0.65).setFill()
        NSBezierPath(roundedRect: NSRect(x: textOrigin.x - 4, y: textOrigin.y - 2, width: size.width + 8, height: size.height + 4),
                     xRadius: 4, yRadius: 4).fill()
        (dim as NSString).draw(at: textOrigin, withAttributes: attrs)
    }

    private func drawHint() {
        let hint = L("Drag to select · Space: snap to window · Esc: cancel",
                     "拖动选择区域 · 空格：选中窗口 · Esc：取消")
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let size = (hint as NSString).size(withAttributes: attrs)
        let origin = NSPoint(x: (bounds.width - size.width) / 2, y: 60)
        NSColor.black.withAlphaComponent(0.6).setFill()
        NSBezierPath(roundedRect: NSRect(x: origin.x - 12, y: origin.y - 6, width: size.width + 24, height: size.height + 12),
                     xRadius: 8, yRadius: 8).fill()
        (hint as NSString).draw(at: origin, withAttributes: attrs)
    }

    /// Finds the topmost normal window under the mouse (other than ClipCat) in global Cocoa coordinates.
    static func windowRectUnderMouse() -> NSRect? {
        let mouse = NSEvent.mouseLocation
        let mainHeight = CGDisplayBounds(CGMainDisplayID()).height
        let cgPoint = CGPoint(x: mouse.x, y: mainHeight - mouse.y)
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        let selfPID = ProcessInfo.processInfo.processIdentifier
        for info in list {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0 else { continue }
            if let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t, ownerPID == selfPID { continue }
            guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary else { continue }
            var cgRect = CGRect.zero
            guard CGRectMakeWithDictionaryRepresentation(boundsDict as CFDictionary, &cgRect) else { continue }
            if cgRect.width < 10 || cgRect.height < 10 { continue }
            if cgRect.contains(cgPoint) {
                return ScreenGeometry.cocoaRect(fromCG: cgRect, mainHeight: mainHeight)
            }
        }
        return nil
    }
}

final class SelectionSession {
    private var windows: [SelectionOverlayWindow] = []
    private let completion: (NSRect?) -> Void
    private var finished = false

    init(completion: @escaping (NSRect?) -> Void) {
        self.completion = completion
    }

    func start() {
        let mouse = NSEvent.mouseLocation
        var keyWindow: SelectionOverlayWindow?
        for screen in NSScreen.screens {
            let window = SelectionOverlayWindow(contentRect: screen.frame,
                                                styleMask: [.borderless, .nonactivatingPanel],
                                                backing: .buffered, defer: false)
            window.level = .screenSaver
            window.isFloatingPanel = true
            window.hidesOnDeactivate = false
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.ignoresMouseEvents = false
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            let view = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.overlayWindow = window
            view.onComplete = { [weak self] rect in self?.finish(rect) }
            window.contentView = view
            windows.append(window)
            if screen.frame.contains(mouse) { keyWindow = window }
        }
        for window in windows {
            if window === keyWindow {
                window.makeKeyAndOrderFront(nil)
                window.makeFirstResponder(window.contentView)
            } else {
                window.orderFrontRegardless()
            }
        }
        NSCursor.crosshair.push()
    }

    private func finish(_ rect: NSRect?) {
        guard !finished else { return }
        finished = true
        NSCursor.pop()
        for window in windows { window.orderOut(nil) }
        windows.removeAll()
        completion(rect)
    }
}

// MARK: - Screen capture & OCR helper invocation

/// Runs capture + Vision OCR in a separate helper executable so heavy frameworks are not
/// kept in the main app's memory when idle.
enum ScreenOCR {
    private static func helperURL() -> URL? {
        let fm = FileManager.default
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/ClipCatOCRTool")
        if fm.isExecutableFile(atPath: bundled.path) { return bundled }
        if let exe = Bundle.main.executableURL {
            let sibling = exe.deletingLastPathComponent().appendingPathComponent("ClipCatOCRTool")
            if fm.isExecutableFile(atPath: sibling.path) { return sibling }
        }
        return nil
    }

    private static func run(_ arguments: [String], timeout: TimeInterval = 30, completion: @escaping (String?) -> Void) {
        guard let url = helperURL() else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let result = ProcessRunner.run(executable: url, arguments: arguments, stdin: nil, timeout: timeout)
            let text: String?
            if result.launched && !result.timedOut && result.status == 0 {
                text = result.stdoutString
            } else {
                text = nil
            }
            DispatchQueue.main.async { completion(text) }
        }
    }

    /// Captures a region (global Cocoa coordinates) and runs Vision OCR on it.
    /// Completion returns nil when capture failed, or the recognized text (possibly empty).
    static func captureText(rect: NSRect, languages: [String], completion: @escaping (String?) -> Void) {
        let center = NSPoint(x: rect.midX, y: rect.midY)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? NSScreen.main else {
            completion(nil)
            return
        }
        let screenFrame = screen.frame
        let scale = screen.backingScaleFactor
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        let displayID = CGDirectDisplayID(number?.uint32Value ?? 0)
        let args = ["capture",
                    "\(rect.minX)", "\(rect.minY)", "\(rect.width)", "\(rect.height)",
                    "\(screenFrame.minX)", "\(screenFrame.minY)", "\(screenFrame.width)", "\(screenFrame.height)",
                    "\(scale)", "\(displayID)", languages.joined(separator: ",")]
        run(args, completion: completion)
    }

    /// Runs Vision OCR on an image file (used for image items in the preview).
    static func recognizeImage(at path: String, languages: [String], completion: @escaping (String?) -> Void) {
        run(["ocr", path, languages.joined(separator: ",")], completion: completion)
    }
}
