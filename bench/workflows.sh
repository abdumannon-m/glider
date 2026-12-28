#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mode="${1:---offline}"
case "$mode" in
    --offline) python3 bench/isolated.py Sources/Glider "$tmp" ;;
    --live) swiftc -O bench/SuiteFixture.swift -o "$tmp/test-window" ;;
    *) echo "Usage: $0 [--offline|--live]" >&2; exit 2 ;;
esac
swift build -c release --target GliderCore >&2
bin="$(swift build -c release --show-bin-path)"
sources=()
for f in Sources/Glider/*.swift; do
    case "$f" in */main.swift|*/SelfTest.swift) continue;; esac
    if [[ "$mode" == --offline ]]; then
        case "$f" in */Agent.swift|*/Controls.swift|*/WindowIndex.swift|*/Executor.swift) continue;; esac
    fi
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
if [[ "$mode" == --offline ]]; then
    sources+=("$tmp"/*.swift)
else
    sources+=(bench/Suite.swift)
fi
swiftc -O -whole-module-optimization "${include_flags[@]}" "${core_objs[@]}" "${sources[@]}" -o "$tmp/check"
report="bench/results/workflows-${mode#--}.csv"
mkdir -p bench/results
echo "version,layout,trial,kind,command,pass,wrong,partial,total_ms,first_ms,controls_ms,approvals,api_usd" > "$tmp/rows"
run_layout() {
    echo "Checking $1" >&2
    if [[ "$mode" == --live ]]; then sleep 0.35; fi
    if ! "$tmp/check" milestone "$@" >> "$tmp/rows"; then
        cp "$tmp/rows" "$report.partial"
        echo "Run interrupted. Incomplete results saved to $report.partial" >&2
        exit 1
    fi
}
run_layout editor "Preview mode" "Preview limits" "Show annotations" "Show annotation count" "Line numbers" Project Author
run_layout mail "Thread view" "Unread only" "Compact mode" "Show badges" "Show sender" Subject Recipient
run_layout sheet "Grid lines" "Row headers" "Column headers" "Freeze rows" "Freeze columns" Sheet Range
run_layout calendar "Week numbers" "Weekend days" "Show reminders" "Show birthdays" "Travel time" Event Location
run_layout browser "Reader mode" "Sidebar" "Tab groups" "Page zoom" "Tab overview" Address Search
mv "$tmp/rows" "$report"
python3 bench/workflow_summary.py "$report"
