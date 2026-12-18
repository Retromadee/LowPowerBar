# Low Power Bar

Your battery and a Low Power Mode switch in one menu bar icon.

## What it does

- Shows your **battery percentage inside the battery**, like on iPhone. It turns yellow in Low Power Mode and red when low.
- **Turns Low Power Mode on or off** in one click, instead of digging through System Settings.
- Shows **time left**, **battery health** and **cycle count**.
- Can **stop charging at 80%** to keep your battery healthy (see below).
- Tiny and quiet: it does nothing until your battery changes or you click it.

Made for macOS 13 Ventura, 14 Sonoma and 15.0 Sequoia, which have no quick Low Power Mode switch. On newer macOS you can already switch it from Control Center, but Low Power Bar still works if you like the look.

## Install

1. Download the **.dmg** file from the [latest release](https://github.com/Retromadee/LowPowerBar/releases/latest).
2. Open it and drag **Low Power Bar** into **Applications**.
3. Open it. The first time, macOS blocks it because it isn't from the App Store. Go to **System Settings › Privacy & Security**, scroll down and click **Open Anyway**.
4. Enter your Mac password once when it asks. This lets it switch Low Power Mode without asking again, and nothing else.

Or with Homebrew:

```sh
brew tap retromadee/lowpowerbar https://github.com/Retromadee/LowPowerBar
brew install --cask retromadee/lowpowerbar/lowpowerbar
```

## How to use it

Click the battery to open the menu, then switch **Low Power Mode** on or off. You can also choose when it turns on by itself: *Always*, *Only on Battery* or *Only on Power Adapter*.

To avoid two battery icons, hide the system one: **System Settings › Control Center › Battery › Show in Menu Bar**, off.

## Stop charging at 80%

This needs a free helper called batt. Open Terminal and run:

```sh
brew install batt
sudo brew services start batt
```

Then click the battery › **Charge Limit** and pick 80%. Before a trip, use **Charge to 100% Once**.

If your Mac is ever plugged in but not charging below the limit, Low Power Bar tells you and offers **Resume Charging**, which also stops it happening again.

## Updates

Updates come inside the app: when there's a new version, it asks and installs it for you.

## Uninstall

Click the battery › **Options › Uninstall…**, then move **Low Power Bar** to the Trash.

---

Free and open source (MIT). Developers: see [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).
