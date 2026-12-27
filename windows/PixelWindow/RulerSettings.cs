using System;
using System.Collections.Generic;
using System.IO;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace PixelWindow;

internal sealed record RulerPlacement(PixelRect Frame, int Dpi);

internal sealed record RulerSnapshot(RulerPlacement Placement, RulerColor Color, double Opacity,
    bool KeepOnTop, RulerPlacement? BeforeFullScreen);

internal sealed class RulerSettings
{
    public RulerColor Color { get; set; } = RulerColor.Orange;
    public TickStyle TickStyle { get; set; } = TickStyle.Standard;
    public RulerIcon Icon { get; set; } = RulerIcon.FollowRulerColor;
    public ContrastMode Contrast { get; set; } = ContrastMode.TwoTone;
    public ContrastMode ManualContrast { get; set; } = ContrastMode.TwoTone;
    public List<RulerSnapshot> Rulers { get; set; } = [];
    public int ActiveRuler { get; set; } = -1;
}

internal static class RulerSettingsStore
{
    private static readonly JsonSerializerOptions Json = new()
    {
        WriteIndented = true,
        IgnoreReadOnlyProperties = true,
        Converters = { new JsonStringEnumConverter() },
    };

    public static string FilePath => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "PixelWindow", "settings.json");

    public static RulerSettings Load(string path)
    {
        try
        {
            using FileStream file = File.OpenRead(path);
            if (file.Length > 1024 * 1024) return new();
            return JsonSerializer.Deserialize<RulerSettings>(file, Json) ?? new();
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or JsonException)
        {
            return new();
        }
    }

    public static void Save(string path, RulerSettings settings)
    {
        string temporary = path + ".tmp";
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            File.WriteAllText(temporary, JsonSerializer.Serialize(settings, Json));
            File.Move(temporary, path, overwrite: true);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
            // A failed write leaves the previous settings file available for the next launch.
        }
    }
}
