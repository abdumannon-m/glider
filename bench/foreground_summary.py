"""Summarize all complete, paired foreground layouts, including a partial experiment."""
import csv, statistics as st, math, sys
rows = list(csv.DictReader(open(sys.argv[1],encoding='utf8')))
v = tuple(sorted({r['version'] for r in rows}, key=lambda x: [int(p) for p in x.split('.')]))
assert len(v) == 2, f"Expected 2 versions, got {v}"
trials_per_layout = max(int(r["trial"]) for r in rows)
expected_trials = set(range(1, trials_per_layout + 1))
layouts = sorted({r['layout'] for r in rows})
paired = [l for l in layouts if all(
    {int(r["trial"]) for r in rows if r["layout"]==l and r['version']==x} == expected_trials for x in v)]
d = {(r["layout"],int(r["trial"]),r["version"]):r for r in rows if r["layout"] in paired}
assert len(d) == 2 * trials_per_layout * len(paired) and paired
common = []
for l in paired:
    for i in range(1, trials_per_layout + 1):
        a,b = [d[l,i,x] for x in v]
        assert a['command'] == b['command'] and a['kind']==b['kind']
        if a["kind"] != "guard" and a["pass"] == b["pass"] == "1":
            common.append((a,b))
print("Paired layouts",paired,"shared successes", len(common), "unpaired rows",len(rows)-len(d))
for x in v:
    group = [r for r in d.values() if r['version']==x]
    for negative in [False, True]:
        sample = [r for r in group if (r["kind"]=="guard")==negative]
        print(x,"guard" if negative else "positive",sum(int(r["pass"]) for r in sample),len(sample),"wrong",sum(int(r["wrong"]) for r in sample),"partial",sum(int(r["partial"]) for r in sample))
for metric in ["first_ms","total_ms"]:
    sets = [[float(t[i][metric]) for t in common] for i in (0,1)]
    for x,values in zip(v,sets):
        print(metric,x,"sum",sum(values),"median",st.median(values),"p95",sorted(values)[math.ceil(len(values)*.95)-1])
    print("Aggregate speedup",sum(sets[0])/sum(sets[1]),"time reduction",1-sum(sets[1])/sum(sets[0]),"faster",sum(a>b for a,b in zip(*sets)))
