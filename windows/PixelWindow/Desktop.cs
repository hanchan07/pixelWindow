using System;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.InteropServices;
using Forms = System.Windows.Forms;

namespace PixelWindow;

internal static class Desktop
{
    public static PixelRect Bounds(Forms.Screen screen) =>
        new(screen.Bounds.X, screen.Bounds.Y, screen.Bounds.Width, screen.Bounds.Height);

    public static PixelRect WorkArea(Forms.Screen screen) =>
        new(screen.WorkingArea.X, screen.WorkingArea.Y, screen.WorkingArea.Width, screen.WorkingArea.Height);

    public static Forms.Screen Primary => Forms.Screen.PrimaryScreen ?? Forms.Screen.AllScreens[0];
    public static Forms.Screen ScreenFor(PixelRect frame) =>
        Forms.Screen.FromRectangle(new System.Drawing.Rectangle(frame.X, frame.Y, frame.Width, frame.Height));

    public static PixelRect Reachable(RulerPlacement placement)
    {
        PixelRect frame = placement.Frame;
        Forms.Screen screen = ScreenFor(frame);
        int dpi = DpiAt(frame);
        if (placement.Dpi is >= 96 and <= 768 && dpi != placement.Dpi)
        {
            frame = frame with
            {
                Width = RulerGeometry.Pixels(frame.Width, (double)dpi / placement.Dpi),
                Height = RulerGeometry.Pixels(frame.Height, (double)dpi / placement.Dpi),
            };
        }
        return RulerGeometry.Reachable(frame, Forms.Screen.AllScreens.Select(WorkArea).ToArray(), WorkArea(screen));
    }

    public static int DpiAt(PixelRect frame)
    {
        var rectangle = new Rect(frame);
        nint monitor = MonitorFromRect(ref rectangle, 2);
        return GetDpiForMonitor(monitor, 0, out uint dpi, out _) == 0 && dpi > 0 ? (int)dpi : 96;
    }

    public static int WindowDpi(nint handle) => (int)Math.Max(96u, GetDpiForWindow(handle));
    public static PixelRect Frame(nint handle) => GetWindowRect(handle, out Rect rect) ? rect.ToPixels() : default;
    public static (int X, int Y) Cursor() => GetCursorPos(out Point point) ? (point.X, point.Y) : default;

    public static void SetFrame(nint handle, PixelRect frame)
    {
        if (handle != 0 && !frame.IsEmpty)
            SetWindowPos(handle, 0, frame.X, frame.Y, frame.Width, frame.Height, 0x0014);
    }

    public static void MakePassive(nint handle)
    {
        const int extendedStyle = -20;
        const int transparentToolNoActivate = 0x00000020 | 0x00000080 | 0x08000000;
        SetWindowLong(handle, extendedStyle, GetWindowLong(handle, extendedStyle) | transparentToolNoActivate);
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct Rect
    {
        public int Left, Top, Right, Bottom;
        public Rect(PixelRect frame) => (Left, Top, Right, Bottom) = (frame.X, frame.Y, frame.Right, frame.Bottom);
        public readonly PixelRect ToPixels() => PixelRect.FromEdges(Left, Top, Right, Bottom);
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct Point { public int X, Y; }

    [DllImport("user32.dll")] private static extern bool GetWindowRect(nint window, out Rect rectangle);
    [DllImport("user32.dll")] private static extern bool GetCursorPos(out Point point);
    [DllImport("user32.dll")] private static extern uint GetDpiForWindow(nint window);
    [DllImport("user32.dll")] private static extern nint MonitorFromRect(ref Rect rectangle, uint flags);
    [DllImport("shcore.dll")] private static extern int GetDpiForMonitor(nint monitor, int dpiType, out uint x, out uint y);
    [DllImport("user32.dll")] private static extern bool SetWindowPos(nint window, nint after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongW")] private static extern int GetWindowLong(nint window, int index);
    [DllImport("user32.dll", EntryPoint = "SetWindowLongW")] private static extern int SetWindowLong(nint window, int index, int value);
}

internal static class ScreenSampler
{
    private const int MaximumSampleSize = 256;
    private const uint SourceCopy = 0x00CC0020;

    public static CapturedArea[] Read(IReadOnlyList<PixelRect> regions)
    {
        var frames = new List<CapturedArea>(regions.Count);
        nint screen = GetDC(0);
        if (screen == 0) return [];
        try
        {
            nint memory = CreateCompatibleDC(screen);
            if (memory == 0) return [];
            try
            {
                SetStretchBltMode(memory, 4); // HALFTONE
                SetBrushOrgEx(memory, 0, 0, 0);
                foreach (PixelRect area in regions)
                {
                    if (!area.IsEmpty && ReadArea(screen, memory, area) is { } sample) frames.Add(sample);
                }
            }
            finally { DeleteDC(memory); }
        }
        finally { ReleaseDC(0, screen); }
        return frames.ToArray();
    }

    private static CapturedArea? ReadArea(nint screen, nint memory, PixelRect area)
    {
        double scale = Math.Min(1, MaximumSampleSize / (double)Math.Max(area.Width, area.Height));
        int width = Math.Max(1, RulerGeometry.Pixels(area.Width, scale));
        int height = Math.Max(1, RulerGeometry.Pixels(area.Height, scale));
        var header = new BitmapInfo
        {
            Size = (uint)Marshal.SizeOf<BitmapInfo>(), Width = width, Height = -height, Planes = 1, BitCount = 32,
        };
        nint bitmap = CreateDIBSection(memory, ref header, 0, out nint bits, 0, 0);
        if (bitmap == 0) return null;
        try
        {
            if (bits == 0) return null;
            nint previous = SelectObject(memory, bitmap);
            if (previous == 0 || previous == -1) return null;
            try
            {
                // CAPTUREBLT would include the layered ruler windows in the sample.
                if (!StretchBlt(memory, 0, 0, width, height, screen, area.X, area.Y, area.Width, area.Height, SourceCopy))
                    return null;
                if (!GdiFlush()) return null;
                byte[] buffer = new byte[width * height * 4];
                Marshal.Copy(bits, buffer, 0, buffer.Length);
                return new CapturedArea(area, width, height, buffer);
            }
            finally { SelectObject(memory, previous); }
        }
        finally { DeleteObject(bitmap); }
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct BitmapInfo
    {
        public uint Size;
        public int Width, Height;
        public ushort Planes, BitCount;
        public uint Compression, SizeImage;
        public int XPelsPerMeter, YPelsPerMeter;
        public uint ClrUsed, ClrImportant;
    }

    [DllImport("user32.dll")] private static extern nint GetDC(nint window);
    [DllImport("user32.dll")] private static extern int ReleaseDC(nint window, nint dc);
    [DllImport("gdi32.dll")] private static extern nint CreateCompatibleDC(nint dc);
    [DllImport("gdi32.dll")] private static extern bool DeleteDC(nint dc);
    [DllImport("gdi32.dll")] private static extern bool DeleteObject(nint value);
    [DllImport("gdi32.dll")] private static extern nint SelectObject(nint dc, nint value);
    [DllImport("gdi32.dll")] private static extern int SetStretchBltMode(nint dc, int mode);
    [DllImport("gdi32.dll")] private static extern bool SetBrushOrgEx(nint dc, int x, int y, nint previous);
    [DllImport("gdi32.dll")] private static extern bool GdiFlush();
    [DllImport("gdi32.dll")] private static extern nint CreateDIBSection(nint dc, ref BitmapInfo info, uint usage, out nint bits, nint section, uint offset);
    [DllImport("gdi32.dll")] private static extern bool StretchBlt(nint dest, int dx, int dy, int dw, int dh,
        nint source, int sx, int sy, int sw, int sh, uint operation);
}
