// SPDX-License-Identifier: MIT
import AppKit
import ApplicationServices
import ClipCatCore

/// Global actions that can be bound to shortcuts.
enum HotkeyAction: String, CaseIterable {
    case popup
    case pastePlain
    case favorite
    case preview
    case stack
    case stackAdd
    case stackPaste
    case stackKeyModeToggle
    case stackAfterCycle
    case captureText
    case captureTranslate
    case newNote
    case delete
    case pin
    case copyTranslate
    case openSettings
    case openFavorites
    case openNotes
    case toggleQuickBar
    case toggleIgnore
}

protocol HotkeyCenterDelegate: AnyObject {
    /// A global hotkey was pressed. Return true to consume the event.
    func hotkeyDown(_ action: HotkeyAction, spec: HotkeySpec) -> Bool
    /// The key of a consumed hotkey was released.
    func hotkeyUp(_ action: HotkeyAction)
    /// Key events while a hold-to-paste gesture is active. Return true to consume.
    func holdModeKeyDown(keyCode: UInt32, flags: CGEventFlags, isRepeat: Bool) -> Bool
    /// Key events while the Stack panel is open (e.g. plain ⌘V in ⌘ keys mode). Return true to consume.
    func stackKeyDown(keyCode: UInt32, flags: CGEventFlags, isRepeat: Bool) -> Bool
    /// Modifier flags changed anywhere.
    func modifierFlagsChanged(_ flags: CGEventFlags)
    /// Second press of a modifier double-tap began (user is now holding it).
    func modifierDoubleTapPressBegan(_ modifier: String)
    /// Second press released. heldLong == true when the press lasted beyond the tap threshold.
    func modifierDoubleTapReleased(_ modifier: String, heldLong: Bool)
    /// Caps Lock was double-tapped.
    func capsLockDoubleTapped()
    /// An unassigned chord: check custom transform shortcuts. Return true to consume.
    func shortcutMatched(spec: HotkeySpec) -> Bool
}

/// Registers/observes global shortcuts with a CGEventTap. Requires Accessibility permission.
final class HotkeyCenter {
    weak var delegate: HotkeyCenterDelegate?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var specToAction: [HotkeySpec: HotkeyAction] = [:]
    private var pressedActions: [UInt32: HotkeyAction] = [:]

    // Double-tap state machine
    private var lastFlags: CGEventFlags = []
    private var pendingTapModifier: String?
    private var pendingTapTime: CFTimeInterval = 0
    private var firstPressModifier: String?
    private var firstPressTime: CFTimeInterval = 0
    private var chordModifier: String?
    private var chordPressTime: CFTimeInterval = 0
    /// Second press of a modifier: wait briefly to see whether it is a chord (⌘C) or a real double-tap.
    private var doubleTapCandidate: String?
    private var doubleTapCandidateStart: CFTimeInterval = 0
    private var doubleTapTimer: DispatchWorkItem?
    private var lastCapsTime: CFTimeInterval = 0

    private let doubleTapThreshold: CFTimeInterval = 0.5
    private let tapDurationThreshold: CFTimeInterval = 0.35

    /// Maps settings keys to actions.
    static let actionForKey: [(HotkeyAction, SettingKey)] = [
        (.popup, .hotkeyPopup),
        (.pastePlain, .hotkeyPastePlain),
        (.favorite, .hotkeyFavorite),
        (.preview, .hotkeyPreview),
        (.stack, .hotkeyStack),
        (.stackAdd, .hotkeyStackAdd),
        (.stackPaste, .hotkeyStackPaste),
        (.stackKeyModeToggle, .hotkeyStackKeyModeToggle),
        (.stackAfterCycle, .hotkeyStackAfterCycle),
        (.captureText, .hotkeyCaptureText),
        (.captureTranslate, .hotkeyCaptureTranslate),
        (.newNote, .hotkeyNewNote),
        (.delete, .hotkeyDelete),
        (.pin, .hotkeyPin),
        (.copyTranslate, .hotkeyCopyTranslate),
        (.openSettings, .hotkeyOpenSettings),
        (.openFavorites, .hotkeyOpenFavorites),
        (.openNotes, .hotkeyOpenNotes),
        (.toggleQuickBar, .hotkeyToggleQuickBar),
        (.toggleIgnore, .hotkeyToggleIgnore),
    ]

    func reload(settings: SettingsStore) {
        var map: [HotkeySpec: HotkeyAction] = [:]
        for (action, key) in HotkeyCenter.actionForKey {
            if let spec = HotkeySpec.parse(settings.string(key)) {
                map[spec] = action
            }
        }
        specToAction = map
    }

    static func loadSpecs(settings: SettingsStore) -> [HotkeyAction: HotkeySpec] {
        var result: [HotkeyAction: HotkeySpec] = [:]
        for (action, key) in actionForKey {
            if let spec = HotkeySpec.parse(settings.string(key)) { result[action] = spec }
        }
        return result
    }

    var isRunning: Bool { eventTap != nil }

    /// Creates the event tap. Returns false when Accessibility is not granted.
    @discardableResult
    func start() -> Bool {
        guard eventTap == nil else { return true }
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
            | (1 << CGEventType.leftMouseDown.rawValue)
            | (1 << CGEventType.rightMouseDown.rawValue)
            | (1 << CGEventType.otherMouseDown.rawValue)
            | (1 << CGEventType.scrollWheel.rawValue)
        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, info -> Unmanaged<CGEvent>? in
                guard let info else { return Unmanaged.passUnretained(event) }
                let center = Unmanaged<HotkeyCenter>.fromOpaque(info).takeUnretainedValue()
                return center.handle(type: type, event: event)
            },
            userInfo: userInfo
        ) else {
            return false
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        eventTap = tap
        runLoopSource = source
        return true
    }

    func stop() {
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
            CFMachPortInvalidate(eventTap)
        }
        eventTap = nil
        runLoopSource = nil
        pressedActions.removeAll()
    }

    // MARK: - Event handling

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // Ignore synthetic events generated by ClipCat itself (paste, typing, transforms).
        if event.getIntegerValueField(.eventSourceUserData) == PasteEngine.syntheticEventTag {
            return Unmanaged.passUnretained(event)
        }
        // Let a shortcut recorder in Settings receive the keys it is trying to record.
        if ShortcutRecorderButton.isRecordingAnywhere {
            return Unmanaged.passUnretained(event)
        }
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: true) }
            return Unmanaged.passUnretained(event)
        case .flagsChanged:
            handleFlagsChanged(event)
            return Unmanaged.passUnretained(event)
        case .keyDown:
            return handleKeyDown(event) ? nil : Unmanaged.passUnretained(event)
        case .keyUp:
            return handleKeyUp(event) ? nil : Unmanaged.passUnretained(event)
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel:
            // Mouse chords such as ⌘-click or ⌘-scroll must not leave a modifier-only double-tap pending.
            noteNonModifierKeyDown()
            return Unmanaged.passUnretained(event)
        default:
            return Unmanaged.passUnretained(event)
        }
    }

    private func carbonModifiers(from flags: CGEventFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.maskCommand) { m |= HotkeySpec.cmd }
        if flags.contains(.maskShift) { m |= HotkeySpec.shift }
        if flags.contains(.maskAlternate) { m |= HotkeySpec.option }
        if flags.contains(.maskControl) { m |= HotkeySpec.control }
        return m
    }

    private func handleKeyDown(_ event: CGEvent) -> Bool {
        let keyCode = UInt32(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        let spec = HotkeySpec(keyCode: keyCode, modifiers: carbonModifiers(from: flags))

        // A non-modifier key turns any in-progress modifier gesture into a normal chord (e.g. ⌘C then ⌘V).
        noteNonModifierKeyDown()

        // 1) keys while a hold-to-paste gesture is active (V, arrows, Esc...)
        if delegate?.holdModeKeyDown(keyCode: keyCode, flags: flags, isRepeat: isRepeat) ?? false {
            return true
        }
        // 1b) plain ⌘V while the Stack is open in ⌘ keys mode
        if delegate?.stackKeyDown(keyCode: keyCode, flags: flags, isRepeat: isRepeat) ?? false {
            return true
        }
        if isRepeat { return false }

        // 2) configured global actions
        if let action = specToAction[spec] {
            if delegate?.hotkeyDown(action, spec: spec) ?? false {
                pressedActions[keyCode] = action
                return true
            }
            return false
        }

        // 3) custom transform shortcuts
        if delegate?.shortcutMatched(spec: spec) ?? false {
            return true
        }
        return false
    }

    private func handleKeyUp(_ event: CGEvent) -> Bool {
        let keyCode = UInt32(event.getIntegerValueField(.keyboardEventKeycode))
        if let action = pressedActions.removeValue(forKey: keyCode) {
            delegate?.hotkeyUp(action)
            return true
        }
        return false
    }

    private func handleFlagsChanged(_ event: CGEvent) {
        let now = ProcessInfo.processInfo.systemUptime
        let newFlags = event.flags
        let oldFlags = lastFlags
        lastFlags = newFlags

        // Caps Lock double tap
        let capsWas = oldFlags.contains(.maskAlphaShift)
        let capsNow = newFlags.contains(.maskAlphaShift)
        if capsWas != capsNow {
            if now - lastCapsTime < doubleTapThreshold {
                lastCapsTime = 0
                delegate?.capsLockDoubleTapped()
            } else {
                lastCapsTime = now
            }
        }

        let modifiers: [(name: String, flag: CGEventFlags)] = [
            ("cmd", .maskCommand),
            ("opt", .maskAlternate),
            ("ctrl", .maskControl),
            ("shift", .maskShift),
        ]
        for (name, flag) in modifiers {
            let wasDown = oldFlags.contains(flag)
            let isDown = newFlags.contains(flag)
            if isDown && !wasDown {
                modifierPressed(name, now: now)
            } else if !isDown && wasDown {
                modifierReleased(name, now: now)
            }
        }

        delegate?.modifierFlagsChanged(newFlags)
    }

    private func flag(forModifier name: String) -> CGEventFlags? {
        switch name {
        case "cmd": return .maskCommand
        case "opt": return .maskAlternate
        case "ctrl": return .maskControl
        case "shift": return .maskShift
        default: return nil
        }
    }

    private func modifierPressed(_ name: String, now: CFTimeInterval) {
        cancelDoubleTapTimer()
        doubleTapCandidate = nil
        if NSEvent.pressedMouseButtons != 0 {
            pendingTapModifier = nil
            firstPressModifier = nil
            return
        }
        if let pending = pendingTapModifier, pending == name, now - pendingTapTime < doubleTapThreshold, chordModifier == nil {
            pendingTapModifier = nil
            // Delay opening until we know this press is not the modifier of a chord like ⌘V.
            doubleTapCandidate = name
            doubleTapCandidateStart = now
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.doubleTapCandidate == name else { return }
                if let flag = self.flag(forModifier: name), !self.lastFlags.contains(flag) {
                    self.doubleTapCandidate = nil
                    return
                }
                self.doubleTapCandidate = nil
                self.chordModifier = name
                self.chordPressTime = now
                self.delegate?.modifierDoubleTapPressBegan(name)
            }
            doubleTapTimer = work
            DispatchQueue.main.asyncAfter(deadline: .now() + tapDurationThreshold, execute: work)
        } else {
            pendingTapModifier = nil
            firstPressModifier = name
            firstPressTime = now
        }
    }

    private func modifierReleased(_ name: String, now: CFTimeInterval) {
        if NSEvent.pressedMouseButtons != 0 {
            if doubleTapCandidate == name { cancelDoubleTapTimer() }
            doubleTapCandidate = nil
            pendingTapModifier = nil
            firstPressModifier = nil
            return
        }
        if doubleTapCandidate == name {
            cancelDoubleTapTimer()
            doubleTapCandidate = nil
            // Quick double-tap (not held): open the popup in stay-open mode.
            delegate?.modifierDoubleTapPressBegan(name)
            delegate?.modifierDoubleTapReleased(name, heldLong: false)
        } else if let chord = chordModifier, chord == name {
            let held = now - chordPressTime
            chordModifier = nil
            delegate?.modifierDoubleTapReleased(name, heldLong: held >= tapDurationThreshold)
        } else if let first = firstPressModifier, first == name {
            let duration = now - firstPressTime
            firstPressModifier = nil
            if duration < tapDurationThreshold {
                pendingTapModifier = name
                pendingTapTime = now
            }
        }
    }

    /// Any regular key cancels a pending single/double modifier tap so chords are never mistaken for gestures.
    private func noteNonModifierKeyDown() {
        pendingTapModifier = nil
        firstPressModifier = nil
        if doubleTapCandidate != nil {
            cancelDoubleTapTimer()
            doubleTapCandidate = nil
        }
    }

    private func cancelDoubleTapTimer() {
        doubleTapTimer?.cancel()
        doubleTapTimer = nil
    }
}
