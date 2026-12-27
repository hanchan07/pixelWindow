using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using System.Windows.Threading;
using Microsoft.Win32;
using Forms = System.Windows.Forms;

namespace PixelWindow;

internal sealed class PixelWindowApp : Application
{
    private readonly List<RulerWindow> rulers = [];
    private readonly Dictionary<RulerIcon, BitmapFrame> icons = [];
    private readonly Dictionary<RulerIcon, System.Drawing.Icon> trayIcons = [];
    private readonly DispatcherTimer contrastTimer;
    private readonly Forms.NotifyIcon tray = new() { Text = "PixelWindow" };
    private RulerWindow? activeRuler;
    private Window? helpWindow;
    private Window? aboutWindow;
    private bool readoutsScheduled;
    private bool captureInProgress;
    private bool quitting;

    public RulerSettings Settings { get; }
    public PixelRect[] DisplayAreas { get; private set; } = [];

    [STAThread]
    public static void Main()
    {
        using var instance = new Mutex(initiallyOwned: true, @"Local\PixelWindow.Windows", out bool first);
        if (first) new PixelWindowApp().Run();
    }

    private PixelWindowApp()
    {
        Settings = RulerSettingsStore.Load(RulerSettingsStore.FilePath);
        if (!Enum.IsDefined(Settings.Contrast)) Settings.Contrast = ContrastMode.TwoTone;
        if (!Enum.IsDefined(Settings.ManualContrast) || RulerOptions.UsesCapture(Settings.ManualContrast))
            Settings.ManualContrast = ContrastMode.TwoTone;
        if (!Enum.IsDefined(Settings.Icon)) Settings.Icon = RulerIcon.FollowRulerColor;
        if (!Enum.IsDefined(Settings.Color)) Settings.Color = RulerColor.Orange;
        if (!Enum.IsDefined(Settings.TickStyle)) Settings.TickStyle = TickStyle.Standard;
        ShutdownMode = ShutdownMode.OnExplicitShutdown;
        contrastTimer = new DispatcherTimer(DispatcherPriority.Background, Dispatcher) { Interval = TimeSpan.FromMilliseconds(400) };
        contrastTimer.Tick += (_, _) => _ = SampleContrastAsync();
    }

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        RefreshDisplays();
        SystemEvents.DisplaySettingsChanged += DisplaySettingsChanged;
        tray.MouseUp += (_, e) =>
        {
            if (e.Button is Forms.MouseButtons.Left or Forms.MouseButtons.Right)
                (activeRuler ?? rulers.LastOrDefault())?.ShowCommands(fromTray: true);
        };

        RulerWindow? restoreActive = null;
        for (int i = 0; i < (Settings.Rulers?.Count ?? 0); ++i)
        {
            RulerSnapshot saved = Settings.Rulers![i];
            if (saved?.Placement is not { } placement || !RulerGeometry.IsRestorable(placement.Frame)) continue;
            RulerColor color = Enum.IsDefined(saved.Color) ? saved.Color : Settings.Color;
            RulerPlacement? fullScreen = saved.BeforeFullScreen is { } previous && RulerGeometry.IsRestorable(previous.Frame) ? previous : null;
            RulerWindow ruler = OpenRuler(Desktop.Reachable(placement), color, saved.Opacity, saved.KeepOnTop, fullScreen);
            if (i == Settings.ActiveRuler) restoreActive = ruler;
        }
        if (rulers.Count == 0) NewRuler(null);
        restoreActive?.Activate();
        RefreshIcons();
        tray.Visible = true;
        UpdateSampling();
    }

    public void NewRuler(RulerWindow? source)
    {
        Forms.Screen screen = source is null ? Desktop.Primary : Desktop.ScreenFor(source.Frame);
        PixelRect area = Desktop.WorkArea(screen);
        double scale = (source?.Dpi ?? Desktop.DpiAt(area)) / 96.0;
        int size = RulerGeometry.Pixels(300, scale);
        int margin = RulerGeometry.Pixels(50, scale);
        int offset = RulerGeometry.Pixels(20, scale);
        PixelRect frame = source?.Frame.Offset(offset, offset) ?? new PixelRect(area.X + margin, area.Y + margin, size, size);
        frame = RulerGeometry.Reachable(frame, [area], area);
        OpenRuler(frame, source?.RulerColor ?? Settings.Color, source?.RulerOpacity ?? RulerOptions.DefaultOpacity, false, null);
    }

    private RulerWindow OpenRuler(PixelRect frame, RulerColor color, double opacity, bool keepOnTop, RulerPlacement? fullScreen)
    {
        var ruler = new RulerWindow(this, frame, color, opacity, keepOnTop, fullScreen);
        rulers.Add(ruler);
        ruler.RefreshContrast();
        ruler.Icon = LoadIcon(EffectiveIcon);
        ruler.Open();
        UpdateSampling();
        return ruler;
    }

    public void FocusRuler(RulerWindow ruler)
    {
        if (activeRuler == ruler) return;
        activeRuler = ruler;
        RefreshIcons();
    }

    public void RemoveRuler(RulerWindow ruler)
    {
        rulers.Remove(ruler);
        if (activeRuler == ruler) activeRuler = rulers.LastOrDefault();
        if (quitting) return;
        if (rulers.Count == 0) { Quit(); return; }
        RefreshIcons();
        ScheduleReadouts();
    }

    public void Quit()
    {
        if (quitting) return;
        quitting = true;
        contrastTimer.Stop();
        SaveSettings();
        Shutdown();
    }

    private void SaveSettings()
    {
        Settings.ActiveRuler = activeRuler is null ? -1 : rulers.IndexOf(activeRuler);
        Settings.Rulers = rulers.Select(ruler => ruler.Snapshot()).ToList();
        RulerSettingsStore.Save(RulerSettingsStore.FilePath, Settings);
    }

    protected override void OnSessionEnding(SessionEndingCancelEventArgs e)
    {
        base.OnSessionEnding(e);
        if (e.Cancel) return;
        quitting = true;
        contrastTimer.Stop();
        SaveSettings();
    }

    protected override void OnExit(ExitEventArgs e)
    {
        quitting = true;
        SystemEvents.DisplaySettingsChanged -= DisplaySettingsChanged;
        contrastTimer.Stop();
        tray.Dispose();
        foreach (System.Drawing.Icon icon in trayIcons.Values) icon.Dispose();
        base.OnExit(e);
    }

    private void UpdateSampling()
    {
        if (RulerOptions.UsesCapture(Settings.Contrast) && rulers.Count > 0)
        {
            contrastTimer.Start();
            _ = SampleContrastAsync();
        }
        else contrastTimer.Stop();
    }

    private sealed record SampleRequest(RulerWindow Ruler, PixelRect Frame, PixelRect Hud, RulerColor Color, double Opacity);
    private sealed record SampleResult(SampleRequest Target, Backdrop? Frame, Backdrop? Readout);

    private bool ShowingAppCommands => helpWindow?.IsVisible == true || aboutWindow?.IsVisible == true
        || rulers.Any(ruler => ruler.MenuOpen);

    private async Task SampleContrastAsync()
    {
        ContrastMode mode = Settings.Contrast;
        if (quitting || captureInProgress || !RulerOptions.UsesCapture(mode) || ShowingAppCommands) return;
        SampleRequest[] requests = rulers.Where(ruler => ruler.IsVisible && ruler.WindowState != WindowState.Minimized)
            .Select(ruler => new SampleRequest(ruler, ruler.Frame, ruler.Readout?.Frame ?? default,
                ruler.RulerColor, ruler.RulerOpacity))
            .Where(request => !request.Frame.IsEmpty).ToArray();
        if (requests.Length == 0) return;

        captureInProgress = true;
        try
        {
            PixelRect[] displays = DisplayAreas;
            PixelRect[] foreground = requests.SelectMany(request => request.Ruler.CaptureExclusions(request.Frame))
                .Concat(requests.Where(request => !request.Hud.IsEmpty).Select(request => request.Hud.Inflate(1))).ToArray();
            SampleResult[] results = await Task.Run(() => requests.Select(request => new SampleResult(request,
                CaptureBackdrop(request.Frame, displays, foreground),
                mode == ContrastMode.LocalAutomatic && !request.Hud.IsEmpty
                    ? CaptureBackdrop(request.Hud.Inflate(6), displays, foreground) : null)).ToArray());
            if (quitting || Settings.Contrast != mode || ShowingAppCommands) return;
            foreach (SampleResult result in results)
            {
                SampleRequest captured = result.Target;
                RulerWindow ruler = captured.Ruler;
                if (!rulers.Contains(ruler) || !ruler.IsVisible || ruler.WindowState == WindowState.Minimized
                    || ruler.MenuOpen || ruler.Frame != captured.Frame
                    || ruler.RulerColor != captured.Color || ruler.RulerOpacity != captured.Opacity) continue;
                Backdrop? hud = ruler.Readout?.Frame == captured.Hud ? result.Readout : null;
                ruler.ApplyContrast(result.Frame, hud);
            }
        }
        finally { captureInProgress = false; }
    }

    private static Backdrop? CaptureBackdrop(PixelRect frame, PixelRect[] displays, PixelRect[] foreground)
    {
        CapturedArea[] samples = ScreenSampler.Read(Backdrop.CaptureRegions(frame, displays));
        return samples.Length == 0 ? null : new Backdrop(samples, foreground);
    }

    private void SetContrast(ContrastMode mode)
    {
        Settings.Contrast = mode;
        if (!RulerOptions.UsesCapture(mode)) Settings.ManualContrast = mode;
        foreach (RulerWindow ruler in rulers) ruler.RefreshContrast();
        UpdateSampling();
    }

    private void RefreshDisplays() => DisplayAreas = Forms.Screen.AllScreens.Select(Desktop.Bounds).ToArray();

    private void DisplaySettingsChanged(object? sender, EventArgs e) => Dispatcher.BeginInvoke(() =>
    {
        if (quitting) return;
        RefreshDisplays();
        foreach (RulerWindow ruler in rulers) ruler.DisplayChanged();
        ScheduleReadouts();
    });

    public void ScheduleReadouts()
    {
        if (quitting || readoutsScheduled) return;
        readoutsScheduled = true;
        Dispatcher.BeginInvoke(DispatcherPriority.Background, () =>
        {
            readoutsScheduled = false;
            if (quitting) return;
            var counts = new Dictionary<string, int>(StringComparer.Ordinal);
            foreach (RulerWindow ruler in rulers)
            {
                ruler.UpdateReadout(!ruler.VisibleFrame.IsEmpty);
                if (ruler.Readout is not { } output) continue;
                Forms.Screen screen = Desktop.ScreenFor(ruler.Frame);
                int index = counts.GetValueOrDefault(screen.DeviceName);
                output.Move(Desktop.WorkArea(screen), index, ruler.Dpi / 96.0);
                counts[screen.DeviceName] = index + 1;
            }
        });
    }

    private RulerIcon EffectiveIcon => Settings.Icon == RulerIcon.FollowRulerColor
        ? RulerOptions.IconFor(activeRuler?.RulerColor ?? Settings.Color) : Settings.Icon;

    public void RefreshIcons()
    {
        RulerIcon icon = EffectiveIcon;
        BitmapFrame source = LoadIcon(icon);
        foreach (RulerWindow ruler in rulers)
            if (ruler.Icon != source) ruler.Icon = source;
        if (!trayIcons.TryGetValue(icon, out System.Drawing.Icon? trayIcon))
        {
            using var stream = GetResourceStream(IconUri(icon))!.Stream;
            using var file = new System.Drawing.Icon(stream, 32, 32);
            trayIcons.Add(icon, trayIcon = (System.Drawing.Icon)file.Clone());
        }
        if (tray.Icon != trayIcon) tray.Icon = trayIcon;
    }

    private static Uri IconUri(RulerIcon icon) => new($"pack://application:,,,/Resources/{icon}.ico");

    private BitmapFrame LoadIcon(RulerIcon icon)
    {
        if (icons.TryGetValue(icon, out BitmapFrame? frame)) return frame;
        using var stream = GetResourceStream(IconUri(icon))!.Stream;
        frame = BitmapFrame.Create(stream, BitmapCreateOptions.None, BitmapCacheOption.OnLoad);
        frame.Freeze();
        icons.Add(icon, frame);
        return frame;
    }

    public void PopulateMenu(ContextMenu menu, RulerWindow ruler)
    {
        menu.Items.Clear();
        menu.Items.Add(Command("New Ruler", () => NewRuler(ruler), shortcut: "Ctrl+N"));
        menu.Items.Add(new Separator());
        menu.Items.Add(Command(ruler.FillsScreen ? "Exit Full Screen" : "Full Screen", ruler.ToggleFullScreen, shortcut: ruler.FillsScreen ? "Esc" : "Ctrl+Alt+F"));
        menu.Items.Add(Command("Keep On Top", () => ruler.Topmost = !ruler.Topmost, selected: ruler.Topmost));

        var opacity = new MenuItem { Header = $"Opacity {ruler.OpacityPercent}%" };
        foreach (int percent in RulerOptions.OpacityPresets)
            opacity.Items.Add(Command($"{percent}%", () => ruler.SetOpacity(percent / 100.0), selected: percent == ruler.OpacityPercent));
        opacity.Items.Add(new Separator());
        opacity.Items.Add(Command("Reset to Default (40%)", () => ruler.SetOpacity(RulerOptions.DefaultOpacity)));
        menu.Items.Add(opacity);

        var colors = new MenuItem { Header = "Color" };
        foreach (RulerColor color in Enum.GetValues<RulerColor>())
        {
            MenuItem item = Command(color.ToString(), () => ruler.SetRulerColor(color), selected: ruler.RulerColor == color);
            Rgb fill = RulerOptions.Fill(color);
            if (!item.IsChecked)
                item.Icon = new Ellipse { Width = 12, Height = 12, Fill = new SolidColorBrush(Color.FromRgb(fill.Red, fill.Green, fill.Blue)) };
            colors.Items.Add(item);
        }
        menu.Items.Add(colors);

        var contrast = new MenuItem { Header = "Tick Contrast" };
        foreach (ContrastMode mode in Enum.GetValues<ContrastMode>())
        {
            bool noSample = Settings.Contrast == mode && RulerOptions.UsesCapture(mode) && !ruler.UsesAutomaticContrast;
            string title = RulerOptions.Title(mode) + (noSample ? " (no screen sample)" : "");
            ContrastMode current = ruler.UsesAutomaticContrast ? Settings.Contrast : Settings.ManualContrast;
            contrast.Items.Add(Command(title, () => SetContrast(mode), selected: current == mode));
        }
        menu.Items.Add(contrast);

        var style = new MenuItem { Header = "Tick Style" };
        foreach (TickStyle mode in Enum.GetValues<TickStyle>())
            style.Items.Add(Command(mode.ToString(), () =>
            {
                Settings.TickStyle = mode;
                foreach (RulerWindow window in rulers) window.GeometryChanged();
            }, selected: Settings.TickStyle == mode));
        menu.Items.Add(style);

        var presets = new MenuItem { Header = "Presets (DIP)" };
        foreach (var preset in RulerOptions.SizePresets)
            presets.Items.Add(Command(preset.Label, () => ruler.ApplyPreset(preset.Width, preset.Height)));
        menu.Items.Add(presets);

        var copy = new MenuItem { Header = "Copy" };
        copy.Items.Add(Command("Width (DIP)", () => ruler.CopyDimension(width: true, pixels: false)));
        copy.Items.Add(Command("Height (DIP)", () => ruler.CopyDimension(width: false, pixels: false)));
        copy.Items.Add(Command("Width (px)", () => ruler.CopyDimension(width: true, pixels: true)));
        copy.Items.Add(Command("Height (px)", () => ruler.CopyDimension(width: false, pixels: true)));
        menu.Items.Add(copy);

        var icon = new MenuItem { Header = "Window Icon" };
        foreach (RulerIcon variant in Enum.GetValues<RulerIcon>())
            icon.Items.Add(Command(RulerOptions.Title(variant), () => { Settings.Icon = variant; RefreshIcons(); }, selected: Settings.Icon == variant));
        menu.Items.Add(icon);

        menu.Items.Add(new Separator());
        menu.Items.Add(Command("PixelWindow Help", ShowHelp));
        menu.Items.Add(Command("About PixelWindow", ShowAbout));
        menu.Items.Add(Command("Close Ruler", ruler.Close, shortcut: "Ctrl+W"));
        menu.Items.Add(Command("Quit PixelWindow", Quit, shortcut: "Ctrl+Q"));
    }

    private void ShowHelp()
    {
        if (helpWindow is null)
        {
            helpWindow = HelpWindow.Create(LoadIcon(EffectiveIcon));
            helpWindow.Closed += (_, _) => helpWindow = null;
            helpWindow.Show();
        }
        helpWindow.Activate();
    }

    private void ShowAbout()
    {
        if (aboutWindow is null)
        {
            aboutWindow = HelpWindow.CreateAbout(LoadIcon(EffectiveIcon));
            aboutWindow.Closed += (_, _) => aboutWindow = null;
            aboutWindow.Show();
        }
        aboutWindow.Activate();
    }

    private static MenuItem Command(string title, Action action, bool selected = false, string? shortcut = null)
    {
        var item = new MenuItem { Header = title, IsChecked = selected, InputGestureText = shortcut ?? "" };
        item.Click += (_, _) => action();
        return item;
    }
}
