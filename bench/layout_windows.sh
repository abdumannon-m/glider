#!/bin/bash
# Two temporary resizable fixture windows. The test copy can resolve only the two PIDs it launched.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
cleanup() {
    if [[ -n "$left" ]]; then kill "$left" 2>/dev/null || true; fi
    if [[ -n "$right" ]]; then kill "$right" 2>/dev/null || true; fi
    rm -rf "$tmp"
}
left=""
right=""
trap cleanup EXIT
cp -R Sources Tests Package.swift "$tmp/"
cd "$tmp"
sed -i '' 's/\[.titled, .closable\]/[.titled, .closable, .resizable]/' Sources/GliderFixture/main.swift
python3 - <<'PY'
from pathlib import Path
p=Path("Sources/Glider/DirectActions.swift")
s=p.read_text()
a=s.index("        let canonical",s.index("    private func ensureApp("))
b=s.index("    private func positionApp",a)
s=s[:a]+'''        let args = CommandLine.arguments
        guard let pid = Int32(args[rawName == "Fixture A" ? 1 : 2]),
              ["Fixture A","Fixture B"].contains(rawName),
              let app = NSRunningApplication(processIdentifier:pid),
              app.executableURL?.lastPathComponent == "GliderFixture",
              let w = AX.primaryWindow(pid: pid), AX.title(w) == "Glider Fixture"
        else { return nil }
        return app
    }

'''+s[b:]
p.write_text(s)
PY
cat >Sources/Glider/main.swift <<'SWIFT'
import AppKit
import GliderCore
let application = NSApplication.shared
application.setActivationPolicy(.prohibited)
Task { @MainActor in
    guard AXIsProcessTrusted() else { print("Missing Accessibility"); exit(2) }
    let agent = Agent(fixturePID: getpid())
    agent.isOn = true
    let answer = Task { @MainActor in
        while !Task.isCancelled {
            if agent.pending?.reason == "Arrange windows?" { agent.answer(true) }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }
    for order in [["Fixture A","Fixture B"],["Fixture B","Fixture A"]] {
        let command = NaturalIntent.windowLayout(.split(left: order[0], right: order[1]))
        let start = ProcessInfo.processInfo.systemUptime
        guard let message = try? await agent.natural(command, nil, 0), message.hasPrefix("Split view:") else {
            print("Failed geometry check"); exit(1)
        }
        let first = AX.windowFrame(pid: Int32(CommandLine.arguments[1])!)!
        let second = AX.windowFrame(pid: Int32(CommandLine.arguments[2])!)!
        guard (first.midX < second.midX) == (order[0] == "Fixture A"),
              abs(first.midX - second.midX) >= min(first.width,second.width) - 3 else { exit(1) }
        print("PASS",order.joined(separator:" / "),Int((ProcessInfo.processInfo.systemUptime-start)*1000),"ms")
    }
    answer.cancel()
    exit(0)
}
application.run()
SWIFT
swift build >&2
bin="$(swift build --show-bin-path)"
"$bin/GliderFixture" "$tmp/a" &
left=$!
"$bin/GliderFixture" "$tmp/b" &
right=$!
sleep 1
"$bin/Glider" "$left" "$right"
