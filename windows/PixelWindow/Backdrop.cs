using System;
using System.Collections.Generic;
using System.Linq;

namespace PixelWindow;

internal sealed record CapturedArea(PixelRect Area, int Width, int Height, byte[] Bgra);

internal sealed class Backdrop
{
    private readonly CapturedArea[] samples;
    private readonly double[] red = new double[256];
    private readonly double[] green = new double[256];
    private readonly double[] blue = new double[256];

    public Backdrop(CapturedArea[] samples, Rgb tint, double opacity)
    {
        this.samples = samples;
        for (int value = 0; value < 256; ++value)
        {
            double background = value * (1 - opacity) / 255;
            red[value] = 0.2126 * Linear(background + tint.Red * opacity / 255);
            green[value] = 0.7152 * Linear(background + tint.Green * opacity / 255);
            blue[value] = 0.0722 * Linear(background + tint.Blue * opacity / 255);
        }
    }

    public static PixelRect[] CaptureRegions(PixelRect frame, IEnumerable<PixelRect> screens) =>
        screens.Select(frame.Intersect).Where(area => !area.IsEmpty).Distinct().ToArray();

    public Ink? UniformTone(PixelRect frame, Ink? previous)
    {
        CapturedArea? sample = FindSample(frame);
        if (sample is null) return null;
        PixelRect area = sample.Area.Intersect(frame);
        double inset = Math.Min(5, Math.Min(area.Width, area.Height) / 4.0);
        double left = area.X + inset, right = area.Right - inset;
        double top = area.Y + inset, bottom = area.Bottom - inset;
        Span<double> values = stackalloc double[28];
        for (int i = 0; i < 7; ++i)
        {
            double fraction = (i + 1) / 8.0;
            double x = left + fraction * (right - left), y = top + fraction * (bottom - top);
            values[i * 4] = Luminance(sample, x, top);
            values[i * 4 + 1] = Luminance(sample, x, bottom);
            values[i * 4 + 2] = Luminance(sample, left, y);
            values[i * 4 + 3] = Luminance(sample, right, y);
        }
        return Classify(values, previous);
    }

    public Ink? LocalTone(PixelRect rectangle)
    {
        CapturedArea? sample = FindSample(rectangle);
        if (sample is null) return null;
        PixelRect area = sample.Area.Intersect(rectangle);
        Span<double> values = stackalloc double[9];
        for (int y = 0; y < 3; ++y)
        for (int x = 0; x < 3; ++x)
            values[y * 3 + x] = Luminance(sample, area.X + (0.2 + x * 0.3) * area.Width,
                area.Y + (0.2 + y * 0.3) * area.Height);
        return Classify(values, null);
    }

    private CapturedArea? FindSample(PixelRect rectangle)
    {
        CapturedArea? best = null;
        long largest = 0;
        foreach (CapturedArea sample in samples)
        {
            long area = sample.Area.Intersect(rectangle).Area;
            if (area > largest) (largest, best) = (area, sample);
        }
        return best;
    }

    private double Luminance(CapturedArea sample, double x, double y)
    {
        int column = Math.Clamp((int)((x - sample.Area.X) / sample.Area.Width * sample.Width), 0, sample.Width - 1);
        int row = Math.Clamp((int)((y - sample.Area.Y) / sample.Area.Height * sample.Height), 0, sample.Height - 1);
        int offset = (row * sample.Width + column) * 4;
        return blue[sample.Bgra[offset]] + green[sample.Bgra[offset + 1]] + red[sample.Bgra[offset + 2]];
    }

    private static Ink Classify(Span<double> values, Ink? previous)
    {
        values.Sort();
        double median = (values[(values.Length - 1) / 2] + values[values.Length / 2]) / 2;
        double cutoff = previous switch { Ink.White => 0.285, Ink.Black => 0.255, _ => 0.27 };
        return median < cutoff ? Ink.White : Ink.Black;
    }

    private static double Linear(double value) => value <= 0.04045 ? value / 12.92 : Math.Pow((value + 0.055) / 1.055, 2.4);
}
