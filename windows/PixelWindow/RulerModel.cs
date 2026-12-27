using System;
using System.Collections.Generic;
using System.Globalization;

namespace PixelWindow;

internal enum RulerColor { Orange, Classic, Blue, Green, Red, Gray }
internal enum RulerIcon { FollowRulerColor, Orange, Purple, Blue, Green, Red, Gray }
internal enum TickStyle { Standard, Classic }
internal enum ContrastMode { TwoTone, Automatic, LocalAutomatic, Light, Dark }
internal enum Ink { TwoTone, White, Black }

[Flags]
internal enum Edge { None = 0, Left = 1, Top = 2, Right = 4, Bottom = 8 }

internal readonly record struct Rgb(byte Red, byte Green, byte Blue)
{
    public static Rgb FromHex(int value) => new((byte)(value >> 16), (byte)(value >> 8), (byte)value);
}

internal readonly record struct PixelRect(int X, int Y, int Width, int Height)
{
    public int Right => X + Width;
    public int Bottom => Y + Height;
    public bool IsEmpty => Width <= 0 || Height <= 0;
    public long Area => IsEmpty ? 0 : (long)Width * Height;

    public PixelRect Intersect(PixelRect other)
    {
        int left = Math.Max(X, other.X);
        int top = Math.Max(Y, other.Y);
        return FromEdges(left, top, Math.Max(left, Math.Min(Right, other.Right)),
            Math.Max(top, Math.Min(Bottom, other.Bottom)));
    }

    public PixelRect Offset(int x, int y) => this with { X = X + x, Y = Y + y };
    public PixelRect Inflate(int by) => FromEdges(X - by, Y - by, Right + by, Bottom + by);
    public static PixelRect FromEdges(int left, int top, int right, int bottom) =>
        new(left, top, right - left, bottom - top);
}

internal static class RulerGeometry
{
    public const int MinimumSize = 15;
    private const int Grip = 20;

    public static int Pixels(double dips, double scale) => (int)Math.Round(dips * scale, MidpointRounding.AwayFromZero);
    public static int Dips(int pixels, double scale) => (int)Math.Round(pixels / scale, MidpointRounding.AwayFromZero);

    public static bool IsRestorable(PixelRect frame) =>
        frame.Width is > 0 and <= 32768 && frame.Height is > 0 and <= 32768
        && frame.X is >= -1000000 and <= 1000000 && frame.Y is >= -1000000 and <= 1000000;

    public static Edge HitTest(double x, double y, double width, double height)
    {
        double horizontalGrip = Math.Min(Grip, width / 2);
        double verticalGrip = Math.Min(Grip, height / 2);
        Edge horizontal = x < horizontalGrip ? Edge.Left : x >= width - horizontalGrip ? Edge.Right : Edge.None;
        Edge vertical = y < verticalGrip ? Edge.Top : y >= height - verticalGrip ? Edge.Bottom : Edge.None;
        return horizontal | vertical;
    }

    public static PixelRect Drag(PixelRect frame, Edge edge, int dx, int dy, int minimum)
    {
        if (edge == Edge.None) return frame.Offset(dx, dy);
        int left = edge.HasFlag(Edge.Left) ? Math.Min(frame.X + dx, frame.Right - minimum) : frame.X;
        int top = edge.HasFlag(Edge.Top) ? Math.Min(frame.Y + dy, frame.Bottom - minimum) : frame.Y;
        int right = edge.HasFlag(Edge.Right) ? Math.Max(frame.Right + dx, frame.X + minimum) : frame.Right;
        int bottom = edge.HasFlag(Edge.Bottom) ? Math.Max(frame.Bottom + dy, frame.Y + minimum) : frame.Bottom;
        return PixelRect.FromEdges(left, top, right, bottom);
    }

    public static PixelRect Reachable(PixelRect frame, IReadOnlyList<PixelRect> workAreas, PixelRect preferred)
    {
        int gripWidth = Math.Min(frame.Width, 40);
        int gripHeight = Math.Min(frame.Height, 40);
        foreach (PixelRect area in workAreas)
        {
            PixelRect visible = frame.Intersect(area);
            if (visible.Width >= gripWidth && visible.Height >= gripHeight) return frame;
        }
        if (preferred.IsEmpty) return frame;
        return frame with
        {
            X = Math.Clamp(frame.X, preferred.X, preferred.Right - Math.Min(gripWidth, preferred.Width)),
            Y = Math.Clamp(frame.Y, preferred.Y, preferred.Bottom - Math.Min(gripHeight, preferred.Height)),
        };
    }
}

internal static class RulerOptions
{
    public const double DefaultOpacity = 0.4;
    public static readonly int[] OpacityPresets = [10, 25, 50, 75, 100];
    public static readonly (string Label, int Width, int Height)[] SizePresets =
    [
        ("800 × 600", 800, 600), ("1024 × 768", 1024, 768), ("1280 × 800", 1280, 800),
        ("480p · 854 × 480", 854, 480), ("720p · 1280 × 720", 1280, 720),
        ("1080p · 1920 × 1080", 1920, 1080), ("2K (1440p) · 2560 × 1440", 2560, 1440),
        ("4K (UHD) · 3840 × 2160", 3840, 2160),
    ];

    public static double Opacity(double value) => double.IsFinite(value) ? Math.Clamp(value, 0.08, 1) : DefaultOpacity;

    public static Rgb Fill(RulerColor color) => Rgb.FromHex(color switch
    {
        RulerColor.Classic => 0x8597F3,
        RulerColor.Blue => 0x59B7EF,
        RulerColor.Green => 0x6BC78B,
        RulerColor.Red => 0xF47878,
        RulerColor.Gray => 0xAEB5BF,
        _ => 0xFFD173,
    });

    public static RulerIcon IconFor(RulerColor color) => color switch
    {
        RulerColor.Classic => RulerIcon.Purple, RulerColor.Blue => RulerIcon.Blue,
        RulerColor.Green => RulerIcon.Green, RulerColor.Red => RulerIcon.Red,
        RulerColor.Gray => RulerIcon.Gray, _ => RulerIcon.Orange,
    };

    public static bool UsesCapture(ContrastMode mode) => mode is ContrastMode.Automatic or ContrastMode.LocalAutomatic;

    public static Ink ManualInk(ContrastMode mode) => mode switch
    {
        ContrastMode.Light => Ink.White, ContrastMode.Dark => Ink.Black, _ => Ink.TwoTone,
    };

    public static string Title(ContrastMode mode) => mode switch
    {
        ContrastMode.TwoTone => "Two-Tone", ContrastMode.LocalAutomatic => "Automatic (Local)", _ => mode.ToString(),
    };

    public static string Title(RulerIcon icon) => icon == RulerIcon.FollowRulerColor ? "Follow Ruler Color" : icon.ToString();

    public static int TickLength(TickStyle style, int position) => style switch
    {
        TickStyle.Classic => position % 50 == 0 ? 15 : 10,
        _ => position % 50 == 0 ? 13 : position % 10 == 0 ? 8 : 4,
    };

    public static string Readout(int width, int height, string units) =>
        string.Create(CultureInfo.InvariantCulture, $"{width} × {height} {units}");
}

internal readonly record struct RulerReadout(string Primary, string? Secondary)
{
    public static RulerReadout From(PixelRect frame, int dpi)
    {
        string pixels = RulerOptions.Readout(frame.Width, frame.Height, "px");
        if (dpi == 96) return new(pixels, null);

        double scale = dpi / 96.0;
        string dips = RulerOptions.Readout(RulerGeometry.Dips(frame.Width, scale), RulerGeometry.Dips(frame.Height, scale), "DIP");
        return new(dips, pixels);
    }
}
