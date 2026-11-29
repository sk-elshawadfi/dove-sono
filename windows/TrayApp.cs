using System.Drawing.Drawing2D;
using System.Reflection;
using Microsoft.Win32;

namespace DoveSono;

/// Tray icon + menu: the Windows twin of the Mac menu bar app.
public sealed class TrayApp : ApplicationContext
{
    readonly NotifyIcon icon;
    readonly ContextMenuStrip menu = new();
    readonly SynchronizationContext ui;
    readonly Icon idleIcon = MakeIcon(Color.FromArgb(0x72, 0x24, 0x3E));
    readonly Icon awayIcon = MakeIcon(Color.FromArgb(0xE2, 0x4B, 0x4A));
    Settings settings = Settings.Load();
    bool busy;

    public TrayApp()
    {
        // The ContextMenuStrip (a Control) installs the WinForms SynchronizationContext.
        ui = SynchronizationContext.Current ?? new WindowsFormsSynchronizationContext();
        menu.Opening += (_, _) => BuildMenu();
        icon = new NotifyIcon { ContextMenuStrip = menu, Visible = true };
        icon.MouseUp += (_, e) =>
        {
            if (e.Button != MouseButtons.Left) return;
            // Open the same menu on left click.
            typeof(NotifyIcon).GetMethod("ShowContextMenu", BindingFlags.Instance | BindingFlags.NonPublic)
                ?.Invoke(icon, null);
        };

        SystemEvents.SessionSwitch += OnSessionSwitch;
        Application.ApplicationExit += OnExit;

        // After a restart or crash: you are at the PC again, so clear the status.
        if (settings.Away != null || LockScreenImage.HasSavedOriginal) _ = SetAvailable();
        UpdateIcon();
    }

    // MARK: Actions

    async Task SetAway(Status status)
    {
        if (busy) return;
        busy = true;
        try
        {
            var since = DateTime.Now;
            try
            {
                await LockScreenImage.Apply(status, since, settings.DisplayName);
            }
            catch (Exception ex)
            {
                Alert("Impossibile cambiare la schermata di blocco",
                      ex.Message + "\n\nSe il PC è gestito dall'azienda, l'immagine di blocco può essere bloccata da una policy.");
                return;
            }
            settings.Away = status;
            settings.AwaySince = since;
            settings.Save();
            Power.KeepDisplayAwake(true);
            UpdateIcon();
            if (settings.LockAfterChoice)
            {
                // Let Windows pick up the new picture before locking.
                await Task.Delay(1500);
                Power.Lock();
            }
        }
        finally { busy = false; }
    }

    async Task SetAvailable()
    {
        settings.Away = null;
        settings.AwaySince = null;
        settings.Save();
        Power.KeepDisplayAwake(false);
        UpdateIcon();
        await LockScreenImage.Restore();
    }

    void OnSessionSwitch(object? sender, SessionSwitchEventArgs e)
    {
        if (e.Reason != SessionSwitchReason.SessionUnlock) return;
        ui.Post(_ =>
        {
            if (settings.ReturnOnUnlock && settings.Away != null) _ = SetAvailable();
        }, null);
    }

    void OnExit(object? sender, EventArgs e)
    {
        SystemEvents.SessionSwitch -= OnSessionSwitch;
        if (settings.Away != null)
        {
            settings.Away = null;
            settings.AwaySince = null;
            settings.Save();
            try { LockScreenImage.Restore().GetAwaiter().GetResult(); } catch { }
        }
        Power.KeepDisplayAwake(false);
        icon.Visible = false;
        icon.Dispose();
    }

    void PickCustom()
    {
        var text = InputDialog.Ask("Dove sei?", "Il testo appare grande sulla schermata di blocco.",
                                   settings.LastCustom, "Es. Dal cliente, torno alle 15", "Mostra");
        if (string.IsNullOrWhiteSpace(text)) return;
        settings.LastCustom = text.Trim();
        settings.Save();
        _ = SetAway(Presets.Custom(text.Trim()));
    }

    void EditName()
    {
        var text = InputDialog.Ask("Nome sullo schermo", "Appare sotto lo stato. Lascia vuoto per non mostrarlo.",
                                   settings.DisplayName, "", "Salva");
        if (text == null) return;
        settings.DisplayName = text.Trim();
        settings.Save();
        if (settings.Away is { } s)
            _ = LockScreenImage.Apply(s, settings.AwaySince ?? DateTime.Now, settings.DisplayName);
    }

    // MARK: UI

    void UpdateIcon()
    {
        icon.Icon = settings.Away != null ? awayIcon : idleIcon;
        var tip = settings.Away is { } s ? $"Dove Sono: {s.Text}" : "Dove Sono: disponibile";
        icon.Text = tip.Length > 63 ? tip[..63] : tip;
    }

    void BuildMenu()
    {
        menu.Items.Clear();
        var header = settings.Away is { } a
            ? $"Ora: {a.Text}, dalle {settings.AwaySince ?? DateTime.Now:HH:mm}"
            : "Ora: disponibile";
        menu.Items.Add(new ToolStripMenuItem(header) { Enabled = false });
        menu.Items.Add(new ToolStripSeparator());

        foreach (var p in Presets.All)
        {
            var status = p;
            menu.Items.Add(new ToolStripMenuItem($"{p.Emoji}  {p.Text}", null, (_, _) => _ = SetAway(status))
            {
                Checked = settings.Away == p,
            });
        }
        menu.Items.Add(new ToolStripMenuItem("📍  Altro…", null, (_, _) => PickCustom()));
        menu.Items.Add(new ToolStripSeparator());

        menu.Items.Add(new ToolStripMenuItem("✅  Sono tornato", null, (_, _) => _ = SetAvailable())
        {
            Enabled = settings.Away != null,
        });
        menu.Items.Add(new ToolStripSeparator());

        menu.Items.Add(new ToolStripMenuItem("Blocca lo schermo dopo la scelta", null, (_, _) =>
        {
            settings.LockAfterChoice = !settings.LockAfterChoice; settings.Save();
        }) { Checked = settings.LockAfterChoice });
        menu.Items.Add(new ToolStripMenuItem("Torna disponibile allo sblocco", null, (_, _) =>
        {
            settings.ReturnOnUnlock = !settings.ReturnOnUnlock; settings.Save();
        }) { Checked = settings.ReturnOnUnlock });
        menu.Items.Add(new ToolStripMenuItem("Nome sullo schermo…", null, (_, _) => EditName()));
        menu.Items.Add(new ToolStripMenuItem("Avvia al login", null, (_, _) =>
        {
            try { Settings.StartAtLogin = !Settings.StartAtLogin; }
            catch (Exception ex) { Alert("Avvio al login non riuscito", ex.Message); }
        }) { Checked = Settings.StartAtLogin });
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(new ToolStripMenuItem("Esci", null, (_, _) => Application.Exit()));
    }

    static void Alert(string title, string text) =>
        MessageBox.Show(text, title, MessageBoxButtons.OK, MessageBoxIcon.Warning);

    /// A map-pin icon drawn in code, so the repo needs no .ico file.
    static Icon MakeIcon(Color color)
    {
        using var bmp = new Bitmap(32, 32);
        using (var g = Graphics.FromImage(bmp))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            using var path = new GraphicsPath();
            path.AddArc(6, 2, 20, 20, 150, 240);
            path.AddLine(25, 17, 16, 30);
            path.AddLine(16, 30, 7, 17);
            path.CloseFigure();
            using var fill = new SolidBrush(color);
            using var pen = new Pen(Color.White, 2);
            g.FillPath(fill, path);
            g.DrawPath(pen, path);
            g.FillEllipse(Brushes.White, 12, 8, 8, 8);
        }
        return Icon.FromHandle(bmp.GetHicon());
    }
}

/// A small text prompt (WinForms has no built-in one).
static class InputDialog
{
    public static string? Ask(string title, string message, string value, string placeholder, string ok)
    {
        using var form = new Form
        {
            Text = title,
            FormBorderStyle = FormBorderStyle.FixedDialog,
            StartPosition = FormStartPosition.CenterScreen,
            MinimizeBox = false,
            MaximizeBox = false,
            ShowInTaskbar = true,
            TopMost = true,
            AutoScaleMode = AutoScaleMode.Dpi,
            ClientSize = new Size(380, 130),
        };
        var label = new Label { Text = message, Left = 12, Top = 12, Width = 356, Height = 34 };
        var box = new TextBox { Text = value, PlaceholderText = placeholder, Left = 12, Top = 50, Width = 356 };
        var okBtn = new Button { Text = ok, DialogResult = DialogResult.OK, Left = 192, Top = 88, Width = 84 };
        var cancel = new Button { Text = "Annulla", DialogResult = DialogResult.Cancel, Left = 284, Top = 88, Width = 84 };
        form.Controls.AddRange(new Control[] { label, box, okBtn, cancel });
        form.AcceptButton = okBtn;
        form.CancelButton = cancel;
        form.Shown += (_, _) => { form.Activate(); box.Focus(); box.SelectAll(); };
        return form.ShowDialog() == DialogResult.OK ? box.Text : null;
    }
}
