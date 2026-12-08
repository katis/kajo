# Release with Cranelift: the product module's size

## Status

Brief, 2026-12-08, by the main session. The owner the same day, to
decision 82's four questions: "I'm making a decision here, just remove the
old code generator, and we can work on the iPhone speed when the other
work is done. Agree on the others." So:

- The C generator is removed (parts 4 and 5 of
  `docs/modules/cranelift-release.md`, each briefed after this part). The
  device rule is no longer the bar for that.
- The size question was answered as recommended: a part of its own before
  part 5. This is that part.
- A build agent builds it and the main session verifies.

The main session's reading of the answer, said so that the owner can
correct it: this part's result is reported, and it does not hold part 5
back. (The owner, later the same day: "Remove anyway". Built: "As built"
below; recorded as decision 83.)

Below, "step" is a step of this part and "part" a part of the module.

## What it is

The lowering's product module has 2.09 times the text of the module that
ships today. This part finds what that text is made of, bounds each way to
make it smaller, and builds the ways a rule written first lets through.

It changes no default: `kajo aot` without `--producer` is still the C
generator, and the C generator's output stays byte for byte what it is.
It is not about the iPhone's speed on `walk`.

## What is known (check these before building on them)

K is the lowering, C the C generator with clang `-O2`, P the C generator's
product configuration (what ships), I interpreted. "Product" under K is
`kajo aot --producer cranelift` with no option: the subset rule and part
3's four switches.

- **Text bytes** (the gate `native-cc` on 5a4749b,
  `~/kajo-scratch/cranelift-part-3/check/native-cc.txt`), the kernel
  image: P 2 291 296; C with every method 13 907 500; K product
  4 780 880; K with every method 12 072 108; K with every method and the
  four switches off 11 795 116. The Sample's image: P 2 292 348, K
  product 4 781 124. K product over P: 2.087 and 2.086.
- **Configuration for configuration the lowering is not the larger one.**
  With every method K has 0.87 of C's text. P is small because of two
  levers K does not have. P is `--subset callees --cold-minsize
  --send-helper`; K's product is the same subset rule alone, with every
  hot function and every send inline.
- **What the C generator's levers did** (AOT 2,
  `docs/modules/aot-product.md` "What each lever does", the Sample's
  image, clang): the subset alone 5.35 MB at 0.997 of the full
  configuration's speed; the send helper 12.62 to 7.03 MB at 0.962, with
  `fib` paying 15 percent; cold functions compiled for size free (0.997)
  and worth 2.9 of 12.6 MB; hot functions at the entry and loop targets
  only 8.98 MB at 0.926; shared tails nothing.
- **What part 3 bounded in the lowering**
  (`docs/modules/cranelift-release-part-3.md`, step 1;
  `~/kajo-scratch/cranelift-part-3/step1/levers-table.txt`):
  - A send as one tail call of a shared helper: the kernel image's
    product module 2.31 MB (1.006 of P) for 8.5 percent of speed by the
    geometric mean, `fib` 1.496, `st-sends` 1.268. With the cache probe
    inside the helper: `fib` 1.45, `st-sends` 1.23, single launches.
  - Cranelift's `speed_and_size`: not one byte of text changed.
  - The hot function after a special send adds 4.6 percent to the
    product module; the fused comparison takes 0.7 and the split store
    check 0.4.
- **The lowering's shape** (`lower/src/lib.rs`, its header): for each
  group an activation, a hot function for each resume point, and one cold
  function that can be entered at any pc through a jump table and so
  holds the method's code a second time. Functions take six words in
  Cranelift's tail convention, which keeps the C convention's
  callee-saved registers and has no shrink-wrapping (decision 78). A slow
  path flushes the operands to the frame and tail-calls one of twelve
  shared functions.
- **The module also holds data the VM reads** (the per-pc tables: 0.54 MB
  of P's 2.59 MB module in AOT 2). The size clause counts text; the data
  is measured here and not changed.
- **Speed today** (the Mac, `~/kajo-scratch/cranelift-part-3/bar/mac-bar-table.txt`):
  K product over P 0.915 by the geometric mean of twelve kernels, and
  about 1.02 without `floats`.
- **The spread on the Mac**: C against itself 0.988 to 1.026 by medians
  of five; a control arm in a run of three launches read 0.964 to 1.010.

## Starting positions (to be measured in step 1; say where one was wrong)

1. The hot functions and the cold functions each hold near half of the
   product module's text. The activations, the twelve shared functions
   and the padding between functions are small beside them.
2. Inside a function, more than half of the bytes are not on the fast
   path: the flush before a slow path, a send's miss half, a poll's slow
   half, a store's barrier half, the prologue and the epilogue.
3. The send helper costs `fib` 50 percent in the lowering and 15 in the
   C generator for a reason the disassembly of one send in both shows,
   and that reason can be removed.
4. A helper for a send's slow half only (the count, the poll's test and
   the cache probe's hit stay inline; the miss, the method without native
   code and the VM's send go through one shared function) takes at least
   15 percent of the text for under 2 percent of speed.
5. The send helper in the cold functions only, the hot functions as they
   are, takes at least 20 percent of the text and costs the twelve
   kernels nothing, because a kernel's loop runs in hot functions. This
   is the lowering's form of `--cold-minsize`. Count how often each
   kernel enters a cold function before believing it.
6. Fewer hot functions cost in the lowering what they cost in C (7
   percent at the entry and loop targets only) and fail the rule.
7. A second `TargetIsa` at `speed_and_size` for the cold functions
   changes nothing, as the level changed nothing for the whole module.
   One run shows it, and it is dropped. (Decision 82's question 2 named
   it as a candidate; part 3's own number says it is not one.)
8. The padding between functions and the functions' prologues and
   epilogues are together under 5 percent of the text.

## The rule, written before the numbers

Copy this section with its time into the scratch directory and commit
this brief before any number of step 1 is read. The thresholds are the
main session's; the owner may move them.

- **The spread and the arm that measures it.** Every run that prices a
  lever has a control arm: the base module launched as a second arm, in
  the same run, with the same number of launches. s is the largest
  distance from 1 of that arm's medians over the base's medians on the
  twelve kernels, and at least 0.02. Every "+ s" below is this arm's s in
  the run the number comes from, and no other.
- **The base** is the starting commit's product configuration of the
  lowering. Each lever is bounded alone against it, from a build that is
  not committed: five launches an arm, the arms' order rotated each run,
  every launch printed, the checksums equal. Size is the text of the
  kernel image's module and of the Sample image's.
- **A lever is built** if it takes at least 5 percent of the product
  module's text, costs at most 2 percent of speed by the geometric mean
  of the twelve kernels, and costs no kernel more than 5 percent + s.
  Time decides; cycles and instructions are printed beside it, and a cost
  of more than s in cycles is said even where time passes.
- **Together.** The levers that pass alone are then measured together.
  The set that is built costs at most 4 percent by the geometric mean and
  no kernel more than 8 percent + s. If the whole set does not meet that,
  the lever that saves the least text is dropped and the rest measured
  again, until a set does.
- **The verdict on size**: "stands" if the product module is at most 1.15
  of P's text on both images, "near" up to 1.35, "does not stand" above.
  It is read after step 3 and said first in the hand-back.
- **The frontier, for the owner.** Whatever the rule builds, the tables
  also name the cheapest configuration measured that reaches 1.35 and the
  cheapest that reaches 1.15, each with its price by kernel. Nothing is
  built for the frontier that the rule did not choose.
- A candidate that is not built is said with its numbers. No arm added
  after its rows are read decides anything; such an arm is labelled so.

## Parts

Step 1 measures and builds nothing else.

### Step 0: two things part 3 left

- **The native float path has no evidence that it was taken.**
  `theSmallFloatPathAllocatesNothing`
  (`Tests/KajoVMTests/ObjectModel/SmallFloatPathTests.swift:124`) fails
  when the suite runs on the lowering's modules: it reads the
  interpreter's `smallFloatAnswers`, which the inline path never bumps.
  Bound a counter in the inline path first (one launch block of `floats`
  with and without it). If it costs `floats` no more than s, the path
  counts and the test reads the counter of the engine that took the
  path. If it costs more, no instruction is added: the lowering reports
  how many float-path sites it emitted, and the test shows the path was
  taken by the VM's special sends falling to none. Say which was built.
- The test fails first on the starting commit under the lowering's
  harness (`KAJO_NATIVE_PRODUCER=cranelift KAJO_NATIVE_HARNESS=1
  KAJO_NATIVE_RUNTIME=1`); quote that run.

### Step 1: measure, and build nothing else

1. **What the text is made of.** For the product module and the
   every-method module, on the kernel image and on the Sample's image:
   - by function kind: activations, hot functions, cold functions, the
     shared functions, padding;
   - inside the functions, by what the bytes are for: prologue and
     epilogue, a send's inline half and its slow half, the flush before a
     slow path, a poll's two halves, a special send's two halves, a
     store's two halves, the float path, the rest.
   One way to get the second table: give each instruction the lowering
   builds a source location that carries its category and read the
   compiled buffer's map from byte ranges back to source locations. Check
   that Cranelift 0.138.1 gives that map before building on it; if it
   does not, say what was used instead.
   P's text by function kind (its symbols' sizes) beside it.
2. **How often a kernel runs cold code**: each kernel's entries into a
   cold function against its entries into hot ones, from a counting build.
3. **The bounds**, one uncommitted build each, by the rule: starting
   positions 3 to 8, and anything table 1 shows that this brief did not
   name. A lever that table 1 shows cannot reach 5 percent is not
   bounded; say so with its bytes.
4. The control arm's s for each run, and each starting position held or
   not.

### Step 2: the choice

Written in this doc and committed before step 3's first commit: what is
built, what is not, each with its numbers, by the rule's text. If a
clause can be read two ways, take the stricter reading, build that, and
say the other reading with what it would have built.

### Step 3: the levers the rule chose

Each is a switch of the lowering with a `--no-` form, on in the product
configuration, as part 3's switches are. `--full` under the lowering gets
no size lever, as under the C generator. The method facts' format and the
tables the VM reads do not change; if a lever needs them changed, it is
not built here and is said.

### Step 4: the Mac bar and the devices

- **The Mac**: the product configuration before and after, P and I, with
  the control arm, twelve kernels, five rotated launches. Golden at 1 and
  8 workers.
- **The devices**, the iPhone 13 Pro and the iPad Pro, one bundle each
  with the arms I, P, K before, K before again (the control) and K after:
  twelve kernels, one worker, five runs with the order rotated, every
  launch printed with its thermal state, clock and cycles. Wait for
  nominal before a block (a bound of 20 minutes; say the state if it does
  not come). The lever rule's speed clauses are read for each device with
  that device's s. A lever that passed on the Mac and fails them on a
  device stays built and is said first (open question 1).
- The device patch is `~/kajo-scratch/cranelift-part-3/device/apply.py`'s
  form and is never committed. Both devices are left with the
  repository's own shell installed, and the hand-back says what each
  holds.

## Tests

Before the code where possible. A test of a new lever cannot fail on the
starting commit; its evidence is its broken variant.

- **The oracle**: under each lever and under all of them, the lowering's
  native sends are the C producer's in the same subset, kernel by kernel,
  with the interpreter's checksum and send count, at 1 and 8 workers.
- **A broken variant for each lever**, failing a named check with a value
  the variant defines (a helper that does not count the send; a helper
  that continues at the wrong resume point; the like). Say which existing
  variant covers a lever where one does.
- **Each lever off and on** in the golden gate: checksums and send counts
  equal.
- The kernel's 271 and the tools' 332 tests and the random programs under
  the new product configuration.
- **Size in the gate**: `native-cc` prints the text bytes as today and
  fails when the lowering's product module is larger than a ceiling
  written in the script (the measured value and 2 percent) on either
  image (open question 2).
- **The whole VM suite on the lowering by hand** on the final code commit
  (the harness line above), its result quoted in the hand-back. Part 3's
  hand-back left this item out.
- A new suite is run once under the sanitizer with a dozen busy loops
  before the tier meets it.

## The bar

- Step 0: the failing run, then the test passing interpreted and under
  the lowering; which form of evidence was built and its bound.
- Step 1's tables and bounds, each with its file; the rule's copy with a
  time before the first number; each starting position held or not.
- The choice committed before step 3's first commit.
- The size verdict by the rule's text, on both images, said first.
- The Mac: the built set inside the rule's "together" clause; golden
  right at 1 and 8 workers.
- The devices: the tables, every launch, the clauses read per device.
- The frontier table.
- The C producer's output byte for byte the starting commit's; the
  aligned A/B shows the interpreter unchanged.
- The oracle, the broken variants, the kernel's and the tools' tests
  under every configuration the gates run.
- `just check` on the final code commit, the core tier. The gate times
  against `~/kajo-scratch/cranelift-part-3/check/gates.log`, the new
  tests' cost said, the Linux gate's time against its 3600 s bound.
- One quoted run of every option and mode this part adds.
- The hand-back read against this brief's lists, item by item, before it
  is sent: an item not done is said as not done.

## Rules of the house that bind here

- `docs/PROCESS.md` in full: its constraints, its git rules, one thing
  measuring at a time, work files in `~/kajo-scratch/cranelift-size/`.
- Results and builds live apart. Cleanup removes the build directories it
  names and never a directory that holds a result.
- Devices only through the repository's scripts, never while a gate or a
  measurement runs on the mini. A signing prompt is the owner's: report
  it as blocking, do not answer it.
- A bound before a build; a rule before its numbers; the control arm in
  the run it bounds; arms interleaved; every launch printed.
- Read the disassembly before naming a cause. A path that is rarely taken
  still costs the common path its registers: read the spills of a hot
  function before and after a lever.
- `scripts/lower-build.sh` is the one place cargo is called. No new
  crate: a change to `lower/Cargo.toml` or `Cargo.lock` is a question for
  the owner, not a commit.
- Cheating builds, counting builds and the device patch are never
  committed.
- A change to what the random programs generate empties the native test
  cache in every gate; this part has no reason to change them.
- `AGENTS.md` and `docs/PLAN.md` are the main session's.

## Not in this part

The iPhone's speed on `walk` and the iPad's two launch modes (the owner:
after the other work). The generated project, the shells' image phase and
the dmg (part 4). Any change of default and removing the C generator
(part 5). The C generator itself. The per-pc tables' format. The
interpreter. The tier that compiles while an image runs. x86-64. The
post-store check's conflict half, which no test reaches (it needs a test
switch in the relocator).

## Deliverables

Step 0's fix and test; step 1's tables, bounds and control arms; the
choice; the levers with their switches, tests and broken variants; the
Mac bar and the device tables; the frontier; `native-cc`'s ceiling; this
doc's "As built"; a hand-back map (commits, each number with its file,
`gates.log`, deviations, not done, found and not this part's, open
questions with recommendations, processes checked dead, the devices'
state).

## Open questions

Decisions only; build the recommended option where one is given.

1. A lever passes the rule on the Mac and fails its speed clauses on a
   device. Recommended: it stays built and is said first, with the
   device's rows; the owner decides whether it stays on in the product.
2. Does `native-cc` fail on a product module larger than a recorded
   ceiling? Recommended: yes, the measured text and 2 percent, on both
   images. Size is a bar item and nothing holds it today.
3. If the verdict is not "stands": is the frontier's cheapest
   configuration at 1.15 worth its price? This is the owner's and is
   asked with the table; nothing is built for it.

## As built (2026-12-08, the build agent)

Starting commit f68f9a1. Rust 1.100.1 (pinned), Cranelift 0.138.1,
swift.org 6.4.2 first on PATH. Work files in
`~/kajo-scratch/cranelift-size/`. The rule's copy: `rule.txt`,
`rule-time.txt` (07:35:47, before any number of step 1).

### Step 0: the native float path counts

- **The failing run** (`step0/before-lowered.txt`, f68f9a1, the lowering's
  harness): `theSmallFloatPathAllocatesNothing` "Expectation failed:
  f.smallFloatAnswers == UInt64(3 * n)", `f.smallFloatAnswers → 0`,
  `UInt64(3 * n) → 300000`.
- **The bound** (`step0/bound.txt`, `bound-table.txt`): `floats`, five
  launches an arm, the order rotated: the base module, the base again (the
  control) and the module with a counter in the inline path. The control
  read 1.031, so s = 0.031; the counter 1.023 by time, cycles 1.477 against
  1.475 billion (0.1 percent), instructions 4.449 against 4.147 billion. Under
  s: **the path counts.**
- **Built**: `FloatPathCounters.nativeFloatAnswers`, the worker's word the
  inline path bumps after each answer it gives (an arithmetic whose result
  fits, a comparison), `nativeFloatAnswers` on the run line beside
  `smallFloatAnswers`. Its offset reaches the lowering in the facts as
  `W_NFLOATS` (`NativeLayout.floatAnswersOffset`), not among the layout
  constants: those are the C generator's prelude and their hash is in every
  C module, which stays byte for byte as it was. So the layout hash does not
  cover this offset (it lies after every hashed field of the worker); part
  5, which removes the C generator, can move it into the constants.
- **The tests**: `theSmallFloatPathAllocatesNothing` reads the counter of
  the engine that took the path (under the lowering's harness
  `nativeFloatAnswers` 300000 and `smallFloatAnswers` 0; interpreted the
  other way round), and `theInlineFloatPathCountsItsAnswers`
  (`Tests/KajoVMTests/Native/FloatPathTests.swift`) runs the floats step a
  thousand times interpreted, under the C producer, under the lowering with
  `--no-float-path` (each `smallFloatAnswers=3000 nativeFloatAnswers=0`)
  and under the lowering (`smallFloatAnswers=0 nativeFloatAnswers=3000`),
  every answer the same. Both pass interpreted (`step0/after-interpreted.txt`)
  and under the lowering's harness (`step0/after-lowered.txt`).

### Step 1: measured (the Mac), built nothing

Files in `~/kajo-scratch/cranelift-size/step1/`. The map build is
`patches/map.py` applied to a copy of `lower/src/lib.rs` (never
committed): every instruction the lowering builds carries a source location
naming what it is for (`FunctionBuilder::set_srcloc`), and after each
function is compiled `MachBufferFinalized::get_srclocs_sorted` gives the
byte ranges of each. Cranelift 0.138.1 gives that map. Bytes with no source
location are the prologue (the default range at offset 0) and instructions
the optimizer placed itself (constants, address arithmetic: "moved"); each
moved range is counted in the category of the instruction after it. The map
build's text is the committed lowering's byte for byte (`map/texts.txt`).
Bytes in no range ("uncovered", 3.6 percent) are single 4-byte instructions
the code buffer adds between blocks. Tables: `table1.txt` (`scripts/map-table.py`).

**1. What the text is made of.** The product module of the kernel image
(4 781 184 bytes after step 0; the Sample image's within 300 bytes of it,
every share the same to 0.1 point):

| Kind | Functions | Bytes | % of text | P (the C product), bytes, % |
|---|--:|--:|--:|--:|
| activations | 981 | 148 996 | 3.1 | 227 344, 9.9 |
| hot functions | 6077 | 2 026 512 | 42.4 | 1 349 036, 58.9 |
| cold functions | 981 | 2 603 276 | 54.4 | 669 120, 29.2 |
| the shared functions and `kajo_enter` | 13 | 2 400 | 0.05 | 45 796, 2.0 (each file's static helpers) |
| padding between functions | | 0 | 0 | |

With every method (`--full`): activations 3.6, hot 40.3, cold 56.1 percent
of 12 073 092 bytes.

Inside the hot and cold functions, by what the bytes are for (fast, slow
and the tail-call instruction together; the slow share beside):

| What | Bytes | % of text | of which slow paths, % of text |
|---|--:|--:|--:|
| sends (the count, the class, the probe, the activation's tail call) | 1 709 416 | 35.8 | 4.5 |
| polls (a send's and a backward jump's) | 662 080 | 13.8 | 4.8 |
| returns | 462 048 | 9.7 | 0.8 |
| special sends (inline arithmetic, comparisons, `at:`) | 309 428 | 6.5 | 4.2 |
| the rest (pushes, stores to temps, slot reads) | 263 476 | 5.5 | 0 |
| the cold function's jump table | 226 656 | 4.7 | 0 |
| entry blocks (operands loaded from the frame) | 206 092 | 4.3 | 0 |
| stores with their barriers | 187 092 | 3.9 | 1.3 |
| uncovered | 174 360 | 3.6 | 0 |
| flushes of operands to the frame | 160 632 | 3.4 | 2.1 |
| failure paths, the VM's instructions | 185 632 | 3.9 | 3.9 |
| jumps, `value`, continuations, the float path | 79 240 | 1.7 | 0 |
| prologues | 3 636 | 0.1 | 0 |

Slow paths are 21.6 percent of the text (19.8 with every method); the
tail-call instructions with their argument moves 13.1. Moved bytes are 15.1
percent of the text and sit in the table where they were placed.

**2. How often a kernel runs cold code** (`counts.txt`; the counting build
counts entries in a data word of the module and a destructor linked into
each kernel's module prints them). In the product module the cold
functions are entered 0 to 180 139 times a run against 29 299 to 330 510 002
entries into hot functions (`closures`: 180 139 against 330 510 002;
`alloc` 24 392 against 209 754 877; eight kernels 0 to 131). With hot
functions only at the entry and loop targets (`hotfew`), every return to a
send's continuation enters a cold function: `fib` 79 875 945 cold against
79 875 841 hot.

**3. The bounds** (`size/sizes-1.txt`, `bounds.txt`, `bounds-table.txt`;
`patches/bounds.py`, the switches read from `KAJO_LOWER_X`). The base is
f68f9a1's lowering (`builds/base-lower`), the levers are built over the
step 0 commit. One run, 07:57 to 08:05, eight arms, five launches each, one
kernel a launch, 1 worker, the order rotated, every launch printed, each
kernel one checksum in every launch of every arm. The control arm (the
base's modules again) read 0.978 to 1.019: **s = 0.022**. `Kx` is the
bounds' crate with no switch on (the same code and three unused shared
functions): geomean 1.000, `arith` 1.039 by time at 1.000 of the base's
instructions, so `arith`'s 1.04 in several arms is placement.

| Lever | Kernel image's text | % of base | geomean | worst kernel | cycles, worst | Rule |
|---|--:|--:|--:|---|---|---|
| base (P is 2 291 296) | 4 780 880 | | 1 | | | |
| `sendhelper`: every send one tail call of a helper with the lookup and the VM's send in it (part 3's form) | 2 373 964 | -50.3 | 1.071 | `fib` 1.394 | | fails |
| `sendhelper3`: the same helper with no ordinary call | 2 374 276 | -50.3 | 1.023 | `fib` 1.188, `st-sends` 1.054 | `fib` 1.159 | fails (geomean over 1.02, `fib` over 1.072) |
| `coldsend3`: that helper in the cold functions only | 3 461 180 | -27.6 | 1.005 | `arith` 1.041 (placement: cycles 1.007, instructions 1.000) | 1.009 | **passes** |
| `rethelper`: every return one tail call of a helper | 4 340 284 | -9.2 | 1.012 | `fib` 1.075 | `fib` 1.061 | fails (`fib` 0.003 over 1.072) |
| `hotfew`: hot functions at the entry and the loop targets only | 3 201 060 | -33.0 | 1.052 | `st-closures` 1.361, `fib` 1.139 | `st-closures` 1.364 | fails |
| `coldret`: the return helper in the cold functions only | 4 565 692 | -4.5 | | | | not bounded: under 5 percent |
| `slowmerge`: a send's two slow blocks as one | 4 755 456 | -0.5 | | | | not bounded: under 5 percent |
| `coldisa`: the cold functions at `speed_and_size` | 4 780 880 + 1 056 | 0 | | | | not bounded: no byte changes |

(`coldisa`'s 1 056 bytes are step 0's and the bounds' crate's; its text is
the bounds' crate's with no switch, byte for byte.) The cold-function
helpers' combinations, sizes only (`size/sizes-1.txt`): `coldsend3` with
`rethelper` 3 031 936, with `hotfew` 1 880 304, with both 1 637 408.

**4. The starting positions.**

1. *Hot and cold functions each near half; activations, shared functions
   and padding small.* Held: 42.4 and 54.4 percent; 3.1, 0.05 and 0.
2. *More than half of a function's bytes are off the fast path.* Wrong:
   slow paths are 22.3 percent of the hot and cold functions. The fast
   paths are large: a send's inline half alone is 30 percent of the text.
3. *The helper costs `fib` 50 percent for a reason the disassembly shows,
   and it can be removed.* Held for the reason, not for the price. Part
   3's helper holds two ordinary calls (the lookup on a miss, the VM's
   send), so Cranelift saves eight callee-saved registers and the frame
   pair in its prologue and restores them before each tail call, on the
   hit path too (`dis/fib-sendhelper.dis`: six `stp`, five `ldp`, moves
   into saved registers); Cranelift has no shrink-wrapping, clang has.
   `k_send3` tail-calls `k_send_rest` for a miss and holds no call: no
   prologue (`dis/fib-sendhelper3.dis`). `fib` went from 1.394 to 1.188,
   not to the C generator's 1.15: what is left is a second dispatch per
   send and the constants and the flush at every call site (instructions
   1.111, cycles 1.159).
4. *A helper for a send's slow half takes at least 15 percent.* Wrong: the
   slow halves are already shared functions; what is left at a call site is
   two blocks of three constants and a tail call. Merging them saves 0.5
   percent.
5. *The send helper in the cold functions only takes at least 20 percent
   and costs nothing.* Held: 27.6 percent, geomean 1.005, cycles at most
   1.009; the cold functions are entered at most 180 139 times a run.
6. *Fewer hot functions cost what they cost in C (7 percent) and fail.*
   Held for the verdict, not for the number: 5.2 percent by the geomean,
   and `st-closures` 36 percent (the `\\` in its loop is a special send
   with no inline path; without the hot function after it, every iteration
   goes through the cold function's table, which part 3's hot function
   removed).
7. *A second `TargetIsa` at `speed_and_size` for the cold functions
   changes nothing.* Held: not one byte; dropped.
8. *Padding and prologues and epilogues are under 5 percent.* Held:
   padding 0, prologues 0.1 percent. The epilogues are inside the
   tail-call instructions and restore registers only where a prologue
   saved them.

Found by table 1 and not boundable here: the cold function's jump table
and its entry blocks are 9.0 percent. The VM enters a cold function at any
pc with the traced depth (`nativeResume`), so the table must hold every pc;
a smaller one changes what the VM reads.

### The choice (written before step 3's first commit)

By the rule's text, read the strict way:

- **Built: `coldsend3`**, as the lowering's switch `--cold-send-helper`:
  a send in a cold function is one tail call of a shared `k_send` that
  holds no ordinary call. -27.6 percent of the text, 1.005 by the geomean,
  no kernel past 1.041 (s = 0.022, limit 1.072). It is the only lever that
  passes alone, so the "together" clause is the lever alone, measured
  again in step 4's Mac bar.
- **Not built:** `sendhelper3` (geomean 1.023 over 2 percent, `fib` 1.188
  over 1.072), `sendhelper` (1.071, `fib` 1.394), `hotfew` (1.052,
  `st-closures` 1.361), `rethelper` (`fib` 1.075, 0.003 over 1.072),
  `coldret` and `slowmerge` (under 5 percent of text), `coldisa` (no bytes).
- **The other reading.** `rethelper`'s `fib` is 1.075 against a limit of
  1.072, with cycles 1.061. Read with `fib`'s own spread or rounded to two
  places it would pass, and with `coldsend3` it would make 3 031 936 bytes,
  1.323 of P ("near"). The strict reading is taken; it is said for the
  owner.
- **Expected verdict**: the product module with `coldsend3` is 3 461 180
  bytes, 1.511 of P on the kernel image (1.510 on the Sample's): "does not
  stand" by the rule.
- **The frontier** (measured in step 4's Mac run as labelled arms that
  decide nothing): to 1.35 the cheapest measured configuration is
  `coldsend3` with `rethelper` (1.323); to 1.15, `sendhelper3` (1.036,
  every send through the helper).

### Step 3: the lever the rule chose

- **`--cold-send-helper`** (`--no-cold-send-helper`; `LOWER_COLD_SEND_HELPER`
  in `lower/src/lib.rs`, `AOTOptions.lowerColdSendHelper`): a send in a cold
  function is one tail call of the shared `k_send` with the selector and two
  packed words, as constants after the operands' flush. `k_send` is the
  poll, the count, the receiver's class, the cache probe, the native
  activation's tail call; the poll's slow half tail-calls `k_poll_send` and a
  miss or a method with no native code `k_send_rest`, so it holds no
  ordinary call and saves no register. Hot functions keep their sends
  inline. On in the lowering's product configuration, off under `--full`
  (as `--cold-minsize`, its C counterpart, is); `--full --cold-send-helper`
  turns it on there. `k_send` is defined only when the switch is on, so
  `--no-cold-send-helper` is step 0's module byte for byte (4 781 184).
- **The product module** (`step1/size/step3-sizes.txt`): 3 460 428 bytes on
  the kernel image (1.510 of P's 2 291 296), 3 460 600 on the Sample's
  (1.510 of 2 292 348); `--full` 12 073 092, `--full --cold-send-helper`
  8 310 020.
- **The ceiling**: `native-check.sh cc` fails when `lowered-subset`'s text
  passes 3 529 637 (kernel image) or 3 529 812 (the Sample's), the measured
  text and 2 percent (`step3/native-cc-subset.txt`: "size lowered-subset
  ok"; with a ceiling of 3 000 000 by hand, `step3/native-cc-ceiling-broken.txt`:
  "size lowered-subset FAIL: 3460428 of the kernel image's ceiling 3000000",
  rc 1).
- **The test**: `theColdSendHelperCountsItsSendsAndItsBrokenVariantDoesNot`
  (`LoweringTests.swift`): a send that runs in a cold function, interpreted,
  with the helper and without it, 20 sends in ten runs each; the broken
  variant `brokenLowerHelperNoCount` (`LOWER_BROKEN_HELPER_NO_COUNT`, a
  helper that does not count its send) reads 10, and the same variant with
  the helper off 20. The existing `brokenNoSendCount` covers the helper
  too (it leaves the count out there as well).

### The verdict on size, by the rule's text

**Does not stand, on both images.** The lowering's product module is
3 460 428 bytes of text on the kernel image, 1.510 of P's 2 291 296, and
3 460 600 on the Sample's, 1.510 of 2 292 348 (2.087 and 2.086 before this
part). "Near" needs 1.35, "stands" 1.15.

### Step 4: the Mac bar and the devices

**The Mac** (`~/kajo-scratch/cranelift-size/bar/mac-bar.txt`,
`mac-bar-table.txt`; 08:12 to 08:21 on the step 3 commit f61c73d's build):
seven arms, five launches each, one kernel a launch, 1 worker, the order
rotated, every kernel one checksum in every launch of every arm. I
interpreted, P the C product, Kb f68f9a1's lowering product (the base), Kb2
the base again (the control), Ka this part's product, and two frontier arms
labelled so (they decide nothing): F135 (`coldsend3` with `rethelper`) and
F115 (`sendhelper3`), both from step 1's bounds crate. The control read
0.964 to 1.030: **s = 0.036**.

| Kernel | I ms | P ms | Kb ms | Ka ms | Ka / Kb | Ka / P | F135 / Kb | F115 / Kb |
|---|--:|--:|--:|--:|--:|--:|--:|--:|
| `arith` | 1817.7 | 188.6 | 211.5 | 216.8 | 1.037 | 1.161 | 1.021 | 0.999 |
| `fib` | 1392.3 | 467.2 | 404.3 | 406.2 | 1.017 | 0.888 | 1.054 | 1.164 |
| `sends` | 1670.7 | 944.3 | 941.2 | 943.6 | 1.002 | 0.988 | 1.037 | 1.044 |
| `alloc` | 2900.6 | 2170.6 | 2138.5 | 2132.8 | 0.998 | 0.983 | 1.004 | 1.035 |
| `ivars` | 1812.9 | 405.3 | 435.9 | 433.4 | 0.999 | 1.060 | 1.004 | 1.009 |
| `walk` | 3579.5 | 3353.5 | 3378.1 | 3359.9 | 0.993 | 1.003 | 0.998 | 1.015 |
| `storeheavy` | 2103.8 | 589.1 | 623.8 | 627.4 | 0.991 | 1.053 | 1.008 | 0.993 |
| `closures` | 3240.6 | 1666.4 | 1641.3 | 1653.5 | 0.999 | 0.994 | 0.997 | 0.975 |
| `floats` | 1861.2 | 1531.2 | 434.1 | 433.9 | 0.996 | 0.283 | 1.023 | 0.993 |
| `st-sends` | 1390.6 | 300.4 | 301.2 | 294.5 | 0.972 | 0.982 | 1.005 | 1.034 |
| `st-ivars` | 1805.7 | 410.8 | 430.9 | 432.9 | 1.017 | 1.056 | 1.012 | 1.019 |
| `st-closures` | 3190.1 | 1270.9 | 1382.9 | 1399.7 | 1.007 | 1.096 | 1.014 | 1.009 |
| geomean | | | | | **1.002** | 0.918 | 1.015 | 1.023 |

(The I, P, Kb and Ka columns are medians of five; Kb's median is the ratio's
base.) The built set inside the "together" clause: geomean 1.002 (at most
1.04), worst `arith` 1.037 (at most 1.08 + s = 1.116; cycles 1.007,
instructions 1.000). Golden at 1 and 8 workers with Ka's modules: every
kernel the interpreter's checksum and sends (`bar/golden-1-8.txt`).

**The frontier** (for the owner; nothing built for it; prices are the
labelled arms of the Mac run against Kb):

| Reaches | Configuration | Kernel image text | of P | geomean | worst kernels |
|---|---|--:|--:|--:|---|
| (built) | `--cold-send-helper` | 3 460 428 | 1.510 | 1.002 | `arith` 1.037 (placement) |
| 1.35 | the cold send helper and a return helper everywhere (`coldsend3`, `rethelper`) | 3 031 936 | 1.323 | 1.015 | `fib` 1.054, `sends` 1.037 |
| 1.15 | the send helper everywhere, with no ordinary call (`sendhelper3`) | 2 374 276 | 1.036 | 1.023 | `fib` 1.164, `sends` 1.044, `alloc` 1.035, `st-sends` 1.034 |

In step 1's run the same two read 1.012 and 1.023 by the geomean for
`rethelper` alone and `sendhelper3`, `fib` 1.075 and 1.188.

**The devices** (`device/rows-iphone.txt`, `rows-ipad.txt`, tables
`table-iphone.txt`, `table-ipad.txt` from `device/table.py`). One bundle
per device from f61c73d's tree with the device patch (`device/apply.py`,
never committed): I, P (`native=1`), Kb (`native=before`, f68f9a1's
library), Kb2 (the same again, the control), Ka (`native=cranelift`);
twelve kernels, 1 worker, five runs, the order rotated, every launch
printed with its thermal state, cycles and P-core clock. Every launch gave
a row, bound its module and answered the interpreter's checksum (and its
sends for the lowering's arms).

| Clause | iPhone 13 Pro (08:26 to 08:38) | iPad Pro (08:40 to 08:55) |
|---|---|---|
| s (Kb2 / Kb) | 0.984 to 1.020: 0.020 | 0.996 to 1.010: 0.020 (the floor) |
| Ka / Kb, geomean (at most 1.02) | 1.000: holds | 1.001: holds |
| worst kernel (at most 1.05 + s) | `arith` 1.020: holds | `sends` 1.007: holds |
| together (1.04, 1.08 + s) | holds | holds |
| Ka / P, geomean | 0.888 | 0.887 |
| thermal | started nominal; 78 nominal, 69 fair, 153 serious launches of 300, every arm alike (the rotation) | 300 of 300 nominal |

Ka against Kb per kernel: the iPhone 0.981 (`st:closures`) to 1.020
(`arith`), cycles 0.986 to 1.014; the iPad 0.996 to 1.007, cycles 0.997 to
1.007. `walk` against I: the iPhone 1.080 (Kb 1.097, P 1.081), the iPad
0.933; on the iPad every `walk` launch of every arm sat in one mode this
block (12.50 to 13.07 billion cycles for the native arms, 2.49 GHz in every
launch), so the two modes part 3 saw did not show. The lever passes the
speed clauses on both devices; open question 1 does not arise.

Both devices were left with the repository's own shell (`device/restore.txt`:
`scripts/device.sh build` from the working tree at f61c73d, no
`KAJO_SHELL_AOT`); the iPad no longer holds part 3's patched shell.

### Also checked

- The C producer's output is the starting commit's byte for byte:
  `kajo aot` without `--producer` from the kernel image (product, 10 files;
  `--full`, 21 files) and from the `floats` kernel (4 files), f68f9a1's
  `kajo` against f61c73d's (`step3/c-identical.txt`).
- The new tests once under the sanitizer with twelve busy loops
  (`step3/tsan12.txt`): 3 tests passed, no sanitizer report, 12 of 12 loops
  alive at the end.

- The whole VM suite on the lowering by hand on f61c73d
  (`KAJO_NATIVE_PRODUCER=cranelift KAJO_NATIVE_HARNESS=1
  KAJO_NATIVE_RUNTIME=1 swift test --filter KajoVMTests`,
  `step3/suite-native-lowered.txt`): "Test run with 541 tests in 8 suites
  passed after 1227.059 seconds", rc 0. Part 3's one failure there
  (`theSmallFloatPathAllocatesNothing`) is step 0's.
- One run of each thing this part adds: `nativeFloatAnswers=120000000` on
  `floats`' run line (step 0); `kajo aot --producer cranelift` with no
  option, `--no-cold-send-helper`, `--full` and `--full --cold-send-helper`
  (`step1/size/step3-sizes.txt`, each line's `options=`); the ceiling's
  pass and, with `KAJO_SIZE_CEILING_KERNEL=3000000`, its failure (step 3);
  `brokenLowerHelperNoCount` in its test ("broken variant 10" of 20).

### The tier (e83c093; the code is f61c73d's, the later commits doc only)

`just check` chose the core tier from 13 files and ran its 21 gates in
10 105 s: **`failed=1`**, `swift-test-load` (rc 1), every other gate rc 0,
every gate `leftover=0` (`~/kajo-scratch/cranelift-size/check/gates.log`;
swift.org 6.4.2 first on PATH, `check/env.txt`).

**The failure** is one test of the tools shard,
`ProjectDirectoryTests.eachTargetWritesOnlyIntoItsOwnDirectory`:
`projectListing(db.path)` read `["Planted.class.st"]`, the reply of the
`FakeTarget` of `aConnectThatNamesADirectoryIsRefusedAndNothingIsWritten`,
which ran beside it, written into target b's directory
(`check/bundles/swift-test-load.tools.txt`). Counted under a rule written
first (`thin/rule.txt`, `rule-time.txt`): `swift test --filter
ProjectDirectoryTests` 40 times on each commit, interleaved, under twelve
loops (12 of 12 alive at the end; `thin/counts.txt`). **Head 2 of 40, the
starting commit f68f9a1 1 of 40** (its failure the same test, target a's
directory). By the rule: present before this part, not the module's. The
reading of the cause, not shown: a reply that reaches another test's host
is a connection's descriptor or socket shared between two tests running in
one process (the shape of decision 60); decision 56 recorded this test
failing once. The tier was not run again for it.

Against the last tier (`~/kajo-scratch/cranelift-part-3/check/gates.log`,
5a4749b, 10 688 s): `swift-test-load` 877 to 690 s and `linux` 2217 to
1832 s (the native test cache warm: the random programs' modules were made
in part 3's run), `soak` 171 to 160, `apps` 143 to 132, `test-release` 192
to 201; every other gate within 2 percent. The new tests cost seconds.
`native-cc` prints "size lowered-subset ok: under the ceilings 3529637 and
3529812". The aligned A/B against f68f9a1: 1 worker 0.983 to 1.004,
instructions 1.000 on every kernel; 8 workers 0.962 to 1.047 with
instructions 0.999 to 1.003 (the second side's pattern of decisions 66 and
72): the interpreter unchanged. The margins table: no row THIN or PAST.
Fuzzers: "libFuzzer build: ok" four times, 2.06, 3.10, 0.76 and 1.84
million runs. The Linux gate 1832 s of its 3600 s bound, 540 tests a VM
piece, `findings_skipped=2`, `loops_alive=12/12`. Both matrices: rc 0.

### Deviations from the brief, each reversible

1. **The lever is a send helper in the cold functions, not a general
   "minsize" for them**, and its switch is a lowering name
   (`--cold-send-helper`), not the C generator's `--cold-minsize`: the two
   do different things. Like `--cold-minsize` it is off under `--full`,
   unlike part 3's switches.
2. **The levers were built over the step 0 commit and measured against
   f68f9a1's module**, as the rule names the base. Step 0's counter is in
   every lever's arm (`floats` instructions 1.073); its cost was bounded on
   its own first.
3. **`W_NFLOATS` is outside the layout hash** (step 0): a constant inside it
   would have changed every C module.
4. **"Each lever off and on in the golden gate"** is read as the gate's
   existing configurations: `lowered-subset` has the helper on, `lowered`
   and `lowered-plain` (`--full`) off; no configuration was added. The
   helper with every method (`--full --cold-send-helper`) is made in this
   doc's size line and by no gate.
5. **The frontier's arms come from step 1's bounds crate**, not from
   switches of the committed lowering; they are labelled in the Mac run and
   decided nothing.
6. **The first `scripts/device.sh build` for the iPhone answered rc 1 with
   no error line** (`device/build-iphone.txt`); `xcodebuild` run alone with
   the same arguments then built in 120 s (`device/xcodebuild-iphone.log`)
   and `device.sh build` installed. Not looked into.

### Not done, not verified

- **The verdict is "does not stand"**: 1.510 of P on both images. The
  rule built one lever; 1.35 and 1.15 are reached only by configurations
  the rule did not let through (the frontier).
- `rethelper` failed its kernel clause by 0.003 on `fib`; the other
  reading is in the choice.
- The cold function's jump table and entry blocks (9.0 percent) were not
  bounded: a smaller table changes what the VM reads.
- The tier's one failure is not this part's (counted); its cause is a
  reading.
- The per-pc tables' bytes (data, not text) were not measured here.
- The iPhone block ran at "serious" for 153 of its 300 launches, every arm
  alike.
- Linux and x86-64: the helper is not measured there (the Linux gate's
  tests run it).

### Found, and not this part's

- `ProjectDirectoryTests.eachTargetWritesOnlyIntoItsOwnDirectory` fails
  under load on both commits (2 of 40 and 1 of 40): one test's
  `FakeTarget` reply reaches another test's host.
- The aarch64 code of the lowering spends 13 percent of the product's text
  in tail-call instructions with their argument moves and 15 percent in
  constants and address arithmetic the optimizer places; a helper's
  callee-saved registers are saved and restored on its fast path whenever
  it holds any ordinary call (Cranelift has no shrink-wrapping).

### Open questions

1. **Is the frontier's 1.35 configuration worth its price?** The cold send
   helper with a return helper everywhere: 1.323 of P, 1.5 percent by the
   geomean, `fib` 5.4 percent on the Mac (1.075 in step 1). Recommended: no
   change now; read the return helper again on the devices before it is
   considered, since its cost is on `fib`, where the iPhone's clock already
   costs native code.
2. **Is the 1.15 configuration worth its price?** Every send through the
   helper: 1.036 of P, 2.3 percent by the geomean, `fib` 16 to 19 percent.
   Recommended: no; the owner's speed work on the iPhone comes first, and
   `fib` is the kernel that would pay.
3. **`native-cc`'s ceiling** (built as recommended, the brief's question 2):
   recorded at the measured text and 2 percent; a lever that grows the
   module moves it in the same commit. Recommended: keep.
4. **`W_NFLOATS` into the layout constants when part 5 removes the C
   generator.** Recommended: yes, in part 5.
