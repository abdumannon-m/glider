#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
printf 'version,case,correct_pair_and_order\n'
for v in 0.5 0.6; do
    root="$PWD"
    if [[ "$v" == 0.5 ]]; then root="$1"; fi
    swift build --package-path "$root" --scratch-path "$tmp/$v" --target GliderCore -c release >&2
    bin="$(swift build --package-path "$root" --scratch-path "$tmp/$v" -c release --show-bin-path)"
    swiftc -O -I "$bin" "$bin/GliderCore.o" bench/LayoutReplay.swift -o "$tmp/test"
    "$tmp/test" "$v"
done
