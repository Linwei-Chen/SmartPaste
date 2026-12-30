// SPDX-License-Identifier: MIT
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;

namespace SmartPaste
{
    internal static class Classifier
    {
        public static bool PasswordManager(string name)
        {
            return Regex.IsMatch(name ?? "", @"^(1password|bitwarden|keepass|keepassxc|keeweb|dashlane|lastpass|proton[ .-]?pass|enpass|nordpass|roboform|keeper|safeincloud)(?:$|[ ._-])", RegexOptions.IgnoreCase);
        }

        public static bool Listed(string name, string apps)
        {
            return !string.IsNullOrEmpty(apps) && apps.Split(',', ';', '\n').Any(app => app.Trim().Length > 0 &&
                string.Equals(Regex.Replace(app.Trim(), @"(?i)\.exe$", ""), name, StringComparison.OrdinalIgnoreCase));
        }

        public static bool IgnoreApp(string name, Preferences p)
        {
            return PasswordManager(name) || p.OnlyListed != Listed(name, p.Apps);
        }

        public static string FileKind(string path)
        {
            // A path on the clipboard must never cause us to fetch or inspect a remote file.
            if (path.EndsWith("\\") || (Regex.IsMatch(path, @"^[A-Za-z]:\\") &&
                new DriveInfo(path.Substring(0, 1)).DriveType == DriveType.Fixed && Directory.Exists(path))) return "Folder";
            string ext = Path.GetExtension(path).TrimStart('.').ToLowerInvariant();
            if (Regex.IsMatch(ext, "^(jpg|jpeg|webp|png|bmp|tiff?|svg|gif|heic|heif|ico|raw|psd|avif)$")) return "Image";
            if (Regex.IsMatch(ext, "^(avi|mp4|m4v|mov|mkv|mpg|mpeg|webm|wmv|flv)$")) return "Video";
            if (Regex.IsMatch(ext, "^(mp3|m4a|wav|flac|aac|ogg|opus|mid|midi|aiff)$")) return "Music";
            if (Regex.IsMatch(ext, "^(pdf|docx?|pptx?|txt|odt|md|rtf|tex|epub|pages)$")) return "Document";
            if (Regex.IsMatch(ext, "^(tsv|csv|xls[xm]?|ods|numbers)$")) return "Spreadsheet";
            if (Regex.IsMatch(ext, "^(py|swift|cs|cpp|c|h|hpp|java|tsx?|jsx?|go|rs|sql|rb|php|json|css|html?|yml|yaml|xml|sh|ps1|bat|toml|ini)$")) return "Code";
            return "File";
        }

        public static int Group(Clip c)
        {
            if (c.Files != null) return 6;
            switch (c.Kind)
            {
                case "Image": return 2;
                case "Link": case "Figma": return 3;
                case "Email": return 4;
                case "Color": return 5;
                case "Code": case "JSON": case "HTML": case "CSS": case "Command": return 7;
                case "Card": case "Phone": case "Number": return 8;
                default: return 1;
            }
        }

        // Only explicit password fields and complete, validated card numbers. A bare
        // password is indistinguishable from other text, so users can also mask a row.
        public static string SensitiveKind(string text)
        {
            if (string.IsNullOrEmpty(text)) return null;
            string s = text.Trim();
            if (s.Length >= 13 && s.Length <= 32 && Regex.IsMatch(s, @"^[0-9 -]+$") && Card(s)) return "Card";
            if (Regex.IsMatch(s, @"(?im)(?:^|[\s{,;""'])(?:password|passwd|pwd|密码|密碼)[""']?[ \t]*[:=：][ \t]*\S"))
                return "Password";
            return null;
        }

        public static string Classify(string text)
        {
            string s = text.Trim();
            if (s.Length == 0) return "Text";
            var sensitive = SensitiveKind(s);
            if (sensitive != null) return sensitive;
            if (s.Length > 100000) s = s.Substring(0, 100000);
            try
            {
                Func<string, bool> test = pattern => Regex.IsMatch(s, pattern,
                    RegexOptions.IgnoreCase | RegexOptions.CultureInvariant, TimeSpan.FromMilliseconds(40));
                if (test(@"^#(?:[0-9a-f]{3}|[0-9a-f]{6}|[0-9a-f]{8})$")) return "Color";
                if (test(@"^(?:https?://|ftp://|www\.)\S+$")) return test(@"^(https?://)?(www\.)?figma\.com/") ? "Figma" : "Link";
                if (test(@"^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$")) return "Email";
                if ((s[0] == '{' || s[0] == '[') && JsonText.Valid(s)) return "JSON";
                if (test(@"<(!doctype html|html|body|head|div|span|table|script|style|h[1-6]|p|ul|ol|li|a|img|br|meta|link)\b")) return "HTML";
                if (test(@"\{[^{}:]*:[^{};]*;[^{}]*\}")) return "CSS";
                if (test(@"^(?:[a-z]:\\|\\\\|~/)[^\n]+$")) return "Text";
                if (test(@"^(\$ )?(git|npm|npx|yarn|pnpm|docker|kubectl|cd|ls|cat|grep|rg|curl|wget|ssh|scp|python3?|pip3?|node|echo|make|go|cargo|java|mkdir|rm|cp|tar|ffmpeg|uv|conda|dotnet|powershell|pwsh|cmd|dir|winget|choco|set-location|get-\w+|write-\w+|\.\\\S+)( +[^\n]*)?$")) return "Command";
                if (s.Length <= 24 && test(@"^[+0-9 ().-]+$") && test(@"[+ ( -]") && !test(@"^\d{4}[-.]\d{1,2}[-.]\d{1,2}$"))
                {
                    int n = s.Count(char.IsDigit);
                    if (n >= 7 && n <= 15 && (s[0] == '+' || s.IndexOfAny(new[] {' ', '(', '-'}) > 0 || s[0] == '(')) return "Phone";
                }
                if (test(@"^[$€£¥]?\s?[+-]?(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?$")) return "Number";
                if (test(@"(?m)^(?:#{1,6}|[ \t]*[-*+]|[ \t]*\d+\.)[ \t]+\S|\*\*[^\n]+\*\*|\[[^\]\n]+\]\([^)]+\)|```")) return "Markdown";
                if (test(@"\b(func|def|class|struct|enum|import|function)\s+\w+|#include\s*[<""]|=>|\bSELECT\b.*\bFROM\b|\b(let|const|var|return|public|private)\b[^\n]*[;{}]|\w+\s*\([^)]*\)\s*\{")) return "Code";
                if (s.Length >= 16 && test(@"^[a-z0-9+/=_-]+$") &&
                    (s.EndsWith("=") || (s.Length >= 24 && s.Any(char.IsUpper) && s.Any(char.IsLower) && s.Any(char.IsDigit)))) return "Encoded";
            }
            catch (RegexMatchTimeoutException) { }
            return "Text";
        }

        static bool Card(string s)
        {
            string d = new string(s.Where(char.IsDigit).ToArray());
            if (d.Length < 13 || d.Length > 19 || !Regex.IsMatch(d, @"^(4|5[1-5]|2[2-7]|3[045678]|6011|62|64[4-9]|65)")) return false;
            if (Regex.IsMatch(d, @"^[1-9]\d{5}(18|19|20)\d{2}(0[1-9]|1[0-2])(0[1-9]|[12]\d|3[01])\d{4}$")) return false;
            int sum = 0;
            for (int i = 0; i < d.Length; i++)
            {
                int digit = d[d.Length - 1 - i] - '0';
                if (i % 2 == 1) digit *= 2;
                sum += digit > 9 ? digit - 9 : digit;
            }
            return sum % 10 == 0;
        }
    }

    // Modes are Mixed, Exact, Fuzzy and Regex in UI order. Compile only once per search.
    internal sealed class Query
    {
        readonly string query, fuzzy;
        readonly int mode;
        Regex regex;
        public bool Invalid { get; private set; }

        public Query(string value, int mode)
        {
            query = value.Trim();
            fuzzy = new string(query.Where(ch => !char.IsWhiteSpace(ch)).ToArray());
            this.mode = mode;
            if (query.Length > 0 && (mode == 0 || mode == 3))
            {
                try { regex = new Regex(query, RegexOptions.IgnoreCase, TimeSpan.FromMilliseconds(35)); }
                catch (ArgumentException) { Invalid = mode == 3; }
            }
        }

        public bool Matches(Clip clip)
        {
            if (clip.IsMasked) return query.Length == 0 || Find(L.Kind(clip.Kind)) != null;
            return query.Length == 0 || Find(clip.Text) != null || Find(clip.Source) != null ||
                Find(clip.Url) != null || Find(clip.Folder) != null || Find(L.Kind(clip.Kind)) != null;
        }

        public List<int> Find(string text)
        {
            if (query.Length == 0 || string.IsNullOrEmpty(text)) return null;
            if (mode == 0 || mode == 1)
            {
                int index = CultureInfo.InvariantCulture.CompareInfo.IndexOf(text, query, CompareOptions.IgnoreCase | CompareOptions.IgnoreNonSpace);
                if (index >= 0) return Enumerable.Range(index, Math.Min(text.Length - index, query.Length)).ToList();
            }
            if (regex != null)
            {
                try
                {
                    var match = regex.Match(text);
                    if (match.Success) return Enumerable.Range(match.Index, Math.Min(match.Length, 300)).ToList();
                }
                catch (RegexMatchTimeoutException) { regex = null; Invalid = mode == 3; }
            }
            if (mode != 0 && mode != 2) return null;
            int pos = 0;
            var found = new List<int>();
            foreach (char ch in fuzzy)
            {
                pos = text.IndexOf(ch.ToString(), pos, StringComparison.OrdinalIgnoreCase);
                if (pos < 0) return null;
                found.Add(pos++);
            }
            return found;
        }
    }
}
