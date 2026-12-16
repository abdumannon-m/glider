"""Recompute paired A/B numbers from bench/compare.sh CSV."""
import csv
from math import ceil
from statistics import median
import sys

rows = list(csv.DictReader(open(sys.argv[1], encoding="utf-8")))
versions = sorted({r["version"] for r in rows}, key=lambda v: [int(p) for p in v.split(".")])
assert len(versions) == 2, f"Expected 2 versions, got {versions}"
old_v, new_v = versions
def key(r):
    return (r["layout"], int(r["trial"]), r["command"], r["kind"])
data = {v:{key(r):r for r in rows if r["version"] == v} for v in versions}
keys = set(data[old_v])
assert keys == set(data[new_v]) and len(rows) == 2 * len(keys) and len(keys) > 0
def passing(v):
    return {k for k,t in data[v].items() if t["pass"] == "1"}
def stats(group, field):
    values = sorted(float(t[field]) for t in group if t[field])
    if not values:
        return "—"
    return "%.2f / %.2f" % (median(values), values[ceil(.95 * len(values))-1])
positive = {k for k in keys if k[3] != "guard"}
shared = positive & passing(old_v) & passing(new_v)
print("Replay timings exclude UI work. Do not interpret those figures as desktop speedups.")
print("Matched by layout, trial, command and category. Latencies are median / nearest-rank p95 in milliseconds.")
print("set,version,passed,total,wrong,partial,elapsed,dispatch,api_usd")
for name, sample in [("positive",positive), ("both",shared)] + [
        (kind, {k for k in keys if k[3] == kind}) for kind in sorted({k[3] for k in keys})]:
    for v in versions:
        subset = [data[v][k] for k in sample]
        good = [t for t in subset if t["pass"] == "1"]
        print(name,v,len(good),len(sample),sum(int(t["wrong"]) for t in subset),
              sum(int(t["partial"]) for t in subset),stats(good,"total_ms"),
              stats(good,"first_ms"), sum(float(t["api_usd"]) for t in subset),sep=",")
for stage in ["total_ms","first_ms","controls_ms"]:
    nums = [median(float(data[v][k][stage]) for k in shared if data[v][k][stage]) for v in versions]
    print(stage, *(round(x,3) for x in nums), "%.2fx %.1f%% less time" % (nums[0]/nums[1],100*(1-nums[1]/nums[0])))
print("Changed outcomes: gains",len(passing(new_v) - passing(old_v)),"losses",len(passing(old_v) - passing(new_v)))
