#!/usr/bin/env python3
"""Experiment (docs/modules/cranelift-release.md, part 1): the rule's clauses from rows.sh's raw lines."""
import math, statistics, sys
from collections import Counter

rows, failed = {}, []
for line in open(sys.argv[1]):
    if line.startswith("#"):
        print(line.rstrip()); continue
    f = dict(p.split("=", 1) for p in line.split() if "=" in p)
    if "FAILED" in f or "kernel" not in f:
        failed.append(line.strip()[:160]); continue
    rows.setdefault((f["kind"] + ":" + f["kernel"], f["arm"]), []).append(f)
kernels = []
for k, _ in rows:
    if k not in kernels: kernels.append(k)
arms = ["I", "P", "C", "K", "C2"]
med = lambda k, a: statistics.median(float(r["ms"]) for r in rows[(k, a)])
geo = lambda v: math.exp(sum(math.log(x) for x in v) / len(v))
print(f"launches that gave no row: {len(failed)}")
for l in failed[:5]: print("  ", l)
# clause 1
bad = []
for k in kernels:
    sends = {r.get("sends") for r in rows[(k, "I")]}
    for r in rows.get((k, "K"), []):
        if r.get("ok") != "1" or r.get("sends") not in sends or r.get("bind") != "native=loaded":
            bad.append(f"{k} r={r.get('r')} ok={r.get('ok')} sends={r.get('sends')} bind={r.get('bind')}")
print("clause 1 (correct):", "holds" if not bad else "FAILS: " + "; ".join(bad[:6]))
# clause 2 and 4
print("| kernel | I ms | P ms | C ms | K ms | K/C | C2/C | K/I | K/P |")
print("|---|---|---|---|---|---|---|---|---|")
kc, cc, ki, kp = [], [], [], []
for k in kernels:
    a = {x: med(k, x) for x in arms}
    kc.append(a["K"] / a["C"]); cc.append(a["C2"] / a["C"]); ki.append(a["K"] / a["I"]); kp.append(a["K"] / a["P"])
    print(f"| {k} | {a['I']:.1f} | {a['P']:.1f} | {a['C']:.1f} | {a['K']:.1f} | {kc[-1]:.3f} | {cc[-1]:.3f} | {ki[-1]:.3f} | {kp[-1]:.3f} |")
s = max(0.02, (max(cc) - min(cc)) / 2)
g = geo(kc)
over = [k for k, x in zip(kernels, kc) if x > 1.30 + s]
slower = [k for k, x in zip(kernels, ki) if x > 1 + s]
print()
print(f"geometric mean K/C {g:.3f} (K/P {geo(kp):.3f}, K/I {geo(ki):.3f}); C2/C {min(cc):.3f} to {max(cc):.3f}, s = {s:.3f}; above 1.30 + s: {', '.join(over) or 'none'}; K slower than I by more than s: {', '.join(slower) or 'none'}")
verdict = "stands" if g <= 1.15 and not over and not slower else ("does not stand" if g > 1.25 or slower else "near")
print("clause 2 (speed):", verdict)
# clause 3
print("clause 3 (thermal), rows by state at the launch's start:")
serious = False
for a in arms:
    c = Counter(r.get("thermal_start", "-") for k in kernels for r in rows.get((k, a), []))
    serious |= any(st in ("serious", "critical") for st in c)
    print(f"  {a}: " + ", ".join(f"{st} {n}" for st, n in sorted(c.items())))
print("  a row at serious or worse:", "yes: the block is run once more after a wait" if serious else "none")
