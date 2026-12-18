#!/bin/bash
# Package build/Glider.app into Glider-macOS.dmg, Glider-<tag>-macos.zip, and SHA256SUMS.
set -euo pipefail
cd "$(dirname "$0")/.."

TAG="${1:-v1.0.0}"
APP="build/Glider.app"
DMG="build/Glider-macOS.dmg"
ZIP="build/Glider-${TAG}-macos.zip"
SUMS="build/SHA256SUMS"

if [ ! -d "$APP" ]; then
  GLIDER_ADHOC=1 bash scripts/build-app.sh
fi

rm -f "$DMG" "$ZIP" "$SUMS"

# 1. Clean zip archive
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

# 2. Drag-to-Applications DMG
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/Glider.app"
ln -s /Applications "$STAGE/Applications"

hdiutil create \
  -volname "Glider" \
  -srcfolder "$STAGE" \
  -ov \
  -format UDZO \
  "$DMG" >/dev/null

# 3. SHA-256 checksums for verified one-line installation
(
  cd build
  shasum -a 256 "Glider-macOS.dmg" "Glider-${TAG}-macos.zip" > SHA256SUMS
)

echo "Packaged:"
ls -lh "$DMG" "$ZIP" "$SUMS"
cat "$SUMS"
