#!/bin/bash
# Build Glider.app into ./build. Signs with your first "Apple Development" identity if you have one,
# so macOS keeps Screen Recording and Accessibility switches across rebuilds; otherwise signs ad hoc
# (then macOS may ask for the switches again after each rebuild).
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product Glider
swift build -c release --product GliderFixture
bin="$(swift build -c release --show-bin-path)"

app="build/Glider.app"
pkill -f "$PWD/$app/Contents/MacOS/Glider" 2>/dev/null || true
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Glider" "$app/Contents/MacOS/Glider"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp Resources/GliderLogo.png "$app/Contents/Resources/GliderLogo.png"
cp Resources/MenuBarIcon.png "$app/Contents/Resources/MenuBarIcon.png"
cp "$bin/GliderFixture" build/GliderFixture

identity=""
if [ "${GLIDER_ADHOC:-0}" != "1" ]; then
  identity="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ {print $2; exit}' || true)"
fi
if [ -n "$identity" ]; then
  codesign --force --options runtime --entitlements Resources/Glider.entitlements --sign "$identity" "$app"
  echo "Signed with your Apple Development identity."
else
  codesign --force --entitlements Resources/Glider.entitlements --sign - "$app"
  echo "Signed ad hoc."
fi
codesign --verify --strict "$app" && echo "Built $app"
