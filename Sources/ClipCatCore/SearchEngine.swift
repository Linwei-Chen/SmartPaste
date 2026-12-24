// SPDX-License-Identifier: MIT
import Foundation

public enum SearchMode: String, CaseIterable, Sendable {
    case exact
    case fuzzy
    case regex
    case mixed
}

public enum SearchEngine {
    /// Whether `text` matches `query` under the given search mode.
    public static func matches(query: String, in text: String, mode: SearchMode) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return true }
        switch mode {
        case .exact:
            return text.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        case .fuzzy:
            return fuzzyMatch(query: q, in: text)
        case .regex:
            return regexMatch(query: q, in: text)
        case .mixed:
            if text.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil { return true }
            if regexMatch(query: q, in: text) { return true }
            return fuzzyMatch(query: q, in: text)
        }
    }

    /// Matches across multiple fields (title + text).
    public static func matches(query: String, fields: [String], mode: SearchMode) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return true }
        if fields.contains(where: { matches(query: q, in: $0, mode: mode) }) { return true }
        // Mixed also tries whole-query against the joined fields
        if mode == .fuzzy || mode == .mixed {
            return fuzzyMatch(query: q, in: fields.joined(separator: " "))
        }
        return false
    }

    /// Case-insensitive subsequence match: every character of query appears in order.
    public static func fuzzyMatch(query: String, in text: String) -> Bool {
        fuzzyMatchedIndices(query: query, in: text) != nil
    }

    /// Character indices in `text` matched by a fuzzy query, or nil when it does not match.
    private static func fuzzyMatchedIndices(query: String, in text: String) -> [Int]? {
        let qChars = Array(query.lowercased()).filter { !$0.isWhitespace }
        if qChars.isEmpty { return [] }
        let chars = Array(text)
        if qChars.count > chars.count { return nil }
        var matched: [Int] = []
        matched.reserveCapacity(qChars.count)
        var qi = 0
        for (index, ch) in chars.enumerated() {
            if String(ch).lowercased() == String(qChars[qi]) {
                matched.append(index)
                qi += 1
                if qi == qChars.count { return matched }
            }
        }
        return nil
    }

    public static func regexMatch(query: String, in text: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: query, options: [.caseInsensitive]) else {
            return false
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }

    /// Returns the UTF-16 ranges to highlight for a query inside a string.
    public static func highlightRanges(query: String, in text: String, mode: SearchMode) -> [NSRange] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        switch mode {
        case .exact:
            return exactRanges(query: q, text: text)
        case .regex:
            return regexRanges(query: q, in: text)
        case .fuzzy, .mixed:
            let exact = exactRanges(query: q, text: text)
            if !exact.isEmpty { return exact }
            let regex = regexRanges(query: q, in: text)
            if !regex.isEmpty { return regex }
            return fuzzyRanges(query: q, in: text)
        }
    }

    private static func exactRanges(query: String, text: String) -> [NSRange] {
        var result: [NSRange] = []
        let ns = text as NSString
        var searchRange = NSRange(location: 0, length: ns.length)
        while searchRange.length > 0 {
            let r = ns.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], range: searchRange)
            if r.location == NSNotFound { break }
            result.append(r)
            let next = r.location + max(r.length, 1)
            if next >= ns.length { break }
            searchRange = NSRange(location: next, length: ns.length - next)
        }
        return result
    }

    private static func regexRanges(query: String, in text: String) -> [NSRange] {
        guard let regex = try? NSRegularExpression(pattern: query, options: [.caseInsensitive]) else { return [] }
        let full = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, options: [], range: full).map(\.range).filter { $0.length > 0 }
    }

    private static func fuzzyRanges(query: String, in text: String) -> [NSRange] {
        guard let indices = fuzzyMatchedIndices(query: query, in: text), !indices.isEmpty else { return [] }
        let chars = Array(text)
        var offsets: [Int] = []
        offsets.reserveCapacity(chars.count + 1)
        var utf16Offset = 0
        for ch in chars {
            offsets.append(utf16Offset)
            utf16Offset += String(ch).utf16.count
        }
        offsets.append(utf16Offset)

        var ranges: [NSRange] = []
        var start: Int?
        var end = 0
        for index in indices {
            let location = offsets[index]
            let length = offsets[index + 1] - location
            if start != nil, end == location {
                end = location + length
            } else {
                if let s = start {
                    ranges.append(NSRange(location: s, length: end - s))
                }
                start = location
                end = location + length
            }
        }
        if let s = start {
            ranges.append(NSRange(location: s, length: end - s))
        }
        return ranges
    }
}
