# The hot JIT's set-up, and the developer UI's default again

Brief, 2026-12-12, by the main session while the owner was away, from a
reader's facts (`~/kajo-scratch/jit-setup/facts.md`, 141 facts read at
508a778; each has a file and a line). It follows part A of the Mac apps
under the hot JIT (decision 108): the Kajo app carries the compiler and
compiles when `jit=hot` is given, and by a rule written first it does not
do so by default. The owner's decision stands ("they should", 2026-12-11).
This module removes what the rule found, measures again with a better
instrument, and turns the default on if the rule then reads yes.

Built and then measured (the owner's direction, decision 100). What
stays: tests before the code, each failing on the start or with a broken
variant; the gates; `interpret` in the disassembly; a rule written before
numbers wherever a rule decides something.

## Where things stand (from the facts)

- A `jit=hot` launch reads the image file twice and loads it into an
  object memory twice, each load verifying every method; then every
  method is passed over twice more (facts 78, 30, 56). From
  `engine-chosen` to `runtime-made` the kept launches read 59 ms
  interpreted and 188 ms under the JIT (fact 82). No kept launch has the
  split steps `engine-image-read` and `engine-set-up` (fact 83).
- Under `hot` and `all` the second load gives the set-up three values
  and nothing else: the raw oops of nil, true and false, which unit 0's
  shared functions and descriptor hold (facts 24, 25, 35, 36). Every
  method's facts are computed and not used; only `product` reads them
  (fact 24). The VM's own image has the three, and the compile thread
  already reads them from it for each batch (fact 61).
- The same holds for the command-line `kajo`: `kajo test`, `kajo run`
  and a serving `kajo` read the file once and load it twice (facts 45 to
  47). A kept measurement puts the load and the facts at 71 to 92 ms
  (fact 49).
- The VM takes its JIT when it is made: the bind in `VM.init` with unit
  0 there, the workers' fields written before any worker runs, the
  compile thread started in `VM.start` (facts 52 to 58, 63). Under `hot`
  the thread then waits untimed for a first request (fact 60). Nothing
  in this brief asks a running VM to be given a JIT.
- The hosts load the image themselves before they make the VM
  (`ShellVM.init`, `Headless.run`, `Headless.test`; facts 45 to 47, 77).
  So the three oops exist in the host's own load, before the bind.
- What must stay true (fact 141 and the tests of section E): the
  engine's word is known when `ShellRuntime.init` returns and before a
  serving `kajo`'s address line; a default that cannot be set up falls
  back with one line and never stops; an explicit `--jit` that cannot be
  set up stops `kajo` before it serves.
- The devsession window starts after the set-up (fact 89), so the set-up
  touches only the first-frame clause.
- Typing beside the storm, which failed its clause, reads a constant of
  the launch: in 11 of 12 launches the p99 is within 0.4 ms of the p50,
  and the p50s span 1.3 to 7.1 ms in both arms, all under one frame; the
  typing timer's 50 ms is exactly six frames at 120 Hz (facts 110, 111;
  that this is the phase between the timer and the display is a reading,
  not shown). `colour_p50_ms`, which the rule did not read, differs idle
  (0.6 to 0.7 ms against 2.0 to 2.6) and not beside the storm (facts
  112, 113).
- The scripted session's extra misses under the JIT, idle, sit in three
  named steps (`error.debugger` 3.5 against 6.5 frames, `select.10` 1.5
  against 3.0, `drop.stop` 5.5 against 7.0; fact 116). A devsession row
  carries no stops by kind, no cache flushes, no declined entries and
  nothing per worker (fact 109).
- Both gates' `mode=dev jit=hot quit=1` line reads `jit_lowered=0`
  (fact 124): they ask for the engine's word and not for a method
  compiled.

## Step 0: two small things first

a. **A gate that asks for code.** The Mac shell's tests mode under
   `jit=hot` shows methods compiled and entered (271 of 271 with 507
   lowered in the main session's launch) and no gate runs it. Put that
   launch where `mac-shell-tests` and `apps` make their `mode=dev`
   launch, or beside it, by a rule written first on its time (the gate's
   time before and after; more than a quarter more is a reason to put it
   in one of the two only). It fails unless the line says
   `engine=jit-hot`, `failed=0` and `jit_lowered` and `jit_entered`
   above 0. Its failing run is `KAJO_COMPILE_REFUSE=1`.
b. **The stale launch trace.** Launch the built shell once with
   `kajo-launch-report jit=hot` and once with `jit=off` and keep the
   lines: this is the split nobody has (`engine-image-read`,
   `engine-set-up`), and it is the "before" of step 1.

## Step 1: no second read and no second load

The set-up is made in two halves.

- **Before the host loads its image:** everything that needs no image.
  The mode, the settings, the release-image test on the bytes, the
  lowering and its memory front found and their interface compared, the
  region's record. Each of today's refusals at these points stays as it
  is, word for word (the tests of section E).
- **After the host's own load and before the VM is made:** unit 0, from
  the loaded image's nil, true and false; and for `product` the
  methods' facts and the chosen subset from that same image. The host's
  load is the only load. `AppEngine.prepare` no longer reads the image
  file for `hot` and `all` (and for `product` reads nothing either, if
  the host's load can serve it).

How the second half reaches the host's load is the agent's to design.
The facts suggest a value in `Headless.Options` that the three hosts
call after their load (a provider of unit 0 and of the JIT's
configuration), so that no file under the core directories has to
change beyond `Sources/KajoAOT/Jit.swift`; say what was chosen and why.
Constraints:

- A refusal in the second half (the region refused or full, the
  lowering failing on unit 0) happens after the load. For a default it
  is still a fallback with its line and the VM runs interpreted, with
  the engine's word `interpreter` and the fallback's word on the lines.
  For an explicit `--jit` of `kajo` it still stops before the address
  line with the same exit status.
- The engine's word is known where it is known today (fact 141).
- `kajo aot` and `--compile` are not changed. `--jit` beside a module
  file given with `--native` keeps working (unit 0 is then the file).
- Nothing is read from the image on another thread, and nothing after
  a worker runs: the second half runs where the bind's contract holds.
- The bind's own walk of every method under `hot` (fact 56) fills two
  report counts. Leave it unless the trace of step 0b says it is worth
  a core change; if it is skipped, the report says so in a word and the
  disassembly diff names the functions that differ.

Tests first, each failing on the start: a counter of image loads (or a
seam that counts `Image.load` and `nativeMethodInfos` calls) reads one
load and no facts for a `hot` set-up of a `ShellRuntime`, of
`Headless.test` and of a `DevTarget`, and one load with the facts taken
once for `product`; every refusal of `ShellEngineTests`,
`TestEngineTests`, `ServeDefaultTests` and `ServeEngineTests` still
reads as before; a refusal in the second half for a default (the seam
`KAJO_COMPILE_REFUSE=1`, `KAJO_JIT_DEFAULT_SEAM=full`) falls back, and
for an explicit `--jit` stops `kajo` before its address line. The broken
variant: the second half skipped (no unit 0), which the bind must refuse
with its line and not trap.

Measured after: the launch trace of step 0b again; `kajo test` on the
kernel with no engine named, wall clock and CPU, ten launches an arm
interleaved with the start's binary.

## Step 2: the instruments

a. **Typing.** Show or refute that a launch's typing latency is a phase.
   Under an addendum to step 2's rule of part A, written before the
   first row: the interpreted arm against itself over twenty launches
   beside the storm (p50 and p99 of each launch printed); then the same
   with a typing interval that is no multiple of a frame (a launch
   argument; the default stays). If the p50s stop spreading with the new
   interval, the rule's typing rows use it from here on, and the
   addendum says so before the arms are run. If they do not, say what
   the spread follows.
b. **What a session row cannot say.** Add to the devsession line what
   tells a stop from a flush from a compile during the session: stops by
   kind with their longest, the main worker's cache flushes after a
   publication, entries declined, the compile thread's CPU inside the
   window, and each named step's own longest turn. Nothing of this is on
   a hot path: read the counters that exist at the window's ends.
c. **The three steps.** With those fields, six launches an arm idle:
   say for `error.debugger`, `select.10` and `drop.stop` what the main
   thread did in the frames it missed under the JIT and not interpreted.
   A cause that is one of the JIT's rules (a flush, an entry that leaves
   at once, the compile thread taking a core the main thread needs) is
   named with its counter. Fixing it is in this module only if it is
   small and outside the core; otherwise it is said, with what it would
   take.

## Step 3: the rule again

Part A's rule (`~/kajo-scratch/mac-apps-jit/rule/step2-rule.txt`) is
run again as it is written, with only the addendum of step 2a. Copy it
with its time into this module's scratch directory before any row. The
same rows, the same arms, interleaved, the first launch of a block a
warm-up. Print each arm's own range beside the control's spread.

- If every clause holds: `DevMode.hotByDefault` becomes true, the two
  gates' launch names no `jit=` and must still say `jit-hot`, the
  comments and the docs that state the default are changed in the same
  commit (the facts' section D lists them), and the hand-back says so
  first.
- If a clause reads no: the default stays, and the hand-back says which
  clause, by how much, and against which range.

## The gates

Core tier (`Sources/KajoAOT/` is a core directory). The by-hand list on
the final code commit: `mac-shell-tests`, the disassembly diff with
`interpret` named, the round trip on the Mac, the scenario matrix under
`jit=hot` beside the interpreted one if the default changed. A gate
script that changes owes `check-tier-test`.

## The bar

- One load of the image in every host under every `--jit` mode, shown
  by a test.
- The first frame under `jit=hot` within 20 ms of `jit=off`, or the
  trace says where the rest is.
- No refusal's word, line or exit status changed, or each change is
  listed.
- `interpret` identical instruction for instruction; no A/B row costs
  beyond the start's own spread, the loop's place printed on both sides.
- The rule's verdict from raw launches, each printed.

## Not in this module

A running VM given a JIT; a generated app's Debug build (part B); a
device; the Developer ID signature; inlining.

## Choices this brief builds as recommended

The owner may reverse each.

1. The set-up is made cheap and stays before the first frame; it is not
   moved after it (moving it needs a running VM to take a JIT, a core
   change of many sites, fact 63).
2. The rule of part A decides the default again, unchanged but for the
   typing instrument if step 2a shows a phase.
3. If the rule reads yes the default turns on in this module without
   asking again ("they should").

## As built

Built by a build agent from b1a89b0, 2026-12-12. Work files under
`~/kajo-scratch/jit-setup/`. The final code commit is 3b6de6d (2026-12-12 17:30:08 +0200); the
commits after it change this doc only.

### What is not met, said first

- **The default is still the interpreter.** Part A's rule, run again as
  written with step 2a's typing interval, read no on four clauses of nine
  (step 3 above): the scripted session idle and beside the storm by 0.5
  frames each, typing idle by 12.5 frames (every JIT launch missed 66 to 73
  frames against 50 to 65, the main thread 2 percent busy in both), and
  the Kajo app's first frame by 6.5 ms over the bound (+26.5 against +20;
  five of its ten JIT launches started late before any engine code ran).
  `DevMode.hotByDefault` stays false and the gates keep naming `jit=hot`.
- **What the main thread did in the frames typing idle misses under the
  JIT is not shown**: not a turn (2 percent busy), not a stop (one host
  stop in each arm), not typing latency (the same). The compile thread used
  0.85 s of CPU in 11.5 s and the main worker flushed 49 to 63 times. A
  per-reason count of the main worker's declined entries, and the frame
  gaps' times beside the compile thread's batches, are what would say more.
- **Step 2c named no cause**: in its six launches an arm the JIT's arm did
  not miss more than the interpreted one (42 against 44), and the three
  steps differ inside each arm's spread.
- **The core tier read `failed=1`** (`~/kajo-scratch/jit-setup/check/gates.log`,
  3b6de6d, 10 764 s): `tsan-load`, one VM test this module's diff does not
  reach (`GenerationalTests.sharedYoungObjectsAreClaimedOnceByParallelScavengers(.offload)`,
  its wait of 600 s ran out with seven Processes live; PAST in the margins
  table). Counted under a rule written first; see "The tier".
- **Refusals changed**: an image that does not load is no longer the
  set-up's refusal `image`; the host's own load error says it, with
  another exit status for `kajo test --jit hot` (2, was 1), and a default
  `kajo test` of such an image says `engine=jit-hot` on a summary of a run
  that loaded nothing. Listed in step 1's table.

### Step 0

**0a. A gate that asks for code.** The rule was written first
(`rule/step0a-rule.txt`, 16:19:24): a gate gets the Mac shell's `mode=tests
jit=hot` launch when its command line with the launch takes no more than
1.25 times its time without. Read (`step0/0a/time.txt`): `mac-shell-tests`
47 s without and 56 s with (the launch 14 s), 1.19; `apps` 157 s without
and 156 s with (the launch 15 s), 0.99. Both pass, so both gates have it.
The check (`gl_check_hottests` in `scripts/gates-lib.sh`, called by
`gl_check_mactests` and by `scripts/apps-check.sh`) fails unless the
`mode=tests` line under the JIT says `engine=jit-hot` with no `fallback=`,
`failed=0`, `errored=0`, `vm_error=0`, a total above 0, and `jit_lowered`
and `jit_entered` above 0. `gl_check_mactests` now reads the interpreted
tests line as the last `mode=tests` line that is not a JIT's. The start's
launch read `total=271 failed=0 ... engine=jit-hot jit_lowered=511
jit_entered=4464203` (`step0/0a/with.txt`).

**0b. The launch trace before** (the start's Release shell,
`step0/0b/trace-start.txt`, `mode=dev kajo-launch-report quit-after-ms=3000`,
off and hot alternating; the first launch was cold, 466 ms to `main`):

```
jit=hot: engine-chosen 196.4, engine-image-read 198.5, engine-set-up 312.1, runtime-made 372.2, first frame 502.2
jit=hot: engine-chosen 192.6, engine-image-read 194.9, engine-set-up 314.8, runtime-made 379.2, first frame 503.3
jit=off: engine-chosen 183.5, runtime-made 239.1, first frame 341.0
```

So on the start the set-up's own part (`engine-image-read` to
`engine-set-up`: its second load, every method's facts, unit 0) was 114 and
120 ms, the read of the file 2 ms, and the `ShellVM` with its own load 60
and 64 ms after it; `engine-chosen` to `runtime-made` 176 and 187 ms against
56 interpreted.

### Step 1: the image is loaded once (bbb94cb)

**The seam.** The set-up is made in two halves; no file under a core
directory changed but `Sources/KajoAOT/Jit.swift`.

- `JitSetups.make` (`Sources/KajoAOT/Jit.swift`) is the first half: the
  mode, the release flag from the bytes it is given (an app hands it the
  file's first 64 bytes, `kajo` the bytes it read), the settings, the
  region's record, the memory front's symbols and its interface. Each of
  these refusals is where it was, word for word. It answers a `JitSetup`
  (now a class) whose `apply(to:)` puts the second half into the options:
  `Headless.Options.jitAfterLoad`, a `NativeAfterLoad`
  (`Sources/KajoVM/Headless.swift`).
- The second half (`JitSetup.secondHalf`): for `product` the methods'
  facts and the chosen subset, then unit 0 from the loaded image's nil,
  true and false (unless a module file is unit 0), then the compile
  thread's configuration. A refusal there (the region refused or full, the
  lowering failing on unit 0, the seams `full` and `KAJO_JIT_UNIT0_FAIL`)
  leaves the options interpreted, is kept (`JitSetup.refusal`) and is told
  on the host's thread before the VM is made (`JitSetup.onRefusal`).
- Who runs it: `Headless.afterLoad(image, &options, &vc)`, called by the
  three hosts right after their own load and before `VM(image:config:)`:
  `ShellVM.init(image:)` (after its entry-point check;
  `Sources/KajoVM/Shell/Shell.swift`), `Headless.run` (both forms, through
  the private `run(image, vc, options)`) and `Headless.test`. It runs the
  second half and, when that gave the options a JIT, takes the VM's
  configuration again from them (`vc.nativeTier`, the one reference the
  native tier's settings sit behind; no settings struct grew). On the
  host's thread, before any worker runs: the bind's contract holds.
- The engine's word (`Options.engine`): `jit-<mode>` while a second half
  is pending or was had, the interpreter's (or `module`, `compiled`) once
  it refused. So `ShellRuntime.init` and `DevTarget.init`, which set
  `ShellVM.engine` after their `ShellVM` is made, say it as before, and a
  serving `kajo` prints it before its address line.
- The apps: `AppEngine.prepare` reads the image file's header only and
  calls the compiler (`KajoAppJit.compiler`); `AppJitSetup` gains
  `refusal`; `ShellRuntime.init` reads it after the `ShellVM` is made
  (`AppEngine.secondHalf`), so a second-half refusal is a fallback with the
  same word and the same line as a first-half one. The launch trace adds
  `engine-image-loaded` and `engine-unit0 made|refused` around the second
  half. Golden takes the same path (`goldenSecondHalf`).
- `kajo`: `jitBeforeStart` sets `onRefusal`: a default tells
  `jitByDefault`'s line and word (`JitDefault` is a class now, read after
  the host made its VM); an explicit `--jit` prints its line and runs
  interpreted when the refusal goes on, else stops with its exit status
  (`fail`) on the host's thread, before any test runs or anything serves.
  `kajo test` builds its `engine=` text after the run. `kajo aot` and
  `--compile` are unchanged.
- The bind's own walk of every method under `hot` (fact 56) was left: the
  trace below puts unit 0 and the VM's making together at 9 to 11 ms.

**Tests.** `ImageLoadTally` (`Sources/KajoVM/Headless.swift`) counts the
image loads and the walks of every method's facts made on the thread a
test counts on (`ImageLoadTally.counting`), each host's load and the
set-up's own. `Tests/KajoCompilerTests/JitSetupTests.swift`: a `ShellRuntime`
under `hot` and `all`, one under `product`, `Headless.test` and a
`DevTarget`, each set up as its host does. On b1a89b0 with the tally and
the seam alone (`step1/seam-alone.diff`, run in `step1/seam-run.txt`)
every one read `loads=2 facts=1`; on bbb94cb `loads=1 facts=0`, and
`loads=1 facts=1` for `product` (`step1/head-run-1.txt`). Refusals in the
second half: `ShellEngineTests` gains the default's `lowering` case and
an explicit `jit=hot` whose first unit fails (`refused`, `lowering`), each
interpreted with its line; `TestEngineTests` an explicit `--jit hot` whose
region is refused (its line, then interpreted, exit 0), one whose first
unit fails (exit 1, its line, no test ran) and the default's `lowering`
fallback; `ServeJitTests` an explicit `--jit hot` whose first unit fails
(exit 1, no engine line, no address line) and one whose region is refused
(its line, `kajo: engine=interpreter`, serves); `ServeDefaultTests` the
`lowering` fallback. These pass on the start with the seam alone too
(they say the behaviour stayed). 41 tests in 7 suites passed on bbb94cb.

The broken variant (`KAJO_JIT_BROKEN=nosecondhalf`, read by `make`): the
options get the compile thread with no second half and no unit 0. The
VM's configuration refuses it with its line and nothing traps:
`kajo test: --jit: needs its trampoline unit, and binds no module late`,
exit 2 (`TestEngineTests.theBrokenVariantWithNoSecondHalfIsRefusedWithItsLine`;
on the start, which has no such switch, it ran and exited 0).

**Refusals, before and after, for every caller.** `scripts/refusals.sh`
(scratch) ran 28 cases through the start's release `kajo` and through
bbb94cb's (`step1/refusals-start.txt`, `refusals-head.txt`; `kajo test`
default and explicit, `kajo run`, a serving `kajo`). Every case reads the
same (word, line, exit status) but these:

| case | start | after |
|---|---|---|
| `kajo test` default, an image that does not load | the line "the default engine is the hot JIT, and the image cannot be read for compiling (load error: ...)", `engine=interpreter fallback=image`, then the load error, exit 2 | no fallback line; `engine=jit-hot` on the summary (the second half never ran), then the same load error, exit 2 |
| `kajo test --jit hot`, an image that does not load | `kajo: --jit: load error: ...`, exit 1 | `kajo test: load error: ...`, exit 2 |
| `kajo run x --jit hot`, a file that does not load | `kajo: --jit: load error: ...`, exit 1 | `kajo: load error: ...`, exit 1 |
| a serving `kajo`, a file that is not an image | `--protocol serves an image`, exit 2, before any set-up | the same |
| any caller with `KAJO_JIT_UNIT0_FAIL=1` | the start has no such seam | the cause `lowering` in the second half: a default falls back with it, an explicit `--jit` stops with exit 1 |

So the refusal `image` is gone from `JitSetups.make` (the host's own load
says why an image does not load); and the order changed where two causes
meet: an image that does not load beside another refusal of the first half
(no lowering, a bad setting) now reads the other one first. An app keeps
`image` for a file it cannot open (`AppEngine.prepare` opens it to read
the header). No test fixed either order (fact 141).

**The trace after** (`step1/trace-head.txt`, bbb94cb's Release shell, three
launches an arm alternating after a warm-up, thermal state 1):

```
jit=hot: engine-chosen 183.3, engine-image-read 183.4, engine-set-up 183.7, engine-image-loaded 242.6, engine-unit0 245.8 made, runtime-made 254.2, first frame 387.2
jit=hot: engine-chosen 195.3, engine-image-read 195.4, engine-set-up 195.6, engine-image-loaded 252.5, engine-unit0 254.1 made, runtime-made 262.2, first frame 355.2
jit=hot: engine-chosen 183.8, engine-image-read 183.9, engine-set-up 184.1, engine-image-loaded 240.7, engine-unit0 242.3 made, runtime-made 250.4, first frame 379.6
jit=off: engine-chosen 196.4/201.7/181.2, runtime-made 253.6/260.7/240.5, first frame 373.2/397.4/377.1
```

`engine-chosen` to `runtime-made`: 71, 67 and 67 ms under the JIT against
57, 59 and 59 interpreted (176 and 187 on the start). The first half takes
0.3 ms, the host's load 57 to 59 ms (as interpreted), unit 0 1.6 to 3.2 ms,
the VM with the bind 8 ms.

**`kajo test` on the kernel, no engine named** (`step1/kajo-test-ab.txt`;
the kernel image as a file, the start's release `kajo` against bbb94cb's,
ten launches an arm interleaved after a warm-up, both with the checkout's
lowering named): wall clock median 10.20 s (10.17 to 10.23) against 10.14
(10.06 to 10.19); CPU median 5.125 s against 5.055. Every launch
`engine=jit-hot`.

### Step 2: the instruments (0226a6d)

**2a. Typing is a phase.** The addendum was written first
(`rule/step2a-addendum.txt`, 16:44:08; its first row 16:47:58). Arm A is
the default interval (50 ms, six frames at 120 Hz), arm B the new launch
argument `typing-interval-us=51300` (6.156 frames), each 20 launches of
`mode=devsession typing=200 classes=2000 load=storm jit=off`, alternating,
a warm-up first (`step2/run1/T-storm-2a.txt`, read by
`scripts/read-2a.py` into `step2/run1/read.txt`, every launch printed).

| arm | p50 per launch (ms) | p50 span | launches with p99 - p50 <= 1 ms | median p50 | median p99 |
|---|---|---|---|---|---|
| A, 50 ms | 1.18 to 8.26 | 7.08 | 18 of 20 | 3.84 | 4.30 |
| B, 51.3 ms | 4.36 to 4.53 | 0.17 | 0 of 20 (p99 - p50 3.9 to 4.1, one launch 84.3) | 4.45 | 8.46 |

Clause P holds on both counts: with a timer of exactly six frames each
launch's keys all wait the same part of a frame, and which part is the
launch's draw (A's p50s span 7.1 ms, nearly a frame); with an interval
that walks through the frame every launch reads the same distribution (a
p50 near half a frame, a p99 near a whole one). So the rule's T rows run
with `typing-interval-us=51300` in step 3; the default of
`mode=devsession` stays 50 ms. `scripts/check-tier-test.sh` ran by hand
for about 30 s at 16:49 during these rows (`step2/run1/beside-notes.txt`).

**2b. What a session row now says.** `mode=devsession`'s line gains
`type_interval_us` (typing rows), `stops_window=<kind>:<count>:<longest
ms>,...` (the stops whose start lies inside the window), under a compile
thread `jitw_flushes_main`, `jitw_flushes`, `jitw_entered_main`,
`jitw_entered`, `jitw_declined_main`, `jitw_declined`, `jitw_ticks_main`,
`jitw_lowered`, `jitw_groups` and `jitw_cpu_ms` (the difference over the
window of `ShellVM.jitWindow()`, read in a host stop at the window's two
ends; `_main` is worker 0, the main thread; entries count a send's and a
block's), and `steps_max_turn_ms=<step>:<ms>,...` (each named step's own
longest main turn, from the turns' ends kept during the window). Nothing
is read on a hot path. One row (`step2/try.txt`, `jit=hot`, idle):
`stops_window=other:10:0.07 jitw_flushes_main=91 jitw_flushes=347
jitw_entered_main=442915 jitw_entered=7055679 jitw_declined_main=943984
jitw_declined=4821786 jitw_ticks_main=1478 jitw_lowered=438 jitw_groups=438
jitw_cpu_ms=809.9 ... steps_max_turn_ms=open:3.04,...,error.debugger:8.65,
...,define.retry:12.18,drop.stop:8.44,...`. `ShellVM.jitWindow` is a
checked member (`ClosedShellCallsTests`' table); `JitSetupTests` reads it
nil interpreted and growing under the JIT.

**2c. The three steps** (`step2/2c/D-none.txt`, six idle launches of the
scripted session an arm, alternating after a warm-up, 16:57 to 16:58; read
by `scripts/read-2c.py` into `step2/2c/read.txt`):

| step | frames missed, `jit=off` | `jit=hot` | own longest main turn (ms), off | hot |
|---|---|---|---|---|
| `error.debugger` | 3, 5, 2, 3, 5, 3 (median 3.0) | 4, 1, 5, 3, 5, 7 (4.5) | 7.95 | 7.93 |
| `select.10` | 2, 4, 3, 2, 2, 3 (2.5) | 4, 4, 1, 2, 3, 3 (3.0) | 4.00 | 3.05 |
| `drop.stop` | 3, 3, 3, 2, 3, 4 (3.0) | 5, 2, 3, 3, 3, 2 (3.0) | 7.49 | 7.90 |
| the session | missed 42, 54, 35, 37, 46, 59 (44) | 43, 40, 41, 46, 42, 42 (42) | | |

What the main thread did in those steps under the JIT and not
interpreted: nothing these counters see. Each step's own longest main turn
is the same in both arms (within 1 ms), the window held the same ten host
stops in both arms (`stops_window=other:10:0.06` to `0.08`), and no stop
of the compile thread's kind at all. Under the JIT the main worker
flushed its caches 95 to 98 times in a session (one flush is two 1024-line
tables cleared (since 2026-12-29: `lookup-step.md`), at a budget check), entered compiled code 380 000 to
430 000 times and declined 939 000 to 946 000 entries; the compile thread
used 828 to 887 ms of CPU in a 3.4 to 3.5 s window, about a quarter of one
core (what the other cores did meanwhile was not recorded per launch). In this run
the JIT's arm missed no more frames than the interpreted one (median 42
against 44; part A's idle row read 64 against 59.5, the interpreted
launches spanning 57 to 76 there and 35 to 59 here), and the three steps'
medians differ by 0, 0.5 and 1.5 frames, inside each arm's own spread of
3 to 6 frames. So no cause among the JIT's rules is named: said, not
fixed, and nothing was built for it. Not measured here: which reason the
main worker's declined entries have (the counters are per reason summed
over the workers only); a counter of the main worker's declines by reason
would say whether they are entries that leave at once.

### Step 3: part A's rule again reads no; the default stays interpreted

The rule is part A's (copied with its time as
`rule/part-a-step2-rule.copy.txt`, 07:15) with step 2a's addendum (P held:
the T rows ran with `typing-interval-us=51300`); how it was run is
`rule/step3-run.txt` (16:58:44, before the first row). The Release shell of
0226a6d, arms alternating launch by launch after a warm-up, rows 16:58 to
17:14, load average 2.3 to 6.8 at the blocks' ends and starts and nothing
above 0 percent of a core in top's six busiest. Since the default is
interpreted at this commit, the arm that stands for the default names
`jit=hot` (in part A it was the default). Every launch is printed in
`step3/run1/read.txt` (part A's reader, unchanged, as
`scripts/read-step3.py`) before any median.

| row | column | `jit=off` | `jit=hot` | control spread | bound | clause |
|---|---|---|---|---|---|---|
| D idle | frames missed | 40, 42, 41, 40, 43, 45: 41.5 | 45, 54, 46, 40, 43, 38: 44.0 | 1.0 | 2 | C1 **fails** by 0.5 |
| D storm | frames missed | 45, 47, 38, 41, 53, 57: 46.0 | 49, 45, 46, 50, 48, 50: 48.5 | 2.0 | 2 | C1 **fails** by 0.5 |
| T idle | frames missed | 56, 57, 52, 60, 65, 50: 56.5 | 72, 73, 73, 66, 67, 70: 71.0 | 1.0 | 2 | C1 **fails** by 12.5 |
| T storm | frames missed | 35, 33, 32, 31, 30, 29: 31.5 | 32, 37, 31, 27, 33, 32: 32.0 | 1.0 | 2 | C1 holds |
| T idle | typing p99 (ms) | 8.98 | 8.93 | 0.10 | 2 | C2 holds |
| T storm | typing p99 (ms) | 8.50 | 8.51 | 0.02 | 2 | C2 holds |
| F `mode=dev` | first frame (ms) | 375.2 (fastest 359.2) | 391.0 (368.6) | 1.1 | 20 | C3 holds (+15.8) |
| F the Kajo app | first frame (ms) | 373.0 (338.9) | 399.4 (375.4) | 7.3 | 20 | C3 **fails** (+26.5) |
| I `mode=dev` idle 30 s | wake-ups a second | 0.50 | 0.47 | 0.05 | 1.0 | C4 holds |

Five clauses of nine hold, so `DevMode.hotByDefault` stays false and
nothing else of step 3 was built: the gates' launches keep naming
`jit=hot`, and no comment or doc that states the default changed.

What the failing rows say, from the same rows:

- **The Kajo app's first frame.** The set-up is not where it is: in every
  JIT launch `engine-chosen` to `runtime-made` is 67 to 70 ms against 57 to
  59 interpreted. Five of the ten JIT launches (437.5, 446.1, 449.5, 464.9
  and 406.2 ms) reached `did-finish-launching` at 186 to 217 ms where every
  other launch of either arm reached it at 110 to 133 ms: before
  `applicationDidFinishLaunching`, before any engine code runs. The other
  five JIT launches read 375.4 to 392.6 ms, within 20 ms of the interpreted
  median. `mode=dev`, the same app's other launch, holds. Why five product
  launches started late is not established (the product mode installs its
  checkout at each start, but from a block queued after
  `did-finish-launching`; the late step lies before it). By the bar's wording the
  trace says where the rest is.
- **Typing idle, frames missed.** Every JIT launch missed more than every
  interpreted launch but one (66 to 73 against 50 to 65), and drew about 15
  frames fewer in the same 11.5 s (1309 to 1316 against 1323 to 1334). The
  main thread was 2.1 to 2.4 percent busy in both arms, the window held one
  host stop in both, typing latency is the same (p50 5.2 to 5.4 against
  5.0 to 5.2 ms). Under the JIT the compile thread used 845 to 877 ms of CPU
  in the window and the main worker flushed its caches 49 to 63 times.
  What the display missed is not shown by any field of the row; it is not
  the main thread's turns. Not established.
- **The scripted session, idle and beside the storm**: 0.5 frames over
  the bound in each, with each arm's own launches spanning 5 to 19 frames.
  Beside the storm the JIT's session is a third as long (3.9 to 4.2 s
  against 11.7 to 12.3 s in three interpreted launches and 4.4 to 4.5 s in
  the other three), so the same misses fall in less time.

### Deviations

- **Step 3's arm for the default names `jit=hot`.** The default is the
  interpreter at this commit; in part A the default was the hot JIT when
  its rows ran, so the arm then named nothing. The launches are the same.
- **Step 3 ran on 0226a6d's shell**; the commits after it change the gate
  scripts, this doc and one attribute (`@safe` on `JitSetup`, 3b6de6d), none
  of which the shell's launches reach.
- **Two seams were added the brief did not name**: `KAJO_JIT_UNIT0_FAIL=1`
  (the only way to make a second-half refusal that stops an explicit
  `--jit`), and the broken variant as an environment switch
  (`KAJO_JIT_BROKEN=nosecondhalf`) rather than a test switch, so that the
  hosts' own paths (`kajo test`) show its refusal.
- **`AppEngine.prepare` reads the image's first 64 bytes** (the release
  flag) where the brief has "the release-image test on the bytes": it opens
  the file, so an app's fallback `image` for a file it cannot open stays.
- **The by-hand `scripts/check-tier-test.sh` ran during step 2a's rows**
  (about 30 s at 16:49).

### Found and not this module's

- In the scripted typing session idle under the JIT the display drew about
  15 frames fewer in 11.5 s with the main thread 2 percent busy (step 3).
- Five of ten Kajo-app launches under `jit=hot` reached
  `did-finish-launching` 60 to 100 ms late, before any engine code; not
  seen in the interpreted arm nor in `mode=dev` (step 3).
- The main worker declines about 940 000 entries in a 3.4 s scripted
  session (step 2c); the reason is not counted per worker.

### Open questions

1. **What to do about the default now** (the owner's "they should"
   stands). Recommended: keep it interpreted and measure the one clause
   that failed by a margin (typing idle, 12.5 frames) with the frame gaps'
   times beside the compile thread's batches and a per-worker count of
   declined entries by reason, before the rule is run again; the 0.5-frame
   failures sit inside each arm's own launch spread.
2. **The product launch's late start** (five of ten JIT launches late
   before any engine code). Recommended: a trace step at `main`'s end and
   at the activation, in the same next module, before it is called the
   JIT's.

### What part B should know

- A generated app's host makes its VM through `ShellRuntime.init`, so it
  gets the two halves as the Mac shell does: `AppEngine.prepare` reads only
  the image's header, and the second half runs in `ShellVM.init` on the
  app's own load. Nothing in part B needs to read the image twice.
- A second-half refusal reaches the app as `AppJitSetup.refusal`, read by
  `ShellRuntime.init` after the `ShellVM` is made; a host that makes its VM
  another way must call `AppEngine.secondHalf` the same way (golden does).
- `ImageLoadTally.counting` is how a test of part B's host can show one
  load.

### The gates

**Scripts changed, with their rows in `scripts/check-tier.sh`.**
`scripts/gates-lib.sh` (row `none`, owes `check-tier-test`):
`mac-shell-tests` runs `mode=tests jit=hot` after its `mode=dev` launch,
and `gl_check_hottests` is new; `scripts/apps-check.sh` (row `none`, run
by `apps` in the Swift and core tiers) launches the same and checks it
with `gl_check_hottests`; `scripts/check-tier-test.sh` (row `none`) has
262 checks (257 before): five fixtures more for `gl_check_mactests`.
No script was added.

For `AGENTS.md`'s Verification section (the main session's to write):
"Since the hot JIT's set-up (2026-12-12, `docs/modules/jit-setup.md`) the
gates `apps` and `mac-shell-tests` also launch the Mac shell as `mode=tests
jit=hot` and fail unless its line says `engine=jit-hot` with no fallback,
every test passed and `jit_lowered` and `jit_entered` above 0
(`gl_check_hottests`; the failing run is `KAJO_COMPILE_REFUSE=1`);
`scripts/check-tier-test.sh` has 262 checks; `JitSetupTests` (5 tests, 6 cases) run
in every test gate and the compiler shard has 230 tests; no tier's gate
list changes."

**The tier** (`~/kajo-scratch/jit-setup/check/gates.log`, on 3b6de6d, the
final code commit): `check-tier done core failed=1 10764s`, 24 gates, every
end line `leftover=0`. The failure is `tsan-load` (3522 s): in the VM shard
`GenerationalTests.sharedYoungObjectsAreClaimedOnceByParallelScavengers(.offload)`
waited its 600 s for eight sharers and found seven Processes still live
(`check/bundles/tsan-load.vm.txt`, lines 1721 to 1752). That test makes its
VM through the tests' own `Runtime` (`VM(image:config:)` directly): no file
this module changed is on its path. Its margin in the 47 other kept loaded
sanitizer tables under `~/kajo-scratch/` read 191 to 442 s; this one 600.
Counted under a rule written first (`thin/rule.txt`, 18:41:41): see
"The thin test, counted" below. The tier was not run again.

Gate times against the last tier's (`~/kajo-scratch/mac-apps-jit/check-3/gates.log`,
10 290 s): `apps` 160 s (147: the tests launch, 14 to 15 s), `tsan-load`
3522 (3355), `test-release` 235 (189) and `seeded` 235 (182) and `soak`
324 (276) and `arc-check` 126 (106) each rebuild what changed, `matrix-mac`
871 (820), the rest within a few seconds. Test counts: the compiler shard
230 tests in 45 suites (220 in 44), the tools phase 41, the VM shard 651,
`check-tier-test` 262. The margins table (`check/margins.md`) has one
PAST row, the failure above, and no THIN row. The matrices
(`shell-report.py --bar`): the Mac's 159 rows, no fallback, frames missed
in the `stw` ring rows (4, 12 and 5 of 1200) and the `hog` rows with the
budget off (1193, 1193, 1192) only; the iPhone's no fallback, the ring rows
5, 6 and 14, one `mainload` row under `young=stw` 2, and the `hog` rows.
The A/B (`check/ab/table.md`): the loop at 32 mod 64 on both sides, moved
5888 bytes (0x10003b320 to 0x10003ca20); every 1-worker row within 0.995 to
1.002 in time at instructions 1.000 but `st-closures`, 1.014 in time and
1.015 in cycles at instructions 1.000, outside the start's own spread
(`ab-control/`: time 0.992 to 1.009, cycles 0.992 to 1.002 at 1 worker);
`interpret` is identical instruction for instruction (below), so it is
read as placement, as decisions 105 and 106 read such rows, not shown.

**Checks by hand on the final code commit** (`~/kajo-scratch/jit-setup/scripts/by-hand.sh`
into `gates/run1/`, each on 3b6de6d, committed 17:30; `summary.txt`):

| check | rc | s | file's time | reading |
|---|---|---|---|---|
| `scripts/check-tier-test.sh` | 0 | 34 | 20:30 | 262 checks, ok |
| the gate `jit-default`'s command line | 0 | 232 | 20:34 | summaries under the hot JIT 2 of 2, no fallback, serving default ok |
| `just apps` | 0 | 166 | 20:37 | 0 warnings both; `compiler ios:` 0 of each; `tests jit=hot: total=271 failed=0 ... jit_lowered=506` |
| the Mac shell's tests mode, the gate's command line (`mode=tests`, `mode=dev jit=hot quit=1`, `mode=tests jit=hot`) | 0 | 115 | 20:38 | 271 passed interpreted and under the JIT (`jit_lowered=506 jit_entered=4406388`); `gate check: ... ok, jit=hot jit-hot, tests under jit=hot compiled` |
| `just arc-check` | 0 | 56 | 20:39 | 162 of 162 names; no retain or release; one jump table; loops at 60 mod 64 (`-enable-testing`) and 52 (the product) |
| the new and changed suites under the sanitizer beside twelve loops | 0 | 497 | 20:48 | 45 tests in 8 suites, 0 reports, 12 of 12 loops alive; the largest margin 20.5 of 300 s |
| `scripts/app-roundtrip.sh mac` | 0 | 361 | 20:54 | 0 failures (the targets file with the Sample's token removed after) |
| the disassembly diff (b1a89b0 against 3b6de6d) | 0 | 186 | 20:57 | `functions compared=411 same=411 differ=0 unpaired=0`, `interpret` (1543 instructions) among them |
| the start against itself (`ab-control/`) | 0 | 345 | 21:03 | both loops at 0x10003b320; 1 worker: time 0.992 to 1.009, cycles 0.992 to 1.002, instructions 1.000; 8 workers: time 0.941 to 1.059 |

The sanitizer's suites: `JitSetupTests`, `ShellEngineTests`,
`TestEngineTests`, `ServeJitTests`, `ServeDefaultTests`, `ServeEngineTests`,
`ClosedShellCallsTests`, `JitProtocolTests`. They ran once before the tier
too (`gates/tsan-pre/`, 45 tests, 0 reports, 12 of 12 loops), and `just apps`
before the tier found the warning 3b6de6d fixes (`gates/apps-pre.txt`).

**The thin test, counted** (`thin/rule.txt`, 18:41:41, before any count;
`thin/counts.txt` and `thin/<side>-<run>.txt`, 21:04 to 21:20): the test
alone under the sanitizer beside twelve loops, three runs on b1a89b0 and
three on 3b6de6d, alternating, each side from its own sanitizer build.
Start 0 of 3, head 0 of 3. The `.offload` case's margin read 111.5 to
114.4 s on the start and 112.5 to 114.7 s on the head (the `.stw` case 67
to 72 s), every run with 12 of 12 loops alive: alone it is a third of what
it reads beside the other shards (191 to 442 s in 47 kept tables, 600 in
this tier). So the failure was not reproduced on either commit; whether
that run was slow or stuck is not shown (the line says seven Processes
live and nothing of where they stood), and no mechanism of this module's
diff reaches the test. A build agent's prompt should name it as thin.

## The main session's check

2026-12-12, by the main session under a rule written when the agent was
started (`~/kajo-scratch/jit-setup/verify/rule.txt`, 16:17:21, R1 to R8).
The files are under `~/kajo-scratch/jit-setup/verify/`.

**The hand-back against the brief (R1).** Every step, test and bar item
of the brief is in the hand-back as done or as not met. Step 3's "if every
clause holds" did not come, so nothing of the default's change was built.

**The tier (R2).** The core tier on 3b6de6d, the final code commit (the commits after it change the module's doc only): `check-tier done core failed=1 10764s` (`~/kajo-scratch/jit-setup/check/gates.log`; 10 290 s the tier before), 24 gates, every end line `leftover=0`. The failure is `tsan-load` (3522 s): `GenerationalTests.sharedYoungObjectsAreClaimedOnceByParallelScavengers(.offload)` in the VM shard, 600 of 600 s with seven Processes live, the margins table's one PAST row; no THIN row. Counted alone under the sanitizer beside twelve loops under a rule written first: 0 of 3 on b1a89b0, 0 of 3 on 3b6de6d. Not run again. `check-tier-test` 262 checks. The compiler shard has 230 tests in 45 suites (220 in 44 before), the tools phase 41, the VM shard 651, the random shard 9, the resume shard 2; the Linux gate's VM pieces 661 tests each. `apps`: `compiler macos: KajoAOT=994 KajoAppJit=14 lowering=10 lower_entries=8`, `compiler ios:` 0 of each, `tests jit=hot: total=271 failed=0 errored=0 engine=jit-hot jit_lowered=506 jit_entered=4330259`. The A/B: the loop at 32 mod 64 on both sides; every 1-worker row within 0.995 to 1.002 in time at instructions 1.000 but `st-closures` (1.014 in time, 1.015 in cycles; the start against itself 0.992 to 1.009 and 0.992 to 1.002). The disassembly diff on the final code commit (its file 20:57, the commit 17:30): 411 of 411 functions the same, `interpret` (1543 instructions) among them. `just arc-check`: 162 of 162 names, the loop at 60 mod 64 in the `-enable-testing` build and 52 in the product's. The matrices: no fallback on the Mac or the iPhone; frames missed in the `stw` ring rows (the Mac 4, 12 and 5 of 1200, the iPhone 5, 6 and 14), one iPhone `mainload` row under `young=stw` (2) and the `hog` rows.

The failed test's wait in the forty-nine other kept loaded sanitizer
tables (`~/kajo-scratch/*/check*/bundles/tsan-load.vm.txt` and the weekly
runs') read 127 to 442 s of 600, median 297. The table marks THIN at 0.8
of a bound and never marked it. The agent's count alone (111 to 115 s)
says nothing of the suite's load.

**Step 1, by the main session's own run (R3)** (`verify/r3.sh` into
`verify/r3/`, on the head's code, in builds of its own):

- The load-counting suite and the changed suites (`JitSetupTests`,
  `ShellEngineTests`, `TestEngineTests`, `ServeEngineTests`,
  `ServeDefaultTests`, `ServeJitTests`): 31 tests in 6 suites passed;
  `loads=1 facts=0` for a shell under `hot` and `all`, a test run and a
  target, `loads=1 facts=1` under `product`. The failing run on the
  start (`loads=2 facts=1`) is the agent's file, not run again.
- The Mac shell, built by `scripts/mac-shell.sh build`: `mode=tests
  jit=hot` 271 of 271 with `engine=jit-hot jit_lowered=509
  jit_entered=4383769` (14.1 s); `mode=tests` and `mode=tests jit=off`
  271 of 271 with `engine=interpreter` (15.4 s); `KAJO_COMPILE_REFUSE=1`
  with `jit=hot` one line ("engine: jit=hot was asked for, and its first
  unit was not made: the code region of 1024 MiB was refused ...; the
  image runs interpreted") and `engine=interpreter fallback=refused`, 271
  of 271; `jit=warm` `fallback=mode`; `KAJO_JIT_UNIT0_FAIL=1` with
  `jit=hot` `fallback=lowering`.
- `kajo test` on the kernel image in a release build: no engine named,
  271 of 271 in 10.07 s with `engine=jit-hot`; `--jit off` 11.29 s with
  `engine=interpreter`.
- A serving `kajo` on a development image the same build made:
  `scripts/serve-default.sh` ok (`kajo: engine=jit-hot`, the session's
  answer `jit-hot`, the end line `jitLowered=15 jitEntered=7849`). An
  explicit `--jit hot` whose first unit fails ends with exit 1 and prints
  no engine line and no address line.
- The refusal table: the agent's script through the main session's
  release build of the head gave the agent's head table line for line,
  and through the kept start binary the agent's start table line for
  line. Start and head differ in the rows the doc's table has and in no
  other. The rule expected an explicit `--jit hot` whose region is
  refused to stop; it says its line and goes on interpreted, on the start
  as on the head, which is decision 98's behaviour and the rule's error.

**By reading (R4).** The diff of `Sources/KajoAOT/Jit.swift`,
`Sources/KajoVM/Headless.swift`, `Shell/Shell.swift`, `Sources/KajoApp/`,
`Sources/KajoAppJit/`, `Sources/KajoShellCore/` and `Sources/kajo/`.

- No image value is kept past the VM's making: the second half's closure
  holds the set-up, and reads the image's nil, true and false while the
  host holds the image.
- The second half runs on the thread that makes the VM, in all three
  hosts.
- No file under `Sources/KajoVM/{Workers,Native}` or `lower/` changed;
  `VMConfig` and `VMState` did not grow. `Headless.Options` gained one
  field.
- The engine's word is set where it was (`ShellRuntime.init`,
  `DevTarget.init`, the run and test lines). It has three states now
  where it had two: a second half still to run reads as the JIT's, so a
  run that never ran it (an image that does not load) says `jit-hot`.
- The golden mode notes the engine a second time, as `interpreter` with
  the word, when its second half refused.
- An explicit `--jit` whose second half refuses and does not go on exits
  the process from inside the host's initializer, before a VM exists and
  before anything is printed of an address.
- The doc comment of `ShellPause` sits above `ShellJitWindow` now.
- Two seams read from the environment in `JitSetups.make`.
- No fault found in the seam.

**Step 3's verdict, read from the raw launches (R5)** (`verify/rd3.py`
into `verify/read-step3.txt`; the rule's copy and the addendum are
16:44:08 and step 3's first row 16:58:45, step 2a's first row 16:47:58).

| row | `jit=off`, in order | `jit=hot`, in order | medians | each arm's range |
|---|---|---|---|---|
| D idle, frames missed | 40 42 41 40 43 45 | 45 54 46 40 43 38 | 41.5, 44.0 | 5, 16 |
| D storm, frames missed | 45 47 38 41 53 57 | 49 45 46 50 48 50 | 46.0, 48.5 | 19, 5 |
| D storm, seconds | 12.3 12.3 4.4 11.7 4.4 4.5 | 4.1 4.1 4.2 4.0 4.0 3.9 | | |
| T idle, frames missed | 56 57 52 60 65 50 | 72 73 73 66 67 70 | 56.5, 71.0 | 15, 7 |
| T idle, frames drawn | 1327 1327 1329 1323 1330 1334 | 1309 1315 1313 1316 1314 1313 | | |
| T storm, frames missed | 35 33 32 31 30 29 | 32 37 31 27 33 32 | 31.5, 32.0 | 6, 10 |

The letter of the rule reads no on D idle, D storm, T idle and the Kajo
app's first frame, as the agent read it. The main session's reading: T
idle is a cost (every JIT launch missed more than every interpreted
launch but one, and drew about 15 frames fewer in the same 11.5 s, with
the main thread 2 percent busy in both arms); D idle and D storm differ
by 2.5 frames between arms whose own launches span 5 to 19, and beside
the storm the interpreted session is 4.4 s long in three launches and
12 s in three, so its six launches are not one population. In the T idle
rows the process used less CPU under the JIT (6.3 s against 7.4 s in
the window) and the compile thread 0.85 to 0.88 s of it.

**The Kajo app's late launches, a probe** (the rule
`verify/probe-f-rule.txt`, 21:25:30, before any launch; `verify/probe-f.sh`
into `verify/probe-f.txt`, read in `verify/probe-f-read.txt`). In the
agent's row F the five late launches are, in launch order, the 5th, 13th,
21st, 29th and 37th of its 41: every eighth, and each fell on the
product's JIT arm because a round is four launches. The probe launched
the main session's own build of the Kajo app 41 times: a warm-up, ten
`jit=hot` in a row, ten `jit=off` in a row, then hot, hot, off, off five
times. Late launches (`did-finish-launching` above 160 ms): the 1st, 9th,
17th, 25th, 33rd and 41st, every eighth again; one under `jit=hot`, four
under `jit=off` and the warm-up. So the lateness follows the order of
launches and not the engine. Without the late launches the first frame
reads +9.7 ms under the JIT in the agent's rows (382.7 against 373.0) and
+18.5 ms in the probe's (376.1 against 357.6; all launches +11.2);
`engine-chosen` to `runtime-made` is 66.2 ms against 57.4. The launches
were 3.8 s apart in both runs, so the probe cannot tell every eighth
launch from every 30 s.

**Step 2a (R6)** (`verify/read-2a.txt`, from the forty launches). At 50
ms the p50s read, in order, 6.25 1.43 8.26 3.35 4.33 1.18 7.27 7.96 1.35
4.87 1.19 5.17 2.91 4.60 2.91 3.07 4.50 4.79 1.63 3.19, with p99 within
1 ms of p50 in 18 of 20; at 51.3 ms every launch reads 4.36 to 4.53 with
p99 3.9 to 4.1 ms above it (one launch 84). A phase, as the agent read.

**Processes and the tree (R7).** At the hand-back no `kajo`, `swift-`,
`xcodebuild`, `cargo`, `Sample`, `until` or `sleep` process was alive;
`git status --short` was empty; the commits after 3b6de6d change this
doc only; the text above "## As built" is b1a89b0's.

**Not checked (R8).** The agent's sanitizer run of the new suites, its
by-hand gates and its `kajo test` A/B were read from their files and not
run again. The load-counting test's failing run on the start is the
agent's. The probe ran once.
