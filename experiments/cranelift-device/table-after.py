#!/usr/bin/env python3
"""After the rows: K2 against K and C from rows-after.sh's raw lines."""
import math, statistics, sys
from collections import Counter
rows = {}
for line in open(sys.argv[1]):
    if line.startswith("#"):
        print(line.rstrip()); continue
    f = dict(p.split("=", 1) for p in line.split() if "=" in p)
    if "kernel" not in f or "FAILED" in f: print("no row:", line.strip()[:120]); continue
    rows.setdefault((f["kind"] + ":" + f["kernel"], f["arm"]), []).append(f)
kernels = []
for k, _ in rows:
    if k not in kernels: kernels.append(k)
med = lambda k, a: statistics.median(float(r["ms"]) for r in rows[(k, a)])
geo = lambda v: math.exp(sum(math.log(x) for x in v) / len(v))
print("| kernel | I ms | C ms | K ms | K2 ms | K/C | K2/C | K2/I | K2 ok and loaded |")
print("|---|---|---|---|---|---|---|---|---|")
a, b = [], []
for k in kernels:
    ok = all(r.get("ok") == "1" and r.get("bind") == "native=loaded" for r in rows[(k, "K2")])
    a.append(med(k, "K") / med(k, "C")); b.append(med(k, "K2") / med(k, "C"))
    print(f"| {k} | {med(k,'I'):.1f} | {med(k,'C'):.1f} | {med(k,'K'):.1f} | {med(k,'K2'):.1f} | {a[-1]:.3f} | {b[-1]:.3f} | {med(k,'K2')/med(k,'I'):.3f} | {'yes' if ok else 'NO'} |")
print(f"\ngeometric mean K/C {geo(a):.3f}, K2/C {geo(b):.3f}")
for arm in ("I", "C", "K", "K2"):
    c = Counter(r.get("thermal_start", "-") for k in kernels for r in rows[(k, arm)])
    print(f"  thermal {arm}: " + ", ".join(f"{s} {n}" for s, n in sorted(c.items())))
