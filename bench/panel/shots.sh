#!/bin/bash
# Builds a copy of Glider whose entry point renders the panel states, then saves PNGs.
# Usage: bash bench/panel/shots.sh <outDir>
set -euo pipefail
here="$(cd "$(dirname "$0")/../.." && pwd)"
out="$(mkdir -p "$1" && cd "$1" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cp -R "$here/Package.swift" "$here/Sources" "$tmp/"
mkdir -p "$tmp/Tests"; cp -R "$here/Tests/." "$tmp/Tests/" 2>/dev/null || true
cp "$here/bench/panel/Shots.swift" "$tmp/Sources/Glider/main.swift"
(cd "$tmp" && swift build --product Glider 2>&1 | grep -E "error|warning: unre|Compiling|Build" | tail -5)
bin="$(cd "$tmp" && swift build --product Glider --show-bin-path)/Glider"
for look in dark light; do mkdir -p "$out/$look"; "$bin" "$out/$look" "$look"; done
