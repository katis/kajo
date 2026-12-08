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
back.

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
