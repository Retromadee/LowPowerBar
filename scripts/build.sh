#!/bin/bash
# Builds a universal (Apple Silicon + Intel) LowPowerBar.app and a DMG into ./build
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:-$(cat VERSION)}"
APP="build/LowPowerBar.app"
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

for arch in arm64 x86_64; do
  swiftc -O -target "$arch-apple-macos13.0" Sources/LowPowerBar/main.swift -o "build/LowPowerBar-$arch"
done
lipo -create build/LowPowerBar-arm64 build/LowPowerBar-x86_64 -output "$APP/Contents/MacOS/LowPowerBar"
rm build/LowPowerBar-arm64 build/LowPowerBar-x86_64

sed "s/__VERSION__/$VERSION/g" Resources/Info.plist > "$APP/Contents/Info.plist"
swift scripts/make-icon.swift build >/dev/null
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf build/AppIcon.iconset

# Ad-hoc signature (no Apple Developer ID). Gatekeeper asks once on first open.
codesign --force --deep --sign - "$APP"

# DMG: app + shortcut to /Applications
STAGE=build/dmg && mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/" && ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Low Power Bar" -srcfolder "$STAGE" -ov -format UDZO \
  "build/LowPowerBar-$VERSION.dmg" >/dev/null
rm -rf "$STAGE"
shasum -a 256 "build/LowPowerBar-$VERSION.dmg"
