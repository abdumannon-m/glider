#!/bin/bash
# Build with a test entry point and make four requests to a local stub.
set -euo pipefail
cd "$(dirname "$0")/../.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cp -R Package.swift Sources Tests "$tmp/"
cp bench/session/main.swift "$tmp/Sources/Glider/main.swift"
swift build --package-path "$tmp" --product Glider >&2
bin="$(swift build --package-path "$tmp" --show-bin-path)"
python3 bench/session/mock.py "$bin/Glider"
