// SPDX-License-Identifier: MIT
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Net;
using System.Text;
using System.Text.RegularExpressions;

namespace SmartPaste
{
    public sealed class Rule
    {
        public string Name = "", Kind = "", App = "", Site = "", Condition = "", Pattern = "", Replacement = "";
        public int Lines = 1;
        public bool Auto, IgnoreCase = true;
        public List<string> Steps = new List<string>();

        Regex Make(string pattern)
        {
            return new Regex(pattern, IgnoreCase ? RegexOptions.IgnoreCase : RegexOptions.None, TimeSpan.FromMilliseconds(100));
        }

        public void Validate()
        {
            if (Name.Trim().Length == 0 || (Steps.Count == 0 && Pattern.Length == 0)) throw new ArgumentException();
            if (Condition.Length > 0) Make(Condition);
            if (Pattern.Length > 0) Make(Pattern);
        }

        public bool Matches(Clip c)
        {
            return Auto && !c.IsMasked && (Kind.Length == 0 || c.Kind == Kind) &&
                (App.Length == 0 || c.Source.Equals(App, StringComparison.OrdinalIgnoreCase)) &&
                (Site.Length == 0 || c.Url.IndexOf(Site, StringComparison.OrdinalIgnoreCase) >= 0) &&
                (Lines <= 1 || c.Text.Count(ch => ch == '\n') + 1 >= Lines) &&
                (Condition.Length == 0 || Make(Condition).IsMatch(c.Text));
        }

        public string Apply(string text)
        {
            if (Pattern.Length > 0)
            {
                var output = new StringBuilder();
                int start = 0;
                foreach (Match m in Make(Pattern).Matches(text))
                {
                    output.Append(text, start, m.Index - start).Append(m.Result(Replacement));
                    start = m.Index + m.Length;
                    if (output.Length > 4000000) throw new ArgumentOutOfRangeException();
                }
                text = output.Append(text, start, text.Length - start).ToString();
            }
            foreach (string step in Steps)
            {
                text = Transforms.Apply(step, text);
                if (text.Length > 4000000) throw new ArgumentOutOfRangeException();
            }
            return text;
        }
    }

    internal static class Transforms
    {
        public static readonly string[] Ids = ("upper lower titleCase kebabCase snakeCase camelCase removeSpaces collapseSpaces trimLines " +
            "removeEmptyLines dedupeLines sortLines fixText antiAI removeMarkdown stripHTML htmlToMarkdown addBullets addNumbers " +
            "trailingComma removeCommas digitsOnly linkNoParams linkDomain linkMarkdown jsonPretty jsonMinify jsonKeys " +
            "colorRGB colorHSL colorSwiftUI colorCSS encodeBase64 decodeBase64 urlEncode urlDecode").Split(' ');
        static readonly string[] English = ("UPPERCASE|lowercase|Title Case|kebab-case|snake_case|camelCase|Remove whitespace|Collapse spaces|Trim lines|" +
            "Remove blank lines|Remove duplicates|Sort lines|Fix line breaks|Normalize punctuation|Remove Markdown|Strip HTML|HTML to Markdown|" +
            "Bullet list|Numbered list|Add trailing commas|Remove commas|Digits only|Remove URL parameters|Extract domain|Markdown link|" +
            "Format JSON|Minify JSON|JSON keys|RGB|HSL|SwiftUI color|CSS color|Base64 encode|Base64 decode|URL encode|URL decode").Split('|');
        static readonly string[] Chinese = ("全大写|全小写|首字母大写|kebab-case|snake_case|camelCase|删除所有空白|合并空格和空行|去掉行首尾空白|" +
            "删除空行|删除重复行|按行排序|修复断行和连字|规范标点|移除 Markdown 标记|去掉 HTML 标签|HTML 转 Markdown|" +
            "项目符号列表|编号列表|行尾加逗号|去掉逗号|只保留数字|去掉链接参数|提取域名|Markdown 链接|" +
            "格式化 JSON|压缩 JSON|列出顶层键|RGB|HSL|SwiftUI 颜色|CSS 颜色|Base64 编码|Base64 解码|URL 编码|URL 解码").Split('|');
        public static string Label(string id) { return (L.Chinese ? Chinese : English)[Array.IndexOf(Ids, id)]; }

        static string Replace(string s, string pattern, string output)
        {
            return Regex.Replace(s, pattern, output, RegexOptions.None, TimeSpan.FromMilliseconds(200));
        }
        static string[] Lines(string s) { return s.Replace("\r\n", "\n").Replace('\r', '\n').Split('\n'); }
        static string Join(IEnumerable<string> lines) { return string.Join("\r\n", lines); }

        public static string Apply(string id, string s)
        {
            int i = 0;
            switch (id)
            {
                case "upper": return s.ToUpperInvariant();
                case "lower": return s.ToLowerInvariant();
                case "titleCase": return CultureInfo.InvariantCulture.TextInfo.ToTitleCase(s.ToLowerInvariant());
                case "camelCase": case "kebabCase": case "snakeCase":
                    var words = Regex.Split(s.ToLowerInvariant(), @"[^\p{L}\p{N}]+").Where(x => x.Length != 0);
                    if (id == "camelCase") return string.Concat(words.Select((w, n) => n == 0 ? w : char.ToUpperInvariant(w[0]) + w.Substring(1)));
                    return string.Join(id == "kebabCase" ? "-" : "_", words);
                case "removeSpaces": return Replace(s, @"\s+", "");
                case "collapseSpaces": return Replace(Join(Lines(s).Select(x => Replace(x.Trim(), @"[ \t]+", " "))), @"(\r\n){3,}", "\r\n\r\n");
                case "trimLines": return Join(Lines(s).Select(x => x.Trim()));
                case "removeEmptyLines": return Join(Lines(s).Where(x => x.Trim().Length > 0));
                case "dedupeLines": return Join(Lines(s).Distinct());
                case "sortLines": return Join(Lines(s).OrderBy(x => x, StringComparer.CurrentCultureIgnoreCase));
                case "fixText": return Fix(s);
                case "antiAI": return Replace(s.Replace('—','-').Replace('–','-').Replace('“','"').Replace('”','"')
                    .Replace('‘','\'').Replace('’','\'').Replace("…","...").Replace('\u00A0',' '), @"[\u200b-\u200d\ufeff]", "");
                case "removeMarkdown":
                    s = Replace(s, @"```[\w-]*\r?\n?|(?m)^[ \t]*(?:#{1,6}|>|[-*+]|\d+\.)[ \t]+", "");
                    s = Replace(s, @"!?\[([^\]]*)\]\([^)]*\)", "$1");
                    return Replace(s, @"(?<!\w)(\*{1,3}|_{1,2}|~~|`)(?!\s)(.+?)(?<!\s)\1(?!\w)", "$2");
                case "stripHTML": case "htmlToMarkdown": return Html(s, id == "htmlToMarkdown");
                case "addBullets": return Join(Lines(s).Select(x => x.Trim().Length == 0 ? x : "- " + x));
                case "addNumbers": return Join(Lines(s).Select(x => x.Trim().Length == 0 ? x : (++i) + ". " + x));
                case "trailingComma": return Join(Lines(s).Select(x => x.Trim().Length == 0 ? x : x + ","));
                case "removeCommas": return s.Replace(",", "");
                case "digitsOnly": return new string(s.Where(char.IsNumber).ToArray());
                case "linkNoParams": return s.Trim().Split('?', '#')[0];
                case "linkDomain": case "linkMarkdown":
                    string link = s.Trim();
                    Uri uri;
                    if (!Uri.TryCreate(link.StartsWith("www.") ? "https://" + link : link, UriKind.Absolute, out uri) || uri.Host.Length == 0) return s;
                    string host = Replace(uri.Host, @"^www\.", "");
                    return id == "linkDomain" ? host : "[" + host + "](" + link + ")";
                case "jsonPretty": case "jsonMinify": case "jsonKeys":
                    try { return JsonText.Format(s, id); } catch (FormatException) { return s; }
                case "colorRGB": case "colorHSL": case "colorSwiftUI": case "colorCSS": return Color(s, id);
                case "encodeBase64": return Convert.ToBase64String(Encoding.UTF8.GetBytes(s));
                case "decodeBase64":
                    try { return new UTF8Encoding(false, true).GetString(Convert.FromBase64String(s)); }
                    catch (FormatException) { return s; } catch (DecoderFallbackException) { return s; }
                case "urlEncode": return string.Concat(Encoding.UTF8.GetBytes(s).Select(b =>
                    (b < 128 && (char.IsLetterOrDigit((char)b) || "-._~".Contains((char)b))) ? ((char)b).ToString() : "%" + b.ToString("X2")));
                case "urlDecode": return Uri.UnescapeDataString(s);
                default: throw new ArgumentException("Unknown transform");
            }
        }

        static string Fix(string s)
        {
            s = s.Replace("ﬁ", "fi").Replace("ﬂ", "fl").Replace("ﬀ", "ff").Replace("ﬃ", "ffi")
                .Replace("ﬄ", "ffl").Replace("ﬅ", "ft").Replace("ﬆ", "st");
            s = string.Join("\n", Lines(s).Select(l => l.Trim()));
            s = Replace(s, @"(?<=[\p{L}\d])-\n(?=\S)", "");
            const string cjk = @"[\u3000-\u30ff\u3400-\u9fff\uac00-\ud7af\uf900-\ufaff\uff00-\uffef]";
            s = Replace(s, "(?<=" + cjk + @")\n(?=" + cjk + ")", "");
            return Replace(Replace(s, @"(?<=\S)\n(?=\S)", " "), @"\n{1,}", "\r\n\r\n");
        }

        public static string Html(string html, bool markdown)
        {
            int start = html.IndexOf("<!--StartFragment-->", StringComparison.OrdinalIgnoreCase);
            int end = html.IndexOf("<!--EndFragment-->", StringComparison.OrdinalIgnoreCase);
            if (start >= 0 && end > start) html = html.Substring(start, end - start);
            string s = Replace(html, @"(?is)<(script|style)\b[^>]*>.*?</\1>", "");
            if (markdown)
            {
                s = Replace(s, @"(?is)<a\b[^>]*href\s*=\s*[""']([^""']+)[""'][^>]*>(.*?)</a>", "[$2]($1)");
                for (int h = 1; h <= 6; h++) s = Replace(s, "(?i)<h" + h + @"\b[^>]*>", new string('#', h) + " ");
                s = Replace(s, @"(?i)</?(strong|b)\b[^>]*>", "**");
                s = Replace(s, @"(?i)</?(em|i)\b[^>]*>", "*");
                s = Replace(s, @"(?i)</?code\b[^>]*>", "`");
                s = Replace(s, @"(?i)<li\b[^>]*>", "- ");
            }
            s = Replace(s, @"(?i)<br\s*/?>|</(p|div|li|tr|h[1-6])>", "\r\n");
            return WebUtility.HtmlDecode(Replace(s, "<[^>]+>", "")).Trim();
        }

        static string Color(string s, string id)
        {
            string hex = Replace(s.Trim(), @"^(#|0[xX])", "");
            if (!Regex.IsMatch(hex, @"^(?:[\dA-Fa-f]{3}|[\dA-Fa-f]{6}|[\dA-Fa-f]{8})$")) return s;
            if (hex.Length == 3) hex = string.Concat(hex.Select(c => new string(c, 2)));
            if (hex.Length == 6) hex += "FF";
            uint rgba;
            if (!uint.TryParse(hex, NumberStyles.HexNumber, CultureInfo.InvariantCulture, out rgba)) return s;
            int r = (int)(rgba >> 24), g = (int)((rgba >> 16) & 255), b = (int)((rgba >> 8) & 255);
            double a = (rgba & 255) / 255.0;
            string rgb = string.Format("rgb({0}, {1}, {2})", r, g, b);
            var ci = CultureInfo.InvariantCulture;
            if (id == "colorRGB") return rgb;
            if (id == "colorCSS") return "color: " + (a == 1 ? rgb : string.Format(ci, "rgba({0}, {1}, {2}, {3:F2})", r, g, b, a)) + ";";
            if (id == "colorSwiftUI") return string.Format(ci, "Color(red: {0:F3}, green: {1:F3}, blue: {2:F3}", r / 255.0, g / 255.0, b / 255.0) +
                (a == 1 ? ")" : ", opacity: " + a.ToString("F3", ci) + ")");
            var color = System.Drawing.Color.FromArgb(r, g, b);
            return string.Format(ci, "hsl({0:F0}, {1:F0}%, {2:F0}%)", color.GetHue(), 100 * color.GetSaturation(), 100 * color.GetBrightness());
        }

        public static string[] Split(string value, int mode, string custom)
        {
            string[] separators = { "\r\n\t", "\r\n", ",，", ";；", ".。", "-—–－", "\t", " \u3000" };
            var raw = mode == separators.Length ?
                (custom.Length == 0 ? new[] {value} : value.Split(new[] {custom}, StringSplitOptions.None)) :
                value.Split(separators[mode].ToCharArray(), StringSplitOptions.RemoveEmptyEntries);
            return raw.Select(x => x.Trim()).Where(x => x.Length > 0).Take(1000).ToArray();
        }
    }

    // Preserve literal strings, key order and large numbers when changing JSON whitespace.
    internal sealed class JsonText
    {
        static readonly Regex Token = new Regex(@"\G[ \t\r\n]*(""(?:[^""\\\x00-\x1F]|\\(?:[""\\/bfnrt]|u[a-fA-F0-9]{4}))*""|true|false|null|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?|[{}\[\],:])",
            RegexOptions.None, TimeSpan.FromMilliseconds(150));
        readonly string input;
        readonly bool pretty;
        readonly StringBuilder output = new StringBuilder();
        readonly List<string> keys = new List<string>();
        int pos, count;
        string token;
        JsonText(string input, bool pretty) { this.input = input.Trim(); this.pretty = pretty; Next(); }
        void Next()
        {
            var m = Token.Match(input, pos);
            token = m.Success ? m.Groups[1].Value : "";
            pos += m.Length;
        }
        void Indent(int depth)
        {
            if (pretty) output.Append("\r\n").Append(' ', depth * 2);
        }
        void Value(int depth)
        {
            if (depth > 96 || token.Length == 0 || "}],:".Contains(token[0]) || output.Length > 8000000) throw new FormatException();
            string opening = token;
            output.Append(token);
            Next();
            if (opening != "{" && opening != "[") return;
            string close = opening == "{" ? "}" : "]";
            if (token != close)
            {
                while (true)
                {
                    Indent(depth + 1);
                    if (depth == 0) count++;
                    if (opening == "{")
                    {
                        if (!token.StartsWith("\"")) throw new FormatException();
                        if (depth == 0) keys.Add(token.Substring(1, token.Length - 2));
                        output.Append(token).Append(pretty ? ": " : ":");
                        Next();
                        if (token != ":") throw new FormatException();
                        Next();
                    }
                    Value(depth + 1);
                    if (token == close) break;
                    if (token != ",") throw new FormatException();
                    output.Append(',');
                    Next();
                }
                Indent(depth);
            }
            output.Append(close);
            Next();
        }
        public static string Format(string s, string action)
        {
            var json = new JsonText(s, action == "jsonPretty");
            string root = json.token;
            json.Value(0);
            if (json.pos != json.input.Length || json.token.Length != 0) throw new FormatException();
            if (action != "jsonKeys") return json.output.ToString();
            if (root == "{") return string.Join("\r\n", json.keys.OrderBy(k => k, StringComparer.Ordinal));
            return root == "[" ? "array (" + json.count + ")" : s;
        }
        public static bool Valid(string s)
        {
            try { Format(s, "jsonMinify"); return true; } catch (FormatException) { return false; }
        }
    }
}
