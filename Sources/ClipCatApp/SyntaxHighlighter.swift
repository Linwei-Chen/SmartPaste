// SPDX-License-Identifier: MIT
import AppKit
import ClipCatCore

/// Lightweight regex-based syntax highlighting for the preview panel.
enum SyntaxHighlighter {

    static func attributed(text: String, kind: ContentKind, fontSize: CGFloat) -> NSAttributedString {
        let mono = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let regular = NSFont.systemFont(ofSize: fontSize)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2
        paragraph.lineBreakMode = .byWordWrapping

        let useMono = [.code, .json, .html, .css, .command, .encoded].contains(kind)
        let result = NSMutableAttributedString(string: text, attributes: [
            .font: useMono ? mono : regular,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph,
        ])

        switch kind {
        case .json:
            paint(result, pattern: "\"(?:\\\\.|[^\"\\\\])*\"(?=\\s*:)", color: .systemGreen)
            paint(result, pattern: "\"(?:\\\\.|[^\"\\\\])*\"", color: .systemRed)
            paint(result, pattern: "\\b-?\\d+(?:\\.\\d+)?(?:[eE][+-]?\\d+)?\\b", color: .systemBlue)
            paint(result, pattern: "\\b(true|false|null)\\b", color: .systemPurple)
            paint(result, pattern: "[{}\\[\\],:]", color: .secondaryLabelColor)
        case .html:
            paint(result, pattern: "<!--[\\s\\S]*?-->", color: .tertiaryLabelColor)
            paint(result, pattern: "</?[A-Za-z][A-Za-z0-9-]*", color: .systemBlue)
            paint(result, pattern: "\\s[A-Za-z_:][-A-Za-z0-9_:.]*(?==)", color: .systemGreen)
            paint(result, pattern: "=\"[^\"]*\"", color: .systemRed)
        case .css:
            paint(result, pattern: "/\\*[\\s\\S]*?\\*/", color: .tertiaryLabelColor)
            paint(result, pattern: "[.#]?[A-Za-z][-A-Za-z0-9_]*(?=\\s*\\{)", color: .systemBlue)
            paint(result, pattern: "[A-Za-z-]+(?=\\s*:)", color: .systemGreen)
            paint(result, pattern: "(?<=:)[^;{}]+", color: .systemRed)
        case .command:
            paint(result, pattern: "(?m)^\\S+", color: .systemGreen)
            paint(result, pattern: "\\s(--?[A-Za-z0-9-]+)", color: .systemBlue)
            paint(result, pattern: "\"[^\"]*\"|'[^']*'", color: .systemRed)
            paint(result, pattern: "\\|", color: .systemPurple)
        case .code:
            paint(result, pattern: "(?m)//.*$|/\\*[\\s\\S]*?\\*/|#.*$", color: .tertiaryLabelColor)
            paint(result, pattern: "\"(?:\\\\.|[^\"\\\\])*\"|'(?:\\\\.|[^'\\\\])*'", color: .systemRed)
            let keywords = "\\b(func|def|class|struct|enum|import|from|return|let|var|const|if|else|for|while|guard|switch|case|break|continue|public|private|internal|static|final|void|int|float|double|string|bool|true|false|nil|null|NULL|self|this|new|async|await|try|catch|throw|throws|SELECT|FROM|WHERE|INSERT|UPDATE|DELETE|JOIN|create|table|function|export|default)\\b"
            paint(result, pattern: keywords, color: .systemPink)
            paint(result, pattern: "\\b\\d+(?:\\.\\d+)?\\b", color: .systemPurple)
        case .markdown:
            paint(result, pattern: "(?m)^#{1,6}\\s.*$", color: .systemBlue)
            paint(result, pattern: "\\*\\*[^*]+\\*\\*|__[^_]+__", color: .systemIndigo)
            paint(result, pattern: "`[^`]+`", color: .systemRed)
            paint(result, pattern: "\\[[^\\]]+\\]\\([^)]+\\)", color: .systemBlue)
            paint(result, pattern: "(?m)^\\s*[-*+]\\s", color: .systemGreen)
            paint(result, pattern: "(?m)^>.*$", color: .secondaryLabelColor)
        case .link, .figma:
            paint(result, pattern: "https?://\\S+", color: .linkColor)
        default:
            paint(result, pattern: "https?://\\S+", color: .linkColor)
        }
        return result
    }

    private static func paint(_ attr: NSMutableAttributedString, pattern: String, color: NSColor) {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return }
        let ns = attr.string as NSString
        let full = NSRange(location: 0, length: ns.length)
        regex.enumerateMatches(in: attr.string, options: [], range: full) { match, _, _ in
            guard let match else { return }
            attr.addAttribute(.foregroundColor, value: color, range: match.range)
        }
    }
}
