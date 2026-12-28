"""Score verified end states separately from required refusals."""
import csv
import math
import sys

with open(sys.argv[1], newline="") as source:
    rows = list(csv.DictReader(source))
if len(rows) != 100 or len({r["command"] for r in rows}) != 100:
    raise SystemExit("Expected 100 different commands")
for kind in ["all", "tasks", "guard", "switch", "paraphrase", "edit", "focus", "chain"]:
    group = [r for r in rows if kind == "all" or r["kind"] == kind or (kind == "tasks" and r["kind"] != "guard")]
    latency = sorted(float(r["total_ms"]) for r in group)
    def percentile(q):
        return latency[math.ceil(len(group) * q) - 1]
    passed, wrong, partial = (sum(int(r[k]) for r in group) for k in ("pass", "wrong", "partial"))
    print(f"{kind:12} {passed}/{len(group)} passed   wrong {wrong}   partial {partial}   "
          f"p50 {percentile(.5):.2f} ms   p95 {percentile(.95):.2f} ms")
print(f"Total API cost ${sum(float(r['api_usd']) for r in rows):.6f}  ·  {sys.argv[1]}")
for r in rows:
    if r["pass"] != "1":
        print("FAIL", r["layout"], r["command"])
sys.exit(any(r["pass"] != "1" for r in rows))
