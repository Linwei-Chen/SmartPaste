// SPDX-License-Identifier: MIT
// Small synthetic input / window inspection helper for ClipCat E2E checks.
// Build: swiftc -O scripts/e2e/input.swift -o /tmp/clipcat-e2e-input
// Usage:
//   input key <keycode> <cmd|shift|opt|ctrl>[,..]      (e.g. input key 19 cmd,shift)
//   input keydown <keycode> <mods>
//   input keyup <keycode> <mods>
//   input type <text>
//   input keypid <pid> <keycode> <mods>
//   input typepid <pid> <text>
//   input clickpid <pid> <x> <y>
//   input move <x> <y>
//   input drag <x1> <y1> <x2> <y2>
//   input click <x> <y>
//   input rclick <x> <y>
//   input doubletap <cmd|shift|opt|ctrl>
//   input modifier <cmd|shift|opt|ctrl> <down|up>
//   input windows [ownerFilter]
import CoreGraphics
import Foundation

func flags(_ spec: String) -> CGEventFlags {
    var f: CGEventFlags = []
    for part in spec.split(separator: ",") {
        switch part.trimmingCharacters(in: .whitespaces).lowercased() {
        case "cmd", "command": f.insert(.maskCommand)
        case "shift": f.insert(.maskShift)
        case "opt", "option", "alt": f.insert(.maskAlternate)
        case "ctrl", "control": f.insert(.maskControl)
        default: break
        }
    }
    return f
}

func postKey(_ code: CGKeyCode, _ f: CGEventFlags, down: Bool) {
    guard let e = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: code, keyDown: down) else { return }
    e.flags = f
    e.post(tap: .cghidEventTap)
}


func postKeyToPID(_ pid: pid_t, _ code: CGKeyCode, _ f: CGEventFlags, down: Bool) {
    guard let e = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: code, keyDown: down) else { return }
    e.flags = f
    e.postToPid(pid)
}

func postTypeToPID(_ pid: pid_t, _ text: String) {
    let src = CGEventSource(stateID: .hidSystemState)
    let units = Array(text.utf16)
    var idx = 0
    while idx < units.count {
        let chunk = Array(units[idx..<min(idx + 20, units.count)])
        if let down = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: true) {
            down.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
            down.postToPid(pid)
        }
        usleep(15000)
        if let up = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: false) {
            up.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
            up.postToPid(pid)
        }
        usleep(15000)
        idx += 20
    }
}

func postMouse(_ type: CGEventType, _ p: CGPoint) {
    if let e = CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type, mouseCursorPosition: p, mouseButton: .left) {
        e.post(tap: .cghidEventTap)
    }
    usleep(30000)
}

let args = CommandLine.arguments.dropFirst()
guard let cmd = args.first else { exit(2) }
let rest = Array(args.dropFirst())
switch cmd {
case "key":
    guard rest.count >= 2, let code = UInt16(rest[0]) else { exit(2) }
    let f = flags(rest[1])
    postKey(code, f, down: true)
    usleep(60000)
    postKey(code, f, down: false)
    usleep(40000)
case "keydown":
    guard rest.count >= 2, let code = UInt16(rest[0]) else { exit(2) }
    postKey(code, flags(rest[1]), down: true)
case "keyup":
    guard rest.count >= 2, let code = UInt16(rest[0]) else { exit(2) }
    postKey(code, flags(rest[1]), down: false)
case "type":
    guard rest.count >= 1 else { exit(2) }
    let text = rest.joined(separator: " ")
    let src = CGEventSource(stateID: .hidSystemState)
    let units = Array(text.utf16)
    var idx = 0
    while idx < units.count {
        let chunk = Array(units[idx..<min(idx + 20, units.count)])
        if let down = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: true) {
            down.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
            down.post(tap: .cghidEventTap)
        }
        usleep(15000)
        if let up = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: false) {
            up.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
            up.post(tap: .cghidEventTap)
        }
        usleep(15000)
        idx += 20
    }
case "keypid":
    guard rest.count >= 3, let pid = Int32(rest[0]), let code = UInt16(rest[1]) else { exit(2) }
    let f = flags(rest[2])
    postKeyToPID(pid, code, f, down: true)
    usleep(50000)
    postKeyToPID(pid, code, f, down: false)
    usleep(30000)
case "typepid":
    guard rest.count >= 2, let pid = Int32(rest[0]) else { exit(2) }
    postTypeToPID(pid, rest.dropFirst().joined(separator: " "))
case "clickpid":
    guard rest.count >= 3, let pid = Int32(rest[0]), let x = Double(rest[1]), let y = Double(rest[2]) else { exit(2) }
    let src = CGEventSource(stateID: .hidSystemState)
    let pt = CGPoint(x: x, y: y)
    for (t, pause) in [(CGEventType.mouseMoved, 20), (.leftMouseDown, 40), (.leftMouseUp, 40)] {
        if let e = CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: pt, mouseButton: .left) { e.postToPid(pid) }
        usleep(UInt32(pause * 1000))
    }
case "move":
    guard rest.count >= 2, let x = Double(rest[0]), let y = Double(rest[1]) else { exit(2) }
    postMouse(.mouseMoved, CGPoint(x: x, y: y))
case "drag":
    guard rest.count >= 4, let x1 = Double(rest[0]), let y1 = Double(rest[1]), let x2 = Double(rest[2]), let y2 = Double(rest[3]) else { exit(2) }
    let src = CGEventSource(stateID: .hidSystemState)
    func move(_ type: CGEventType, _ x: Double, _ y: Double) {
        if let e = CGEvent(mouseEventSource: src, mouseType: type, mouseCursorPosition: CGPoint(x: x, y: y), mouseButton: .left) {
            e.post(tap: .cghidEventTap)
        }
        usleep(30000)
    }
    move(.mouseMoved, x1, y1)
    move(.leftMouseDown, x1, y1)
    for i in 1...12 {
        let t = Double(i) / 12.0
        move(.leftMouseDragged, x1 + (x2 - x1) * t, y1 + (y2 - y1) * t)
    }
    move(.leftMouseUp, x2, y2)
case "modifier":
    guard rest.count >= 2 else { exit(2) }
    let name = rest[0], down = rest[1] == "down"
    let key: CGKeyCode
    switch name {
    case "cmd": key = 55
    case "shift": key = 56
    case "opt": key = 58
    case "ctrl": key = 59
    default: exit(2)
    }
    let f = down ? flags(name) : []
    if let e = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: key, keyDown: true) {
        e.type = .flagsChanged
        e.flags = f
        e.post(tap: .cghidEventTap)
    }
case "doubletap":
    guard let name = rest.first else { exit(2) }
    let key: CGKeyCode
    let f: CGEventFlags
    switch name {
    case "cmd": key = 55; f = .maskCommand
    case "shift": key = 56; f = .maskShift
    case "opt": key = 58; f = .maskAlternate
    case "ctrl": key = 59; f = .maskControl
    default: exit(2)
    }
    let src = CGEventSource(stateID: .hidSystemState)
    func flags(_ flags: CGEventFlags) {
        if let e = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: true) {
            e.type = .flagsChanged
            e.flags = flags
            e.post(tap: .cghidEventTap)
        }
        usleep(80_000)
    }
    flags(f); flags([]); flags(f); flags([])
case "click":
    guard rest.count >= 2, let x = Double(rest[0]), let y = Double(rest[1]) else { exit(2) }
    postMouse(.mouseMoved, CGPoint(x: x, y: y))
    postMouse(.leftMouseDown, CGPoint(x: x, y: y))
    postMouse(.leftMouseUp, CGPoint(x: x, y: y))
case "rclick":
    guard rest.count >= 2, let x = Double(rest[0]), let y = Double(rest[1]) else { exit(2) }
    let src = CGEventSource(stateID: .hidSystemState)
    postMouse(.mouseMoved, CGPoint(x: x, y: y))
    if let d = CGEvent(mouseEventSource: src, mouseType: .rightMouseDown, mouseCursorPosition: CGPoint(x: x, y: y), mouseButton: .right) { d.post(tap: .cghidEventTap) }
    usleep(40000)
    if let u = CGEvent(mouseEventSource: src, mouseType: .rightMouseUp, mouseCursorPosition: CGPoint(x: x, y: y), mouseButton: .right) { u.post(tap: .cghidEventTap) }
    usleep(40000)
case "windows":
    let filter = rest.first ?? "SmartPaste"
    if let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] {
        for w in list {
            let owner = w[kCGWindowOwnerName as String] as? String ?? ""
            let layer = w[kCGWindowLayer as String] as? Int ?? -1
            let bounds = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
            let title = w[kCGWindowName as String] as? String ?? ""
            if owner.localizedCaseInsensitiveContains(filter) {
                print("owner=\(owner) layer=\(layer) bounds=\(bounds) title=\(title)")
            }
        }
    }
default:
    exit(2)
}
