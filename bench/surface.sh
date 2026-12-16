#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swift build -c release --target GliderCore >&2
bin="$(swift build -c release --show-bin-path)"
swiftc -O -I "$bin" "$bin/GliderCore.o" Sources/Glider/Capture.swift bench/Surface.swift -o "$tmp/surface"
"$tmp/surface"
