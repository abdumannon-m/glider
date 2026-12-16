"""Summarize a speech-test CSV. Usage: python bench/speech/summarize.py results.csv

All times are milliseconds from the END OF SPEECH in the clip (known from the WAV),
not from when the recognizer noticed silence.
"""
import csv
import math
import random
import sys
from collections import defaultdict


def median(xs):
    xs = sorted(xs)
    n = len(xs)
    if n == 0:
        return float("nan")
    return xs[n // 2] if n % 2 else (xs[n // 2 - 1] + xs[n // 2]) / 2


def p90(xs):
    xs = sorted(xs)
    if not xs:
        return float("nan")
    pos = 0.9 * (len(xs) - 1)
    lo = math.floor(pos)
    hi = min(lo + 1, len(xs) - 1)
    return xs[lo] + (xs[hi] - xs[lo]) * (pos - lo)


def bootstrap_median_ci(xs, n=2000, seed=0):
    """95% interval for the median by resampling trials."""
    if not xs:
        return float("nan"), float("nan")
    rng = random.Random(seed)
    meds = sorted(median([rng.choice(xs) for _ in xs]) for _ in range(n))
    return meds[int(0.025 * n)], meds[int(0.975 * n) - 1]


def mcnemar_midp(b, c):
    """Two-sided mid-p McNemar test on b vs c discordant pairs."""
    n = b + c
    if n == 0:
        return 1.0
    k = min(b, c)
    pmf = [math.comb(n, i) / 2 ** n for i in range(k + 1)]
    return min(1.0, 2 * (sum(pmf) - 0.5 * pmf[k]))


def fmt(x):
    return "-" if x != x else f"{x:.0f}"


def main(path):
    rows = list(csv.DictReader(open(path)))
    if not rows:
        sys.exit("no rows")
    by_arm = defaultdict(list)
    for r in rows:
        by_arm[r["arm"]].append(r)
    print(f"{'arm':8} {'kind':10} {'n':>3} {'done':>5} {'wrong':>5} {'recov':>5} "
          f"{'to correct med [95%]':>22} {'p90':>6} {'endpoint':>8} {'text':>6} {'act':>6}")
    for arm, rs in by_arm.items():
        for kind in ["all"] + sorted({r["kind"] for r in rs}):
            sub = rs if kind == "all" else [r for r in rs if r["kind"] == kind]
            done = [r for r in sub if r["completed"] == "true"]
            wrong = sum(int(r["wrong_actions"]) for r in sub)
            recov = sum(1 for r in sub if r["recovered"] == "true")
            hit = [float(r["correct_ms"]) for r in sub if r["correct_ms"]]
            lo, hi = bootstrap_median_ci(hit)
            ep = [float(r["endpoint_ms"]) for r in sub if r["endpoint_ms"]]
            tx = [float(r["text_ms"]) for r in sub if r["text_ms"]]
            act = [float(r["correct_ms"]) - float(r["text_ms"]) for r in sub
                   if r["correct_ms"] and r["text_ms"]]
            print(f"{arm:8} {kind:10} {len(sub):>3} {100 * len(done) / len(sub):>4.0f}% {wrong:>5} "
                  f"{recov:>5} {fmt(median(hit)):>8} [{fmt(lo)}-{fmt(hi)}] {fmt(p90(hit)):>6} "
                  f"{fmt(median(ep)):>8} {fmt(median(tx)):>6} {fmt(median(act)):>6}")
    cost = sum(float(r["cost_usd"] or 0) for r in rows)
    succ = sum(1 for r in rows if r["completed"] == "true")
    print(f"\nAPI cost: ${cost:.4f} total, ${cost / succ if succ else 0:.4f} per success")
    arms = list(by_arm)
    if len(arms) >= 2:
        key = lambda r: (r["clip"], r["repeat"])
        a = {key(r): r["completed"] == "true" for r in by_arm[arms[0]]}
        b = {key(r): r["completed"] == "true" for r in by_arm[arms[1]]}
        both = a.keys() & b.keys()
        only_a = sum(1 for k in both if a[k] and not b[k])
        only_b = sum(1 for k in both if b[k] and not a[k])
        print(f"Paired completion {arms[0]} vs {arms[1]}: {only_a} vs {only_b} discordant, "
              f"mid-p McNemar p={mcnemar_midp(only_a, only_b):.3f}")
    print("\nColumns: done = target checkbox ended in the asked state; wrong = changes to any other "
          "control or the wrong way; recov = trials with a wrong action that still ended correct; "
          "'to correct' = end of speech -> target correct; endpoint = end of speech -> recognizer "
          "decided you stopped; text = end of speech -> final transcript; act = transcript -> "
          "target correct.")


if __name__ == "__main__":
    main(sys.argv[1])
