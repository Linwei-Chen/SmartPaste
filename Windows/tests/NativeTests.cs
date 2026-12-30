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
                    var watch = Stopwatch.StartNew();
                    while (data.Stack.Items.Count < 40 && watch.ElapsedMilliseconds < 5000) { Pump(); Thread.Sleep(5); }
                    var expected = Enumerable.Range(0, 40).Select(i => "burst " + i);
                    Equal(true, expected.SequenceEqual(data.Stack.Items.Select(c => c.Text)), "All delivered notifications retained in order");
                    Equal(true, expected.Reverse().SequenceEqual(data.History.Select(c => c.Text)), "Newest entry first");
                    Console.WriteLine("Native Windows clipboard passed, including 40 consecutive copies.");
                }
            }
            finally
            {
                app.Shutdown();
                Pump();
                Directory.Delete(temp, true);
            }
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
