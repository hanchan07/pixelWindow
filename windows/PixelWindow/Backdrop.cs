using System;
using System.Collections.Generic;
using System.Linq;

namespace PixelWindow;

internal sealed record CapturedArea(PixelRect Area, int Width, int Height, byte[] Bgra)
{
    public static int SampleCoordinate(int index, int count, int length) => (int)(((2L * index + 1) * length) / (2L * count));
}

internal sealed class Backdrop
{
    private sealed record Sample(CapturedArea Image, int[]? CleanPixels)
    {
        public PixelRect Area => Image.Area;
    }

    private readonly Sample[] samples;
    private static readonly double[] LinearValues = Enumerable.Range(0, 256).Select(value => Linear(value / 255.0)).ToArray();

    public Backdrop(CapturedArea[] samples, IReadOnlyList<PixelRect> foreground)
    {
        this.samples = samples.Select(image => new Sample(image, NearestCleanPixels(image, foreground))).ToArray();
    }

    public static PixelRect[] CaptureRegions(PixelRect frame, IEnumerable<PixelRect> screens) =>
        screens.Select(frame.Intersect).Where(area => !area.IsEmpty).Distinct().ToArray();

    public Ink? UniformTone(PixelRect frame, Ink? previous)
    {
        Sample? sample = FindSample(frame);
        if (sample is null) return null;
        PixelRect area = sample.Area.Intersect(frame);
        double inset = Math.Min(5, Math.Min(area.Width, area.Height) / 4.0);
        double left = area.X + inset, right = area.Right - inset;
        double top = area.Y + inset, bottom = area.Bottom - inset;
        Span<double> values = stackalloc double[28];
        int count = 0;
        for (int i = 0; i < 7; ++i)
        {
            double fraction = (i + 1) / 8.0;
            double x = left + fraction * (right - left), y = top + fraction * (bottom - top);
            AddLuminance(sample, x, top, values, ref count);
            AddLuminance(sample, x, bottom, values, ref count);
            AddLuminance(sample, left, y, values, ref count);
            AddLuminance(sample, right, y, values, ref count);
        }
        return count == 0 ? null : Classify(values[..count], previous);
    }

    public Ink? LocalTone(PixelRect rectangle, Ink? previous = null)
    {
        Sample? sample = FindSample(rectangle);
        if (sample is null) return null;
        PixelRect area = sample.Area.Intersect(rectangle);
        Span<double> values = stackalloc double[9];
        int count = 0;
        for (int y = 0; y < 3; ++y)
        for (int x = 0; x < 3; ++x)
            AddLuminance(sample, area.X + (0.2 + x * 0.3) * area.Width,
                area.Y + (0.2 + y * 0.3) * area.Height, values, ref count);
        return count == 0 ? null : Classify(values[..count], previous);
    }

    private Sample? FindSample(PixelRect rectangle)
    {
        Sample? best = null;
        long largest = 0;
        foreach (Sample sample in samples)
        {
            if (sample.CleanPixels is { } mask && mask[0] < 0) continue;
            long area = sample.Area.Intersect(rectangle).Area;
            if (area > largest) (largest, best) = (area, sample);
        }
        return best;
    }

    private static void AddLuminance(Sample sample, double x, double y, Span<double> values, ref int count)
    {
        CapturedArea image = sample.Image;
        int column = Math.Clamp((int)((x - image.Area.X) / image.Area.Width * image.Width), 0, image.Width - 1);
        int row = Math.Clamp((int)((y - image.Area.Y) / image.Area.Height * image.Height), 0, image.Height - 1);
        int index = row * image.Width + column;
        if (sample.CleanPixels is { } nearest) index = nearest[index];
        if (index < 0) return;
        int offset = index * 4;
        values[count++] = 0.0722 * LinearValues[image.Bgra[offset]]
            + 0.7152 * LinearValues[image.Bgra[offset + 1]] + 0.2126 * LinearValues[image.Bgra[offset + 2]];
    }

    private static int[]? NearestCleanPixels(CapturedArea image, IReadOnlyList<PixelRect> foreground)
    {
        int[]? nearest = null;
        foreach (PixelRect rect in foreground)
        {
            PixelRect overlap = image.Area.Intersect(rect);
            if (overlap.IsEmpty) continue;
            nearest ??= new int[image.Width * image.Height];
            int left = Math.Max(0, GridIndex(overlap.X - image.Area.X, image.Area.Width, image.Width) - 1);
            int right = Math.Min(image.Width - 1, GridIndex(overlap.Right - 1 - image.Area.X, image.Area.Width, image.Width) + 1);
            int top = Math.Max(0, GridIndex(overlap.Y - image.Area.Y, image.Area.Height, image.Height) - 1);
            int bottom = Math.Min(image.Height - 1, GridIndex(overlap.Bottom - 1 - image.Area.Y, image.Area.Height, image.Height) + 1);
            for (int row = top; row <= bottom; ++row)
            {
                int y = image.Area.Y + CapturedArea.SampleCoordinate(row, image.Height, image.Area.Height);
                if (y < overlap.Y || y >= overlap.Bottom) continue;
                for (int column = left; column <= right; ++column)
                {
                    int x = image.Area.X + CapturedArea.SampleCoordinate(column, image.Width, image.Area.Width);
                    if (x >= overlap.X && x < overlap.Right) nearest[row * image.Width + column] = -1;
                }
            }
        }
        if (nearest is null) return null;

        // Spread the closest available color into masked cells on this display only.
        int[] queue = new int[nearest.Length];
        int count = 0;
        for (int i = 0; i < nearest.Length; ++i)
        {
            if (nearest[i] < 0) continue;
            nearest[i] = i;
            queue[count++] = i;
        }
        for (int head = 0; head < count; ++head)
        {
            int position = queue[head];
            int x = position % image.Width;
            int clean = nearest[position];
            if (position >= image.Width) Visit(position - image.Width, clean);
            if (position < nearest.Length - image.Width) Visit(position + image.Width, clean);
            if (x > 0) Visit(position - 1, clean);
            if (x + 1 < image.Width) Visit(position + 1, clean);
        }
        return nearest;

        void Visit(int adjacent, int clean)
        {
            if (nearest[adjacent] >= 0) return;
            nearest[adjacent] = clean;
            queue[count++] = adjacent;
        }
    }

    private static int GridIndex(int position, int length, int count) => (int)((long)position * count / length);

    private static Ink Classify(Span<double> values, Ink? previous)
    {
        values.Sort();
        double median = (values[(values.Length - 1) / 2] + values[values.Length / 2]) / 2;
        double cutoff = previous switch { Ink.White => 0.285, Ink.Black => 0.255, _ => 0.27 };
        return median < cutoff ? Ink.White : Ink.Black;
    }

    private static double Linear(double value) => value <= 0.04045 ? value / 12.92 : Math.Pow((value + 0.055) / 1.055, 2.4);
}
