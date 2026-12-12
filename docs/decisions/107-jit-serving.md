# Serving under the JIT: a live development session on compiled code

2026-12-12. Built by a build agent from 770a6f6 under the brief
`docs/modules/jit-serving.md`. Verified by the main session from the
files and with runs of its own under a rule written when the agent was
started (`~/kajo-scratch/jit-serving/verify/rule.txt`, 2026-12-12 00:35;
its addendum 06:11, before any run of the main session's), while the
owner was away. What was built, with every table, is "As built" in the
module's doc; this record says what it comes to, what the main session
checked and what it decided.

The module did three things. It cleared five small leftovers of the last
module. It made `kajo run <image> --protocol <socket>` serve a
development session under the compile thread, with the engine said at
start, in `session.open`'s answer and at the end, and with each protocol
operation tested against compiled code in a real target. And it made
the hot JIT that command's default on macOS, with a gate that fails when
the default silently falls back.

## What is not met, said first

- **Six of the eleven table tests do not show what the table says they
  show** (the main session's reading). The tests with a forked loop
  (suspend, terminate, the class reshape and removal, the method replaced
  and removed) assert that the VM's count of entries into compiled code
  rose after the fork. With the tests' thresholds 67 to 139 methods were
  bound by then and 5434 to 7531 entries made, so the session's own
  evaluate raises the count: the tests would pass with the forked loop
  running interpreted. They do fail on a target that serves interpreted,
  which is all the agent's "every test fails interpreted" says. By the
  main session's scratch patch, which reads for each Process whether its
  worker is inside native code (the worker's code epoch word), the forked
  Process was inside in every one of the six in 3 runs of 3:
  suspend, terminate, replace, remove, reshape and remove-class each
  read `true` in runs 1, 2 and 3 (18 of 18; `verify/inside-result.txt`).
  So the operations did meet compiled code; the committed tests do not
  assert it. And the table's "an entry after the restart" is asserted by
  nothing: the restart test checks only that the method is still bound.
- **A loop that started interpreted did not reach its compiled code
  under load.** Beside twelve busy loops, in 2 of the agent's 3 runs, a
  Process in a method that had become bound ran it interpreted for 60 s
  with no hand-over at a poll (`step1/loaded-3.txt`, `loaded-4.txt`);
  alone it left at once. The cause is not established. The tests were
  changed to warm the method and fork the loop after; nothing in the
  engine was changed. For a person this is a long loop started from a
  workspace that stays slow on a busy machine.
- **`test.run` of the kernel's 271 tests through the protocol never
  replies**, interpreted too: every test passes and the request stands
  (300 s, `measure/fullkernel-testrun.txt`; the default's arm of that
  file did not run, its earlier try is `memory-1-stuck.txt`). So the
  table's `test.run` row and the memory row ran subsets (35 and 44
  tests), where the brief said the kernel's tests. Older than the module.
- **The stress configuration says little.** Under a stop at every
  poll a serving target answers no `session.open` in 60 s, interpreted
  too, so that flag shows nothing of a serving target. Under a
  preemption at every poll the agent's run was of the tests' first form;
  the main session's run of the final form passed 10 of 11 in 124 s
  (`verify/r8/stress-preempt.txt`), and the stepping test failed: the
  step into does not stop in the callee. The agent's file shows the same
  failure interpreted (`step1/step-interp-preempt.txt`), so it is
  stepping under that flag, older than the module, and not fixed.
- **One named broken variant fails a table test** (`jitEntryIgnoresStepping`,
  the stepping test). `jitNoFlushAfterPublication` fails none. The other
  ten tests' failing run is the interpreted target.
- **Under the default a short session costs more CPU than interpreted.**
  The scripted session's target used 332 to 349 ms of CPU interpreted and
  464 to 481 ms under the default, of which the compile thread's 61 to
  63 ms; the other 70 ms or so are not explained. What it bought: a call
  of 300 000 sends took 37 ms against 48 (launch of the client command
  included), every other request kind the same within 5 percent.
- **An idle serving `kajo` wakes about 37 times a second**, interpreted
  as under the JIT: `DevTarget.run` waits at most 20 ms between main
  turns. The module's bar (the JIT adds no wake-up) is met; the wait is
  older than the module and is the idle cost of a headless target.
- **Memory grows about 90 MB a round of 44 tests in both arms**
  (resident 54, 173, 263 and 350 MB under the default after none to
  three rounds; 44, 136, 222 and 307 MB interpreted). The JIT's share is
  about 40 MB and its code 1.9 to 2.9 MB. Why a serving target keeps 90
  MB a round is not looked at.
- **`kajo test`'s default changed in one corner**: a bad `KAJO_JIT_TICKS`,
  `KAJO_JIT_CALLS` or `KAJO_JIT_GATHER_US` now makes the default fall
  back with a line (`fallback=setting`) where it stopped `kajo` before.
  An explicit `--jit` still stops with exit 2.
- **Step 0b changed nothing measurable**: the round trip's listing read
  2.6 s quiet alone under the loaded sanitizer before and after. The
  brief's cause (a String copied once a line) was not the cause of the
  117 s; the gate's load was.
- **Step 0e built nothing**: the reader's fact was wrong
  (`randomProgramsResumeAcrossEngines` is itself a parameterized test
  and runs in every test gate).
- **Product code for tests**: `ShellVM.nativeLook()`
  (`Sources/KajoVM/Shell/ShellInspection.swift`, internal) reads the
  engine in a host stop for the tests; it checks no closed flag, being
  internal. And `ShellBridge` holds the engine under a
  `Synchronization.Mutex`, the lock ThreadSanitizer does not see on
  Linux (decision 63's open question).
- **The doc says the final code commit was at 02:22**; git says
  02:25:26. Every by-hand output in `gates/run1/` and the disassembly
  diff are later than that (02:26 to 03:06). The sanitizer run of the
  new suites by hand (02:11 to 02:21) was of the commit before, as the
  hand-back says; the tier's `tsan-load` ran the final one.
- No device and no app ran under the JIT (not the module's). Linux under
  `--jit` ran by hand once and is in no gate.

## What was built

- **Step 0.** The long-chain protocol test waits on the target's
  `preemptions` counter, quiet-bounded (60 s, 300 under the sanitizer)
  with a ceiling (1200, 3600): alone under the loaded sanitizer it takes
  156 s with 149 s of the workers' CPU, so the gates' 714 to 1016 s were
  the shards beside it; in this tier it read 690 of 3600 s in all and 16
  of 300 s quiet. Forced (60 000 sends against a bound of 5 s): the
  start's test with the seam alone failed 3 of 3, the head's passed 3 of
  3. `Smalltalk methodListsOf:` writes to a stream. `scripts/ab-table.py`'s
  mark says what is known, and `scripts/check-tier-test.sh` reads the
  table over a fixture (253 checks; the doc says 252). `--snapshot-at` beside `--protocol`
  is refused, exit 2 (the start's `kajo` served for the test's 120 s).
- **Step 1.** The JIT's set-up is one library function,
  `JitSetups.make` in `Sources/KajoAOT/Jit.swift`, that answers a set-up
  or a refusal and never exits; `kajo run`, `kajo test`, both defaults, a
  serving `kajo` and the tests call it, and `KajoCompilerTests` links
  `KajoAOT` (no app does). `kajo run <image> --protocol <socket> --jit
  hot|all|product` reads the image first and serves; `--compile` beside
  `--protocol` stays refused. The engine: `kajo: engine=<e>` before the
  address line, `"engine"` in `session.open`'s answer through primitive
  172 (`DevProtocol class primHostEngine`, no argument; the host sets
  `ShellVM.engine`; a release image answers `interpreter`), and a last
  line `kajo: end engine=<e>` with the compile thread's counters. Eleven
  tests in `JitProtocolTests` (the table in the doc) and three in
  `ServeJitTests`.
- **The reader's two open facts.** The running-frame rule finds a worker
  inside native code: a reshape was refused with "the Process 8 runs
  SJHold>>spinFor:" while the Process ran the compiled loop (inside
  native code by the main session's scratch run). The save needs no
  protocol change: the compile thread holds no Process, the hold does not
  wait for it, and in the save's stop it is parked or outside the VM;
  the test saves while a batch is held, groups are published after it and
  the saved image resumes interpreted.
- **Step 2.** With none of `--jit`, `--compile`, `--native` and
  `--bind-late` a serving `kajo` runs as `--jit hot` on macOS. When it
  cannot compile it serves interpreted, the start line says
  `fallback=<word>` and one line on stderr says why; five fallbacks each
  with a test (`no-lowering`, `refused`, `interface`, `full`, `setting`).
  `--jit off` names the interpreter; Linux's default is the interpreter;
  a release image is refused as before. The gate `jit-default` also runs
  `scripts/serve-default.sh` (a serving `kajo` with no engine named: the
  start line, `session.open`'s answer, code through the protocol,
  SIGTERM, exit 0, an end line with code compiled and entered) and
  fails on a fallback.
- **Measured** (the agent's, release `kajo`): the idle target's idle
  wake-ups 1.33, 1.63 and 1.37 a second interpreted against 1.43, 1.70
  and 0.93 under the default, interrupt wake-ups 36.6 to 37.2 in both,
  CPU 20 to 22 ms in 30 s in both; the session and the memory rows as
  above; Linux under `KAJO_LINUX_JIT=hot` by hand: the ten lowered
  kernels right under `--jit hot` and four serving cases ending in order
  with `engine=jit-hot`.
- **The hot path.** 411 functions compared, 410 the same, `interpret`
  among them; `primitive(_:_:_:)` differs by the case for primitive 172.
  The A/B at 1 worker reads 0.998 to 1.003 in cycles at equal
  instructions against the start's own 0.999 to 1.009, with the base's
  loop at 32 mod 64 and the head's at 0.
- **The tier.** `check-tier done core failed=0 10176s` on 66c27dd (9884
  before), 24 gates, each `rc=0 leftover=0`. No THIN and no PAST margin.
  The compiler shard has 211 tests (193 before) and the tools phase 39;
  `tsan-load` took 3405 s (3272), `swift-test-load` 676 (610). The
  matrices: 159 rows each, 0 fallbacks.

## What the main session checked

- **R1, the tier.** Read line by line: 24 gates, every one `rc=0`.
- **R2, the dispatch loop.** The disassembly diff is from 03:06, after
  the last commit that changes `Sources/` (254fa75; 66c27dd is a test
  file): 410 of 411 the same. The A/B read with both places and the
  control, as above.
- **R3, the trust boundary, by reading.** The engine reaches the image
  through primitive 172 only, which takes no argument and answers
  `interpreter` in a release image; `ShellBridge.engine` is written by
  `ShellVM.engine`'s setter alone, which `DevTarget` calls once from its
  options; no request names it. No token value is in the scratch
  directory or the doc (two greps over `~/kajo-scratch/jit-serving`).
  The served-`kajo` tests keep the token line in memory, and
  `scripts/serve-default.sh` keeps the target's output in a temporary
  directory it removes; a kill of the script would leave that directory.
- **R4, the table.** Read row by row; the finding and the scratch run
  are said first above. The error stop, the stepping, the retry and the
  save rows hold what they say (a native marker on the stopped Process's
  stack, `jitDeclinedStepping`, groups published after the save).
- **R5, the head's release `kajo`, by the main session**
  (`verify/scripts/r5.sh`, `verify/r5/out.txt`):
  on 22dda47 (the code of 66c27dd), 06:17. With no engine named: the
  start line `kajo: engine=jit-hot`, `session.open`'s answer
  `engine=jit-hot image=development`, a loop of 400 000 `printString`
  sends evaluated three times through the protocol answered 2288895 each
  time, SIGTERM ended it with exit 0, and the last line of its output
  was `kajo: end engine=jit-hot jitLowered=12 nativeGroupsPublished=12
  jitEntered=138485 jitBlockEntered=0 jitCodeBytes=68228 jitCpuMs=20.2
  jitStopped=-`. `--jit hot` the same (135 039 entries). `--jit off`:
  `engine=interpreter` at start, in the session and at the end, the same
  answers, one thread fewer (5 and 7 against 6 and 8 by `ps -M`).
  `KAJO_LOWER_LIB` naming no file: `kajo: engine=interpreter
  fallback=no-lowering`, one line on stderr that says why, it served
  (`3 + 4` answered 7) and ended with exit 0. `KAJO_COMPILE_REFUSE=1`:
  the same with `fallback=refused`. An explicit `--jit hot` with no
  library: exit 1 before serving, no token line. `--snapshot-at` beside
  `--protocol`: exit 2. `--compile all` beside `--protocol`: exit 2. A
  release image: exit 1, "a release image serves no development
  protocol". The main session's first run of the loop (`out-1.txt`) sent
  `size` to a String, which the kernel refuses, so that run compiled
  nothing; the second (`out-2.txt`) is the one above. The token was
  held in a shell variable and no file kept it.
- **R6, the idle target, by the main session** (the agent's script and
  probe, the head's `kajo`, two launches an arm):
  (`verify/r6/idle.txt`, 06:18 to 06:20, load 2.0 and 1.8, a read-only
  reader of the next module reading files beside it): idle wake-ups 1.40
  and 1.30 a second interpreted against 1.90 and 1.60 under the default,
  interrupt wake-ups 36.7 and 36.6 against 36.8 and 37.1, CPU 23 and 23
  ms in 30 s against 25 and 21. The default is within one wake-up a
  second of the interpreter in both launches, by either counter and by
  their sum (0.5 and 0.8 more): it agrees. Each default launch said
  `engine=jit-hot` and compiled 40 or 41 methods in the burst.
- **R7, step 0.** The files hold the counts the hand-back gives (3 of 3
  and 3 of 3; `cmp rc=1`; the start's `kajo` killed after 120 s).
- **R8, the suites.** In a plain debug build of 22dda47: the module's new and changed
  suites with the engine and signal tests (the main session's filter:
  `JitProtocolTests`, `ServeJitTests`, `ServeDefaultTests`,
  `ServeEngineTests`, `ClosedShellCallsTests`,
  `ReviewFixesPart2ProtocolTests`, `TestEngineTests`, `ServeSignalTests`
  and the round trip) rc 0, 35 tests in 9 suites; `JitProtocolTests` with
  `KAJO_JIT_SERVE_ENGINE=off` rc 1, 11 of 11 failed with 20 issues, as
  the agent's file; `scripts/check-tier-test.sh` rc 0 with **253**
  checks, where the doc and the hand-back say 252 (the agent's own two
  files say 253).
- **R9, the doc.** One hunk, from line 239 on, all in "As built"; the
  text above is 770a6f6's. `docs/modules/development-protocol.md` gained
  one paragraph.
- **R10.** The numbers read against their files agree, but for the
  02:22. `new-check` reads `lowering=0` and `KajoAOT=0` in each of the
  five app rows that carry the fields. Nothing of the agent's was running at the hand-back and no
  container was left.

## Decided

By the main session; the owner may reverse each.

1. Recorded with the tier as it read, and the default stays.
2. The agent's question 1 (should a loop already running be entered at a
   budget check under load): a forcing test first, in the next
   native-tier part (inlining's step 0), then the rule.
3. Its question 2 (should `test.run` of the whole kernel reply in a
   serving target): yes, step 0 of the Mac apps' module, which first
   finds the test that keeps the request from ending.
4. Its question 3 (should `DevTarget.run`'s 20 ms wait become untimed):
   yes, in the Mac apps' module's step 0, with a test that work after
   idling completes within a bound.
5. The six forked-loop tests assert that the forked Process's worker is
   inside native code, and the restart test an entry after the restart:
   step 0 of the Mac apps' module, from the main session's scratch diff
   (`verify/scratch-inside.diff`).
6. The changed corner of `kajo test`'s default (a bad setting falls
   back) stays: the gate `jit-default` fails on any fallback.
7. Stepping under a preemption at every poll is read first (is it the
   flag's artifact or a step that is lost), in the Mac apps' module's
   step 0, since a debugger in an app is what it would hurt.
8. Linux under `--jit` stays by hand.

## Not verified

- The default on a `kajo` built by Xcode's toolchain, in an app, on a
  device or over a session of hours.
- Why the loop did not reach its compiled code under load.
- Why stepping fails under a preemption at every poll, interpreted too.
- The 70 ms of target CPU a short session costs beyond the compile
  thread, and the 90 MB a round.
- The sanitizer on Linux does not see the bridge's new lock.

## Files

`~/kajo-scratch/jit-serving/`: the agent's rules, step files,
measurements, gates by hand, disassembly diff, control A/B and tier
(`rule/`, `step0/`, `step1/`, `step2/`, `measure/`, `linux-jit/`,
`gates/`, `runs/disasm-final/`, `ab-control/`, `check/`, `scripts/`);
the main session's check (`verify/`: `rule.txt` with its two times,
`scratch-inside.diff`, `inside/` with `inside-result.txt`, `build/`,
`scripts/r5.sh`, `r5/out.txt`, `r6/`, `r8/` and each one's result
line); the record (`record/107.md`, `record107.py` and the texts it
reads). `~/kajo-scratch/mac-apps-jit/` holds the next module's facts
prompt.
