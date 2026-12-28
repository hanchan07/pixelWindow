using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Media;

namespace PixelWindow;

internal sealed class RulerSurface : FrameworkElement
{
    private static readonly Typeface TickFont = new(new FontFamily("Consolas"), FontStyles.Normal, FontWeights.Medium, FontStretches.Normal);
    private static readonly Typeface ReadoutFont = new(new FontFamily("Consolas"), FontStyles.Normal, FontWeights.SemiBold, FontStretches.Normal);
    private readonly RulerWindow owner;
    private Layout? layout;
    private Ink tickInk = Ink.TwoTone;
    private Backdrop? backdrop;
    private Ink[]? resolved;

    private readonly record struct Mark(PixelRect Rect, bool AlongX, bool Reverse = false);
    private sealed record Label(string Text, FormattedText Run, Point Origin, PixelRect Bounds);
    private readonly record struct LayoutKey(int Width, int Height, double ScaleX, double ScaleY, PixelRect Visible,
        TickStyle Style, bool Local, int FrameWidth, int FrameHeight, int WindowDpi);
    private sealed record Layout(LayoutKey Key, List<Mark> Marks, List<Label> Labels)
    {
        public bool NeedsCompactReadout { get; set; }
    }

    public RulerSurface(RulerWindow owner)
    {
        this.owner = owner;
        Focusable = true;
        RenderOptions.SetEdgeMode(this, EdgeMode.Aliased);
        TextOptions.SetTextRenderingMode(this, TextRenderingMode.Grayscale);
    }

    public bool NeedsCompactReadout => GetLayout().NeedsCompactReadout;
    public Ink TextInk => tickInk == Ink.White ? Ink.White : Ink.Black;

    public void SetContrast(Ink marks, Backdrop? local = null)
    {
        bool modeChanged = (local is null) != (backdrop is null);
        bool baseChanged = marks != tickInk;
        tickInk = marks;
        backdrop = local;
        if (modeChanged) layout = null;

        Ink[]? tones = local is null ? null : Resolve(GetLayout());
        if (baseChanged || modeChanged || (tones is not null && (resolved is null || !tones.AsSpan().SequenceEqual(resolved))))
            InvalidateVisual();
        resolved = tones;
    }

    public void GeometryChanged()
    {
        resolved = null;
        InvalidateVisual();
    }

    public IEnumerable<PixelRect> CaptureExclusions(PixelRect frame)
    {
        Layout geometry = GetLayout();
        foreach (Mark mark in geometry.Marks) yield return mark.Rect.Offset(frame.X, frame.Y).Inflate(1);
        foreach (Label label in geometry.Labels) yield return label.Bounds.Offset(frame.X, frame.Y).Inflate(2);
    }

    protected override void OnRender(DrawingContext drawing)
    {
        base.OnRender(drawing);
        DpiScale dpi = VisualTreeHelper.GetDpi(this);
        Rgb fill = RulerOptions.Fill(owner.RulerColor);
        var brush = new SolidColorBrush(Color.FromArgb((byte)Math.Round(owner.RulerOpacity * 255), fill.Red, fill.Green, fill.Blue));
        brush.Freeze();
        drawing.DrawRectangle(brush, null, new Rect(RenderSize));

        Layout geometry = GetLayout();
        if (backdrop is not null && resolved is null) resolved = Resolve(geometry);
        var light = new StreamGeometry { FillRule = FillRule.Nonzero };
        var dark = new StreamGeometry { FillRule = FillRule.Nonzero };
        using (StreamGeometryContext whites = light.Open())
        using (StreamGeometryContext blacks = dark.Open())
        {
            for (int index = 0; index < geometry.Marks.Count; ++index)
            {
                Mark mark = geometry.Marks[index];
                Ink ink = resolved?[index] ?? tickInk;
                if (ink == Ink.TwoTone)
                    Alternating(whites, blacks, mark, geometry.Key.Visible, dpi);
                else
                    Rectangle(ink == Ink.White ? whites : blacks, mark.Rect, dpi);
            }
        }
        drawing.DrawGeometry(Brushes.White, null, light);
        drawing.DrawGeometry(Brushes.Black, null, dark);

        Ink textInk = TextInk;
        int glyph = geometry.Marks.Count;
        foreach (Label label in geometry.Labels)
        {
            label.Run.SetForegroundBrush(BrushFor(textInk));
            if (resolved is not null)
            {
                for (int i = 0; i < label.Text.Length; ++i)
                {
                    Ink ink = resolved[glyph++];
                    if (ink != textInk) label.Run.SetForegroundBrush(BrushFor(ink), i, 1);
                }
            }
            drawing.DrawText(label.Run, label.Origin);
        }
    }

    private Ink[] Resolve(Layout geometry)
    {
        PixelRect frame = owner.Frame;
        Ink textInk = TextInk;
        var colors = new Ink[geometry.Marks.Count + geometry.Labels.Sum(label => label.Text.Length)];
        int index = 0;
        foreach (Mark mark in geometry.Marks)
        {
            Ink? previous = resolved?[index];
            colors[index++] = backdrop!.LocalTone(mark.Rect.Offset(frame.X, frame.Y).Inflate(2), previous) ?? previous ?? tickInk;
        }
        foreach (Label label in geometry.Labels)
        {
            for (int i = 0; i < label.Text.Length; ++i)
            {
                int left = label.Bounds.X + label.Bounds.Width * i / label.Text.Length;
                int right = label.Bounds.X + label.Bounds.Width * (i + 1) / label.Text.Length;
                var rect = new PixelRect(frame.X + left, frame.Y + label.Bounds.Y, Math.Max(1, right - left), label.Bounds.Height);
                Ink? previous = resolved?[index];
                colors[index++] = char.IsWhiteSpace(label.Text[i]) ? textInk : backdrop!.LocalTone(rect, previous) ?? previous ?? textInk;
            }
        }
        return colors;
    }

    private Layout GetLayout()
    {
        DpiScale dpi = VisualTreeHelper.GetDpi(this);
        int width = RulerGeometry.Pixels(ActualWidth, dpi.DpiScaleX);
        int height = RulerGeometry.Pixels(ActualHeight, dpi.DpiScaleY);
        PixelRect frame = owner.Frame;
        PixelRect sample = owner.VisibleFrame;
        PixelRect visible = sample.Offset(-frame.X, -frame.Y).Intersect(new PixelRect(0, 0, width, height));
        int windowDpi = owner.Dpi;
        var key = new LayoutKey(width, height, dpi.DpiScaleX, dpi.DpiScaleY, visible,
            owner.App.Settings.TickStyle, backdrop is not null, frame.Width, frame.Height, windowDpi);
        if (layout?.Key == key) return layout;

        resolved = null;
        layout = new Layout(key, [], []);
        if (width == 0 || height == 0 || visible.IsEmpty) return layout;
        Border(layout, new PixelRect(0, 0, width, 1), true, false, dpi.DpiScaleX);
        Border(layout, new PixelRect(0, height - 1, width, 1), true, true, dpi.DpiScaleX);
        Border(layout, new PixelRect(0, 1, 1, height - 2), false, true, dpi.DpiScaleY);
        Border(layout, new PixelRect(width - 1, 1, 1, height - 2), false, false, dpi.DpiScaleY);
        Ticks(layout, dpi, horizontal: true);
        Ticks(layout, dpi, horizontal: false);
        layout.NeedsCompactReadout = !TryAddReadout(layout, dpi, RulerReadout.From(frame, windowDpi));
        return layout;
    }

    private static void Border(Layout layout, PixelRect line, bool horizontal, bool reverse, double scale)
    {
        PixelRect visible = line.Intersect(layout.Key.Visible);
        if (visible.IsEmpty) return;
        if (!layout.Key.Local)
        {
            layout.Marks.Add(new Mark(line, horizontal, reverse));
            return;
        }
        int step = Math.Max(1, RulerGeometry.Pixels(5, scale));
        int start = horizontal ? line.X : line.Y;
        int first = horizontal ? visible.X : visible.Y;
        int end = horizontal ? visible.Right : visible.Bottom;
        for (int position = start + (first - start) / step * step; position < end; position += step)
        {
            PixelRect segment = horizontal
                ? line with { X = position, Width = Math.Min(step, line.Right - position) }
                : line with { Y = position, Height = Math.Min(step, line.Bottom - position) };
            layout.Marks.Add(new Mark(segment, horizontal));
        }
    }

    private static void Ticks(Layout layout, DpiScale dpi, bool horizontal)
    {
        LayoutKey key = layout.Key;
        double scale = horizontal ? dpi.DpiScaleX : dpi.DpiScaleY;
        double depthScale = horizontal ? dpi.DpiScaleY : dpi.DpiScaleX;
        int length = horizontal ? key.Width : key.Height;
        int depth = horizontal ? key.Height : key.Width;
        int firstVisible = horizontal ? key.Visible.X : key.Visible.Y;
        int lastVisible = horizontal ? key.Visible.Right : key.Visible.Bottom;
        int first = Math.Max(10, (int)Math.Floor((firstVisible / scale - 24) / 5) * 5);
        double last = Math.Min(length / scale, lastVisible / scale + 24);
        for (int position = first; position < last; position += 5)
        {
            int offset = RulerGeometry.Pixels(position, scale);
            if (offset >= length) break;
            int tick = Math.Min(depth / 3, RulerGeometry.Pixels(RulerOptions.TickLength(key.Style, position), depthScale));
            PixelRect leading = horizontal ? new(offset, 0, 1, tick) : new(0, offset, tick, 1);
            PixelRect trailing = horizontal ? leading.Offset(0, depth - tick) : leading.Offset(depth - tick, 0);
            if (!leading.Intersect(key.Visible).IsEmpty) layout.Marks.Add(new Mark(leading, !horizontal));
            if (!trailing.Intersect(key.Visible).IsEmpty) layout.Marks.Add(new Mark(trailing, !horizontal, true));
            if (position % 50 != 0 || depth / depthScale < 33) continue;

            string label = position.ToString(CultureInfo.InvariantCulture);
            FormattedText text = Text(label, TickFont, 9, dpi.PixelsPerDip);
            var origin = horizontal ? new Point(offset / scale - text.Width / 2, tick / depthScale + 3)
                : new Point(tick / depthScale + 3, offset / scale - text.Height / 2);
            AddLabel(layout, dpi, label, text, origin);
        }
    }

    private bool TryAddReadout(Layout layout, DpiScale dpi, RulerReadout readout)
    {
        const double lineGap = 2;
        FormattedText primary = Text(readout.Primary, ReadoutFont, 13, dpi.PixelsPerDip);
        FormattedText? secondary = readout.Secondary is { } label ? Text(label, TickFont, 10, dpi.PixelsPerDip) : null;
        double width = Math.Max(primary.Width, secondary?.Width ?? 0);
        double height = primary.Height + (secondary is null ? 0 : secondary.Height + lineGap);
        PixelRect visible = layout.Key.Visible;
        if (visible.Width / dpi.DpiScaleX < Math.Max(70, width + 18) ||
            visible.Height / dpi.DpiScaleY < Math.Max(secondary is null ? 30 : 72, height + 12)) return false;

        double marginX = width / 2 + 8, marginY = height / 2 + 5;
        double centerX = Math.Clamp(ActualWidth / 2, visible.X / dpi.DpiScaleX + marginX, visible.Right / dpi.DpiScaleX - marginX);
        double centerY = Math.Clamp(ActualHeight / 2, visible.Y / dpi.DpiScaleY + marginY, visible.Bottom / dpi.DpiScaleY - marginY);
        double top = centerY - height / 2;
        AddLabel(layout, dpi, readout.Primary, primary, new Point(centerX - primary.Width / 2, top));
        if (secondary is not null && readout.Secondary is { } secondaryLabel)
            AddLabel(layout, dpi, secondaryLabel, secondary, new Point(centerX - secondary.Width / 2, top + primary.Height + lineGap));
        return true;
    }

    private static void AddLabel(Layout layout, DpiScale dpi, string label, FormattedText run, Point origin)
    {
        var area = new PixelRect(RulerGeometry.Pixels(origin.X, dpi.DpiScaleX), RulerGeometry.Pixels(origin.Y, dpi.DpiScaleY),
            RulerGeometry.Pixels(run.WidthIncludingTrailingWhitespace, dpi.DpiScaleX), RulerGeometry.Pixels(run.Height, dpi.DpiScaleY));
        if (!area.Intersect(layout.Key.Visible).IsEmpty) layout.Labels.Add(new Label(label, run, origin, area));
    }

    private static FormattedText Text(string value, Typeface font, double size, double dpi) =>
        new(value, CultureInfo.InvariantCulture, FlowDirection.LeftToRight, font, size, Brushes.Black, dpi);

    private static Brush BrushFor(Ink ink) => ink == Ink.White ? Brushes.White : Brushes.Black;

    private static void Alternating(StreamGeometryContext whites, StreamGeometryContext blacks, Mark mark, PixelRect visible, DpiScale dpi)
    {
        PixelRect line = mark.Rect;
        PixelRect range = line.Intersect(visible);
        int start = mark.AlongX ? range.X : range.Y;
        int end = mark.AlongX ? range.Right : range.Bottom;
        for (int pixel = start; pixel < end; ++pixel)
        {
            int position = mark.AlongX ? pixel - line.X : pixel - line.Y;
            int length = mark.AlongX ? line.Width : line.Height;
            int distance = mark.Reverse ? length - 1 - position : position;
            Rectangle(distance % 2 == 0 ? whites : blacks,
                mark.AlongX ? new PixelRect(pixel, line.Y, 1, 1) : new PixelRect(line.X, pixel, 1, 1), dpi);
        }
    }

    private static void Rectangle(StreamGeometryContext geometry, PixelRect rect, DpiScale dpi)
    {
        double left = rect.X / dpi.DpiScaleX, right = rect.Right / dpi.DpiScaleX;
        double top = rect.Y / dpi.DpiScaleY, bottom = rect.Bottom / dpi.DpiScaleY;
        geometry.BeginFigure(new Point(left, top), isFilled: true, isClosed: true);
        geometry.LineTo(new Point(right, top), isStroked: false, isSmoothJoin: false);
        geometry.LineTo(new Point(right, bottom), isStroked: false, isSmoothJoin: false);
        geometry.LineTo(new Point(left, bottom), isStroked: false, isSmoothJoin: false);
    }
}
