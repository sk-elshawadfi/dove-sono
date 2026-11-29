using System.Reflection;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace DoveSono;

/// One status: menu label, colours, cartoon and joke (see shared/presets.json).
public sealed record Status
{
    public string Emoji { get; init; } = "";
    public string Text { get; init; } = "";
    public string ColorHex { get; init; } = "444441";
    public string? Scene { get; init; }
    public string? Joke { get; init; }
    public string? LightHex { get; init; }
    public string? AccentHex { get; init; }
    public string? ScreenTitle { get; init; }

    [JsonIgnore] public string Title => ScreenTitle ?? Text;
    [JsonIgnore] public Color Color => Hex(ColorHex);
    [JsonIgnore] public Color Light => Hex(LightHex ?? "FFFFFF");
    [JsonIgnore] public Color Accent => Hex(AccentHex ?? "FFFFFF");

    static Color Hex(string hex)
    {
        var v = Convert.ToInt32(hex.TrimStart('#'), 16);
        return Color.FromArgb((v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF);
    }
}

public static class Presets
{
    public static readonly JsonSerializerOptions Json = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        WriteIndented = true,
    };

    sealed class PresetFile
    {
        public List<Status> Presets { get; set; } = new();
        public Status Custom { get; set; } = new() { Emoji = "📍", Text = "Altro", ColorHex = "72243E" };
    }

    static readonly PresetFile File = Load();

    static PresetFile Load()
    {
        using var s = Resource("presets.json");
        if (s == null) return new PresetFile();
        return JsonSerializer.Deserialize<PresetFile>(s, Json) ?? new PresetFile();
    }

    public static IReadOnlyList<Status> All => File.Presets;

    public static Status Custom(string text) => File.Custom with { Text = text, ScreenTitle = null };

    /// "3" → preset 3, anything else → a custom status with that text.
    public static Status FromArg(string arg) =>
        int.TryParse(arg, out var i) && i >= 0 && i < All.Count ? All[i] : Custom(arg);

    public static Stream? Resource(string name) =>
        Assembly.GetExecutingAssembly().GetManifestResourceStream(name);
}
