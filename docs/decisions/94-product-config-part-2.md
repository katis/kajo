# 94. The product's configuration on real code, part 2

2026-12-10. Built by a build agent from
`~/kajo-scratch/product-config/prompt-part-2.md` (start bf90da3, final
code commit e42e60d, the doc d1bfa15), verified by the main session
while the owner was away. The brief is `docs/modules/product-config.md`
("Parts 2 and 3 as revised after part 1", then "Part 2 as built"); the
rule is `~/kajo-scratch/product-config/rule.txt` as written at 01:04:30,
no addendum. The core tier read `failed=0` in 9085 s on e42e60d
(`part2/check/gates.log`; 8934 s before), every gate `leftover=0`.

## Not met, said first

- **The default changed on a reading the rule's letter does not
  plainly allow.** The new default's `arith` row read near a cost in
  both of step 1's runs (1.038 and 1.032 of the control in time, 1.008
  and 1.001 in cycles). N1 ends "a NEAR that the second run does not
  settle is said as near and the lever does not pass on it"; P1 asks
  only that the lever COSTS no kernel. The agent read P1 and passed it.
  The main session keeps the default for a reason outside the rule:
  `arith`'s module under the new rule is the old rule's byte for byte
  (the agent's `cmp`, and the main session's own:
  `verify2/texts.txt`), and step 1 ran both arms on one `kajo` binary,
  so the row is a control in which the arms cannot differ. Its reading
  says that `arith`'s spread between arms is wider than the control arm
  showed (1.014 and 1.010), not that the lever costs.
- **The interpreter entering native code at a bound method is not
  built, and by the rule written for it reads "no".** The rule
  (`enter-native/rule.txt`, 05:51:32) was written after step 2's
  numbers existed (03:16:40) and before the main session opened any
  file of step 2 or the hand-back. E2 (at least 5 percent on the
  kernel's tests): 0.977 in time and 0.973 in cycles of the new
  default, short of it; the development tests read 0.831 and 0.833. E3
  (no cost to the interpreter): fails as measured, `sends` 1.316 of
  interpreted with the check compiled in and no module, the kernel's
  tests 1.014 and the development tests 1.024. E4 holds. The check that
  was measured is not a product form: it passes the new frame's
  registers by memory, `interpret` grows from 1403 to 1541
  instructions, and what it costs is that form's cost. So E3's failure
  is of the cheat and E2's shortfall is of the lever on one row.
- **The two rows that stand in for real code disagree on that lever**
  (2.3 percent against 16.9 percent), and the rule put its threshold on
  the kernel's tests without a reason. The record keeps both numbers.
- **Entering native code at every bound activation multiplies the
  crossings into unbound callees by nine** (1.77 to 15.5 million on the
  kernel's tests, instructions 1.106 of the new default's): the lever
  wants a wider subset beside it, and was not measured with one.
- **The step test through primitive 158 shows no fault.** Its broken
  variant (`goOnIgnoresStops`) fails only on the helper's counter
  (`primAfterStop=0`); the answer and the step's stop are the head's.
  No program was found whose answer the variant changes.
- **`arith` reads up to 3 percent slower at equal instructions and an
  equal fastest launch**, in step 1 (same binary, same module) and in
  step 2 (another binary, same module). Cause not found; `interpret` is
  identical. The tier's A/B reads `arith` 1.004 at 1 worker.
- Step 2 is one run of five, not two. The machine was not silent
  (`mediaanalysisd` at about one core at step 1's start). No device was
  driven but by the tier's `matrix-iphone`.
- The size ceiling of `native-cc` did not move: the kernel image's
  module is 3 488 300 bytes under 3 529 637, so 41 337 bytes (1.2
  percent) of room are left where there were 94 545.

## What was built

**Step 0** (the two core items decision 92 left).
- `markedSend` holds its `doesNotUnderstand:` handler in
  `Worker.primitiveMethod` across the Message's two allocations
  (`ObjectModel/Frames.swift`), as `doesNotUnderstand` does since
  decision 92. The forcing test came first and failed on the seam alone
  (b974ac7, interpreter, 3 of 3: `freed=true`, then a trap at
  `KajoVM/ObjectMemory.swift:325`); on the head both engines read
  `freed=false ... answer=7`, 3 of 3. The native run on the seam reads
  `freed=false`: a module bound at start roots its methods. The main
  session read every caller of `markedSend`: none runs inside a
  primitive with the word in use (the read-only refusal from a
  primitive is sent after `primitiveSend` cleared it).
- `StepTokenTests`: a step through primitive 158 from native code
  against the helper's token (`primCalls=3 primGoOn=1 primAfterStop=2`
  on the head, 3 of 3).

**Step 1** (the subset rule).
- `kajo aot --subset loops|callees[,special=<selector>|all]...
  [,depth=<n>|all][,no-accessors][,max=<bytes>]`: a special send of a
  named selector counts as a send of it, found through the image's own
  special-selectors table (`Image.nativeSpecialSelectors`), and `depth`
  is how many levels of callees. A bad value is one line and exit 2.
- The default is `callees,special==,special=at:,special=size`
  (`AOTSubset.product`, e42e60d): 1207 methods of the kernel image
  (1165 before), text 3 488 300 (+1.55 percent; the limit 3 503 793),
  the development image 4 673 072, the Sample's 3 488 444.
- By the rule, two runs of five rotated launches against the start's
  two control arms:

| row | run 1, time / net cycles | run 2 |
|---|---|---|
| the kernel's 268 tests | 0.906 / 0.904 | 0.906 / 0.904 |
| the development image's 95 tests | 0.938 / 0.943 | 0.941 / 0.944 |
| kernels that cost | none | none |
| near a cost | `arith` | `arith` |

- Crossings on the kernel's tests: 16 695 253 to 1 773 281.
- `scripts/native-sends.txt` is unchanged (no golden kernel's count
  moved) and so are the ceilings.
- The closure (`callees,special=all,depth=all`): 0.749 and 0.749 on the
  kernel's tests, 0.665 and 0.668 on the development tests, 2203
  methods, text 5 462 088 (+59.0 percent): "passes on speed, over
  text", an option no default chooses.
- The two-selector form (`=`, `size`; +1.02 percent) also passes with a
  smaller gain on the kernel's tests (0.914, 0.917).
- The counter test: under the old rule `toInterpreterUnbound=2000`,
  under the new one 0, answers and send counts the interpreter's; the
  broken variant by hand (`KAJO_SUBSET_SPECIALS_BROKEN=1`) fails both
  checks.

**Step 2** (measured, nothing committed; `part2/patches/cheat.diff` on
e42e60d). In `invoke`, after the inline activation, one load of the
worker's native table and a branch; with a module bound the interpreter
leaves at the new frame's pc 0 and the driver enters native code there.
It skips wrappers running inside native code, a stepping Process, the
host frame, an overflowed stack, block activations and activations from
`markedSend` and a failed primitive.

| arm | over | kernel's tests, time / cycles | development tests | instructions |
|---|---|---|---|---|
| cheat | the start | 0.882 / 0.877 | 0.774 / 0.780 | 1.008, 1.027 |
| cheat | the new default | 0.977 / 0.973 | 0.831 / 0.833 | 1.106, 1.071 |
| check, no module | interpreted | 1.014 / 1.012 | 1.024 / 1.018 | 1.039, 1.042 |

On the kernel's tests all 8 500 558 bound activations the cheat saw
were entered; native entries went from 1.77 to 15.5 million.

**The hot path.** The disassembly diff of the hot path's objects,
bf90da3 against e42e60d, made after the final code commit (03:51:05
against 03:03:34): 410 compared, 409 the same, `interpret` among them;
`markedSend` differs and `markedHandlerHookAt` is new. `just arc-check`:
162 of 162 names.

## The main session's check

On the head's release `kajo` (`verify2/run.sh`, three rotated runs,
arms interpreted, the old rule, the new default, the old rule again):
the texts to the byte (3 435 092 and 3 488 300; 4 618 400 and
4 673 072), `arith`'s two objects the same bytes, both refusals exit 2.

| row | new default over old | old over itself | crossings |
|---|---|---|---|
| kernel's tests | 0.907 (cycles 0.905) | 1.003 | 16.71 to 1.77 million |
| development tests | 0.934 (cycles 0.941) | 0.992 | 736 875 to 144 725 |

Every launch passed 268 and 95 tests. This is the row decision 93's
check had left out.

## The owner's answer, and how it was read

To decision 93's question 2 (should the interpreter enter native code
at a send to a bound method), 2026-12-10: "Whatever makes sense for a
production grade implementation". The main session's reading, which the
owner may correct: the decision is delegated and made from the
measurement by a rule; production grade means a compiled method runs
compiled whoever calls it, provided the interpreter does not pay for it
and the entry is modelled and tested as the tier's other entries are.

## Decided by the main session; the owner may reverse each

- The three-selector default stays (the brief allowed the change
  without asking if the rule passed; the `arith` reading above is the
  one place it was read with judgment).
- The closure stays an option. Whether a development image should use
  it is not decided.
- The interpreter does not enter native code at a bound method now, and
  ADR 0015's rule stands. It is not dropped: it becomes a part-1 item
  of the module that compiles in the process, where a method compiled
  at run time is otherwise reached only at a poll or a return. There a
  product form of the check is measured first (the registers as
  scalars, the check where the activation's slow path already is,
  `interpret`'s diff said), with a wider subset beside it, on both test
  rows, under `enter-native/rule.txt` with a threshold for each row
  written before those numbers.
- Part 3 (the devices) is a build agent of its own, next.

## For the owner, none blocking

1. The return helper (decision 83's question 1, to be decided with the
   iPhone work): still open, recommended no.

## Not verified

- Why `arith` spreads 3 percent between arms that run the same bytes.
- The new default on the devices (part 3) and on Linux beyond the gate.
- The tier's A/B at 8 workers: `st-ivars` 1.100 at instructions 1.003
  (a median of five there moves this much on one commit, decision 66).
- The Linux VM pieces' `findings_skipped=1` was not read against
  `linuxFindings` (decision 85's open item).
- The carried items of decision 92 (the load and compare in
  `nativeContinue`; whether a prompt stands on the mini's screen).

## Found, not this module's

- `seeded` took 225 s against 45: its build compiled the changed core
  files again; its tests took 40 s.
