#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
old="$(cd "$1" && pwd)"
tmp="${2:-$(mktemp -d)}"
if [[ $# -lt 2 ]]; then trap 'rm -rf "$tmp"' EXIT; fi
mkdir -p "$tmp"
if [[ "${ISOLATED:-0}" != "1" ]]; then swiftc -O bench/SuiteFixture.swift -o "$tmp/test-window"; fi
build_probe(){
    local root="$1" version="$2" bin
    swift build --package-path "$root" --scratch-path "$tmp/pkg$version" -c release --target GliderCore >&2
    bin="$(swift build --package-path "$root" --scratch-path "$tmp/pkg$version" -c release --show-bin-path)"
    local files=()
    if [[ "${ISOLATED:-0}" == "1" ]]; then
        python3 bench/isolated.py "$root/Sources/Glider" "$tmp/test$version"
        files+=("$tmp/test$version/"*.swift)
    fi
    for f in "$root"/Sources/Glider/*.swift; do
        if [[ "${ISOLATED:-0}" == "1" && ( "$f" == */Controls.swift || "$f" == */Executor.swift || "$f" == */Agent.swift ) ]]; then continue; fi
        if [[ "${ISOLATED:-0}" == "1" && "$f" == */WindowIndex.swift ]]; then continue; fi
        [[ "$f" == */main.swift || "$f" == */SelfTest.swift ]] || files+=("$f")
    done
    if [[ "${ISOLATED:-0}" != 1 ]]; then files+=(bench/Suite.swift); fi
    swiftc -O -whole-module-optimization -I "$bin" "$bin/GliderCore.o" "${files[@]}" -o "$tmp/probe$version"
}
build_probe "$old" 05
build_probe "$PWD" 06
echo "version,layout,trial,kind,command,pass,wrong,partial,total_ms,first_ms,controls_ms,approvals,api_usd"
run_pair(){
    local order="$1"
    shift
    for version in $order; do
        echo "Testing $version $1" >&2
        for attempt in 1 2 3; do
            part="$tmp/$version-$1-$attempt.csv"
            if "$tmp/probe$version" "0.${version:1}" "$@" > "$part" 2>"$part.log"; then
                cat "$part"
                break
            fi
            cat "$part.log" >&2
            if [[ "$attempt" == 3 ]] || ! grep -Ei 'fixture covered|focus|lost test window|fixture unavailable|lost fixture' "$part.log" >/dev/null; then exit 1; fi
            echo "Interrupted $version $1, restarting this fixture" >&2
            sleep 1
        done
    done
}
run_pair "05 06" editor "Preview mode" "Preview limits" "Show annotations" "Show annotation count" "Line numbers" Project Author
run_pair "06 05" mail "Thread view" "Unread only" "Compact mode" "Show badges" "Show sender" Subject Recipient
run_pair "05 06" sheet "Grid lines" "Row headers" "Column headers" "Freeze rows" "Freeze columns" Sheet Range
run_pair "06 05" calendar "Week numbers" "Weekend days" "Show reminders" "Show birthdays" "Travel time" Event Location
run_pair "05 06" browser "Reader mode" "Sidebar" "Tab groups" "Page zoom" "Tab overview" Address Search
run_pair "06 05" audio "Studio mode" "Noise reduction" "Echo reduction" "Channel 1" "Channel 10" Album Artist
