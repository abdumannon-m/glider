#!/bin/bash
# Experiment 1, free local arm: replay recorded speech into Glider and time end of speech ->
# first correct action on the benchmark fixture. No network, no API keys, no cost.
#
# Usage: bash bench/speech/run.sh [repeats=3] [arms=speech,typed]
# First run: macOS asks once to allow Speech Recognition for "Glider Speech Bench". Click Allow.
# Results: bench/results/speech-<time>/results.csv and summary.txt
set -euo pipefail
cd "$(dirname "$0")/../.."
repeats="${1:-3}"
arms="${2:-speech,typed}"
py=bench/.venv/bin/python
[ -x "$py" ] || py=python3
[ -f bench/speech/manifest.json ] || "$py" -B bench/speech/make_clips.py
out="bench/results/speech-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
tmp="$(mktemp -d)"
jobs="$tmp/jobs"
mkdir -p "$jobs"
fixture=""
cleanup() {
    touch "$jobs/quit" 2>/dev/null || true
    if [ -n "$fixture" ]; then kill "$fixture" 2>/dev/null || true; fi
    sleep 0.3
    pkill -f "$tmp/Glider Speech Bench.app" 2>/dev/null || true
    rm -rf "$tmp"
}
trap cleanup EXIT

echo "Building fixture and runner..." >&2
swift build -c release --product GliderFixture >&2
bin="$(swift build -c release --show-bin-path)"

# Runner: a scratch copy of Glider whose real Agent code is driven by the probe.
mkdir "$tmp/src"
cp -R Sources Package.swift Tests "$tmp/src/"
target="$tmp/src/Sources/Glider"
{ echo; cat bench/FixtureProbe.swift; echo; cat bench/speech/SpeechProbe.swift; } >> "$target/Agent.swift"
# Never post global mouse events: route any fallback click to the fixture only.
sed -i '' 's/event.post(tap: .cghidEventTap)/fixtureEvent(event)/' "$target/Executor.swift"
! grep -F 'event.post(tap:' "$target/Executor.swift" || { echo "Executor still posts global events" >&2; exit 1; }
cat > "$target/main.swift" <<'SWIFT'
import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
Task { @MainActor in
    do { try await Agent.speechProbe(CommandLine.arguments); exit(0) }
    catch { fputs(error.localizedDescription+"\n",stderr); exit(1) }
}
app.run()
SWIFT
( cd "$tmp/src" && swift build -c release --product Glider -Xswiftc -DLOCALPROBE >&2 \
  && cp "$(swift build -c release --show-bin-path)/Glider" "$tmp/runner" )

# Feeder: its own app bundle so macOS can grant it Speech Recognition.
app="$tmp/Glider Speech Bench.app"
mkdir -p "$app/Contents/MacOS" "$tmp/feeder"
cp bench/speech/Feeder.swift "$tmp/feeder/main.swift"
swiftc -O -o "$app/Contents/MacOS/GliderSpeechBench" "$tmp/feeder/main.swift" Sources/GliderCore/*.swift >&2
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>GliderSpeechBench</string>
<key>CFBundleIdentifier</key><string>app.glider.speechbench</string>
<key>CFBundleName</key><string>Glider Speech Bench</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Glider's speech test turns recorded test clips into text on this Mac. Nothing leaves the Mac.</string>
</dict></plist>
PLIST
identity="$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ {print $2; exit}')"
# A stable signing identity keeps the Speech Recognition grant across rebuilds.
codesign --force --sign "${identity:--}" "$app" >&2

open -n -g "$app" --args "$jobs"
echo "Waiting for Speech Recognition permission (click Allow if macOS asks)..." >&2
for _ in $(seq 1 600); do [ -f "$jobs/status.json" ] && break; sleep 0.1; done
[ -f "$jobs/status.json" ] || { echo "Speech feeder did not start" >&2; exit 1; }
grep -q '"authorized"' "$jobs/status.json" || { echo "Speech Recognition not allowed: $(cat "$jobs/status.json")" >&2; exit 1; }

"$bin/GliderFixture" "$tmp/fixture.txt" --benchmark >"$tmp/fixture.log" 2>&1 &
fixture=$!
sleep 1
"$tmp/runner" --speech "$fixture" "$tmp/fixture.txt" "$jobs" "$PWD/bench/speech/manifest.json" "$repeats" "$arms" \
  > "$out/results.csv"
"$py" -B bench/speech/summarize.py "$out/results.csv" | tee "$out/summary.txt"
echo "Saved $out" >&2
