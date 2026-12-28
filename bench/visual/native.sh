#!/bin/bash
# Opt-in native fixture. Restrict capture and event posting to its own temporary process.
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p .build
tmp="$(mktemp -d "$PWD/.build/visual-fixture.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
cp -R Package.swift Sources Tests "$tmp/"
app="$tmp/Practice.app"
mkdir -p "$app/Contents/MacOS"
cat > "$app/Contents/Info.plist" <<'XML'
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>app.glider.VisualFixture</string>
<key>CFBundleExecutable</key><string>Practice</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
</dict></plist>
XML
swiftc bench/visual/Window.swift -o "$app/Contents/MacOS/Practice"
codesign --force --sign - "$app"
cp bench/visual/native.swift "$tmp/Sources/Glider/main.swift"
python3 - "$tmp/Sources/Glider" <<'PY'
from pathlib import Path
import sys
root = Path(sys.argv[1])
def patch(file, old, new):
    p = root / (file + '.swift')
    text = p.read_text()
    assert text.count(old) == 1, old
    p.write_text(text.replace(old,new))
patch("Executor","event.post(tap: .cghidEventTap)","postToFixture(event)")
patch("Agent","_mode = Published(initialValue: .local)", """_mode = Published(initialValue: .budget)
            _executionMode = Published(initialValue: .drive)
            _privateModeBundleID = Published(initialValue: fixtureID)""")
patch("Agent","focus.pid == fixturePID, mode == .local","focus.pid == fixturePID, mode == .budget")
patch("Agent","fixturePID == nil, let goal = VisualGoal(text)", "fixturePID == fixture.processIdentifier, let goal = VisualGoal(text)")
patch("Agent","let key = KeyStore.load(for: aiProvider) ?? \"\"", "let key = \"\"")
patch("Agent","return cfg.isReady ? cfg : nil", "_ = cfg; return localModel")
PY
swift build --package-path "$tmp" --product Glider >&2
bin="$(swift build --package-path "$tmp" --show-bin-path)"
python3 bench/visual/mock.py "$bin/Glider" "$app/Contents/MacOS/Practice"
