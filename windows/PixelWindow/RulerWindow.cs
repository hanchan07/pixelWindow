using System;
using System.Globalization;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using Forms = System.Windows.Forms;

namespace PixelWindow;

internal sealed class RulerWindow : Window
{
    private readonly RulerSurface surface;
    private readonly PixelRect initialFrame;
    private readonly ContextMenu commands = new();
    private RulerPlacement? beforeFullScreen;
    private PixelRect lastNormalFrame;
    private Drag? drag;
    private Ink? previousTone;
    private Ink? previousReadoutTone;
    private int missedSamples;
    private (Key Key, ModifierKeys Flags, int Dpi, double Fraction)? previousStep;
    private nint handle;
    private bool updatingFrame;

    private sealed record Drag(PixelRect Frame, int X, int Y, Edge Edge, int Minimum);
    public PixelWindowApp App { get; }
    public RulerColor RulerColor { get; private set; }
    public double RulerOpacity { get; private set; }
    public PixelRect Frame => handle == 0 || WindowState == WindowState.Minimized ? lastNormalFrame : Desktop.Frame(handle);
    public int Dpi => handle == 0 ? 96 : Desktop.WindowDpi(handle);
    public int OpacityPercent => (int)Math.Round(RulerOpacity * 100, MidpointRounding.AwayFromZero);
    public bool FillsScreen => beforeFullScreen is not null;
    public bool UsesAutomaticContrast { get; private set; }
    public bool MenuOpen => commands.IsOpen;
    public string UnitsLabel => RulerOptions.Readout(RulerGeometry.Dips(Frame.Width, Dpi / 96.0),
        RulerGeometry.Dips(Frame.Height, Dpi / 96.0), "DIP");
    public string PixelsLabel => RulerOptions.Readout(Frame.Width, Frame.Height, "px");
    public DimensionsHud? Readout { get; private set; }
    public PixelRect VisibleFrame => App.DisplayAreas.Select(Frame.Intersect).Where(rect => !rect.IsEmpty)
        .Aggregate(default(PixelRect), (area, rect) => area.IsEmpty ? rect : PixelRect.FromEdges(
            Math.Min(area.X, rect.X), Math.Min(area.Y, rect.Y), Math.Max(area.Right, rect.Right), Math.Max(area.Bottom, rect.Bottom)));

    public RulerWindow(PixelWindowApp app, PixelRect frame, RulerColor color, double opacity, bool keepOnTop,
        RulerPlacement? fullScreenRestore)
    {
        App = app;
        initialFrame = frame;
        lastNormalFrame = frame;
        RulerColor = color;
        RulerOpacity = RulerOptions.Opacity(opacity);
        beforeFullScreen = fullScreenRestore;
        Title = "PixelWindow";
        WindowStyle = WindowStyle.None;
        AllowsTransparency = true;
        Background = Brushes.Transparent;
        ResizeMode = ResizeMode.NoResize;
        WindowStartupLocation = WindowStartupLocation.Manual;
        SizeToContent = SizeToContent.Manual;
        UseLayoutRounding = true;
        Width = frame.Width / (Desktop.DpiAt(frame) / 96.0);
        Height = frame.Height / (Desktop.DpiAt(frame) / 96.0);
        MinWidth = RulerGeometry.MinimumSize;
        MinHeight = RulerGeometry.MinimumSize;
        Topmost = keepOnTop;

        surface = new RulerSurface(this);
        System.Windows.Automation.AutomationProperties.SetName(surface, "PixelWindow screen ruler");
        Content = surface;
        surface.ContextMenu = commands;
        commands.Items.Add(new MenuItem { Header = "Ruler" });
        commands.Opened += (_, _) => App.PopulateMenu(commands, this);
        commands.Closed += (_, _) => commands.ClearValue(ContextMenu.PlacementProperty);
        SourceInitialized += (_, _) =>
        {
            handle = new WindowInteropHelper(this).Handle;
            ApplyFrame(initialFrame);
        };
        Activated += (_, _) => { App.FocusRuler(this); surface.Focus(); };
        SizeChanged += (_, _) => GeometryChanged();
        LocationChanged += (_, _) => GeometryChanged();
        DpiChanged += (_, _) => GeometryChanged();
        StateChanged += (_, _) => GeometryChanged();
        Closed += (_, _) => { RemoveReadout(); App.RemoveRuler(this); };
        surface.LostMouseCapture += (_, _) => { drag = null; surface.Cursor = null; };
    }

    public void Open()
    {
        Show();
        ApplyFrame(initialFrame);
        if (FillsScreen) DisplayChanged();
        Activate();
        surface.Focus();
    }

    public void ShowCommands(bool fromTray = false)
    {
        if (WindowState == WindowState.Minimized) WindowState = WindowState.Normal;
        Activate();
        commands.Placement = fromTray ? PlacementMode.MousePoint : PlacementMode.Center;
        commands.PlacementTarget = surface;
        commands.IsOpen = true;
    }

    public void SetRulerColor(RulerColor color)
    {
        RulerColor = color;
        App.Settings.Color = color;
        App.RefreshIcons();
        surface.InvalidateVisual();
    }

    public void SetOpacity(double value)
    {
        double opacity = RulerOptions.Opacity(value);
        if (opacity == RulerOpacity) return;
        RulerOpacity = opacity;
        surface.InvalidateVisual();
    }

    public void ApplyContrast(Backdrop? background, Backdrop? compactBackground)
    {
        ContrastMode mode = App.Settings.Contrast;
        if (!RulerOptions.UsesCapture(mode))
        {
            RefreshContrast();
            return;
        }
        Ink? sample = background?.UniformTone(Frame, previousTone);
        if (sample is not { } tone)
        {
            // An occasional missing frame should not pulse back to the manual colors.
            if (!UsesAutomaticContrast || ++missedSamples >= 5) RefreshContrast();
            return;
        }
        missedSamples = 0;
        UsesAutomaticContrast = true;
        previousTone = tone;
        surface.SetContrast(tone, tone, mode == ContrastMode.LocalAutomatic ? background : null);
        if (Readout is { } hud)
        {
            previousReadoutTone = mode == ContrastMode.LocalAutomatic
                ? compactBackground?.LocalTone(hud.Frame, previousReadoutTone) ?? previousReadoutTone ?? tone : tone;
            hud.SetText(UnitsLabel, previousReadoutTone);
        }
    }

    public void RefreshContrast()
    {
        UsesAutomaticContrast = false;
        previousTone = null;
        previousReadoutTone = null;
        missedSamples = 0;
        surface.SetContrast(RulerOptions.ManualInk(App.Settings.ManualContrast), Ink.Black, null);
        Readout?.SetText(UnitsLabel, Ink.Black);
    }

    public System.Collections.Generic.IEnumerable<PixelRect> CaptureExclusions(PixelRect frame) =>
        surface.CaptureExclusions(frame);

    public void GeometryChanged()
    {
        if (handle != 0 && WindowState != WindowState.Minimized && !Frame.IsEmpty) lastNormalFrame = Frame;
        surface.GeometryChanged();
        App.ScheduleReadouts();
    }

    public void DisplayChanged()
    {
        if (WindowState == WindowState.Minimized) return;
        var placement = new RulerPlacement(Frame, Dpi);
        PixelRect reachable = Desktop.Reachable(placement);
        if (FillsScreen)
            ApplyFrame(Desktop.Bounds(Desktop.ScreenFor(reachable)));
        else if (Frame != reachable)
            ApplyFrame(reachable);
        GeometryChanged();
    }

    public void ToggleFullScreen()
    {
        if (beforeFullScreen is { } saved)
        {
            beforeFullScreen = null;
            ApplyFrame(Desktop.Reachable(saved));
        }
        else
        {
            beforeFullScreen = new RulerPlacement(Frame, Dpi);
            ApplyFrame(Desktop.Bounds(Forms.Screen.FromHandle(handle)));
        }
        surface.Cursor = null;
    }

    public void ApplyPreset(int width, int height)
    {
        if (FillsScreen) ToggleFullScreen();
        ApplyFrame(Frame with { Width = RulerGeometry.Pixels(width, Dpi / 96.0), Height = RulerGeometry.Pixels(height, Dpi / 96.0) });
    }

    public void CopyDimension(bool width, bool pixels)
    {
        int value = width ? Frame.Width : Frame.Height;
        if (!pixels) value = RulerGeometry.Dips(value, Dpi / 96.0);
        try { Clipboard.SetText(value.ToString(CultureInfo.InvariantCulture)); }
        catch (ExternalException) { System.Media.SystemSounds.Beep.Play(); }
    }

    public void UpdateReadout(bool visible)
    {
        if (!visible || !IsVisible || WindowState == WindowState.Minimized || !surface.NeedsCompactReadout)
        {
            RemoveReadout();
            return;
        }
        if (Readout is null)
        {
            var hud = new DimensionsHud();
            Readout = hud;
            hud.Closed += (_, _) => { if (Readout == hud) Readout = null; };
            hud.SetText(UnitsLabel, previousTone ?? Ink.Black);
        }
        else
        {
            Readout.SetText(UnitsLabel);
        }
    }

    private void RemoveReadout()
    {
        Readout?.Close();
        Readout = null;
        previousReadoutTone = null;
    }

    public RulerSnapshot Snapshot() => new(new RulerPlacement(Frame, Dpi), RulerColor, RulerOpacity, Topmost, beforeFullScreen);

    private void ApplyFrame(PixelRect frame)
    {
        if (updatingFrame) return;
        updatingFrame = true;
        try { Desktop.SetFrame(handle, frame); }
        finally { updatingFrame = false; }
        GeometryChanged();
    }

    protected override void OnMouseLeftButtonDown(MouseButtonEventArgs e)
    {
        base.OnMouseLeftButtonDown(e);
        surface.Focus();
        if (e.ClickCount == 2) { Close(); return; }
        if (FillsScreen) return;
        Point point = e.GetPosition(surface);
        Edge edge = RulerGeometry.HitTest(point.X, point.Y, surface.ActualWidth, surface.ActualHeight);
        (int x, int y) = Desktop.Cursor();
        if (surface.CaptureMouse()) drag = new Drag(Frame, x, y, edge, RulerGeometry.Pixels(RulerGeometry.MinimumSize, Dpi / 96.0));
        e.Handled = true;
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);
        if (FillsScreen) return;
        if (drag is { } current && e.LeftButton == MouseButtonState.Pressed)
        {
            (int x, int y) = Desktop.Cursor();
            ApplyFrame(RulerGeometry.Drag(current.Frame, current.Edge, x - current.X, y - current.Y, current.Minimum));
            return;
        }
        Point point = e.GetPosition(surface);
        surface.Cursor = RulerGeometry.HitTest(point.X, point.Y, surface.ActualWidth, surface.ActualHeight) switch
        {
            Edge.Left or Edge.Right => Cursors.SizeWE,
            Edge.Top or Edge.Bottom => Cursors.SizeNS,
            (Edge.Left | Edge.Top) or (Edge.Right | Edge.Bottom) => Cursors.SizeNWSE,
            (Edge.Right | Edge.Top) or (Edge.Left | Edge.Bottom) => Cursors.SizeNESW,
            _ => Cursors.SizeAll,
        };
    }

    protected override void OnMouseLeftButtonUp(MouseButtonEventArgs e)
    {
        base.OnMouseLeftButtonUp(e);
        drag = null;
        if (surface.IsMouseCaptured) surface.ReleaseMouseCapture();
    }

    protected override void OnMouseWheel(MouseWheelEventArgs e)
    {
        SetOpacity(RulerOpacity + e.Delta / 120.0 * 0.02);
        e.Handled = true;
    }

    protected override void OnPreviewKeyDown(KeyEventArgs e)
    {
        Key key = e.Key == Key.System ? e.SystemKey : e.Key;
        ModifierKeys flags = Keyboard.Modifiers;
        if (key == Key.N && flags == ModifierKeys.Control) App.NewRuler(this);
        else if (key == Key.W && flags == ModifierKeys.Control) Close();
        else if (key == Key.Q && flags == ModifierKeys.Control) App.Quit();
        else if (key == Key.F && flags == (ModifierKeys.Control | ModifierKeys.Alt)) ToggleFullScreen();
        else if (key == Key.Escape && FillsScreen) ToggleFullScreen();
        else if (key == Key.Apps || (key == Key.F10 && flags == ModifierKeys.Shift)) ShowCommands();
        else if (FillsScreen || !HandleArrow(key, flags, e.IsRepeat)) { base.OnPreviewKeyDown(e); return; }
        e.Handled = true;
    }

    private bool HandleArrow(Key key, ModifierKeys flags, bool isRepeat)
    {
        (Edge edge, int x, int y) = key switch
        {
            Key.Left => (Edge.Left, -1, 0), Key.Right => (Edge.Right, 1, 0),
            Key.Up => (Edge.Top, 0, -1), Key.Down => (Edge.Bottom, 0, 1), _ => (Edge.None, 0, 0),
        };
        if (edge == Edge.None || flags.HasFlag(ModifierKeys.Windows)) return false;
        int dpi = Dpi;
        double distance = (flags.HasFlag(ModifierKeys.Shift) ? 5 : 1) * dpi / 96.0;
        if (isRepeat && previousStep is { } previous && previous.Key == key && previous.Flags == flags && previous.Dpi == dpi)
            distance += previous.Fraction;
        int pixels = RulerGeometry.Pixels(distance, 1);
        previousStep = (key, flags, dpi, distance - pixels);
        int minimum = RulerGeometry.Pixels(RulerGeometry.MinimumSize, dpi / 96.0);
        PixelRect frame = Frame;
        if (flags.HasFlag(ModifierKeys.Alt))
            frame = frame with { Width = Math.Max(minimum, frame.Width + x * pixels), Height = Math.Max(minimum, frame.Height + y * pixels) };
        else
            frame = RulerGeometry.Drag(frame, flags.HasFlag(ModifierKeys.Control) ? edge : Edge.None, x * pixels, y * pixels, minimum);
        ApplyFrame(frame);
        return true;
    }
}

internal sealed class DimensionsHud : Window
{
    private const int HudWidth = 132;
    private const int HudHeight = 30;
    private readonly TextBlock label = new()
    {
        FontFamily = new FontFamily("Consolas"), FontWeight = FontWeights.SemiBold, FontSize = 12,
        HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
    };
    private nint handle;
    public PixelRect Frame => handle == 0 ? default : Desktop.Frame(handle);

    public DimensionsHud()
    {
        WindowStyle = WindowStyle.None;
        WindowStartupLocation = WindowStartupLocation.Manual;
        AllowsTransparency = true;
        Background = Brushes.Transparent;
        ResizeMode = ResizeMode.NoResize;
        ShowActivated = false;
        ShowInTaskbar = false;
        Topmost = true;
        IsHitTestVisible = false;
        Width = HudWidth;
        Height = HudHeight;
        Content = label;
        handle = new WindowInteropHelper(this).EnsureHandle();
        Desktop.MakePassive(handle);
    }

    public void Move(PixelRect workArea, int index, double scale)
    {
        int width = RulerGeometry.Pixels(HudWidth, scale);
        int height = RulerGeometry.Pixels(HudHeight, scale);
        int gap = RulerGeometry.Pixels(4, scale);
        int rows = Math.Max(1, (workArea.Height - gap) / (height + gap));
        var frame = new PixelRect(workArea.X + gap + index / rows * (width + gap),
            workArea.Y + gap + index % rows * (height + gap), width, height);
        Desktop.SetFrame(handle, frame);
        if (!IsVisible) { Show(); Desktop.SetFrame(handle, frame); }
    }

    public void SetText(string text, Ink? ink = null)
    {
        label.Text = text;
        if (ink is { } value) label.Foreground = value == Ink.White ? Brushes.White : Brushes.Black;
    }
}
