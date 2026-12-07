#!/usr/bin/env python3
"""Experiment (DESIGN.md): the rule's table from measure.sh's raw lines."""
import math, statistics, sys

rows = {}
for line in open(sys.argv[1]):
    if line.startswith("#"):
        print(line.rstrip())
        continue
    f = dict(p.split("=", 1) for p in line.split() if "=" in p)
    rows.setdefault((f["kernel"], f["arm"]), []).append(f)

def med(k, a, key):
    return statistics.median(float(r[key]) for r in rows[(k, a)])
def low(k, a, key):
    return min(float(r[key]) for r in rows[(k, a)])

kernels = []
for (k, a) in rows:
    if k not in kernels:
        kernels.append(k)
print("| kernel | I ms | C ms | K ms | K/C median | K/C fastest | C2/C median | K/I median | K/C instructions | K/C cycles | checksums |")
print("|---|---|---|---|---|---|---|---|---|---|---|")
ratios, base, fast, ins, slower = [], [], [], [], []
for k in kernels:
    sums = {r["checksum"] for a in "ICK" for r in rows[(k, a)]} | {r["checksum"] for r in rows[(k, "C2")]}
    kc = med(k, "K", "ms") / med(k, "C", "ms")
    kcf = low(k, "K", "ms") / low(k, "C", "ms")
    cc = med(k, "C2", "ms") / med(k, "C", "ms")
    ki = med(k, "K", "ms") / med(k, "I", "ms")
    ri = med(k, "K", "workerInstructions") / med(k, "C", "workerInstructions")
    rc = med(k, "K", "workerCycles") / med(k, "C", "workerCycles")
    ratios.append(kc); base.append(cc); fast.append(kcf); ins.append(ri)
    if ki > 1: slower.append(k)
    print(f"| {k} | {med(k,'I','ms'):.1f} | {med(k,'C','ms'):.1f} | {med(k,'K','ms'):.1f} | {kc:.3f} | {kcf:.3f} | {cc:.3f} | {ki:.3f} | {ri:.3f} | {rc:.3f} | {'equal' if len(sums) == 1 else 'DIFFER'} |")
geo = lambda v: math.exp(sum(math.log(x) for x in v) / len(v))
print()
print(f"geometric mean K/C: median {geo(ratios):.3f}, fastest {geo(fast):.3f}; instructions {geo(ins):.3f}; the base against itself (C2/C) {geo(base):.3f}, range {min(base):.3f} to {max(base):.3f}")
print(f"largest K/C {max(ratios):.3f}; K slower than the interpreter on: {', '.join(slower) or 'none'}")
verdict = "candidate" if geo(ratios) <= 1.5 and max(ratios) <= 2.0 and not slower else ("not a candidate" if geo(ratios) > 2.0 or slower else "near")
print(f"the rule's clause 2: {verdict}")
