using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using Windows.Storage;
using Windows.System.UserProfile;

namespace DoveSono;

/// On Windows the desktop background is NOT shown on the lock screen, so the
/// status picture is set as the lock-screen image, and the old one is put back
/// afterwards. All awaits use ConfigureAwait(false) so callers may block on
/// these tasks from the UI thread (on exit) without a deadlock.
public static class LockScreenImage
{
    static string Dir => Settings.Dir;
    const string OriginalPrefix = "original-lockscreen";
    const string DefaultWindowsImage = @"C:\Windows\Web\Screen\img100.jpg";

    static string? OriginalPath =>
        Directory.Exists(Dir) ? Directory.GetFiles(Dir, OriginalPrefix + ".*").FirstOrDefault() : null;

    /// True while one of our pictures is (or may be) on the lock screen.
    public static bool HasSavedOriginal => OriginalPath != null;

    public static async Task Apply(Status status, DateTime since, string displayName)
    {
        Directory.CreateDirectory(Dir);
        await SaveOriginal().ConfigureAwait(false);

        var b = Screen.PrimaryScreen?.Bounds ?? new Rectangle(0, 0, 1920, 1080);
        // A new file name each time: Windows caches lock-screen images by name.
        var path = Path.Combine(Dir, $"status-{DateTimeOffset.Now.ToUnixTimeSeconds()}.png");
        using (var bmp = Renderer.Render(status, since, b.Width, b.Height, displayName))
            bmp.Save(path, ImageFormat.Png);

        var file = await StorageFile.GetFileFromPathAsync(path).AsTask().ConfigureAwait(false);
        await LockScreen.SetImageFileAsync(file).AsTask().ConfigureAwait(false);
        RemoveOurFiles(keep: Path.GetFileName(path));
    }

    public static async Task Restore()
    {
        var original = OriginalPath;
        var path = original ?? (File.Exists(DefaultWindowsImage) ? DefaultWindowsImage : null);
        if (path != null)
        {
            try
            {
                var file = await StorageFile.GetFileFromPathAsync(path).AsTask().ConfigureAwait(false);
                await LockScreen.SetImageFileAsync(file).AsTask().ConfigureAwait(false);
            }
            catch { /* keep going: still clean up our files */ }
        }
        // Windows copies the image into its own store, so our files can go.
        await Task.Delay(1500).ConfigureAwait(false);
        if (original != null) TryDelete(original);
        RemoveOurFiles(keep: null);
    }

    /// Keep a copy of the current lock-screen image, unless one is already kept
    /// (then the current image is one of ours).
    static async Task SaveOriginal()
    {
        if (HasSavedOriginal) return;
        try
        {
            using var ras = LockScreen.GetImageStream();
            if (ras == null) return;
            using var src = ras.AsStreamForRead();
            using var mem = new MemoryStream();
            await src.CopyToAsync(mem).ConfigureAwait(false);
            var bytes = mem.ToArray();
            if (bytes.Length < 4) return;
            var ext = bytes[0] == 0x89 && bytes[1] == 0x50 ? ".png"
                    : bytes[0] == 0xFF && bytes[1] == 0xD8 ? ".jpg"
                    : bytes[0] == 0x42 && bytes[1] == 0x4D ? ".bmp"
                    : ".jpg";
            await File.WriteAllBytesAsync(Path.Combine(Dir, OriginalPrefix + ext), bytes).ConfigureAwait(false);
        }
        catch { /* e.g. Windows Spotlight: nothing to keep, Restore falls back to the Windows default */ }
    }

    static void RemoveOurFiles(string? keep)
    {
        if (!Directory.Exists(Dir)) return;
        foreach (var f in Directory.GetFiles(Dir, "status-*.png"))
            if (Path.GetFileName(f) != keep) TryDelete(f);
    }

    static void TryDelete(string path)
    {
        try { File.Delete(path); } catch { /* still in use: next run cleans it */ }
    }
}

/// Keeps the display on while the status is shown, and locks the PC.
public static class Power
{
    [DllImport("kernel32.dll")] static extern uint SetThreadExecutionState(uint flags);
    [DllImport("user32.dll")] static extern bool LockWorkStation();

    const uint ES_CONTINUOUS = 0x80000000, ES_SYSTEM_REQUIRED = 0x1, ES_DISPLAY_REQUIRED = 0x2;

    /// Must be called from the UI thread (the request belongs to the thread).
    public static void KeepDisplayAwake(bool on) =>
        SetThreadExecutionState(on ? ES_CONTINUOUS | ES_DISPLAY_REQUIRED | ES_SYSTEM_REQUIRED : ES_CONTINUOUS);

    public static void Lock() => LockWorkStation();
}
