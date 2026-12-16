"""Print aggregate latency and estimated cost. Never print raw command, app or message content."""
from collections import Counter
import json
from math import ceil
import os
from pathlib import Path
from statistics import median
import sys

def read_history(roots):
    seen = set()
    totals = Counter()
    turns = []
    for root in roots:
        for path in sorted(root.expanduser().glob("session-*/session.jsonl")):
            path = path.resolve()
            if path in seen:
                continue
            seen.add(path)
            totals["sessions"] += 1
            submitted, ended = set(), {}
            with path.open(encoding="utf8") as f:
                for line in f:
                    try:
                        event = json.loads(line)
                    except json.JSONDecodeError:
                        totals["incomplete lines"] += 1
                        continue
                    key = event.get("turn")
                    if event.get("type") == "turn_start":
                        submitted.add(key)
                    elif event.get("type") == "turn_end":
                        ended[key] = event
            totals["sessions with submissions"] += bool(submitted)
            totals["submitted"] += len(submitted)
            totals["unfinished"] += len(submitted - ended.keys())
            turns.extend(ended[k] for k in submitted & ended.keys())
    return totals, turns

def stats(rows):
    known = [r["estimated_usd"] for r in rows if isinstance(r.get("estimated_usd"),(float,int))]
    print(f"{len(rows)} completed log records, {sum(bool(r.get('cancelled')) for r in rows)} cancellations")
    if known:
        print(f"Estimated API cost \u0024{sum(known):.8f} across {len(known)} costed turns, \u0024{sum(known)/len(known):.8f} per turn")
    print(f"{sum(bool(r.get('used_preparation')) for r in rows)} used preparation")
    for field in ("speech_end_to_submit_ms", "speech_end_to_dispatch_ms", "speech_end_to_end_ms"):
        values = sorted(r[field] for r in rows if isinstance(r.get(field), (int,float)))
        if values:
            print(f"{field}  n={len(values)}  median={median(values):.1f}  p95={values[ceil(len(values)*.95)-1]:.1f}")

if __name__ == "__main__":
    roots = list(map(Path,sys.argv[1:])) or [
        Path(os.environ.get("GLIDER_RECORD_DIR") or Path.home() / "Library/Application Support/Glider/voice-sessions"),
        Path.home() / ".gemini/antigravity/scratch/glider-workspace/voice-sessions"
    ]
    totals, rows = read_history(roots)
    for key, n in totals.items():
        print(key,n)
    stats(rows)
    for route in sorted({r["routes"][0] for r in rows if r.get("routes")}):
        print("\nFirst route",route)
        stats([r for r in rows if r.get("routes") and r["routes"][0] == route])
