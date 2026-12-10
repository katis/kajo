# 97. The native tier, compiling in the process: the interpreter's entry, measured

2026-12-10. The part "the entry, measured" of
`docs/modules/native-tier-compile.md`, measured by a build agent at
6a65ff7 and verified by the main session while the owner was away, from
the raw rows and with a rebuild and rows of its own. Nothing of the
product changed: the agent's two commits (461daae, 2d06081) are the
brief's section "The entry as measured". No tier (`just check --dry-run`:
docs only). Every number is from scratch clones of 6a65ff7 with
uncommitted patches, kept in
`~/kajo-scratch/native-tier-compile/entry/patches/`.

The question of the part, the owner's of decision 94 ("Whatever makes
sense for a production grade implementation"): when the interpreter sends
to a method that has native code, should it enter that code, and can it
do so without costing interpreted code anything? The rule was written
before the numbers (`~/kajo-scratch/product-config/enter-native/rule.txt`,
E0 to E7, with the addendum `~/kajo-scratch/native-tier-compile/entry/rule.txt`,
N1 to N11, 09:23:10): it builds only if the entry gains on both test
rows, costs the interpreter nothing and costs native code nothing.

## Not met, said first

- **No form passes the rule; nothing is built.** Three forms were
  measured in the configuration that ships (the product's subset bound
  at start). Two gain nothing on the kernel's tests (entry on over off in
  one binary: 1.007 and 1.009). The third, M2, gains 3 percent there
  (0.970; cycles 0.967) where the rule asks 5, and 13 percent on the
  development tests (0.872; cycles 0.869). In the plain builds M2 reads
  0.958 and 0.851. Every form reads "no".
- **Decision 96's 0.934 was the main session's error.** It was form B
  with the entry on over the same binary with `KAJO_ENTER=0`, and the
  patch's own first lines say that arm still makes the decision: a call
  at every activation. The off arm was not a control. Against the base
  binary's own row of that morning (another run, another binary, the
  267-test list) form B on reads 0.951 in wall clock and 0.950 in cycles,
  and its off arm 1.019. Decision 96, the brief, `docs/PLAN.md` and the
  lesson that quoted 0.934 are corrected in this commit. The development
  tests' 0.854 stands beside M2's 0.872.
- **The two ways the rule reads a gain disagree by 2 percent.** M2 over
  the base binary reads 0.948; M2 over itself with the entry off reads
  0.970. The form's binary runs 2 percent faster than the base with the
  entry off and with no module at all (0.977 to 0.982), with `interpret`
  identical byte for byte. The main session's rebuild from a fresh clone
  reads the same 0.977, so it is that binary's layout and not noise;
  which functions moved is not established. In the plain builds the two
  binaries are level (1.000 to 1.005).
- **M2 was written after the first run's numbers.** Run 1 showed that 19.0
  million of the 27.5 million bound activations the first form sent out
  of line were made inside native code's own slow paths, where an entry
  never happens; M2 hands those back inline. It was measured in a second
  run with the base's arms again, under the same rule.
- **One form was not built.** A bit of a method's state word (form T)
  needs a bit every reader tolerates, and there is none: every reader
  uses the word at once as the body's offset.
- **M2 fails the cost clause by the letter on one row that cannot show a
  cost.** `arith` read 1.034 of the base in wall clock in its second run
  (cycles 1.005) against a bound of 1.018. The entry fires 0 times on
  that kernel and the two modules differ by one offset. The verdict does
  not hang on it: the gain clause fails first. The rule had no clause
  that makes such a row a control, though decision 94's lesson asked for
  one.
- **The entry adds instructions and removes cycles.** On the kernel's
  tests M2 on runs 13.6 percent more instructions than off (6.91e10
  against 6.09e10) in 3.3 percent fewer cycles. A gain of that kind on
  the Mac is not a gain on the iPhone until it is measured there
  (decision 82: a higher instruction rate bought a slower clock).
- **With methods bound late M2 costs.** Every method bound late at the
  compile thread's rate, entry on over off: 1.018 (cycles 1.019), 7.9
  million entries and 19.0 million crossings back out against 6.9.
- Not done: 8 workers, the devices, Linux, late binding as a verdict, a
  longer row; which check declines, beyond "in native code"; what an
  interrupt check and a first-slice check would add (two instructions
  each, estimated, not built).
- The Mac was not silent (`mediaanalysisd` at one core at the start of
  run 1's test blocks, `corespotlightd` at 1.5 cores at the start of the
  late block, `lghub_updater` throughout). The development tests run
  0.4 s and `/usr/bin/time` has 10 ms steps: their wall-clock ratios move
  in steps of 2 to 3 percent and the cycles carry the reading.

## What was measured

**The send path as it is.** `interpret` is 1403 instructions in a plain
build and 1816 aligned (the same and 413 `nop`s). A send that hits the
cache runs 85 instructions to the next dispatch. It has four ways out of
line, each one call: the poll, the cache's miss (then
`doesNotUnderstand` when the lookup answers 0), the primitive slot's
test, the stack check. So two tests that every send already makes can
carry an entry with no new instruction: the miss and the primitive slot.

**Why form B moved `sends` by 31 percent** (decision 96's open item).
Its one call after the inline activation changed the register allocation
of the whole loop: the safepoint flag's pointer lost its register and is
loaded from the stack at all ten back-jump polls, `hdr` lives in two
registers with 42 copies between them, and the blocks were laid out in
another order. On the send itself it adds a store and two copies. The
cost was the allocation's, not the check's.

**The forms.** Each leaves `interpret` the same byte for byte (the
symbol's bytes and relocations hash equal in the starting commit's build,
the base and every form, plain and aligned; the main session's own
extraction agrees for the base and M2).

| form | how the send reaches the entry | what it adds |
|---|---|---|
| M | a bound method never enters the interpreter's cache: its send takes the miss path, the lookup answers 0 and leaves the method in a word of the worker, and `doesNotUnderstand` activates and enters it | native code gets a cache of its own (24 KiB a worker; one layout constant moves) |
| M2 | M, and a miss made inside native code's slow paths is handed back and activated inline | two instructions in the lookup |
| P | a hint in the method's own primitive slot, so the test `invoke` already makes sends it to `primitiveSend`, which enters | a word the method hash, the snapshot writer and the loader's verifier read |

All enter after the VM's own activation, at the method's pc 0, when the
Process is not stepped, the worker is not in native code and the code has
a resume point there; the driver reads the line again.

**The rows** (aligned builds; five launches an arm, rotated; wall clock,
then cycles):

| | M | P | M2 |
|---|--:|--:|--:|
| kernel's tests, entry on over off (one binary) | 1.007, 1.006 | 1.009, 1.008 | 0.970, 0.967 |
| kernel's tests, over the base binary | 0.986, 0.986 | 0.986, 0.986 | 0.948, 0.947 |
| development tests, entry on over off | 0.875, 0.880 | 0.894, 0.889 | 0.872, 0.869 |
| every method bound, over the base (no clause) | 1.028, 1.030 | 1.031, 1.030 | 0.983, 0.982 |
| activations entered / crossings back out | 8.50 M / 15.5 M | 8.50 M / 15.5 M | 8.50 M / 15.5 M |

The base makes 1.77 million crossings out. On the twelve kernels no form
passes its bound in cycles (0.989 to 1.013); the entry fires 0 or 1 time
on them.

**Why the kernel's tests gain so little.** A method the interpreter
enters sends mostly to methods the subset left to the interpreter: each
entry brings 1.6 crossings back out. On the development tests the same
ratio is 1.4 and the entry still gains 13 percent.

**What a sound build would need** (the agent's list, against M2): ADR
0015 amended; `just arc-check` asserting that `interpret` calls no entry
function; native code's own cache flushed with the interpreter's and a
stop verifier that no enterable method sits in the interpreter's cache;
the pending word 0 at every stop with a forcing test for a stale one; the
interrupt and first-slice checks; a model step for the entry with its
switch; the random programs in both engines with the entry on; forcing
tests for a stepped Process, a unit retired between the decision and the
driver, and a method bound late while cached; device rows before any
default.

## The main session's check

Under a rule written first
(`~/kajo-scratch/native-tier-compile/verify-entry/rule.txt`, 10:53:59).

- A reader of its own over the agent's raw rows of both runs and the
  second runs, aligned and plain: every ratio the doc quotes for the
  gain clause is reproduced to the third digit; no launch failed, no
  counter of work read 0, every arm with the entry on entered 8.5 million
  times.
- A rebuild from a fresh clone of 6a65ff7 with the agent's patch scripts:
  both trees' diffs equal the kept diffs; `interpret` extracted from the
  two objects with its relocations is equal (1816 instructions, 413
  `nop`s).
- Rows of its own, three launches an arm: the kernel's tests 0.970 and
  0.968 on over off, 0.948 and 0.949 over the base; the development
  tests 0.872 and 0.872. Inside the rule's agreement bounds.
- Form B's off arm was read from the main session's own earlier files,
  not run again: two runs, two binaries, said as such.
- Not checked: the plain builds and the twelve kernels by a run of its
  own; forms M and P by a rebuild; the late-binding number; the
  disassembly of the out-of-line functions.

## Decided by the main session (the owner may reverse each)

1. **The entry is not built now.** The rule reads "no" for every form,
   and it is the rule written for the owner's answer. ADR 0015 stands as
   it is.
2. **It is read again in the part that compiles while the image runs**,
   where what is bound is decided: with every method bound the entry
   fires 768 times a run and changes nothing, and with a subset its gain
   depends on which callees are bound. M2 is the form to start from; its
   patch and the list above are kept.
3. **A row on which a lever cannot fire is a control in the next rule**,
   not a cost clause (the agent's question 2).
4. **The machinery is next, in parts.** Part 2a compiles before start
   into memory and changes no protocol; part 2b is everything while
   workers run. The brief has the split ("The machinery in parts").

## For the owner (none blocks)

1. M2 is a real gain at no cost to the interpreter's loop: 3 percent on
   the kernel's tests and 13 percent on the development tests, on the
   Mac, for a Release app's configuration. The rule's threshold was 5
   percent on the kernel's tests. Should it be built anyway? Recommended:
   not now. It is a core change with a model step, a verifier and device
   rows; it adds instructions, which the iPhone may not reward; and the
   two test rows disagree by a factor of four on what it is worth.
   Decide it with the row that stands for real code (decision 96's
   question 1).
2. Decision 96's three questions and the return helper stay open.

## Not verified

- Which functions' layout makes the form's binary 2 percent faster than
  the base in the aligned build.
- What form B's check itself costs (no row of form B was run in this
  part).
- The estimated prices of the two checks M2 leaves out.
- Why two builds of one tree write kernel images that differ in 2 bytes
  of 7 142 304 (the agent's image from the plain build and the main
  session's from the aligned one; decision 84's open item, seen again).

## Found, not this part's

- 19.0 million activations of bound methods on the kernel's tests reach
  the interpreter's send from inside native code's slow paths, the
  fallbacks of special sends. The base pays for them too; a native
  activation from those paths is a lever nobody has bounded.
