// SPDX-License-Identifier: MIT
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace SmartPaste
{
    // Restrict reads to explicit native formats. Never deserialize an arbitrary clipboard object.
    internal static class Board
    {
        [DllImport("user32.dll")] static extern bool OpenClipboard(IntPtr owner);
        [DllImport("user32.dll")] static extern bool CloseClipboard();
        [DllImport("user32.dll")] static extern bool EmptyClipboard();
        [DllImport("user32.dll")] static extern bool IsClipboardFormatAvailable(uint format);
        [DllImport("user32.dll")] static extern IntPtr GetClipboardData(uint format);
        [DllImport("user32.dll", SetLastError = true)] static extern IntPtr SetClipboardData(uint format, IntPtr data);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern uint RegisterClipboardFormat(string name);
        [DllImport("kernel32.dll")] static extern UIntPtr GlobalSize(IntPtr memory);
        [DllImport("kernel32.dll")] static extern IntPtr GlobalAlloc(uint flags, UIntPtr size);
        [DllImport("kernel32.dll")] static extern IntPtr GlobalLock(IntPtr memory);
        [DllImport("kernel32.dll")] static extern bool GlobalUnlock(IntPtr memory);
        [DllImport("kernel32.dll")] static extern IntPtr GlobalFree(IntPtr memory);
        [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern uint DragQueryFile(IntPtr files, uint index, StringBuilder name, uint size);

        const uint Bitmap = 2, Dib = 8, Unicode = 13, Drop = 15;
        static readonly uint Html = RegisterClipboardFormat("HTML Format"), Rtf = RegisterClipboardFormat("Rich Text Format"),
            Png = RegisterClipboardFormat("PNG"), Exclude = RegisterClipboardFormat("ExcludeClipboardContentFromMonitorProcessing"),
            Include = RegisterClipboardFormat("CanIncludeInClipboardHistory"), Cloud = RegisterClipboardFormat("CanUploadToCloudClipboard");

        static byte[] Read(uint format, int limit = 16777216)
        {
            if (!IsClipboardFormatAvailable(format)) return null;
            IntPtr memory = GetClipboardData(format);
            ulong n = GlobalSize(memory).ToUInt64();
            if (n == 0 || n > (ulong)limit) return null;
            IntPtr ptr = GlobalLock(memory);
            if (ptr == IntPtr.Zero) return null;
            try
            {
                var data = new byte[n];
                Marshal.Copy(ptr, data, 0, data.Length);
                return data;
            }
            finally { GlobalUnlock(memory); }
        }

        static bool Private()
        {
            if (IsClipboardFormatAvailable(Exclude)) return true;
            if (!IsClipboardFormatAvailable(Include)) return false;
            byte[] flag = Read(Include, 64);
            return flag == null || flag.Length < 4 || BitConverter.ToInt32(flag, 0) == 0;
        }

        // A plain paste must not save a paused copy's rich formats or image to disk.
        public static string PlainText(IntPtr window, Preferences settings)
        {
            var owner = Native.GetClipboardOwner();
            var source = Native.ProcessName(owner);
            if (owner != window && (Classifier.IgnoreApp(source, settings) || Classifier.Listed(source, settings.MaskedApps))) return null;
            if (!OpenClipboard(window)) return null;
            byte[] bytes;
            try
            {
                if (owner != Native.GetClipboardOwner() || Private()) return null;
                bytes = Read(Unicode, 8000002);
            }
            finally { CloseClipboard(); }
            return DecodeText(bytes);
        }

        static string DecodeText(byte[] data)
        {
            if (data == null) return "";
            string value = Encoding.Unicode.GetString(data);
            int end = value.IndexOf('\0');
            return end < 0 ? value : value.Substring(0, end);
        }

        static string[] Paths()
        {
            IntPtr h = GetClipboardData(Drop);
            uint count = DragQueryFile(h, uint.MaxValue, null, 0);
            if (count == 0 || count > 4096) return null;
            var names = new string[count];
            for (uint i = 0; i < count; i++)
            {
                uint n = DragQueryFile(h, i, null, 0);
                if (n == 0 || n > 32768) return null;
                var name = new StringBuilder((int)n + 1);
                if (DragQueryFile(h, i, name, n + 1) != n) return null;
                names[i] = name.ToString();
            }
            return names;
        }

        // Each snapshot owns its bytes. No clipboard handles may escape CloseClipboard.
        internal sealed class Snapshot
        {
            internal string Source;
            internal uint Sequence;
            internal int Generation;
            internal bool Collect, Masked;
            internal DateTime Time = DateTime.UtcNow;
            internal string[] Files;
            internal BitmapSource Pixels;
            internal byte[] Text, Html, Rtf, Png;

            internal long Size
            {
                get
                {
                    return (Pixels == null ? 0L : (long)Pixels.PixelWidth * Pixels.PixelHeight * 4) +
                        (Files == null ? 0 : Files.Sum(p => 2L * p.Length)) + (Text == null ? 0 : Text.Length) +
                        (Png == null ? 0 : Png.Length) + (Html == null ? 0 : Html.Length) + (Rtf == null ? 0 : Rtf.Length);
                }
            }

            // Invoked by a serial worker, after releasing the clipboard.
            internal Clip Prepare(Store store, string ignorePattern, bool skipCards)
            {
                var c = new Clip { Source = Source, Time = Time, Masked = Masked };
                if (Files != null)
                {
                    c.Files = Files;
                    c.Text = string.Join("\r\n", Files);
                    c.Kind = Files.Length == 1 ? Classifier.FileKind(Files[0]) : "File";
                }
                else if (Png != null || Pixels != null)
                {
                    if (Png == null) Png = Encode(Pixels, false);
                    if (Png.Length > 33554432) return null;
                    using (var stream = new MemoryStream(Png))
                    {
                        var frame = new PngBitmapDecoder(stream, BitmapCreateOptions.DelayCreation, BitmapCacheOption.None).Frames[0];
                        if ((long)frame.PixelWidth * frame.PixelHeight > 40000000) return null;
                    }
                    c.Kind = "Image";
                }
                else
                {
                    c.Text = DecodeText(Text);
                    if (Html != null)
                    {
                        string raw = Encoding.UTF8.GetString(Html).TrimEnd('\0');
                        c.Url = Regex.Match(raw.Substring(0, Math.Min(4096, raw.Length)), @"(?im)^SourceURL:([^\r\n]+)").Groups[1].Value;
                        if (c.Text.Length == 0) c.Text = Transforms.Html(raw, false);
                    }
                    if (c.Text.Length == 0) return null;
                    c.Kind = Classifier.Classify(c.Text);
                    if (!c.IsMasked && Source.StartsWith("Figma", StringComparison.OrdinalIgnoreCase)) c.Kind = "Figma";
                    if (c.Kind == "Text" && (Html != null || Rtf != null)) c.Kind = "Rich text";
                }
                if (c.Excluded(ignorePattern, skipCards)) return null;
                c.Png = store.Put(Png);
                if (c.IsMasked) { c.Mask(); c.Bytes = Png == null ? 0 : Png.Length; return c; }
                c.Html = store.Put(Html);
                c.Rtf = store.Put(Rtf);
                c.Bytes = (Png == null ? 0 : Png.Length) + (Rtf == null ? 0 : Rtf.Length) + (Html == null ? 0 : Html.Length);
                return c;
            }
        }

        // False requests a retry. True with no snapshot is an intentionally ignored update.
        internal static bool TryCapture(IntPtr window, Preferences settings, uint expected, out Snapshot result)
        {
            result = null;
            string source = Native.ProcessName(Native.GetClipboardOwner());
            string front = Native.ProcessName(Native.GetForegroundWindow());
            if (source == "") source = front;
            if (Classifier.IgnoreApp(source, settings) || Classifier.PasswordManager(front) ||
                (!settings.OnlyListed && Classifier.IgnoreApp(front, settings))) return true;
            bool masked = Classifier.Listed(source, settings.MaskedApps) || Classifier.Listed(front, settings.MaskedApps);
            if (!OpenClipboard(window)) return false;
            try
            {
                if (Native.GetClipboardSequenceNumber() != expected) return false;
                if (Private()) return true;
                var data = new Snapshot { Source = source, Masked = masked };
                if (IsClipboardFormatAvailable(Drop))
                {
                    if (!settings.SaveFiles || (data.Files = Paths()) == null) return true;
                }
                else if (IsClipboardFormatAvailable(Unicode) || (IsClipboardFormatAvailable(Html) &&
                    !IsClipboardFormatAvailable(Png) && !IsClipboardFormatAvailable(Bitmap)))
                {
                    if (!settings.SaveText) return true;
                    data.Text = Read(Unicode, 8000002);
                    data.Html = Read(Html);
                    data.Rtf = Read(Rtf);
                }
                else if (settings.SaveImages)
                {
                    data.Png = Read(Png, 33554432);
                    if (data.Png == null)
                    {
                        if (!IsClipboardFormatAvailable(Bitmap)) return true;
                        var handle = GetClipboardData(Bitmap);
                        if (handle == IntPtr.Zero) return true;
                        var sourceBitmap = Imaging.CreateBitmapSourceFromHBitmap(handle, IntPtr.Zero, Int32Rect.Empty, BitmapSizeOptions.FromEmptyOptions());
                        if ((long)sourceBitmap.PixelWidth * sourceBitmap.PixelHeight > 40000000) return true;
                        data.Pixels = new WriteableBitmap(sourceBitmap);
                        data.Pixels.Freeze();
                    }
                }
                else return true;
                data.Sequence = Native.GetClipboardSequenceNumber();
                result = data;
                return true;
            }
            finally { CloseClipboard(); }
        }

        public static BitmapSource Decode(byte[] bytes, int width = 0)
        {
            using (var stream = new MemoryStream(bytes))
            {
                var image = new BitmapImage();
                image.BeginInit();
                image.StreamSource = stream;
                image.CacheOption = BitmapCacheOption.OnLoad;
                image.DecodePixelWidth = width;
                image.EndInit();
                image.Freeze();
                return image;
            }
        }

        public static byte[] Encode(BitmapSource image, bool dib)
        {
            if ((long)image.PixelWidth * image.PixelHeight > 40000000) throw new InvalidDataException();
            BitmapEncoder encoder = dib ? (BitmapEncoder)new BmpBitmapEncoder() : new PngBitmapEncoder();
            if (dib) image = new FormatConvertedBitmap(image, PixelFormats.Bgr24, null, 0);
            encoder.Frames.Add(BitmapFrame.Create(image));
            using (var stream = new MemoryStream())
            {
                encoder.Save(stream);
                if (!dib) return stream.ToArray();
                var result = new byte[stream.Length - 14]; // CF_DIB omits the BITMAPFILEHEADER.
                Buffer.BlockCopy(stream.GetBuffer(), 14, result, 0, result.Length);
                return result;
            }
        }

        public static Dictionary<uint, byte[]> Formats(Clip c, Store store, bool plain)
        {
            var formats = new Dictionary<uint, byte[]>();
            if (c.IsMasked)
            {
                formats[Exclude] = new byte[4];
                formats[Include] = new byte[4];
            }
            if (!plain && c.Files != null)
            {
                byte[] names = Encoding.Unicode.GetBytes(string.Join("\0", c.Files) + "\0\0");
                byte[] drop = new byte[names.Length + 20];
                drop[0] = 20; drop[16] = 1; // DROPFILES.pFiles and fWide
                names.CopyTo(drop, 20);
                formats[Drop] = drop;
            }
            else if (!plain && c.Png != null)
            {
                formats[Png] = store.Get(c.Png);
                formats[Dib] = Encode(Decode(formats[Png]), true);
            }
            else
            {
                string s = plain ? c.Original ?? c.Text : c.Text;
                if (s.Length == 0) throw new InvalidOperationException(L.T("No text to paste.", "没有可粘贴的文本。"));
                formats[Unicode] = Encoding.Unicode.GetBytes(s + "\0");
                if (!c.IsMasked && !plain && c.Rtf != null) formats[Rtf] = store.Get(c.Rtf);
                if (!c.IsMasked && !plain && c.Html != null) formats[Html] = store.Get(c.Html);
            }
            formats[Cloud] = new byte[4];
            return formats;
        }

        public static bool TryWrite(IntPtr window, Dictionary<uint, byte[]> formats, uint expected, out uint sequence)
        {
            sequence = 0;
            if (Native.GetClipboardSequenceNumber() != expected) return false;
            // Prepare every handle before taking the lock or clearing any existing data.
            var pending = new Dictionary<uint, IntPtr>();
            try
            {
                foreach (var pair in formats)
                {
                    var memory = GlobalAlloc(2, (UIntPtr)pair.Value.Length);
                    if (memory == IntPtr.Zero) throw new OutOfMemoryException();
                    pending.Add(pair.Key, memory);
                    var ptr = GlobalLock(memory);
                    if (ptr == IntPtr.Zero) throw new OutOfMemoryException();
                    try { Marshal.Copy(pair.Value, 0, ptr, pair.Value.Length); }
                    finally { GlobalUnlock(memory); }
                }
                if (!OpenClipboard(window)) return false;
                try
                {
                    if (Native.GetClipboardSequenceNumber() != expected || !EmptyClipboard()) return false;
                    foreach (var format in formats.Keys)
                    {
                        if (SetClipboardData(format, pending[format]) == IntPtr.Zero) throw new Win32Exception();
                        pending.Remove(format); // Ownership passed to Windows.
                    }
                }
                finally { CloseClipboard(); }
            }
            finally { foreach (var memory in pending.Values) GlobalFree(memory); }
            // Closing publishes synthesized formats and may advance the sequence again.
            sequence = Native.GetClipboardSequenceNumber();
            if (Native.GetClipboardOwner() == window) return true;
            sequence = 0;
            return false;
        }
    }
}
