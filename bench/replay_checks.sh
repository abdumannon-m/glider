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
core_objs=()
if [ -f "$bin/GliderCore.o" ]; then
    core_objs=("$bin/GliderCore.o")
elif [ -d "$bin/GliderCore.build" ]; then
    while IFS= read -r -d '' obj; do
        core_objs+=("$obj")
    done < <(find "$bin/GliderCore.build" -name '*.o' -print0)
fi
include_flags=(-I "$bin")
if [ -d "$bin/Modules" ]; then
    include_flags+=(-I "$bin/Modules")
fi
swiftc -O -whole-module-optimization "${include_flags[@]}" "${core_objs[@]}" "${sources[@]}" "$tmp"/{Controls,Agent,WindowIndex,Executor}.swift bench/ReplayChecks.swift -o "$tmp/check"
"$tmp/check"
