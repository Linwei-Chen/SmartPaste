// SPDX-License-Identifier: MIT
using Microsoft.Win32;
using System;
using System.Collections.Generic;
using System.Linq;
using System.Reflection;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Controls;
using Windows.Media.Ocr;

namespace SmartPaste
{
    internal sealed class Options : Ui
    {
        const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
        readonly TabControl tabs;
        readonly List<Rule> rules;
        readonly ListBox rulesList;
        readonly List<TextBox> shortcuts = new List<TextBox>();

        StackPanel Page(string title)
        {
            var form = new StackPanel { Margin = new Thickness(15, 10, 15, 10) };
            tabs.Items.Add(new TabItem { Header = title, Padding = new Thickness(10, 6, 10, 6),
                Content = new ScrollViewer { Content = form, Background = Surface, VerticalScrollBarVisibility = ScrollBarVisibility.Auto } });
            return form;
        }

        static TControl LineItem<TControl>(Panel panel, string title, TControl control) where TControl : Control
        {
            var row = Add(panel, new DockPanel { Margin = new Thickness(0, 4, 0, 4) });
            Add(row, Label(title), Dock.Left).Width = 204;
            return Add(row, control);
        }

        public Options(App app, History owner) : base(app, T("SmartPaste settings", "SmartPaste 设置"), 600, 560, owner)
        {
            FontSize = 14; MinWidth = 540;
            var panel = new DockPanel { Margin = new Thickness(14) };
            Content = panel;
            var footer = Add(panel, new DockPanel { LastChildFill = false, Margin = new Thickness(0, 12, 0, 0) }, Dock.Bottom);
            tabs = Add(panel, new TabControl { BorderBrush = Line });
            var general = Page(T("General", "通用"));
            var language = LineItem(general, T("Language", "语言"), Choices(new[] {"System", "English", "简体中文"}, Pref.Language, "Language"));
            var theme = LineItem(general, T("Appearance", "外观"), Choices(T("System|Light|Dark", "跟随系统|浅色|深色").Split('|'), Pref.Theme, "Theme"));
            var position = LineItem(general, T("Open near", "窗口位置"), Choices(T("Mouse cursor|Screen center|Active window", "鼠标|屏幕中心|活动窗口").Split('|'), Pref.Position, "Position"));
            var size = LineItem(general, T("Text size", "文字大小"), Choices(new[] {"100%", "125%", "150%", "175%"}, (Pref.Scale - 100) / 25, "Scale"));
            var languages = new[] {""}.Concat(OcrEngine.AvailableRecognizerLanguages.Select(l => l.LanguageTag)).ToArray();
            var ocr = LineItem(general, T("Text recognition", "文字识别"), Choices(languages.Select(x => x == "" ? T("Automatic", "自动") : x).ToArray(),
                Math.Max(0, Array.IndexOf(languages, Pref.OcrLanguage)), "OCR"));
            var remember = Add(general, Check(T("Reopen the last tab and folder", "打开时恢复上次的标签页和文件夹"), Pref.RememberPage));
            var fix = Add(general, Check(T("Join broken lines after OCR", "识别后修复断行"), Pref.FixOcr));
            var compact = Add(general, Check(T("Compact rows", "紧凑列表"), Pref.Compact));
            var quick = Add(general, Check(T("Floating Quick Bar", "悬浮快捷栏"), Pref.QuickBar));
            bool wasStartup = Registry.GetValue(@"HKEY_CURRENT_USER\" + RunKey, "SmartPaste", null) != null;
            var startup = Add(general, Check(T("Launch at sign-in", "登录时启动"), wasStartup));
            Add(general, Label(T("SmartPaste for Windows   ·   MIT   ·   Local storage", "SmartPaste Windows 版   ·   MIT   ·   本地存储"), false, true)).Margin = new Thickness(4, 14, 0, 0);

            var history = Page(T("Clipboard", "剪贴板"));
            var count = LineItem(history, T("History items (1–2000)", "历史条数 (1–2000)"), Field(Pref.Limit.ToString(), "Limit"));
            var days = LineItem(history, T("Days to keep (0 = all)", "保留天数 (0 不限)"), Field(Pref.Days.ToString(), "Days"));
            var mb = LineItem(history, T("History MB (0 = unlimited)", "容量 MB (0 不限)"), Field(Pref.Megabytes.ToString(), "MB"));
            var dedupe = Add(history, Check(T("Move duplicates to the top", "重复条目移至顶部"), Pref.Deduplicate));
            var text = Add(history, Check(T("Save text and formatting", "记录文本和格式"), Pref.SaveText));
            var images = Add(history, Check(T("Save images", "记录图片"), Pref.SaveImages));
            var files = Add(history, Check(T("Save file references", "记录文件路径"), Pref.SaveFiles));
            Add(history, Button(T("Clear unpinned history", "清空未置顶的历史"), () => {
                if (Confirm(T("Clear all unpinned history now?", "立即清空所有未置顶的历史？"))) app.ClearHistory();
            }));
            var privacy = Page(T("Privacy", "隐私"));
            var hide = Add(privacy, Check(T("Hide windows from screen capture where supported", "系统支持时在录屏中隐藏窗口"), Pref.PrivateWindows));
            var cards = Add(privacy, Check(T("Skip recognized card numbers", "忽略识别出的银行卡号"), Pref.SkipCards));
            var only = Add(privacy, Check(T("Only record from the listed apps", "仅记录下列应用"), Pref.OnlyListed));
            Add(privacy, Label(T("App list (ignored by default). Separate names with commas.", "应用列表（默认忽略），用英文逗号分隔进程名。"))).Margin = new Thickness(0, 14, 0, 6);
            var apps = Add(privacy, Field(Pref.Apps, "Apps"));
            Add(privacy, Label(T("Always mask copies from these apps (comma-separated)", "始终掩码这些应用的复制内容（用英文逗号分隔）"))).Margin = new Thickness(0, 14, 0, 6);
            var masked = Add(privacy, Field(Pref.MaskedApps, "Masked apps"));
            Add(privacy, Label(T("Skip matching text (regular expression)", "忽略匹配的文本（正则表达式）"))).Margin = new Thickness(0, 14, 0, 6);
            var ignore = Add(privacy, Field(Pref.IgnorePattern, "Ignore regex"));
            Add(privacy, Label(T("Windows privacy markers and known password managers are skipped. History is encrypted for your Windows account in %LOCALAPPDATA%\\SmartPaste.",
                "跳过带 Windows 隐私标记的内容和已知密码管理器。历史由 Windows 帐户加密，保存在 %LOCALAPPDATA%\\SmartPaste。"), false, true)).TextWrapping = TextWrapping.Wrap;
            var keys = Page(T("Shortcuts", "快捷键"));
            Add(keys, Label(T("Use Ctrl+Alt+V syntax. Leave blank to disable.", "格式如 Ctrl+Alt+V。留空即可禁用。"), false, true));
            var names = Hotkeys.Names();
            for (int i = 0; i < names.Length; i++)
            {
                var field = LineItem(keys, names[i], Field(Pref.Hotkeys[i], names[i]));
                field.MaxLength = 38;
                shortcuts.Add(field);
            }
            rules = new List<Rule>(Pref.Rules);
            var transforms = Page(T("Rules", "规则"));
            Add(transforms, Label(T("The first matching automatic rule rewrites the clipboard. Shift+Enter pastes the original text.",
                "首条匹配的自动规则会改写剪贴板。按 Shift+Enter 粘贴原文。"), false, true)).TextWrapping = TextWrapping.Wrap;
            rulesList = Add(transforms, new ListBox { Height = 215, Margin = new Thickness(0, 8, 0, 8) });
            ListRules();
            Add(transforms, Row(Button(T("Add", "添加"), () => EditRule(-1)), Button(T("Edit", "编辑"), () => {
                if (rulesList.SelectedIndex >= 0) EditRule(rulesList.SelectedIndex);
            }), Button(T("Delete", "删除"), () => {
                if (rulesList.SelectedIndex >= 0) { rules.RemoveAt(rulesList.SelectedIndex); ListRules(); }
            })));

            Add(footer, Row(Button(T("Cancel", "取消"), Close), Button(T("Save settings", "保存设置"), () => {
                int limit, age, budget;
                if (!int.TryParse(count.Text, out limit) || limit < 1 || limit > 2000 || !int.TryParse(days.Text, out age) || age < 0 || age > 36500 ||
                    !int.TryParse(mb.Text, out budget) || budget < 0) { MessageBox.Show(this, T("Check history limits.", "请检查保留限制。")); return; }
                try { new Regex(ignore.Text, RegexOptions.IgnoreCase, TimeSpan.FromMilliseconds(100)); }
                catch (ArgumentException) { MessageBox.Show(this, T("Invalid regular expression.", "正则表达式无效。")); return; }
                var bindings = shortcuts.Select(t => t.Text.Trim()).ToArray();
                var failed = app.Keys.Register(bindings);
                if (failed.Count > 0)
                {
                    app.Keys.Register(Pref.Hotkeys);
                    MessageBox.Show(this, T("Shortcut unavailable or invalid", "快捷键不可用或无效") + "\n" + string.Join(", ", failed)); return;
                }
                if (startup.IsChecked != wasStartup)
                {
                    try
                    {
                        using (var key = Registry.CurrentUser.CreateSubKey(RunKey))
                        {
                            if (wasStartup) key.DeleteValue("SmartPaste", false);
                            else key.SetValue("SmartPaste", "\"" + Assembly.GetExecutingAssembly().Location + "\" --background");
                        }
                    }
                    catch (Exception) { app.Keys.Register(Pref.Hotkeys); MessageBox.Show(this, T("Cannot change startup.", "无法更改启动设置。")); return; }
                }
                Pref.Hotkeys = bindings; Pref.Language = language.SelectedIndex; Pref.Theme = theme.SelectedIndex;
                Pref.Scale = 100 + 25 * size.SelectedIndex; Pref.Position = position.SelectedIndex;
                Pref.Limit = limit; Pref.Days = age; Pref.Megabytes = budget; Pref.Deduplicate = dedupe.IsChecked == true;
                Pref.SaveText = text.IsChecked == true; Pref.SaveImages = images.IsChecked == true; Pref.SaveFiles = files.IsChecked == true;
                Pref.PrivateWindows = hide.IsChecked == true; Pref.SkipCards = cards.IsChecked == true; Pref.OnlyListed = only.IsChecked == true;
                Pref.Apps = apps.Text; Pref.MaskedApps = masked.Text; Pref.IgnorePattern = ignore.Text; Pref.Rules = rules;
                Pref.OcrLanguage = languages[ocr.SelectedIndex]; Pref.FixOcr = fix.IsChecked == true;
                Pref.RememberPage = remember.IsChecked == true;
                Pref.QuickBar = quick.IsChecked == true; Pref.Compact = compact.IsChecked == true;
                app.Save(); DialogResult = true;
            }, true)), Dock.Right);
        }

        void ListRules()
        {
            rulesList.ItemsSource = rules.Select(r => (r.Auto ? "✓  " : "") + r.Name).ToList();
        }

        void EditRule(int index)
        {
            var original = index < 0 ? new Rule() : rules[index];
            var dialog = new Ui(app, T("Transform rule", "变换规则"), 540, 610, this) { FontSize = 14 };
            var form = new StackPanel { Margin = new Thickness(16) };
            dialog.Content = new ScrollViewer { Content = form, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
            var title = LineItem(form, T("Name", "名称"), Field(original.Name, "Name"));
            var automatic = Add(form, Check(T("Apply on copy", "复制时应用"), original.Auto));
            var kinds = new[] {""}.Concat(L.Kinds).ToArray();
            var kind = LineItem(form, T("Content", "内容类型"), Choices(kinds.Select(k => k == "" ? T("All", "全部") : L.Kind(k)).ToArray(),
                Array.IndexOf(kinds, original.Kind), "Kind"));
            var source = LineItem(form, T("Source app", "来源应用"), Field(original.App, "Source"));
            var site = LineItem(form, T("Source URL contains", "来源网址包含"), Field(original.Site, "URL"));
            var condition = LineItem(form, T("Text matches regex", "文本匹配正则"), Field(original.Condition, "Condition"));
            var lines = LineItem(form, T("Minimum lines", "最少行数"), Field(original.Lines.ToString(), "Lines"));
            var match = LineItem(form, T("Find regex", "查找正则"), Field(original.Pattern, "Regex"));
            var replacement = LineItem(form, T("Replace with", "替换为"), Field(original.Replacement, "Replacement"));
            var insensitive = Add(form, Check(T("Ignore case", "忽略大小写"), original.IgnoreCase));
            var steps = new List<string>(original.Steps);
            var preview = Add(form, Label("", false, true)); preview.TextWrapping = TextWrapping.Wrap;
            Action show = () => preview.Text = string.Join(" → ", steps.Select(Transforms.Label)); show();
            var step = Choices(Transforms.Ids.Select(Transforms.Label).ToArray(), 0, "Step", 180);
            Add(form, Row(step, Button(T("Add step", "添加步骤"), () => { steps.Add(Transforms.Ids[step.SelectedIndex]); show(); }),
                Button(T("Reset steps", "清空步骤"), () => { steps.Clear(); show(); })));
            Add(form, Button(T("Save rule", "保存规则"), () => {
                var rule = new Rule { Name = title.Text.Trim(), Auto = automatic.IsChecked == true, Kind = kinds[kind.SelectedIndex], Site = site.Text.Trim(),
                    App = source.Text.Trim(), Condition = condition.Text, Pattern = match.Text, Replacement = replacement.Text,
                    IgnoreCase = insensitive.IsChecked == true, Steps = steps };
                try
                {
                    if (!int.TryParse(lines.Text, out rule.Lines) || rule.Lines < 1) throw new ArgumentException();
                    rule.Validate();
                }
                catch (ArgumentException) { MessageBox.Show(dialog, T("Check the name, regular expressions and steps.", "请检查名称、正则表达式和步骤。")); return; }
                if (index < 0) rules.Add(rule); else rules[index] = rule;
                ListRules(); dialog.Close();
            }, true));
            dialog.ShowDialog();
        }
    }
}
