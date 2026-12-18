#!/bin/bash
# Build Glider.app into ./build.
# Signing modes:
#   - Default: uses your first "Apple Development" identity if available, else ad-hoc.
#   - GLIDER_STABLE_SIGN=1: uses/creates a stable local self-signed identity (scripts/local-identity.sh)
#     so macOS keeps Accessibility & Screen Recording permissions across rebuilds even without a paid Apple account.
#   - GLIDER_ADHOC=1: forces clean ad-hoc signing (used for CI and public release archives).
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
keychain_args=()
if [ "${GLIDER_ADHOC:-0}" != "1" ]; then
  if [ "${GLIDER_STABLE_SIGN:-0}" = "1" ]; then
    identity="$(sh scripts/local-identity.sh)"
    keychain_args=(--keychain "$HOME/Library/Keychains/glider-signing.keychain-db")
  else
    identity="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ {print $2; exit}' || true)"
  fi
fi

if [ -n "$identity" ]; then
  if [ "${GLIDER_STABLE_SIGN:-0}" = "1" ]; then
    codesign --force "${keychain_args[@]}" --entitlements Resources/Glider.entitlements --sign "$identity" "$app"
    echo "Signed with stable local identity ($identity)."
  else
    codesign --force --options runtime --entitlements Resources/Glider.entitlements --sign "$identity" "$app"
    echo "Signed with your Apple Development identity."
  fi
else
  codesign --force --entitlements Resources/Glider.entitlements --sign - "$app"
  echo "Signed ad hoc."
fi
codesign --verify --strict "$app" && echo "Built $app"
