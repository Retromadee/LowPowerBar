# Development

## Build

Needs the Xcode command line tools (`xcode-select --install`).

```sh
./scripts/build.sh          # build/LowPowerBar.app and build/LowPowerBar-<version>.dmg
```

Or build and run it from source with Homebrew (no Gatekeeper step, because it's compiled on your Mac):

```sh
brew tap retromadee/lowpowerbar https://github.com/Retromadee/LowPowerBar
brew install --formula retromadee/lowpowerbar/lowpowerbar
brew services start retromadee/lowpowerbar/lowpowerbar   # start now and at every login
```

Remove it with `brew services stop retromadee/lowpowerbar/lowpowerbar && brew uninstall --formula lowpowerbar`; update it with `brew upgrade lowpowerbar`.

## The administrator permission

macOS only lets an administrator change Low Power Mode (`pmset`). On first launch, Low Power Bar asks for your password once and adds `/etc/sudoers.d/lowpowerbar`. That rule lets your user run exactly these commands without a password:

```
/usr/bin/pmset -a|-b|-c lowpowermode 0|1
```

Nothing else gets admin rights. The rule is checked with `visudo` before it's installed. **Uninstall…** in the app's menu removes it.

## Charge limit

The charge limit uses [batt](https://github.com/charlie0129/batt), a free, open source tool that controls the charging hardware on Apple Silicon MacBooks. Low Power Bar only runs batt's commands; batt's own service does the charge control and keeps up with Apple's firmware changes. Remove it with: set the limit to Off, then `sudo brew services stop batt && brew uninstall batt`.

## Updates

At launch and once a day the app sends one HEAD request to `github.com/Retromadee/LowPowerBar/releases/latest` and reads the version from the redirect. Installing downloads `LowPowerBar-X.Y.Z.dmg` from the release (keep that file name), checks the bundle id, version and signature, swaps the app and reopens it.
