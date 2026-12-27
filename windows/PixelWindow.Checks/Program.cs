using PixelWindow;

static void Expect(bool condition, string message)
{
    if (!condition) throw new InvalidOperationException(message);
}

var frame = new PixelRect(300, 100, 250, 170);
Expect(RulerGeometry.Drag(frame, Edge.Left, -1, 0, 15) == new PixelRect(299, 100, 251, 170), "Left expansion anchors the right edge");
Expect(RulerGeometry.Drag(frame, Edge.Right, 1, 0, 15) == new PixelRect(300, 100, 251, 170), "Right expansion anchors the left edge");
Expect(RulerGeometry.Drag(frame, Edge.Top, 0, -5, 15) == new PixelRect(300, 95, 250, 175), "Top expansion anchors the bottom edge");
Expect(RulerGeometry.Drag(frame, Edge.Bottom, 0, 5, 15) == new PixelRect(300, 100, 250, 175), "Bottom expansion anchors the top edge");
Expect(RulerGeometry.Drag(frame, Edge.Left | Edge.Top, 1000, 1000, 15) == new PixelRect(535, 255, 15, 15), "Corner resize respects the minimum");
Expect(RulerGeometry.Drag(frame, Edge.None, -1, 5, 15) == frame.Offset(-1, 5), "Arrow movement preserves the size");
Expect(RulerGeometry.HitTest(2, 14, 15, 15) == (Edge.Left | Edge.Bottom), "Small rulers keep all grips reachable");
Expect(RulerGeometry.Dips(RulerGeometry.Pixels(300, 1.25), 1.25) == 300, "DPI mapping at 125 percent");
Expect(RulerGeometry.Pixels(300, 2) == 600, "DPI mapping at 200 percent");
Expect(RulerReadout.From(new PixelRect(0, 0, 300, 200), 96) == new RulerReadout("300 × 200 px", null),
    "The readout uses only physical pixels at 100 percent");
Expect(RulerReadout.From(new PixelRect(0, 0, 375, 250), 120) == new RulerReadout("300 × 200 DIP", "375 × 250 px"),
    "The readout shows both units at 125 percent");
Expect(RulerReadout.From(new PixelRect(0, 0, 450, 300), 144) == new RulerReadout("300 × 200 DIP", "450 × 300 px"),
    "The readout shows both units at 150 percent");
Expect(RulerOptions.TickLength(TickStyle.Classic, 10) == RulerOptions.TickLength(TickStyle.Classic, 15), "Classic unnumbered ticks share a length");
Expect(RulerOptions.TickLength(TickStyle.Standard, 10) > RulerOptions.TickLength(TickStyle.Standard, 15), "Standard ticks distinguish tens");
Expect(RulerOptions.IconFor(RulerColor.Classic) == RulerIcon.Purple, "Classic follows the purple icon");
Expect(RulerOptions.SizePresets[^1] == ("4K (UHD) · 3840 × 2160", 3840, 2160), "UHD preset dimensions");

var left = new PixelRect(-800, 60, 800, 600);
var right = new PixelRect(0, 0, 1000, 720);
var ruler = new PixelRect(-120, 100, 320, 200);
PixelRect[] crops = Backdrop.CaptureRegions(ruler, [left, right]);
Expect(crops.SequenceEqual([new PixelRect(-120, 100, 120, 200), new PixelRect(0, 100, 200, 200)]), "Capture splits at the display boundary");
Expect(RulerGeometry.Reachable(ruler, [left, right], right) == ruler, "A ruler across two connected displays stays in place");
PixelRect returned = RulerGeometry.Reachable(frame.Offset(-5000, 0), [right], right);
Expect(returned.Width == frame.Width && returned.Height == frame.Height && !returned.Intersect(right).IsEmpty,
    "Reopening after a display disconnect preserves the size");

static CapturedArea Flat(PixelRect area, byte shade)
{
    var bytes = new byte[16 * 16 * 4];
    Array.Fill(bytes, shade);
    return new(area, 16, 16, bytes);
}

var backdrop = new Backdrop([Flat(crops[0], 20), Flat(crops[1], 240)], []);
Expect(backdrop.LocalTone(new PixelRect(-80, 200, 5, 5)) == Ink.White, "White over dark content on the left display");
Expect(backdrop.LocalTone(new PixelRect(80, 200, 5, 5)) == Ink.Black, "Black over light content on the right display");
Expect(backdrop.LocalTone(new PixelRect(-1, 200, 5, 5)) == Ink.Black, "A mark at the boundary follows its larger intersection");
Expect(backdrop.LocalTone(new PixelRect(300, 200, 5, 5)) is null, "Outside capture uses fallback");
Expect(backdrop.UniformTone(ruler, null) == Ink.Black, "Uniform mode chooses one tone from the larger intersection");
var mid = new Backdrop([Flat(crops[1], 144)], []);
Expect(mid.UniformTone(crops[1], Ink.White) == Ink.White && mid.UniformTone(crops[1], Ink.Black) == Ink.Black,
    "Uniform contrast keeps the previous tone near the cutoff");
Expect(mid.LocalTone(crops[1], Ink.White) == Ink.White && mid.LocalTone(crops[1], Ink.Black) == Ink.Black,
    "Local contrast keeps each previous tone near the cutoff");

static CapturedArea CompositedFrame(PixelRect area, int width, int height, Func<int, int, byte> background,
    PixelRect[] ink, byte inkShade)
{
    byte[] bytes = new byte[width * height * 4];
    for (int row = 0; row < height; ++row)
    for (int column = 0; column < width; ++column)
    {
        int x = area.X + CapturedArea.SampleCoordinate(column, width, area.Width);
        int y = area.Y + CapturedArea.SampleCoordinate(row, height, area.Height);
        byte shade = ink.Any(rect => x >= rect.X && x < rect.Right && y >= rect.Y && y < rect.Bottom)
            ? inkShade : background(x, y);
        int offset = (row * width + column) * 4;
        bytes[offset] = bytes[offset + 1] = bytes[offset + 2] = shade;
    }
    return new(area, width, height, bytes);
}

var square = new PixelRect(0, 0, 100, 100);
PixelRect[] edges = [new(0, 4, 100, 4), new(0, 94, 100, 4), new(4, 0, 4, 100), new(94, 0, 4, 100)];
var blackInk = CompositedFrame(square, 100, 100, (_, _) => 90, edges, 0);
var whiteInk = CompositedFrame(square, 100, 100, (_, _) => 90, edges, 255);
Expect(new Backdrop([blackInk], []).UniformTone(square, null) == Ink.White
    && new Backdrop([whiteInk], []).UniformTone(square, null) == Ink.Black,
    "Reading the ruler's rendered ink reproduces the feedback loop");
Expect(new Backdrop([blackInk], edges).UniformTone(square, null) == Ink.White
    && new Backdrop([whiteInk], edges).UniformTone(square, Ink.White) == Ink.White,
    "Masked uniform sampling sees the same dark background with either rendered ink");

PixelRect[] marks = [new(18, 35, 5, 25), new(77, 35, 4, 25)];
foreach (byte ink in new byte[] { 0, 255 })
{
    var composite = CompositedFrame(square, 61, 61, (x, _) => x < 50 ? (byte)72 : (byte)232, marks, ink);
    var masked = new Backdrop([composite], marks);
    Expect(masked.LocalTone(marks[0], Ink.Black) == Ink.White && masked.LocalTone(marks[1], Ink.White) == Ink.Black,
        "Local contrast follows the dark/light split regardless of previous ink, including with downsampling");
}
Expect(new Backdrop([whiteInk], [square]).UniformTone(square, null) is null,
    "A fully masked region cannot contribute an ink choice");

string directory = Path.Combine(Path.GetTempPath(), "PixelWindowChecks-" + Guid.NewGuid().ToString("N"));
string file = Path.Combine(directory, "settings.json");
try
{
    Expect(RulerSettingsStore.Load(file).Contrast == ContrastMode.TwoTone, "Fresh settings default to Two-Tone");
    var snapshot = new RulerSnapshot(new RulerPlacement(ruler, 144), RulerColor.Classic, 0.63, true, new RulerPlacement(frame, 96));
    RulerSettingsStore.Save(file, new RulerSettings { Contrast = ContrastMode.LocalAutomatic, ManualContrast = ContrastMode.Light,
        Icon = RulerIcon.Purple, TickStyle = TickStyle.Classic, ActiveRuler = 0, Rulers = [snapshot] });
    RulerSettings saved = RulerSettingsStore.Load(file);
    Expect(saved.Contrast == ContrastMode.LocalAutomatic && saved.ManualContrast == ContrastMode.Light,
        "Automatic contrast and its manual fallback survive a relaunch");
    Expect(saved.Icon == RulerIcon.Purple && saved.TickStyle == TickStyle.Classic && saved.Rulers.Single() == snapshot
        && saved.ActiveRuler == 0, "Layout, active ruler, appearance, and full-screen restore frame round-trip");
    File.WriteAllText(file, "incomplete preferences");
    Expect(RulerSettingsStore.Load(file).Rulers.Count == 0, "Unreadable settings start a new session");
}
finally
{
    if (Directory.Exists(directory)) Directory.Delete(directory, recursive: true);
}

Console.WriteLine("Passed window geometry, DPI, presets, display contrast, and session persistence checks.");
