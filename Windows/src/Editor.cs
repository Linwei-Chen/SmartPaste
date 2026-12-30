// SPDX-License-Identifier: MIT
using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using Microsoft.Win32;

namespace SmartPaste
{
    internal sealed class Editor : Ui
    {
        readonly TextBox editor;
        readonly TextBlock stats;
        readonly ComboBox transforms;
        readonly Clip clip;
        readonly bool note, snippet;
        readonly Image image;
        readonly string initial;

        public Editor(App app, History owner, Clip item, int tab, string folder)
            : base(app, tab == 2 ? T("Markdown note", "Markdown 笔记") : tab == 1 ? T("Favorite", "收藏") : T("Preview", "预览"), 680, 530, owner)
        {
            if (item != null && item.IsMasked) throw new InvalidOperationException("Protected item");
            note = tab == 2;
            clip = item ?? new Clip { Folder = folder, Source = "SmartPaste", Kind = note ? "Markdown" : "Text" };
            snippet = tab == 1 && clip.Files == null && clip.Png == null;
            var panel = new DockPanel { Margin = new Thickness(14) };
            Content = panel;
            var meta = Add(panel, Label(string.Join("   ·   ", new[] {L.Kind(clip.Kind), clip.Source, clip.Time.ToLocalTime().ToString("g"), clip.Url}
                .Where(v => v != "")), true));
            meta.Margin = new Thickness(3, 0, 3, 8);
            meta.FontSize = 14;
            var tools = Add(panel, new WrapPanel());
            transforms = Add(tools, Choices(Transforms.Ids.Select(Transforms.Label).Concat(Pref.Rules.Select(r => r.Name)).ToArray(),
                Array.IndexOf(Transforms.Ids, DefaultAction()), T("Transform", "变换"), 175));
            Add(tools, Button(T("Apply", "应用"), Transform));
            Add(tools, Button(T("Undo", "撤销"), () => editor.Undo(), false, "\uE7A7"));
            Add(tools, Button(T("Redo", "重做"), () => editor.Redo(), false, "\uE7A6"));
            var find = Field("", T("Find", "查找")); find.Width = 150;
            var replace = Field("", T("Replace", "替换")); replace.Width = 150;
            var bar = Row(find, replace, Button(T("Replace all", "全部替换"), () => {
                if (find.Text != "") Change(editor.Text.Replace(find.Text, replace.Text));
            }));
            Add(tools, Button(T("Replace", "替换"), () => { bar.Visibility = bar.IsVisible ? Visibility.Collapsed : Visibility.Visible; find.Focus(); }));
            Add(panel, bar).Visibility = Visibility.Collapsed;
            if (clip.Png != null) Add(tools, Button(T("Extract text", "提取文字"), ReadImage));
            if (note) Add(tools, Button(T("Checklist", "待办"), Checklist));
            var actions = Add(panel, new WrapPanel { HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 7, 0, 0) }, Dock.Bottom);
            if (snippet) Add(actions, Button(T("Save snippet", "保存片段"), SaveSnippet));
            if (!note) Add(actions, Button(T("Save as note", "存为笔记"), () => {
                if (editor.Text.Length == 0 || ProtectedText()) return;
                Data.Notes.Insert(0, SmartPaste.Clip.FromText(editor.Text, "SmartPaste")); app.Changed(); Close();
            }));
            Add(actions, Button(T("Export", "导出"), Export));
            Add(actions, Button(T("Split…", "拆分…"), Split));
            Add(actions, Button(T("Copy", "复制"), () => Finish(true)));
            Add(actions, Button(T("Paste", "粘贴"), () => Finish(false), true));
            stats = Add(panel, Label("", false, true), Dock.Bottom); stats.FontSize = 12;
            if (clip.Png != null)
            {
                image = Add(panel, new Image { MaxHeight = 210, Stretch = Stretch.Uniform, Margin = new Thickness(0, 8, 0, 0) });
                try { image.Source = Board.Decode(app.Store.Get(clip.Png), 800); }
                catch (Exception) { meta.Text = T("Image unavailable", "图片不可用"); }
            }
            editor = Add(panel, Field(clip.Text, T("Content", "内容"), true));
            initial = editor.Text;
            editor.Margin = new Thickness(0, 9, 0, 8);
            if (Classifier.Group(clip) == 7 || note || clip.Kind == "Markdown") editor.FontFamily = new FontFamily("Consolas, Microsoft YaHei UI");
            Count();
            editor.TextChanged += (s, e) => {
                Count();
                if (!note) return;
                if (!Data.Notes.Contains(clip)) Data.Notes.Insert(0, clip);
                clip.Text = editor.Text;
                clip.Kind = "Markdown";
                clip.Time = DateTime.UtcNow;
                app.Changed();
            };
            Loaded += (s, e) => { editor.Focus(); if (note) editor.CaretIndex = editor.Text.Length; };
            Closed += (s, e) => {
                if (note && clip.Text != initial && (Classifier.SensitiveKind(clip.Text) != null || Data.IsProtected(clip)))
                { Data.Mask(clip); app.Changed(); }
            };
            PreviewKeyDown += (s, e) => {
                if (Keyboard.Modifiers != ModifierKeys.Control) return;
                if (e.Key == Key.F) { bar.Visibility = Visibility.Visible; find.Focus(); e.Handled = true; }
                if (e.Key == Key.Enter) { Finish(false); e.Handled = true; }
                if (e.Key == Key.S && snippet) { SaveSnippet(); e.Handled = true; }
            };
        }

        string DefaultAction()
        {
            switch (clip.Kind)
            {
                case "JSON": return "jsonPretty";
                case "Color": return "colorRGB";
                case "Figma": case "Link": return "linkNoParams";
                case "Rich text": case "HTML": return "htmlToMarkdown";
                case "Markdown": return "removeMarkdown";
                default: return "fixText";
            }
        }

        void Count()
        {
            stats.Text = string.Format(T("Characters  {0:N0}    Words  {1:N0}    Lines  {2:N0}", "{0:N0} 字符    {1:N0} 词    {2:N0} 行"),
                editor.Text.Length, Regex.Matches(editor.Text, @"\S+").Count, editor.Text.Count(c => c == '\n') + 1) +
                (note ? T("    ·    Autosave", "    ·    自动保存") : "");
        }

        void Change(string text)
        {
            editor.SelectAll(); editor.SelectedText = text; editor.Select(0, 0); editor.Focus();
        }

        void Transform()
        {
            int i = transforms.SelectedIndex;
            try
            {
                string text = editor.Text;
                if (i >= Transforms.Ids.Length) { Change(Pref.Rules[i - Transforms.Ids.Length].Apply(text)); return; }
                string id = Transforms.Ids[i];
                if (clip.Html != null && text == initial && (id == "htmlToMarkdown" || id == "stripHTML"))
                    text = Encoding.UTF8.GetString(app.Store.Get(clip.Html)).TrimEnd('\0');
                Change(Transforms.Apply(id, text));
            }
            catch (Exception) { stats.Text = T("Transform failed. Original text kept.", "变换失败，已保留原文。"); }
        }

        async void ReadImage()
        {
            string before = editor.Text;
            try
            {
                var text = await Ocr.Read(app.Store.Get(clip.Png), Pref);
                if (!IsVisible || editor.Text != before) return;
                var recognized = SmartPaste.Clip.FromText(text, "OCR");
                if (recognized.Excluded(Pref.IgnorePattern, Pref.SkipCards)) { stats.Text = T("Excluded by privacy settings.", "隐私设置已忽略。"); return; }
                if (Data.IsProtected(recognized)) { Data.Mask(clip); app.Changed(); Close(); return; }
                clip.Text = text; Change(text); app.Changed();
            }
            catch (Exception) { stats.Text = Ocr.Failure; }
        }

        void Checklist()
        {
            int start = editor.GetCharacterIndexFromLineIndex(editor.GetLineIndexFromCharacterIndex(editor.CaretIndex));
            string line = editor.Text.Substring(start);
            string mark = line.StartsWith("- [ ] ") ? "- [x] " : "- [ ] ";
            editor.Select(start, Regex.IsMatch(line, @"^- \[[ xX]\] ") ? 6 : 0);
            editor.SelectedText = mark;
            editor.Select(start + mark.Length, 0);
            editor.Focus();
        }

        void SaveSnippet()
        {
            if (editor.Text.Length == 0) return;
            if (ProtectedText()) return;
            if (initial != editor.Text)
            {
                clip.Text = editor.Text; clip.Kind = Classifier.Classify(clip.Text);
                clip.Html = clip.Rtf = clip.Original = null; clip.Bytes = 0;
            }
            if (!Data.Favorites.Contains(clip)) Data.Favorites.Insert(0, clip);
            app.Changed(); Close();
        }

        void Finish(bool copy)
        {
            if (editor.Text.Length == 0 && clip.Png == null) return;
            var result = editor.Text == initial ? clip : SmartPaste.Clip.FromText(editor.Text, "SmartPaste");
            Close();
            Dispatcher.BeginInvoke(new Action(() => app.Paste(result, false, false, copy)));
        }

        void Export()
        {
            if (ProtectedText()) return;
            bool png = clip.Png != null && editor.Text.Length == 0;
            var dialog = new SaveFileDialog { Filter = png ? "PNG|*.png" : "Markdown|*.md|Text|*.txt", FileName = "SmartPaste" };
            if (dialog.ShowDialog(this) != true) return;
            try
            {
                if (png) File.WriteAllBytes(dialog.FileName, app.Store.Get(clip.Png));
                else File.WriteAllText(dialog.FileName, editor.Text);
            }
            catch (Exception) { stats.Text = T("Could not save this file.", "无法保存文件。"); }
        }

        bool ProtectedText()
        {
            if (!Data.IsProtected(SmartPaste.Clip.FromText(editor.Text, "SmartPaste"))) return false;
            stats.Text = T("Protected content", "内容已掩码");
            return true;
        }

        void Split()
        {
            if (ProtectedText()) return;
            var menu = new ContextMenu();
            var names = T("Cells (TSV)|Lines|Comma|Semicolon|Period|Dash|Tab|Space|Custom",
                "表格单元格|行|逗号|分号|句号|破折号|制表符|空格|自定义").Split('|');
            foreach (bool toStack in new[] {true, false})
            {
                var root = new MenuItem { Header = toStack ? T("To Stack", "到堆栈") : T("To history", "到历史") };
                menu.Items.Add(root);
                for (int i = 0; i < names.Length; i++)
                {
                    int index = i;
                    var entry = new MenuItem { Header = names[i] };
                    entry.Click += (s, e) => {
                        var sep = index == 8 ? Ask(T("Separator", "分隔符"), "") : "";
                        if (index == 8 && sep == "") return;
                        var parts = Transforms.Split(editor.Text, index, sep).Select(x => SmartPaste.Clip.FromText(x, "SmartPaste")).ToArray();
                        if (toStack) foreach (var part in parts) Data.Enqueue(part);
                        else foreach (var part in parts.Reverse()) Data.Add(part, false);
                        app.Changed(); Close();
                        Dispatcher.BeginInvoke(new Action(() => app.Open(toStack ? 3 : 0)));
                    };
                    root.Items.Add(entry);
                }
            }
            menu.IsOpen = true;
        }
    }
}
