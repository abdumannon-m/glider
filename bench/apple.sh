#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swift build -c release --target GliderCore >&2
bin="$(swift build -c release --show-bin-path)"
sources=()
for f in Sources/Glider/*.swift; do
    if [[ "$f" != "Sources/Glider/main.swift" ]]; then sources+=("$f"); fi
done
swiftc -O -I "$bin" "$bin/GliderCore.o" "${sources[@]}" bench/AppleProbe.swift -o "$tmp/probe"
"$tmp/probe" "$@"
