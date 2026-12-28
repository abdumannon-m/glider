#!/bin/bash
# Live check in your real Safari, without any AI model. Opens its own tabs, then closes them.
# Open Safari first, and do not touch the mouse while it runs: that stops the check.
#   bash bench/live.sh
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swift build -c release --target GliderCore >&2
bin="$(swift build -c release --show-bin-path)"
sources=()
for f in Sources/Glider/*.swift; do
    case "$f" in */main.swift) continue;; esac
    sources+=("$f")
done
core=("$bin/GliderCore.o")
[ -f "${core[0]}" ] || { core=(); while IFS= read -r -d '' o; do core+=("$o"); done < <(find "$bin/GliderCore.build" -name '*.o' -print0); }
include=(-I "$bin")
[ -d "$bin/Modules" ] && include+=(-I "$bin/Modules")
swiftc -O -whole-module-optimization -suppress-warnings "${include[@]}" "${core[@]}" "${sources[@]}" bench/LiveTry.swift -o "$tmp/live"
[ "${1:-}" = "--build-only" ] && { cp "$tmp/live" "$2"; exit 0; }
"$tmp/live" "$@"
