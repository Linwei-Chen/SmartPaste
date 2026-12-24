// SPDX-License-Identifier: MIT
import Foundation

/// Raw data captured from the system pasteboard, before classification.
public struct ClipboardPayload: Sendable {
    public var text: String?
    public var rtf: Data?
    public var html: Data?
    public var imageData: Data?        // PNG or TIFF bytes
    public var colorHex: String?
    public var fileURLs: [String]?
    public var sourceAppBundle: String?
    public var sourceAppName: String?
    public var sourceURL: String?
    public var isConcealed: Bool
    public var pasteboardTypes: [String]

    public init(
        text: String? = nil,
        rtf: Data? = nil,
        html: Data? = nil,
        imageData: Data? = nil,
        colorHex: String? = nil,
        fileURLs: [String]? = nil,
        sourceAppBundle: String? = nil,
        sourceAppName: String? = nil,
        sourceURL: String? = nil,
        isConcealed: Bool = false,
        pasteboardTypes: [String] = []
    ) {
        self.text = text
        self.rtf = rtf
        self.html = html
        self.imageData = imageData
        self.colorHex = colorHex
        self.fileURLs = fileURLs
        self.sourceAppBundle = sourceAppBundle
        self.sourceAppName = sourceAppName
        self.sourceURL = sourceURL
        self.isConcealed = isConcealed
        self.pasteboardTypes = pasteboardTypes
    }
}

/// Heuristics that map clipboard data to one of the ClipCat content kinds.
public enum ContentClassifier {

    /// Bundle identifiers of known password managers. Copies from these are treated as passwords.
    public static let passwordManagerBundles: Set<String> = [
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.bitwarden.desktop",
        "com.keeweb.keeweb",
        "com.apple.Passwords",
        "com.dashlane.dashlane",
        "com.lastpass.LastPass",
        "me.proton.pass",
        "com.keepassx.keepassxc",
        "com.enpass.Enpass",
    ]

    public static func classify(_ payload: ClipboardPayload) -> ContentKind {
        // Figma copies
        if let app = payload.sourceAppBundle?.lowercased(), app.contains("figma") { return .figma }
        if let url = payload.sourceURL?.lowercased(), url.contains("figma.com") { return .figma }

        // Password managers / concealed data
        if let app = payload.sourceAppBundle, passwordManagerBundles.contains(app) { return .password }
        if payload.isConcealed { return .password }

        // Images
        if payload.imageData != nil { return .image }

        // Files
        if let urls = payload.fileURLs, !urls.isEmpty {
            var kinds: [ContentKind] = []
            for path in urls {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
                    kinds.append(.folder)
                } else {
                    kinds.append(kind(forFileExtension: (path as NSString).pathExtension))
                }
            }
            if urls.count == 1 { return kinds.first ?? .file }
            // Mixed selection: if every item is an image, treat as image list; otherwise file
            if kinds.allSatisfy({ $0 == .image }) { return .image }
            if kinds.allSatisfy({ $0 == .folder }) { return .folder }
            return .file
        }

        // Colors (NSColor pasteboard type)
        if payload.colorHex != nil { return .color }

        // Plain text analysis
        guard let raw = payload.text, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .plainText
        }
        let classified = classifyText(raw)
        if classified == .plainText && (payload.rtf != nil || payload.html != nil) {
            return .richText
        }
        return classified
    }

    /// Classify a plain-text string. Exposed for tests and for OCR / pasted text.
    public static func classifyText(_ raw: String) -> ContentKind {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return .plainText }

        if isHexColor(s) { return .color }
        if isURL(s) { return .link }
        if isEmail(s) { return .email }
        if isJSON(s) { return .json }
        if isHTML(s) { return .html }
        if isCSS(s) { return .css }
        if isFilePath(s) { return .plainText }
        if isCommand(s) { return .command }
        if isCard(s) { return .card }
        if isPhone(s) { return .phone }
        if isNumber(s) { return .number }
        if isMarkdown(s) { return .markdown }
        if isCode(s) { return .code }
        if isEncoded(s) { return .encoded }
        return .plainText
    }

    // MARK: - File kinds

    public static func kind(forFileExtension ext: String) -> ContentKind {
        let e = ext.lowercased()
        let images: Set<String> = ["png", "jpg", "jpeg", "gif", "bmp", "tiff", "tif", "webp", "heic", "heif", "svg", "icns", "psd", "raw", "dng"]
        let videos: Set<String> = ["mp4", "mov", "m4v", "avi", "mkv", "webm", "flv", "wmv", "mpg", "mpeg"]
        let music: Set<String> = ["mp3", "m4a", "wav", "aiff", "flac", "aac", "ogg", "opus", "mid", "midi"]
        let documents: Set<String> = ["pdf", "doc", "docx", "rtf", "txt", "md", "pages", "odt", "tex", "epub"]
        let spreadsheets: Set<String> = ["xls", "xlsx", "csv", "numbers", "ods", "tsv"]
        let code: Set<String> = ["swift", "py", "js", "ts", "jsx", "tsx", "java", "c", "h", "cpp", "hpp", "cs", "go", "rs", "rb", "php", "html", "htm", "css", "json", "xml", "yml", "yaml", "sh", "bash", "zsh", "sql", "kt", "m", "mm", "toml", "ini"]
        if images.contains(e) { return .image }
        if videos.contains(e) { return .video }
        if music.contains(e) { return .music }
        if documents.contains(e) { return .document }
        if spreadsheets.contains(e) { return .spreadsheet }
        if code.contains(e) { return .code }
        return .file
    }

    // MARK: - Text heuristics

    public static func isHexColor(_ s: String) -> Bool {
        let pattern = "^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$"
        return matches(pattern, s)
    }

    public static func isURL(_ s: String) -> Bool {
        guard !s.contains(where: { $0.isWhitespace }) else { return false }
        let pattern = "^(https?|ftp)://[^\\s]+$"
        if matches(pattern, s) { return true }
        let www = "^www\\.[A-Za-z0-9-]+\\.[A-Za-z]{2,}(\\S*)$"
        return matches(www, s)
    }

    public static func isEmail(_ s: String) -> Bool {
        let pattern = "^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$"
        return matches(pattern, s)
    }

    public static func isJSON(_ s: String) -> Bool {
        guard (s.hasPrefix("{") && s.hasSuffix("}")) || (s.hasPrefix("[") && s.hasSuffix("]")) else { return false }
        guard let data = s.data(using: .utf8) else { return false }
        return (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) != nil
    }

    public static func isHTML(_ s: String) -> Bool {
        guard s.utf8.contains(60) else { return false } // fast path: no '<'
        let lower = s.lowercased()
        if lower.hasPrefix("<!doctype html") { return true }
        let tags = ["<html", "<body", "<head", "<div", "<span", "<table", "<script", "<style", "<h1", "<h2", "<p>", "<ul", "<ol", "<li", "<a ", "<img", "<br", "<meta", "<link"]
        return tags.contains(where: { lower.contains($0) })
    }

    public static func isCSS(_ s: String) -> Bool {
        // Avoid running the regex over huge strings (and reject obvious non-CSS quickly).
        guard s.count <= 100_000, s.contains("{"), s.contains(":"), s.contains(";") else { return false }
        // selector { prop: value; } — at least one block with a colon and braces
        let pattern = "[.#A-Za-z0-9_:\\-\\[\\]=\"' >+~*]+\\{[^{}]*:[^{}]*;[^{}]*\\}"
        return matches(pattern, s, options: [.dotMatchesLineSeparators])
    }

    private static func expandTilde(_ s: String) -> String {
        if s == "~" { return FileManager.default.homeDirectoryForCurrentUser.path }
        if s.hasPrefix("~/") {
            return FileManager.default.homeDirectoryForCurrentUser.path + String(s.dropFirst(1))
        }
        return s
    }

    /// True for a single absolute / tilde file path (e.g. Finder's "Copy as Pathname"),
    /// so copied paths are kept as searchable plain text instead of being mistaken for shell commands.
    public static func isFilePath(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.hasPrefix("/") || t.hasPrefix("~") else { return false }
        let expanded = expandTilde(t)
        guard expanded.hasPrefix("/") else { return false }
        if FileManager.default.fileExists(atPath: expanded) { return true }
        guard !t.contains("\n") else { return false }
        // Missing paths still count as paths unless they contain shell operators.
        let shellCharacters = CharacterSet(charactersIn: ";|&<>`$(){}[]'\"")
        if expanded.unicodeScalars.contains(where: { shellCharacters.contains($0) }) { return false }
        // If the first token is an executable path followed by arguments, it is a command.
        let tokens = t.split(whereSeparator: { $0 == " " || $0 == "\t" })
        if tokens.count > 1 {
            let firstExpanded = expandTilde(String(tokens[0]))
            if firstExpanded.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: firstExpanded) {
                return false
            }
        }
        return true
    }

    public static func isCommand(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.contains("\n") || t.hasPrefix("$ ") else {
            // multi-line shell scripts are rare; only accept if $ prefixed
            if t.hasPrefix("$ ") { return true }
            return false
        }
        let line = t.hasPrefix("$ ") ? String(t.dropFirst(2)) : t
        guard let first = line.split(separator: " ").first.map(String.init) else { return false }
        let commands: Set<String> = [
            "git", "sudo", "brew", "npm", "npx", "yarn", "pnpm", "docker", "docker-compose", "kubectl",
            "cd", "ls", "cat", "grep", "rg", "curl", "wget", "ssh", "scp", "rsync", "python", "python3",
            "pip", "pip3", "node", "deno", "bun", "swift", "xcodebuild", "make", "cmake", "go", "cargo",
            "rustc", "java", "mvn", "gradle", "echo", "export", "chmod", "chown", "mkdir", "rm", "cp",
            "mv", "tar", "zip", "unzip", "apt", "yum", "systemctl", "ffmpeg", "clang", "gcc", "ollama",
            "uv", "defaults", "open", "kill", "pkill", "ps", "top", "man", "which", "tail", "head",
            "sed", "awk", "find", "xargs", "tee", "touch", "ln", "stat", "du", "df", "env", "source",
            "conda", "mamba", "helm", "terraform", "ansible", "psql", "mysql", "redis-cli", "sqlite3",
        ]
        if commands.contains(first) { return true }
        if first.hasPrefix("./") || first.hasPrefix("/") { return true }
        let expandedFirst = expandTilde(first)
        if expandedFirst.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: expandedFirst) { return true }
        return false
    }

    public static func isNumber(_ s: String) -> Bool {
        let pattern = "^[+-]?(\\d{1,3}(,\\d{3})+|\\d+)(\\.\\d+)?$"
        if matches(pattern, s) { return true }
        let currency = "^[$€£¥]\\s?[+-]?(\\d{1,3}(,\\d{3})+|\\d+)(\\.\\d+)?$"
        return matches(currency, s)
    }

    public static func isCard(_ s: String) -> Bool {
        let digits = s.filter { $0.isNumber }
        guard digits.count >= 13 && digits.count <= 19 else { return false }
        // only digits, spaces and dashes allowed
        let allowed = CharacterSet(charactersIn: "0123456789 -")
        guard s.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return false }
        // Chinese resident ID numbers are 18 digits with a birth date; never treat them as cards.
        let chineseID = "^[1-9]\\d{5}(18|19|20)\\d{2}(0[1-9]|1[0-2])(0[1-9]|[12]\\d|3[01])\\d{3}[0-9Xx]$"
        if matches(chineseID, s) { return false }
        if s.contains(" ") || s.contains("-") {
            let groups = s.split(whereSeparator: { $0 == " " || $0 == "-" })
            guard groups.count >= 2, groups.allSatisfy({ (3...6).contains($0.count) }) else { return false }
        }
        // All card numbers (grouped or not) must pass Luhn and a known issuer prefix.
        guard luhnValid(digits), hasCardPrefix(digits) else { return false }
        return true
    }

    private static func hasCardPrefix(_ digits: String) -> Bool {
        let len = digits.count
        let p2 = Int(digits.prefix(2)) ?? 0
        let p4 = Int(digits.prefix(4)) ?? 0
        if digits.hasPrefix("4"), (13...19).contains(len) { return true }               // Visa
        if (51...55).contains(p2), len == 16 { return true }                            // Mastercard
        if (2221...2720).contains(p4), len == 16 { return true }                        // Mastercard 2-series
        if (p2 == 34 || p2 == 37), len == 15 { return true }                            // Amex
        if digits.hasPrefix("6011") || p2 == 65 || (p4 >= 6440 && p4 <= 6499), (16...19).contains(len) { return true } // Discover
        if digits.hasPrefix("62"), (16...19).contains(len) { return true }              // UnionPay
        if (p4 >= 3528 && p4 <= 3589), len == 16 { return true }                        // JCB
        if (p2 == 36 || p2 == 38), (14...16).contains(len) { return true }              // Diners
        if (300...305).contains(Int(digits.prefix(3)) ?? 0), len == 14 { return true }  // Diners
        return false
    }

    private static func luhnValid(_ digits: String) -> Bool {
        var sum = 0
        var double = false
        for ch in digits.reversed() {
            guard let d = ch.wholeNumberValue else { return false }
            if double {
                let v = d * 2
                sum += v > 9 ? v - 9 : v
            } else {
                sum += d
            }
            double.toggle()
        }
        return !digits.isEmpty && sum % 10 == 0
    }

    public static func isPhone(_ s: String) -> Bool {
        let cleaned = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count >= 7 && cleaned.count <= 24 else { return false }
        // Dates such as 2026-12-23 fit phone punctuation rules but are not phone numbers.
        if cleaned.range(of: "^\\d{4}[-/.]\\d{1,2}[-/.]\\d{1,2}$", options: .regularExpression) != nil { return false }
        let allowed = CharacterSet(charactersIn: "+0123456789 ()-.")
        guard cleaned.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return false }
        let digits = cleaned.filter { $0.isNumber }
        guard digits.count >= 7 && digits.count <= 15 else { return false }
        // must contain phone-like separators or a leading +
        return cleaned.hasPrefix("+") || cleaned.contains(" ") || cleaned.contains("-") || cleaned.contains("(")
    }

    public static func isMarkdown(_ s: String) -> Bool {
        let lines = s.components(separatedBy: "\n")
        // heading
        if lines.contains(where: { matches("^#{1,6}\\s+\\S", $0) }) {
            // a heading alone ("# Heading") is markdown
            return true
        }
        // list lines
        let listLines = lines.filter { matches("^\\s*([-*+]|\\d+\\.)\\s+\\S", $0) }.count
        if listLines >= 2 { return true }
        // bold / italic / inline code / link / code fence
        if s.contains("**") && s.filter({ $0 == "*" }).count >= 4 { return true }
        if matches("\\[[^\\]]+\\]\\([^)]+\\)", s) { return true }
        if s.contains("```") { return true }
        if lines.contains(where: { matches("^>\\s+\\S", $0) }) && listLines >= 1 { return true }
        // single list line
        if listLines == 1 && lines.count == 1 { return true }
        return false
    }

    public static func isCode(_ s: String) -> Bool {
        // Strong signals: a single match is enough.
        let strongPatterns = [
            "\\bfunc\\s+\\w+\\s*\\(",
            "\\bdef\\s+\\w+\\s*\\(",
            "\\bclass\\s+\\w+",
            "\\bimport\\s+[A-Za-z_]",
            "#include\\s*[<\"]",
            "=>",
            "\\bSELECT\\b.*\\bFROM\\b",
            "\\b(public|private|internal|protected)\\s+(static\\s+)?(func|class|struct|enum|void|final)\\b",
            "\\bstruct\\s+\\w+",
            "\\benum\\s+\\w+",
        ]
        for p in strongPatterns where matches(p, s, options: [.dotMatchesLineSeparators, .anchorsMatchLines]) {
            return true
        }
        // Weak signals: require at least two, or code-ish punctuation.
        let weakPatterns = [
            "\\breturn\\s+",
            "\\b(let|const|var)\\s+\\w+\\s*=",
            "\\{\\s*$",
            ";\\s*$",
            "\\b(function|const|let|var)\\b[^\\n]*[;{}]",
            "\\w+\\s*\\([^)]*\\)\\s*\\{",
        ]
        var hits = 0
        for p in weakPatterns where matches(p, s, options: [.dotMatchesLineSeparators, .anchorsMatchLines]) {
            hits += 1
        }
        if hits >= 2 { return true }
        if hits >= 1 {
            if s.contains("{") && s.contains("}") { return true }
            if s.contains(";") && s.contains("(") { return true }
            if s.contains("(") && s.contains(":") { return true }
        }
        return false
    }

    public static func isEncoded(_ s: String) -> Bool {
        let bytes = s.trimmingCharacters(in: .whitespacesAndNewlines).utf8
        guard bytes.count >= 16 else { return false }
        var hasLower = false
        var hasUpper = false
        var hasDigit = false
        for b in bytes {
            switch b {
            case 48...57: hasDigit = true
            case 65...90: hasUpper = true
            case 97...122: hasLower = true
            case 43, 47, 61, 95, 45: break // + / = _ -
            default: return false
            }
        }
        // Require explicit base64 padding or a long mixed-case token with digits (looks generated)
        if bytes.last == 61 { return true }
        return hasLower && hasUpper && hasDigit && bytes.count >= 24
    }

    // MARK: - Helpers

    static func matches(_ pattern: String, _ text: String, options: NSRegularExpression.Options = []) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return false }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }
}
