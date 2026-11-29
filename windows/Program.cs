// Dove Sono for Windows: tray app that shows where you are on the lock screen.
//
// Pick a status from the tray icon. The app draws a picture with the status
// ("In magazzino, dalle 10:32"), sets it as the lock-screen image, keeps the
// display on and locks the PC. On unlock it puts the old lock-screen image back.
//
// CLI (for testing): DoveSono.exe --render <preset#|text> <out.png> [width height]
//                    DoveSono.exe --apply <preset#|text>   (no lock)
//                    DoveSono.exe --restore

using System.Drawing.Imaging;

namespace DoveSono;

static class Program
{
    [STAThread]
    static int Main(string[] args)
    {
        ApplicationConfiguration.Initialize();

        if (args.Length >= 3 && args[0] == "--render")
        {
            int w = 1920, h = 1080;
            if (args.Length >= 5 && int.TryParse(args[3], out var aw) && int.TryParse(args[4], out var ah))
                (w, h) = (aw, ah);
            else if (Screen.PrimaryScreen is { } s)
                (w, h) = (s.Bounds.Width, s.Bounds.Height);
            using var bmp = Renderer.Render(Presets.FromArg(args[1]), DateTime.Now, w, h, Settings.Load().DisplayName);
            bmp.Save(args[2], ImageFormat.Png);
            return 0;
        }
        if (args.Length >= 2 && args[0] == "--apply")
        {
            LockScreenImage.Apply(Presets.FromArg(args[1]), DateTime.Now, Settings.Load().DisplayName)
                .GetAwaiter().GetResult();
            return 0;
        }
        if (args.Length >= 1 && args[0] == "--restore")
        {
            LockScreenImage.Restore().GetAwaiter().GetResult();
            return 0;
        }

        using var single = new Mutex(true, @"Local\DoveSono.SingleInstance", out bool first);
        if (!first) return 0;
        Application.Run(new TrayApp());
        return 0;
    }
}
