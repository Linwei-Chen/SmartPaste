// SPDX-License-Identifier: MIT
using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Automation;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Shell;

namespace SmartPaste
{
    internal sealed class History : Ui
    {
        readonly ListBox list;
        readonly TextBox search;
        readonly ComboBox mode, filter;
        readonly TextBlock empty, status, placeholder;
        readonly Button[] tabs = new Button[4];
        readonly Button sticky, paste, preview, copy;
        readonly DockPanel extra;
        int tab;
        string folder = "";
        internal bool Modal { get { return OwnedWindows.Count > 0; } }
        internal bool Sticky;
        Clip Selected { get { return list.SelectedItem == null ? null : (Clip)((ListBoxItem)list.SelectedItem).Tag; } }

        public History(App app) : base(app, "SmartPaste", 594, 566)
        {
            MinWidth = 550; MinHeight = 360;
            if (Pref.RememberPage && Data.Folders.Contains(Pref.LastFolder)) folder = Pref.LastFolder;
            Topmost = true;
            WindowStyle = WindowStyle.None;
            WindowStartupLocation = WindowStartupLocation.Manual;
            WindowChrome.SetWindowChrome(this, new WindowChrome { CaptionHeight = 0, ResizeBorderThickness = new Thickness(5), GlassFrameThickness = new Thickness(0) });
            var body = new DockPanel { Margin = new Thickness(14, 9, 14, 10) };
            Content = new Border { BorderBrush = Line, BorderThickness = new Thickness(1), Child = body };
            var header = Add(body, new DockPanel { Background = Brushes.Transparent });
            header.MouseLeftButtonDown += (s, e) => DragMove();
            Add(header, new Image { Source = Logo, Height = 24, Margin = new Thickness(2, 0, 9, 0) }, Dock.Left);
            sticky = Button(T("Keep open", "固定窗口") + "  Ctrl+P", ToggleSticky, false, "\uE718");
            Add(header, Row(Button(T("Capture text", "屏幕取字"), () => app.Command(5), false, "\uE722"),
                sticky, Button(T("Settings", "设置") + "  Ctrl+,", app.ShowSettings, false, "\uE713"),
                Button(T("Hide", "隐藏") + "  Esc", Hide, false, "\uE8BB")), Dock.Right);
            Add(header, Label("SmartPaste", true)).FontSize = 17;
            var nav = Add(body, Row());
            nav.Margin = new Thickness(0, 8, 0, 7);
            string[] labels = T("History|Favorites|Notes|Stack", "历史记录|收藏|笔记|堆栈").Split('|');
            for (int i = 0; i < labels.Length; i++)
            {
                int index = i;
                tabs[i] = Add(nav, Button(labels[i], () => Switch(index)));
                tabs[i].MinWidth = 82;
            }

            var tools = new DockPanel();
            Add(body, new Border { Background = Paper, Child = tools, BorderBrush = Line, BorderThickness = new Thickness(1),
                CornerRadius = new CornerRadius(8), Padding = new Thickness(8, 2, 3, 2), Margin = new Thickness(1, 0, 1, 9) });
            var icon = Add(tools, Glyph("\uE721", 15), Dock.Left); icon.Foreground = Muted;
            filter = Add(tools, Choices(T("All types|Text|Images|Links|Email|Colors|Files|Code|Numbers",
                "全部类型|文本|图片|链接|邮箱|颜色|文件|代码|数字").Split('|'), 0, T("Filter", "筛选"), 104), Dock.Right);
            mode = Add(tools, Choices(T("Mixed|Exact|Fuzzy|Regex", "混合|精确|模糊|正则").Split('|'), Pref.Search, T("Search mode", "搜索模式"), 86), Dock.Right);
            var field = Add(tools, new Grid());
            string hint = T("Search text or app", "搜索内容或应用");
            search = Add(field, Field("", hint));
            search.BorderThickness = new Thickness(0);
            search.MaxLength = 512;
            placeholder = Add(field, Label(hint, false, true));
            placeholder.IsHitTestVisible = false;
            placeholder.Margin = new Thickness(10, 0, 0, 0);
            extra = Add(body, new DockPanel { LastChildFill = false, Margin = new Thickness(0, 0, 0, 6) });
            var actions = Add(body, new DockPanel { Margin = new Thickness(0, 8, 0, 0) }, Dock.Bottom);
            paste = Button(T("Paste  ↵", "粘贴  ↵"), () => Use(Selected, false), true);
            preview = Button(T("Preview", "预览"), () => Edit(Selected));
            copy = Button(T("Copy", "复制"), Copy);
            Add(actions, Row(Button(T("More", "更多"), Menu, false, "\uE712"), preview, copy, paste), Dock.Right);
            status = Add(actions, Label("", false, true)); status.FontSize = 12;
            var center = Add(body, new Grid());
            list = Add(center, new ListBox { Background = Brushes.Transparent, BorderThickness = new Thickness(0),
                HorizontalContentAlignment = HorizontalAlignment.Stretch });
            ScrollViewer.SetHorizontalScrollBarVisibility(list, ScrollBarVisibility.Disabled);
            empty = Add(center, Label("", true, true));
            empty.TextAlignment = TextAlignment.Center; empty.TextWrapping = TextWrapping.Wrap;
            empty.IsHitTestVisible = false; empty.LineHeight = 26; empty.Margin = new Thickness(12);
            list.SelectionChanged += (s, e) => UpdateStatus();
            list.MouseDoubleClick += (s, e) => { if (e.ChangedButton == MouseButton.Left && Hit(e) != null) Use(Selected, false); };
            list.PreviewMouseRightButtonUp += (s, e) => { var row = Hit(e); if (row != null) { row.IsSelected = true; Menu(); e.Handled = true; } };
            search.TextChanged += (s, e) => Refresh();
            filter.SelectionChanged += (s, e) => Refresh();
            mode.SelectionChanged += (s, e) => { Pref.Search = mode.SelectedIndex; Refresh(); };
            PreviewKeyDown += KeyPress;
            Deactivated += (s, e) => { if (!Sticky && IsEnabled && !Modal && (list.ContextMenu == null || !list.ContextMenu.IsOpen)) Hide(); };
        }

        ListBoxItem Hit(MouseButtonEventArgs e)
        {
            return ItemsControl.ContainerFromElement(list, e.OriginalSource as DependencyObject) as ListBoxItem;
        }

        internal void Open(int index)
        {
            if (!IsVisible)
            {
                Native.Place(this, Pref.Position, app.Target);
                Show();
            }
            Activate();
            Switch(index);
        }

        void ToggleSticky()
        {
            Sticky = !Sticky;
            sticky.Background = Sticky ? Pale : Paper;
            sticky.Foreground = Sticky ? Accent : Ink;
        }

        void Switch(int index)
        {
            tab = index;
            Pref.LastTab = tab;
            list.SelectedIndex = -1;
            for (int i = 0; i < tabs.Length; i++)
            {
                tabs[i].Background = i == index ? Pale : Brushes.Transparent;
                tabs[i].Foreground = i == index ? Accent : Muted;
                tabs[i].FontWeight = i == index ? FontWeights.SemiBold : FontWeights.Normal;
            }
            search.Clear();
            filter.SelectedIndex = 0;
            extra.Children.Clear();
            if (tab == 1)
            {
                var folders = new[] { T("All favorites", "所有收藏") }.Concat(Data.Folders).ToArray();
                var pick = Add(extra, Choices(folders, Math.Max(0, Array.IndexOf(folders, folder)), T("Folder", "文件夹"), 168), Dock.Left);
                pick.SelectionChanged += (s, e) => { folder = pick.SelectedIndex == 0 ? "" : (string)pick.SelectedItem; Pref.LastFolder = folder; Refresh(); };
                Add(extra, Button(T("+ Folder", "+ 文件夹"), () => {
                    string name = Ask(T("New folder", "新建文件夹"), "");
                    if (name != "" && !folders.Contains(name)) { Data.Folders.Add(name); Pref.LastFolder = folder = name; Switch(tab); app.Changed(); }
                }), Dock.Left);
                Add(extra, Button(T("+ Snippet", "+ 片段"), () => Edit(null)), Dock.Right);
            }
            if (tab == 2) Add(extra, Button(T("+ New note", "+ 新建笔记"), () => Edit(null)), Dock.Right);
            if (tab == 3)
            {
                var collect = Add(extra, Check(T("Collect copies", "收集复制"), app.Collect), Dock.Left);
                collect.Click += (s, e) => app.Collect = collect.IsChecked == true;
                var after = Add(extra, Choices(T("After · None|Tab|Enter|Shift+Enter|Right|Escape|Space|Comma|Semicolon|Custom text",
                    "粘贴后 · 无|Tab|Enter|Shift+Enter|右移|Esc|空格|逗号|分号|自定义文本").Split('|'), Data.Stack.After, T("After paste", "粘贴后"), 120), Dock.Left);
                after.SelectionChanged += (s, e) => {
                    Data.Stack.After = after.SelectedIndex;
                    if (Data.Stack.After == 9) Data.Stack.Suffix = Ask(T("Text after paste", "粘贴后追加文本"), Data.Stack.Suffix);
                    app.Changed();
                };
                Add(extra, Button(T("Restart", "重置"), () => { Data.Stack.Cursor = 0; app.Changed(); }), Dock.Left);
                Add(extra, Button(T("Manage", "管理"), ManageStack), Dock.Right);
            }
            extra.Visibility = extra.Children.Count == 0 ? Visibility.Collapsed : Visibility.Visible;
            Refresh();
            search.Focus();
        }

        internal void Refresh()
        {
            int index = Math.Max(0, list.SelectedIndex);
            list.Items.Clear();
            list.ContextMenu = null;
            var query = new Query(search.Text, mode.SelectedIndex);
            placeholder.Visibility = search.Text.Length == 0 ? Visibility.Visible : Visibility.Hidden;
            IEnumerable<Clip> items = tab == 0 ? Data.History.OrderByDescending(c => c.Pinned).AsEnumerable() :
                tab == 1 ? Data.Favorites.Where(c => folder == "" || c.Folder == folder) :
                tab == 2 ? Data.Notes.OrderByDescending(c => c.Time).AsEnumerable() : Data.Stack.Items;
            foreach (var c in items)
            {
                if ((filter.SelectedIndex > 0 && filter.SelectedIndex != Classifier.Group(c)) || !query.Matches(c)) continue;
                var row = new ListBoxItem { Tag = c, Padding = new Thickness(0), Margin = new Thickness(0, 1, 0, 1), Focusable = false };
                row.VerticalContentAlignment = VerticalAlignment.Stretch;
                row.Loaded += (s, e) => { if (row.Content == null) row.Content = MakeRow(row, c, query); };
                row.Height = Pref.Compact ? 42 : 54 + Math.Max(0, Size - 14);
                list.Items.Add(row);
            }
            if (tab == 3 && Data.Stack.Next != null)
            {
                int pos = list.Items.Cast<ListBoxItem>().ToList().FindIndex(r => r.Tag == Data.Stack.Next);
                if (pos >= 0) index = pos;
            }
            if (search.IsKeyboardFocused && tab != 3) index = 0;
            Select(index);
            empty.Visibility = list.Items.Count > 0 ? Visibility.Hidden : Visibility.Visible;
            empty.Text = query.Invalid ? T("Invalid or slow regular expression", "正则表达式无效或超时") :
                search.Text != "" || filter.SelectedIndex != 0 ? T("No matching items", "未找到匹配项") :
                tab == 0 ? (Pref.Paused ? T("Capture is paused. Resume from the tray menu.", "记录已暂停。请从托盘菜单继续。") :
                    T("Copy something to get started", "复制内容后将在这里显示") + "\n" +
                    T("Press ", "按 ") + Pref.Hotkeys[0] + T(" to find it here.", " 打开历史记录。")) :
                tab == 1 ? T("Star a clip with Ctrl+D or add a snippet.", "按 Ctrl+D 收藏内容或新建片段。") :
                tab == 2 ? T("Start a Markdown note with Ctrl+N.", "按 Ctrl+N 新建 Markdown 笔记。") :
                    T("Turn on Collect copies or add items with Ctrl+S.", "启用收集复制，或按 Ctrl+S 将内容加入堆栈。");
            UpdateStatus();
        }

        void Select(int index)
        {
            list.SelectedIndex = Math.Max(-1, Math.Min(list.Items.Count - 1, Math.Max(0, index)));
            if (list.SelectedItem != null) list.ScrollIntoView(list.SelectedItem);
        }

        UIElement MakeRow(ListBoxItem row, Clip c, Query query)
        {
            var grid = new DockPanel { Margin = new Thickness(11, 2, 10, 2) };
            var tile = Add(grid, new Border { Width = 32, Height = 32, CornerRadius = new CornerRadius(7), Background = Pale,
                Margin = new Thickness(0, 0, 11, 0), VerticalAlignment = VerticalAlignment.Center }, Dock.Left);
            string[] glyphs = { "", "\uE8A5", "\uEB9F", "\uE71B", "\uE715", "\uE790", "\uE8B7", "\uE943", "\uE8EF" };
            var glyph = Glyph(c.IsMasked ? "\uE72E" : glyphs[Classifier.Group(c)], 16); glyph.Foreground = Accent; tile.Child = glyph;
            if (!c.IsMasked && c.Kind == "Color" && c.Files == null)
            {
                string hex = c.Text.Trim();
                if (hex.Length == 9) hex = hex.Substring(0, 7);
                tile.Background = Brush(hex); tile.Child = null;
            }
            if (!c.IsMasked && c.Png != null)
            {
                try { tile.Child = new Image { Source = Board.Decode(app.Store.Get(c.Png), 72), Stretch = Stretch.Uniform }; }
                catch (Exception) { /* Leave the image glyph for unavailable thumbnails. */ }
            }
            bool star = !c.IsMasked && tab != 1 && Data.Favorites.Any(f => f.Same(c));
            string time = c.Time.ToLocalTime().ToString(c.Time.ToLocalTime().Date == DateTime.Today ? "HH:mm" : "MMM d");
            if (tab == 3) time = c == Data.Stack.Next ? T("Next", "下一项") : (Data.Stack.Items.IndexOf(c) + 1).ToString();
            var right = Add(grid, Label((c.Pinned && tab == 0 ? "●  " : "") + (star ? "★  " : "") + time, false, true), Dock.Right);
            right.FontSize = 12; right.Margin = new Thickness(8, 0, 0, 0);
            var body = Add(grid, new StackPanel { VerticalAlignment = VerticalAlignment.Center });
            string title = c.Title();
            AutomationProperties.SetName(row, title);
            var line = Add(body, Label("", false));
            var hits = query.Find(title);
            if (hits == null || hits.Count == 0) line.Text = title;
            else
            {
                int i = 0;
                var match = new HashSet<int>(hits);
                while (i < title.Length)
                {
                    int first = i++;
                    while (i < title.Length && match.Contains(i) == match.Contains(first)) i++;
                    var run = new Run(title.Substring(first, i - first));
                    if (match.Contains(first)) { run.Foreground = Accent; run.FontWeight = FontWeights.Bold; }
                    line.Inlines.Add(run);
                }
            }
            if (!Pref.Compact)
            {
                var info = Add(body, Label(c.IsMasked ? T("Protected", "已掩码") : string.Join("   ·   ", new[] { L.Kind(c.Kind), c.Source, c.Folder }.Where(x => x != "")), false, true));
                info.FontSize = 12;
            }
            var card = new Border { Background = Paper, Child = grid, CornerRadius = new CornerRadius(7), Padding = new Thickness(1) };
            Action update = () => card.Background = row.IsSelected ? Pale : Paper;
            row.Selected += (s, e) => update(); row.Unselected += (s, e) => update(); update();
            return card;
        }

        void UpdateStatus()
        {
            paste.IsEnabled = Selected != null && (tab != 3 || !Selected.IsMasked);
            preview.IsEnabled = copy.IsEnabled = Selected != null && !Selected.IsMasked;
            if (Selected != null && Selected.IsMasked)
            {
                status.Text = T("Protected · Preview and copy disabled", "已掩码 · 已禁用预览和复制");
                return;
            }
            status.Text = (Pref.Paused ? T("Paused", "已暂停") : tab == 3 ? (Data.Stack.Items.Count - Data.Stack.Cursor) + T(" left", " 项剩余") :
                list.Items.Count + T(" items", " 项")) + "     ↑↓   " + T("Select    Space   Preview", "选择    空格   预览");
        }


        void Use(Clip c, bool plain)
        {
            if (c != null) app.Paste(c, plain, tab == 3);
        }
        void Copy() { if (Selected != null && !Selected.IsMasked) app.Paste(Selected, false, false, true); }

        internal void Edit(Clip c)
        {
            if (Modal || (c != null && c.IsMasked) || (c == null && tab != 1 && tab != 2)) return;
            new Editor(app, this, c, tab, tab == 1 ? folder : "").ShowDialog();
            Refresh();
        }

        void Favorite(Clip c, string name)
        {
            if (c == null || c.IsMasked) return;
            var old = Data.Favorites.FirstOrDefault(f => f.Same(c));
            if (old != null && old.Folder == name) RemoveSaved(old);
            else if (old != null) old.Folder = name;
            else { var saved = c.Copy(); saved.Folder = name; Data.Favorites.Insert(0, saved); }
            app.Changed();
        }

        void RemoveSaved(Clip clip)
        {
            if (Confirm(T("Remove this item from favorites?", "从收藏中移除该条目？"))) Data.Favorites.Remove(clip);
        }

        void Remove(Clip c)
        {
            if (c == null) return;
            if ((tab == 1 || tab == 2) && !Confirm(T("Delete this saved item?", "删除这条已保存的内容？"))) return;
            if (tab == 3) Data.Stack.Remove(Data.Stack.Items.IndexOf(c));
            else (tab == 0 ? Data.History : tab == 1 ? Data.Favorites : Data.Notes).Remove(c);
            app.Changed();
        }

        void ManageStack()
        {
            var menu = new ContextMenu();
            Action<string, Action> add = (label, action) => {
                var item = new MenuItem { Header = label };
                item.Click += (s, e) => action(); menu.Items.Add(item);
            };
            add(T("Save stack…", "保存堆栈…"), () => {
                var name = Ask(T("Stack name", "堆栈名称"), "");
                if (name == "") return;
                var existing = Data.Saved.FirstOrDefault(x => x.Name == name);
                if (existing != null && !Confirm(T("Replace saved stack?", "覆盖已保存的堆栈？"))) return;
                Data.Saved.Remove(existing); Data.Saved.Add(Data.Stack.Snapshot(name)); app.Changed();
            });
            add(T("Clear stack", "清空堆栈"), () => {
                if (Confirm(T("Clear current stack?", "清空当前堆栈？"))) { Data.Stack = new PasteStack(); Switch(3); app.Changed(); }
            });
            foreach (var stack in Data.Saved)
            {
                add(T("Load  ·  ", "载入  ·  ") + stack.Name, () => {
                    if (Data.Stack.Items.Count == 0 || Confirm(T("Replace current stack?", "替换当前堆栈？")))
                    { Data.Stack = stack.Snapshot(stack.Name); Switch(3); app.Changed(); }
                });
                add(T("Delete  ·  ", "删除  ·  ") + stack.Name, () => {
                    if (Confirm(T("Delete saved stack?", "删除已保存的堆栈？"))) { Data.Saved.Remove(stack); app.Changed(); }
                });
            }
            list.ContextMenu = menu; menu.IsOpen = true;
        }

        void Menu()
        {
            var c = Selected;
            if (c == null) return;
            var menu = new ContextMenu();
            Action<string, Action> add = (label, action) => {
                var item = new MenuItem { Header = label };
                item.Click += (s, e) => action(); menu.Items.Add(item);
            };
            if (tab != 3 || !c.IsMasked) add(T("Paste plain text     Shift+Enter", "粘贴纯文本     Shift+Enter"), () => Use(c, true));
            if (tab == 0) add(c.Pinned ? T("Unpin", "取消置顶") : T("Pin to top", "置顶"), () => { c.Pinned = !c.Pinned; app.Changed(); });
            if (c.IsMasked)
            {
                add(T("Delete     Ctrl+Del", "删除     Ctrl+Del"), () => Remove(c));
                list.ContextMenu = menu; menu.IsOpen = true;
                return;
            }
            if (tab == 0) add(T("Mask permanently", "永久掩码"), () => {
                if (Confirm(T("Hide this content and matching saved copies permanently?", "永久隐藏此内容及已保存的相同副本？")))
                { Data.Mask(c); app.Changed(); app.Save(); }
            });
            var saved = Data.Favorites.FirstOrDefault(f => f.Same(c));
            add(saved == null ? T("Favorite     Ctrl+D", "收藏     Ctrl+D") : T("Unfavorite     Ctrl+D", "取消收藏     Ctrl+D"),
                () => Favorite(c, saved == null ? "" : saved.Folder));
            foreach (var name in Data.Folders.Where(f => saved == null || saved.Folder != f))
                add(T("Save in  ·  ", "保存到  ·  ") + name, () => Favorite(c, name));
            if (tab != 3) add(T("Add to Stack     Ctrl+S", "加入堆栈     Ctrl+S"), () => { Data.Enqueue(c); app.Changed(); });
            else
            {
                int i = Data.Stack.Items.IndexOf(c);
                add(T("Start here", "从此处开始"), () => { Data.Stack.Cursor = i; app.Changed(); });
                add(T("Move up", "上移"), () => { Data.Stack.Move(i, i - 1); app.Changed(); });
                add(T("Move down", "下移"), () => { Data.Stack.Move(i, i + 1); app.Changed(); });
            }
            add(T("Delete     Ctrl+Del", "删除     Ctrl+Del"), () => Remove(c));
            list.ContextMenu = menu; menu.IsOpen = true;
        }

        void KeyPress(object sender, KeyEventArgs e)
        {
            if (e.Key == Key.N && Keyboard.Modifiers == ModifierKeys.Control)
            {
                e.Handled = true;
                Switch(2);
                Edit(null);
                return;
            }
            if (mode.IsDropDownOpen || filter.IsDropDownOpen || e.OriginalSource is ComboBox ||
                (e.OriginalSource is Button && (e.Key == Key.Enter || e.Key == Key.Space))) return;
            bool ctrl = Keyboard.Modifiers == ModifierKeys.Control;
            e.Handled = true;
            if (e.Key == Key.Escape) { if (search.Text != "") search.Clear(); else Hide(); }
            else if (e.Key == Key.Down || e.Key == Key.Up) Select(list.SelectedIndex + (e.Key == Key.Up ? -1 : 1));
            else if (e.Key == Key.Enter) Use(Selected, Keyboard.Modifiers == ModifierKeys.Shift);
            else if (e.Key == Key.Space && (search.Text.Length == 0 || !search.IsKeyboardFocused || ctrl)) Edit(Selected);
            else if (ctrl && e.Key == Key.P) ToggleSticky();
            else if (ctrl && e.Key == Key.F) { search.Focus(); search.SelectAll(); }
            else if (ctrl && e.Key == Key.OemComma) app.ShowSettings();
            else if (ctrl && e.Key == Key.Delete) Remove(Selected);
            else if (ctrl && e.Key == Key.D && Selected != null && !Selected.IsMasked)
            {
                var saved = Data.Favorites.FirstOrDefault(f => f.Same(Selected));
                Favorite(Selected, saved == null ? "" : saved.Folder);
            }
            else if (ctrl && e.Key == Key.S && Selected != null) { Data.Enqueue(Selected); app.Changed(); }
            else if (ctrl && e.Key == Key.C && search.SelectionLength == 0) Copy();
            else if (ctrl && (e.Key == Key.Left || e.Key == Key.Right)) Switch((tab + (e.Key == Key.Left ? 3 : 1)) % 4);
            else if (ctrl && e.Key >= Key.D1 && e.Key <= Key.D9 && e.Key - Key.D1 < list.Items.Count)
            { Select(e.Key - Key.D1); Use(Selected, false); }
            else e.Handled = false;
        }
    }
}
