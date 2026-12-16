#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
python3 bench/isolated.py Sources/Glider "$tmp"
swift build -c release --target GliderCore >&2
bin="$(swift build -c release --show-bin-path)"
sources=()
for f in Sources/Glider/*.swift; do
    case "$f" in */main.swift|*/SelfTest.swift|*/Agent.swift|*/Controls.swift|*/WindowIndex.swift|*/Executor.swift) continue;; esac
    sources+=("$f")
done
swiftc -O -whole-module-optimization -I "$bin" "$bin/GliderCore.o" "${sources[@]}" "$tmp"/{Controls,Agent,WindowIndex,Executor}.swift bench/ReplayChecks.swift -o "$tmp/check"
"$tmp/check"
