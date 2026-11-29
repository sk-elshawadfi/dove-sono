// Dove Sono — menu bar app that shows where you are on the lock screen.
//
// Pick a status from the menu bar. The app draws a picture with the status
// ("In magazzino, dalle 10:32"), sets it as the desktop background on every
// screen (macOS shows the desktop background on the lock screen), keeps the
// display awake and locks the Mac. On unlock it puts the old background back.
//
// CLI (for testing): DoveSono --render <preset#|text> <out.png> [width height]
//                    DoveSono --apply <preset#|text>   (no lock)
//                    DoveSono --restore

import Cocoa
import IOKit.pwr_mgt
import ServiceManagement

// MARK: - Status

struct Status: Codable, Equatable {
    var emoji: String
    var text: String          // menu and menu bar label
    var colorHex: String      // background
    var scene: String? = nil  // Resources/scenes/<scene>.svg
    var joke: String? = nil   // funny line under the title
    var lightHex: String? = nil   // joke text colour
    var accentHex: String? = nil  // "dalle HH:mm" colour
    var screenTitle: String? = nil  // title on screen, when it differs from `text`

    var color: NSColor { NSColor(hex: colorHex) }
    var light: NSColor { NSColor(hex: lightHex ?? "FFFFFF") }
    var accent: NSColor { NSColor(hex: accentHex ?? "FFFFFF") }
    var title: String { screenTitle ?? text }
}

/// Statuses, jokes and colours live in shared/presets.json (copied into the
/// app bundle), so the Mac and Windows apps show the same screens.
struct PresetFile: Codable {
    var presets: [Status]
    var custom: Status
}

let presetFile: PresetFile = {
    if let url = Bundle.main.url(forResource: "presets", withExtension: "json"),
       let data = try? Data(contentsOf: url),
       let file = try? JSONDecoder().decode(PresetFile.self, from: data) {
        return file
    }
    return PresetFile(presets: [], custom: Status(emoji: "📍", text: "Altro", colorHex: "72243E"))
}()

let presets: [Status] = presetFile.presets

func customStatus(_ text: String) -> Status {
    var s = presetFile.custom
    s.text = text
    s.screenTitle = nil
    return s
}

extension NSColor {
    convenience init(hex: String) {
        var v: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&v)
        self.init(srgbRed: CGFloat((v >> 16) & 0xFF) / 255,
                  green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}

// MARK: - Settings

enum Settings {
    static let d = UserDefaults.standard

    static var lockAfterChoice: Bool {
        get { d.object(forKey: "lockAfterChoice") as? Bool ?? true }
        set { d.set(newValue, forKey: "lockAfterChoice") }
    }
    static var returnOnUnlock: Bool {
        get { d.object(forKey: "returnOnUnlock") as? Bool ?? true }
        set { d.set(newValue, forKey: "returnOnUnlock") }
    }
    static var displayName: String {
        get { d.string(forKey: "displayName") ?? "" }
        set { d.set(newValue, forKey: "displayName") }
    }
    static var away: Status? {
        get { d.data(forKey: "awayStatus").flatMap { try? JSONDecoder().decode(Status.self, from: $0) } }
        set {
            if let s = newValue { d.set(try? JSONEncoder().encode(s), forKey: "awayStatus") }
            else { d.removeObject(forKey: "awayStatus") }
        }
    }
    static var awaySince: Date? {
        get { d.object(forKey: "awaySince") as? Date }
        set { d.set(newValue, forKey: "awaySince") }
    }
}

// MARK: - Wallpaper

enum Wallpaper {
    static let dir: URL = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("DoveSono", isDirectory: true)

    struct Saved: Codable {
        var url: String
        var scaling: UInt?
        var clipping: Bool?
        var fillColor: Data?
    }

    static func key(_ s: NSScreen) -> String {
        (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.stringValue ?? s.localizedName
    }

    static func isOurs(_ url: URL) -> Bool {
        url.standardizedFileURL.path.hasPrefix(dir.standardizedFileURL.path)
    }

    static var saved: [String: Saved] {
        get {
            guard let data = UserDefaults.standard.data(forKey: "originalWallpapers") else { return [:] }
            return (try? JSONDecoder().decode([String: Saved].self, from: data)) ?? [:]
        }
        set {
            if newValue.isEmpty { UserDefaults.standard.removeObject(forKey: "originalWallpapers") }
            else { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "originalWallpapers") }
        }
    }

    /// Remember each screen's current background, unless it is already one of ours.
    static func saveOriginals() {
        var all = saved
        let ws = NSWorkspace.shared
        for s in NSScreen.screens {
            guard let url = ws.desktopImageURL(for: s), !isOurs(url) else { continue }
            let opts = ws.desktopImageOptions(for: s) ?? [:]
            var entry = Saved(url: url.absoluteString)
            entry.scaling = (opts[.imageScaling] as? NSNumber)?.uintValue
            entry.clipping = (opts[.allowClipping] as? NSNumber)?.boolValue
            if let c = opts[.fillColor] as? NSColor {
                entry.fillColor = try? NSKeyedArchiver.archivedData(withRootObject: c, requiringSecureCoding: true)
            }
            all[key(s)] = entry
        }
        saved = all
    }

    static func apply(_ status: Status, since: Date) throws {
        saveOriginals()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stamp = Int(Date().timeIntervalSince1970)
        var keep = Set<String>()
        for s in NSScreen.screens {
            guard let png = render(status, since: since, size: s.frame.size, scale: s.backingScaleFactor) else { continue }
            // A new file name each time: macOS caches backgrounds by URL.
            let url = dir.appendingPathComponent("status-\(key(s))-\(stamp).png")
            try png.write(to: url)
            keep.insert(url.lastPathComponent)
            try NSWorkspace.shared.setDesktopImageURL(url, for: s, options: [
                .imageScaling: NSNumber(value: NSImageScaling.scaleProportionallyUpOrDown.rawValue),
                .allowClipping: NSNumber(value: true),
            ])
        }
        removeOurFiles(except: keep)
    }

    static func restore() {
        let all = saved
        let ws = NSWorkspace.shared
        for s in NSScreen.screens {
            // Only touch screens that currently show one of our pictures.
            guard let current = ws.desktopImageURL(for: s), isOurs(current) else { continue }
            guard let entry = all[key(s)] ?? all.values.first, let url = URL(string: entry.url) else { continue }
            var opts: [NSWorkspace.DesktopImageOptionKey: Any] = [:]
            if let v = entry.scaling { opts[.imageScaling] = NSNumber(value: v) }
            if let v = entry.clipping { opts[.allowClipping] = NSNumber(value: v) }
            if let data = entry.fillColor,
               let c = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from: data) {
                opts[.fillColor] = c
            }
            try? ws.setDesktopImageURL(url, for: s, options: opts)
        }
        saved = [:]
        // Give the wallpaper agent a moment to switch before deleting the files.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { removeOurFiles(except: []) }
    }

    static func removeOurFiles(except keep: Set<String>) {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(atPath: dir.path) else { return }
        for f in files where f.hasPrefix("status-") && !keep.contains(f) {
            try? fm.removeItem(at: dir.appendingPathComponent(f))
        }
    }

    // MARK: Drawing

    static let timeFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    static func sceneImage(_ name: String?) -> NSImage? {
        guard let name,
              let url = Bundle.main.url(forResource: name, withExtension: "svg", subdirectory: "scenes")
        else { return nil }
        return NSImage(contentsOf: url)
    }

    /// Draws one lock-screen picture: flat background, cartoon on the left,
    /// title + joke + "dalle HH:mm" on the right.
    static func render(_ status: Status, since: Date, size: CGSize, scale: CGFloat) -> Data? {
        let w = Int(size.width * scale), h = Int(size.height * scale)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                         isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

        let W = size.width, H = size.height
        status.color.setFill()
        NSRect(origin: .zero, size: size).fill()

        // Layout in "units": scene 150 + gap 12 + text column 170, 150 high.
        // Half the screen height at most, centred a bit low so the lock-screen
        // clock (top) and the password field (bottom) stay clear.
        let k = min(0.50 * H / 150, 0.90 * W / 332)
        let blockW = 332 * k, blockH = 150 * k
        let x0 = (W - blockW) / 2
        let cy = H * 0.47                       // origin is bottom-left
        let scene = sceneImage(status.scene)
        scene?.draw(in: NSRect(x: x0, y: cy - blockH / 2, width: 150 * k, height: 150 * k))
        let textX = scene == nil ? x0 : x0 + 162 * k
        let colW = scene == nil ? blockW : 170 * k

        func attr(_ s: String, _ font: NSFont, _ color: NSColor, shadow: Bool = false) -> NSAttributedString {
            let p = NSMutableParagraphStyle()
            p.lineBreakMode = .byWordWrapping
            p.lineSpacing = font.pointSize * 0.08
            var a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: p]
            if shadow {
                let sh = NSShadow()
                sh.shadowColor = NSColor.black.withAlphaComponent(0.3)
                sh.shadowOffset = NSSize(width: 0, height: -font.pointSize * 0.04)
                sh.shadowBlurRadius = font.pointSize * 0.1
                a[.shadow] = sh
            }
            return NSAttributedString(string: s, attributes: a)
        }
        func height(_ s: NSAttributedString) -> CGFloat {
            ceil(s.boundingRect(with: NSSize(width: colW, height: .greatestFiniteMagnitude),
                                options: [.usesLineFragmentOrigin, .usesFontLeading]).height)
        }

        // Title: shrink until every word fits the column and it takes at most 2 lines.
        var tSize = 20 * k
        var title = attr(status.title, .systemFont(ofSize: tSize, weight: .heavy), .white, shadow: true)
        while tSize > 8 * k {
            let font = NSFont.systemFont(ofSize: tSize, weight: .heavy)
            let widest = status.title.split(separator: " ")
                .map { NSAttributedString(string: String($0), attributes: [.font: font]).size().width }
                .max() ?? 0
            title = attr(status.title, font, .white, shadow: true)
            if widest <= colW && height(title) <= font.pointSize * 2.6 { break }
            tSize *= 0.92
        }

        var parts: [(NSAttributedString, CGFloat)] = [(title, 0)]
        if let joke = status.joke, !joke.isEmpty {
            parts.append((attr(joke, .systemFont(ofSize: 11.5 * k, weight: .regular), status.light), 7 * k))
        }
        let name = Settings.displayName.trimmingCharacters(in: .whitespaces)
        var sub = "dalle \(timeFormat.string(from: since))"
        if !name.isEmpty { sub = "\(name) · " + sub }
        parts.append((attr(sub, .systemFont(ofSize: 11.5 * k, weight: .semibold), status.accent), 12 * k))

        let total = parts.reduce(0) { $0 + height($1.0) + $1.1 }
        var top = cy + total / 2
        for (s, gap) in parts {
            top -= gap
            let hgt = height(s)
            s.draw(with: NSRect(x: textX, y: top - hgt, width: colW, height: hgt),
                   options: [.usesLineFragmentOrigin, .usesFontLeading])
            top -= hgt
        }

        return rep.representation(using: .png, properties: [:])
    }
}

// MARK: - Power and lock

enum Power {
    static var assertion: IOPMAssertionID = 0
    static var timer: Timer?

    /// Keep the display on (and the screensaver off) while the status is shown.
    static func keepDisplayAwake(_ on: Bool) {
        if on {
            if assertion == 0 {
                IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                            IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                            "Dove Sono: status visible on screen" as CFString,
                                            &assertion)
            }
            if timer == nil {
                // Reset the idle timer now and then so the screensaver never starts.
                timer = Timer.scheduledTimer(withTimeInterval: 50, repeats: true) { _ in
                    var id: IOPMAssertionID = 0
                    IOPMAssertionDeclareUserActivity("Dove Sono" as CFString, kIOPMUserActiveLocal, &id)
                }
            }
        } else {
            if assertion != 0 { IOPMAssertionRelease(assertion); assertion = 0 }
            timer?.invalidate(); timer = nil
        }
    }

    static func lockScreen() {
        typealias LockFn = @convention(c) () -> Int32
        if let h = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_NOW),
           let sym = dlsym(h, "SACLockScreenImmediate") {
            _ = unsafeBitCast(sym, to: LockFn.self)()
            return
        }
        // Fallback: Ctrl-Cmd-Q (needs Accessibility permission).
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", "tell application \"System Events\" to keystroke \"q\" using {control down, command down}"]
        try? p.run()
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()

    func applicationDidFinishLaunching(_ note: Notification) {
        menu.delegate = self
        item.menu = menu

        // After a restart or crash: you are at the Mac again, so clear the status.
        if Settings.away != nil || !Wallpaper.saved.isEmpty { setAvailable() }
        updateButton()

        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(screenUnlocked),
            name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil)
    }

    func applicationWillTerminate(_ note: Notification) {
        if Settings.away != nil {
            Wallpaper.restore()
            Settings.away = nil
            Settings.awaySince = nil
        }
        Power.keepDisplayAwake(false)
    }

    @objc func screenUnlocked() {
        if Settings.returnOnUnlock, Settings.away != nil { setAvailable() }
    }

    // MARK: Actions

    func setAway(_ status: Status) {
        let since = Date()
        do {
            try Wallpaper.apply(status, since: since)
        } catch {
            alert("Impossibile cambiare lo sfondo", error.localizedDescription)
            return
        }
        Settings.away = status
        Settings.awaySince = since
        Power.keepDisplayAwake(true)
        updateButton()
        if Settings.lockAfterChoice {
            // Let the wallpaper agent draw the new picture before locking.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { Power.lockScreen() }
        }
    }

    func setAvailable() {
        Wallpaper.restore()
        Settings.away = nil
        Settings.awaySince = nil
        Power.keepDisplayAwake(false)
        updateButton()
    }

    @objc func pickPreset(_ sender: NSMenuItem) { setAway(presets[sender.tag]) }

    @objc func pickCustom() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Dove sei?"
        a.informativeText = "Il testo appare grande sullo schermo bloccato."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.placeholderString = "Es. Dal cliente, torno alle 15"
        field.stringValue = UserDefaults.standard.string(forKey: "lastCustom") ?? ""
        a.accessoryView = field
        a.addButton(withTitle: "Mostra")
        a.addButton(withTitle: "Annulla")
        a.window.initialFirstResponder = field
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        UserDefaults.standard.set(text, forKey: "lastCustom")
        setAway(customStatus(text))
    }

    @objc func back() { setAvailable() }

    @objc func toggleLock() { Settings.lockAfterChoice.toggle() }
    @objc func toggleReturn() { Settings.returnOnUnlock.toggle() }

    @objc func editName() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Nome sullo schermo"
        a.informativeText = "Appare sotto lo stato. Lascia vuoto per non mostrarlo."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = Settings.displayName
        a.accessoryView = field
        a.addButton(withTitle: "Salva")
        a.addButton(withTitle: "Annulla")
        a.window.initialFirstResponder = field
        guard a.runModal() == .alertFirstButtonReturn else { return }
        Settings.displayName = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if let s = Settings.away { try? Wallpaper.apply(s, since: Settings.awaySince ?? Date()) }
    }

    @objc func toggleLogin() {
        let svc = SMAppService.mainApp
        do {
            if svc.status == .enabled { try svc.unregister() } else { try svc.register() }
        } catch {
            alert("Avvio al login non riuscito", error.localizedDescription)
        }
    }

    @objc func quit() { NSApp.terminate(nil) }

    // MARK: UI

    func updateButton() {
        guard let b = item.button else { return }
        if let s = Settings.away {
            b.image = nil
            b.title = "\(s.emoji) \(s.text)"
        } else {
            b.title = ""
            b.image = NSImage(systemSymbolName: "mappin.and.ellipse", accessibilityDescription: "Dove Sono")
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let header: String
        if let s = Settings.away {
            header = "Ora: \(s.text), dalle \(Wallpaper.timeFormat.string(from: Settings.awaySince ?? Date()))"
        } else {
            header = "Ora: disponibile"
        }
        let h = NSMenuItem(title: header, action: nil, keyEquivalent: "")
        h.isEnabled = false
        menu.addItem(h)
        menu.addItem(.separator())

        for (i, p) in presets.enumerated() {
            let mi = NSMenuItem(title: "\(p.emoji)  \(p.text)", action: #selector(pickPreset(_:)), keyEquivalent: "")
            mi.target = self
            mi.tag = i
            mi.state = Settings.away == p ? .on : .off
            menu.addItem(mi)
        }
        add("📍  Altro…", #selector(pickCustom))
        menu.addItem(.separator())

        let backItem = add("✅  Sono tornato", #selector(back))
        backItem.isEnabled = Settings.away != nil
        menu.addItem(.separator())

        add("Blocca lo schermo dopo la scelta", #selector(toggleLock)).state = Settings.lockAfterChoice ? .on : .off
        add("Torna disponibile allo sblocco", #selector(toggleReturn)).state = Settings.returnOnUnlock ? .on : .off
        add("Nome sullo schermo…", #selector(editName))
        add("Avvia al login", #selector(toggleLogin)).state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        add("Esci", #selector(quit), key: "q")
    }

    @discardableResult
    func add(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: action, keyEquivalent: key)
        mi.target = self
        menu.addItem(mi)
        return mi
    }

    func alert(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }
}

// MARK: - Entry point

func statusFromArg(_ arg: String) -> Status {
    if let i = Int(arg), presets.indices.contains(i) { return presets[i] }
    return customStatus(arg)
}

let args = CommandLine.arguments
let app = NSApplication.shared

if args.count >= 4, args[1] == "--render" {
    var size = NSScreen.main?.frame.size ?? CGSize(width: 1728, height: 1117)
    if args.count >= 6, let w = Double(args[4]), let h = Double(args[5]) { size = CGSize(width: w, height: h) }
    let png = Wallpaper.render(statusFromArg(args[2]), since: Date(), size: size, scale: 2)
    do { try png?.write(to: URL(fileURLWithPath: args[3])); print("wrote \(args[3])") } catch { print(error); exit(1) }
    exit(0)
} else if args.count >= 3, args[1] == "--apply" {
    do { try Wallpaper.apply(statusFromArg(args[2]), since: Date()); print("applied") } catch { print(error); exit(1) }
    exit(0)
} else if args.count >= 2, args[1] == "--restore" {
    Wallpaper.restore()
    Thread.sleep(forTimeInterval: 3.5)
    Wallpaper.removeOurFiles(except: [])
    print("restored")
    exit(0)
}

let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
