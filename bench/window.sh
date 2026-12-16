#!/bin/bash
# Offline. Run only against the dedicated fixture.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
fixture=""
cleanup() {
    if [ -n "$fixture" ]; then kill "$fixture" 2>/dev/null || true; wait "$fixture" 2>/dev/null || true; fi
    rm -rf "$tmp"
}
trap cleanup EXIT
swift build -c release --product GliderFixture >&2
swift build -c release --target GliderCore >&2
bin="$(swift build -c release --show-bin-path)"
sources=()
for f in Sources/Glider/*.swift; do
    if [[ "$f" != "Sources/Glider/main.swift" ]]; then sources+=("$f"); fi
done
swiftc -O -I "$bin" "$bin/GliderCore.o" "${sources[@]}" bench/WindowProbe.swift -o "$tmp/probe"
"$bin/GliderFixture" "$tmp/fixture.txt" --window-probe >"$tmp/fixture.log" 2>&1 &
fixture=$!
"$tmp/probe" "$fixture"
