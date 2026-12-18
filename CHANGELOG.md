# Changelog

## 1.4.1 (2026-12-18)
- Warns when your Mac is plugged in, below the charge limit and not charging for more than a couple of minutes. batt can leave charging off after the Mac sleeps, so a battery could drain on the charger. The warning offers **Resume Charging** (charges to the limit now and stops batt turning charging off before sleep), **Turn Off Charge Limit** or **Ignore**, and the menu shows **Plugged In but Not Charging** with **Resume Charging** until it's fixed.

## 1.4.0 (2026-12-11)
- Updates inside the app. Low Power Bar checks GitHub at launch and once a day. When a new version is out it shows what's new with **Install and Relaunch**, **Later** and **Skip This Version**, and the menu shows **Update Available** until you install it. Installing downloads the DMG, checks it's Low Power Bar at the right version with a valid signature, swaps it in and reopens. No trip to GitHub, no "Open Anyway" again.
- **Options › Check for Updates…** checks any time.
- Homebrew source installs are told to run `brew upgrade lowpowerbar`; the cask is marked `auto_updates`.

## 1.3.0 (2026-12-11)
- Charge Limit for macOS Sequoia and earlier, through [batt](https://github.com/charlie0129/batt): 80/85/90/95% or Off, "Charge to 100% Once", and "Charging to / Charged to 80% Limit" in the menu. The section explains how to install batt when it's missing.

## 1.2.1 (2026-12-11)
- Fix: battery condition and maximum capacity now match System Settings and System Information. 1.1.0 and 1.2.0 estimated them from raw battery-controller values and could show "Normal" and a higher capacity than macOS reports.

## 1.2.0 (2026-12-11)
- Clicking the battery opens the menu, like the system battery icon. Low Power Mode is switched from the menu.
- The percentage is always inside the battery. Removed the Show Percentage, Percentage Inside Battery and Click Opens This Menu options.

## 1.1.0 (2026-12-11)
- Battery status, so the app can replace the system battery icon: percentage inside the battery (macOS 27 Golden Gate style), fill matching the charge, bolt while charging, plug when on power, yellow in Low Power Mode, red when low.
- Menu shows time remaining or until full, power source, battery condition, capacity and cycle count.
- Low Power Mode schedule moved to a "Turn On Automatically" submenu.
- Open at Login is turned on at first launch.

## 1.0.0 (2026-12-11)
- First release: one-click Low Power Mode switch for the menu bar.
- Changes only the current power source, so "Only on Battery" survives toggling while plugged in.
- Same four modes as System Settings › Battery.
- One-time password prompt installs a sudoers rule limited to `pmset lowpowermode 0/1`.
- DMG and Homebrew (cask and source formula).
