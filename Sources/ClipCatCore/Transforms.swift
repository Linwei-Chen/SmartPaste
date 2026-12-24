// SPDX-License-Identifier: MIT
import Foundation

/// A built-in transformation: id, localized title, applicable kinds and a pure function.
public struct BuiltinTransformDef: Sendable {
    public let id: String
    public let titleEN: String
    public let titleZH: String
    /// nil = applies to every textual kind.
    public let kinds: Set<ContentKind>?
    public let apply: @Sendable (String) -> String

    public var title: String { Localization.pick(en: titleEN, zh: titleZH) }
}

/// Registry of all built-in transforms.
public enum BuiltinTransforms {

    // MARK: Registry

    public static let all: [BuiltinTransformDef] = [
        // Case
        def("upper", "UPPER", "全大写", apply: { $0.uppercased() }),
        def("lower", "lower", "全小写", apply: { $0.lowercased() }),
        def("titleCase", "Title Case", "首字母大写", apply: { titleCase($0) }),
        def("kebabCase", "kebab-case", "kebab-case", apply: { kebabCase($0) }),
        def("snakeCase", "snake_case", "snake_case", apply: { snakeCase($0) }),
        def("camelCase", "camelCase", "camelCase", apply: { camelCase($0) }),

        // Clean-up
        def("removeSpaces", "Remove all spaces", "去掉所有空格", apply: { removeAllSpaces($0) }),
        def("collapseSpaces", "Squash spaces", "合并多余空格/空行", apply: { collapseSpaces($0) }),
        def("trimLines", "Trim lines", "去掉行首行尾空白", apply: { trimLines($0) }),
        def("removeEmptyLines", "Drop empty lines", "删除空行", apply: { removeEmptyLines($0) }),
        def("dedupeLines", "Remove duplicate lines", "删除重复行", apply: { dedupeLines($0) }),
        def("sortLines", "Sort lines", "按行排序", apply: { sortLines($0) }),
        def("fixText", "Fix Text", "修复断行/连字", apply: { fixText($0) }),
        def("antiAI", "Anti-AI", "清理 AI 风格标点", apply: { antiAI($0) }),
        def("removeMarkdown", "Remove Markdown markup", "去掉 Markdown 标记", apply: { removeMarkdown($0) }),
        def("stripHTML", "Strip HTML", "去掉 HTML 标签", apply: { stripHTML($0) }),
        def("htmlToMarkdown", "MD", "转 Markdown", kinds: [.richText, .html], apply: { htmlToMarkdown($0) }),

        // Lists
        def("addBullets", "- a", "- 列表", apply: { addBullets($0) }),
        def("addNumbers", "1. a", "1. 编号列表", apply: { addNumbers($0) }),
        def("trailingComma", "a,", "行尾加逗号", apply: { trailingComma($0) }),
        def("removeCommas", "Remove commas", "去掉千分位逗号", apply: { $0.replacingOccurrences(of: ",", with: "") }),
        def("digitsOnly", "Digits only", "只保留数字", apply: { $0.filter { $0.isNumber } }),

        // Links
        def("linkNoParams", "No params", "去掉链接参数", kinds: [.link, .figma], apply: { linkNoParams($0) }),
        def("linkDomain", "Domain", "取域名", kinds: [.link, .figma], apply: { linkDomain($0) }),
        def("linkMarkdown", "MD", "Markdown 链接", kinds: [.link, .figma], apply: { linkMarkdown($0) }),

        // JSON
        def("jsonPretty", "Pretty", "格式化", kinds: [.json], apply: { jsonPretty($0) }),
        def("jsonMinify", "Minify", "压缩", kinds: [.json], apply: { jsonMinify($0) }),
        def("jsonKeys", "Keys", "列出顶层键", kinds: [.json], apply: { jsonKeys($0) }),

        // Colors
        def("colorRGB", "RGB", "RGB", kinds: [.color], apply: { colorRGB($0) }),
        def("colorHSL", "HSL", "HSL", kinds: [.color], apply: { colorHSL($0) }),
        def("colorSwiftUI", "SwiftUI", "SwiftUI", kinds: [.color], apply: { colorSwiftUI($0) }),
        def("colorCSS", "CSS", "CSS", kinds: [.color], apply: { colorCSS($0) }),

        // Encoding
        def("encodeBase64", "Base64", "Base64 编码", apply: { Data($0.utf8).base64EncodedString() }),
        def("decodeBase64", "Decode Base64", "Base64 解码", apply: { decodeBase64($0) }),
        def("urlEncode", "URL encode", "URL 编码", apply: { $0.addingPercentEncoding(withAllowedCharacters: .init(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")) ?? $0 }),
        def("urlDecode", "URL decode", "URL 解码", apply: { $0.removingPercentEncoding ?? $0 }),
    ]

    private static let byID: [String: BuiltinTransformDef] = {
        var map: [String: BuiltinTransformDef] = [:]
        for item in all { map[item.id] = item }
        return map
    }()

    private static func def(_ id: String, _ en: String, _ zh: String, kinds: Set<ContentKind>? = nil, apply: @escaping @Sendable (String) -> String) -> BuiltinTransformDef {
        BuiltinTransformDef(id: id, titleEN: en, titleZH: zh, kinds: kinds, apply: { apply($0) })
    }

    public static func definition(id: String) -> BuiltinTransformDef? {
        byID[id]
    }

    /// Applies a built-in transform by id. Returns nil for unknown ids.
    public static func apply(id: String, to text: String) -> String? {
        byID[id]?.apply(text)
    }

    public static func isApplicable(id: String, kind: ContentKind) -> Bool {
        guard let d = byID[id] else { return false }
        if let kinds = d.kinds { return kinds.contains(kind) }
        return kind.isTextual
    }

    /// Default "quick button" chips per kind (user can rearrange in settings).
    public static func defaultQuickButtons(for kind: ContentKind) -> [String] {
        switch kind {
        case .link, .figma:
            return ["linkNoParams", "linkDomain", "linkMarkdown"]
        case .json:
            return ["jsonPretty", "jsonMinify", "jsonKeys"]
        case .color:
            return ["colorRGB", "colorHSL", "colorSwiftUI", "colorCSS"]
        case .html, .richText:
            return ["htmlToMarkdown", "stripHTML"]
        case .markdown:
            return ["removeMarkdown", "fixText"]
        case .number, .card, .phone:
            return ["removeCommas", "digitsOnly", "trimLines"]
        case .code, .command:
            return ["trimLines", "collapseSpaces", "fixText"]
        case .email:
            return ["lower", "trimLines"]
        case .image, .video, .music, .file, .folder:
            return []
        default:
            return ["upper", "lower", "titleCase", "removeSpaces", "fixText", "antiAI", "removeMarkdown"]
        }
    }

    // MARK: - Case helpers

    static func titleCase(_ s: String) -> String {
        s.capitalized
    }

    static func words(_ s: String) -> [String] {
        s.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }

    static func kebabCase(_ s: String) -> String {
        words(s).map { $0.lowercased() }.joined(separator: "-")
    }

    static func snakeCase(_ s: String) -> String {
        words(s).map { $0.lowercased() }.joined(separator: "_")
    }

    static func camelCase(_ s: String) -> String {
        let w = words(s)
        guard let first = w.first else { return "" }
        let head = first.lowercased()
        let tail = w.dropFirst().map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }
        return head + tail.joined()
    }

    // MARK: - Clean-up

    static func removeAllSpaces(_ s: String) -> String {
        s.filter { !$0.isWhitespace }
    }

    static func collapseSpaces(_ s: String) -> String {
        let lines = s.components(separatedBy: "\n").map { line -> String in
            let collapsed = line.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
            return collapsed.trimmingCharacters(in: .whitespaces)
        }
        let joined = lines.joined(separator: "\n")
        return joined.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
    }

    static func trimLines(_ s: String) -> String {
        s.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
    }

    static func removeEmptyLines(_ s: String) -> String {
        s.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: "\n")
    }

    static func dedupeLines(_ s: String) -> String {
        var seen = Set<String>()
        return s.components(separatedBy: "\n").filter { seen.insert($0).inserted }.joined(separator: "\n")
    }

    static func sortLines(_ s: String) -> String {
        s.components(separatedBy: "\n").sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }.joined(separator: "\n")
    }

    private static func isCJKCharacter(_ ch: Character) -> Bool {
        guard let scalar = ch.unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x3000...0x303F, 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF,
             0xAC00...0xD7AF, 0xF900...0xFAFF, 0xFF00...0xFFEF, 0x20000...0x2FA1F:
            return true
        default:
            return false
        }
    }

    /// Rejoins lines broken by PDFs/screenshots, joins hyphenated words and fixes ligatures.
    static func fixText(_ s: String) -> String {
        var text = s.replacingOccurrences(of: "\r\n", with: "\n")
        for (lig, rep) in [("ﬁ", "fi"), ("ﬂ", "fl"), ("ﬀ", "ff"), ("ﬃ", "ffi"), ("ﬄ", "ffl"), ("ﬅ", "ft"), ("ﬆ", "st")] {
            text = text.replacingOccurrences(of: lig, with: rep)
        }
        var out: [String] = []
        var para: String?
        for rawLine in text.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                if let p = para { out.append(p); para = nil }
                out.append("")
                continue
            }
            if let p = para {
                if p.hasSuffix("-"), let before = p.dropLast().last, before.isLetter || before.isNumber {
                    para = String(p.dropLast()) + line
                } else if let last = p.last, let first = line.first,
                          isCJKCharacter(last), isCJKCharacter(first) {
                    para = p + line
                } else {
                    para = p + " " + line
                }
            } else {
                para = line
            }
        }
        if let p = para { out.append(p) }
        return out.joined(separator: "\n").replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
    }

    static func antiAI(_ s: String) -> String {
        var t = s
        for (a, b) in [("—", "-"), ("–", "-"), ("“", "\""), ("”", "\""), ("‘", "'"), ("’", "'"), ("…", "..."), ("\u{00A0}", " "), ("\u{200B}", ""), ("\u{200C}", ""), ("\u{200D}", ""), ("\u{FEFF}", "")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t
    }

    static func removeMarkdown(_ s: String) -> String {
        var t = s
        // code fences
        t = t.replacingOccurrences(of: "```[a-zA-Z0-9_-]*\\n?", with: "", options: .regularExpression)
        // images ![alt](url) → alt
        t = t.replacingOccurrences(of: "!\\[([^\\]]*)\\]\\([^)]*\\)", with: "$1", options: .regularExpression)
        // links [text](url) → text
        t = t.replacingOccurrences(of: "\\[([^\\]]+)\\]\\([^)]*\\)", with: "$1", options: .regularExpression)
        // headings
        t = t.replacingOccurrences(of: "(?m)^\\s{0,3}#{1,6}\\s+", with: "", options: .regularExpression)
        // blockquotes
        t = t.replacingOccurrences(of: "(?m)^\\s*>\\s?", with: "", options: .regularExpression)
        // list markers
        t = t.replacingOccurrences(of: "(?m)^\\s*[-*+]\\s+", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?m)^\\s*\\d+\\.\\s+", with: "", options: .regularExpression)
        // bold / italic / strikethrough / inline code; delimiters must not sit inside words
        // (so snake_case names and arithmetic like "2 * 3 * 4" are left untouched)
        t = t.replacingOccurrences(of: "(?<![\\p{L}\\p{N}*])\\*{1,3}(?!\\s)([^*]+?)(?<!\\s)\\*{1,3}(?![\\p{L}\\p{N}*])", with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?<![\\p{L}\\p{N}_])_{1,2}(?!\\s)([^_]+?)(?<!\\s)_{1,2}(?![\\p{L}\\p{N}_])", with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: "~~([^~]+)~~", with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: "`([^`]+)`", with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?m)^\\s*([-*_])\\s*\\1\\s*\\1[\\s\\1]*$", with: "", options: .regularExpression)
        return t
    }

    static func stripHTML(_ s: String) -> String {
        var t = s
        t = t.replacingOccurrences(of: "(?s)<script[^>]*>.*?</script>", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?s)<style[^>]*>.*?</style>", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
        t = t.replacingOccurrences(of: "</p>", with: "\n", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return decodeEntities(t).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func decodeEntities(_ s: String) -> String {
        var t = s
        let map = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&nbsp;": " "]
        for (k, v) in map { t = t.replacingOccurrences(of: k, with: v) }
        return t
    }

    static func htmlToMarkdown(_ s: String) -> String {
        var t = s
        t = t.replacingOccurrences(of: "(?s)<script[^>]*>.*?</script>", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?s)<style[^>]*>.*?</style>", with: "", options: .regularExpression)
        // links
        t = t.replacingOccurrences(of: "(?is)<a[^>]*href=[\"']([^\"']+)[\"'][^>]*>(.*?)</a>", with: "[$2]($1)", options: .regularExpression)
        // headings
        for level in 1...6 {
            t = t.replacingOccurrences(of: "(?is)<h\(level)[^>]*>(.*?)</h\(level)>", with: String(repeating: "#", count: level) + " $1", options: .regularExpression)
        }
        // strong/em
        t = t.replacingOccurrences(of: "(?is)<(strong|b)[^>]*>(.*?)</(strong|b)>", with: "**$2**", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?is)<(em|i)[^>]*>(.*?)</(em|i)>", with: "*$2*", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?is)<code[^>]*>(.*?)</code>", with: "`$1`", options: .regularExpression)
        // list items
        t = t.replacingOccurrences(of: "(?is)<li[^>]*>(.*?)</li>", with: "- $1", options: .regularExpression)
        // line breaks
        t = t.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)</(p|div|h[1-6]|li|tr)>", with: "\n", options: .regularExpression)
        // remaining tags
        t = t.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        t = decodeEntities(t)
        t = t.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Lists

    static func addBullets(_ s: String) -> String {
        s.components(separatedBy: "\n").map { line in
            line.trimmingCharacters(in: .whitespaces).isEmpty ? line : "- " + line
        }.joined(separator: "\n")
    }

    static func addNumbers(_ s: String) -> String {
        var i = 1
        return s.components(separatedBy: "\n").map { line in
            if line.trimmingCharacters(in: .whitespaces).isEmpty { return line }
            defer { i += 1 }
            return "\(i). " + line
        }.joined(separator: "\n")
    }

    static func trailingComma(_ s: String) -> String {
        s.components(separatedBy: "\n").map { line in
            line.trimmingCharacters(in: .whitespaces).isEmpty ? line : line + ","
        }.joined(separator: "\n")
    }

    // MARK: - Links

    static func linkNoParams(_ s: String) -> String {
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var comps = URLComponents(string: trimmed) else { return trimmed }
        comps.query = nil
        comps.fragment = nil
        return comps.string ?? trimmed
    }

    static func linkDomain(_ s: String) -> String {
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let host = URLComponents(string: trimmed)?.host ?? URL(string: trimmed)?.host else { return trimmed }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    static func linkMarkdown(_ s: String) -> String {
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        let dom = linkDomain(trimmed)
        return "[\(dom)](\(trimmed))"
    }

    // MARK: - JSON

    static func jsonPretty(_ s: String) -> String {
        guard let data = s.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
              let output = String(data: pretty, encoding: .utf8) else { return s }
        return output
    }

    static func jsonMinify(_ s: String) -> String {
        guard let data = s.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              let minified = try? JSONSerialization.data(withJSONObject: obj, options: []),
              let output = String(data: minified, encoding: .utf8) else { return s }
        return output
    }

    static func jsonKeys(_ s: String) -> String {
        guard let data = s.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return s }
        if let dict = obj as? [String: Any] {
            return dict.keys.sorted().joined(separator: "\n")
        }
        if let arr = obj as? [Any] {
            return "array (\(arr.count))"
        }
        return s
    }

    // MARK: - Colors

    public struct RGBA: Equatable, Sendable {
        public var r: Int
        public var g: Int
        public var b: Int
        public var a: Double
    }

    public static func parseHexColor(_ s: String) -> RGBA? {
        var hex = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.hasPrefix("#") { hex.removeFirst() }
        if hex.hasPrefix("0x") || hex.hasPrefix("0X") { hex.removeFirst(2) }
        guard [3, 6, 8].contains(hex.count), hex.allSatisfy(\.isHexDigit),
              let value = UInt64(hex, radix: 16) else { return nil }
        switch hex.count {
        case 3:
            let r = (value >> 8) & 0xF, g = (value >> 4) & 0xF, b = value & 0xF
            return RGBA(r: Int(r * 17), g: Int(g * 17), b: Int(b * 17), a: 1)
        case 6:
            return RGBA(r: Int((value >> 16) & 0xFF), g: Int((value >> 8) & 0xFF), b: Int(value & 0xFF), a: 1)
        case 8:
            return RGBA(r: Int((value >> 24) & 0xFF), g: Int((value >> 16) & 0xFF), b: Int((value >> 8) & 0xFF), a: Double(value & 0xFF) / 255.0)
        default:
            return nil
        }
    }

    static func colorRGB(_ s: String) -> String {
        guard let c = parseHexColor(s) else { return s }
        return "rgb(\(c.r), \(c.g), \(c.b))"
    }

    static func colorHSL(_ s: String) -> String {
        guard let c = parseHexColor(s) else { return s }
        let r = Double(c.r) / 255, g = Double(c.g) / 255, b = Double(c.b) / 255
        let maxV = max(r, g, b), minV = min(r, g, b)
        let l = (maxV + minV) / 2
        var h = 0.0, sat = 0.0
        if maxV != minV {
            let d = maxV - minV
            sat = l > 0.5 ? d / (2 - maxV - minV) : d / (maxV + minV)
            switch maxV {
            case r: h = (g - b) / d + (g < b ? 6 : 0)
            case g: h = (b - r) / d + 2
            default: h = (r - g) / d + 4
            }
            h *= 60
        }
        return "hsl(\(Int(h.rounded())), \(Int((sat * 100).rounded()))%, \(Int((l * 100).rounded()))%)"
    }

    static func colorSwiftUI(_ s: String) -> String {
        guard let c = parseHexColor(s) else { return s }
        let r = String(format: "%.3f", Double(c.r) / 255)
        let g = String(format: "%.3f", Double(c.g) / 255)
        let b = String(format: "%.3f", Double(c.b) / 255)
        if c.a < 1 {
            return "Color(red: \(r), green: \(g), blue: \(b), opacity: \(String(format: "%.3f", c.a)))"
        }
        return "Color(red: \(r), green: \(g), blue: \(b))"
    }

    static func colorCSS(_ s: String) -> String {
        guard let c = parseHexColor(s) else { return s }
        if c.a < 1 {
            return "color: rgba(\(c.r), \(c.g), \(c.b), \(String(format: "%.2f", c.a)));"
        }
        return "color: rgb(\(c.r), \(c.g), \(c.b));"
    }

    // MARK: - Encoding

    static func decodeBase64(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = Data(base64Encoded: t, options: [.ignoreUnknownCharacters]) else { return s }
        return String(data: data, encoding: .utf8) ?? s
    }
}

/// Splitting rules used by "Split to Stack / Split to History".
public enum SplitRule: Equatable, Sendable {
    case comma, semicolon, period, dash, tab, space, line
    case custom(String)

    public var titleEN: String {
        switch self {
        case .comma: return "Comma (,)"
        case .semicolon: return "Semicolon (;)"
        case .period: return "Period (.)"
        case .dash: return "Dash (-)"
        case .tab: return "Tab"
        case .space: return "Space"
        case .line: return "Lines"
        case .custom: return "Custom…"
        }
    }

    public var titleZH: String {
        switch self {
        case .comma: return "逗号 (,)"
        case .semicolon: return "分号 (;)"
        case .period: return "句点 (.)"
        case .dash: return "破折号 (-)"
        case .tab: return "Tab"
        case .space: return "空格"
        case .line: return "按行拆分"
        case .custom: return "自定义…"
        }
    }

    public static let allStandard: [SplitRule] = [.comma, .semicolon, .period, .dash, .tab, .space, .line]

    public func split(_ text: String) -> [String] {
        let raw: [String]
        switch self {
        case .comma: raw = text.components(separatedBy: CharacterSet(charactersIn: ",，"))
        case .semicolon: raw = text.components(separatedBy: CharacterSet(charactersIn: ";；"))
        case .period: raw = text.components(separatedBy: CharacterSet(charactersIn: ".。"))
        case .dash: raw = text.components(separatedBy: CharacterSet(charactersIn: "-—–－"))
        case .tab: raw = text.components(separatedBy: "\t")
        case .space: raw = text.components(separatedBy: CharacterSet(charactersIn: " \u{3000}"))
        case .line: raw = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        case .custom(let sep): raw = sep.isEmpty ? [text] : text.components(separatedBy: sep)
        }
        return raw.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}
