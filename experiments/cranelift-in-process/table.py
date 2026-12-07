#!/usr/bin/env python3
"""Experiment (DESIGN.md): the rule's clause 2 from measure.sh's raw lines."""
import math, statistics, sys

rows = {}
for line in open(sys.argv[1]):
    if line.startswith("#"):
        print(line.rstrip())
        continue
    f = dict(p.split("=", 1) for p in line.split() if "=" in p)
    rows.setdefault((f["kernel"], f["arm"]), []).append(f)
kernels = []
for k, _ in rows:
    if k not in kernels:
        kernels.append(k)
med = lambda k, a, key="ms": statistics.median(float(r[key]) for r in rows[(k, a)])
low = lambda k, a: min(float(r["ms"]) for r in rows[(k, a)])
geo = lambda v: math.exp(sum(math.log(x) for x in v) / len(v))
print("| kernel | K ms | J ms | J/K median | J/K fastest | K2/K median | J/K instructions | bound K, J | checksums |")
print("|---|---|---|---|---|---|---|---|---|")
jk, kk, out = [], [], []
for k in kernels:
    sums = {r["checksum"] for a in ("K", "J", "K2") for r in rows[(k, a)]}
    a, b = med(k, "J") / med(k, "K"), med(k, "K2") / med(k, "K")
    jk.append(a); kk.append(b)
    ins = med(k, "J", "workerInstructions") / med(k, "K", "workerInstructions")
    bound = f"{rows[(k,'K')][0]['nativeBound']}, {rows[(k,'J')][0]['nativeBound']}"
    print(f"| {k} | {med(k,'K'):.1f} | {med(k,'J'):.1f} | {a:.3f} | {low(k,'J')/low(k,'K'):.3f} | {b:.3f} | {ins:.4f} | {bound} | {'equal' if len(sums) == 1 else 'DIFFER'} |")
lo = min(0.95, min(kk) - 0.02); hi = max(1.05, max(kk) + 0.02)
for k, a in zip(kernels, jk):
    if not lo <= a <= hi: out.append(k)
g = geo(jk)
print()
print(f"geometric mean J/K {g:.3f}; K against itself {geo(kk):.3f}, {min(kk):.3f} to {max(kk):.3f}; a kernel's bounds {lo:.3f} to {hi:.3f}; outside: {', '.join(out) or 'none'}")
print("the rule's clause 2:", "same" if 0.97 <= g <= 1.03 and not out else "different")
