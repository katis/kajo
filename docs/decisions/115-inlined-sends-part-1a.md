# 115. Inlined sends, part 1a: the protocol

2026-12-13 and 14. Built by a build agent from 52db182 (the brief:
`docs/modules/inlined-sends.md`, "Part 1a: the protocol"; as built and
the main session's check in the same file). Verified by the main session
while the owner was away, under a rule written before the agent started
(`~/kajo-scratch/inlining/v1/part1a/verify/rule.txt`). The final code
commit is ca9d9ec; the core tier ran on b95b63a, whose later commits
change one doc file. No inlined code exists yet: this part is the
bookkeeping that makes inlined code safe to throw away.

## What is not met, said first

- **One bar item failed: `st-closures` at 1 worker reads 2 percent
  slower** (1.021, 1.025 and 1.021 in three A/B runs, the tier's own
  among them; the kasm `closures` 1.013), at equal instructions, with
  `interpret` and every checked function on the closure path the same.
  The agent's bisect names f485685, which moved three counters from the
  worker to the VM's counters and touches nothing on the closure path;
  three causes are ruled out by arms (the main loop's address, the
  worker's size, the counters' array). Recorded as the layout's, as
  decisions 105 and 106 found it; the mechanism is not shown, and the
  product's plain build was not measured.
- **Found by the main session's reading, not shown by a test and not
  fixed: the rule "no worker runs unbound code past a stop" holds at
  polls only.** A poll after a stop leaves when the frame's line is
  empty or any group was unbound since the worker last looked. Every
  other wrapper (a primitive, a special send, an instruction the VM
  runs, an overflow, `doesNotUnderstand:`) returns through
  `nativeContinue`, which goes on inline in the code the worker is
  already in whenever the line names a group, the old one or a new one.
  So a worker parked inside such a wrapper while a stop unbinds its
  method for a dependency, with the method published again before the
  wrapper returns, goes on in the old code. Without the second
  publication it leaves, as it should. With no inlined code the old code
  is still right code; what can go wrong today is only through the test
  seam (a baked resume index into a retired unit's range, which holds
  the trap). With inlined code it is the stale inlined body. The model
  does not show it: its wrapper is a poll, and it resumes through the
  group the line names.
- **Step 0's loop that started interpreted is not reproduced.** The new
  test holds the compile thread and shows the hand-over working, 6 of 6;
  it passes on the start too. What stopped decision 107's loaded runs is
  not established.
- **`strip -S` of the lowering's archive is dropped**: a generated app's
  Mac Debug build failed to link the stripped archive (duplicate Rust
  symbols). The checkout stays 68 MiB.
- **A dead dependency's entry was never seen taken by another method**
  (5000 decoys, none landed): the test shows the entry freed and named
  by no group.
- **The weekly run of 2026-12-14 on b95b63a read `failed=1 (tsan)`**, on
  two tests the diff does not reach, read and not counted:
  `DelayEndTests.aDelayPendingWhenTheVMEndsDoesNotTouchIt` (a 2 s Delay
  fired before a slow test thread ended the VM) and
  `AppServingTests.aDevelopmentBuildServesAtLaunchWithItsStoresToken` (no
  reply to an `evaluate` in 60 s, the third no-reply of a serving target
  in three modules). The tier's own sanitizer gate passed both.
- **The weekly run measured no device.** Its log says "devices: none
  attached": the phone and the iPad read "available (paired)" where the
  script asks for "connected". Its summary does not say so. Three hours
  later the tier's iPhone matrix ran. Found by the main session.
- The side table is a Swift dictionary of arrays, where the brief said a
  raw table with no allocation under a stop; a stop that finds a
  dependency gone allocates. A forward scans every group's dependencies
  for each forwarded object (nothing while no group has any).
- The agent changed two existing tests so that they turn the new leave
  off (the native-loop retirement test's broken variant, one seeded
  scenario), and the random suite with dependencies leaves `perturbed`
  out and asserts sends, not returns, under `stopEveryPoll`.

## Built

- **Step 0**: `continue_cold` tests the group for 0 and leaves through
  VT_POLL_JUMP with bit 62 of the pc set (on the start, with the hook
  alone, the test process died of signal 11); the records' offsets in
  one fixture both sides read (`lower/record-offsets.txt`; `lower-test`
  23 of 23); the host's own save takes its own image by a token (on the
  start the host wrote another Process's image); the long byte
  primitives count chunks and their test waits on progress; a
  `session.open` with no answer says where the target stood (the
  server's counts, each live Process with its frames; a running Process
  shows none), and a stopped Process holds no lock the answer takes, by
  a reading; `dist.sh checkout` works under a path with a space.
- **The model first** (51ab50c): a group that names a second method,
  four configurations of 245 890 to 684 600 states, the rules
  `pollRechecksAfterStop`, `depForwardUnbinds`, `depDeathUnbinds` and
  `publishChecksDeps`, each off finding claim 3; `just model-check` 93
  tests.
- **The code** (`Sources/KajoVM/Native/NativeDeps.swift`): a bound
  group's dependencies with their hashes, written with the line; the
  stop that finds one dead or forwards one unbinds the group; a
  publication reads each dependency's weak slot again and drops the
  request when it changed; the two polls leave after a stop; the
  verifier's rows; a test seam (`VM.declareNativeDependencies`); six
  counters on the run line.
- **Tests**: `DependencyTests` (6 tests, 12 cases) with four broken
  variants as switches, the random programs with dependencies (50
  groups a configuration, all 50 unbound while the programs ran), four
  seeded variants (200, 200, 200 and 150 hits of 200).

## The main session's check

- The model: `just model-check` on the final code, 93 tests, rc 0; each
  rule's test read for the claim it must find.
- The disassembly diff, run again on ca9d9ec: 411 functions, 402 the
  same, `interpret` among them; the 9 that differ are the agent's 9
  (the two polls, the three store halves and their thunks,
  `Interpreter.init`).
- The new suites, once, debug: 16 tests and the save test pass; each
  broken variant seen in the run's own lines (the verifier's message
  for the two kept groups and for the publication, 66 and 56 polls
  ignored with the worker still inside).
- The tier from its files: `failed=0` in 10 121 s on b95b63a, every
  gate `leftover=0`, no THIN or PAST row, 674, 10, 2, 251 and 42 tests;
  the A/B's table against the control's row by row (only `st-closures`
  at 1 worker is outside); the matrices' bar columns as the last
  tier's (the oracle's ring rows miss 6 to 10 frames on the Mac and 1
  to 4 on the iPhone, one iPhone `mainload` row under `stw` misses 3).
- Step 0's failing runs read from their files; the no-reply line forced
  once by the main session.
- No process left, the tree clean, no secret in a kept file.

## Decided (the main session; the owner may reverse each)

- Recorded with the bar item not met. The 2 percent on `st-closures` is
  taken as the layout's and does not hold part 1b; the row is read
  again in 1b's A/B.
- The gap at the other wrappers is part 1b's first step, the model
  first (the method published a second time after it was unbound for a
  dependency), then a forcing test, then the fix. Recommended fix: a
  method unbound for a dependency is not published again before the
  code epoch has passed, as a retired range is not given out before it;
  no new check in `nativeContinue`, which decision 92 measured as dear.
- Part 1b's step 0 also carries: the weekly run says in its summary's
  first lines when it measured no device, and takes a device the tools
  list as available; the Delay's end test makes its own order; the
  no-reply line for every request of the tests' clients, not only
  `session.open`; an index from a dependency to the groups that name it,
  and the final mark's walk measured with dependencies.
- The loop hand-over is closed as not reproduced; the test stays.
- The checkout's size stays; the lowering built without debug
  information for the distributed archive is an idea, not now.

## Not verified

- The gap above is a reading of `nativeContinue` and of the lowering's
  go-on paths, with no test.
- Why the weekly run's devices read "available (paired)".
- `shell-report.py --bar` counts 7 `hog` rows on the iPhone where the
  file has 6.
- The agent's sanitizer, release, Linux and seeded runs by hand were
  read, not repeated.

## For the owner

Nothing blocks. One question: is 2 percent on one closure kernel, from
where the code lies and not from what it does, acceptable to record and
move on (recommended: yes; it is read again in the next A/B)?

## The owner's answer (2026-12-14)

To the one question above (is 2 percent on one closure kernel, from
where the code lies, acceptable to record and move on): "its fine".
Read as yes. In part 1b's tier the same row read 0.979 at equal
instructions (decision 116).
