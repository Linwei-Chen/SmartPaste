// SPDX-License-Identifier: MIT
using Microsoft.Win32;
using System;
using System.Linq;
using System.Reflection;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace SmartPaste
{
    internal class Ui : Window
    {
        protected readonly App app;
        protected Library Data { get { return app.Data; } }
        protected Preferences Pref { get { return app.Pref; } }
        protected static Brush Surface, Paper, Ink, Muted, Line, Accent, Pale, Primary;
        protected static double Size;
        protected static string T(string en, string zh) { return L.T(en, zh); }
        protected static Brush Brush(string hex) { return (Brush)new BrushConverter().ConvertFromString(hex); }
        protected static readonly BitmapSource Logo = Board.Decode(ReadIcon());
        static byte[] ReadIcon()
        {
            using (var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("icon.png"))
            using (var reader = new System.IO.BinaryReader(stream)) return reader.ReadBytes((int)stream.Length);
        }

        public static void Theme(Preferences p)
        {
            bool dark = p.Theme == 2 || (p.Theme == 0 && 0.Equals(Registry.GetValue(
                @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", 1)));
            Surface = Brush(dark ? "#191F29" : "#F5F7FA");
            Paper = Brush(dark ? "#242C38" : "#FFFFFF");
            Ink = Brush(dark ? "#EDF2FA" : "#1B283B");
            Muted = Brush(dark ? "#B0BDD1" : "#586982");
            Line = Brush(dark ? "#384454" : "#DFE5EE");
            Accent = Brush(dark ? "#92BEFF" : "#1859BC");
            Primary = Brush("#1F63D2");
            Pale = Brush(dark ? "#253E61" : "#E7F0FF");
            Size = 14 * p.Scale / 100.0;
        }

        internal Ui(App app, string title, int width, int height, Window owner = null)
        {
            this.app = app;
            Title = title;
            Icon = Logo;
            Width = width; Height = height;
            MinWidth = Math.Min(470, width); MinHeight = Math.Min(350, height);
            Background = Surface; Foreground = Ink;
            FontFamily = new FontFamily("Segoe UI, Microsoft YaHei UI");
            FontSize = Size;
            UseLayoutRounding = true;
            TextOptions.SetTextFormattingMode(this, TextFormattingMode.Display);
            WindowStartupLocation = owner == null ? WindowStartupLocation.CenterScreen : WindowStartupLocation.CenterOwner;
            if (owner != null) Owner = owner;
            ShowInTaskbar = false;
            SourceInitialized += (s, e) => Native.Protect(this, Pref.PrivateWindows);
            KeyDown += (s, e) => { if (e.Key == Key.Escape) { e.Handled = true; Close(); } };
        }

        protected static TElement Add<TElement>(Panel panel, TElement item, Dock dock = Dock.Top) where TElement : UIElement
        {
            DockPanel.SetDock(item, dock);
            panel.Children.Add(item);
            return item;
        }

        protected static StackPanel Row(params UIElement[] children)
        {
            var row = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            foreach (var c in children) row.Children.Add(c);
            return row;
        }

        protected static TextBlock Label(string text, bool strong = false, bool muted = false)
        {
            return new TextBlock { Text = text, Foreground = muted ? Muted : Ink, VerticalAlignment = VerticalAlignment.Center,
                FontWeight = strong ? FontWeights.SemiBold : FontWeights.Normal, TextTrimming = TextTrimming.CharacterEllipsis };
        }

        protected static TextBlock Glyph(string glyph, double size = 16)
        {
            return new TextBlock { Text = glyph, FontFamily = new FontFamily("Segoe MDL2 Assets"), FontSize = size,
                VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Center };
        }

        static readonly ControlTemplate ButtonTemplate = (ControlTemplate)XamlReader.Parse(
            @"<ControlTemplate xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' TargetType='Button'>
              <Border Name='bg' Background='{TemplateBinding Background}' CornerRadius='6' Padding='{TemplateBinding Padding}'>
                <ContentPresenter HorizontalAlignment='Center' VerticalAlignment='Center'/></Border>
              <ControlTemplate.Triggers>
                <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='bg' Property='Opacity' Value='0.74'/></Trigger>
                <Trigger Property='IsPressed' Value='True'><Setter TargetName='bg' Property='Opacity' Value='0.55'/></Trigger>
                <Trigger Property='IsEnabled' Value='False'><Setter TargetName='bg' Property='Opacity' Value='0.42'/></Trigger>
              </ControlTemplate.Triggers></ControlTemplate>");

        protected static Button Button(string text, Action action, bool primary = false, string glyph = null)
        {
            var b = new Button { Foreground = primary ? Brushes.White : Ink, Background = primary ? Primary : Paper,
                Padding = new Thickness(glyph == null ? 11 : 8, 7, glyph == null ? 11 : 8, 7),
                Margin = new Thickness(2), Template = ButtonTemplate, Cursor = Cursors.Hand, FontSize = Math.Min(15, Size) };
            b.Content = glyph == null ? (object)text : Glyph(glyph);
            if (glyph != null) b.ToolTip = text;
            AutomationProperties.SetName(b, text);
            b.Click += (s, e) => action();
            return b;
        }

        protected static TextBox Field(string text, string name, bool lines = false)
        {
            var t = new TextBox { Text = text, Background = Paper, Foreground = Ink, CaretBrush = Ink, BorderBrush = Line,
                Padding = new Thickness(8, 6, 8, 6), AcceptsReturn = lines, AcceptsTab = lines, TextWrapping = lines ? TextWrapping.Wrap : TextWrapping.NoWrap,
                VerticalContentAlignment = lines ? VerticalAlignment.Top : VerticalAlignment.Center,
                VerticalScrollBarVisibility = lines ? ScrollBarVisibility.Auto : ScrollBarVisibility.Hidden };
            AutomationProperties.SetName(t, name);
            return t;
        }

        protected static ComboBox Choices(string[] items, int selected, string name, int width = 0)
        {
            var box = new ComboBox { ItemsSource = items, SelectedIndex = selected, Padding = new Thickness(7, 5, 7, 5),
                VerticalAlignment = VerticalAlignment.Center, FontSize = 13, Margin = new Thickness(3), MaxDropDownHeight = 340 };
            if (width > 0) box.Width = width;
            AutomationProperties.SetName(box, name);
            return box;
        }

        protected static CheckBox Check(string label, bool value)
        {
            return new CheckBox { Content = label, IsChecked = value, VerticalContentAlignment = VerticalAlignment.Center,
                Foreground = Ink, FontSize = 14, Margin = new Thickness(4, 7, 4, 7) };
        }

        protected bool Confirm(string question)
        {
            return MessageBox.Show(this, question, "SmartPaste", MessageBoxButton.YesNo, MessageBoxImage.Question,
                MessageBoxResult.No) == MessageBoxResult.Yes;
        }

        protected string Ask(string title, string value)
        {
            var win = new Ui(app, title, 400, 160, this) { ResizeMode = ResizeMode.NoResize };
            var panel = new StackPanel { Margin = new Thickness(18) };
            var field = Add(panel, Field(value, title));
            var ok = Button(T("OK", "确定"), () => win.DialogResult = true, true);
            ok.IsDefault = true;
            var row = Add(panel, Row(Button(T("Cancel", "取消"), win.Close), ok));
            row.HorizontalAlignment = HorizontalAlignment.Right; row.Margin = new Thickness(0, 12, 0, 0);
            win.Content = panel;
            win.Loaded += (s, e) => { field.Focus(); field.SelectAll(); };
            return win.ShowDialog() == true ? field.Text.Trim() : "";
        }

        public static Window QuickBar(App app)
        {
            var win = new Ui(app, "SmartPaste", 255, 43) { Topmost = true, ShowActivated = false, WindowStyle = WindowStyle.None,
                SizeToContent = SizeToContent.WidthAndHeight,
                ResizeMode = ResizeMode.NoResize, WindowStartupLocation = WindowStartupLocation.Manual, Top = SystemParameters.WorkArea.Top + 8,
                Left = SystemParameters.WorkArea.Width / 2 - 128 };
            var panel = Row(Glyph("\uE700"), Button(T("History", "历史"), () => app.Open(0)),
                Button(T("Favorites", "收藏"), () => app.Open(1), false, "\uE734"), Button(T("Notes", "笔记"), () => app.Open(2), false, "\uE70B"),
                Button("OCR", () => app.Command(5)), Button(T("Settings", "设置"), app.ShowSettings, false, "\uE713"));
            panel.HorizontalAlignment = HorizontalAlignment.Center;
            win.Content = panel;
            win.MouseLeftButtonDown += (s, e) => win.DragMove();
            win.Show();
            return win;
        }
    }
}
