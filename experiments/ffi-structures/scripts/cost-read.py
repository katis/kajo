#!/usr/bin/env python3
# cost-read.py <raw>: the medians, the control's spread and the rule's reading.
import re, statistics as st, sys
sw, st_ = {}, {}
sums, engines, checks, bad = {}, set(), set(), []
for l in open(sys.argv[1]):
    if m := re.match(r"launch=(\d+) arm=(K\d):(\w+) row=(\w+) us=(\d+) n=(\d+) sum=(\S+)", l):
        r, a, e, row, us, n, s = m.groups()
        st_.setdefault((e, row, a), []).append((int(r), int(us) * 1000 / int(n)))
        sums.setdefault(row, set()).add(s)
    elif m := re.match(r"launch=(\d+) side=(T\d) round=\d+ arm=(\S+) ns=(\S+)", l):
        if m[4] == "FAILED": bad.append(l.strip()); continue
        sw.setdefault((m[3], m[2]), []).append(float(m[4]))
    elif "engine=" in l: engines.add(l[2:].strip())
    elif "variables right" in l or "WRONG" in l: checks.add(re.sub(r"launch=\d+ side=T\d ", "", l).strip())
med = st.median
def smalltalk(e, row, a=None):  # ns a call, the empty loop's own launch taken away
    out = []
    for arm in [a] if a else ["K1", "K2"]:
        base = dict(st_[(e, "Base", arm)])
        out += [v - base[r] for r, v in st_[(e, row, arm)]]
    return out
def swift(row, a=None): return sw[(row, a)] if a else sw[(row, "T1")] + sw[(row, "T2")]
print("engines:", ", ".join(sorted(engines)), "| sums differing:", [r for r, s in sums.items() if len(s) > 1 and not r.startswith("Bytes")] or "none", "| failed:", bad or "none")
print("checks:", "; ".join(sorted(checks)))
print("\nFrom Smalltalk, ns (median of both arms; K1, K2; least to most)")
for row in ["S2", "S4i", "S4m", "Bytes2", "Bytes4", "Bytes20", "Prim", "Read", "Write"]:
    for e in ["off", "hot"]:
        a, b, x = med(smalltalk(e, row, "K1")), med(smalltalk(e, row, "K2")), smalltalk(e, row)
        print(f"  {row:8} {e:3} {med(x):7.1f}   K1 {a:6.1f}  K2 {b:6.1f}   {min(x):6.1f} to {max(x):6.1f}   n={len(x)}")
print("\nFrom the Swift loop, ns (median; T1, T2; least to most)")
for row in dict.fromkeys(k for k, _ in sw):
    x = swift(row)
    print(f"  {row:22} {med(x):7.2f}   T1 {med(swift(row, 'T1')):6.2f}  T2 {med(swift(row, 'T2')):6.2f}   {min(x):6.2f} to {max(x):6.2f}   n={len(x)}")
print("\nThe rule (R2): A = a + (S - s); twice S is the bound; R4: a / s")
ok = True
for fs in ["4i", "4m"]:
    s = med(swift("s" + fs))
    for way, name in [("p", "by pointer"), ("v", "by value")]:
        a = med(swift(way + fs))
        for e in ["off", "hot"]:
            S = med(smalltalk(e, "S" + fs)); A = a + S - s
            d = abs(med(smalltalk(e, "S" + fs, "K1")) - med(smalltalk(e, "S" + fs, "K2")))
            spread = max(0.03, d / S)
            near = abs(A / S - 2) <= 2 * spread
            ok &= A / S <= 2
            print(f"  {fs} {name:10} {e:3}  S={S:6.1f} s={s:6.2f} a={a:6.2f} A={A:6.1f}  A/S={A/S:.2f}  a/s={a/s:.2f}  spread={spread:.3f}{'  NEAR 2.00: run again' if near else ''}")
print("  verdict:", "every ratio is at most 2.00: A stands" if ok else "a ratio is over 2.00: A is not the recommendation by this rule")
