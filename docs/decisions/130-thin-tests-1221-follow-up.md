# 130. The thin tests' follow-up: two tests get their order, and the sanitizer gate's long pole is named

2026-12-21. Brief and record: `docs/modules/thin-tests-1221.md` ("The
follow-up: the two tests the tier failed, and what the serialized
suite's time is made of", "The follow-up as built", "The main session's
check of the follow-up"). Built by a build agent on 7c3fb4e4 (6 commits
to 1b53c1a3; the last change to test code is 014b9e45, the commits after
it are the doc), verified by the main session while the owner was away.
Test code only: nothing under `Sources/`, `scripts/`, `kernel/`,
`tools/` or `lower/` changed. The verification rule was written before
the agent started
(`~/kajo-scratch/thin-tests-1221/followup/verify/rule.txt`).

What it is for: decision 129's tier failed on two tests the module had
not touched. Both now make the order they assert. And decision 129 had
put the weekly run's long sanitizer gates down to the calling-C suites
that run one at a time; this follow-up printed each long test's own
body time and found a different suite.

## What is not met, first

- Neither natural failure was reproduced as itself. Each fix is shown by
  a switch by hand that gives the tier's own failure line on the code
  before the fix; that the tier failed for these causes is inferred from
  the same line, not seen.
- The target-wait test's switch does not fail every run: with the seam
  alone the agent's two runs failed 2 of 2 and the main session's three
  failed 1 of 3. The fixed test passed 5 of 5 under it (2 and 3).
- The watcher's window test is fixed for one way its Process can need
  the scheduler lock inside the window, a time slice that ends. Any
  other step that takes that lock there (a stop's work, an interrupt)
  is not forced and would still make the hook's 10 s wait run out.
- Decision 129 was wrong about where the time goes, and so were two
  sentences of `AGENTS.md` (corrected with this record): "`ForeignAwayEndTests`
  alone 45 to 49 minutes" was the suite's reported span, which counts
  the time its tests wait for a thread of the test process's pool. Its
  six bodies add to 96 s in the run by hand and 200 s in the tier's
  `tsan-load`. The main session wrote the span down as a cost a day
  after quoting the lesson that says not to.
- Nothing is shorter. Nothing was cut and no bound changed; the tier's
  `tsan-load` took 6528 s (6345 s in decision 129's).
- The tier ran on 20fd9698. The commit after it, 1b53c1a3, changes the
  module doc only (read in `git diff --stat`).
- The held-call test's cause is still not known (decision 129).

## What was built

- **The watcher's window test**
  (`ForeignAwayFollowupTests.aCallThatGoesAwayWhileTheWatcherDecidesToSleepIsSeen`).
  The reading: the watcher calls the test's hook with the scheduler lock
  held (`Sources/KajoVM/Workers/Spares.swift:257`, `:264`, `:274`), and
  the hook waits there up to 10 s for the test's Process to be in its
  long C call. Going into C takes no scheduler lock while the watcher is
  awake. But a Process whose 5 ms slice ends between the gate's opening
  and the call is preempted at its budget check, and putting it back in
  its queue takes the scheduler lock
  (`Sources/KajoVM/Processes/Scheduling.swift:457`): the hook waits for
  a Process that waits for the hook. The fix: the test's VM has no time
  slice (`foreignShell(... sliceMs: 0)`, a new parameter of the tests'
  helper; a slice of 0 is "never preempted" in `Workers/Run.swift:131`).
  The claim and every `#expect` are unchanged.
- **The target-wait test** (`TargetWaitTests.workAfterIdlingGetsItsTurns`).
  The reading: `DevTarget.run` counts a turn after `vm.runTurn` returns
  (`Sources/KajoDev/Target.swift:127-129`), the work Process reads as
  terminated inside the turn that runs it, and the test read the count
  once at that moment. The fix: the count is read with a bounded wait
  until a turn is counted after the work ended (the margin
  `targetWait.work.<selector>.counted`). The assertion is unchanged.
- **Body times.** `BodyClock` (both `Margins.swift` files) prints
  `kajo-margin name=body.<name> kind=time` when a test's body ends, and
  `body.<name>.<phase>` where a test names its phases. It is in every
  test of `ForeignAwayEndTests` (with phases), every other test under
  `ForeignCSuites` that read over 60 s under the sanitizer in the weekly
  files, the seven random suites decision 129 named and
  `ExitTerminationTests`.

## What the forcing runs showed

| test | switch by hand | before the fix | after the fix |
|---|---|---|---|
| the watcher's window | `KAJO_WINDOW_SPIN=1` (the Process spins longer than a slice after the gate opens) | failed 2 of 2 (the agent, the head with the seam alone) and 1 of 1 (the main session, 7c3fb4e4 with the seam alone): `heldInHook=false`, and in the broken case the ready Process ran | passed 2 of 2 and 3 of 3 |
| the target-wait test | `KAJO_TARGET_WAIT_SPIN=1` (a main-affine spinner keeps the turn going; the wait looks every 0.1 ms) | failed 2 of 2 (the agent) and 1 of 3 (the main session): `RunCounts(turns: 1, emptyTurns: 1, waits: 1)` before and after | passed 2 of 2 and 3 of 3 |

With no switch, beside twelve loops at nice 5: the agent ran the two
tests 20 times, 0 failures, every watcher line `heldInHook=true`. The
main session ran the two whole suites (`ForeignAwayFollowupTests` and
`TargetWaitTests`) 10 times, 0 failures, the loops 12 of 12
alive before and after each run. On 7c3fb4e4 the watcher's test had
failed 2 of 10 the same way (decision 129).

## Where the sanitizer gate's time goes

One run of the compiler shard under ThreadSanitizer beside twelve loops,
by hand (`followup/part3/`): 358 tests passed in 3896 s, no sanitizer
report. The same body lines are in the tier's `tsan-load`, where the
compiler shard took 5770 s beside the other shards.

| what | by hand (shard 3896 s) | the tier's `tsan-load` (shard 5770 s) |
|---|---:|---:|
| `ExitTerminationTests`, its span | 3896 s | 5770 s |
| `ExitTerminationTests`, its 23 bodies added | 3405 s | 3862 s |
| of them `anExitLeftByAReturnInsideAnother...` (9 cases) | 1845 s | 1836 s |
| `aTerminationAtEveryPoll...` (9 cases) | 1013 s | 1473 s |
| `aSecondTermination...` (5 cases) | 547 s | 554 s |
| `ForeignCSuites`, its span | 3566 s | 5390 s |
| `ForeignCSuites`, the bodies that print a time | 1774 s | 2642 s |
| `ForeignAwayEndTests`, its span | 1010 s | 2794 s |
| `ForeignAwayEndTests`, its six bodies added | 96 s | 200 s |

(The main session counted the by-hand column again from the run's own
file and the tier's column from the tier's file; the agent's table is
`followup/part3/table.md`.)

What it says:

- The compiler shard is exactly as long as `ExitTerminationTests`, in
  both runs. That suite is serialized (the `.serialized` trait, since 09abb123, with
  no reason written), so its 23 cases run one after another, and each
  takes 45 to 250 s under the sanitizer (212 s for all of them in the
  plain gate). Each case makes its own image and VM and drives it from
  the test's own thread; the main session found no global they share,
  and nobody has tried the suite unserialized.
- `ForeignCSuites` must be serialized (its suites share the tests' C
  globals). Its bodies are about half its span; the rest is its tests
  waiting for a thread of the pool.
- `ForeignAwayEndTests` is not a cost. Its bodies are making a VM (5 to
  9 s each), two `terminate` sends that each wait their unwinding bound
  (12 s) and bounds the tests hold on purpose.
- In the random shard (3163 s in the tier's `tsan-load`) the seven new
  suites' bodies add to 545 s (`CallingC`, 23 cases) up to 3881 s
  (`Part4`, 14 cases); each JIT suite's longest case is `stopEveryPoll`,
  1095 to 1383 s.

The agent's list of what could be cut, with what each would stop
testing, is in the module doc. Nothing of it is taken.

## The main session's check

Under the rule written first (W1 to W7):

- W1: the diff from 7c3fb4e4 is 17 files under `Tests/` and the module
  doc.
- W2: no line with `#expect` changed in either test. For the watcher's
  test `inHook`, `!ran` in the broken case and `ran` in the other, the
  held and end waits stand; for the target-wait test `after.turns >
  before.turns` stands, read after a bounded wait.
- W3 and W4: its own run (`followup/verify/w3.sh`, `w3/`; PATH's
  toolchain, swift 6.4.2; no loop alive at its start), the table above.
- W5: three rows of the agent's table counted again from the run's
  margin lines (3405 s, 96.2 s, 173.3 s for the Delay test's four
  cases); nothing cut and no bound changed in the diff.
- W6: `check-tier done swift failed=0 8385s` on 20fd9698; every gate
  rc 0 and `leftover=0`; the shards ran 767, 17, 2, 358 and 43 tests in
  both test gates, the counts of decision 129; no sanitizer report; the
  margins table has no THIN and no PAST row. `swift-test-load` by hand
  rc 0 in 872 s.
- W7: the agent's forcing runs, its 20 loaded runs and its sanitizer
  run by hand were read, not repeated.

## Decided by the main session (the owner may reverse each)

- Recorded and pushed. Both tests leave the "thin and named" line of
  decision 129, by forcing runs.
- Decision 129's reading of `ForeignAwayEndTests` is corrected here and
  in `AGENTS.md`.
- Nothing is cut. The first thing tried is `ExitTerminationTests`
  unserialized, which loses no test: it is step 0 of the resume list's
  brief (`docs/modules/resume-list.md`), which owes the same tier, under
  a clause written there before any number (kept if the compiler shard
  under the loaded sanitizer passes and is at least 600 s shorter;
  otherwise taken back).
- The resume list is next (its brief is committed with this record).

## For the owner (not blocking)

Replaces decision 129's question. If `ExitTerminationTests` cannot run
its cases side by side, should a tier's sanitizer gate run it smaller
(the nested-exit test with no second termination, the every-poll tests
on every second or fourth poll), with the whole suite still in the
plain gates of every tier and in the weekly run's sanitizer gates?
Recommended: yes then, and not before the trial. It would take about
20 to 40 minutes off each tier's 2 h 20 min.

## Not verified

- That the tier's two natural failures had these causes.
- Other ways the watcher's Process can need the scheduler lock inside
  the window.
- Why `ExitTerminationTests` was made serialized.
- The agent's sanitizer run by hand and its 20 loaded runs (read, not
  repeated).
- The relocation tests in the weekly run's layout (decision 129; the
  weekly run of 2026-12-28 is the first reading).

## The owner's answer (2026-12-21)

"yes to smaller suite". Read by the main session as yes under the
question's condition: the trial of the suite unserialized came first,
and the smaller size was built only because the trial's clause read no
(decision 131: the compiler shard read 3838 s against 3896, bound by
the calling-C suites as soon as this suite ran side by side). Built
there: under a tier's sanitizer gate the two every-poll tests terminate
at every second poll and the nested-exit test runs with no second
termination; the plain gates of every tier and the weekly run run the
suite whole. It took about 10 minutes off the tier, not the 20 to 40
estimated above: the estimate did not count the second serialized
chain.
