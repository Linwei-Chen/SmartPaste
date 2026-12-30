// SPDX-License-Identifier: MIT
using System;
using System.ComponentModel;
using System.Collections.Generic;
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
        readonly DispatcherTimer retry = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(20) };
        readonly Queue<Board.Snapshot> queue = new Queue<Board.Snapshot>();
        Task processing = Task.CompletedTask;
        long pendingBytes;
        int attempts, generation;
        bool skip, busy, capturing, pending, quitting, configuring;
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
            Listen();
            Keys = new Hotkeys(receiver.Handle);
            flush.Tick += (s, e) => Save();
            tray.Icon = System.Drawing.Icon.ExtractAssociatedIcon(Assembly.GetExecutingAssembly().Location);
            tray.MouseClick += (s, e) => { if (e.Button == Forms.MouseButtons.Left) Open(Pref.OpeningTab); };
            tray.Visible = true;
            Configure();
            if (Store.Recovered) Notify(Store.Rebuilt
                ? L.T("Unreadable history was isolated. Capture is paused. Review privacy settings before resuming.", "无法读取的历史已隔离，记录已暂停。请先检查隐私设置。")
                : L.T("History restored from the encrypted backup.", "已从加密备份恢复历史。"));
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
            menu.Items.Add(L.T("Settings…", "设置…"), null, (s, e) => ShowSettings());
            menu.Items.Add(L.T("Quit SmartPaste", "退出 SmartPaste"), null, async (s, e) => {
                quitting = true;
                retry.Stop();
                await processing;
                Shutdown();
            });
            var old = tray.ContextMenuStrip;
            tray.ContextMenuStrip = menu;
            if (old != null) Dispatcher.BeginInvoke(new Action(old.Dispose), DispatcherPriority.Background);
        }

        internal void Listen()
        {
            receiver = new HwndSource(new HwndSourceParameters(Id) { Width = 0, Height = 0, WindowStyle = 0 });
            receiver.AddHook(Message);
            retry.Tick += (s, e) => ReadClipboard();
            seen = Native.GetClipboardSequenceNumber();
            if (!Native.AddClipboardFormatListener(receiver.Handle)) throw new Win32Exception();
        }

        IntPtr Message(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
        {
            if (msg == 0x031D) { attempts = 0; ReadClipboard(); }
            if (msg == 0x0312 || msg == ShowMessage)
            {
                int command = msg == ShowMessage ? 0 : unchecked((int)wParam.ToInt64() - 100);
                Dispatcher.BeginInvoke(new Action(() => Command(command)));
                handled = true;
            }
            return IntPtr.Zero;
        }

        // Snapshot each accessible update immediately, even during the previous clip's
        // encode/save. A busy clipboard or a reentrant owner schedules another read.
        void ReadClipboard()
        {
            if (quitting) return;
            if (capturing) { pending = true; return; }
            retry.Stop();
            capturing = true;
            pending = false;
            uint current = Native.GetClipboardSequenceNumber();
            try
            {
                if (current == seen || current == own || Native.GetClipboardOwner() == receiver.Handle) return;
                original = null;
                if (Pref.Paused || skip)
                {
                    seen = current;
                    if (skip) { skip = false; UpdateTray(); }
                    return;
                }
                Board.Snapshot snapshot;
                if (!Board.TryCapture(receiver.Handle, Pref, current, out snapshot))
                {
                    pending = ++attempts <= 15;
                    return;
                }
                seen = snapshot == null ? current : snapshot.Sequence;
                if (snapshot == null) return;
                if (pendingBytes + snapshot.Size > 256L * 1048576 || queue.Count >= 2048)
                {
                    Notify(L.T("Capture queue full. This copy was skipped.", "记录队列已满，已跳过本次复制。"));
                    return;
                }
                snapshot.Collect = Collect;
                snapshot.Generation = generation;
                pendingBytes += snapshot.Size;
                queue.Enqueue(snapshot);
                if (queue.Count == 1) processing = Dispatcher.InvokeAsync<Task>(Drain).Task.Unwrap();
            }
            catch (Exception) { seen = current; Notify(L.T("Could not read this copy.", "无法读取本次复制。")); }
            finally
            {
                capturing = false;
                if (pending || current != Native.GetClipboardSequenceNumber())
                {
                    retry.Interval = TimeSpan.FromMilliseconds(20 * Math.Max(1, Math.Min(10, attempts)));
                    retry.Start();
                }
            }
        }

        async Task Drain()
        {
            int batch = 0;
            while (queue.Count != 0)
            {
                var snapshot = queue.Peek();
                long size = snapshot.Size;
                string ignore = Pref.IgnorePattern;
                bool skipCards = Pref.SkipCards;
                try
                {
                    if (snapshot.Generation != generation) continue;
                    var clip = await Task.Run(() => snapshot.Prepare(Store, ignore, skipCards));
                    if (clip == null || snapshot.Generation != generation || Pref.Paused) continue;
                    if (Pref.Rules.Count > 0 && clip.Files == null && clip.Png == null &&
                        snapshot.Sequence == Native.GetClipboardSequenceNumber() && !Data.IsProtected(clip))
                        clip = await ApplyRule(clip, snapshot);
                    if (snapshot.Generation == generation) Data.Add(clip, snapshot.Collect);
                }
                catch (Exception) { Notify(L.T("Could not process this copy.", "无法处理本次复制。")); }
                finally
                {
                    queue.Dequeue();
                    pendingBytes -= size;
                    if (++batch % 32 == 0 || queue.Count == 0) Changed();
                }
            }
        }

        async Task<Clip> ApplyRule(Clip clip, Board.Snapshot snapshot)
        {
            var rules = Pref.Rules;
            try
            {
                var changed = await Task.Run(() => {
                    var rule = rules.FirstOrDefault(r => r.Matches(clip));
                    if (rule == null) return null;
                    string text = rule.Apply(clip.Text);
                    return text.Length == 0 || text == clip.Text ? null : Clip.FromText(text, clip.Source);
                });
                if (changed == null || snapshot.Generation != generation || rules != Pref.Rules ||
                    Data.IsProtected(clip) || Data.IsProtected(changed)) return clip;
                changed.Original = clip.Text;
                changed.Url = clip.Url;
                if (!Board.TryWrite(receiver.Handle, Board.Formats(changed, Store, false), snapshot.Sequence, out own)) return clip;
                original = clip.Text;
                return changed;
            }
            catch (Exception)
            {
                Notify(L.T("Rule failed. Kept the original copy.", "规则执行失败，已保留原文。"));
                return clip;
            }
        }

        internal void ClearHistory()
        {
            generation++;
            seen = Native.GetClipboardSequenceNumber();
            Data.History.RemoveAll(c => !c.Pinned);
            Changed();
            Save();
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
            try { Store.Save(Data, queue.Count == 0); }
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

        internal void ShowSettings()
        {
            if (configuring || (popup != null && popup.Modal)) return;
            bool visible = popup != null && popup.IsVisible;
            configuring = true;
            try
            {
                if (new Options(this, visible ? popup : null).ShowDialog() == true)
                {
                    if (popup != null) popup.Close();
                    Configure();
                }
            }
            finally { configuring = false; }
            if (visible && popup == null) Open(Pref.OpeningTab);
            else if (visible) popup.Refresh();
        }

        internal void Open(int tab)
        {
            RememberTarget();
            if (configuring || (popup != null && popup.Modal)) return;
            if (popup == null)
            {
                popup = new History(this);
                popup.Closed += (s, e) => popup = null;
            }
            popup.Open(tab);
        }

        internal void Command(int i)
        {
            if (configuring || (popup != null && popup.Modal)) return;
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
                    if (Data.History.Count > 0) { Data.Enqueue(Data.History[0]); Changed(); }
                    break;
                case 8: generation++; Pref.Paused = !Pref.Paused; UpdateTray(); Changed(); break;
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
                Paste(Clip.FromText(text, "SmartPaste"), true, false);
            }
            catch (Exception) { Notify(L.T("Cannot read clipboard.", "无法读取剪贴板。")); }
        }

        internal async void Paste(Clip clip, bool plain, bool stack, bool copyOnly = false)
        {
            if (busy) return;
            if (clip == null) { Notify(L.T("Stack complete. Restart it to paste again.", "堆栈已粘贴完毕。可重置后再次粘贴。")); return; }
            if (Data.IsProtected(clip))
            {
                clip.Mask();
                if (copyOnly || stack) { Notify(L.T("Protected item. Paste directly from history.", "已掩码，请从历史记录直接粘贴。")); return; }
            }
            busy = true;
            IntPtr target = Target;
            uint sequence = Native.GetClipboardSequenceNumber();
            try
            {
                if (plain && clip.Png != null && clip.Text.Length == 0)
                {
                    string text = await Ocr.Read(Store.Get(clip.Png), Pref);
                    var recognized = Clip.FromText(text, "OCR");
                    if (recognized.Excluded(Pref.IgnorePattern, Pref.SkipCards)) return;
                    clip.Text = text;
                    if (Data.IsProtected(recognized)) Data.Mask(clip);
                    Changed();
                    if (stack && clip.IsMasked) return;
                }
                if (!copyOnly && Native.External(Native.GetForegroundWindow()) && Native.GetForegroundWindow() != target)
                {
                    Notify(L.T("The destination changed. Paste cancelled.", "目标窗口已改变，已取消粘贴。"));
                    return;
                }
                var formats = Board.Formats(clip, Store, plain);
                if (popup != null && !popup.Sticky) popup.Hide();
                if (!copyOnly && !await Native.FocusTarget(target))
                {
                    Notify(L.T("Select a destination and try again.", "请选择目标窗口后重试。"));
                    return;
                }
                bool wrote = false;
                for (int attempt = 0; attempt < 10 && sequence == Native.GetClipboardSequenceNumber(); attempt++)
                {
                    if (!copyOnly && Native.GetForegroundWindow() != target) return;
                    if (Board.TryWrite(receiver.Handle, formats, sequence, out own)) { wrote = true; break; }
                    await Task.Delay(25);
                }
                if (!wrote) { Notify(L.T("Clipboard busy or changed. Please try again.", "剪贴板已更改或正忙，请重试。")); return; }
                original = plain ? null : clip.Original;
                if (copyOnly) return;
                uint published = own;
                if (published != Native.GetClipboardSequenceNumber() || !Native.Stroke(target, 86, 17))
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
                var image = await Ocr.Select(Pref.PrivateWindows);
                if (image == null) return;
                uint before = Native.GetClipboardSequenceNumber();
                var clip = Clip.FromText(await Ocr.Read(image, Pref), "OCR");
                if (!Pref.Paused && Pref.SaveText && !clip.Excluded(Pref.IgnorePattern, Pref.SkipCards)) { Data.Add(clip, Collect); Changed(); }
                else if (Data.IsProtected(clip)) clip.Mask();
                original = null;
                bool copied = Board.TryWrite(receiver.Handle, Board.Formats(clip, Store, false), before, out own);
                Notify(copied ? L.T("Text copied.", "文字已复制。") : L.T("Clipboard changed. Copy skipped.", "剪贴板有变化，已跳过复制。"));
            }
            catch (Exception) { Notify(Ocr.Failure); }
            finally { busy = false; }
        }

        protected override void OnExit(ExitEventArgs e)
        {
            quitting = true;
            retry.Stop();
            Native.RemoveClipboardFormatListener(receiver.Handle);
            if (Keys != null) Keys.Dispose();
            Save();
            tray.Visible = false;
            tray.Dispose();
            receiver.Dispose();
            base.OnExit(e);
        }
    }
}
