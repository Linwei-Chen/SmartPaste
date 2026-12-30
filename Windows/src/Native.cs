// SPDX-License-Identifier: MIT
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Input;
using System.Windows.Interop;
using Forms = System.Windows.Forms;

namespace SmartPaste
{
    internal static class Native
    {
        [DllImport("user32.dll")] internal static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] internal static extern IntPtr GetClipboardOwner();
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr handle, out int process);
        [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr handle);
        [DllImport("user32.dll")] static extern bool IsWindow(IntPtr handle);
        [DllImport("user32.dll")] static extern bool IsIconic(IntPtr handle);
        [DllImport("user32.dll")] static extern bool ShowWindowAsync(IntPtr handle, int cmd);
        [DllImport("user32.dll")] static extern bool SetWindowDisplayAffinity(IntPtr handle, uint mode);
        [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);
        [DllImport("user32.dll", SetLastError = true)] static extern uint SendInput(uint count, INPUT[] events, int size);
        [DllImport("user32.dll", SetLastError = true)] internal static extern bool AddClipboardFormatListener(IntPtr window);
        [DllImport("user32.dll")] internal static extern bool RemoveClipboardFormatListener(IntPtr window);
        [DllImport("user32.dll")] internal static extern uint GetClipboardSequenceNumber();
        [DllImport("user32.dll", SetLastError = true)] internal static extern bool RegisterHotKey(IntPtr window, int id, uint modifiers, uint key);
        [DllImport("user32.dll")] internal static extern bool UnregisterHotKey(IntPtr window, int id);
        [DllImport("user32.dll")] internal static extern bool PostMessage(IntPtr handle, int message, IntPtr wParam, IntPtr lParam);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] internal static extern IntPtr FindWindow(string className, string title);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] internal static extern uint RegisterWindowMessage(string name);
        [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr handle, out RECT bounds);
        [StructLayout(LayoutKind.Sequential)] struct RECT { public int X, Y, Right, Bottom; }

        // The union must have MOUSEINPUT's size and alignment on both x86 and x64.
        [StructLayout(LayoutKind.Sequential)]
        struct INPUT { public uint Type; public Payload Data; }
        [StructLayout(LayoutKind.Explicit)]
        struct Payload
        {
            [FieldOffset(0)] public ushort VirtualKey;
            [FieldOffset(2)] public ushort Scan;
            [FieldOffset(4)] public uint Flags;
            [FieldOffset(0)] public MouseInput Mouse;
        }
        [StructLayout(LayoutKind.Sequential)]
        struct MouseInput { public int X, Y; public uint Data, Flags, Time; public UIntPtr Extra; }

        public static string ProcessName(IntPtr handle)
        {
            int id;
            GetWindowThreadProcessId(handle, out id);
            if (id == 0) return "";
            try { using (var p = Process.GetProcessById(id)) return p.ProcessName; }
            catch (ArgumentException) { return ""; }
            catch (InvalidOperationException) { return ""; }
            catch (Win32Exception) { return ""; }
        }

        static readonly int ProcessId = Process.GetCurrentProcess().Id;
        public static bool External(IntPtr handle)
        {
            int id;
            return handle != IntPtr.Zero && IsWindow(handle) && GetWindowThreadProcessId(handle, out id) != 0 &&
                id != ProcessId;
        }

        public static void Protect(Window w, bool enabled)
        {
            IntPtr handle = new WindowInteropHelper(w).Handle;
            if (handle != IntPtr.Zero && !SetWindowDisplayAffinity(handle, enabled ? 0x11u : 0u) && enabled)
                SetWindowDisplayAffinity(handle, 1);
        }

        public static void Place(Window w, int mode, IntPtr target)
        {
            var mouse = Forms.Cursor.Position;
            var screen = Forms.Screen.FromPoint(mouse);
            RECT rect;
            if (mode == 2 && target != IntPtr.Zero && GetWindowRect(target, out rect))
            {
                mouse = new System.Drawing.Point((rect.X + rect.Right) / 2, (rect.Y + rect.Bottom) / 2);
                screen = Forms.Screen.FromPoint(mouse);
            }
            var area = screen.WorkingArea;
            double scale;
            using (var display = System.Drawing.Graphics.FromHwnd(IntPtr.Zero)) scale = 96.0 / display.DpiX;
            var p = new Point(mouse.X * scale, mouse.Y * scale);
            var start = new Point(area.Left * scale, area.Top * scale);
            var end = new Point(area.Right * scale, area.Bottom * scale);
            w.MaxWidth = Math.Max(w.MinWidth, end.X - start.X);
            w.MaxHeight = Math.Max(w.MinHeight, end.Y - start.Y);
            double width = Math.Min(w.Width, w.MaxWidth), height = Math.Min(w.Height, w.MaxHeight);
            double x = mode == 0 ? p.X + 10 : (mode == 2 ? p.X : (start.X + end.X) / 2) - width / 2;
            double y = mode == 0 ? p.Y + 10 : (mode == 2 ? p.Y : (start.Y + end.Y) / 2) - height / 2;
            w.Left = Math.Max(start.X, Math.Min(end.X - width, x));
            w.Top = Math.Max(start.Y, Math.Min(end.Y - height, y));
        }

        static readonly int[] Modifiers = { 16, 17, 18, 91, 92 };
        public static async Task<bool> FocusTarget(IntPtr target)
        {
            if (!External(target)) return false;
            if (IsIconic(target)) ShowWindowAsync(target, 9);
            if (GetForegroundWindow() != target) SetForegroundWindow(target);
            // Do not send a paste into an unrelated window, or while hotkey modifiers are held.
            for (int i = 0; i < 60; i++)
            {
                await Task.Delay(20);
                if (GetForegroundWindow() == target && !Modifiers.Any(k => GetAsyncKeyState(k) < 0)) return true;
            }
            return false;
        }

        static INPUT Key(int key, bool up, bool unicode)
        {
            return new INPUT { Type = 1, Data = new Payload {
                VirtualKey = (ushort)(unicode ? 0 : key), Scan = (ushort)(unicode ? key : 0),
                Flags = (uint)((up ? 2 : 0) | (unicode ? 4 : 0) | (key == 39 && !unicode ? 1 : 0)) } };
        }

        static bool Send(IntPtr target, List<INPUT> keys)
        {
            return target != IntPtr.Zero && GetForegroundWindow() == target &&
                SendInput((uint)keys.Count, keys.ToArray(), Marshal.SizeOf(typeof(INPUT))) == keys.Count;
        }

        public static bool Stroke(IntPtr target, int key, int modifier)
        {
            var keys = new List<INPUT>();
            if (modifier != 0) keys.Add(Key(modifier, false, false));
            keys.Add(Key(key, false, false));
            keys.Add(Key(key, true, false));
            if (modifier != 0) keys.Add(Key(modifier, true, false));
            return Send(target, keys);
        }

        public static bool After(IntPtr target, int action, string custom)
        {
            int[] codes = { 0, 9, 13, 13, 39, 27, 32 };
            if (action == 0) return true;
            if (action < codes.Length) return Stroke(target, codes[action], action == 3 ? 16 : 0);
            string text = action == 7 ? "," : action == 8 ? ";" : custom;
            var keys = new List<INPUT>();
            foreach (char ch in text.Take(256))
            {
                keys.Add(Key(ch, false, true));
                keys.Add(Key(ch, true, true));
            }
            return keys.Count == 0 || Send(target, keys);
        }
    }

    internal sealed class Hotkeys : IDisposable
    {
        readonly IntPtr window;
        readonly List<int> registered = new List<int>();
        public Hotkeys(IntPtr window) { this.window = window; }

        public static string[] Names()
        {
            return L.T("Open history|Paste plain text|Open Stack|Paste next|New note|Capture text|Open favorites|Add last copy to Stack|Pause or resume|Open notes|Toggle Quick Bar",
                "打开历史|粘贴纯文本|打开堆栈|粘贴下一项|新建笔记|屏幕取字|打开收藏|将最近复制加入堆栈|暂停或继续记录|打开笔记|切换悬浮快捷栏").Split('|');
        }
        public static bool Parse(string binding, out uint mods, out uint key)
        {
            mods = key = 0;
            string[] parts = binding.Split('+');
            foreach (string part in parts.Take(parts.Length - 1))
            {
                switch (part.Trim().ToLowerInvariant())
                {
                    case "alt": mods |= 1; break;
                    case "ctrl": mods |= 2; break;
                    case "shift": mods |= 4; break;
                    case "win": mods |= 8; break;
                    default: return false;
                }
            }
            string name = parts.Last().Trim();
            if (name.Length == 1 && char.IsDigit(name[0])) name = "D" + name;
            Key k;
            if (mods == 0 || !Enum.TryParse(name, true, out k) || !Enum.IsDefined(typeof(Key), k)) return false;
            key = (uint)KeyInterop.VirtualKeyFromKey(k);
            return key > 0 && !(mods == 2 && key == 86) && !(key >= 160 && key <= 165) && key != 91 && key != 92;
        }

        public List<string> Register(string[] bindings)
        {
            Dispose();
            var failed = new List<string>();
            for (int i = 0; i < bindings.Length; i++)
            {
                if (string.IsNullOrWhiteSpace(bindings[i])) continue;
                uint mods, key;
                if (!Parse(bindings[i], out mods, out key) || !Native.RegisterHotKey(window, 100 + i, mods | 0x4000, key))
                    failed.Add(bindings[i]);
                else registered.Add(100 + i);
            }
            return failed;
        }

        public void Dispose()
        {
            foreach (int id in registered) Native.UnregisterHotKey(window, id);
            registered.Clear();
        }
    }
}
