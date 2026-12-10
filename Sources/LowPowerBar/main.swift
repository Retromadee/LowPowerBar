// Low Power Bar: a menu bar switch for macOS Low Power Mode.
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

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let menu = NSMenu()
    var busy = false
    var lastError: String?
    var ruleOK = true   // cached; re-checked at launch, after setup and after a failed change
    let isBundled = Bundle.main.bundleURL.pathExtension == "app"   // false when installed by Homebrew formula

    func applicationDidFinishLaunching(_ n: Notification) {
        guard let button = item.button else { return }
        button.target = self
        button.action = #selector(clicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        menu.delegate = self

        NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() }
        refresh()

        DispatchQueue.global(qos: .userInitiated).async {
            let ok = Rule.isInstalled()
            DispatchQueue.main.async { self.ruleOK = ok; if !ok { self.runSetup() } }
        }
    }

    func refresh() {
        guard let button = item.button else { return }
        let on = ProcessInfo.processInfo.isLowPowerModeEnabled
        button.image = NSImage(
            systemSymbolName: on ? "bolt.circle.fill" : "bolt.circle",
            accessibilityDescription: on ? "Low Power Mode on" : "Low Power Mode off")
        button.contentTintColor = on ? .systemYellow : nil
        button.toolTip = lastError
            ?? "Low Power Mode: \(on ? "On" : "Off")\nClick to toggle · Right-click for options"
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
            if isBundled && !UserDefaults.standard.bool(forKey: "didOfferLogin") {
                UserDefaults.standard.set(true, forKey: "didOfferLogin")
                try? SMAppService.mainApp.register()
            }
        } else {
            lastError = "Setup did not finish. Right-click › Set Up Permission… to try again."
        }
        refresh()
        return ok
    }

    // MARK: Clicks

    @objc func clicked() {
        let e = NSApp.currentEvent
        if e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true {
            item.menu = menu
            item.button?.performClick(nil)
            item.menu = nil
        } else {
            toggle()
        }
    }

    /// Flip Low Power Mode for the power source in use now and leave the other alone,
    /// so an "Only on Battery" setup survives toggling while plugged in.
    func toggle() {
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
        let s = Power.settings()
        let current = Mode(battery: s.battery, ac: s.ac)

        let header = NSMenuItem(title: "Low Power Mode", action: nil, keyEquivalent: "")
        header.isEnabled = false
        m.addItem(header)

        let modes: [Mode] = s.battery == nil ? [.never, .always] : Mode.allCases
        for mode in modes {
            let mi = add(m, mode.title, #selector(choose(_:)))
            mi.representedObject = mode
            mi.state = mode == current ? .on : .off
        }

        m.addItem(.separator())
        if isBundled {
            let login = add(m, "Open at Login", #selector(toggleLogin))
            login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        }
        add(m, "Battery Settings…", #selector(openSettings))
        if !ruleOK { add(m, "Set Up Permission…", #selector(setupFromMenu)) }
        add(m, "Uninstall…", #selector(uninstall))
        m.addItem(.separator())
        add(m, "Quit Low Power Bar", #selector(NSApplication.terminate(_:)), key: "q").target = NSApp
    }

    @discardableResult
    func add(_ m: NSMenu, _ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: action, keyEquivalent: key)
        mi.target = self
        m.addItem(mi)
        return mi
    }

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
        alert.informativeText = "This removes the permission rule (asks for your password) and the login item, then quits. Your current Low Power Mode setting is kept. Afterwards, move Low Power Bar to the Trash."
        alert.addButton(withTitle: "Uninstall")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard Rule.remove() else { return }
        if isBundled { try? SMAppService.mainApp.unregister() }
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
