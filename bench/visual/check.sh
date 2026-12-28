#!/bin/bash
# Only the scratch build has its event sink replaced. No physical events, Mac screenshots or remote model.
set -euo pipefail
cd "$(dirname "$0")/../.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cp -R Package.swift Sources Tests "$tmp/"
cp bench/visual/main.swift "$tmp/Sources/Glider/main.swift"
python3 - "$tmp/Sources/Glider/Executor.swift" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
s = p.read_text()
assert s.count("event.post(tap: .cghidEventTap)") == 1
s = s.replace("event.post(tap: .cghidEventTap)", "recordedEvents.append(event)")
assert ".post(" not in s
p.write_text(s)
PY
swift build --package-path "$tmp" --product Glider >&2
bin="$(swift build --package-path "$tmp" --show-bin-path)"
python3 bench/visual/mock.py "$bin/Glider"
