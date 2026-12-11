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
    var condition: String?   // "Good", "Fair", "Poor"… as IOKit reports it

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
                           charged: charged, minutes: t > 0 ? t : nil,
                           condition: d["BatteryHealth"] as? String)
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

    /// Cycle count and capacity compared with new, read from the battery controller.
    static func health() -> (cycles: Int, capacity: Int)? {
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard svc != 0 else { return nil }
        defer { IOObjectRelease(svc) }
        func num(_ key: String) -> Int? {
            IORegistryEntryCreateCFProperty(svc, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Int
        }
        guard let cycles = num("CycleCount"), let design = num("DesignCapacity"), design > 0,
              let full = num("NominalChargeCapacity") ?? num("AppleRawMaxCapacity")
        else { return nil }
        return (cycles, min(100, Int((Double(full) / Double(design) * 100).rounded())))
    }
}

enum IconStyle: String { case goldenGate, classic }

/// Draws the battery. Golden Gate style (macOS 27, like iOS): the percentage sits inside the
/// battery, cut out of the fill. Classic style: outlined battery with the number beside it.
/// Yellow in Low Power Mode, red when low, bolt while charging, plug when on power but not charging.
enum BatteryIcon {
    static func image(_ b: Battery, lowPower: Bool, style: IconStyle, showPercent: Bool) -> NSImage {
        let low = b.percent <= 10 && !b.onAC
        let colored = lowPower || low
        let glyph = b.charging ? "bolt.fill" : b.onAC ? "powerplug.fill" : nil
        let gg = style == .goldenGate
        let bodyW: CGFloat = gg ? 27 : 23
        let glyphW = glyph.flatMap { symbol($0, 9, .black)?.size.width } ?? 0
        let width = bodyW + 3 + (gg && glyph != nil ? 2.5 + ceil(glyphW) : 0)

        let img = NSImage(size: NSSize(width: width, height: 13), flipped: false) { _ in
            let ink = NSColor.labelColor
            let level = lowPower ? NSColor.systemYellow : low ? NSColor.systemRed : ink
            let body = NSRect(x: 0.5, y: 0.5, width: bodyW, height: 12)
            let cap = NSBezierPath(roundedRect: NSRect(x: bodyW + 1.5, y: 4.5, width: 1.5, height: 4),
                                   xRadius: 0.75, yRadius: 0.75)
            ink.withAlphaComponent(0.4).setFill()
            cap.fill()

            if gg {
                let shape = NSBezierPath(roundedRect: body, xRadius: 4, yRadius: 4)
                ink.withAlphaComponent(0.35).setFill()
                shape.fill()
                NSGraphicsContext.saveGraphicsState()
                shape.addClip()
                level.setFill()
                NSRect(x: body.minX, y: body.minY, width: body.width * CGFloat(b.percent) / 100,
                       height: body.height).fill()
                NSGraphicsContext.restoreGraphicsState()

                if showPercent {
                    // Knock the digits out of the battery so they read on any menu bar;
                    // in Low Power Mode use dark digits on the yellow, like iOS.
                    let font = NSFont.monospacedDigitSystemFont(ofSize: b.percent == 100 ? 8.5 : 9.5, weight: .bold)
                    let color = lowPower ? NSColor.black.withAlphaComponent(0.85) : NSColor.black
                    let text = NSAttributedString(string: "\(b.percent)", attributes: [.font: font, .foregroundColor: color])
                    let size = text.size()
                    if !lowPower { NSGraphicsContext.current?.compositingOperation = .destinationOut }
                    text.draw(at: NSPoint(x: body.midX - size.width / 2, y: body.midY - size.height / 2 + 0.5))
                    NSGraphicsContext.current?.compositingOperation = .sourceOver
                }
                if let glyph, let sym = symbol(glyph, 9, ink) {
                    let s = sym.size
                    sym.draw(in: NSRect(x: bodyW + 4.5, y: (13 - s.height) / 2, width: s.width, height: s.height))
                }
            } else {
                ink.withAlphaComponent(0.4).setStroke()
                let outline = NSBezierPath(roundedRect: body, xRadius: 3.5, yRadius: 3.5)
                outline.lineWidth = 1
                outline.stroke()
                let inner = body.insetBy(dx: 1.5, dy: 1.5)
                level.setFill()
                NSBezierPath(roundedRect: NSRect(x: inner.minX, y: inner.minY,
                                                 width: Swift.max(2, inner.width * CGFloat(b.percent) / 100),
                                                 height: inner.height), xRadius: 1.5, yRadius: 1.5).fill()
                if let glyph, let sym = symbol(glyph, glyph == "bolt.fill" ? 10 : 7.5, ink) {
                    let s = sym.size
                    let r = NSRect(x: body.midX - s.width / 2, y: body.midY - s.height / 2, width: s.width, height: s.height)
                    sym.draw(in: r.insetBy(dx: -1.5, dy: -1.5), from: .zero, operation: .destinationOut, fraction: 1)
                    sym.draw(in: r)
                }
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

    var showPercent: Bool {
        get { defaults.object(forKey: "showPercent") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "showPercent"); refresh() }
    }
    var style: IconStyle {
        get { IconStyle(rawValue: defaults.string(forKey: "iconStyle") ?? "") ?? .goldenGate }
        set { defaults.set(newValue.rawValue, forKey: "iconStyle"); refresh() }
    }
    var clickOpensMenu: Bool {
        get { defaults.bool(forKey: "clickOpensMenu") }
        set { defaults.set(newValue, forKey: "clickOpensMenu"); refresh() }
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        guard let button = item.button else { return }
        button.target = self
        button.action = #selector(clicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.imagePosition = .imageRight
        button.font = NSFont.menuBarFont(ofSize: 0)
        menu.delegate = self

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

        if isBundled && !defaults.bool(forKey: "didOfferLogin") {
            defaults.set(true, forKey: "didOfferLogin")
            try? SMAppService.mainApp.register()
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let ok = Rule.isInstalled()
            DispatchQueue.main.async { self.ruleOK = ok; if !ok { self.runSetup() } }
        }
    }

    func refresh() {
        guard let button = item.button else { return }
        let lpm = ProcessInfo.processInfo.isLowPowerModeEnabled
        let hint = clickOpensMenu ? "Click for options" : "Click to toggle Low Power Mode · Right-click for options"

        if let b = Battery.read() {
            button.image = BatteryIcon.image(b, lowPower: lpm, style: style, showPercent: showPercent)
            button.contentTintColor = nil
            button.title = style == .classic && showPercent ? "\(b.percent)%" : ""
            button.toolTip = lastError ?? "\(b.percent)% · \(b.status)\nLow Power Mode: \(lpm ? "On" : "Off")\n\(hint)"
        } else {
            // Desktop Mac: no battery, keep the bolt.
            button.image = NSImage(systemSymbolName: lpm ? "bolt.circle.fill" : "bolt.circle",
                                   accessibilityDescription: lpm ? "Low Power Mode on" : "Low Power Mode off")
            button.contentTintColor = lpm ? .systemYellow : nil
            button.title = ""
            button.toolTip = lastError ?? "Low Power Mode: \(lpm ? "On" : "Off")\n\(hint)"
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
            lastError = "Setup did not finish. Right-click › Set Up Permission… to try again."
        }
        refresh()
        return ok
    }

    // MARK: Clicks

    @objc func clicked() {
        let e = NSApp.currentEvent
        let secondary = e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true
        if secondary || clickOpensMenu {
            item.menu = menu
            item.button?.performClick(nil)
            item.menu = nil
        } else {
            toggle()
        }
    }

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
        let lpm = ProcessInfo.processInfo.isLowPowerModeEnabled

        if let b = Battery.read() {
            let title = NSMutableAttributedString(string: "Battery",
                attributes: [.font: NSFont.menuFont(ofSize: 0).bold])
            title.append(NSAttributedString(string: "  \(b.percent)%",
                attributes: [.font: NSFont.menuFont(ofSize: 0), .foregroundColor: NSColor.secondaryLabelColor]))
            let head = info(m, "")
            head.attributedTitle = title
            info(m, b.status)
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

        if let h = Battery.health() {
            m.addItem(.separator())
            let cond = Battery.read()?.condition
            let condText = cond == nil || cond == "Good" ? "Normal" : "Service Recommended"
            info(m, "Condition: \(condText)")
            info(m, "Capacity: \(h.capacity)% of new · \(h.cycles) cycles")
        }

        m.addItem(.separator())
        let prefs = NSMenu()
        if Battery.read() != nil {
            add(prefs, "Show Percentage", #selector(togglePercent)).state = showPercent ? .on : .off
            add(prefs, "Percentage Inside Battery", #selector(toggleStyle)).state = style == .goldenGate ? .on : .off
        }
        add(prefs, "Click Opens This Menu", #selector(toggleClickMenu)).state = clickOpensMenu ? .on : .off
        if isBundled {
            add(prefs, "Open at Login", #selector(toggleLogin)).state =
                SMAppService.mainApp.status == .enabled ? .on : .off
        }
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

    @objc func togglePercent() { showPercent.toggle() }
    @objc func toggleStyle() { style = style == .goldenGate ? .classic : .goldenGate }
    @objc func toggleClickMenu() { clickOpensMenu.toggle() }
    @objc func setupFromMenu() { runSetup() }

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
