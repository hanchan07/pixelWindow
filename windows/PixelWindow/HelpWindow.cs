using System.Reflection;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace PixelWindow;

internal static class HelpWindow
{
    public static Window Create(ImageSource icon)
    {
        var body = new StackPanel { Margin = new Thickness(24, 20, 24, 22) };
        AddSection(body, "Move and resize",
            ("Move", "Drag inside a ruler or press the arrow keys to move one unit."),
            ("Resize", "Drag an edge or corner, or use Alt with the arrow keys."),
            ("Expand one edge", "Hold Ctrl and press an arrow key to expand in that direction with the opposite edge fixed."),
            ("Larger steps", "Add Shift to move, resize, or expand five units at a time."),
            ("Full Screen", "Press Ctrl+Alt+F to fill the current display. Press Esc to restore the previous frame."));
        AddSection(body, "Tick Contrast",
            ("Two-Tone", "Alternates black and white pixels along ticks and borders and uses black text. Ticks can look speckled on standard-density displays. Choose another mode for solid strokes."),
            ("Automatic", "Switches ticks, borders, and text together based on the brightness behind the ruler."),
            ("Automatic (Local)", "Switches marks and letters independently when the ruler spans light and dark areas."),
            ("Light", "Solid white ticks, borders, and text for dark backgrounds."),
            ("Dark", "Solid black ticks, borders, and text for light backgrounds."),
            ("Screen sampling", "Both Automatic modes read color behind visible rulers. Samples stay in memory. If capture is unavailable, the ruler uses your last manual contrast setting."));
        AddSection(body, "Customize the ruler",
            ("Opacity", "Scroll over a ruler, pick a preset, or reset to 40%. The menu shows the current percentage."),
            ("Color and icon", "Choose from six colors, including Classic purple. The window and notification-area icon can follow the active ruler."),
            ("Keep On Top", "Keep the selected ruler above ordinary windows."),
            ("Tick Style", "Classic makes all ticks between numbered marks the same length."));
        AddSection(body, "Measure and copy",
            ("Units", "At 100% display scaling, the readout shows physical pixels (px). At other scales, it shows both device-independent pixels (DIP) and physical pixels. Ticks and presets use DIP."),
            ("Presets", "Choose a size from Presets (DIP), including widescreen sizes from 480p through 4K UHD."),
            ("Copy", "Copy the ruler’s width or height in either unit."));
        AddSection(body, "Manage rulers",
            ("Commands", "Right-click a ruler or use the PixelWindow icon in the notification area. Shift+F10 opens the menu from the keyboard."),
            ("Duplicate or close", "Use Ctrl+N to duplicate. Double-click a ruler or press Ctrl+W to close it."),
            ("Reopen", "Use Ctrl+Q to quit. The rulers you leave open return with their saved position, dimensions, and appearance."));

        return new Window
        {
            Title = "PixelWindow Help", Icon = icon, Width = 540, Height = 590, MinWidth = 360, MinHeight = 290,
            WindowStartupLocation = WindowStartupLocation.CenterScreen,
            Content = new ScrollViewer { Content = body, VerticalScrollBarVisibility = ScrollBarVisibility.Auto },
        };
    }

    public static Window CreateAbout(ImageSource icon)
    {
        string version = Assembly.GetExecutingAssembly().GetName().Version?.ToString(3) ?? "2.1.1";
        var body = new StackPanel { Margin = new Thickness(28) };
        body.Children.Add(new Image { Source = icon, Width = 64, Height = 64 });
        body.Children.Add(new TextBlock { Text = "PixelWindow", TextAlignment = TextAlignment.Center, FontWeight = FontWeights.SemiBold, FontSize = 19, Margin = new Thickness(0, 10, 0, 4) });
        body.Children.Add(new TextBlock { Text = $"Version {version}\nNative Windows ruler\nOriginal app by Christian Cantrell", TextAlignment = TextAlignment.Center, LineHeight = 21 });
        return new Window
        {
            Title = "About PixelWindow", Icon = icon, Width = 315, SizeToContent = SizeToContent.Height,
            ResizeMode = ResizeMode.NoResize, WindowStartupLocation = WindowStartupLocation.CenterScreen, Content = body,
        };
    }

    private static void AddSection(StackPanel body, string heading, params (string Label, string Text)[] bullets)
    {
        body.Children.Add(new TextBlock { Text = heading, FontSize = 16, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 12, 0, 8) });
        foreach (var bullet in bullets)
        {
            var row = new Grid { Margin = new Thickness(0, 0, 0, 7) };
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(16) });
            row.ColumnDefinitions.Add(new ColumnDefinition());
            row.Children.Add(new TextBlock { Text = "•" });
            var text = new TextBlock { TextWrapping = TextWrapping.Wrap, FontSize = 13, LineHeight = 19 };
            text.Inlines.Add(new System.Windows.Documents.Bold(new System.Windows.Documents.Run(bullet.Label)));
            text.Inlines.Add(new System.Windows.Documents.Run("  " + bullet.Text));
            Grid.SetColumn(text, 1);
            row.Children.Add(text);
            body.Children.Add(row);
        }
    }
}
