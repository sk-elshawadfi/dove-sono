using System.Text.Json;
using Microsoft.Win32;

namespace DoveSono;

/// User settings, kept in %APPDATA%\DoveSono\settings.json.
public sealed class Settings
{
    public static readonly string Dir = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "DoveSono");
    static string FilePath => Path.Combine(Dir, "settings.json");

    public bool LockAfterChoice { get; set; } = true;
    public bool ReturnOnUnlock { get; set; } = true;
    public string DisplayName { get; set; } = "";
    public string LastCustom { get; set; } = "";
    public Status? Away { get; set; }
    public DateTime? AwaySince { get; set; }

    public static Settings Load()
    {
        try
        {
            if (File.Exists(FilePath))
                return JsonSerializer.Deserialize<Settings>(File.ReadAllText(FilePath), Presets.Json) ?? new Settings();
        }
        catch { /* unreadable file: start with defaults */ }
        return new Settings();
    }

    public void Save()
    {
        Directory.CreateDirectory(Dir);
        File.WriteAllText(FilePath, JsonSerializer.Serialize(this, Presets.Json));
    }

    // Start at login: HKCU\...\Run (no admin rights needed).
    const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    const string RunName = "DoveSono";

    public static bool StartAtLogin
    {
        get
        {
            using var k = Registry.CurrentUser.OpenSubKey(RunKey);
            return k?.GetValue(RunName) is string;
        }
        set
        {
            using var k = Registry.CurrentUser.CreateSubKey(RunKey);
            if (value) k.SetValue(RunName, $"\"{Environment.ProcessPath}\"");
            else k.DeleteValue(RunName, throwOnMissingValue: false);
        }
    }
}
