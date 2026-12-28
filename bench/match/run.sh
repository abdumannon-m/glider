#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
root="$PWD"
work="$root/.build/match"
if [[ ! -x /System/Applications/Chess.app/Contents/Resources/sjeng.ChessEngine ]]; then
    echo "Requires the Sjeng executable included with Apple Chess." >&2
    exit 1
fi
if ! "$work/env/bin/python" -c 'import chess, chess.pgn' 2>/dev/null; then
    echo "Set up the practice environment first. See BENCHMARKS.md." >&2
    exit 1
fi
echo "Live OpenAI benchmark. Sends practice-board images and incurs API charges." >&2
project=$(mktemp -d "$work/project.XXXXXX")
trap 'rm -rf "$project"' EXIT
cp -R Package.swift Sources Tests "$project/"
cp bench/match/main.swift "$project/Sources/Glider/main.swift"
swift build --package-path "$project" --product Glider > "$work/build.log" 2>&1 || { tail -40 "$work/build.log"; exit 1; }
run=$(mktemp -d "$work/game.XXXXXX")
echo "$run"
cd "$run"
"$project/.build/debug/Glider" "$work/env/bin/python" "$root/bench/match/referee.py" | tee match.log
"$work/env/bin/python" "$root/bench/match/verify.py" game.pgn
