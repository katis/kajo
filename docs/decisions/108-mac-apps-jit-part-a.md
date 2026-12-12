# The Mac apps under the hot JIT, part A: the Kajo app carries the compiler, and its default stays interpreted

2026-12-12. Built by a build agent from a3b83ef under the brief
`docs/modules/mac-apps-jit.md`. Verified by the main session from the
files and with runs of its own under a rule written when the agent was
started (`~/kajo-scratch/mac-apps-jit/verify/rule.txt`, 2026-12-12
06:27), while the owner was away. What was built, with every table, is
"As built" in the module's doc; this record says what it comes to, what
the main session checked, what it changed and what it decided.

The module did three things. It cleared the four leftovers of serving
under the JIT (decision 107). It made the Mac shell, which is the Kajo
app, link the lowering and run under the compile thread when asked
(`jit=hot|all|product|off`), say its engine on every line, and be signed
with `allow-jit` by the dmg script. And it measured, under a rule
written first, whether the developer UI should run the hot JIT by
default: the rule read no.

## What is not met, said first

- **The Kajo app does not run the hot JIT by default.** The owner's
  "they should" is built as an option (`jit=hot`) and not as the
  default. Step 2's rule (`rule/step2-rule.txt`, 07:15; its first row
  08:04) read no on four of nine clauses, and the main session's own
  reading of the raw launches agrees clause for clause
  (`verify/rd2.py`):
  - the first frame: `mode=dev` 603.9 ms against 478.9 and the product
    575.7 against 438.9 (ten launches an arm), where the rule allows 20
    more. The launch trace puts it in the JIT's set-up, 188 ms against 59
    from `engine-chosen` to `runtime-made`. This is the clear one;
  - typing beside the storm: p99 6.3 ms against 2.9 (six launches an
    arm), where the rule allows 2 more. This clause probably measured
    the launch and not the engine: in 11 of the 12 launches the p99 is
    within 0.4 ms of that launch's own median, and the launches' medians
    span 1.3 to 6.1 ms interpreted and 1.4 to 7.1 under the JIT, every
    one under a frame. The typing timer's 50 ms is exactly six frames at
    120 Hz, so a launch's latency may be the phase between its timer and
    the display (the facts reader's reading for the next module; not
    shown);
  - the scripted session idle: 64.0 frames missed against 59.5, where
    the rule allows 2 more. By the letter; the interpreted arm's own six
    launches span 57 to 76, so this clause decided on less than its
    arm's range.
  So of the four, the first frame is the one that is clearly the
  JIT's. The other five hold (the session and typing's missed frames, typing
  idle, wake-ups idle 0.50 against 0.50 a second). Footprint is 40 to
  100 MB higher under the JIT. The scripted session is shorter under
  the JIT, so its misses are counted over less time: idle 3.7 to 3.9 s
  against 4.3 to 4.5; beside the storm 4.1 to 4.4 s in all six JIT
  launches against 4.6 s in three interpreted launches and 11.6 to
  12.9 s in the other three (the agent's "4.1 against 8.1" is the
  median of those two groups).
- **The agent's fix of a lost step broke stepping in a loop with no
  send** (the main session's reading, then a test). Step 0d made the
  step poll remember the pc of the poll that cleared the step's fresh
  state, so that the same poll run again after a preemption is not taken
  for the next one. A backward jump's poll comes round to the same pc
  with no other poll between, so a Process suspended in
  `[true] whileTrue: [n := n + 1]` and stepped never stopped: 0 of 3 on
  b60783b, over and into, where the start stops 3 of 3
  (`verify/step/head-1.txt`, `oldpoll-1.txt`). The tier had passed. The
  main session changed one expression (only a send's poll, which is
  rewound, is remembered) and added
  `DebuggerProtocolTests.aProcessSuspendedInALoopSteps` (plain and under
  a preemption at every poll; 0 of 3 in the four no-send cases on
  b60783b, 3 of 3 in all eight with the change;
  `verify/step/head-2.txt`, `fixed-2.txt`). The agent's own forcing test
  still passes. Nobody but the main session has read that line.
- **The JIT's set-up was not moved after the first frame**, which the
  prompt asked for when it is over the bound: the VM takes its compile
  thread when it is made, and giving a running VM one is a core change
  the part did not make.
- **Step 0a's failing run is not the brief's.** With the entry off the
  forked loops reached compiled code at a poll, so the run the brief
  named showed the reverse. The run that fails is a fork that runs no
  loop (`KAJO_JIT_SERVE_FORK=idle`): the six tests fail on the new
  assertion while the old one reads true.
- **The whole kernel's `test.run` test runs in the plain gates only**,
  against the rule the agent wrote first: under the sanitizer beside
  twelve loops one kernel test ran 300 s with no event.
- **Three wait loops of the agent's were alive at the hand-back**, five
  hours old, each waiting for a line that never came; the hand-back said
  nothing was running. The main session ended them by pid.
- **The gates' check of the app's engine asks for the word, not for
  code.** `mode=dev jit=hot quit=1` must say `engine=jit-hot` and
  `session_engine=jit-hot` with no fallback; the launch ends as soon as
  the tools are open, so it does not ask that a method was compiled.
  The Mac shell's tests mode under `jit=hot` does show code compiled and
  entered, and no gate runs it.
- **Not shown:** where the lowering is found when an app's code is in a
  debug dylib (the Mac shell's Debug build made none), which is part B's
  first risk; `jit=` refused beside a bound native module in the built
  app (an in-process test only); the iOS binary check failing on a
  binary that carries the compiler.
- One interpreted `events` row of the by-hand matrix missed 1 frame of
  1200, not repeated in either tier's; two A/B rows at 1 worker of the
  agent's tier (`alloc` 0.988, `ivars` 1.004) lay outside the start's
  own spread at equal instructions with the loop at 32 against 0 mod 64,
  and read 0.999 and 0.998 in the second tier with the loop in the same
  two places, so they were not the code's.
- No Developer ID signature, no notarization, no device run (the
  owner's, or not this part's). The scratch dmg was signed ad hoc.

## What was built

- **Step 0.** The six forked-loop tests of `JitProtocolTests` assert
  that their own Process is inside compiled code (its worker's code
  epoch word, `ShellNativeLook.inside`), and the restart test that a
  native marker is on the Process's stack after the restart. The whole
  kernel's `test.run` replies in a serving target: a kernel test had
  called the protocol's request runner in the request's own Process and
  replaced its pending entry (the fix is in that test, which forks). A
  headless target's main loop waits untimed: an idle serving `kajo` woke
  about 37 times a second and now 0.03 (`measure/0c/idle-1.txt`), with
  two tests and two broken variants. A step is not lost when the stepped
  send is preempted (with the main session's correction above).
- **Step 1.** `KajoApp` has the engine's seam (`AppEngine.prepare`,
  `AppJit`) and no dependency on the compiler; the new library
  `KajoAppJit` hands the compiler in and only the Mac shell links it.
  The lowering is a static library linked into the Mac shell, built by
  `scripts/lower-build.sh` from a build phase. Every result line and the
  launch report end `engine=<e>[ fallback=<word>]`, with the compile
  thread's counters under a JIT. A choice that cannot be had falls back
  with one line and the app runs (eight words, each shown). The iOS
  shell and every generated app carry nothing of the compiler (read on
  the binaries by `apps` and `new-check`). `scripts/dist.sh` signs the
  app with `scripts/kajo.entitlements` and stops when the app lacks it.
  Quitting while the compile thread works: 20 of 20 ended with status 0.
- **Step 2.** The rule, its rows, and `DevMode.hotByDefault = false`.

## The main session's check

The tier, the launches and the tables are in the module's doc under "The main session's check". In short: the agent's tier read `failed=0` (24 gates, 10 185 s on 4b8a5f2), with
`check-tier-test` at 257 checks and no thin margin; the doc above "As
built" is the brief's text; step 2's verdict is the main session's own
from the raw launches; the head's Mac shell, built and launched by the
main session, compiles under `jit=hot` (271 of 271, 507 methods
lowered), runs interpreted with no `jit=` and with `jit=off`, falls back
with one line when its code region is refused, and a copy moved to
another directory still compiles; `jit=hot native=1` was not refused in
the built shell, which has no native module to bind; the changed suites
pass in the main session's plain build (44 tests in 10 suites), all 11
`JitProtocolTests` fail on an interpreted target and the six forked-loop
tests fail when the fork runs no loop; the main session's own idle
probe reads 37.5 wake-ups a second on the start and 0.03 after the
change; the step fault was found by reading `stepPoll` beside
`pollSlow` and shown by a scratch test before it was corrected.

## Decided by the main session

The owner may reverse each.

1. **Recorded with the default interpreted.** The rule was written
   first and reads no, most clearly on the first frame.
2. **What is fixed first (the agent's question 1): the set-up.** The
   next module makes the hot mode's set-up cheap (it reads the image a
   second time and every method's facts, which only `product` uses) or
   moves it after the first frame, reads typing beside the storm with
   the compile thread's priority and the stops beside it, and runs the
   same rule again unchanged. If the rule then reads yes the default
   turns on in that module. It comes before part B.
3. **Dead stripping in the Mac shell (question 2): not now.** A row for
   part B.
4. **Golden's call of the set-up (question 3): kept.**
5. **The whole-kernel test in the plain gates only: accepted.** Its
   claim is about the protocol's bookkeeping.
6. **The step fix by the main session stands** with its test, and the
   core tier was run again on it.
7. **A gate that asks for code compiled in the app: with the next
   module**, when the default is decided again.
8. **The order after this part:** the set-up and the default; where an
   image may be saved (the owner's answer below); part B (a generated
   app's Debug build); inlining (ADR 0016).

## The owner's answer on where an image may be saved

`AGENTS.md` asked, since the facts reader of the serving module found
that `Smalltalk snapshot:` writes to any path a String names, whether
the host should decide where a save may write. The owner, 2026-12-12 (read from the
clock at 08:01 EET): "The image file path should be limited and follow
standard OS conventions". Nothing is built for it. Today primitive 142
takes nil or a String and writes a String's path as it is; no tool
passes one. The main session's reading, which the owner may correct: the
image gives at most a file name and never a folder; the host decides
the folder, as it decides the project directory (decision 31); the
folder is the system's place for an app's data (Application Support on
the Mac and in an iOS app's container; for the command-line `kajo` a
path given on its command line, else the user's data folder, the XDG
data directory on Linux); a name that leaves the folder is refused as a
value. A small core module, briefed after the set-up module.

## Not verified

- The default on a `kajo` or an app built by Xcode's toolchain with a
  Developer ID signature; anything on a device.
- Why typing beside the storm is slower under the JIT and why the
  session misses more frames a second with a less busy main thread.
- That the step poll's rule holds in native code (a stepped Process runs
  interpreted; read, not forced).
- `DevProtocol run:in:with:replyTo:` replaces a pending entry of the
  running Process without a word; only the test was changed.
- `TonelTest>>testTheReaderReadsWhatTheWriterWrote` fails in a serving
  target over the project image (found by the agent, not read).

## Gates

The agent's core tier read `failed=0` in 10 185 s on 4b8a5f2 (24 gates; `~/kajo-scratch/mac-apps-jit/check-2/gates.log`; b60783b after it is a doc commit). The main session's correction of the step fix is a core change after that commit, so the core tier was run again on 508a778, the final code commit: `failed=0` in 10 290 s, every gate's end line `leftover=0` (`~/kajo-scratch/mac-apps-jit/check-3/gates.log`). `check-tier-test` 257 checks; no THIN and no PAST row in the margins table; the compiler shard 220 tests in 44 suites, the tools phase 41, the VM shard 651, the Linux gate's VM pieces 661 with twelve loops alive of twelve; `apps` reads `compiler macos: KajoAOT=972 KajoAppJit=13 lowering=10 lower_entries=8` and `compiler ios:` 0 of each, and its `mode=dev jit=hot quit=1` launch says `session_engine=jit-hot engine=jit-hot`. The A/B against a3b83ef: every 1-worker row within 0.5 percent in time and in cycles at equal instructions, with the loop at 0 mod 64 on the base and 32 on the head; at 8 workers `sends` 1.039, `fib` 1.029 and `st-ivars` 1.025 in time with cycles at 1.013, 1.006 and 1.005, which decides nothing there (the start against itself read `fib` 0.943 at 8 workers). The Mac's matrix: 159 rows, no fallback, the oracle ring rows missed 5, 5 and 2 frames of 1200 and the `hog` rows with the budget off nearly all, as before, no other row any. The iPhone's: no fallback, the oracle ring rows 4, 4 and 3. By hand on 508a778, after the tier: the disassembly diff of the hot path's objects against a3b83ef, 411 functions compared, 411 the same, `interpret` (1543 instructions) among them (`~/kajo-scratch/mac-apps-jit/verify/disasm-head/list.txt`, 16:16 against the commit's 13:21); `stepPoll` is in `Debugging.swift`, which is not one of the ten objects the diff reads. Not run again on 508a778: the agent's other checks by hand (the round trip, the scratch dmg, the twenty quits, step 2's rows), which the correction does not reach.
