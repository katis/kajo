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
`~/kajo-scratch/jit-setup/`. This section grows with the work; what is not
met is said first when the module ends.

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
