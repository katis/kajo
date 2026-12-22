# 132. The resume list's follow-up: a restarted run that called C ends

2026-12-22. Module: `docs/modules/resume-list.md` ("The follow-up: a
restarted run that called C ends", "The follow-up as built" and "The main
session's check of the follow-up"). Built by a build agent from bd0c322b
(commits 71def896, c99ebe10, be63c1e5, 2b1194e4, 3fb2be76, and 8eda2d2a
which changes two docs only), verified by the main session with a reading,
the tiers' logs, programs of its own and a disassembly diff of its own
while the owner was away.

Decision 131 found, by the main session's program, that a saved image
started again with `kajo run` that calls C never exits, and read that a
resume is not counted when a hook terminates the resuming Process. This
follow-up fixes both and tried one more lever on check time.

## What is not met, first

- **The core tier read `failed=1`** (`check-tier done core failed=1
  14282s` on 3fb2be76) and was not run again. The one failure is in
  `swift-test-load`'s tools phase:
  `ProjectDirectoryTests.eachTargetWritesOnlyIntoItsOwnDirectory`, at its
  last expectation (no `line` event that names `C.class.st`), after
  0.028 s. The test makes no VM: a `ClientHost` talks to three fake
  targets over Unix sockets. The follow-up's product change is two files
  of `KajoVM` that the test never calls, so the diff cannot reach it; that
  is the main session's reading and the stronger evidence. The agent's
  count (0 of 20 alone on each commit beside twelve loops) says little:
  alone the test takes 0.015 s. Decisions 56 and 83 named the same test as
  thin. The cause is not established. Read: the host's reader ends at any
  read error and reports the connection lost, and the fake target closes
  its socket right after it writes its one reply, so a reply lost at the
  close would read exactly so; not forced.
- **The calling-C suites in a test shard of their own did not pass their
  clause and are taken back** (3fb2be76; the two scripts are bd0c322b's
  again). `tsan-load` by hand beside twelve loops took 5405 s against
  5900 s: 495 s less, where the clause asks at least 600. In a shard of
  its own the calling-C parent took 4655 s and the rest of the compiler
  shard 4022 s. So the suite is long by itself under the sanitizer. The
  brief's premise, the main session's, was wrong: "its bodies are about
  half its span" (decision 130) summed only the tests that print a body
  time, not all 94.
- **The clause's run also failed one test**,
  `CoreWordRuleTests.everyCoreAtomicHasARow`, in both its gates: item 1's
  new `Atomic` had no row in the table. The agent's fault, fixed in
  2b1194e4; the clause run was not repeated, since its time reads no
  either way. The tier ran with the row.
- `pendingRootCount` still counts the calling-C table's roots, so a
  closed shell's report reads `pendingRoots=` one more for each binding it
  resolved. The number decides nothing (it is read for a decision only
  under a broken variant by hand); `Shell.swift` was outside the scope.
- A fresh `kajo run` whose program leaves a Process waiting for good
  still does not end. That is its rule ("only the finalization Process
  waits"), unchanged; a restarted run ends and says `leftWaiting=`.
- The main session's own program needed two changes before it could show
  the fix, both its own shape: its first launch left two Processes
  waiting, and with a member that terminates the resuming Process nothing
  was left to stop its Delay loop or to print. The rule's addendum says so
  and was written before any run.
- The agent's first run of `check-tier-test` failed two checks because a
  process of its own build ran beside it (the weekly script's stand-in
  run refuses when something of Kajo runs); alone it read 283 checks ok,
  on the new layout and on the restored scripts.
- In the tier's A/B the main loop lies at 32 mod 64 where the start's lay
  at 0, with the same code; every 1-worker row is within 1 percent and the
  8-worker rows spread from 0.948 to 1.087 at equal instructions, the
  known pattern. Nothing pins the loop (decision 106).

## What was built

- **Item 1** (71def896). `ForeignState.tableRoots`
  (`Sources/KajoVM/Foreign/ForeignCall.swift`), an `Atomic<Int>`: the
  pending roots the calling-C table holds for its resolved bindings. It is
  added to (seq_cst) right after `foreignResolve` registers a binding's
  root and taken down right before the new `giveBackRoot` unregisters one
  (the loser of two resolutions, an entry replaced). `VM.isQuiescent`
  (`Workers/VM.swift`) reads it under the pending lock and subtracts it.
  An addition follows its registration and a subtraction precedes its
  unregistration, so a reading never subtracts a root the pending count
  lacks; it can subtract one too few for a moment, which reads "not
  quiescent", and the host asks again. The roots themselves stay; nothing
  on a call's path changed; no hot-path struct grew.
- **Item 2** (c99ebe10). `Smalltalk class>>resumeAfterSnapshot` counts
  the resume and wakes the waiters in an `ensure:`. A member that
  terminates the resuming Process ends the list there: the members after
  it are not told, the resume is counted, the waiters go on.
- **Item 3** (be63c1e5, taken back in 3fb2be76): nothing of it is in the
  tree.
- The core words' table has a row for `ForeignState.tableRoots`
  (2b1194e4).

## Tests

- `ResumeRunTests` (`Tests/KajoCompilerTests/ResumeRunTests.swift`, the
  fixture `Fixtures/resume-run/`; serialized; each case interpreted and
  under the hot JIT). It runs the `kajo` beside the test bundle with a
  home and a save folder of its own, saves an image whose class owns C
  memory, starts it again, and asks that the restarted run exits 0 inside
  60 s (300 under the sanitizer), prints the hook's new memory written and
  read, ends `checksum=42` and names its engine. A second test also saves
  a Process waiting on a Semaphore for good: `leftWaiting` reads 2 against
  1.
- On the start with only the test and its fixture added
  (`build/part1/forcing-test-alone.diff`): every restarted run ran into
  its 60 s and was terminated, interpreted and hot. On the head each
  ended in 0.36 to 0.44 s.
- `ResumeListRoundTripTests.aMemberThatTerminatesTheResumeStillLetsTheWaitersGoOn`
  (fixture classes `ResumeMemberTerminator`, `ResumeScenarios
  terminateAndSave`). On the start's kernel: `resumed=false wentOn=false
  counts=#(0 0)`. On the head: resumed, the waiter went on, the member
  after the terminator not told, `counts=#(1 0)`.

## The tiers (on 3fb2be76, the final code commit)

- Core: `failed=1` in 14 282 s. 26 gate lines read `rc=0`, one `rc=1`
  (`swift-test-load`, 864 s, the tools test above), every line
  `leftover=0`. `tsan-load` 5910 s with 0 sanitizer reports. Shards in
  both test gates: 767 tests in 44 suites, 17, 2, 368 in 79 suites (365
  in 78 before: two tests of `ResumeRunTests` and the round trip), 43. No
  margin THIN or PAST. The new tests' waits under the sanitizer: 24.5 to
  51.9 s of 300.
- Smalltalk: `failed=0` in 969 s, 8 gates.
- By hand on c99ebe10, whose `Sources/` and `kernel/` are 3fb2be76's:
  `ios-check`, `apps`, `new-check`, `arc-check` (162 of 162 names),
  `native-cc` (3 773 632 and 3 773 596 bytes under the ceilings), the
  kernel's 298 tests.

## The main session's check (rule written before the agent started)

`~/kajo-scratch/ffi/resume-list/followup/verify/rule.txt`, written
2026-12-22 04:51 with an addendum at 11:56, after the hand-back was read
and before any run of the main session's.

| | what | result |
|---|---|---|
| Y1 | the diff's scope | pass: 12 files, under `Sources/KajoVM/Foreign/`, `Sources/KajoVM/Workers/VM.swift`, `kernel/System/`, `Tests/` and the two docs; `scripts/` byte for byte bd0c322b's; no field in `VMConfig`, `VMState`, `Worker`, `WorkerShared` or `VMTestSwitches` |
| Y2 | item 1 by my programs, the head's release `kajo` | pass: the diagnosis program's six modes each end with rc 0 in at most 1 s, first and restarted launch (mode 4 read 124 before); the restart program's every launch rc 0, interpreted, hot and at `--verify-level all`, with the lines as in decision 131 (waiter read 42 from new memory, old memory a `ForeignError`, the raising member one line, wrong 0) |
| Y3 | the readers and the fix | pass: the agent's list is my grep's (one reader of `isQuiescent` in the product, `Headless.swift:719`; `pendingRootCount` in the shell's close report and in tests); every table root is given back through `giveBackRoot`; the shell's close reads the count for a decision only under its broken variant |
| Y4 | item 2 | pass: with the member that terminates the resuming Process the restarted run exits 0 and its waiter prints count 1, errors 0, told RBuf and RKill and not RAfter, 42 from new memory, interpreted and hot; the forcing test's failing run on the start read |
| Y5 | item 3's clause | reads no, as the agent read it: 5405 s against 5900 s by the two `gates.log` files; 274 and 94 tests add to the compiler shard's 368; 0 sanitizer reports; no margin at 0.8; plain `swift-test` 793 s against 789; one test failed (the missing row). Taken back |
| Y6 | the tier | `failed=1` as said; counts and margins above; the tier's commit is the final code commit; my own disassembly diff, bd0c322b against the head: 509 functions compared, 509 the same, `interpret` among them, the head built once more in a fresh place |
| Y7 | the agent's by-hand runs, its clause run, its count of the tools test | read, not repeated |

## Decided by the main session (the owner may reverse each)

- Recorded and pushed with the tier as it read. The failed test cannot be
  reached by the diff.
- The calling-C suites stay in the compiler shard. No other lever on
  check time is tried now; a module check's sanitizer gate stays about
  98 minutes.
- The tools test that failed gets a forcing reading (a hold in the fake
  target between its reply and its close) as step 0 of the next module
  that owes a Swift tier, and its name goes into that agent's prompt.
- The shell close report's count is left as it is.
- Next is part 4d of calling C, calls on the main thread, which needs a
  facts reader and a brief first.

## For the owner (not blocking)

Still open from decision 131: should other saved Processes be held back
until the restart hooks have run (built and recommended: no).

## Not verified

- Why the tools test lost its line event.
- The clause's run with the table's row fixed.
- The new tests under the loaded sanitizer beyond the clause's run and
  the tier's (two runs, both passed).
- A restarted run that called C on Linux (the test bundle that holds
  `ResumeRunTests` is not built there).
- The agent's by-hand gates (read, not repeated).
