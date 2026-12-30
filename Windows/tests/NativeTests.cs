// SPDX-License-Identifier: MIT
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Interop;
using System.Windows.Threading;

namespace SmartPaste
{
    internal static partial class Tests
    {
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        static extern uint RegisterClipboardFormat(string name);
        [DllImport("user32.dll")] static extern bool OpenClipboard(IntPtr owner);
        [DllImport("user32.dll")] static extern bool CloseClipboard();
        [DllImport("user32.dll")] static extern bool GetWindowDisplayAffinity(IntPtr window, out uint affinity);

        static byte[] SampleImage()
        {
            using (var bitmap = new Bitmap(720, 130))
            using (var g = Graphics.FromImage(bitmap))
            using (var font = new Font("Segoe UI", 44))
            using (var stream = new MemoryStream())
            {
                g.Clear(Color.White);
                g.DrawString("Hello Windows", font, Brushes.Black, 12, 13);
                bitmap.Save(stream, System.Drawing.Imaging.ImageFormat.Png);
                return stream.ToArray();
            }
        }

        static void ImageOcr()
        {
            var task = Task.Run(async () => {
                var language = Windows.Media.Ocr.OcrEngine.AvailableRecognizerLanguages
                    .FirstOrDefault(l => l.LanguageTag.StartsWith("en-", StringComparison.OrdinalIgnoreCase));
                if (language == null) return null;
                return await Ocr.Read(SampleImage(), new Preferences { OcrLanguage = language.LanguageTag });
            });
            if (!task.Wait(TimeSpan.FromSeconds(40))) throw new TimeoutException("Windows OCR");
            if (task.Result == null)
            {
                if (Environment.GetEnvironmentVariable("GITHUB_ACTIONS") == "true")
                    throw new InvalidOperationException("The runner needs an English OCR pack.");
                Console.WriteLine("::warning::Windows OCR check skipped. No English OCR pack installed.");
                return;
            }
            Equal(true, task.Result.Contains("Windows"), "Windows OCR on generated PNG");
            Console.WriteLine("Windows OCR passed.");
        }

        // Opt-in only. This uses the real clipboard on a disposable Windows runner.
        static void NativeClipboard()
        {
            string temp = Path.Combine(Path.GetTempPath(), "SmartPaste-native-" + Guid.NewGuid().ToString("N"));
            var store = new Store(temp);
            var data = new Library();
            var app = new App { Store = store, Data = data, ShutdownMode = System.Windows.ShutdownMode.OnExplicitShutdown };
            try
            {
                using (var source = new HwndSource(new HwndSourceParameters("SmartPaste tests") { WindowStyle = 0 }))
                {
                    var h = source.Handle;
                    var clip = Clip.FromText("hello 你好 😀", "test");
                    string html = "Version:1.0\r\nSourceURL:https://example.org/\r\n<html><b>hello</b></html>\0";
                    const string rtf = @"{\rtf1 hello}";
                    clip.Html = store.Put(Encoding.UTF8.GetBytes(html));
                    clip.Rtf = store.Put(Encoding.ASCII.GetBytes(rtf));
                    uint previous = Publish(h, Board.Formats(clip, store, false));
                    var read = Read(h, store);
                    Equal(clip.Text, read.Text, "Unicode clipboard");
                    Equal("https://example.org/", read.Url, "HTML source");
                    Equal(true, Encoding.UTF8.GetString(store.Get(read.Html)).StartsWith(html), "HTML clipboard");
                    Equal(true, Encoding.ASCII.GetString(store.Get(read.Rtf)).StartsWith(rtf), "RTF clipboard");
                    Publish(h, Board.Formats(clip, store, true));
                    read = Read(h, store);
                    Equal(true, read.Html == null && read.Rtf == null, "Native plain text");
                    uint ignored;
                    Equal(false, Board.TryWrite(h, Board.Formats(clip, store, false), previous, out ignored), "Reject stale sequence");
                    foreach (var marker in new[] { "CanIncludeInClipboardHistory", "ExcludeClipboardContentFromMonitorProcessing" })
                    {
                        var formats = Board.Formats(clip, store, true);
                        formats[RegisterClipboardFormat(marker)] = new byte[4];
                        Publish(h, formats);
                        Equal(null, Read(h, store), marker);
                    }
                    Publish(h, Board.Formats(Clip.FromText("4111111111111111", "test"), store, false));
                    Equal(null, Read(h, store), "Protected paste excluded from recapture");
                    var paths = new[] { @"C:\test folder\sample.pdf", @"C:\sample\备份.docx" };
                    Publish(h, Board.Formats(new Clip { Files = paths }, store, false));
                    Equal(true, Read(h, store).Files.SequenceEqual(paths), "CF_HDROP paths");
                    var image = Board.Formats(new Clip { Png = store.Put(SampleImage()) }, store, false);
                    Publish(h, image);
                    Equal(720, Board.Decode(store.Get(Read(h, store).Png)).PixelWidth, "Native PNG");
                    image.Remove(RegisterClipboardFormat("PNG"));
                    Publish(h, image);
                    var snapshot = Snapshot(h);
                    Equal(true, snapshot.Pixels != null && snapshot.Pixels.IsFrozen, "Detached HBITMAP");
                    // Another writer must be able to replace the clipboard before PNG encoding.
                    Publish(h, Board.Formats(clip, store, true));
                    var prepared = Task.Run(() => snapshot.Prepare(store, "", false)).GetAwaiter().GetResult();
                    Equal(130, Board.Decode(store.Get(prepared.Png)).PixelHeight, "Deferred bitmap encoding");

                    app.Listen();
                    app.Collect = true;
                    for (int i = 0; i < 40; ++i)
                    {
                        Publish(h, Board.Formats(Clip.FromText("burst " + i, "test"), store, false));
                        Pump(); // Dispatch the notification without waiting for storage or a debounce timer.
                    }
                    Until(() => data.Stack.Items.Count >= 40, "Clipboard burst");
                    var expected = Enumerable.Range(0, 40).Select(i => "burst " + i);
                    Equal(true, expected.SequenceEqual(data.Stack.Items.Select(c => c.Text)), "All delivered notifications retained in order");
                    Equal(true, expected.Reverse().SequenceEqual(data.History.Select(c => c.Text)), "Newest entry first");
                    app.Collect = false;
                    Publish(h, Board.Formats(Clip.FromText("busy", "test"), store, false));
                    // Hold another thread's lock while the listener receives the update.
                    using (var locked = new ManualResetEventSlim())
                    {
                        var holder = Task.Run(() => {
                            if (!OpenClipboard(IntPtr.Zero)) throw new InvalidOperationException("Test clipboard lock");
                            try { locked.Set(); Thread.Sleep(450); }
                            finally { CloseClipboard(); }
                        });
                        if (!locked.Wait(2000)) throw new TimeoutException("Clipboard lock");
                        Until(() => holder.IsCompleted, "Release lock");
                        holder.GetAwaiter().GetResult();
                        Until(() => data.History[0].Text == "busy", "Retry after lock contention");
                    }

                    var rule = new Rule { Auto = true, Name = "Auto" };
                    rule.Steps.Add("unknownTransform"); // Simulate a stale or unavailable rule step.
                    data.Settings.Rules.Add(rule);
                    Publish(h, Board.Formats(Clip.FromText("bad%%%input", "test"), store, false));
                    Until(() => data.History[0].Text == "bad%%%input", "Failed rule retains original");
                    rule.Steps[0] = "upper";
                    Publish(h, Board.Formats(Clip.FromText("change", "test"), store, false));
                    Until(() => data.History[0].Text == "CHANGE", "Auto rule");
                    Equal("change", data.History[0].Original, "Keep original for plain paste");
                    Equal("CHANGE", Read(h, store).Text, "Auto rule applied to clipboard");
                    data.Settings.MaskedApps = Process.GetCurrentProcess().ProcessName;
                    Publish(h, Board.Formats(Clip.FromText("hidden", "test"), store, false));
                    Until(() => data.History[0].Text == "hidden", "Sensitive application");
                    Equal(true, data.History[0].IsMasked, "App mask prevents automatic rules");
                    Equal("hidden", Read(h, store).Text, "App mask leaves clipboard intact");
                    Equal(44, data.History.Count, "Own clipboard writes were not recaptured");

                    Publish(h, image);
                    app.ClearHistory();
                    Publish(h, Board.Formats(Clip.FromText("after clear", "test"), store, false));
                    Until(() => data.History.Count > 0, "Capture resumes after clearing history");
                    Equal("after clear", data.History.Single().Text, "No delayed resurrection after clear");
                    uint before = Native.GetClipboardSequenceNumber();
                    app.Paste(Clip.FromText("password: sample", "test"), false, false);
                    Pump();
                    Equal(before, Native.GetClipboardSequenceNumber(), "No protected paste without a target");
                    Console.WriteLine("Native Windows clipboard passed, including 40 consecutive copies, contention, privacy and rules.");
                    Dialogs(app);
                }
            }
            finally
            {
                app.Shutdown();
                Pump();
                Directory.Delete(temp, true);
            }
        }

        // Exercise real dialogs on the disposable runner. Cancel OCR before any screen pixels are read.
        static void Dialogs(App app)
        {
            Ui.Theme(app.Pref);
            System.Windows.Window dialog = null;
            uint affinity = 0;
            bool supported = false;
            Action close = () => {
                dialog = app.Windows.Cast<System.Windows.Window>().Single(w => w.IsVisible && !(w is History));
                supported = GetWindowDisplayAffinity(new WindowInteropHelper(dialog).Handle, out affinity);
                dialog.Close();
            };
            app.Dispatcher.BeginInvoke(DispatcherPriority.ContextIdle, close);
            app.ShowSettings();
            Equal(true, dialog is Options && dialog.Owner == null, "Standalone settings");
            Equal(0, app.Windows.OfType<History>().Count(), "Settings leaves no history window");
            foreach (bool hide in new[] { true, false })
            {
                app.Dispatcher.BeginInvoke(DispatcherPriority.ContextIdle, close);
                Equal(null, Ocr.Select(hide).GetAwaiter().GetResult(), "Cancel OCR selection");
                if (supported) Equal(hide, affinity != 0, "OCR overlay display affinity");
                Console.WriteLine("OCR overlay hide={0}, affinity={1}", hide, supported ? affinity.ToString() : "unavailable");
            }
            app.Open(1);
            app.Dispatcher.BeginInvoke(DispatcherPriority.ContextIdle, close);
            app.Command(4);
            Equal(true, dialog is Editor && dialog.Title.Contains("Markdown"), "New Markdown note from Favorites");
            Equal(2, app.Pref.LastTab, "New note switches to Notes");
            Equal(0, app.Data.Notes.Count, "No empty note after closing");
            Console.WriteLine("Windows dialogs passed.");
        }

        static void Until(Func<bool> done, string name)
        {
            var watch = Stopwatch.StartNew();
            while (!done() && watch.ElapsedMilliseconds < 5000) { Pump(); Thread.Sleep(5); }
            Equal(true, done(), name);
        }

        static void Pump()
        {
            var frame = new DispatcherFrame();
            Dispatcher.CurrentDispatcher.BeginInvoke(DispatcherPriority.Background, new Action(() => frame.Continue = false));
            Dispatcher.PushFrame(frame);
        }

        static uint Publish(IntPtr h, System.Collections.Generic.Dictionary<uint, byte[]> formats)
        {
            uint seq;
            uint initial = Native.GetClipboardSequenceNumber();
            for (int i = 0; i < 30; i++)
            {
                if (Board.TryWrite(h, formats, initial, out seq)) return seq;
                Thread.Sleep(10);
            }
            throw new TimeoutException("Clipboard unavailable or changed");
        }

        static Board.Snapshot Snapshot(IntPtr h)
        {
            Board.Snapshot result;
            for (int i = 0; i < 30; i++)
            {
                if (Board.TryCapture(h, new Preferences(), Native.GetClipboardSequenceNumber(), out result)) return result;
                Thread.Sleep(10);
            }
            throw new TimeoutException("Clipboard read");
        }

        static Clip Read(IntPtr h, Store store)
        {
            var snapshot = Snapshot(h);
            return snapshot == null ? null : snapshot.Prepare(store, "", false);
        }
    }
}
