// SPDX-License-Identifier: MIT
using System;
using System.ComponentModel;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Threading;
using Forms = System.Windows.Forms;

[assembly: AssemblyTitle("SmartPaste")]
[assembly: AssemblyProduct("SmartPaste for Windows")]
[assembly: AssemblyCopyright("© 2026 SmartPaste contributors")]
[assembly: AssemblyVersion("1.1.0.0")]

namespace SmartPaste
{
    internal sealed class App : Application
    {
        const string Id = "SmartPaste.Windows.6F147EDF";
        static readonly int ShowMessage = (int)Native.RegisterWindowMessage(Id);
        readonly DispatcherTimer flush = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(350) };
        readonly Forms.NotifyIcon tray = new Forms.NotifyIcon();
        HwndSource receiver;
        History popup;
        Window quickBar;
        uint seen, own;
        string original;
        bool skip, busy, reading;
        internal IntPtr Target;
        internal Store Store;
        internal Library Data;
        internal Preferences Pref { get { return Data.Settings; } }
        internal Hotkeys Keys;
        internal bool Collect;

        [STAThread]
        public static void Main(string[] args)
        {
            bool first;
            using (var mutex = new Mutex(true, @"Local\" + Id, out first))
            {
                if (!first)
                {
                    var window = Native.FindWindow(null, Id);
                    if (window != IntPtr.Zero) Native.PostMessage(window, ShowMessage, IntPtr.Zero, IntPtr.Zero);
                    return;
                }
                try
                {
                    var app = new App { ShutdownMode = ShutdownMode.OnExplicitShutdown };
                    app.Start(args.Contains("--background"));
                    app.Run();
                }
                catch (Exception ex)
                {
                    MessageBox.Show(L.T("SmartPaste could not start. Existing data was left in place.", "无法启动 SmartPaste，已保留原有数据。") +
                        "\n" + ex.Message, "SmartPaste", MessageBoxButton.OK, MessageBoxImage.Error);
                }
            }
        }

        internal void Start(bool background)
        {
            if (Store == null) Store = new Store(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "SmartPaste"));
            Data = Store.Load();
            receiver = new HwndSource(new HwndSourceParameters(Id) { Width = 0, Height = 0, WindowStyle = 0 });
            receiver.AddHook(Message);
            Keys = new Hotkeys(receiver.Handle);
            seen = Native.GetClipboardSequenceNumber();
            if (!Native.AddClipboardFormatListener(receiver.Handle)) throw new Win32Exception();
            flush.Tick += (s, e) => Save();
            tray.Icon = System.Drawing.Icon.ExtractAssociatedIcon(Assembly.GetExecutingAssembly().Location);
            tray.MouseClick += (s, e) => { if (e.Button == Forms.MouseButtons.Left) Open(Pref.OpeningTab); };
            tray.Visible = true;
            Configure();
            if (!background) Open(Pref.OpeningTab);
        }

        internal void Configure()
        {
            L.Set(Pref.Language);
            Ui.Theme(Pref);
            var failed = Keys.Register(Pref.Hotkeys);
            if (failed.Count > 0) Notify(L.T("Change unavailable shortcuts in Settings", "请在设置中更换已占用的快捷键") + "\n" + string.Join(", ", failed));
            UpdateTray();
            UpdateQuickBar();
        }

        void UpdateQuickBar()
        {
            if (quickBar != null) { quickBar.Close(); quickBar = null; }
            if (Pref.QuickBar) quickBar = Ui.QuickBar(this);
        }

        internal void UpdateTray()
        {
            tray.Text = "SmartPaste" + (Pref.Paused ? L.T(" · Paused", " · 已暂停") : "  " + Pref.Hotkeys[0]);
            var menu = new Forms.ContextMenuStrip();
            var names = Hotkeys.Names();
            foreach (int i in new[] {0, 6, 9, 2, 4, 5})
                menu.Items.Add(names[i] + "    " + Pref.Hotkeys[i], null, (s, e) => Command(i));
            menu.Items.Add(new Forms.ToolStripSeparator());
            menu.Items.Add(Pref.Paused ? L.T("Resume capture", "继续记录") : L.T("Pause capture", "暂停记录"), null, (s, e) => Command(8));
            menu.Items.Add((skip ? "✓  " : "") + L.T("Ignore next copy", "忽略下一次复制"), null, (s, e) => { skip = !skip; UpdateTray(); });
            menu.Items.Add(L.T("Settings…", "设置…"), null, (s, e) => Open(4));
            menu.Items.Add(L.T("Quit SmartPaste", "退出 SmartPaste"), null, (s, e) => Shutdown());
            var old = tray.ContextMenuStrip;
            tray.ContextMenuStrip = menu;
            if (old != null) Dispatcher.BeginInvoke(new Action(old.Dispose), DispatcherPriority.Background);
        }

        IntPtr Message(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
        {
            if (msg == 0x031D && !reading) ReadClipboard();
            if (msg == 0x0312 || msg == ShowMessage)
            {
                int command = msg == ShowMessage ? 0 : unchecked((int)wParam.ToInt64() - 100);
                Dispatcher.BeginInvoke(new Action(() => Command(command)));
                handled = true;
            }
            return IntPtr.Zero;
        }

        async void ReadClipboard()
        {
            reading = true;
            try
            {
                for (int attempt = 0; attempt < 12; attempt++)
                {
                    await Task.Delay(attempt == 0 ? 10 : 30);
                    uint current = Native.GetClipboardSequenceNumber();
                    if (current == seen || current == own) break;
                    original = null;
                    if (Pref.Paused || skip) { seen = current; if (skip) { skip = false; UpdateTray(); } break; }
                    Clip clip;
                    uint sequence;
                    if (!Board.TryRead(receiver.Handle, Pref, Store, out clip, out sequence)) continue;
                    seen = sequence;
                    if (clip == null) break;
                    if (clip.Files == null && clip.Png == null)
                    {
                        var rule = Pref.Rules.FirstOrDefault(r => r.Matches(clip));
                        if (rule != null)
                        {
                            string result = rule.Apply(clip.Text);
                            if (result.Length > 0 && result != clip.Text)
                            {
                                var changed = Clip.FromText(result, clip.Source);
                                changed.Original = clip.Text;
                                changed.Url = clip.Url;
                                if (Board.TryWrite(receiver.Handle, Board.Formats(changed, Store, false), sequence, out own))
                                {
                                    original = clip.Text;
                                    clip = changed;
                                }
                            }
                        }
                    }
                    Data.Add(clip, Collect);
                    Changed();
                    break;
                }
            }
            catch (Exception) { Notify(L.T("Could not read this copy.", "无法读取本次复制。")); }
            finally { reading = false; }
        }

        internal void Changed()
        {
            Data.Trim(DateTime.UtcNow);
            flush.Stop();
            flush.Start();
            if (popup != null && popup.IsVisible && !popup.Modal) popup.Refresh();
        }

        internal void Save()
        {
            flush.Stop();
            try { Store.Save(Data); }
            catch (Exception) { Notify(L.T("Could not save. Check available disk space and permissions.", "保存失败。请检查磁盘空间与权限。")); }
        }

        internal void Notify(string text)
        {
            tray.ShowBalloonTip(2400, "SmartPaste", text, Forms.ToolTipIcon.Info);
        }

        void RememberTarget()
        {
            var foreground = Native.GetForegroundWindow();
            if (Native.External(foreground)) Target = foreground;
        }

        internal void Open(int tab)
        {
            RememberTarget();
            if (popup != null && popup.Modal) return;
            if (popup == null)
            {
                popup = new History(this);
                popup.Closed += (s, e) => popup = null;
            }
            popup.Open(tab);
        }

        internal void Command(int i)
        {
            if (popup != null && popup.Modal) return;
            RememberTarget();
            switch (i)
            {
                case 0: Open(Pref.OpeningTab); break;
                case 1: PastePlain(); break;
                case 2: Open(3); break;
                case 3: Paste(Data.Stack.Next, false, true); break;
                case 4: Open(2); if (popup != null) popup.Edit(null); break;
                case 5: Capture(); break;
                case 6: Open(1); break;
                case 7:
                    if (Data.History.Count > 0) { Data.Stack.Items.Add(Data.History[0].Copy()); Changed(); }
                    break;
                case 8: Pref.Paused = !Pref.Paused; UpdateTray(); Changed(); break;
                case 9: Open(2); break;
                case 10: Pref.QuickBar = !Pref.QuickBar; UpdateQuickBar(); Changed(); break;
            }
        }

        void PastePlain()
        {
            // Check the actual current clipboard. Paused, private or unrelated copies must never paste stale history.
            try
            {
                uint before = Native.GetClipboardSequenceNumber();
                string text = Board.PlainText(receiver.Handle, Pref);
                if (string.IsNullOrEmpty(text) || before != Native.GetClipboardSequenceNumber())
                {
                    Notify(L.T("No available clipboard text.", "当前剪贴板没有可用文本。"));
                    return;
                }
                if (own == Native.GetClipboardSequenceNumber() && original != null) text = original;
                Paste(new Clip { Text = text }, true, false);
            }
            catch (Exception) { Notify(L.T("Cannot read clipboard.", "无法读取剪贴板。")); }
        }

        internal async void Paste(Clip clip, bool plain, bool stack, bool copyOnly = false)
        {
            if (busy) return;
            if (clip == null) { Notify(L.T("Stack complete. Restart it to paste again.", "堆栈已粘贴完毕。可重置后再次粘贴。")); return; }
            busy = true;
            IntPtr target = Target;
            uint sequence = Native.GetClipboardSequenceNumber();
            try
            {
                if (plain && clip.Png != null && clip.Text.Length == 0)
                {
                    clip.Text = await Ocr.Read(Store.Get(clip.Png), Pref);
                    Changed();
                }
                if (!copyOnly && Native.External(Native.GetForegroundWindow()) && Native.GetForegroundWindow() != target)
                {
                    Notify(L.T("The destination changed. Paste cancelled.", "目标窗口已改变，已取消粘贴。"));
                    return;
                }
                var formats = Board.Formats(clip, Store, plain);
                if (popup != null && !popup.Sticky) popup.Hide();
                bool wrote = false;
                for (int attempt = 0; attempt < 10 && sequence == Native.GetClipboardSequenceNumber(); attempt++)
                {
                    if (Board.TryWrite(receiver.Handle, formats, sequence, out own)) { wrote = true; break; }
                    await Task.Delay(25);
                }
                if (!wrote) { Notify(L.T("Clipboard busy or changed. Please try again.", "剪贴板已更改或正忙，请重试。")); return; }
                original = plain ? null : clip.Original;
                if (copyOnly) return;
                uint published = own;
                if (!await Native.FocusTarget(target) || published != Native.GetClipboardSequenceNumber() || !Native.Stroke(target, 86, 17))
                {
                    Notify(L.T("Automatic paste stopped. Check the destination and clipboard.", "自动粘贴已停止，请检查目标窗口和剪贴板。"));
                    return;
                }
                if (stack && Data.Stack.Items.Contains(clip))
                {
                    Data.Stack.Cursor = Data.Stack.Items.IndexOf(clip) + 1;
                    Changed();
                    await Task.Delay(90);
                    if (published == Native.GetClipboardSequenceNumber()) Native.After(target, Data.Stack.After, Data.Stack.Suffix);
                }
            }
            catch (Exception) { Notify(L.T("Could not prepare this item for pasting.", "无法粘贴该条目。")); }
            finally { busy = false; }
        }

        async void Capture()
        {
            if (busy) return;
            busy = true;
            try
            {
                if (popup != null) popup.Hide();
                await Task.Delay(180);
                var image = Ocr.Select();
                if (image == null) return;
                uint before = Native.GetClipboardSequenceNumber();
                var clip = Clip.FromText(await Ocr.Read(image, Pref), "OCR");
                if (!Pref.Paused && Pref.SaveText) { Data.Add(clip, Collect); Changed(); }
                original = null;
                bool copied = Board.TryWrite(receiver.Handle, Board.Formats(clip, Store, false), before, out own);
                Notify(copied ? L.T("Text copied.", "文字已复制。") : L.T("Clipboard changed. Copy skipped.", "剪贴板有变化，已跳过复制。"));
            }
            catch (Exception) { Notify(Ocr.Failure); }
            finally { busy = false; }
        }

        protected override void OnExit(ExitEventArgs e)
        {
            Native.RemoveClipboardFormatListener(receiver.Handle);
            Keys.Dispose();
            Save();
            tray.Visible = false;
            tray.Dispose();
            receiver.Dispose();
            base.OnExit(e);
        }
    }
}
