# Low Power Bar

Your battery status and Low Power Mode controls in one menu bar icon, so it can replace the system battery icon.

- **Battery percentage inside the battery**, like macOS 27 Golden Gate and iOS.
- The icon fills to your real charge, shows a bolt while charging and a plug when plugged in, turns **yellow in Low Power Mode** and red when low.
- **Click** the battery for the menu: percentage, time remaining or until full, power source, a **Low Power Mode** switch, the same Low Power Mode schedule as System Settings (*Never*, *Always*, *Only on Battery*, *Only on Power Adapter*), and battery condition, maximum capacity and cycle count (the same figures System Settings shows), and an optional **charge limit** (see below).
- The Low Power Mode switch changes only the power source you're on now, so an *Only on Battery* setup survives a quick toggle while plugged in.
- It's tiny: about 25 MB of memory and no CPU when idle. It only wakes up when macOS reports a battery change or you click it.

To avoid two battery icons, turn off the system one: **System Settings › Control Center › Battery › Show in Menu Bar** (on macOS 13: Control Centre › Battery › Show in Menu Bar).

Made for **macOS 13 Ventura, 14 Sonoma and 15.0 Sequoia**, which have no quick Low Power Mode switch: there you have to go to System Settings › Battery every time. Universal app for Apple Silicon and Intel.

> **On macOS Sequoia 15.1 or later (including macOS 26 Tahoe)** you can already switch Energy Mode from Control Center ([Apple: About Power Modes on your Mac](https://support.apple.com/en-us/101613)). Low Power Bar still works there if you want the Golden Gate battery look and Low Power Mode in one icon.

## Install

### Download (DMG)

1. Download `LowPowerBar-x.y.z.dmg` from the [latest release](https://github.com/Retromadee/LowPowerBar/releases/latest).
2. Open it and drag **Low Power Bar** into **Applications**.
3. Open it from Applications. macOS will block it the first time, because the app isn't notarized by Apple (that needs a paid developer account). To allow it:
   - Open **System Settings › Privacy & Security**, scroll down and click **Open Anyway** next to "Low Power Bar", then confirm.
4. Click **Continue** and enter your Mac password once (see [Permission](#permission)).

### Homebrew

App (same as the DMG):

```sh
brew tap retromadee/lowpowerbar https://github.com/Retromadee/LowPowerBar
brew install --cask retromadee/lowpowerbar/lowpowerbar
```

Or build it from source on your own Mac. This needs no Gatekeeper approval, because the app is compiled on your machine:

```sh
brew tap retromadee/lowpowerbar https://github.com/Retromadee/LowPowerBar
brew install --formula retromadee/lowpowerbar/lowpowerbar
brew services start retromadee/lowpowerbar/lowpowerbar   # start now and at every login
```

## Charge Limit (80%)

macOS Sequoia and earlier have no charge limit (Apple added one in macOS Tahoe 26.4). Low Power Bar adds one through [batt](https://github.com/charlie0129/batt), a free open source tool that controls the charging hardware. Install batt once:

```sh
brew install batt
sudo brew services start batt
```

Then click the battery › **Charge Limit** and pick 80%, 85%, 90%, 95% or Off. While the limit holds, the menu shows "Charged to 80% Limit", and **Charge to 100% Once** gives you a full charge before a trip without changing the limit.

Low Power Bar only runs batt's commands. batt's own service does the charge control and keeps up with Apple's firmware changes. It runs on Apple Silicon MacBooks. To remove it: set the limit to Off, then run `sudo brew services stop batt && brew uninstall batt`.

## Updates

Low Power Bar checks for a new version at launch and once a day. When one is out, it shows what's new and offers **Install and Relaunch**: it downloads the update, swaps it in and reopens, without going to GitHub. You can also use **Options › Check for Updates…**. The check asks GitHub for the latest release number and nothing else; no data about you is sent. Installed from source with Homebrew? Run `brew upgrade lowpowerbar`.

## Permission

macOS only lets an administrator change Low Power Mode (`pmset`). On first launch, Low Power Bar asks for your password once and adds `/etc/sudoers.d/lowpowerbar`. That rule lets your user run exactly these commands without a password:

```
/usr/bin/pmset -a|-b|-c lowpowermode 0|1
```

Nothing else gets admin rights. The rule is checked with `visudo` before it's installed.

## Uninstall

Click the battery › Options › **Uninstall…**. This removes the permission rule and the login item and quits the app. Then move the app to the Trash, or run `brew uninstall --cask lowpowerbar` (or `brew services stop retromadee/lowpowerbar/lowpowerbar && brew uninstall --formula lowpowerbar`).

## Build it yourself

Needs the Xcode Command Line Tools (`xcode-select --install`).

```sh
./scripts/build.sh          # build/LowPowerBar.app and build/LowPowerBar-<version>.dmg
```

## License

MIT
