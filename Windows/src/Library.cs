// SPDX-License-Identifier: MIT
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Runtime.Serialization;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Xml;

namespace SmartPaste
{
    public sealed class Preferences
    {
        public int Limit = 200, Days, Megabytes = 256, Theme, Language, Search, Position, Scale = 100;
        public bool Deduplicate = true, SaveText = true, SaveImages = true, SaveFiles = true;
        public bool PrivateWindows = true, Paused, QuickBar, Compact, OnlyListed, SkipCards, FixOcr;
        public string Apps = "", MaskedApps = "", IgnorePattern = "", OcrLanguage = "", LastFolder = "";
        public int LastTab;
        public bool RememberPage;
        public int OpeningTab { get { return RememberPage && LastTab >= 0 && LastTab <= 3 ? LastTab : 0; } }
        public string[] Hotkeys = new[] { "Ctrl+Alt+V", "Ctrl+Alt+Shift+V", "Ctrl+Alt+S",
            "Ctrl+Alt+Shift+S", "Ctrl+Alt+N", "Ctrl+Alt+2", "", "", "", "", "" };
        public List<Rule> Rules = new List<Rule>();
    }

    public sealed class Clip
    {
        public string Text = "", Source = "", Url = "", Kind = "Text", Folder = "";
        public string Original, Png, Html, Rtf;
        public string[] Files;
        public bool Pinned, Masked;
        public bool IsMasked { get { return Masked || Kind == "Card" || Kind == "Password"; } }
        public long Bytes;
        public DateTime Time = DateTime.UtcNow;

        public void Mask()
        {
            Masked = true;
            Html = Rtf = null;
            Url = "";
            if (Png == null) Bytes = 0;
        }

        // Also protect entries written by older builds, including originals of auto rules.
        [OnDeserialized]
        void RestoreMask(StreamingContext context)
        {
            if (Text == null || Kind == null || Source == null) throw new SerializationException();
            if (IsMasked || Classifier.PasswordManager(Source) || Classifier.SensitiveKind(Text) != null ||
                Classifier.SensitiveKind(Original) != null) Mask();
        }

        public bool Excluded(string ignorePattern, bool skipCards)
        {
            return (skipCards && Kind == "Card") || (ignorePattern != "" &&
                Regex.IsMatch(Text, ignorePattern, RegexOptions.IgnoreCase, TimeSpan.FromMilliseconds(100)));
        }

        public Clip Copy()
        {
            return (Clip)MemberwiseClone();
        }

        public static Clip FromText(string text, string source)
        {
            var c = new Clip { Text = text, Source = source, Kind = Classifier.Classify(text) };
            if (c.IsMasked || Classifier.PasswordManager(source)) c.Mask();
            return c;
        }

        public bool Same(Clip item)
        {
            if (Files != null || item.Files != null)
                return Files != null && item.Files != null && Files.SequenceEqual(item.Files, StringComparer.OrdinalIgnoreCase);
            if (Png != null || item.Png != null) return Png == item.Png;
            return Text == item.Text && (Kind == item.Kind || IsMasked || item.IsMasked);
        }

        public bool SharesContent(Clip item)
        {
            if (Same(item)) return true;
            return Png == null && item.Png == null && Files == null && item.Files == null &&
                (Text == item.Original || Original == item.Text || (Original != null && Original == item.Original));
        }

        public string Title()
        {
            if (IsMasked) return "••••••••";
            if (Files != null) return string.Join(", ", Files.Select(p => p.Substring(p.LastIndexOf('\\') + 1)));
            string title = Regex.Replace(Text.Substring(0, Math.Min(300, Text.Length)), @"\s+", " ").Trim();
            if (title.Length == 0) return Png != null ? L.T("Clipboard image", "剪贴板图片") : L.T("Blank", "空白");
            return title;
        }

        public IEnumerable<string> Blobs()
        {
            if (Png != null) yield return Png;
            if (Html != null) yield return Html;
            if (Rtf != null) yield return Rtf;
        }
    }

    public sealed class PasteStack
    {
        public string Name = "", Suffix = "";
        public int Cursor, After;
        public List<Clip> Items = new List<Clip>();

        public Clip Next { get { return Cursor >= 0 && Cursor < Items.Count ? Items[Cursor] : null; } }
        public void Remove(int i)
        {
            if (i < 0 || i >= Items.Count) return;
            Items.RemoveAt(i);
            if (i < Cursor) Cursor--;
        }

        public void Move(int from, int to)
        {
            if (from < 0 || to < 0 || from >= Items.Count || to >= Items.Count) return;
            Clip c = Items[from];
            Items.RemoveAt(from);
            Items.Insert(to, c);
            if (Cursor == from) Cursor = to;
            else if (from < Cursor && to >= Cursor) Cursor--;
            else if (from > Cursor && to <= Cursor) Cursor++;
        }

        public PasteStack Snapshot(string name)
        {
            return new PasteStack { Items = Items.Select(c => c.Copy()).ToList(), Name = name, After = After, Suffix = Suffix };
        }
    }

    public sealed class Library
    {
        public int Version = 1;
        public Preferences Settings = new Preferences();
        public List<Clip> History = new List<Clip>(), Favorites = new List<Clip>(), Notes = new List<Clip>();
        public List<string> Folders = new List<string>();
        public PasteStack Stack = new PasteStack();
        public List<PasteStack> Saved = new List<PasteStack>();

        public void Mask(Clip item)
        {
            item.Mask();
            foreach (var c in All().Where(c => c.SharesContent(item))) c.Mask();
        }

        public bool IsProtected(Clip item)
        {
            return item.IsMasked || All().Any(c => c.IsMasked && c.SharesContent(item));
        }

        public void Enqueue(Clip item)
        {
            if (!IsProtected(item)) Stack.Items.Add(item.Copy());
        }

        public void Add(Clip item, bool collect)
        {
            if (Settings.SkipCards && item.Kind == "Card") return;
            if (item.IsMasked) Mask(item);
            else if (IsProtected(item)) item.Mask();
            var old = Settings.Deduplicate ? History.FirstOrDefault(c => c.Same(item)) : null;
            if (old != null)
            {
                item.Pinned = old.Pinned;
                if (item.Png != null && item.Text.Length == 0) item.Text = old.Text;
                History.Remove(old);
            }
            History.Insert(0, item);
            if (collect) Enqueue(item);
        }

        public void Trim(DateTime now)
        {
            long remaining = Settings.Megabytes * 1048576L;
            int count = Settings.Limit;
            DateTime cutoff = Settings.Days > 0 ? now.AddDays(-Settings.Days) : DateTime.MinValue;
            // Pinned entries survive every limit. Newest unpinned entries get first use of the budget.
            foreach (var item in History.Where(c => c.Pinned))
            {
                count--;
                remaining -= Cost(item);
            }
            History.RemoveAll(c => {
                if (c.Pinned) return false;
                long cost = Cost(c);
                if (count <= 0 || c.Time < cutoff || (Settings.Megabytes > 0 && cost > remaining)) return true;
                remaining -= cost;
                count--;
                return false;
            });
        }

        static long Cost(Clip item)
        {
            return item.Bytes + Encoding.UTF8.GetByteCount(item.Text) +
                (item.Original == null ? 0 : Encoding.UTF8.GetByteCount(item.Original));
        }

        public IEnumerable<Clip> All()
        {
            return History.Concat(Favorites).Concat(Notes).Concat(Stack.Items).Concat(Saved.SelectMany(s => s.Items));
        }
    }

    // A single, atomically replaced index. Large binary formats are encrypted separately,
    // so adding a two-word clip never requires rewriting all the screenshots.
    internal sealed class Store
    {
        readonly string directory, index, backup;
        public bool Recovered { get; private set; }
        public bool Rebuilt { get; private set; }
        readonly DataContractSerializer serializer = new DataContractSerializer(typeof(Library),
            null, int.MaxValue, false, false, null);
        public Store(string directory)
        {
            this.directory = directory;
            Directory.CreateDirectory(directory);
            index = Path.Combine(directory, "library.dat");
            backup = Path.Combine(directory, "library.bak");
        }

        public Library Load()
        {
            Recovered = Rebuilt = false;
            if (!File.Exists(index) && !File.Exists(backup) &&
                !Directory.EnumerateFiles(directory, "*.blob").Any(p => Valid(Path.GetFileNameWithoutExtension(p))))
                return new Library();
            var data = TryLoad(index);
            if (data != null) return data;

            // Never overwrite an unreadable index or prune the only copy of its blobs.
            data = TryLoad(backup);
            string recovery = Path.Combine(directory, "Recovery-" + Guid.NewGuid().ToString("N"));
            if (File.Exists(index) || data == null) Directory.CreateDirectory(recovery);
            if (File.Exists(index)) File.Move(index, Path.Combine(recovery, "library.dat"));
            if (data == null)
            {
                Rebuilt = true;
                if (File.Exists(backup)) File.Move(backup, Path.Combine(recovery, "library.bak"));
                foreach (var path in Directory.GetFiles(directory, "*.blob"))
                    if (Valid(Path.GetFileNameWithoutExtension(path))) File.Move(path, Path.Combine(recovery, Path.GetFileName(path)));
                data = new Library();
                data.Settings.Paused = true; // The user's app exclusions may have been lost.
            }
            Recovered = true;
            Save(data, false);
            return data;
        }

        Library TryLoad(string path)
        {
            if (!File.Exists(path)) return null;
            try { return ReadLibrary(path); }
            catch (CryptographicException) { return null; }
            catch (InvalidDataException) { return null; }
            catch (SerializationException) { return null; }
            catch (EndOfStreamException) { return null; }
            catch (XmlException) { return null; }
            // Access errors and future formats must propagate without moving user data.
        }

        Library ReadLibrary(string path)
        {
            using (var bytes = new MemoryStream(Read(path)))
            using (var zip = new DeflateStream(bytes, CompressionMode.Decompress))
            using (var reader = XmlDictionaryReader.CreateBinaryReader(zip, XmlDictionaryReaderQuotas.Max))
            {
                var data = (Library)serializer.ReadObject(reader);
                if (data == null) throw new InvalidDataException();
                if (data.Version != 1) throw new NotSupportedException("Unsupported library version");
                var p = data.Settings;
                if (p == null || p.Hotkeys == null || p.Hotkeys.Length != Hotkeys.Names().Length || p.Rules == null ||
                    p.Apps == null || p.IgnorePattern == null || p.Rules.Any(r => r == null) ||
                    p.Days < 0 || p.Days > 36500 || p.Limit < 1 || p.Scale < 100 || p.Scale > 175 ||
                    data.History == null || data.Favorites == null || data.Notes == null || data.Folders == null ||
                    data.Stack == null || data.Stack.Items == null || data.Saved == null ||
                    data.Saved.Any(s => s == null || s.Items == null) || data.All().Any(c => c == null))
                    throw new InvalidDataException();
                p.MaskedApps = p.MaskedApps ?? ""; // Absent in older libraries.
                data.Trim(DateTime.UtcNow);
                return data;
            }
        }

        public void Save(Library data, bool collect = true)
        {
            data.Trim(DateTime.UtcNow);
            using (var bytes = new MemoryStream())
            {
                using (var zip = new DeflateStream(bytes, CompressionLevel.Fastest, true))
                using (var writer = XmlDictionaryWriter.CreateBinaryWriter(zip))
                    serializer.WriteObject(writer, data);
                // Mirror the latest commit, including deletions, so recovery cannot bring
                // back cleared history or point at blobs that have been garbage collected.
                var encrypted = Protect(bytes.ToArray());
                Commit(index, encrypted);
                Commit(backup, encrypted);
            }
            if (!collect) return;
            // Only collect after a successful commit. A saved stack may outlive its source clips.
            var live = new HashSet<string>(data.All().SelectMany(c => c.Blobs()), StringComparer.Ordinal);
            foreach (var path in Directory.EnumerateFiles(directory, "*.blob"))
            {
                var key = Path.GetFileNameWithoutExtension(path);
                if (Valid(key) && !live.Contains(key)) File.Delete(path);
            }
        }

        public string Put(byte[] bytes)
        {
            if (bytes == null) return null;
            string key;
            using (var sha = SHA256.Create()) key = BitConverter.ToString(sha.ComputeHash(bytes)).Replace("-", "");
            string path = Path.Combine(directory, key + ".blob");
            if (!File.Exists(path)) Commit(path, Protect(bytes));
            return key;
        }

        static bool Valid(string key) { return key != null && Regex.IsMatch(key, @"\A[A-F0-9]{64}\z"); }
        public byte[] Get(string key)
        {
            if (key == null) return null;
            if (!Valid(key)) throw new InvalidDataException();
            return Read(Path.Combine(directory, key + ".blob"));
        }

        static byte[] Read(string path)
        {
            return ProtectedData.Unprotect(File.ReadAllBytes(path), null, DataProtectionScope.CurrentUser);
        }

        static byte[] Protect(byte[] bytes)
        {
            return ProtectedData.Protect(bytes, null, DataProtectionScope.CurrentUser);
        }

        static void Commit(string path, byte[] encrypted)
        {
            string temp = path + ".new";
            File.WriteAllBytes(temp, encrypted);
            if (File.Exists(path)) File.Replace(temp, path, null);
            else File.Move(temp, path);
        }
    }

    internal static class L
    {
        public static bool Chinese = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "zh";
        public static string T(string en, string zh) { return Chinese ? zh : en; }
        public static void Set(int language)
        {
            Chinese = language == 2 || (language == 0 && CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "zh");
        }

        public static readonly string[] Kinds = { "Text", "Rich text", "Markdown", "Code", "Command", "JSON", "HTML",
            "CSS", "Number", "Card", "Phone", "Password", "Image", "Document", "Spreadsheet", "Link", "Email", "Color",
            "Video", "Music", "File", "Folder", "Figma", "Encoded" };
        static readonly string[] ZhKinds = { "文本", "富文本", "Markdown", "代码", "命令", "JSON", "HTML",
            "CSS", "数字", "银行卡", "电话", "密码", "图片", "文档", "表格", "链接", "邮箱", "颜色",
            "视频", "音乐", "文件", "文件夹", "Figma", "编码" };
        public static string Kind(string kind)
        {
            int i = Array.IndexOf(Kinds, kind);
            return Chinese && i >= 0 ? ZhKinds[i] : kind;
        }
    }
}
