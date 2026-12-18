// Low Power Bar: battery status + Low Power Mode switch for the macOS menu bar.
// https://github.com/Retromadee/LowPowerBar  (MIT License)

import Cocoa
import IOKit.ps
import ServiceManagement

// MARK: - Permission rule

/// The only commands the sudoers rule allows: pmset lowpowermode 0/1 for all sources (-a),
/// battery only (-b) or power adapter only (-c). Nothing else runs as root.
enum Rule {
    static let path = "/etc/sudoers.d/lowpowerbar"
    static let pmset = "/usr/bin/pmset"

    static func line(for user: String) -> String {
        let cmds = ["-a", "-b", "-c"].flatMap { f in ["0", "1"].map { "\(pmset) \(f) lowpowermode \($0)" } }
        return "\(user) ALL=(root) NOPASSWD: " + cmds.joined(separator: ", ")
    }

    /// True when sudo will run every pmset variant we need without a password.
    static func isInstalled() -> Bool {
        ["-b", "-c", "-a"].allSatisfy { run("/usr/bin/sudo", ["-n", "-l", pmset, $0, "lowpowermode", "1"]) }
    }

    static func install() -> Bool {
        let user = NSUserName()
        guard user.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil else { return false }
        let script = """
        set -e
        T=$(/usr/bin/mktemp)
        /usr/bin/printf '%s\\n' '\(line(for: user))' > "$T"
        /usr/sbin/visudo -cf "$T" >/dev/null
        /usr/bin/install -m 440 -o root -g wheel "$T" \(path)
        /bin/rm -f "$T"
        """
        return runAsAdmin(script)
    }

    static func remove() -> Bool { runAsAdmin("/bin/rm -f \(path)") }

    /// Shows the standard macOS admin password dialog.
    static func runAsAdmin(_ shell: String) -> Bool {
        let escaped = shell.replacingOccurrences(of: "\\", with: "\\\\")
                           .replacingOccurrences(of: "\"", with: "\\\"")
        var err: NSDictionary?
        NSAppleScript(source: "do shell script \"\(escaped)\" with administrator privileges")?
            .executeAndReturnError(&err)
        return err == nil
    }
}

@discardableResult
func run(_ exe: String, _ args: [String], output: UnsafeMutablePointer<Data>? = nil) -> Bool {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = output == nil ? FileHandle.nullDevice : pipe
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return false }
    if let output { output.pointee = pipe.fileHandleForReading.readDataToEndOfFile() }
    p.waitUntilExit()
    return p.terminationStatus == 0
}

// MARK: - Modes (same four options as System Settings > Battery)

enum Mode: CaseIterable {
    case never, always, onlyBattery, onlyAdapter

    var title: String {
        switch self {
        case .never:       return "Never"
        case .always:      return "Always"
        case .onlyBattery: return "Only on Battery"
        case .onlyAdapter: return "Only on Power Adapter"
        }
    }

    var calls: [(String, Int)] {
        switch self {
        case .never:       return [("-a", 0)]
        case .always:      return [("-a", 1)]
        case .onlyBattery: return [("-b", 1), ("-c", 0)]
        case .onlyAdapter: return [("-b", 0), ("-c", 1)]
        }
    }

    init?(battery: Int?, ac: Int?) {
        switch (battery ?? ac, ac) {
        case (0?, 0?): self = .never
        case (1?, 1?): self = .always
        case (1?, 0?): self = .onlyBattery
        case (0?, 1?): self = .onlyAdapter
        default: return nil
        }
    }
}

enum Power {
    static func hasBattery() -> Bool {
        guard let snap = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(snap)?.takeRetainedValue() as? [CFTypeRef]
        else { return false }
        return !list.isEmpty
    }

    static func onBattery() -> Bool {
        guard let snap = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(snap)?.takeUnretainedValue()
        else { return false }
        return (type as String) == kIOPSBatteryPowerValue
    }

    /// Per-source values from `pmset -g custom` (no root needed).
    static func settings() -> (battery: Int?, ac: Int?) {
        var data = Data()
        guard run("/usr/bin/pmset", ["-g", "custom"], output: &data) else { return (nil, nil) }
        var section = ""
        var battery: Int?, ac: Int?
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            if !line.hasPrefix(" ") && line.hasSuffix(":") { section = String(line); continue }
            let parts = line.split(whereSeparator: \.isWhitespace)
            guard parts.count == 2, parts[0] == "lowpowermode", let v = Int(parts[1]) else { continue }
            if section == "Battery Power:" { battery = v } else if section == "AC Power:" { ac = v }
        }
        return (battery, ac)
    }

    static func set(_ flag: String, _ value: Int) -> Bool {
        run("/usr/bin/sudo", ["-n", Rule.pmset, flag, "lowpowermode", String(value)])
    }
}

// MARK: - Battery

struct Battery {
    var percent: Int
    var charging: Bool
    var onAC: Bool
    var charged: Bool
    var minutes: Int?        // to empty on battery, to full while charging; nil while macOS is calculating

    static func read() -> Battery? {
        guard let snap = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(snap)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(snap, ps)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
            else { continue }
            let cur = d[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = d[kIOPSMaxCapacityKey] as? Int ?? 100
            let pct = max > 0 ? Int((Double(cur) / Double(max) * 100).rounded()) : cur
            let charging = d[kIOPSIsChargingKey] as? Bool ?? false
            let onAC = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            let charged = d[kIOPSIsChargedKey] as? Bool ?? (onAC && !charging && pct >= 100)
            let t = (charging ? d[kIOPSTimeToFullChargeKey] : d[kIOPSTimeToEmptyKey]) as? Int ?? -1
            return Battery(percent: min(100, Swift.max(0, pct)), charging: charging, onAC: onAC,
                           charged: charged, minutes: t > 0 ? t : nil)
        }
        return nil
    }

    /// Same wording as the macOS battery menu.
    var status: String {
        func hm(_ m: Int) -> String { String(format: "%d:%02d", m / 60, m % 60) }
        if charging { return minutes.map { "Charging · \(hm($0)) until full" } ?? "Charging" }
        if onAC { return charged || percent >= 100 ? "Fully Charged" : "Not Charging" }
        return minutes.map { "\(hm($0)) remaining" } ?? "Calculating Time Remaining…"
    }

}

/// Battery health exactly as System Settings and System Information report it.
/// Read with system_profiler (about 0.15 s) off the main thread and cached, so the menu opens instantly.
struct Health {
    var condition: String     // "Normal" or "Service Recommended"
    var maxCapacity: String   // e.g. "76%"; empty on Macs that don't report it
    var cycles: Int

    static var cached: Health?
    static var loading = false

    static func reload() {
        guard !loading else { return }
        loading = true
        DispatchQueue.global(qos: .utility).async {
            var data = Data()
            var found: Health?
            if run("/usr/sbin/system_profiler", ["SPPowerDataType", "-json"], output: &data),
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let items = root["SPPowerDataType"] as? [[String: Any]] {
                for e in items {
                    guard let i = e["sppower_battery_health_info"] as? [String: Any] else { continue }
                    let raw = i["sppower_battery_health"] as? String ?? ""
                    found = Health(
                        condition: raw.isEmpty || raw == "Good" ? "Normal" : "Service Recommended",
                        maxCapacity: i["sppower_battery_health_maximum_capacity"] as? String ?? "",
                        cycles: i["sppower_battery_cycle_count"] as? Int ?? 0)
                }
            }
            DispatchQueue.main.async {
                if let found { cached = found }
                loading = false
            }
        }
    }
}

// MARK: - Charge limit (uses batt, https://github.com/charlie0129/batt)

/// macOS Sequoia has no charge limit (Apple added one in Tahoe 26.4), so Low Power Bar drives
/// batt, an open source tool whose root service controls the charging hardware. batt keeps up
/// with Apple's firmware changes; Low Power Bar only runs its commands.
enum Batt {
    static let path: String? = ["/opt/homebrew/bin/batt", "/usr/local/bin/batt"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }

    struct Status {
        var limit: Int              // 100 = no limit
        var lower: Int              // charging restarts below this
        var cutsBeforeSleep: Bool   // batt turns charging off before every sleep
        var allowCharging: Bool     // false while holding at the limit
        var pluggedIn: Bool
        var minutesToLimit: Int?
        var chargingOnce: Bool      // a one-time full charge is in progress
        var supported: Bool         // this Mac's firmware allows charge control
        var limitActive: Bool { supported && limit < 100 }
    }

    /// About 20 ms: batt answers from its running service.
    static func status() -> Status? {
        guard let path else { return nil }
        var data = Data()
        guard run(path, ["status", "--json"], output: &data),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let conf = j["configuration"] as? [String: Any],
              let ch = j["charging"] as? [String: Any]
        else { return nil }
        let bat = j["battery"] as? [String: Any]
        let compat = j["compatibility"] as? [String: Any]
        let enabled = conf["enabled"] as? Bool ?? false
        let minutes = bat?["timeToLimitMinutes"] as? Int
        let limit = enabled ? conf["upperLimitPercent"] as? Int ?? 100 : 100
        return Status(limit: limit,
                      lower: conf["lowerLimitPercent"] as? Int ?? limit - 2,
                      cutsBeforeSleep: conf["disableChargingPreSleep"] as? Bool ?? false,
                      allowCharging: ch["allowCharging"] as? Bool ?? true,
                      pluggedIn: ch["pluggedIn"] as? Bool ?? false,
                      minutesToLimit: (minutes ?? 0) > 0 ? minutes : nil,
                      chargingOnce: conf["chargeOnceTargetPercent"] as? Int != nil,
                      supported: compat?["chargingControl"] as? Bool ?? true)
    }

    static func exec(_ args: [String]) -> Bool {
        guard let path else { return false }
        return run(path, args)
    }
}

/// Draws the battery like macOS 27 Golden Gate / iOS: the percentage sits inside the battery,
/// cut out of the fill. Yellow in Low Power Mode, red when low, bolt while charging,
/// plug when on power but not charging.
enum BatteryIcon {
    static func image(_ b: Battery, lowPower: Bool) -> NSImage {
        let low = b.percent <= 10 && !b.onAC
        let colored = lowPower || low
        let glyph = b.charging ? "bolt.fill" : b.onAC ? "powerplug.fill" : nil
        let bodyW: CGFloat = 27
        let glyphW = glyph.flatMap { symbol($0, 9, .black)?.size.width } ?? 0
        let width = bodyW + 3 + (glyph != nil ? 2.5 + ceil(glyphW) : 0)

        let img = NSImage(size: NSSize(width: width, height: 13), flipped: false) { _ in
            let ink = NSColor.labelColor
            let level = lowPower ? NSColor.systemYellow : low ? NSColor.systemRed : ink
            let body = NSRect(x: 0.5, y: 0.5, width: bodyW, height: 12)
            ink.withAlphaComponent(0.4).setFill()
            NSBezierPath(roundedRect: NSRect(x: bodyW + 1.5, y: 4.5, width: 1.5, height: 4),
                         xRadius: 0.75, yRadius: 0.75).fill()

            let shape = NSBezierPath(roundedRect: body, xRadius: 4, yRadius: 4)
            ink.withAlphaComponent(0.35).setFill()
            shape.fill()
            NSGraphicsContext.saveGraphicsState()
            shape.addClip()
            level.setFill()
            NSRect(x: body.minX, y: body.minY, width: body.width * CGFloat(b.percent) / 100,
                   height: body.height).fill()
            NSGraphicsContext.restoreGraphicsState()

            // Knock the digits out of the battery so they read on any menu bar;
            // in Low Power Mode use dark digits on the yellow, like iOS.
            let font = NSFont.monospacedDigitSystemFont(ofSize: b.percent == 100 ? 8.5 : 9.5, weight: .bold)
            let color = lowPower ? NSColor.black.withAlphaComponent(0.85) : NSColor.black
            let text = NSAttributedString(string: "\(b.percent)", attributes: [.font: font, .foregroundColor: color])
            let size = text.size()
            if !lowPower { NSGraphicsContext.current?.compositingOperation = .destinationOut }
            text.draw(at: NSPoint(x: body.midX - size.width / 2, y: body.midY - size.height / 2 + 0.5))
            NSGraphicsContext.current?.compositingOperation = .sourceOver

            if let glyph, let sym = symbol(glyph, 9, ink) {
                let s = sym.size
                sym.draw(in: NSRect(x: bodyW + 4.5, y: (13 - s.height) / 2, width: s.width, height: s.height))
            }
            return true
        }
        img.isTemplate = !colored   // template follows the menu bar's light/dark look automatically
        img.accessibilityDescription = "Battery \(b.percent)%"
        return img
    }

    static func symbol(_ name: String, _ size: CGFloat, _ color: NSColor) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size, weight: .bold)
                .applying(.init(paletteColors: [color])))
    }
}

// MARK: - Updates

/// Checks GitHub for a newer release at launch and once a day, and installs it in place: downloads the
/// DMG, checks the app inside is Low Power Bar at the expected version, swaps it in and reopens it.
/// The only requests are for the public release page and DMG; nothing about the user is sent.
final class Updater {
    static let repo = "https://github.com/Retromadee/LowPowerBar"
    static let bundleID = "io.github.retromadee.lowpowerbar"

    enum State: Equatable { case idle, available(String), downloading, installing }

    private(set) var state = State.idle
    private(set) var notes = ""
    private var timer: Timer?
    private let defaults = UserDefaults.standard

    static var current: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    func start() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.check(userInitiated: false) }
        let t = Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { [weak self] _ in
            self?.check(userInitiated: false)
        }
        t.tolerance = 3600
        timer = t
    }

    /// One HEAD request: GitHub redirects …/releases/latest to …/releases/tag/vX.Y.Z.
    /// (Not the GitHub API, which rate-limits shared networks.)
    func check(userInitiated: Bool) {
        guard state != .downloading, state != .installing else { return }
        var req = URLRequest(url: URL(string: Self.repo + "/releases/latest")!, timeoutInterval: 20)
        req.httpMethod = "HEAD"
        req.setValue("LowPowerBar/\(Self.current)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { _, resp, _ in
            let http = resp as? HTTPURLResponse
            let tag = http?.statusCode == 200 ? http?.url.flatMap(Self.tag(fromReleasePage:)) : nil
            DispatchQueue.main.async { self.finishCheck(tag: tag, userInitiated: userInitiated) }
        }.resume()
    }

    private func finishCheck(tag: String?, userInitiated: Bool) {
        guard let tag else {
            if userInitiated { Self.say("Couldn't check for updates", "Low Power Bar couldn't reach GitHub. Check your internet connection and try again.") }
            return
        }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard Self.isNewer(version, than: Self.current) else {
            state = .idle
            if userInitiated { Self.say("You're up to date", "Low Power Bar \(Self.current) is the newest version.") }
            return
        }
        let isNew = state != .available(version)
        state = .available(version)
        // Pop up once per new version (or whenever asked); after that it waits in the menu.
        let skipped = defaults.string(forKey: "skippedVersion") == version
        let shown = defaults.string(forKey: "offeredVersion") == version
        guard userInitiated || (isNew && !skipped && !shown) else { return }
        defaults.set(version, forKey: "offeredVersion")
        fetchNotes(tag: tag) { self.offer() }
    }

    /// The release notes from GitHub's API, if it answers. The update works without them.
    private func fetchNotes(tag: String, then done: @escaping () -> Void) {
        let url = URL(string: "https://api.github.com/repos/Retromadee/LowPowerBar/releases/tags/\(tag)")!
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: req) { data, _, _ in
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let body = Self.plain(json?["body"] as? String ?? "")
            DispatchQueue.main.async {
                self.notes = body.count > 1200 ? String(body.prefix(1200)) + "…" : body
                done()
            }
        }.resume()
    }

    func offer() {
        guard case .available(let version) = state else { return }
        if #available(macOS 14, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
        let alert = NSAlert()
        alert.messageText = "Low Power Bar \(version) is available"
        var text = "You have version \(Self.current)."
        if !notes.isEmpty { text += "\n\n" + notes }
        let app = Bundle.main.bundleURL
        if app.pathExtension != "app" {
            // Built from source by the Homebrew formula: Homebrew does the update.
            alert.informativeText = text + "\n\nYou installed Low Power Bar with Homebrew. To update, run this in Terminal:\n\nbrew upgrade lowpowerbar"
            alert.addButton(withTitle: "OK")
            alert.runModal()
            return
        }
        alert.informativeText = text
        alert.addButton(withTitle: "Install and Relaunch")
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "Skip This Version")
        switch alert.runModal() {
        case .alertFirstButtonReturn: install(version)
        case .alertThirdButtonReturn:
            defaults.set(version, forKey: "skippedVersion")
            state = .idle
        default: break
        }
    }

    // MARK: Installing

    private func install(_ version: String) {
        let dmg = URL(string: "\(Self.repo)/releases/download/v\(version)/LowPowerBar-\(version).dmg")!
        let app = Bundle.main.bundleURL
        // Can't replace an app run from the DMG or from a folder we can't write to: download it instead.
        guard !app.path.hasPrefix("/Volumes/"),
              FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            NSWorkspace.shared.open(dmg)
            return
        }
        state = .downloading
        URLSession.shared.downloadTask(with: dmg) { file, resp, _ in
            var staged: URL?
            if let file, (resp as? HTTPURLResponse)?.statusCode == 200 {
                let kept = FileManager.default.temporaryDirectory.appendingPathComponent("LowPowerBar-update.dmg")
                try? FileManager.default.removeItem(at: kept)
                if (try? FileManager.default.moveItem(at: file, to: kept)) != nil {
                    DispatchQueue.main.async { self.state = .installing }
                    staged = Self.stage(dmg: kept, version: version)
                    try? FileManager.default.removeItem(at: kept)
                }
            }
            DispatchQueue.main.async {
                guard let staged else {
                    self.state = .available(version)
                    Self.say("The update couldn't be installed", "You can download Low Power Bar \(version) from GitHub instead.")
                    NSWorkspace.shared.open(URL(string: "\(Self.repo)/releases/latest")!)
                    return
                }
                self.relaunch(replacing: app, with: staged)
            }
        }.resume()
    }

    /// Mounts the DMG, checks the app inside is Low Power Bar at the expected version with a valid
    /// signature, and copies it out next to the temp folder.
    static func stage(dmg: URL, version: String) -> URL? {
        let fm = FileManager.default
        let mount = fm.temporaryDirectory.appendingPathComponent("lowpowerbar-mount-\(UUID().uuidString)")
        guard (try? fm.createDirectory(at: mount, withIntermediateDirectories: true)) != nil,
              run("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path])
        else { return nil }
        defer {
            run("/usr/bin/hdiutil", ["detach", mount.path, "-force"])
            try? fm.removeItem(at: mount)
        }
        let src = mount.appendingPathComponent("LowPowerBar.app")
        guard let info = Bundle(url: src)?.infoDictionary,
              info["CFBundleIdentifier"] as? String == bundleID,
              info["CFBundleShortVersionString"] as? String == version,
              run("/usr/bin/codesign", ["--verify", "--deep", src.path]) else { return nil }
        let staged = fm.temporaryDirectory.appendingPathComponent("LowPowerBar-\(version).app")
        try? fm.removeItem(at: staged)
        return run("/usr/bin/ditto", [src.path, staged.path]) ? staged : nil
    }

    /// A small script waits for this app to quit, swaps in the new one and opens it.
    private func relaunch(replacing old: URL, with new: URL) {
        let script = """
        while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done
        rm -rf "$1" && mv "$2" "$1" && xattr -dr com.apple.quarantine "$1" 2>/dev/null; open "$1"
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script, "sh", old.path, new.path]
        do { try p.run() } catch {
            state = .idle
            return
        }
        NSApp.terminate(nil)
    }

    // MARK: Helpers

    /// "…/releases/tag/v1.4.0" → "v1.4.0".
    static func tag(fromReleasePage url: URL) -> String? {
        let parts = url.pathComponents
        guard let i = parts.lastIndex(of: "tag"), i + 1 < parts.count else { return nil }
        return parts[i + 1]
    }

    /// "1.10.0" is newer than "1.9.2".
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    /// Release notes are Markdown; an alert shows plain text. Drops the install line (the button does that).
    static func plain(_ md: String) -> String {
        md.components(separatedBy: "\n")
            .filter { !$0.hasPrefix("**Install") }
            .joined(separator: "\n")
            .replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"(?m)^#+ +"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "\n- ", with: "\n• ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func say(_ title: String, _ text: String) {
        if #available(macOS 14, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()
    var busy = false
    var lastError: String?
    var ruleOK = true   // cached; re-checked at launch, after setup and after a failed change
    var psSource: CFRunLoopSource?
    let isBundled = Bundle.main.bundleURL.pathExtension == "app"   // false when installed by Homebrew formula
    let defaults = UserDefaults.standard
    let updater = Updater()
    /// When the Mac was first seen plugged in, below the charge limit and not charging.
    var stalledSince: Date?
    var stallWarned = false
    var stallTimer: Timer?

    func applicationDidFinishLaunching(_ n: Notification) {
        menu.delegate = self
        item.menu = menu   // any click opens the menu, like the system battery icon

        // Low Power Mode changes from anywhere (this app, System Settings, plugging in).
        NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() }

        // Battery level, charging and power source changes. macOS calls this only when something changes.
        if let src = IOPSNotificationCreateRunLoopSource({ _ in
            (NSApp.delegate as? AppDelegate)?.refresh()
        }, nil)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
            psSource = src
        }
        refresh()
        if Battery.read() != nil { Health.reload() }

        if isBundled && !defaults.bool(forKey: "didOfferLogin") {
            defaults.set(true, forKey: "didOfferLogin")
            try? SMAppService.mainApp.register()
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let ok = Rule.isInstalled()
            DispatchQueue.main.async { self.ruleOK = ok; if !ok { self.runSetup() } }
        }
        updater.start()
        // Nothing changes while charging is stuck, so macOS sends no battery notification: check every minute.
        let t = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.checkStall() }
        t.tolerance = 15
        stallTimer = t
    }

    // MARK: Charging stuck

    /// batt can leave charging off after the Mac sleeps (see "Resume Charging"). About two minutes of
    /// grace: batt itself waits about a minute after waking before it turns charging back on.
    var isStalled: Bool { stalledSince.map { Date().timeIntervalSince($0) >= 150 } ?? false }

    func checkStall() {
        guard let b = Battery.read(), b.onAC, !b.charging, !b.charged, Batt.path != nil else {
            stalledSince = nil; stallWarned = false; return
        }
        DispatchQueue.global(qos: .utility).async {
            let batt = Batt.status()
            DispatchQueue.main.async { self.updateStall(b, batt) }
        }
    }

    func updateStall(_ b: Battery, _ batt: Batt.Status?) {
        guard let batt, batt.limitActive, b.percent < (batt.chargingOnce ? batt.limit : batt.lower) else {
            stalledSince = nil; stallWarned = false; return
        }
        if stalledSince == nil { stalledSince = Date() }
        guard isStalled, !stallWarned else { return }
        stallWarned = true
        warnStall(b)
    }

    func warnStall(_ b: Battery) {
        activate()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Plugged in, but not charging"
        let mins = max(1, Int(Date().timeIntervalSince(stalledSince ?? Date()) / 60))
        alert.informativeText = """
        Your Mac has been on power for \(mins) minutes at \(b.percent)% without charging. batt, which runs \
        the charge limit, paused charging (this can happen after the Mac sleeps).

        Resume Charging charges to your limit now and stops batt turning charging off before sleep, \
        so it doesn't happen again.
        """
        alert.addButton(withTitle: "Resume Charging")
        alert.addButton(withTitle: "Turn Off Charge Limit")
        alert.addButton(withTitle: "Ignore")
        switch alert.runModal() {
        case .alertFirstButtonReturn: resumeCharging()
        case .alertSecondButtonReturn: battCommand(["limit", "100"])
        default: break
        }
    }

    @objc func resumeCharging() {
        DispatchQueue.global(qos: .userInitiated).async {
            if Batt.status()?.cutsBeforeSleep == true { _ = Batt.exec(["disable-charging-pre-sleep", "disable"]) }
            let ok = Batt.exec(["charge", "now"])
            DispatchQueue.main.async {
                if !ok { NSSound.beep() }
                // Start the clock again: if it still isn't charging in a couple of minutes, warn again.
                self.stalledSince = nil
                self.stallWarned = false
                self.refresh()
            }
        }
    }

    func refresh() {
        guard let button = item.button else { return }
        let lpm = ProcessInfo.processInfo.isLowPowerModeEnabled

        if let b = Battery.read() {
            button.image = BatteryIcon.image(b, lowPower: lpm)
            button.contentTintColor = nil
            button.toolTip = lastError ?? "\(b.percent)% · \(b.status)\nLow Power Mode: \(lpm ? "On" : "Off")"
        } else {
            // Desktop Mac: no battery, keep the bolt.
            button.image = NSImage(systemSymbolName: lpm ? "bolt.circle.fill" : "bolt.circle",
                                   accessibilityDescription: lpm ? "Low Power Mode on" : "Low Power Mode off")
            button.contentTintColor = lpm ? .systemYellow : nil
            button.toolTip = lastError ?? "Low Power Mode: \(lpm ? "On" : "Off")"
        }
    }

    // MARK: Setup

    func activate() {
        if #available(macOS 14, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
    }

    @discardableResult
    func runSetup() -> Bool {
        activate()
        let alert = NSAlert()
        alert.messageText = "Allow Low Power Bar to switch Low Power Mode"
        alert.informativeText = """
        macOS only lets an administrator change Low Power Mode. Low Power Bar will ask for your \
        password once and add a rule that lets it run exactly one command without asking again:

        pmset lowpowermode 0 / 1

        Nothing else gets admin rights. You can remove the rule any time with Uninstall… in the menu.
        """
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Not Now")
        guard alert.runModal() == .alertFirstButtonReturn else { return false }

        let ok = Rule.install() && Rule.isInstalled()
        ruleOK = ok
        if ok {
            lastError = nil
        } else {
            lastError = "Setup did not finish. Click › Options › Set Up Permission… to try again."
        }
        refresh()
        return ok
    }

    // MARK: Clicks

    /// Flip Low Power Mode for the power source in use now and leave the other alone,
    /// so an "Only on Battery" setup survives toggling while plugged in.
    @objc func toggle() {
        let newValue = ProcessInfo.processInfo.isLowPowerModeEnabled ? 0 : 1
        let flag: String
        switch (Power.hasBattery(), Power.onBattery()) {
        case (false, _):    flag = "-a"
        case (true, true):  flag = "-b"
        case (true, false): flag = "-c"
        }
        apply([(flag, newValue)])
    }

    @objc func choose(_ sender: NSMenuItem) {
        guard let mode = sender.representedObject as? Mode else { return }
        apply(mode.calls)
    }

    func apply(_ calls: [(String, Int)]) {
        guard !busy else { return }
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            var ok = true
            for (flag, value) in calls where ok { ok = Power.set(flag, value) }
            let ruleMissing = !ok && !Rule.isInstalled()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.busy = false
                self.ruleOK = !ruleMissing
                if ruleMissing {
                    if self.runSetup() { self.apply(calls) }
                    return
                }
                self.lastError = ok ? nil : "Could not change Low Power Mode."
                if !ok { NSSound.beep() }
                self.refresh()
            }
        }
    }

    // MARK: Menu

    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        switch updater.state {
        case .available(let v):
            let up = add(m, "Update Available: Version \(v)…", #selector(offerUpdate))
            up.attributedTitle = NSAttributedString(string: up.title,
                attributes: [.font: NSFont.menuFont(ofSize: 0).bold])
            m.addItem(.separator())
        case .downloading: info(m, "Downloading Update…"); m.addItem(.separator())
        case .installing: info(m, "Installing Update…"); m.addItem(.separator())
        case .idle: break
        }
        let lpm = ProcessInfo.processInfo.isLowPowerModeEnabled
        let batt = Batt.status()

        if let b = Battery.read() {
            let title = NSMutableAttributedString(string: "Battery",
                attributes: [.font: NSFont.menuFont(ofSize: 0).bold])
            title.append(NSAttributedString(string: "  \(b.percent)%",
                attributes: [.font: NSFont.menuFont(ofSize: 0), .foregroundColor: NSColor.secondaryLabelColor]))
            let head = info(m, "")
            head.attributedTitle = title
            if isStalled && b.onAC && !b.charging {
                let warn = info(m, "")
                warn.attributedTitle = NSAttributedString(string: "⚠︎ Plugged In but Not Charging",
                    attributes: [.font: NSFont.menuFont(ofSize: 0).bold, .foregroundColor: NSColor.systemRed])
                add(m, "Resume Charging", #selector(resumeCharging))
            } else {
                info(m, chargeStatus(b, batt))
            }
            info(m, "Power Source: \(b.onAC ? "Power Adapter" : "Battery")")
            m.addItem(.separator())
        }

        let toggleItem = add(m, "Low Power Mode", #selector(toggle))
        toggleItem.state = lpm ? .on : .off

        let s = Power.settings()
        let current = Mode(battery: s.battery, ac: s.ac)
        let sub = NSMenu()
        for mode in (s.battery == nil ? [.never, .always] : Mode.allCases) {
            let mi = add(sub, mode.title, #selector(choose(_:)))
            mi.representedObject = mode
            mi.state = mode == current ? .on : .off
        }
        let schedule = NSMenuItem(title: "Turn On Automatically", action: nil, keyEquivalent: "")
        schedule.submenu = sub
        m.addItem(schedule)

        if Battery.read() != nil { addChargeLimit(m, batt) }

        if let h = Health.cached {
            m.addItem(.separator())
            info(m, "Condition: \(h.condition)")
            if !h.maxCapacity.isEmpty { info(m, "Maximum Capacity: \(h.maxCapacity)") }
            info(m, "Cycle Count: \(h.cycles)")
        }

        m.addItem(.separator())
        let prefs = NSMenu()
        if isBundled {
            add(prefs, "Open at Login", #selector(toggleLogin)).state =
                SMAppService.mainApp.status == .enabled ? .on : .off
        }
        add(prefs, "Check for Updates…", #selector(checkForUpdates))
        if !ruleOK { add(prefs, "Set Up Permission…", #selector(setupFromMenu)) }
        prefs.addItem(.separator())
        add(prefs, "Uninstall…", #selector(uninstall))
        let prefsItem = NSMenuItem(title: "Options", action: nil, keyEquivalent: "")
        prefsItem.submenu = prefs
        m.addItem(prefsItem)
        add(m, "Battery Settings…", #selector(openSettings))
        m.addItem(.separator())
        add(m, "Quit Low Power Bar", #selector(NSApplication.terminate(_:)), key: "q").target = NSApp
    }

    /// Same wording as the system battery menu on Macs with a charge limit.
    func chargeStatus(_ b: Battery, _ batt: Batt.Status?) -> String {
        guard let batt, batt.limitActive, b.onAC, !batt.chargingOnce else { return b.status }
        if b.charging {
            let t = batt.minutesToLimit.map { String(format: " · %d:%02d until limit", $0 / 60, $0 % 60) } ?? ""
            return "Charging to \(batt.limit)% Limit\(t)"
        }
        return b.percent >= batt.limit - 3 ? "Charged to \(batt.limit)% Limit" : "Not Charging"
    }

    func addChargeLimit(_ m: NSMenu, _ batt: Batt.Status?) {
        m.addItem(.separator())
        guard Batt.path != nil else {
            add(m, "Charge Limit…", #selector(explainChargeLimit))
            return
        }
        guard let batt else {
            add(m, "Charge Limit: batt service not running…", #selector(explainChargeLimit))
            return
        }
        guard batt.supported else {
            info(m, "Charge Limit: not supported on this Mac")
            return
        }
        let sub = NSMenu()
        for pct in [80, 85, 90, 95] {
            let mi = add(sub, "\(pct)%", #selector(setLimit(_:)))
            mi.tag = pct
            mi.state = batt.limit == pct ? .on : .off
        }
        let off = add(sub, "Off (Charge to 100%)", #selector(setLimit(_:)))
        off.tag = 100
        off.state = batt.limit >= 100 ? .on : .off
        if batt.limitActive {
            sub.addItem(.separator())
            if batt.chargingOnce {
                add(sub, "Cancel Full Charge", #selector(cancelFullCharge))
            } else {
                add(sub, "Charge to 100% Once", #selector(fullChargeOnce))
            }
        }
        let item = NSMenuItem(title: batt.limitActive ? "Charge Limit: \(batt.limit)%" : "Charge Limit: Off",
                              action: nil, keyEquivalent: "")
        item.submenu = sub
        m.addItem(item)
    }

    func battCommand(_ args: [String]) {
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = Batt.exec(args)
            DispatchQueue.main.async {
                if !ok { NSSound.beep() }
                self.refresh()
            }
        }
    }

    @objc func setLimit(_ sender: NSMenuItem) { battCommand(["limit", String(sender.tag)]) }
    @objc func fullChargeOnce() { battCommand(["charge", "full"]) }
    @objc func cancelFullCharge() { battCommand(["charge", "cancel"]) }

    @objc func explainChargeLimit() {
        activate()
        let alert = NSAlert()
        alert.messageText = "Charge Limit needs batt"
        alert.informativeText = """
        macOS Sequoia and earlier have no built-in charge limit. Low Power Bar uses batt, a free open \
        source tool, to stop charging at 80–95%. Install it once in Terminal:

        brew install batt
        sudo brew services start batt

        Then open this menu again.
        """
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "About batt")
        if alert.runModal() == .alertSecondButtonReturn,
           let url = URL(string: "https://github.com/charlie0129/batt") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Health changes slowly; refresh it in the background after the menu closes, ready for next time.
    func menuDidClose(_ m: NSMenu) {
        if Health.cached != nil { Health.reload() }
    }

    @discardableResult
    func info(_ m: NSMenu, _ title: String) -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        mi.isEnabled = false
        m.addItem(mi)
        return mi
    }

    @discardableResult
    func add(_ m: NSMenu, _ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: action, keyEquivalent: key)
        mi.target = self
        m.addItem(mi)
        return mi
    }

    @objc func setupFromMenu() { runSetup() }
    @objc func offerUpdate() { updater.offer() }
    @objc func checkForUpdates() { updater.check(userInitiated: true) }

    @objc func toggleLogin() {
        let svc = SMAppService.mainApp
        do {
            if svc.status == .enabled { try svc.unregister() } else { try svc.register() }
        } catch {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    @objc func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc func uninstall() {
        activate()
        let alert = NSAlert()
        alert.messageText = "Uninstall Low Power Bar?"
        alert.informativeText = "This removes the permission rule (asks for your password) and the login item, then quits. Your current Low Power Mode setting is kept. Afterwards, move Low Power Bar to the Trash, and turn the system battery icon back on in System Settings › Control Center if you hid it."
        alert.addButton(withTitle: "Uninstall")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard Rule.remove() else { return }
        if isBundled { try? SMAppService.mainApp.unregister() }
        NSApp.terminate(nil)
    }
}

extension NSFont {
    var bold: NSFont { NSFontManager.shared.convert(self, toHaveTrait: .boldFontMask) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
