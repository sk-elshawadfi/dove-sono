# Dove Sono

Shows colleagues where you are while your computer is locked. Runs on **macOS** (menu bar app)
and **Windows** (tray app).

Pick a status from the icon (In magazzino, In ufficio, In pausa, Pausa sigaretta, Pausa pranzo,
In riunione, Torno subito, In preghiera, or your own text). The app:

1. draws a picture with the status, a cartoon, a short joke and the time ("dalle 10:32"),
2. puts it on the lock screen
   - macOS: as the desktop background on every screen (macOS shows it on the lock screen),
   - Windows: as the lock-screen image,
3. keeps the display awake, so the message stays visible,
4. locks the computer.

When you unlock, it puts your previous background / lock-screen image back and returns to "disponibile".

## Install

Download the latest files from the [Releases](../../releases) page.

### macOS (13 Ventura or later, Apple Silicon and Intel)

1. Download `DoveSono-mac.zip`, unzip it, move **Dove Sono.app** to `Applications`.
2. The app is not notarized: the first time, right-click it → **Open** → **Open**.
   If macOS says it is damaged, run `xattr -dr com.apple.quarantine "/Applications/Dove Sono.app"`.
3. A pin appears in the menu bar. Turn on **Avvia al login** to start it with the Mac.

### Windows (10 / 11, 64-bit)

1. Download `DoveSono.exe` and put it in a folder of your own, e.g. `%LOCALAPPDATA%\DoveSono\`.
2. Run it. SmartScreen warns about an unknown publisher: **Ulteriori informazioni → Esegui comunque**.
3. A pin appears in the tray (next to the clock; it may be hidden under the `^` arrow).
   Turn on **Avvia al login** to start it with Windows.

No .NET install is needed: the exe is self-contained.

## Screens

Each status has its own cartoon (`shared/scenes/<name>.svg`), a flat background colour,
the title, a short Italian joke and "dalle HH:mm":

| Status | Scene | Joke |
|---|---|---|
| In magazzino | box tower, hard hat peeking out | Disperso tra i bancali. Se non torno, mandate il muletto. |
| In ufficio | figure rushing to the "uff. 2" door | Sono in un altro ufficio. Sì, ne esistono altri. |
| In pausa | coffee cup charging at 80% | Ricarica in corso… Non staccare la spina. |
| Pausa sigaretta | figure by the "fuori" door, smoke says "brb" | Fuori a prendere aria. Aria… più o meno. |
| Pausa pranzo | spaghetti mountain and fork | La pasta non aspetta. Voi sì. Grazie. |
| In riunione | "sinergia!", "allineiamoci", one asleep | Questa riunione poteva essere una mail. |
| Torno subito* | running turtle in a sweatband | *subito all'italiana. |
| In preghiera | figure on a prayer mat, thinking "€€€", IBAN sheet on the mat | Dio, vorrei soldi. IBAN in allegato. Amen. |
| Altro (your text) | map pin in sunglasses | Sono da qualche parte. Fidati. |

Statuses, jokes and colours are in **`shared/presets.json`**, used by both apps. To change a cartoon,
edit its SVG (viewBox `8 18 150 150`).

## Menu options

- **Blocca lo schermo dopo la scelta** (on by default): lock right after picking a status.
- **Torna disponibile allo sblocco** (on by default): restore the picture when you unlock.
- **Nome sullo schermo…**: optional name shown under the status.
- **Avvia al login**: start the app at login.
- **Sono tornato**: restore by hand.

Quitting the app while a status is shown restores the picture.

## Repository layout

```
shared/presets.json      statuses, jokes, colours (both apps)
shared/scenes/*.svg      cartoons (both apps)
mac/                     Swift menu bar app (Sources/main.swift, build.sh)
windows/                 C# .NET 8 WinForms tray app (build.ps1)
.github/workflows/       CI: builds both; a v* tag publishes a Release
```

## Build from source

macOS (Xcode command line tools, no Xcode project):

```bash
./mac/build.sh --install          # builds a universal app and copies it to ~/Applications
open "$HOME/Applications/Dove Sono.app"
```

Windows (.NET 8 SDK: `winget install Microsoft.DotNet.SDK.8`):

```powershell
./windows/build.ps1               # writes windows/dist/DoveSono.exe
```

### Test from the command line

Both apps take the same arguments:

```bash
DoveSono --render 0 test.png [width height]   # draw preset 0 to a file
DoveSono --apply 2                             # show preset 2, no lock
DoveSono --restore                             # put the old picture back
```

On macOS the binary is `mac/build/Dove Sono.app/Contents/MacOS/DoveSono`; on Windows `DoveSono.exe`.

## Release

```bash
git tag v1.1.0
git push origin v1.1.0
```

GitHub Actions builds `DoveSono-mac.zip` and `DoveSono.exe` and attaches them to the Release.

## Notes

**macOS**
- Generated pictures: `~/Library/Application Support/DoveSono/` (deleted on restore).
  Settings: `defaults read it.hydrotrade.dovesono`.
- Only the active Space's background changes when you use several Spaces.
- Locking uses the private `SACLockScreenImmediate` call; if it is missing, it falls back to
  Ctrl-Cmd-Q through System Events (needs Accessibility permission).

**Windows**
- Settings and pictures: `%APPDATA%\DoveSono\`. The previous lock-screen image is kept there as
  `original-lockscreen.*` until you are back.
- With **Windows Spotlight** on the lock screen there is no image to save; on return the app sets the
  Windows default picture. Choose Spotlight again in Settings → Personalization → Lock screen if you want it.
- On PCs managed by Intune or Group Policy, the lock-screen image can be locked by a policy; the app
  then shows an error and does not lock.
- Windows turns the display off on the lock screen after about 1 minute. To keep the status visible
  longer, an administrator can run:

  ```powershell
  powercfg /attributes SUB_VIDEO 8EC4B3A5-6868-48c2-BE75-4F3044BE88A7 -ATTRIB_HIDE
  powercfg /setacvalueindex SCHEME_CURRENT SUB_VIDEO VIDEOCONLOCK 1800
  powercfg /setactive SCHEME_CURRENT
  ```
