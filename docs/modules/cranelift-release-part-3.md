# Release with Cranelift, part 3: the slow paths and the product's configuration in the lowering

## Status

Brief, 2026-12-07, by the main session. The owner the same day, to
decision 81's four questions: "go with recommended for all for now". So:
part 3 is briefed next, before the tier's core module; a build agent
builds it and the main session verifies; a read-only reviewer reads the
lowering first; and decision 80's device rule is the bar for removing the
C generator ("stands" on both devices).

This is part 3 of `docs/modules/cranelift-release.md`. Parts 1 and 2 are
built (decisions 80 and 81). Parts 4 and 5 get their own briefs. Below,
"step" is a step of this part and "part" a part of the module.

Built 2026-12-07 and 08 by a build agent ("As built" below) and verified
by the main session from its files; the record is
`docs/decisions/82-cranelift-release-part-3.md`, which says first what is
not met: the device rule reads "does not stand" on `walk` and on size.

## What it is

Part 2 put the Cranelift lowering (`lower/`) in the repository as a second
producer beside the C generator. It is correct and it is not yet good
enough to ship: on the devices it is slower than the interpreter on one
kind of code, much slower than clang on another, and it has one of the C
generator's four size levers.

Part 3 makes the lowering's code what an app could ship. It changes the
lowering's code shape where a measurement says to, gives the lowering a
product configuration, and reads the devices again with the rule that was
written before part 1's rows. It changes no default: `kajo aot` without
`--producer` is still the C generator.

## What is known (check these before building on them)

All at 1 worker unless said. K is the lowering, C the C generator with
clang `-O2`, P the C generator's product configuration (what ships), I
interpreted.

- **The devices, part 1** (decision 80, 9e539f1, `--full` both):
  K over C by the geometric mean of twelve kernels 1.105 and 1.118 on the
  iPhone 13 Pro, 1.044 on the iPad Pro. By the rule: "does not stand" on
  both. What fails it:
  - `floats`: K over I 1.081, 1.083 (iPhone), 1.088 (iPad). C over I is
    0.88 to 0.93.
  - `walk` on the iPhone: K over I 1.055 and 1.044. P over I is 1.077
    there, so what ships today fails the same clause. C over I is 0.98.
  - `st:closures` on the iPhone: K over C 1.339 and 1.370.
- **The Mac, part 2's golden gate, one run each** (072d016): K over C
  1.15 by the geometric mean with every method (`arith` 1.28, `floats`
  1.26, `storeheavy` 1.19, `st-ivars` 1.19, `ivars` 1.16, `st-closures`
  1.42); with the subset against P 1.10 (`st-closures` 1.51, `storeheavy`
  1.26, `floats` 1.21, `arith` 1.18). `floats` is level with the
  interpreter (1.02, 1.01).
- **One arm tried after part 1's rows** (`KAJO_LOWER_HOT=special,exec` in
  the second experiment's crate, not in `lower/`): a hot function after
  every special send and every instruction the VM runs took `st:closures`
  on the iPhone from 1.37 to 1.12, moved `floats` by 3 percent, made
  `walk` on the iPad worse in its one block (0.99 to 1.15) and added 18
  percent of text.
- **Size** (072d016, the kernel image, object bytes): K 14.95 MB with
  every method (C 18.06); K 5.87 MB with the subset (C 4.35). Text bytes
  in a device bundle, part 1: P 2.30 MB, C 13.92, K 11.80. The Sample's
  module is 2.59 MB under P (AOT 2), at 0.962 of the full configuration's
  speed.
- **The lowering's shape** ("Part 2 as built"): six-word functions in
  Cranelift's tail convention, no ordinary call in a hot function, slow
  paths that flush the operands to the frame and tail-call one of twelve
  shared functions, which continue through the resume table. The C
  generator's shape under Cranelift was 3.8 times slower (decision 78).
- **The lowering's options today**: the subset, Cranelift's verifier on
  or off, four broken variants. Cranelift's `opt_level` is `speed`. It
  has no `--hot`, no send helper, no shared tails, no cold functions for
  size.
- **Cranelift's verifier** is 39 percent of the lowering's time and is on
  by default.
- **The interpreter's SmallFloat path** (`smallFloatArith` in
  `ObjectModel/Numbers.swift`, `smallFloatSpecial`, `floatPrimitiveQuick`)
  answers a SmallFloat operation before any register save. It took
  `floats` to 0.43 of its earlier time in the interpreter. Generated code
  has no such path in either producer: every float operation is the VM's
  special send.
- **The random programs have no float step** (read 2026-12-07:
  `Tests/KajoVMTests/Workers/RandomPrograms.swift` names no float). The
  only float code any native test runs is the `floats` kernel.
- **The review** of the lowering by a second reader
  (`docs/reviews/2026-12-07/lowering.md`): no fault found in the code
  generation; eight findings around it, of which two matter most. The
  object lacks the section an app finds its module by (F1; the gates
  only ever loaded a dylib). And the inline store, the most delicate
  path, is reached by no test that stresses it (F2; the random programs
  store only through `at:put:`, which the VM runs). They are step 0.

## Starting positions (to be measured in step 1; say where one was wrong)

1. An inline SmallFloat path in the lowering (two tag tests, the four
   operations and the six comparisons on the decoded doubles, the result
   encoded when it fits, the slow path otherwise) takes `floats` under the
   interpreter's time on the Mac.
2. `st-closures`' cost on the Mac is the same as on the iPhone: the code
   after an instruction the VM runs continues in the cold function, whose
   entry is a jump through a table. A hot function after such an
   instruction, limited to the instructions that need it, closes it for
   less than the 18 percent of text the unlimited form cost.
3. The 1.16 to 1.28 on `arith`, `ivars` and `storeheavy` is instructions
   the lowering emits and clang does not (a tag test done twice, an
   overflow test as a compare after the add, a barrier sequence that is
   longer), not Cranelift's code for the same instructions. Count the
   instructions of one loop iteration in both.
4. `walk`'s loss to the interpreter on the iPhone has one cause in both
   producers (P is 1.077 of I there): instructions under an outstanding
   miss, where the phone's core overlaps little.
5. A send helper and Cranelift's `speed_and_size` bring the kernel
   image's module, with the subset, to within 1.15 of P's text for at
   most 4 percent of speed.
6. Cranelift cannot set an optimization level for one function, so "cold
   functions for size" has no form in the lowering.

## The rule, written before the numbers

Copy this section with its time into the scratch directory and commit
this brief before any number of step 1 is read. The thresholds are the
main session's; the owner may move them. A clause is no tighter than the
spread of the base against itself, which step 1 measures first.

**Choosing what to build (the Mac, step 1).** For each candidate change,
a bound from a build that is not committed:

- A speed change is built if its bound takes a named kernel at least 5
  percent toward its target and costs no other kernel more than the
  spread and the kernel image's module at most 10 percent of text.
- A size lever is built if it takes at least 5 percent of the module's
  text for at most 2 percent of speed by the geometric mean and no kernel
  more than 5 percent. Levers are priced one at a time and then together.
- A candidate that meets neither is not built and is said, with its
  numbers.

**The verdict (the devices, step 4)** is decision 80's rule, its
thresholds unchanged:

1. Correct first, as there.
2. Speed, per device, K over C by the medians, with s the half-width of C
   against itself (at least 0.02): "stands" if the geometric mean is at
   most 1.15 and no kernel is above 1.30 + s; "does not stand" if the
   geometric mean is above 1.25 or K is slower than I on some kernel by
   more than s; "near" otherwise.
3. Thermal: between blocks the device is waited back to nominal (a bound
   of 20 minutes; if it does not come, the block's state is said), and
   every arm's rows by thermal state are tabulated.
4. **The pair that is judged is the pair that ships**: K in the
   lowering's product configuration against P. The full pair (K `--full`
   against C `--full`) is run in the same bundle and reported with the
   same clauses, as the module's part 1 ran them. (Open question 1.)
5. Size: "stands" if the lowering's product module is at most 1.15 of
   P's text bytes on the kernel image and on the Sample's image; "near"
   up to 1.35; "does not stand" above.

No arm is added for the verdict after its rows are read. An arm added
afterwards is labelled so and decides nothing.

## Parts

The steps of this part. Step 1 measures and builds nothing else.

### Step 0: the review's findings

`docs/reviews/2026-12-07/lowering.md` (one reader, read-only, 2026-12-07,
at 24625bf): eight findings, and "nothing serious in the code generation
itself": every opcode, every exit's flush and every entry's reload match
the C generator. The main session checked each finding's lines against
the code; they are as the report says. For each: the test first, failing
on the starting commit where it can, then the fix. Their commits come
before any change of shape, so that step 1 measures a lowering that is
right.

| Finding | What to do here |
|---|---|
| F1: the object has no `__DATA_CONST,__kajo_native` section and nothing keeps its descriptor alive, so an app that links it would find no module | Emit the section with a pointer to the descriptor. `native-cc`'s lowered rows count the section in the object (`otool -l`) and fail on 0. Then measure, do not guess: link the object into a small executable with `-dead_strip` and say whether the descriptor and the code survive, and what keeps them if not (a section attribute `cranelift-object` can set, or a linker option the module's part 4 will pass). Part 4 builds on that sentence. |
| F2: no test drives the lowering's inline store through its conflict, barrier and remember paths, and no broken variant touches the store | First count: a counter of each of the three paths under the lowering on the golden kernels and the kernel's tests, so "never reached" is a number. Then the random programs get a step that stores through an accessor (`store_ivar`) and one through a block writing an outer temp (`store_tv_slot`), in every configuration, for all three engines. A broken variant with a plain store in place of the atomic one, and one that leaves out the remember, each failing a verifier there (or, if it is a data race by construction, skipped under the sanitizer and run by hand, said so). The other unforced paths the finding lists (the block activation's fallback, the overflow path from a native send, `fail` for a non-Boolean jump, an instruction with `ext`, the primitive activation's fallback frame): a test each under both producers, or the reason one cannot be written. |
| F3: a method past 2^24 bytes of code panics the whole module or packs a wrong pc; a resume pc with no traced depth panics | The lowering declines such a method with a reason, as it declines `max_stack > 4096`; a facts text at the limit and one past it are the test; `wpack` has a unit test at each field's limit. The C generator is not changed. |
| F4: `libraryPath` resolves "beside the executable" from `argv[0]`, which is the current directory when `kajo` is run from PATH, and then tries the current directory's `.build` | Resolve the executable's real path (the platform module has the call or gets it), drop the current-directory candidate, and test with a planted file. |
| F5: the lowering accepts and ignores every generator option but the subset | An option the lowering does not implement is refused with a line, by `kajo aot` and by the tests' `KAJO_AOT_OPTIONS`. As step 2 builds an option it leaves the refused list. |
| F6: no gate checks the instructions of the post-store check | `native-cc`'s lowered rows disassemble one method with a `store_ivar` and assert the atomic store and the atomic load of the state word (`stlr`, `ldar`), as `just arc-check` does for the Swift probes. |
| F7: a fall-through to a pc with no block becomes a trap at run time | Refused when the module is made. |
| F8: an empty facts text hands a null pointer across the boundary | Guarded on both sides; a row in the refusals' test. |

If a finding turns out wrong, one sentence saying why, with the line.

### Step 1: measure, and build nothing else

On the Mac, with patches that are not committed (the cheating builds are
never committed):

1. **The spread.** C against itself and K against itself, interleaved,
   five launches each, every launch printed with the fastest beside the
   median, cycles and instructions from the run line.
2. **Where the instructions are.** For `arith`, `ivars`, `storeheavy`,
   `floats`, `st-closures` and `walk`: the hot loop's instructions per
   iteration in K and in C from the disassembly, and
   `workerInstructions` and `workerCycles` per send or per iteration for
   both. A table: kernel, K's count, C's count, what the difference is
   made of.
3. **Bounds.** One build each, the kernels and the kernel image's text:
   - `floats` with the float operations inline and no check of the
     result (wrong for some values; a ceiling, not a candidate);
   - a hot function after every instruction the VM runs, and after only
     the ones the table of item 2 names;
   - each instruction-count difference of item 2 removed where a
     one-day patch can;
   - the send helper; `speed_and_size`; both.
4. **`walk` on the iPhone.** One block on the phone: I, P, C and K with
   the subset, `walk` only, five runs with the order rotated, cycles and
   instructions on each line. It answers position 4 or says it could not.
5. Each starting position: held or not, with its file.

Then the choice by the rule, written into this doc before step 2 starts.

### Step 2: the changes the rule chose

Expected, if the positions hold: the inline SmallFloat path; the
continuation after VM-run instructions; the instruction-count fixes; the
size levers that passed. Each is an option of the lowering (a flag bit,
named in `AOTOptions` and on `kajo aot`'s line), so that the gates can
run with it off and a broken variant can leave out its check.

The SmallFloat path follows the interpreter's (`smallFloatArith`): the
same operands accepted, the same results, the same cases left to the slow
path. Where it and the interpreter could differ (a NaN, an infinity, a
result that does not fit a SmallFloat, negative zero, a mixed integer and
float operand, a division by zero), the test below decides, not a
reading.

### Step 3: the lowering's product configuration

`kajo aot --producer cranelift` with no other option is the
configuration the rule chose, as `kajo aot` with no option is the C
generator's. `--full` stays every method with no lever. The options'
line (`options=`) names what was on.

### Step 4: the devices

The iPhone 13 Pro and the iPad Pro, arms in one bundle so the rows
interleave: I, P, C `--full`, K product, K `--full`, P again (the base
against itself). Twelve kernels, one kernel a launch, 1 worker, three
runs with the order rotated, cycles and instructions and the thermal
state on every line. `experiments/cranelift-device/rows.sh` and
`table.py` are the starting point; the modules now come from `kajo aot
--producer cranelift --target arm64-apple-ios18.0`. The shells' choice of
a module by name is still an uncommitted patch in a scratch copy of the
tree (the module's part 4 makes it product); its diff is kept in the
scratch directory.

Then the rule's five clauses, read once, per device.

## Tests

Before the code where possible. Tests of new code cannot fail on the
starting commit; their evidence is the broken variants.

- **A float sweep**: every float operation and comparison of the
  SmallFloat path over a seeded set of operand pairs that holds the edge
  values (zeros of both signs, the largest and smallest SmallFloat, the
  first values that do not fit, infinities, NaN, small integers mixed
  with floats, a zero divisor), run interpreted, under the C producer and
  under the lowering: the three answers are the same object for
  immediates and equal bytes for boxed Floats, and an error is the same
  error.
- **Broken variants** for the SmallFloat path, each failing the sweep
  with a value the variant defines: the result's fit not checked; an
  operand's tag not checked.
- **A broken variant for each new continuation shape**: the operands not
  reloaded on entry (the module's part 2 has `brokenLowerWrongReload`; say whether it
  covers the new entries or a new one is needed).
- **The random programs get a float step**, for all three engines'
  tests, if a float step keeps their model exact; if it cannot, say why
  and leave the sweep as the float test.
- **The oracle** as in the module's part 2: the lowering's native sends are the C
  producer's in the same configuration. If a change makes them differ by
  design, the oracle compares what still must be equal and the doc says
  what it gave up.
- **Each new option off and on**: the kernels' checksums and send counts
  the same, in the golden gate.
- **Size**: the kernel image's and the Sample image's module text under
  each configuration, printed by `native-cc`.
- The whole VM suite on the lowering by hand, as the module's part 2 ran it
  (`KAJO_NATIVE_PRODUCER=cranelift KAJO_NATIVE_HARNESS=1
  KAJO_NATIVE_RUNTIME=1`).
- A new suite is run once under the sanitizer with a dozen busy loops
  before the tier meets it, and timed at the gate's size.

## The bar

- Step 0: every finding of the review answered as its row says; the
  store paths' counts before and after the new random-program steps.
- Step 1's tables and bounds, each with its file; the rule's copy with a
  time before the first number; each starting position held or not.
- The choice written before step 2's first commit.
- On the Mac, product configuration, interleaved launches: `floats` not
  slower than interpreted by more than the spread; `st-closures` at most
  1.30 + s of the C producer's; the geometric mean of twelve kernels at
  most 1.15; no kernel that was at or under 1.05 in the module's part 2 above 1.05 +
  s. Golden at 8 workers right.
- The float sweep, the broken variants, the oracle, the kernel's 271 and
  the tools' 332 tests under every configuration.
- The verdict: the rule's five clauses read for both devices. **"Stands"
  on both is the target. If it reads "near" or "does not stand", that is
  said first in the hand-back with the kernels named**, and nothing is
  added to change it.
- The default producer unchanged: a module made without `--producer` is
  byte for byte the starting commit's; the aligned A/B shows the
  interpreter unchanged.
- `just check` on the final code commit, the core tier. The gate times
  against `~/kajo-scratch/cranelift-release/check/gates.log`, the new
  tests' cost said.
- One quoted run of every option and mode this part adds.

## Rules of the house that bind here

- `docs/PROCESS.md` in full: its constraints, its git rules, one thing
  measuring at a time, work files in `~/kajo-scratch/cranelift-part-3/`.
- Devices only through the repository's scripts, never while a gate or a
  measurement runs on the mini. A signing prompt is the owner's: report
  it as blocking, do not answer it.
- A bound before a build; a rule before its numbers; a clause no tighter
  than the spread; arms interleaved; every launch printed.
- Read the disassembly before naming a cause, and check an explanation
  on the machine that showed the cost.
- `scripts/lower-build.sh` is the one place cargo is called. No new
  crate: a change to `lower/Cargo.toml` or `Cargo.lock` is a question for
  the owner, not a commit.
- Cheating builds and the device patch are never committed.
- `AGENTS.md` and `docs/PLAN.md` are the main session's.

## Not in this part

The generated project, the shells' image phase and the dmg (part 4). Any
change of default, and removing the C generator (part 5). A SmallFloat
path in the C generator. The interpreter. The tier that compiles while
an image runs. x86-64. 8-worker rows on a device and the scenario matrix
beyond what the tier runs.

## Deliverables

The review's fixes with their tests; step 1's tables, bounds and choice;
the changes; the lowering's product configuration; the tests; the device
rows and the verdict; this doc's "As built"; a hand-back map (commits,
each number with its file, `gates.log`, deviations, not done, found and
not this part's, open questions with recommendations, processes checked
dead, the devices' state).

## Open questions

Decisions only; build the recommended option where one is given.

1. Which pair does the device rule judge: the pair that ships (the
   lowering's product configuration against P) or the full pair, as the
   module's part 1 ran? Recommended: the pair that ships, with the full pair run and
   shown beside it. Part 5 removes what ships, so that is what the bar is
   about.
2. `walk` on the iPhone: what ships today is slower than interpreted
   there (P over I 1.077), so the clause "K slower than I" can fail for a
   reason that is not the lowering's. Recommended: the clause stays as
   written. Step 1 finds the cause first; if the lowering then matches or
   beats P there and still fails the clause, the question comes back to
   the owner with the cause.
3. The size clause's thresholds (1.15 "stands", 1.35 "near") are new
   here. Recommended: as written.

## As built (2026-12-07, the build agent)

Starting commit 0237640. Rust 1.100.1 (pinned), Cranelift 0.138.1,
swift.org 6.4.2 first on PATH, Apple clang 21.0.0. Work files in
`~/kajo-scratch/cranelift-part-3/`. The rule's copy:
`rule.txt`, `rule-time.txt` (21:25:29, before any number of step 1).

### Step 0: the review's findings

Each test was run before its fix (`step0/before-f3-f4-f7.txt`: the three
failing, F3 with the library's own panic "the lowering failed: assertion
failed: pc < (1 << 24) ...", F4 answering this checkout's
`.build/lower/release/libkajo_lower.dylib` for the executable "kajo", F7
lowering the fall-through). F8's empty text was not run before its fix: on
the starting commit it is `unsafelyUnwrapped` of nil, a trap in the debug
test build.

| Finding | What was done | Test |
|---|---|---|
| F1 | The object holds `kajo_native_ref`, a pointer to the descriptor in `__DATA_CONST,__kajo_native` (Mach-O targets), marked used (`N_NO_DEAD_STRIP`), as the C's `used, section(...)` is. Measured (`step0/f1/`): an executable that names nothing of the module, linked with `-dead_strip`, keeps the section and all 109 functions (51568 text bytes of the object's 51660, the rest alignment), and reads the descriptor through `getsectiondata` (magic, 20 groups, 91 resume points). A C control with the same section and no `used` loses section and data under `-dead_strip`; with `used` keeps both. So the used symbol keeps the module; part 4 needs no linker option for it. `native-cc`'s lowered rows count the section in the object and in such an executable, and fail on 0 | `native-cc` (`step0/native-cc-2.txt`) |
| F2 | Counters of the three out-of-line halves (`nativeStoreBarriers`, `nativeStoreConflicts`, `nativeRemembers`, on the run line and in `kajo test`'s summary). The random programs gained store steps (below). Broken variants `brokenLowerNoRemember` and `brokenLowerPlainStore` | `aLoweredStoreWithoutItsRememberFailsTheYoungVerifier`, `aLoweredStoreWithABrokenVariantByHand`, `theSlowPathsNoTestForcedAgreeUnderBothProducers`, `theStackGrowsUnderBothProducersThroughSendsAndBlocks` |
| F3 | The lowering declines, with a reason, a method of 2^24 bytes of code or more and a method with a hot or resume pc that has no traced depth (`decline_reason`; the declines reach `kajo aot`'s stderr as "declined: name: reason", as the C generator's do). The C generator is not changed | `theLoweringDeclinesWhatItCannotPack`; the crate's `the_packed_word_at_each_fields_limit` |
| F4 | `libraryPath` takes the process's own path (`Bundle.main.executablePath`), refuses a relative one, and has no current-directory candidate | `theLibraryIsFoundBesideTheExecutableAndNeverByTheCurrentDirectory` |
| F5 | `kajo aot --producer cranelift` and the tests' `KAJO_AOT_OPTIONS` under the lowering refuse `--hot`, `--[no-]send-helper`, `--[no-]shared-tails`, `--[no-]cold-minsize`, `--return-marker`, `--no-inline-stores` and `--no-inline-closures` with a line (`AOTLowering.unimplementedOptions`) | `theLoweringRefusesTheOptionsItDoesNotImplement` |
| F6 | `native-cc`'s lowered rows disassemble the kernel image's object and require each `stlr` to be followed by an `ldar` within six instructions in the order they run (an unconditional branch followed). Read before writing the check: of 1901 `stlr` in the full module, 1899 are followed at once by the `ldar`; one has a `mov` between and one a `b` to the next block | `native-cc` (878 and 1901 pairs, `step0/native-cc-2.txt`); `theInlineStoreIsAReleaseStoreAndItsBrokenVariantIsNot` (8 `stlr`, the plain-store variant 0) |
| F7 | A fall-through to a pc with no block is a panic when the module is made, answered 2 with the method and pcs | `theLoweringRefusesAFallThroughAndAnEmptyText` |
| F8 | Swift passes a pointer that is not null for an empty text; Rust takes no slice of a null pointer | the same test, refused "do not start with their version line" |

**The store paths, counted** (`step0/random-lowered-stores0.txt` and
`stores15.txt`, 100 seeds a configuration under the lowering;
`step0/store-counts.txt`):

- Before the new steps (`KAJO_RANDOM_STORES=0` gives every seed its old
  program): 0 calls of each of the three halves in all 23 configurations.
- After: `store_barriers` 42 to 2075 calls a configuration where a marking
  cycle or the barrier stress runs (0 where none can), `remember` 128 to 757
  in every configuration with a nursery (0 under `markingAlwaysOn` and
  `youngBarrierAlwaysOn`, where the barriers' path takes every store),
  `store_conflict` 0 in all 23, `relocateEveryLiveBlock` included.
- The golden kernels at 1 and 8 workers: `alloc` 24 004 and 24.7 million
  barrier calls, `walk` 21 731 and 168 080 remembers, every other kernel 0.
  The kernel's 271 tests: 108 502 remembers; the tools' 332: 110 920; no
  barrier call and no conflict in either.
- So the conflict half is still reached by nothing. Forcing it needs a
  relocation of the holder between the store and its check; no test switch
  does that today, and none was added here.

**The store steps.** Each step draws from a stream of its own
(`seed ^ "STORES"`), so every seed keeps its old program and gains steps
between its old ones (15 percent a step, `KAJO_RANDOM_STORES`). A step
stores an integer, the current object or a new Array, either through a
`RCell` accessor (`store_ivar`, the task's cell made by the root, so in
another nursery or old) or through a block writing an outer temp vector
(`store_tv_slot`, the vector scavenged first a third of the time), and
reads it back into the task's sum. Interpreted, under the C producer and
under the lowering, 100 seeds a configuration: no seed failing.

**The broken variants.** `brokenLowerNoRemember` fails the young verifier
in `backgroundCollection` at the first seed when run alone ("entry 1798
(young in 4) names young @... (nursery ...) in slot 0, and is not
remembered for it"). In `eightWorkers` it traps before any verifier
reports: "KajoVM/Collector.swift:211: Assertion failed: marking a reference
to a free entry" (`step0/broken-no-remember-1.txt`). It was a suite test in
`backgroundCollection` at the step 0 commit; in step 2's run of the random
programs beside the other suites it trapped there too
(`step2-random-1.txt`) and took the test process with it, so it is by hand
only since step 2 (`KAJO_BROKEN_LOWER_STORE=no-remember
KAJO_BROKEN_LOWER_CONFIG=backgroundCollection`, test
`aLoweredStoreWithABrokenVariantByHand`). `brokenLowerPlainStore` was not found in 100 seeds
of `relocateEveryLiveBlock` (`step0/broken-plain-store-reloc.txt`): it is a
race with the relocator by construction, and no conflict happens there at
all. What catches it is `native-cc`'s instruction check and
`theInlineStoreIsAReleaseStoreAndItsBrokenVariantIsNot`.

**The other paths of F2** (`theSlowPathsNoTestForcedAgreeUnderBothProducers`,
interpreted, C and lowered, one image each): a non-Boolean jump
(`mustBeBoolean`), a slot read past a receiver shrunk by `become:`
(`invalidSlotAccess`), a primitive that fails into its method (99), an
extended push and an extended send past literal 255 (1299), a block
activated with the wrong argument count (the fallback, then a full send to
`BlockClosure>>value`: 55). The activation's overflow and the block
activation's room check: recursion of 20 000 through a send and a block
under both producers, the stack grown (`theStackGrowsUnderBothProducersThroughSendsAndBlocks`).
A slot write past a shrunk receiver is the VM's (`exec`); its read is the
test's.

### Step 1: measured (the Mac), built nothing

Every number below is from `~/kajo-scratch/cranelift-part-3/step1/`:
`spread.txt` (seven arms, five launches each, 21:56 to 22:08),
`bounds.txt` (twelve arms, three launches each), `levers.txt` (eight
arms, three launches each), their `*-table.txt`, `instructions.txt`,
`size/sizes-1.txt`, `bounds-check.txt` (single launches while the bounds
were being shaped) and `bounds-lib.rs` (the uncommitted bounds' crate, the
switches read from `KAJO_LOWER_X`). One kernel a launch, 1 worker, the
arms' order rotated each run, every launch's run line kept; every kernel
read one checksum in every launch of every arm. System work ran beside it
on one to two cores (`*-beside-start.txt`, `*-beside-end.txt`:
`spotlightknowledged` and `mediaanalysisd`, load 3 to 8).

**1. The spread.** C against itself (the same module launched as a second
arm) 0.988 to 1.026 by the medians of five; K against itself 0.982 to
1.016. In the bounds run, `Kx` (the bounds' crate with no switch on: the
same code but for one unused shared function, so every later function
sits elsewhere) read 0.964 to 1.010 against K: the effective spread of a
median of three there is 0.036, and the choice below reads every cost
against it.

**2. Where the instructions are** (`instructions.txt`, medians of five; K
the lowering with every method, C clang `-O2` with every method):

| Kernel | K instr / C instr | K cycles / C | K ms / C | What the difference is made of (from the disassembly, `step1/dis/`) |
|---|--:|--:|--:|---|
| `arith` | 1.333 | 1.184 | 1.226 | 55 instructions an iteration against 42: each comparison followed by a conditional jump is compared twice (the lowering selects true or false, the jump compares that with both), the poll's two tests are joined by `orr` of two `cset` (12 instructions against 7), each overflow test is `adds; cset vs; tst; b.ne` against `adds; b.vc` (Cranelift's lowering of `sadd_overflow` and `brif`), a multiply by a constant is `mul; smulh` against `smulh` |
| `ivars` | 1.095 | 1.155 | 1.142 | the same, and more cycles per instruction: the frame header pointer moves between x4 and a callee-saved register around the slow paths |
| `storeheavy` | 1.426 | 1.216 | 1.215 | each store's post-store check is `cmp; cset; and; cmp; cset; orr; tst; b.ne` against `tbnz; cmp; b.ne`, its guard loads the read-only and bytes mask as a two-instruction constant |
| `floats` | 1.189 | 1.218 | 1.216 | every float operation is the VM's special send; the lowering's slow path flushes, tail-calls a shared function and continues in the cold function, clang's calls and stays |
| `st-closures` | 1.166 | 1.479 | 1.483 | `i \\ 7` is a special send with no inline path; after it the lowering continues through the cold function's jump table, every iteration |
| `walk` | 1.066 | 0.991 | 0.991 | nothing to read: K is faster than C by the cycles |

**3. Bounds** (`bounds-table.txt`, `levers-table.txt`; each against K,
the committed lowering of step 0, every method; size on the kernel image's
module, `size/sizes-1.txt`):

| Bound | What | Kernel it is for | Others | Text, every method / subset |
|---|---|---|---|---|
| `floatknown` + no fit check | the ceiling | `floats` 0.222 | 0.96 to 1.01 | - |
| `floatknown` | the float path (below) | `floats` 0.233 (437 ms; I 1868, C 1537) | 0.962 to 1.015 | +0.06 % / +0.04 % |
| the float path on every arithmetic, after the integer test fails (three shapes: `Bf`, `Bfb`, `Bfn`) | | `floats` 0.24 to 0.34 | `arith` 1.20 to 1.24, `ivars` +1.3 billion instructions | - |
| `hotexec` | a hot function after every instruction the VM runs | `st-closures` 0.980 | 0.975 to 1.015 | +4.0 % / - |
| `hotspecial` | a hot function after the five special sends with no inline path (`/`, `//`, `\\`, `at:put:`, `size`) | `st-closures` 0.739 | 0.969 to 1.032 (`arith`, its instructions equal to K's) | +3.0 % / +4.6 % |
| `cmpjump` | a comparison followed by a conditional jump compares and branches once | `arith` 0.920, `st-sends` 0.925, `st-closures` 0.919 | 0.942 to 1.032 (`closures`, 0.5 % fewer instructions) | -0.3 % / -0.7 % |
| `poll2` | the poll's two tests as two branches | `sends` 0.958 | 0.958 to 1.032 (`closures`) | -2.1 % / - |
| `jumpbool` | the non-Boolean test left out after a comparison | nothing past 0.989 | 0.97 to 1.01 | - |
| `store2` | the post-store check's two tests as two branches | `storeheavy` 0.890, `st-ivars` 0.920, `ivars` 0.929 | 0.983 to 1.035 (`closures`, 0.8 % fewer instructions) | -0.3 % / -0.4 % |
| `sendhelper` | a send is one tail call of a shared helper (subset) | text 2.31 MB against 4.63 | geomean 1.085, `fib` 1.496, `st-sends` 1.268 | - / -50.2 % |
| `sendhelper2` | the same with the probe in the helper, not a second tail call | text 2.31 MB | `fib` 1.45, `st-sends` 1.23 (single launches) | - / -50.2 % |
| `speed_and_size` | Cranelift's optimization level, alone and with the helper | | | byte for byte the `speed` module's text |

**4. `walk` on the iPhone** (`~/kajo-scratch/cranelift-part-3/device/walk-iphone.txt`,
`walk-iphone-table.txt`; 22:48 to 22:49, after the choice was committed;
the choice is the Mac's, as the rule says). One block on the iPhone 13 Pro
from the step 0 commit's tree with the device patch: I, P, C (every
method, clang) and K (the lowering with the subset), five runs, the order
rotated, every launch at "nominal", every launch bound and right.

| Arm | ms (median) | ms / I | instructions / I | cycles / I | P-core clock, GHz |
|---|--:|--:|--:|--:|---|
| I | 3642.5 | 1 | 1 | 1 | 3.12 to 3.23 |
| P | 3957.4 | 1.086 | 1.180 | 1.011 | 2.92 to 3.06 |
| C | 3668.7 | 1.007 | 1.128 | 0.961 | 2.95 to 3.04 |
| K | 4005.9 | 1.100 | 1.243 | 1.029 | 2.92 to 3.04 |

Position 4 does not hold as written. All three native arms run 18 to 24
percent more instructions at a higher IPC (2.7 to 2.9 against 2.4) and the
phone runs their P core 5 to 8 percent slower than the interpreter's (2.9
to 3.06 GHz against 3.1 to 3.2). By cycles P is 1.011 and K 1.029 of the
interpreter and C 0.961; by time the clock adds about 7 percent to each.
So the loss has one cause in both producers, but it is the core's clock
under the native code's higher IPC, not instructions stalled under a miss.
Whether that clock is a power limit or the regime the AGENTS.md lessons
describe was not established from one block.

**5. The starting positions:**

1. *An inline SmallFloat path takes `floats` under the interpreter's
   time.* Held, in one form only: `floats` 437 ms against the
   interpreter's 1868 and clang's 1537. A path on every arithmetic, tried
   after the SmallInteger test fails, cost `arith` 20 to 24 percent and
   `ivars` 1.3 billion instructions however it was shaped (merged result,
   cold block, branches instead of selects): Cranelift's register
   allocation moves the frame pointer to a callee-saved register and
   hoists the path's constants. The form that holds takes the path where
   the instruction before (by falling through, no jump into the
   operation) pushed a SmallFloat literal or was itself given the path,
   and leaves every other arithmetic's code as it was, byte for byte.
2. *`st-closures`' cost is the continuation after an instruction the VM
   runs.* Wrong as stated: a hot function after every such instruction
   moved `st-closures` by 2 percent. The cost is the continuation after a
   special send with no inline path (`\\` in the loop): a hot function
   after those five sends takes it to 0.739 for 3.0 to 4.6 percent of
   text, under the 18 percent of the unlimited form.
3. *The difference is instructions the lowering emits.* Held in part. The
   comparison tested twice, the poll's and the post-store check's joined
   conditions and the constant mask are the lowering's; the overflow test's
   four instructions and the multiply are Cranelift's code for the same
   operation and are not changed here.
4. *`walk`'s loss on the iPhone has one cause.* See item 4.
5. *A send helper and `speed_and_size` bring the module within 1.15 of
   P's text for at most 4 percent of speed.* Wrong: `speed_and_size`
   changes no byte of text, and the helper alone takes the kernel image's
   subset module to 2.31 MB (1.006 of P's 2.29 MB) for 8.5 percent of speed
   by the geometric mean and 49.6 percent on `fib`. A second form, the
   probe inside the helper, saved 3 percent of that.
6. *Cranelift cannot set an optimization level for one function.* True of
   the module's flags (one `TargetIsa`), and moot: the size level changes
   nothing. A form exists that was not tried: compile a function with a
   second `TargetIsa` and hand its bytes to `define_function_bytes`.

### The choice (written before step 2's first commit)

By the rule, each cost read against the bounds run's own control (0.036,
`Kx` above; the base against itself by medians of five read 0.026):

- **Built:** the float path (`floats` 0.233, others inside the spread,
  text +0.06 percent); the hot function after the five special sends with
  no inline path (`st-closures` 0.739, `arith` 1.032 with equal
  instructions, text +4.6 percent on the subset module); the comparison
  and its conditional jump as one branch (`arith` 0.920, `closures` 1.032
  with fewer instructions, text -0.7 percent); the post-store check as two
  branches (`storeheavy` 0.890, `closures` 1.035 with fewer instructions,
  text -0.4 percent). Each is an option of the lowering, on in its
  product configuration and in `--full`.
- **Not built:** the poll as two branches (best kernel 4.2 percent, under
  5); the non-Boolean test left out (nothing); a hot function after every
  instruction the VM runs (2 percent); the send helper in either form
  (8.5 percent by the geometric mean, 49.6 on `fib`, against 2 and 5);
  `speed_and_size` (no size). So **no size lever passes**: the lowering's
  product module stays about twice P's text, and the size clause of the
  verdict is expected to read "does not stand".
- Read against the base's own spread of five (0.026) instead, three of the
  four built changes would fail the clause "no other kernel past the
  spread" by 0.6 to 0.9 points on one kernel each, each with fewer or the
  same instructions. That reading is not the one taken; it is said here
  so that the owner can take the other.

### Step 2: the changes the rule chose

Four switches of the lowering (`lower/src/lib.rs`, flags 128 to 1024; on
the Swift side `AOTOptions.lowerFloatPath`, `lowerHotSpecial`,
`lowerFuseCompare`, `lowerSplitStoreCheck`, each `true` by default and in
`--full`), each with a `--no-` option of `kajo aot --producer cranelift`
(`AOTLowering.loweringOnlyOptions`; the C generator refuses them):

- **The float path** (`--no-float-path`). An arithmetic (`+ - * /`) or a
  comparison takes it in place of the SmallInteger path when the
  instruction it falls through from pushed a SmallFloat literal, or was
  itself given the path, and no jump enters it (`Plan.float_pc`, from the
  bytecode, so it holds however the code is entered). Each operand that is
  not the literal is tested: a SmallFloat is decoded, a SmallInteger
  converted (`Double(_:)`'s rounding), anything else goes to the special
  send's slow path, as `smallFloatArith` leaves to its caller. A division
  by zero and a result that does not fit a SmallFloat go to the slow path;
  nothing is boxed inline. Every other arithmetic's code is the plain
  lowering's, byte for byte (the reason, in step 1, position 1).
- **The hot function after a special send with no inline path**
  (`--no-hot-special`): after `/`, `//`, `\\`, `at:put:` and `size` the
  code continues in a hot function, not through the cold function's table.
- **A comparison and its conditional jump as one branch**
  (`--no-fuse-compare`): the comparison branches for the jump that follows
  it; the jump's own block stays for every other way in (the cold
  function's table, a resume after the comparison's slow path), so no
  entry of the plan changes. In the float path too.
- **The post-store check as two branches** (`--no-split-store-check`):
  the relocating bit, then the state word's comparison, each its own
  branch to the conflict's half.

`kajo aot --producer cranelift`'s line names them
(`options=--float-path_--hot-special_--fuse-compare_--split-store-check_--subset_callees`).

**Tests** (`Tests/KajoVMTests/Native/FloatPathTests.swift` and the rest):

- `theLoweringsSmallFloatPathAnswersAsTheInterpreter`, the float sweep:
  ten operations, sixteen SmallFloat literals (zeros of both signs, 1e76
  and 1e-76 at the range's edges, 1e30 so that products leave it), 52
  operands (the literals, random SmallFloats, boxed Floats of 1e300,
  1e-300, the infinities, NaN and 1e78 made right before each send,
  SmallIntegers to the extremes and past 2^53), each operation both with
  the literal known and with both operands tested: 33 000 answers
  interpreted, under the C producer and under the lowering, the same
  immediate, the same boxed bits or the same error every time
  (`step2-tests-1.txt`).
- The broken variants `brokenLowerFloatNoFit` (1e76 times the literal
  1e30 answers a SmallFloat, "sf 3887011972258665279", where the others
  box 1e106) and `brokenLowerFloatNoTag` (3 plus the literal 1.0 answers
  1.0's bits, not 4.0).
- `theHotFunctionAfterASpecialSendReloadsItsOperands`: part 2's
  `brokenLowerWrongReload` covers the new entries (`20 + (17 \\ 5)`
  answers 9, 7 + 2, where the cold function's entry would have given 14).
  No new variant was needed.
- The random programs gained a float step (its own stream, 10 percent a
  step, `KAJO_RANDOM_FLOATS`): `(v * f + g) truncated` and `v * f < g`
  with SmallFloat literals, the model the same IEEE operations; all 23
  configurations, 30 seeds each, interpreted, under the C producer and
  under the lowering: no seed failing (`step2-random-2.txt`).
- The oracle: in `native-golden` the lowering's native sends are the C
  producer's in every configuration, `lowered-plain` (the four switches
  off) included; at 8 workers the lowered checksums and send counts are
  the interpreter's.
- Each switch off and on: the configuration `lowered-plain` of
  `scripts/native-check.sh` in all three native gates (`step2-native-*.txt`:
  golden, kernel-test 271 and 332 under all five configurations, cc).

### Step 3: the lowering's product configuration

`kajo aot --producer cranelift` with no option is the subset rule
(`--subset callees`, the C product's) with the four switches on; `--full`
is every method with the four switches on. No size lever is in either: the
rule chose none (step 1). The product module's text, printed by
`native-cc` (`step2-native-cc.txt`):

| Configuration | Kernel image, text bytes | Sample app's release image |
|---|--:|--:|
| P (the C product) | 2 291 296 | 2 292 348 |
| C (`--full`, clang) | 13 907 500 | 13 932 224 |
| K product (`--producer cranelift`) | 4 780 880 (2.087 of P) | 4 781 124 (2.086) |
| K `--full` | 12 072 108 | 12 098 116 |
| K `--full`, the four switches off | 11 795 116 | 11 820 892 |

Also built in step 2: `scripts/lower-build.sh` makes the directory its log
goes to (a fresh checkout has no `.build`; found building the device
tree).

### The Mac bar (c49a765, the product configuration)

`~/kajo-scratch/cranelift-part-3/bar/mac-bar.txt` and `mac-bar-table.txt`:
six arms (I, P, P again, C, K product `Kp`, K `--full` `Kf`), five
launches each, the order rotated, 23:09 to 23:17, every kernel one
checksum in every launch. P against itself: 0.987 to 1.023, so s = 0.020.

| Kernel | I ms | P ms | C ms | Kp ms | Kf ms | Kp / P | Kf / C | Kp / I |
|---|--:|--:|--:|--:|--:|--:|--:|--:|
| `arith` | 1828.7 | 192.4 | 189.1 | 219.4 | 216.6 | 1.140 | 1.145 | 0.120 |
| `fib` | 1394.1 | 479.7 | 403.5 | 413.3 | 413.1 | 0.862 | 1.024 | 0.296 |
| `sends` | 1688.5 | 960.8 | 899.6 | 945.2 | 942.3 | 0.984 | 1.047 | 0.560 |
| `alloc` | 2895.4 | 2171.1 | 2117.5 | 2150.5 | 2147.5 | 0.991 | 1.014 | 0.743 |
| `ivars` | 1812.6 | 413.5 | 414.2 | 440.3 | 445.3 | 1.065 | 1.075 | 0.243 |
| `walk` | 3590.7 | 3395.2 | 3313.6 | 3381.5 | 3297.9 | 0.996 | 0.995 | 0.942 |
| `storeheavy` | 2106.1 | 594.7 | 592.0 | 626.3 | 638.6 | 1.053 | 1.079 | 0.297 |
| `closures` | 3144.1 | 1655.8 | 1502.0 | 1655.8 | 1649.1 | 1.000 | 1.098 | 0.527 |
| `floats` | 1853.4 | 1537.1 | 1551.5 | 432.2 | 443.5 | 0.281 | 0.286 | 0.233 |
| `st-sends` | 1410.8 | 303.0 | 296.3 | 297.6 | 298.0 | 0.982 | 1.006 | 0.211 |
| `st-ivars` | 1816.4 | 409.3 | 407.7 | 442.9 | 438.8 | 1.082 | 1.076 | 0.244 |
| `st-closures` | 3202.2 | 1291.6 | 1283.7 | 1398.2 | 1400.3 | 1.083 | 1.091 | 0.437 |
| geometric mean | | | | | | **0.915** | **0.949** | |

Against the bar: `floats` 0.233 of the interpreter (bar: not slower than
it by more than s); `st-closures` 1.083 of P and 1.091 of C (bar: at most
1.32); the geometric mean 0.915 of P and 0.949 of C (bar: at most 1.15);
the kernels at or under 1.05 in part 2 (step 1's K over C: `fib` 1.023,
`alloc` 1.004, `walk` 0.991) read 1.024, 1.014 and 0.995 (bar: at most
1.07). Every item is met. Golden at 8 workers: right under every
configuration (`step2-native-golden.txt`).

The default producer: `kajo aot` without `--producer` writes, from the
kernel image (product and `--full`) and from the `floats` kernel, the same
files byte for byte as the starting commit's `kajo`
(`~/kajo-scratch/cranelift-part-3/startbuild/c-identical.txt`).

### Step 4: the devices, and the verdict

**The verdict reads "does not stand" on both devices** for the pair that
ships (K product over P), both times on one kernel, `walk`, slower than
the interpreter by more than s; the size clause reads "does not stand" too
(2.09 of P's text). The full pair stands on the iPad and does not stand on
the iPhone, again on `walk` alone. Nothing was added after the rows were
read.

Rows: `~/kajo-scratch/cranelift-part-3/device/rows-iphone.txt` (23:26 to
23:34) and `rows-ipad.txt` (23:34 to 23:45), tables `verdict-iphone.txt`
and `verdict-ipad.txt` (`table-p3.py`), `walk-final-*.txt` (every `walk`
launch with its clock and counters). One bundle per device from c49a765's
tree with the device patch (`device/apply.py`, never committed): I, P, C
`--full`, K product (`native=cranelift`), K `--full` (`craneliftfull`), P
again; twelve kernels, one a launch, 1 worker, three runs with the order
rotated. Every launch gave a row; every K and Kf launch bound and answered
the interpreter's checksum and sends.

| Clause | iPhone 13 Pro | iPad Pro |
|---|---|---|
| 1. Correct | holds | holds |
| 2. Speed, the pair that ships (K over P) | geomean 0.887, none above 1.325; `walk` 1.078 of I (s 0.025): **does not stand** | geomean 0.901, none above 1.32; `walk` 1.077 of I (s 0.020): **does not stand** |
| 2. Speed, the full pair (Kf over C) | geomean 0.919; `walk` 1.051 of I: **does not stand** | geomean 0.904, `walk` 0.899 of I: **stands** |
| 3. Thermal | every arm alike: 9 nominal, 8 fair, 19 serious launches of 36 (the block started nominal, the phone ran hot from the fourth kernel of the first run on) | every launch nominal |
| 5. Size | 2.087 of P's text (kernel image), 2.086 (the Sample's): **does not stand** | the same module |

What `walk` shows, per launch (`walk-final-*.txt`):

- **iPhone.** K's three launches take 11.54 to 11.64 billion cycles,
  P's 11.58 to 11.74 and the interpreter's 11.28 to 11.37: K is P's
  (0.992 by the medians) and 2 to 3 percent more cycles than the
  interpreter; the native arms run their P core at 2.78 to 2.94 GHz, the
  interpreter at 2.95 to 3.03. What ships today fails the same clause by
  the same margin (P over I 1.087). That is step 1's item 4 again: the
  core's clock under the native code's higher IPC, in both producers.
- **iPad.** The clock is 2.49 GHz in every launch. K's first launch took
  12.53 billion cycles (5044 ms, 0.933 of the interpreter's median), its
  second and third 14.51 and 14.48 billion at the same instruction count
  (5835 and 5823 ms); C's first launch shows the same second mode (14.13
  billion against 12.20, 5680 against 4904 ms). A launch of `walk` on the
  iPad lands in one of two modes 16 percent apart at equal instructions,
  for either producer; the median of three put K in the slow one. Part
  1's iPad block saw the same kernel move 0.99 to 1.15 in one arm.

Every other kernel: K product within 0.87 to 1.17 of P on the iPhone
(`arith` 1.172, `storeheavy` 1.077) and 0.87 to 1.12 on the iPad
(`storeheavy` 1.118, `arith` 1.079); `floats` 0.219 and 0.266 of P (0.190
and 0.250 of the interpreter); `st:closures` 1.060 and 1.035 of P (part
1: 1.34 of clang on the iPhone).

### Deviations from the brief, each reversible

1. **The float path is not on every arithmetic.** It is taken only where
   the instruction before is a SmallFloat literal or another float-path
   operation; elsewhere a float operation is still the VM's special send.
   The brief's form (after the SmallInteger test fails) cost `arith` 20 to
   24 percent through Cranelift's register allocation, which the rule
   forbids. A float loop over temps alone (`x * y` with neither a literal)
   gains nothing.
2. **The rule's cost clause was read against the bounds run's own control
   (`Kx`, 0.036), not the base's spread of five (0.026).** Read the other
   way, the hot function after a special send (`arith` 1.032), the fused
   comparison (`closures` 1.032) and the split post-store check
   (`closures` 1.035) each fail by under a point on one kernel, with equal
   or fewer instructions there. Said in the choice before step 2.
3. **Step 1's item 4 (`walk` on the iPhone) was measured after the choice
   was committed.** The rule makes the choice the Mac's; the block decided
   nothing.
4. **The remember variant is by hand**, not in the suite: it traps (a
   freed young object under its holder) as often as it fails the young
   verifier, and a trap ends the test process.
5. **`native-cc` makes the Sample's image with `kajo new` in its temporary
   directory** against a stand-in checkout (this tree's kernel, the
   release `kajo`), so the gate prints the Sample's text without a
   prebuilt checkout.
6. **The device rows' C arm is `--full` only**, as the brief listed (I, P,
   C `--full`, K product, K `--full`, P again); the full pair's s is read
   from P against itself, there being no C against itself in the bundle.

### Not done, not verified

- **The verdict is not "stands"**: `walk` on both devices (and on the
  iPhone for the full pair too), and the size clause. Nothing was added to
  change it.
- No size lever: the product module is 2.09 times P's text.
- The post-store check's conflict half is still reached by no test (0 in
  every configuration and kernel); forcing it needs a test switch in the
  relocator.
- The plain-store variant is caught by `native-cc` and a test of the
  object's words, not by any run.
- The iPad's two `walk` modes are a reading of six launches, not a rate.
- The iPhone block ran at "serious" for 19 of its 36 launches an arm,
  every arm alike.
- One loaded sanitizer run of the new suites failed `exhaustedReserve`'s
  "taken > 0" in the interpreted random programs (1 of 3 runs on the head;
  the same configuration alone passed 3 of 3 with and 3 of 3 without the
  new steps, `tsan12/`); cause not established; the starting commit was
  not counted.
- x86-64, Linux targets of the float path: not measured (the Linux gate
  runs the lowering's tests there).

### Found, and not this part's

- On the iPhone the native code's higher IPC runs the P core 5 to 8
  percent slower than the interpreter's (`walk`, both producers, both
  blocks). The clause "K slower than I" can fail for a reason no producer
  can change; what ships today fails it the same way.
- On the iPad a launch of `walk` lands in one of two modes 16 percent
  apart at equal instructions, for either producer.
- `scripts/lower-build.sh` failed on a fresh checkout (no `.build` for its
  log); fixed in step 2.
- The Linux gate's plain VM piece took 1424 s (452 before) and the loaded
  one 590 s (493): the random programs' new steps make new programs, so
  the native test cache (`.build/native-test-cache`) held none of their
  modules in the first piece. The plain piece's line read
  `findings_skipped=1` where the loaded one read 2; its log does not name
  `MainThreadTests.aTurnOverrunsItsBudgetByAtMostAFifthOfAMillisecond` at
  all. Not looked into further.

### The tier (5a4749b; the code is c49a765's, the later commits doc only)

`just check` chose the core tier from 13 files and ran its 21 gates in
10 688 s: `failed=0`, every gate `rc=0` and `leftover=0`
(`~/kajo-scratch/cranelift-part-3/check/gates.log`; swift.org 6.4.2 first
on PATH, `check/env.txt`). Against the last tier
(`~/kajo-scratch/cranelift-release/check/gates.log`, 072d016, 8939 s):

| Gate | Before, s | Now, s | Note |
|---|--:|--:|---|
| `swift-test-load` | 509 | 877 | the random shard 468 to 832 s: the store and float steps, and new programs' native modules compiled cold |
| `tsan-load` | 2810 | 2784 | 0 sanitizer reports in the five shards |
| `arc-check` | 7 | 62 | 162 of 162 names (its build was cold this time) |
| `native-golden` | 284 | 342 | a fifth configuration (`lowered-plain`) |
| `native-kernel-test` | 156 | 188 | the same |
| `native-cc` | 57 | 132 | the same, the Sample's image and each configuration's text |
| `linux` | 1086 | 2217 | the VM pieces 452 and 493 to 1424 and 590 s (above) |
| `seeded` | 200 | 218 | |
| `test-release` | 173 | 192 | `verify=all` |
| `fuzz` | 625 | 672 | "libFuzzer build: ok" four times; 3.16, 0.76, 1.81 and 2.08 million runs |
| `ab` against 0237640 | 334 | 335 | 1 worker 0.993 to 1.015 (instructions 1.000); 8 workers 0.942 to 1.073 (`st-ivars` 1.073, instructions 1.001), inside what decisions 66 and 72 read there |
| `matrix-mac`, `matrix-iphone` | 863, 936 | 867, 930 | 159 rows each, no launch failed, no checksum wrong, 0 fallbacks |

The rest at their earlier times. The margins table: no row THIN or PAST.
The new tests cost about 6 minutes of `swift-test-load` and 19 of the
Linux gate in this run.

### Open questions

1. **The verdict's `walk` clause.** The lowering's product module matches
   P on `walk` on the iPhone (0.992) and both are slower than the
   interpreter by the core's clock, not by cycles; on the iPad the clause
   fails on one launch mode that C shows too. Does the clause stay as
   written (the brief's open question 2), or is `walk` read by cycles, or
   by the fastest launch? Recommended: read it by cycles beside time on
   both devices, and rerun the iPad's `walk` with more launches before
   anything leans on it; the clause's threshold unchanged.
2. **The size clause.** No lever passed the rule; the product module is
   2.09 times P's text. Recommended: a part of its own for size (the send
   helper costs 8.5 percent by the geometric mean and 49.6 on `fib`; the
   next forms to bound are a helper for the slow half of a send only, and
   cold functions compiled with a second `TargetIsa`), before part 5.
3. **The cost clause's spread.** The choice read costs against the bounds
   run's control (0.036). Read against the base's spread of five (0.026),
   the fused comparison, the split post-store check and the hot function
   after a special send would not have been built. Recommended: keep them
   (fewer or equal instructions where the cost showed), and write the
   control arm into the next rule.
4. **The float path's reach.** It is taken next to a SmallFloat literal or
   another float-path operation only. Recommended: leave it so until a
   program with floats in temps is measured; the general form cost
   `arith` 20 percent.
