#!/bin/sh
# Install Glider — the pure-Swift open-source voice-first macOS assistant — in one line:
#
#   curl -fsSL https://abdumannon-m.github.io/glider/install.sh | sh
#
# What this script does:
#   1. Checks macOS 14+ on Apple Silicon.
#   2. Downloads Glider-macOS.dmg and SHA256SUMS from the latest GitHub release.
#   3. Verifies the SHA-256 checksum BEFORE mounting or installing anything.
#   4. Copies Glider.app to /Applications (or ~/Applications without sudo).
#   5. Clears the download quarantine flag on Glider.app after checksum verification.
#   6. Launches Glider (unless GLIDER_NO_OPEN=1).
#
# Optional environment variables:
#   GLIDER_INSTALL_DIR   Custom destination folder for Glider.app
#   GLIDER_NO_OPEN=1     Skip launching Glider after installation
#   GLIDER_RELEASE_URL   Override release base URL (for mirrors/testing)
set -eu

REPO="abdumannon-m/glider"
DMG_NAME="Glider-macOS.dmg"
SUMS_NAME="SHA256SUMS"

TMP=""
MNT=""

say() { printf '%s\n' "$*"; }
fail() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

cleanup() {
  if [ -n "$MNT" ]; then
    hdiutil detach -quiet "$MNT" >/dev/null 2>&1 || hdiutil detach -force -quiet "$MNT" >/dev/null 2>&1 || true
  fi
  if [ -n "$TMP" ]; then
    rm -rf "$TMP"
  fi
}
trap cleanup EXIT INT TERM

[ "$(uname -s)" = "Darwin" ] || fail "Glider is a native macOS app (requires macOS 14+)."

ver="$(sw_vers -productVersion 2>/dev/null || echo 0)"
major="${ver%%.*}"
[ "$major" -ge 14 ] 2>/dev/null || fail "Glider requires macOS 14.0 or newer (found macOS $ver)."
[ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = "1" ] || fail "The Glider download requires Apple Silicon."
command -v hdiutil >/dev/null 2>&1 || fail "hdiutil not found."
command -v shasum >/dev/null 2>&1 || fail "shasum not found."

BASE="${GLIDER_RELEASE_URL:-https://github.com/$REPO/releases/latest/download}"
BASE="${BASE%/}"

if [ -n "${GLIDER_INSTALL_DIR:-}" ]; then
  DEST="$GLIDER_INSTALL_DIR"
elif [ -w /Applications ]; then
  DEST="/Applications"
else
  DEST="$HOME/Applications"
  say "/Applications is not writable; installing to $DEST"
fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/glider-install.XXXXXX")"

say "Downloading $SUMS_NAME and $DMG_NAME..."
curl -fsSL --proto '=https,file' --proto-redir '=https' --retry 2 -o "$TMP/$SUMS_NAME" "$BASE/$SUMS_NAME" \
  || fail "Could not download $SUMS_NAME from $BASE"
curl -fsSL --proto '=https,file' --proto-redir '=https' --retry 2 -o "$TMP/$DMG_NAME" "$BASE/$DMG_NAME" \
  || fail "Could not download $DMG_NAME from $BASE"

expected="$(awk -v n="$DMG_NAME" '{ f = $2; sub(/^\*/, "", f); if (f == n) { print tolower($1); exit } }' "$TMP/$SUMS_NAME")"
[ -n "$expected" ] || fail "$DMG_NAME not found in $SUMS_NAME; aborted."
[ "${#expected}" -eq 64 ] || fail "Malformed SHA-256 entry for $DMG_NAME; aborted."

actual="$(shasum -a 256 "$TMP/$DMG_NAME" | awk '{print tolower($1)}')"
[ "$actual" = "$expected" ] || fail "Checksum mismatch! Expected $expected, got $actual. Nothing was installed."
say "SHA-256 verified ($DMG_NAME)"

MNT="$TMP/mnt"
mkdir -p "$MNT"
hdiutil attach -nobrowse -readonly -noautoopen -quiet -mountpoint "$MNT" "$TMP/$DMG_NAME" \
  || fail "Could not mount $DMG_NAME"
[ -d "$MNT/Glider.app" ] || fail "Glider.app missing inside $DMG_NAME"

mkdir -p "$DEST" || fail "Cannot create $DEST"
[ -w "$DEST" ] || fail "Cannot write to $DEST"

# Stop running Glider before replacing the app bundle
pkill -x Glider >/dev/null 2>&1 || true
rm -rf "$DEST/Glider.app"
cp -R "$MNT/Glider.app" "$DEST/Glider.app"
xattr -dr com.apple.quarantine "$DEST/Glider.app" >/dev/null 2>&1 || true

say "Installed Glider.app to $DEST/Glider.app"
if [ "${GLIDER_NO_OPEN:-0}" != "1" ]; then
  say "Opening Glider..."
  open "$DEST/Glider.app"
fi
