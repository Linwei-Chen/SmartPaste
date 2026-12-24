// SPDX-License-Identifier: MIT
import Foundation
import ClipCatCore

func registerCoreTests() {
    // MARK: ContentClassifier

    test("classifier: plain text") { t in
        t.equal(ContentClassifier.classifyText("hello world"), .plainText)
        t.equal(ContentClassifier.classifyText(""), .plainText)
        t.equal(ContentClassifier.classifyText("   "), .plainText)
        t.equal(ContentClassifier.classifyText("Meet me at 5"), .plainText)
    }

    test("classifier: link") { t in
        t.equal(ContentClassifier.classifyText("https://example.com/a?b=1"), .link)
        t.equal(ContentClassifier.classifyText("http://example.com"), .link)
        t.equal(ContentClassifier.classifyText("www.example.com/page"), .link)
        t.equal(ContentClassifier.classifyText("not a link at all"), .plainText)
        t.equal(ContentClassifier.classifyText("https://example.com has spaces"), .plainText)
    }

    test("classifier: email") { t in
        t.equal(ContentClassifier.classifyText("someone@example.com"), .email)
        t.equal(ContentClassifier.classifyText("not-an-email"), .plainText)
        t.equal(ContentClassifier.classifyText("hello@world"), .plainText)
    }

    test("classifier: color hex") { t in
        t.equal(ContentClassifier.classifyText("#94FFAE"), .color)
        t.equal(ContentClassifier.classifyText("#fff"), .color)
        t.equal(ContentClassifier.classifyText("#12345678"), .color)
        t.equal(ContentClassifier.classifyText("#zzz"), .plainText)
        t.equal(ContentClassifier.classifyText("123456"), .number)
    }

    test("classifier: json") { t in
        t.equal(ContentClassifier.classifyText(#"{"a":1,"b":[2,3]}"#), .json)
        t.equal(ContentClassifier.classifyText("[1,2,3]"), .json)
        t.equal(ContentClassifier.classifyText("{not json}"), .plainText)
    }

    test("classifier: html / css") { t in
        t.equal(ContentClassifier.classifyText("<div>hi</div>"), .html)
        t.equal(ContentClassifier.classifyText("<!DOCTYPE html><html><body>x</body></html>"), .html)
        t.equal(ContentClassifier.classifyText("body { color: red; font-size: 12px; }"), .css)
    }

    test("classifier: command") { t in
        t.equal(ContentClassifier.classifyText("git status"), .command)
        t.equal(ContentClassifier.classifyText("$ npm install"), .command)
        t.equal(ContentClassifier.classifyText("sudo apt update"), .command)
        t.equal(ContentClassifier.classifyText("./run.sh"), .command)
        t.equal(ContentClassifier.classifyText("hello world"), .plainText)
    }

    test("classifier: numbers / card / phone") { t in
        t.equal(ContentClassifier.classifyText("12345"), .number)
        t.equal(ContentClassifier.classifyText("-3.14"), .number)
        t.equal(ContentClassifier.classifyText("1,234.56"), .number)
        t.equal(ContentClassifier.classifyText("$12.50"), .number)
        t.equal(ContentClassifier.classifyText("+1 (555) 123-4567"), .phone)
        t.equal(ContentClassifier.classifyText("4111 1111 1111 1111"), .card)
        t.equal(ContentClassifier.classifyText("4111 1111 1111 1112"), .plainText)
        t.equal(ContentClassifier.classifyText("2026-12-23"), .plainText)
        t.equal(ContentClassifier.classifyText("110101199003071234"), .number)
        t.equal(ContentClassifier.classifyText("620102199003071232"), .number)
        t.equal(ContentClassifier.classifyText("1700000000000"), .number)
    }

    test("classifier: markdown / code") { t in
        t.equal(ContentClassifier.classifyText("# Title\n\n- a\n- b"), .markdown)
        t.equal(ContentClassifier.classifyText("**bold** and *italic*"), .markdown)
        t.equal(ContentClassifier.classifyText("[docs](https://x.com)"), .markdown)
        t.equal(ContentClassifier.classifyText("func hello() {\n    return 1\n}"), .code)
        t.equal(ContentClassifier.classifyText("def foo(x):\n    return x"), .code)
        t.equal(ContentClassifier.classifyText("SELECT id FROM users WHERE id = 1"), .code)
    }

    test("classifier: file paths vs commands") { t in
        t.equal(ContentClassifier.classifyText("/private/tmp/SmartPastePathTest.txt"), .plainText)
        t.equal(ContentClassifier.classifyText("/usr/bin/env python"), .command)
        t.equal(ContentClassifier.classifyText("/usr/bin/env python | cat"), .command)
        t.equal(ContentClassifier.classifyText("/usr/bin/env"), .plainText)
        t.equal(ContentClassifier.classifyText("/Users/me/My File.txt"), .plainText)
        t.equal(ContentClassifier.classifyText("~/Missing Folder/My File.pdf"), .plainText)
        t.equal(ContentClassifier.classifyText("~/Library/Application Support/ClipCat"), .plainText)
        let spaced = FileManager.default.temporaryDirectory.appendingPathComponent("SmartPaste Path \(UUID().uuidString).txt")
        try? Data("x".utf8).write(to: spaced)
        defer { try? FileManager.default.removeItem(at: spaced) }
        t.equal(ContentClassifier.classifyText(spaced.path), .plainText)
    }

    test("classifier: encoded") { t in
        t.equal(ContentClassifier.classifyText("aGVsbG8gd29ybGQhIQ=="), .encoded)
        t.equal(ContentClassifier.classifyText("hello"), .plainText)
    }

    test("classifier: payload types") { t in
        t.equal(ContentClassifier.classify(ClipboardPayload(text: "hi", imageData: Data([1, 2, 3]))), .image)
        t.equal(ContentClassifier.classify(ClipboardPayload(text: "hi", colorHex: "#FF0000")), .color)
        t.equal(ContentClassifier.classify(ClipboardPayload(text: "hi", rtf: Data([1]))), .richText)
        t.equal(ContentClassifier.classify(ClipboardPayload(text: "hi", html: Data("<b>x</b>".utf8))), .richText)
        t.equal(ContentClassifier.classify(ClipboardPayload(text: "hi", isConcealed: true)), .password)
    }

    test("classifier: password managers") { t in
        let p = ClipboardPayload(text: "secret", sourceAppBundle: "com.1password.1password")
        t.equal(ContentClassifier.classify(p), .password)
        let q = ClipboardPayload(text: "secret", sourceAppBundle: "com.apple.finder")
        t.equal(ContentClassifier.classify(q), .plainText)
    }

    test("classifier: file extensions") { t in
        t.equal(ContentClassifier.kind(forFileExtension: "png"), .image)
        t.equal(ContentClassifier.kind(forFileExtension: "MP4"), .video)
        t.equal(ContentClassifier.kind(forFileExtension: "mp3"), .music)
        t.equal(ContentClassifier.kind(forFileExtension: "pdf"), .document)
        t.equal(ContentClassifier.kind(forFileExtension: "xlsx"), .spreadsheet)
        t.equal(ContentClassifier.kind(forFileExtension: "swift"), .code)
        t.equal(ContentClassifier.kind(forFileExtension: "ts"), .code)
        t.equal(ContentClassifier.kind(forFileExtension: "zip"), .file)
        t.equal(ContentClassifier.kind(forFileExtension: ""), .file)
    }

    test("classifier: file urls and folders") { t in
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clipcat-test-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let folderPayload = ClipboardPayload(fileURLs: [dir.path])
        t.equal(ContentClassifier.classify(folderPayload), .folder)
        let pngPayload = ClipboardPayload(fileURLs: ["/tmp/a.png"])
        t.equal(ContentClassifier.classify(pngPayload), .image)
        let zipPayload = ClipboardPayload(fileURLs: ["/tmp/a.zip"])
        t.equal(ContentClassifier.classify(zipPayload), .file)
        let imagesPayload = ClipboardPayload(fileURLs: ["/tmp/a.png", "/tmp/b.jpg"])
        t.equal(ContentClassifier.classify(imagesPayload), .image)
    }

    test("classifier: figma") { t in
        let p = ClipboardPayload(text: "x", sourceAppBundle: "com.figma.Desktop")
        t.equal(ContentClassifier.classify(p), .figma)
    }

    // MARK: SearchEngine

    test("search: exact") { t in
        t.expect(SearchEngine.matches(query: "world", in: "Hello World", mode: .exact))
        t.expect(!SearchEngine.matches(query: "wrold", in: "Hello World", mode: .exact))
        t.expect(SearchEngine.matches(query: "", in: "anything", mode: .exact))
    }

    test("search: fuzzy") { t in
        t.expect(SearchEngine.matches(query: "hlo wld", in: "Hello World", mode: .fuzzy))
        t.expect(SearchEngine.matches(query: "hw", in: "Hello World", mode: .fuzzy))
        t.expect(!SearchEngine.matches(query: "zzz", in: "Hello World", mode: .fuzzy))
        t.expect(!SearchEngine.matches(query: "dlrow", in: "Hello World", mode: .fuzzy))
    }

    test("search: regex") { t in
        t.expect(SearchEngine.matches(query: "^h.*d$", in: "Hello World", mode: .regex))
        t.expect(SearchEngine.matches(query: "\\d+", in: "abc 123", mode: .regex))
        t.expect(!SearchEngine.matches(query: "\\d+", in: "abc", mode: .regex))
        // invalid regex should not crash, just not match
        t.expect(!SearchEngine.matches(query: "[", in: "abc", mode: .regex))
    }

    test("search: mixed") { t in
        t.expect(SearchEngine.matches(query: "world", in: "Hello World", mode: .mixed))
        t.expect(SearchEngine.matches(query: "hlo", in: "Hello World", mode: .mixed))
        t.expect(SearchEngine.matches(query: "W.rld", in: "Hello World", mode: .mixed))
        t.expect(!SearchEngine.matches(query: "xyz", in: "Hello World", mode: .mixed))
    }

    test("search: highlight ranges") { t in
        let ranges = SearchEngine.highlightRanges(query: "wor", in: "Hello World", mode: .exact)
        t.equal(ranges.count, 1)
        t.equal(ranges.first?.location, 6)
        t.equal(ranges.first?.length, 3)
        let none = SearchEngine.highlightRanges(query: "", in: "Hello", mode: .exact)
        t.equal(none.count, 0)
    }

    test("search: unicode fuzzy highlight alignment") { t in
        // Lowercasing "İ" expands to i + combining dot; ranges must follow Character offsets.
        t.expect(!SearchEngine.matches(query: "ib", in: "İstanbul", mode: .fuzzy))
        t.equal(SearchEngine.highlightRanges(query: "ib", in: "İstanbul", mode: .fuzzy).count, 0)

        let combining = "e\u{301} ok!"
        t.expect(SearchEngine.matches(query: "é!", in: combining, mode: .fuzzy))
        let ranges = SearchEngine.highlightRanges(query: "é!", in: combining, mode: .fuzzy)
        t.equal(ranges.count, 2)
        t.equal(ranges.first?.location, 0)
        t.equal(ranges.first?.length, 2)
        t.equal(ranges.last?.location, 5)
        t.equal(ranges.last?.length, 1)
    }

    // MARK: Built-in transforms

    test("transform: case") { t in
        t.equal(BuiltinTransforms.apply(id: "upper", to: "hello World"), "HELLO WORLD")
        t.equal(BuiltinTransforms.apply(id: "lower", to: "Hello World"), "hello world")
        t.equal(BuiltinTransforms.apply(id: "titleCase", to: "hello world"), "Hello World")
        t.equal(BuiltinTransforms.apply(id: "kebabCase", to: "Hello World Again"), "hello-world-again")
        t.equal(BuiltinTransforms.apply(id: "snakeCase", to: "Hello World"), "hello_world")
        t.equal(BuiltinTransforms.apply(id: "camelCase", to: "hello world again"), "helloWorldAgain")
        t.equal(BuiltinTransforms.apply(id: "nope", to: "x"), nil)
    }

    test("transform: cleanup") { t in
        t.equal(BuiltinTransforms.apply(id: "removeSpaces", to: " a b\tc"), "abc")
        t.equal(BuiltinTransforms.apply(id: "collapseSpaces", to: "a   b\n\n\n\nc"), "a b\n\nc")
        t.equal(BuiltinTransforms.apply(id: "trimLines", to: "  a  \n b "), "a\nb")
        t.equal(BuiltinTransforms.apply(id: "removeEmptyLines", to: "a\n\nb\n"), "a\nb")
        t.equal(BuiltinTransforms.apply(id: "dedupeLines", to: "a\nb\na"), "a\nb")
        t.equal(BuiltinTransforms.apply(id: "sortLines", to: "b\na"), "a\nb")
    }

    test("transform: fixText") { t in
        let broken = "The quick brown fox\njumps over the lazy dog."
        t.equal(BuiltinTransforms.apply(id: "fixText", to: broken), "The quick brown fox jumps over the lazy dog.")
        t.equal(BuiltinTransforms.apply(id: "fixText", to: "exam-\nple"), "example")
        t.equal(BuiltinTransforms.apply(id: "fixText", to: "ﬁle ﬂow"), "file flow")
        let paragraphs = "First line\ncontinues here.\n\nSecond paragraph\ncontinues."
        t.equal(BuiltinTransforms.apply(id: "fixText", to: paragraphs), "First line continues here.\n\nSecond paragraph continues.")
        // Chinese line breaks join without a spurious space; a standalone dash is preserved.
        t.equal(BuiltinTransforms.apply(id: "fixText", to: "你好\n世界"), "你好世界")
        t.equal(BuiltinTransforms.apply(id: "fixText", to: "第一句。\n第二句。"), "第一句。第二句。")
        t.equal(BuiltinTransforms.apply(id: "fixText", to: "foo -\nbar"), "foo - bar")
        t.equal(BuiltinTransforms.apply(id: "fixText", to: "Hello\n世界"), "Hello 世界")
    }

    test("transform: antiAI") { t in
        t.equal(BuiltinTransforms.apply(id: "antiAI", to: "He said “hi” — ok…"), "He said \"hi\" - ok...")
        t.equal(BuiltinTransforms.apply(id: "antiAI", to: "it’s"), "it's")
    }

    test("transform: removeMarkdown") { t in
        t.equal(BuiltinTransforms.apply(id: "removeMarkdown", to: "**bold** and [link](http://x) `code`"), "bold and link code")
        t.equal(BuiltinTransforms.apply(id: "removeMarkdown", to: "# Heading"), "Heading")
        t.equal(BuiltinTransforms.apply(id: "removeMarkdown", to: "- item"), "item")
        t.equal(BuiltinTransforms.apply(id: "removeMarkdown", to: "snake_case_name"), "snake_case_name")
        t.equal(BuiltinTransforms.apply(id: "removeMarkdown", to: "2 * 3 * 4"), "2 * 3 * 4")
        t.equal(BuiltinTransforms.apply(id: "removeMarkdown", to: "_italic_ and __bold__"), "italic and bold")
        t.equal(NotesMarkdown.title(from: "snake_case_name\nbody"), "snake_case_name")
    }

    test("transform: lists") { t in
        t.equal(BuiltinTransforms.apply(id: "addBullets", to: "a\nb"), "- a\n- b")
        t.equal(BuiltinTransforms.apply(id: "addNumbers", to: "a\nb"), "1. a\n2. b")
        t.equal(BuiltinTransforms.apply(id: "trailingComma", to: "a\nb"), "a,\nb,")
        t.equal(BuiltinTransforms.apply(id: "digitsOnly", to: "a1b2c3"), "123")
        t.equal(BuiltinTransforms.apply(id: "removeCommas", to: "1,234,567"), "1234567")
    }

    test("transform: links") { t in
        t.equal(BuiltinTransforms.apply(id: "linkNoParams", to: "https://example.com/a?b=1#frag"), "https://example.com/a")
        t.equal(BuiltinTransforms.apply(id: "linkDomain", to: "https://www.example.com/x"), "example.com")
        t.equal(BuiltinTransforms.apply(id: "linkMarkdown", to: "https://example.com"), "[example.com](https://example.com)")
    }

    test("transform: json") { t in
        let compact = #"{"b":1,"a":[1,2]}"#
        let pretty = BuiltinTransforms.apply(id: "jsonPretty", to: compact) ?? ""
        t.contains(pretty, "\n")
        let minified = BuiltinTransforms.apply(id: "jsonMinify", to: pretty) ?? ""
        t.notContains(minified, "\n")
        t.equal(BuiltinTransforms.apply(id: "jsonKeys", to: #"{"b":1,"a":2}"#), "a\nb")
        t.equal(BuiltinTransforms.apply(id: "jsonKeys", to: "[1,2]"), "array (2)")
    }

    test("transform: colors") { t in
        t.equal(BuiltinTransforms.apply(id: "colorRGB", to: "#94FFAE"), "rgb(148, 255, 174)")
        t.equal(BuiltinTransforms.apply(id: "colorHSL", to: "#94FFAE"), "hsl(135, 100%, 79%)")
        t.equal(BuiltinTransforms.apply(id: "colorSwiftUI", to: "#94FFAE"), "Color(red: 0.580, green: 1.000, blue: 0.682)")
        t.equal(BuiltinTransforms.apply(id: "colorCSS", to: "#94FFAE"), "color: rgb(148, 255, 174);")
        t.equal(BuiltinTransforms.apply(id: "colorRGB", to: "#fff"), "rgb(255, 255, 255)")
        t.equal(BuiltinTransforms.apply(id: "colorRGB", to: "invalid"), "invalid")
        t.equal(BuiltinTransforms.apply(id: "colorRGB", to: "#123456zz"), "#123456zz")
    }

    test("transform: encoding") { t in
        let enc = BuiltinTransforms.apply(id: "encodeBase64", to: "hello world") ?? ""
        t.equal(enc, "aGVsbG8gd29ybGQ=")
        t.equal(BuiltinTransforms.apply(id: "decodeBase64", to: enc), "hello world")
        t.equal(BuiltinTransforms.apply(id: "decodeBase64", to: "!!!not base64!!!"), "!!!not base64!!!")
        let urlEnc = BuiltinTransforms.apply(id: "urlEncode", to: "a b&c") ?? ""
        t.equal(urlEnc, "a%20b%26c")
        t.equal(BuiltinTransforms.apply(id: "urlDecode", to: urlEnc), "a b&c")
    }

    test("transform: html → markdown / strip") { t in
        let html = "<h1>Hi</h1><p><b>bold</b> <a href=\"https://x.com\">link</a></p>"
        let md = BuiltinTransforms.apply(id: "htmlToMarkdown", to: html) ?? ""
        t.contains(md, "# Hi")
        t.contains(md, "**bold**")
        t.contains(md, "[link](https://x.com)")
        let plain = BuiltinTransforms.apply(id: "stripHTML", to: "<p>a &amp; b<br>c</p>") ?? ""
        t.contains(plain, "a & b")
        t.contains(plain, "c")
    }

    test("transform: applicability & default quick buttons") { t in
        t.expect(BuiltinTransforms.isApplicable(id: "jsonPretty", kind: .json))
        t.expect(!BuiltinTransforms.isApplicable(id: "jsonPretty", kind: .link))
        t.expect(!BuiltinTransforms.isApplicable(id: "upper", kind: .image))
        t.equal(BuiltinTransforms.defaultQuickButtons(for: .json), ["jsonPretty", "jsonMinify", "jsonKeys"])
        t.expect(BuiltinTransforms.defaultQuickButtons(for: .link).contains("linkNoParams"))
        t.equal(BuiltinTransforms.defaultQuickButtons(for: .image).count, 0)
    }

    test("split rules") { t in
        t.equal(SplitRule.comma.split("a, b, c"), ["a", "b", "c"])
        t.equal(SplitRule.line.split("a\n\nb"), ["a", "b"])
        t.equal(SplitRule.tab.split("a\tb"), ["a", "b"])
        t.equal(SplitRule.custom(";").split("x;y"), ["x", "y"])
        t.equal(SplitRule.space.split("  a   b "), ["a", "b"])
        t.equal(SplitRule.comma.split("甲，乙，丙"), ["甲", "乙", "丙"])
        t.equal(SplitRule.semicolon.split("甲；乙"), ["甲", "乙"])
        t.equal(SplitRule.period.split("第一句。第二句。"), ["第一句", "第二句"])
        t.equal(SplitRule.dash.split("甲—乙"), ["甲", "乙"])
    }

    test("models: previewLine masks sensitive content") { t in
        let secret = ClipItem(kind: .plainText, text: "SUPER-SECRET-TOKEN-123", isMasked: true)
        let masked = secret.previewLine(maskPasswords: true)
        t.notContains(masked, "SECRET")
        t.expect(masked.allSatisfy { $0 == "•" })
        t.notContains(secret.previewLine(maskPasswords: false), "SECRET")

        let password = ClipItem(kind: .password, text: "hunter2-password")
        t.expect(password.previewLine(maskPasswords: true).allSatisfy { $0 == "•" })
        t.equal(password.previewLine(maskPasswords: false), "hunter2-password")

        let image = ClipItem(kind: .image, text: "ignored", imagePath: "x.img")
        t.equal(image.previewLine().isEmpty, true)

        let maskedFile = ClipItem(kind: .file, fileURLs: ["/Users/me/secret/passport.pdf"], isMasked: true)
        let maskedFileLine = maskedFile.previewLine(maskPasswords: true)
        t.notContains(maskedFileLine, "passport")
        t.expect(maskedFileLine.allSatisfy { $0 == "•" })
    }
}
