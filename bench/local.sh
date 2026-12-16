#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$1"
mkdir -p "$out"
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
swift build -c release --target GliderCore
bin="$(swift build -c release --show-bin-path)"
swiftc -O -I "$bin" "$bin/GliderCore.o" Sources/Glider/Capture.swift bench/OCRProbe.swift -o "$temp/probe"
"$temp/probe" bench/screens 5 > "$out/labels.csv"
python3 -B bench/check_lists.py bench "$temp/probe" > "$out/lists.csv"
