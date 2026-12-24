// SPDX-License-Identifier: MIT
import Foundation

/// Helpers for the Markdown-based note editor.
public enum NotesMarkdown {

    /// First non-empty line of a note, with Markdown syntax stripped.
    public static func title(from content: String) -> String {
        for line in content.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            let cleaned = BuiltinTransforms.removeMarkdown(trimmed).trimmingCharacters(in: .whitespaces)
            if !cleaned.isEmpty { return String(cleaned.prefix(60)) }
        }
        return ""
    }

    public static func lineCount(_ content: String) -> Int {
        content.components(separatedBy: "\n").count
    }

    public static func nonEmptyLineCount(_ content: String) -> Int {
        content.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
    }

    /// Toggles "- [ ]" ↔ "- [x]" on the given 0-based line index.
    public static func toggleChecklistLine(in content: String, line index: Int) -> String {
        var lines = content.components(separatedBy: "\n")
        guard lines.indices.contains(index) else { return content }
        let line = lines[index]
        if let r = line.range(of: "- [ ]") {
            lines[index] = line.replacingCharacters(in: r, with: "- [x]")
        } else if let r = line.range(of: "- [x]") {
            lines[index] = line.replacingCharacters(in: r, with: "- [ ]")
        } else if let r = line.range(of: "- [X]") {
            lines[index] = line.replacingCharacters(in: r, with: "- [ ]")
        }
        return lines.joined(separator: "\n")
    }

    /// Wraps a substring with a marker (e.g. "**"), toggling it off when already wrapped.
    public static func toggleWrap(_ text: String, range: NSRange, marker: String) -> (String, NSRange)? {
        let ns = text as NSString
        guard range.location != NSNotFound, range.location + range.length <= ns.length else { return nil }
        let inner = ns.substring(with: range)
        let before = ns.substring(to: range.location)
        let after = ns.substring(from: range.location + range.length)

        if before.hasSuffix(marker) && after.hasPrefix(marker) {
            let newBefore = String(before.dropLast(marker.count))
            let newText = newBefore + inner + String(after.dropFirst(marker.count))
            return (newText, NSRange(location: max(0, range.location - marker.count), length: inner.utf16.count))
        }
        if inner.hasPrefix(marker) && inner.hasSuffix(marker) && inner.count >= marker.count * 2 {
            let un = String(inner.dropFirst(marker.count).dropLast(marker.count))
            let newText = before + un + after
            return (newText, NSRange(location: range.location, length: un.utf16.count))
        }
        let newText = before + marker + inner + marker + after
        return (newText, NSRange(location: range.location + marker.count, length: inner.utf16.count))
    }
}
