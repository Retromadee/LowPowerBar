# Low Power Bar

Your battery status and a one-click Low Power Mode switch in one menu bar icon, so it can replace the system battery icon.

- **Battery percentage inside the battery**, like macOS 27 Golden Gate and iOS. You can switch to the classic look with the number beside the battery (Options › Percentage Inside Battery), or hide the number.
- The icon fills to your real charge, shows a bolt while charging and a plug when plugged in, turns **yellow in Low Power Mode** and red when low.
- **Click** to turn Low Power Mode on or off. **Right-click** for the menu: percentage, time remaining or until full, power source, battery condition, capacity and cycle count, and the same Low Power Mode schedule as System Settings (*Never*, *Always*, *Only on Battery*, *Only on Power Adapter*). Prefer clicking to open the menu? Turn on Options › Click Opens This Menu.
- A click changes Low Power Mode only for the power source you're on now, so an *Only on Battery* setup survives a quick toggle while plugged in.
- It's tiny: about 25 MB of memory and no CPU when idle. It only wakes up when macOS reports a battery change or you click it.

To avoid two battery icons, turn off the system one: **System Settings › Control Center › Battery › Show in Menu Bar** (on macOS 13: Control Centre › Battery › Show in Menu Bar).

Made for **macOS 13 Ventura, 14 Sonoma and 15.0 Sequoia**, which have no quick Low Power Mode switch: there you have to go to System Settings › Battery every time. Universal app for Apple Silicon and Intel.

> **On macOS Sequoia 15.1 or later (including macOS 26 Tahoe)** you probably don't need this. Apple added an Energy Mode control to Control Center ([Apple: About Power Modes on your Mac](https://support.apple.com/en-us/101613)). Low Power Bar still runs there if you prefer one click to opening Control Center.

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

## Permission

macOS only lets an administrator change Low Power Mode (`pmset`). On first launch, Low Power Bar asks for your password once and adds `/etc/sudoers.d/lowpowerbar`. That rule lets your user run exactly these commands without a password:

```
/usr/bin/pmset -a|-b|-c lowpowermode 0|1
```

Nothing else gets admin rights. The rule is checked with `visudo` before it's installed.

## Uninstall

Right-click the bolt › **Uninstall…**. This removes the permission rule and the login item and quits the app. Then move the app to the Trash, or run `brew uninstall --cask lowpowerbar` (or `brew services stop retromadee/lowpowerbar/lowpowerbar && brew uninstall --formula lowpowerbar`).

## Build it yourself

Needs the Xcode Command Line Tools (`xcode-select --install`).

```sh
./scripts/build.sh          # build/LowPowerBar.app and build/LowPowerBar-<version>.dmg
```

## License

MIT
