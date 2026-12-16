#!/bin/bash
# Usage: bash bench/fixture_ab.sh /path/to/original/glider /path/to/results
# Start only our isolated fixture. Global mouse events are never posted by either runner.
set -euo pipefail
cd "$(dirname "$0")/.."
baseline="$(cd "$1" && pwd)"
mkdir -p "$2"
out="$(cd "$2" && pwd)"
tmp="$(mktemp -d)"
fixture=""
cleanup() { if [ -n "$fixture" ]; then kill "$fixture" 2>/dev/null || true; fi; rm -rf "$tmp"; }
trap cleanup EXIT
swift build -c release --product GliderFixture >&2
bin="$(swift build -c release --show-bin-path)"
for mode in after before; do
    repo="$PWD"
    if [ "$mode" = before ]; then repo="$baseline"; fi
    mkdir "$tmp/$mode"
    cp -R "$repo/Sources" "$repo/Package.swift" "$repo/Tests" "$tmp/$mode/"
    target="$tmp/$mode/Sources/Glider"
    echo >> "$target/Agent.swift"
    cat bench/FixtureProbe.swift >> "$target/Agent.swift"
    # Original mouse events are evaluated only against this fixture process.
    sed -i '' 's/event.post(tap: .cghidEventTap)/fixtureEvent(event)/' "$target/Executor.swift"
    ! grep -F 'event.post(tap:' "$target/Executor.swift" || exit 1
    cat > "$target/main.swift" <<'SWIFT'
import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
Task { @MainActor in
    do { try await Agent.probe(CommandLine.arguments); exit(0) }
    catch { fputs(error.localizedDescription+"\n",stderr); exit(1) }
}
app.run()
SWIFT
    (
        cd "$tmp/$mode"
        flags=(-Xswiftc -DLOCALPROBE)
        if [ "$mode" = before ]; then flags=(-Xswiftc -DBASELINE); fi
        swift build -c release --product Glider "${flags[@]}" >&2
        cp "$(swift build -c release --show-bin-path)/Glider" "$tmp/runner-$mode"
    )
done
for mode in after before; do
    "$bin/GliderFixture" "$tmp/$mode.txt" --benchmark >"$tmp/fixture.log" 2>&1 &
    fixture=$!
    "$tmp/runner-$mode" --bench "$fixture" "$tmp/$mode.txt" > "$out/$mode.csv"
    kill "$fixture" || true
    wait "$fixture" 2>/dev/null || true
    fixture=""
done
