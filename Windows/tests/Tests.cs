// SPDX-License-Identifier: MIT
using System;
using System.IO;
using System.Linq;
using System.Text;

namespace SmartPaste
{
    internal static partial class Tests
    {
        static int checks;
        static void Equal<T>(T expected, T actual, string name)
        {
            if (!object.Equals(expected, actual))
                throw new Exception(string.Format("{0} expected {1}, got {2}", name, expected, actual));
            checks++;
        }

        [STAThread]
        public static int Main(string[] args)
        {
            try
            {
                Run(args);
                return 0;
            }
            catch (Exception ex) { Console.Error.WriteLine(ex); return 1; }
        }

        static void Run(string[] args)
        {
            SearchAndClassification();
            TextTools();
            QueueAndStorage();
            PrivacyAndRecovery();
            if (args.Contains("--native")) NativeClipboard();
            if (args.Contains("--ocr")) ImageOcr();
            Console.WriteLine("Passed {0} checks.", checks);
        }

        static void SearchAndClassification()
        {
            string[,] cases = {
                {"Hello 你好", "Text"}, {"# Heading", "Markdown"}, {"class Widget {}", "Code"}, {"git status", "Command"},
                {"{\"key\": 42}", "JSON"}, {"<p>OK</p>", "HTML"}, {".name { color: red; }", "CSS"},
                {"$1,234.25", "Number"}, {"4111 1111 1111 1111", "Card"}, {"+44 1234 567890", "Phone"},
                {"https://example.com", "Link"}, {"test@example.org", "Email"}, {"#12345678", "Color"},
                {"https://www.figma.com/design/test", "Figma"}, {"SGVsbG8gV2luZG93cyE=", "Encoded"},
                {@"C:\Program Files\Test", "Text"}, {"2026-12-23", "Text"}, {"[1,]", "Text"}
            };
            for (int i = 0; i < cases.GetLength(0); i++) Equal(cases[i, 1], Classifier.Classify(cases[i, 0]), cases[i, 0]);
            Equal("Document", Classifier.FileKind("notes.pdf"), "Document");
            Equal("Image", Classifier.FileKind("photo.png"), "Image");
            Equal("Spreadsheet", Classifier.FileKind("data.xlsx"), "Spreadsheet");
            var p = new Preferences { Apps = "example.exe, Other" };
            Equal(true, Classifier.IgnoreApp("Example", p), "Ignore process");
            p.OnlyListed = true;
            Equal(false, Classifier.IgnoreApp("Example", p), "Allow process");
            Equal(true, Classifier.IgnoreApp("Unknown", p), "Skip unlisted processes");
            p.Apps = "KeePassXC";
            Equal(true, Classifier.IgnoreApp("KeePassXC", p), "Never record known password managers");
            var c = Clip.FromText("Café 你好 file 123", "SampleApp");
            Equal(true, new Query("cafe", 1).Matches(c), "Accents");
            Equal(true, new Query("C 你 1", 2).Matches(c), "Fuzzy");
            Equal(true, new Query(@"\d{3}$", 3).Matches(c), "Regex");
            Equal(false, new Query("(", 3).Matches(c), "Broken regex");
            Equal(true, new Query("smpapp", 0).Matches(c), "Mixed search by app");
            Equal(true, new Query("😀", 1).Find("A😀B").SequenceEqual(new[] {1,2}), "UTF-16 highlights");
            uint mods, key;
            Equal(true, Hotkeys.Parse("Ctrl+Alt+V", out mods, out key) && mods == 3 && key == 86, "History hotkey");
            Equal(false, Hotkeys.Parse("Ctrl+V", out mods, out key), "Do not intercept native paste");
            Equal(Hotkeys.Names().Length, p.Hotkeys.Length, "All actions have settings");
            p.LastTab = 2;
            Equal(0, p.OpeningTab, "Always start in history by default");
            p.RememberPage = true;
            Equal(2, p.OpeningTab, "Remember Notes tab");
            Equal(false, Hotkeys.Parse("V", out mods, out key), "Reject plain typing");
            Equal(false, Hotkeys.Parse("Win+not-a-key", out mods, out key), "Reject invalid shortcut");
        }

        static void TextTools()
        {
            string[,] cases = {
                {"upper","a","A"}, {"lower","B","b"}, {"titleCase","two words","Two Words"},
                {"kebabCase","One_TWO","one-two"}, {"snakeCase","One-Two","one_two"}, {"camelCase","one TWO","oneTwo"},
                {"removeSpaces"," a\tb\n","ab"}, {"collapseSpaces"," a  b \n\n\nc","a b\r\n\r\nc"},
                {"trimLines"," A   \n B","A\r\nB"}, {"removeEmptyLines","a\n \nb","a\r\nb"},
                {"dedupeLines","b\nb\na","b\r\na"}, {"sortLines","b\na","a\r\nb"},
                {"fixText","of-\nﬁce\ntext\n\n中\n文","office text\r\n\r\n中文"}, {"antiAI","“ok”—…","\"ok\"-..."},
                {"removeMarkdown","# **Hello** snake_case","Hello snake_case"}, {"stripHTML","<p>A&amp;B</p>","A&B"},
                {"htmlToMarkdown","<a href=\"url\">name</a>","[name](url)"}, {"addBullets","x","- x"},
                {"addNumbers","a\n\nb","1. a\r\n\r\n2. b"}, {"trailingComma","x","x,"}, {"removeCommas","1,234","1234"},
                {"digitsOnly","x1a2","12"}, {"linkNoParams","https://example.org/p?a=1#x","https://example.org/p"},
                {"linkDomain","https://www.example.org/x","example.org"}, {"linkMarkdown","https://e.org","[e.org](https://e.org)"},
                {"jsonPretty","{\"a\":1}","{\r\n  \"a\": 1\r\n}"}, {"jsonMinify","[ 1, \"a b\" ]","[1,\"a b\"]"},
                {"jsonKeys","{\"b\":1,\"a\":2}","a\r\nb"}, {"colorRGB","#f00","rgb(255, 0, 0)"},
                {"colorHSL","#00ff00","hsl(120, 100%, 50%)"}, {"colorSwiftUI","#fff","Color(red: 1.000, green: 1.000, blue: 1.000)"},
                {"colorCSS","#11223380","color: rgba(17, 34, 51, 0.50);"}, {"encodeBase64","你好","5L2g5aW9"},
                {"decodeBase64","5L2g5aW9","你好"}, {"urlEncode","a +b","a%20%2Bb"}, {"urlDecode","a%20%2Bb","a +b"}
            };
            Equal(Transforms.Ids.Length, cases.GetLength(0), "Transform coverage");
            for (int i = 0; i < cases.GetLength(0); i++)
                Equal(cases[i, 2], Transforms.Apply(cases[i, 0], cases[i, 1]), cases[i, 0]);
            Equal(4, Transforms.Split("a\tb\r\nc\td", 0, "").Length, "TSV");
            Equal(3, Transforms.Split("a,b， c", 2, "").Length, "Chinese separator");
            Equal(1000, Transforms.Split(new string('x', 1100).Replace("x", "x,"), 2, "").Length, "Split limit");
            var r = new Rule { Name = "Clean", Auto = true, App = "Editor", Condition = "^item", Pattern = @"^item\s*", Replacement = "" };
            r.Steps.Add("upper");
            r.Validate();
            Equal(true, r.Matches(Clip.FromText("item hello", "editor")), "Matching rule");
            Equal(false, r.Matches(Clip.FromText("item hello", "other")), "Rule app filter");
            Equal("HELLO", r.Apply("item hello"), "Rule chain");
        }

        static void PrivacyAndRecovery()
        {
            const string number = "4111 1111 1111 1111";
            var card = Clip.FromText(number, "Bank");
            var secret = Clip.FromText("password: hello-world", "App");
            Equal("Password", secret.Kind, "Password label");
            Equal("Password", Classifier.Classify("密码：示例"), "Chinese password label");
            Equal("Text", Classifier.Classify("Password reset instructions"), "Password prose");
            Equal("Password", Classifier.Classify("{\"password\":\"sample\"}"), "JSON password");
            Equal(true, Classifier.Listed("Sample", "other, sample.exe"), "Sensitive app list");
            Equal(false, Classifier.Listed("SampleApp", "sample"), "App name exact match");
            Equal(false, Classifier.Listed("Sample", null), "Older settings");
            Equal(true, card.Masked && secret.Masked, "Persist protection");
            Equal(false, card.Title().Contains("41"), "Masked title");
            Equal(false, new Rule { Auto = true }.Matches(card), "Do not transform masked content");
            for (int i = 0; i < 4; i++)
            {
                Equal(false, new Query("4111", i).Matches(card), "Card excluded from search");
                Equal(false, new Query("hello", i).Matches(secret), "Secret excluded from search");
            }
            var data = new Library();
            data.Settings.SkipCards = true;
            data.Add(card, true);
            Equal(0, data.History.Count, "Opt out of cards");
            data.Settings.SkipCards = false;
            data.Add(card, true);
            data.Add(secret, true);
            data.Enqueue(card);
            Equal(0, data.Stack.Items.Count, "No protected entries in Stack");
            var manual = Clip.FromText("manual test", "App");
            data.Add(manual, true);
            data.Favorites.Add(manual.Copy());
            data.Saved.Add(data.Stack.Snapshot("saved"));
            data.Notes.Add(new Clip { Text = "transformed", Original = manual.Text });
            data.Mask(manual);
            Equal(true, data.Notes.Last().IsMasked, "Mask follows a rule's retained original");
            Equal(true, data.IsProtected(Clip.FromText("transformed", "Other")), "Protected rule result remains hidden");
            data.Add(Clip.FromText("manual test", "Another app"), true);
            Equal(true, data.All().All(c => c.IsMasked), "Mask follows duplicates and snapshots");
            Equal(1, data.Stack.Items.Count, "Do not collect manually masked duplicate");

            string temp = Path.Combine(Path.GetTempPath(), "SmartPaste-tests-" + Guid.NewGuid().ToString("N"));
            string path = Path.Combine(temp, "library.dat"), backup = Path.Combine(temp, "library.bak");
            try
            {
                var store = new Store(temp);
                data.Settings.MaskedApps = "PrivateApp";
                var snapshot = new Board.Snapshot { Source = "PrivateApp", Masked = true,
                    Text = Encoding.Unicode.GetBytes("sample"), Html = Encoding.UTF8.GetBytes("secret") };
                data.Favorites.Add(Clip.FromText("sample", "Other"));
                data.Add(snapshot.Prepare(store, "", false), true);
                Equal(true, data.Favorites.Last().IsMasked, "Mask an existing duplicate from another app");
                Equal(0, Directory.GetFiles(temp, "*.blob").Length, "No protected rich format written");
                snapshot.Source = "Figma";
                snapshot.Text = Encoding.Unicode.GetBytes(number);
                Equal(null, snapshot.Prepare(store, "", true), "Ignore cards before writing rich formats");
                var legacy = new Clip { Text = "legacy", Original = number };
                data.History.Add(legacy);
                store.Save(data);
                var loaded = store.Load();
                Equal(true, loaded.All().All(c => c.IsMasked), "Masked on disk and old originals protected");
                Equal("PrivateApp", loaded.Settings.MaskedApps, "Sensitive app settings restored");
                Equal(true, loaded.History.Any(c => c.Text == number), "Card available for explicit paste");
                Equal(false, store.Recovered, "Healthy startup");

                var blob = store.Put(Encoding.UTF8.GetBytes("test payload"));
                loaded.History.Add(new Clip { Png = blob, Kind = "Image" });
                loaded.History.RemoveAll(c => c.Text == number);
                store.Save(loaded);
                File.WriteAllText(path, "broken index");
                var recovered = store.Load();
                Equal(true, store.Recovered && !store.Rebuilt, "Restore encrypted backup");
                Equal(false, recovered.History.Any(c => c.Text == number), "Do not resurrect deleted history");
                Equal(true, recovered.History.Any(c => c.Png == blob), "Restore blob reference");
                Equal("test payload", Encoding.UTF8.GetString(store.Get(blob)), "Backup retains blob bytes");
                Equal("broken index", File.ReadAllText(Directory.GetFiles(temp, "library.dat", SearchOption.AllDirectories).Single(f => f != path)), "Isolate original bytes");
                store.Load();
                Equal(false, store.Recovered, "Recovered index is healthy on restart");
                File.Delete(path);
                Equal(recovered.History.Count, store.Load().History.Count, "Missing primary");

                File.WriteAllBytes(path, new byte[0]);
                File.WriteAllBytes(backup, new byte[] { 0, 1, 2, 3 });
                var fresh = store.Load();
                Equal(true, store.Recovered && store.Rebuilt, "Recover two unreadable indexes");
                Equal(true, fresh.Settings.Paused, "Do not capture before reviewing lost exclusions");
                Equal(0, fresh.History.Count, "Rebuild empty library");
                store.Save(fresh);
                Equal(1, Directory.GetFiles(temp, "*.blob", SearchOption.AllDirectories).Length, "Keep orphaned blobs in quarantine");
                Equal(true, store.Load().Settings.Paused, "Rebuilt index survives restart");
                File.Delete(path);
                File.Delete(backup);
                store.Put(Encoding.UTF8.GetBytes("orphan"));
                fresh = store.Load();
                Equal(true, store.Rebuilt && fresh.Settings.Paused, "Missing indexes with encrypted payloads");
                Equal(2, Directory.GetFiles(temp, "*.blob", SearchOption.AllDirectories).Length, "Preserve orphaned payloads");
                fresh.Version++;
                store.Save(fresh);
                bool unsupported = false;
                try { store.Load(); } catch (NotSupportedException) { unsupported = true; }
                Equal(true, unsupported && File.Exists(path), "Do not overwrite newer formats");
            }
            finally { if (Directory.Exists(temp)) Directory.Delete(temp, true); }
        }

        static void QueueAndStorage()
        {
            string temp = Path.Combine(Path.GetTempPath(), "SmartPaste-tests-" + Guid.NewGuid().ToString("N"));
            try
            {
                var store = new Store(temp);
                var data = store.Load();
                var c = Clip.FromText("private sample 你好", "source");
                c.Pinned = true;
                data.Add(c, true);
                data.Add(Clip.FromText("second", "source"), true);
                data.Add(Clip.FromText(c.Text, "source"), false);
                Equal(2, data.History.Count, "Deduplicate");
                Equal(true, data.History[0].Pinned, "Keep pin");
                data.Settings.Days = 5;
                data.History[1].Time = DateTime.UtcNow.AddDays(-7);
                data.Trim(DateTime.UtcNow);
                Equal(1, data.History.Count, "Expire old entry");
                data.Settings.Limit = 1;
                data.Add(Clip.FromText("newest", ""), false);
                data.Trim(DateTime.UtcNow);
                Equal(true, data.History.Single().Pinned, "Retention honors pins");
                data.Stack.Move(0, 1);
                Equal(c.Text, data.Stack.Next.Text, "Reordering keeps cursor");
                data.Stack.Remove(0);
                Equal(0, data.Stack.Cursor, "Remove before cursor");
                var bytes = Encoding.UTF8.GetBytes("private image data");
                var blob = store.Put(bytes);
                Equal(blob, store.Put(bytes), "Identical blob");
                data.Stack.Items.Add(new Clip { Png = blob, Kind = "Image" });
                data.Saved.Add(data.Stack.Snapshot("copy"));
                data.Stack.Items.Clear();
                data.Settings.RememberPage = true;
                data.Settings.LastTab = 1;
                data.Settings.LastFolder = "Examples";
                data.Notes.Add(Clip.FromText("first\r\nsecond 😀", "SmartPaste"));
                store.Save(data);
                var loaded = store.Load();
                Equal(1, loaded.Settings.OpeningTab, "Restore Favorites across launches");
                Equal("Examples", loaded.Settings.LastFolder, "Restore folder across launches");
                Equal(c.Text, loaded.History.Single().Text, "Encrypted history roundtrip");
                Equal(data.Notes[0].Text, loaded.Notes[0].Text, "Unicode note roundtrip");
                Equal(true, bytes.SequenceEqual(store.Get(loaded.Saved.Single().Items.Last().Png)), "Saved stack retains blob");
                Equal(false, Directory.GetFiles(temp).Any(path => Encoding.UTF8.GetString(File.ReadAllBytes(path)).Contains("private")), "No plaintext payloads");
                loaded.Saved.Clear();
                store.Save(loaded);
                Equal(0, Directory.GetFiles(temp, "*.blob").Length, "Collect unreferenced blobs");
                var formats = Board.Formats(new Clip { Text = "edited", Original = "source" }, store, true);
                Equal("source\0", Encoding.Unicode.GetString(formats[13]), "Plain paste restores original");
            }
            finally { if (Directory.Exists(temp)) Directory.Delete(temp, true); }
        }
    }
}
