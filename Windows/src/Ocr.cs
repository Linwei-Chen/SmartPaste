// SPDX-License-Identifier: MIT
using System;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Shapes;
using Windows.Foundation;
using Windows.Globalization;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;
using Windows.Storage.Streams;
using Drawing = System.Drawing;
using Point = System.Windows.Point;

namespace SmartPaste
{
    internal static class Ocr
    {
        public static string Failure { get { return L.T("No text found. Check the OCR language in Settings.", "未识别到文本，请检查设置中的 OCR 语言。"); } }

        // Adapt system WinMetadata operations without an SDK or a Windows App SDK package.
        static Task<T> Run<T>(IAsyncOperation<T> operation)
        {
            var result = new TaskCompletionSource<T>(TaskCreationOptions.RunContinuationsAsynchronously);
            operation.Completed = (op, status) => {
                try { result.SetResult(op.GetResults()); }
                catch (Exception ex) { result.SetException(ex); }
            };
            return result.Task;
        }

        public static async Task<string> Read(byte[] image, Preferences prefs)
        {
            OcrEngine engine = prefs.OcrLanguage == "" ? OcrEngine.TryCreateFromUserProfileLanguages() :
                OcrEngine.TryCreateFromLanguage(new Language(prefs.OcrLanguage));
            if (engine == null) throw new InvalidOperationException();
            using (var stream = new InMemoryRandomAccessStream())
            {
                using (var writer = new DataWriter(stream))
                {
                    writer.WriteBytes(image);
                    await Run<uint>(writer.StoreAsync());
                    writer.DetachStream();
                }
                stream.Seek(0);
                var decoder = await Run(BitmapDecoder.CreateAsync(stream));
                var transform = new BitmapTransform();
                double scale = (double)OcrEngine.MaxImageDimension / Math.Max(decoder.PixelWidth, decoder.PixelHeight);
                if (scale < 1)
                {
                    transform.ScaledWidth = Math.Max(1, (uint)(decoder.PixelWidth * scale));
                    transform.ScaledHeight = Math.Max(1, (uint)(decoder.PixelHeight * scale));
                }
                using (var bitmap = await Run(decoder.GetSoftwareBitmapAsync(BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied,
                    transform, ExifOrientationMode.RespectExifOrientation, ColorManagementMode.DoNotColorManage)))
                {
                    var result = await Run(engine.RecognizeAsync(bitmap));
                    string text = string.Join("\r\n", result.Lines.Select(l => l.Text)).Trim();
                    if (text.Length == 0) throw new InvalidDataException();
                    return prefs.FixOcr ? Transforms.Apply("fixText", text) : text;
                }
            }
        }

        public static byte[] Select(bool privateWindows)
        {
            var canvas = new Canvas { Background = new SolidColorBrush(Color.FromArgb(72, 0, 0, 0)) };
            var box = new Rectangle { Stroke = Brushes.White, StrokeThickness = 2, Fill = new SolidColorBrush(Color.FromArgb(36, 80, 165, 255)) };
            canvas.Children.Add(box);
            var overlay = new Window {
                WindowStyle = WindowStyle.None, AllowsTransparency = true, Background = Brushes.Transparent,
                ShowInTaskbar = false, Topmost = true, Cursor = Cursors.Cross, Content = canvas,
                Left = SystemParameters.VirtualScreenLeft, Top = SystemParameters.VirtualScreenTop,
                Width = SystemParameters.VirtualScreenWidth, Height = SystemParameters.VirtualScreenHeight
            };
            overlay.SourceInitialized += (s, e) => Native.Protect(overlay, privateWindows);
            Point start = new Point(), a = start, b = start;
            overlay.PreviewKeyDown += (s, e) => { if (e.Key == Key.Escape) overlay.Close(); };
            overlay.MouseRightButtonDown += (s, e) => overlay.Close();
            overlay.MouseLeftButtonDown += (s, e) => { start = e.GetPosition(canvas); canvas.CaptureMouse(); };
            overlay.MouseMove += (s, e) => {
                if (!canvas.IsMouseCaptured) return;
                var r = new System.Windows.Rect(start, e.GetPosition(canvas));
                Canvas.SetLeft(box, r.X); Canvas.SetTop(box, r.Y);
                box.Width = r.Width; box.Height = r.Height;
            };
            overlay.MouseLeftButtonUp += (s, e) => {
                if (!canvas.IsMouseCaptured) return;
                canvas.ReleaseMouseCapture();
                var r = new System.Windows.Rect(start, e.GetPosition(canvas));
                a = canvas.PointToScreen(r.TopLeft);
                b = canvas.PointToScreen(r.BottomRight);
                overlay.DialogResult = r.Width >= 5 && r.Height >= 5;
            };
            if (overlay.ShowDialog() != true) return null;
            System.Threading.Thread.Sleep(80); // Let DWM remove the selection overlay.
            using (var bitmap = new Drawing.Bitmap((int)(b.X - a.X), (int)(b.Y - a.Y)))
            using (var g = Drawing.Graphics.FromImage(bitmap))
            using (var stream = new MemoryStream())
            {
                g.CopyFromScreen((int)a.X, (int)a.Y, 0, 0, bitmap.Size);
                bitmap.Save(stream, Drawing.Imaging.ImageFormat.Png);
                return stream.ToArray();
            }
        }
    }
}
