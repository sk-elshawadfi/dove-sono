using System.Drawing.Drawing2D;
using System.Drawing.Text;
using Svg;

namespace DoveSono;

/// Draws one lock-screen picture: flat background, cartoon on the left,
/// title + joke + "dalle HH:mm" on the right. Same layout as the Mac app.
public static class Renderer
{
    public static Bitmap Render(Status status, DateTime since, int W, int H, string displayName)
    {
        var bmp = new Bitmap(W, H);
        using var g = Graphics.FromImage(bmp);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
        g.PixelOffsetMode = PixelOffsetMode.HighQuality;
        g.TextRenderingHint = TextRenderingHint.AntiAlias;
        g.Clear(status.Color);

        // Layout in "units": scene 150 + gap 12 + text column 170, 150 high.
        float k = Math.Min(0.50f * H / 150, 0.90f * W / 332);
        float blockW = 332 * k, blockH = 150 * k;
        float x0 = (W - blockW) / 2;
        float cy = H * 0.50f;

        using var scene = Scene(status.Scene, (int)Math.Round(150 * k));
        if (scene != null) g.DrawImage(scene, x0, cy - blockH / 2, 150 * k, 150 * k);
        float textX = scene == null ? x0 : x0 + 162 * k;
        float colW = scene == null ? blockW : 170 * k;

        using var format = new StringFormat(StringFormat.GenericTypographic)
        {
            Trimming = StringTrimming.None,
            FormatFlags = StringFormatFlags.NoClip,
        };
        float Height(string s, Font f) => g.MeasureString(s, f, (int)colW, format).Height;

        // Title: shrink until every word fits the column and it takes at most 2 lines.
        var titleFamily = Family("Segoe UI Black", "Segoe UI", "Arial");
        var titleStyle = titleFamily.Name == "Segoe UI Black" ? FontStyle.Regular : FontStyle.Bold;
        float tSize = 20 * k;
        Font title = new(titleFamily, tSize, titleStyle, GraphicsUnit.Pixel);
        while (tSize > 8 * k)
        {
            title.Dispose();
            title = new Font(titleFamily, tSize, titleStyle, GraphicsUnit.Pixel);
            float widest = status.Title.Split(' ', StringSplitOptions.RemoveEmptyEntries)
                .Select(w => g.MeasureString(w, title, int.MaxValue, format).Width)
                .DefaultIfEmpty(0).Max();
            if (widest <= colW && Height(status.Title, title) <= tSize * 2.6f) break;
            tSize *= 0.92f;
        }

        var parts = new List<(string Text, Font Font, Color Color, float Gap, bool Shadow)>
        {
            (status.Title, title, Color.White, 0, true),
        };
        if (!string.IsNullOrEmpty(status.Joke))
            parts.Add((status.Joke, new Font(Family("Segoe UI", "Arial"), 11.5f * k, FontStyle.Regular, GraphicsUnit.Pixel),
                       status.Light, 7 * k, false));
        var sub = $"dalle {since:HH:mm}";
        var name = displayName.Trim();
        if (name.Length > 0) sub = $"{name} · {sub}";
        parts.Add((sub, new Font(Family("Segoe UI Semibold", "Segoe UI", "Arial"), 11.5f * k, FontStyle.Regular, GraphicsUnit.Pixel),
                   status.Accent, 12 * k, false));

        float total = parts.Sum(p => Height(p.Text, p.Font) + p.Gap);
        float top = cy - total / 2;
        foreach (var p in parts)
        {
            top += p.Gap;
            float h = Height(p.Text, p.Font);
            if (p.Shadow)
            {
                using var sh = new SolidBrush(Color.FromArgb(70, 0, 0, 0));
                g.DrawString(p.Text, p.Font, sh, new RectangleF(textX, top + p.Font.Size * 0.04f, colW, h + 4), format);
            }
            using var brush = new SolidBrush(p.Color);
            g.DrawString(p.Text, p.Font, brush, new RectangleF(textX, top, colW, h + 4), format);
            top += h;
        }
        foreach (var p in parts) p.Font.Dispose();
        return bmp;
    }

    static Bitmap? Scene(string? name, int size)
    {
        if (string.IsNullOrEmpty(name) || size <= 0) return null;
        using var s = Presets.Resource($"scenes.{name}.svg");
        if (s == null) return null;
        try
        {
            var doc = SvgDocument.Open<SvgDocument>(s);
            return doc.Draw(size, size);
        }
        catch { return null; }
    }

    static FontFamily Family(params string[] names)
    {
        using var installed = new InstalledFontCollection();
        foreach (var n in names)
            if (installed.Families.Any(f => f.Name.Equals(n, StringComparison.OrdinalIgnoreCase)))
                return new FontFamily(n);
        return FontFamily.GenericSansSerif;
    }
}
