# Three thin tests of 2026-12-21, and what the week's tests cost

Briefed 2026-12-21 by the main session, after decision 128, while the
owner was away. Test code only; no file under `Sources/` changes. Built
by a build agent on 2026-12-21 ("As built", "The main session's check",
`docs/decisions/129-thin-tests-1221.md`); its follow-up is briefed and
built at the end ("The follow-up as built", "The main session's check of
the follow-up", `docs/decisions/130-thin-tests-1221-follow-up.md`).

## What it is

The weekly run of 2026-12-21 failed three gates and the tier of calling
C, part 4c's follow-up one, each on a test that asserts something the
test itself does not make happen. This module gives each test what it
lacks, with a forcing run that fails before and passes after, and reads
from kept files where the weekly run's two extra hours of test time went.

## What is known (decision 128, `~/kajo-scratch/ffi/part4c/followup/thin/`)

1. `oldheapUnderAggressiveRelocationMatchesStopTheWorld` and
   `fragment...` (`Tests/KajoVMTests/Relocation/RelocationKernelTests.swift`,
   `underRelocation`): the kernel is a fixed amount of work, the collector
   must select blocks in two cycles while it runs, and the round is
   repeated up to three times. In a weekly run the test's threads run at
   priority 37, above the load loops (the LaunchAgent is `ProcessType
   Interactive`), the kernel ends in 5 s and the collector reads the
   minimum of 2 cycles in every weekly run of seven; it read 1 after three
   rounds three times on 2026-12-21 and once on 2026-11-08. A tier's run,
   started from a session, reads 4 to 9 cycles loaded and 10 to 24 alone.
   Two counts on 2ec275e and c09d95f failed 0 of 10 each and did not reach
   the weekly's layout.
2. `ForeignAwayTests.aStopDuringAHeldCallReturnsAtOnce` (`holdCall` in
   `Tests/KajoCompilerTests/ForeignAwayTests.swift`): the wait for
   `kt_holding() == 1` ran its 120 s out in `swift-test-load` three times
   in three modules (part 2's `aHeldDirectBuffer...`, part 3's `.install,
   startsRule: true`, the follow-up's `.full, startsRule: true`), each
   under the rule "a stop waits for a call". The last line said the
   Process had terminated with the answer 4000; 4000 is the C global
   `hold_fill_found`, which the case before also set, so the line does not
   say whether this case's call was made, or held and let go.
3. `ForeignAwayFollowupTests.aDelayFiresWhileEveryRunnerIsInC(workers: 1,
   broken: true)`: under the plain sanitizer gate the broken variant
   (`signalsNotWatched`) let the Delay's Process run within its 60 s.
   Decision 126 had `(2, broken)` thin and decision 127 gave the test an
   order; another case is thin.
4. The weekly run's test gates, 2026-12-14 against 2026-12-21: `swift-test`
   590 and 874 s, `swift-test-load` 675 and 939, `tsan` 3892 and 5808,
   `tsan-load` 4047 and 6787, `test-release` 221 and 369. Six parts of
   calling C lie between. The kept outputs are
   `~/kajo-weekly/2026-12-14/bundles/` and `~/kajo-weekly/2026-12-21/bundles/`.

## Starting positions (say where one was wrong)

- Item 1 is a race between the kernel and the collector, and the fix is
  the lesson "a racer that must still be running when something happens
  runs until that thing has happened": the kernel goes on working until
  the test has read two selecting cycles, then ends, with a ceiling on
  the collector's progress and not on a clock. The comparison with the
  stop-the-world oracle must still compare equal work, so the extra work
  is whole rounds whose results are compared round for round, or work
  whose result is not part of the checksum; the agent chooses and says
  why. The repeat of the whole round (three runs) can then go, or stays
  as a net that prints its count as a margin.
- The weekly's layout cannot be made from a session. A slowed marker can:
  `VM.setMarkerSlowdown` and the test switch `markerSlowdown` exist. The
  forcing run is the old test with the marker slowed until it reads one
  cycle (it must fail, by its own assertion), and the new test under the
  same slowdown (it must pass, taking longer).
- Item 2's cause is not known and has not been reproduced in 22 counted
  runs. What can be built is the line that names it next time: counters in
  the tests' C file of entries into a hold and of releases, read at the
  case's start and at the failure, with whether the hold's 600 s ran out;
  and the answer's global reset at the case's start so that a stale 4000
  cannot be read. If a reading of the three kept failures or of the code
  names a cause, it is forced before it is fixed.
- Item 3: with one worker and the spares, a spare that was given the
  ready readers and then finds nothing ready is an idle worker, and an
  idle worker takes outside signals in the broken variant too. This is a
  reading, not shown. The agent reads the case, forces the order that
  lets the broken variant's Delay through, and gives the test the order
  that prevents it; if it cannot be forced in a bounded try, the case's
  line prints what would have said so (the spares started, the workers
  idle when the Delay fell due) and the record says not explained.

## Parts, in order

0. A rule written first for item 1's forcing run and for what counts as
   "forced" in items 2 and 3 (`~/kajo-scratch/thin-tests-1221/rule.txt`,
   with its time). The lessons it was read against are listed at its end.
1. Item 1: the forcing run on the starting commit; the fix; the forcing
   run again; both tests five times alone and five times beside twelve
   loops, plain and under the sanitizer.
2. Item 2: the counters and the line; the reading of the three failures.
3. Item 3: the reading, the forcing, the order or the line.
4. Item 4, from kept files only: a table of the suites and tests whose
   time grew most between the two weekly runs in each of the five gates,
   with the part of calling C each belongs to, and what could be sized
   for a tier or the weekly run without losing a claim. Nothing is cut in
   this module.

## Tests

The three tests as fixed; the forcing runs kept as by-hand switches where
they cannot live in the suite. Margins: each new wait prints one; the
relocation round prints the cycles it saw and the rounds it took.

## The bar

- No assertion is weakened: two selecting cycles, the oracle's checksum,
  the verifiers.
- The relocation tests pass with the marker slowed to where the old ones
  fail, and take no longer than before when it is not slowed (their time
  in the plain gate within a fifth).
- No file under `Sources/` changes. If a seam is needed that is not
  there, stop and say so in the hand-back.
- The Swift tier on the final commit (`just check`), with its margins
  table read.

## Not in this module

The cause of item 2 if the line does not name it; cutting or sizing any
test (item 4 reports); the resume list; part 4d.

## Deliverables

The tests; "As built" in this file with what is not met first; the
forcing runs' outputs and the table under `~/kajo-scratch/thin-tests-1221/`;
`gates.log` of the tier quoted.

## Open questions (build the recommended option)

- Does the three-run repeat of the relocation round stay? Recommended:
  it goes if the driven form makes it dead code; otherwise it prints its
  count as a margin.
- Does item 1's driven kernel also run in `test-release` at full size?
  Recommended: yes, the same test.

## As built

Built 2026-12-21 by a build agent from c0ccea5d. Test code only: the
files changed are `Tests/KajoVMTests/Relocation/RelocationKernelTests.swift`,
`Tests/ForeignTestFunctions/functions.c` and its header,
`Tests/KajoCompilerTests/ForeignAwayTests.swift`, `ForeignDirectTests.swift`
and `ForeignAwayFollowupTests.swift`. The rule was written first
(`~/kajo-scratch/thin-tests-1221/rule.txt`, 12:58:15, its hash in
`rule-time.txt`). Toolchain: swiftly's swift.org 6.4.2, first on PATH.

### What is not met, first

- The Swift tier read `failed=1` in 8131 s on 99f9cc86 (the final code
  commit aa9bb56a; the commits after it are this doc): `swift-test` failed
  two tests that the module did not change,
  `TargetWaitTests.workAfterIdlingGetsItsTurns` and
  `ForeignAwayFollowupTests.aCallThatGoesAwayWhileTheWatcherDecidesToSleepIsSeen(broken:
  false)`. Counted under a clause written first (`check/clause.txt`), 10
  runs a commit beside twelve loops: the first 0 of 10 on each commit; the
  second failed 3 of 10 on c0ccea5d and 2 of 10 on the head (either case,
  `heldInHook=false` or the broken case's ready Process run). Not the
  module's, and a thin test of its own that no earlier record names; not
  run again.
- Item 2's cause is not known. No reading of the three kept failures or
  of the code named one, so nothing was forced but the line: the failure
  by hand (`KAJO_HOLD_RELEASE_EARLY=1`) shows that the new line tells a
  call made and released from a call never made, and nothing more.
- Item 3's over-started spare is read from one weekly line
  (`sparesStarted=2` against 1 in every passing broken line) and the
  forcing run makes an idle spare another way (a short Process while every
  runner is in C), not by a slow spare start. Why the watcher started a
  second spare in the weekly run is not shown; the test now settles any
  idle or starting runner before the Delay falls due, whatever its cause.
- The weekly run's layout (test threads above the load loops) cannot be
  made from a session; item 1's forcing is a slowed marker, as the brief
  proposed, not the layout itself.

### Item 1: the relocation kernels run whole rounds

`underRelocation` keeps one relocating runtime and runs the kernel on it
round after round (`kernelRound`) until the collector has selected blocks
in two cycles. Each round is `run: i of: 4` again: each worker builds its
own state from its seed, so each round is the oracle's work again and its
checksum is compared with the oracle's, round for round; each round's
cycle is let finish (the old `finishCycle` wait). A round that begins no
marking cycle fails the test (the collector made no progress); eight
rounds is the ceiling. The test prints `<name> under relocation: rounds=
selected= planned= cycles= completed= slowdown= s= sums=` and the margin
`relocation.<name>.rounds` (kind ceiling, unit rounds). The three-run
repeat on new runtimes is gone (the driven form made it dead code: the
brief's first open question, recommended option). No assertion changed:
two selecting cycles, the verifier runs at least the selecting cycles, the
oracle's checksum, `missed`, verifier failures, parks while relocating,
hazards taken for fragment. `test-release` runs the same test at full size
(the brief's second open question, recommended option).

The forcing switch is `KAJO_RELOC_MARKER_SLOWDOWN=<n>` (by hand): the
relocating runtime's marker is slowed n times, and while a round's cycle
finishes it runs at its speed and is slowed again for the next round (a
slowdown in CPU under the idle wait's wall clock would decide the wait).
The seam alone on the start is `~/kajo-scratch/thin-tests-1221/part1/seam-only.diff`.
By the rule (F1.2), 64 is the smallest of 4 to 64 at which the start fails
2 of 2: at 16 it read 3 selecting cycles, at 32 exactly 2 in 2 runs, at 64
one in each of three runs. In `part1/`:

| run | oldheap | fragment |
|---|---|---|
| start, slowdown 64 | failed 2 of 2, 1 cycle in each of 3 runs | failed 2 of 2, 1 cycle in each of 3 runs |
| head, slowdown 64 | passed 2 of 2, 2 rounds, 12.4 s | passed 2 of 2, 2 rounds, 19.2 and 20.6 s |
| head, slowdown 256 | passed, 2 rounds, 27.3 s | - |

Unslowed, alone, plain debug, interleaved with the start's build
(`runs/counts-plain/`): oldheap median 33.9 s on the head against 34.2 s
on the start, fragment 35.0 against 35.2 (five each; one run of each side
read 11 to 13 s for both tests, cause not read). Every head run took one round (12 to 24
cycles selected alone, 7 to 17 loaded).

### Item 2: the held call's line

The tests' C file counts its holds since the last reset: entered
(`kt_hold`, and `kt_hold_fill` with a hold), left by a release, left by
the 600 s bound, and `kt_release` calls; and the holds inside now
(`kt_holds_inside`, not reset). `kt_hold_counts_reset` and
`kt_hold_fill_reset` (the found counts and the pointer back to 0) run where
a case starts: in `holdCall` (`holdCaseStart`), and in the held direct
buffer test, the part 2 failure. The globals' users are all under
`ForeignCSuites`. When the wait for a hold runs out, the line prints the
Process, its answer, the call each worker is in, and `HoldCounts` as they
stood at the failure and before the case's reset, for example (the head
with `KAJO_HOLD_RELEASE_EARLY=1`, `part2/head-release-early-1.txt`):

    the call was not held within 120.0 s (the Process: terminated, answer Optional(7), the call worker 1 is in none, worker 2 none; holds since the case's start: entered=1 leftByRelease=1 leftByBound=0 releasesAsked=60838 inside=0 holding=0 fillFound=0 fillFoundAfter=0; before its reset: entered=0 ...)

On the start with the switch alone (`part2/seam-only.diff`) the line read
"terminated, answer Optional(7)" and nothing more, 2 cases of 2.

The reading of the three failures (`buffers/check-2`, `leave-vm/check-4`,
`ffi/part4c/followup/check`, each `swift-test-load.compiler.txt`): each is
the loaded plain gate's compiler shard, each under the rule "a stop waits
for a call", and in each the failure is printed within the 120 s that
follow the end of `WholeKernelTestRunTests` (the shard's longest test, a
kernel test run in a serving target in the same process). That kernel run
calls no function of the tests' C file (ErrnoProbe binds `close`, ForeignTest
LibZ), and every user of `kt_release` is under the serialized
`ForeignCSuites`; so the only shared thing found is load. The C code
cannot leave a hold but by `released` or its 600 s, and `kt_hold_fill`
sets `released` to 0 itself; the answer 4000 could be this case's or the
case before's. Not explained; the line is the deliverable.

### Item 3: the Delay test settles its runners

The reading: the weekly's failing `(1, broken)` line read `sparesStarted=2`
where the seven passing broken lines of the same weekly run (its four
test gates) read 1. An idle
runner takes an outside signal in the broken variant too; a second spare
started beside the one the second reader needed is such a runner.

Forced with `KAJO_FOLLOWUP_IDLE_SPARE=1` (by hand): once the readers are in
C a short Process is spawned, a spare is started for it and stands idle
(`idleWorkers=1`) when the Delay falls due. The start with the switch alone
(`part3/seam-only.diff`) failed both broken cases (workers 1 and 2) in 2 runs
of 2 ("with outside signals not watched the Delay's Process ran").

The order the test now makes: once the readers are in C, while some runner
is idle or the runners (background workers and every spare started) are
not all in C, an idle runner is given a reader of its own (`FT pipeRead`)
and a starting spare is waited for, bounded at `awayBound` and eight extra
readers (margin `foreign.followup.delay.settle`). The Delay's Process
counts in C before it writes, so `met` says that Process ran. A round whose
Delay fired before the runners were settled, or that could not settle, is
void and is made again on a new VM with the Delay twice as long, at most
four rounds (margin `foreign.followup.delay.rounds.<workers>.<broken>`,
kind ceiling); a fourth void round fails. The test writes a byte for each
extra reader, and the Delay's bytes when it did not run. The line prints
the round, the Delay's length, void, met, the extra readers and the state
at the settle (Delays fired, idle runners, spares started, readers in C).
The head with the switch passed 2 runs of 2 (one extra reader each case,
broken cases `met=false`, unbroken `met=true`); plain, 0 extra readers.

### Item 4: where the weekly run's test time went

From kept files only (`~/kajo-weekly/2026-12-14/` and `2026-12-21/`); the
table is `~/kajo-scratch/thin-tests-1221/part4/table.md`, made by
`scripts/item4.py`. Nothing was cut. A shard's time is its `Test run`
line, a process's wall clock; a test's or a suite's reported time includes
its waits for a thread of the shard's pool, so in the shards that run
tests side by side (the random programs above all) every test reads about
the shard's length and per-test growth there says nothing. The five
largest growths, by shard:

| gate | shard | 12-14 | 12-21 | growth |
|---|---|---:|---:|---:|
| tsan-load | compiler | 251 tests, 3386 s | 358 tests, 6116 s | +2729 s |
| tsan | compiler | 251 tests, 3356 s | 358 tests, 5216 s | +1859 s |
| tsan-load | random | 10 tests, 2349 s | 17 tests, 3387 s | +1037 s |
| tsan | random | 10 tests, 1991 s | 17 tests, 2941 s | +950 s |
| tsan-load | vm | 674 tests, 2768 s | 767 tests, 3556 s | +788 s |

In the plain gates the random shard (+263 to +265 s) and the compiler
shard (+238 to +248 s) grew alike; in `test-release` the one process grew
from 86 to 214 s.

- The compiler shard is the sanitizer gates' long pole now. It gained 107
  tests, of calling C (parts 1 to 4c's follow-up) and the JIT's main-thread
  suites. The serialized parent `ForeignCSuites` (eighteen suites one after
  another, because they share the tests' C globals) spans 5100 s under
  `tsan` and 5279 s under `tsan-load`; its largest child is
  `ForeignAwayEndTests` (2683 and 2937 s; 286 s plain; part 3), whose
  `terminateTwiceWhileCHolds` reads 118 s plain and 1119 s under `tsan`
  (reported times; the suite starts early in the shard and its first test
  may wait for a thread, so the split inside it is not known), then
  `ForeignParallelTests` (450 s under `tsan`), `ForeignAwayFollowupTests`
  and `ForeignAwayTests`. `ExitTerminationTests` (part 2's step 0, a
  Process terminated at every poll of each exit) reads the shard's whole
  length (its first test starts first), so its own time is not known from
  these files.
- The random shard gained seven parameterized suites: five of the JIT
  (inlining, inlining with a replacing thread, special sends, parts 3 and
  4) and two of calling C (`randomProgramsAgreeWithTheirModelCallingC` and
  its hot JIT form, part 3).
- The VM shard gained 93 tests, most of them the JIT's (special forms and
  sends, primitive, exec and allocation forms, blocks with their method).

What could be sized without losing a claim (a row of `sizedTests`, whole in
the plain gates and in the weekly sanitizer gates, smaller in a tier's
sanitizer gate): `ForeignAwayEndTests`' held-call cases once their own
times are read (a test that prints its body's time first), the seven
new random suites' seed counts under the sanitizer, and
`ExitTerminationTests`' polls under the sanitizer. None of these is a
weekly saving unless the weekly sizes them too, and the weekly runs every
test at full size by its rule; the weekly's growth is the price of the
week's claims. Nothing is proposed for the plain gates.

### The counts before the tier

The changed tests (both relocation kernel tests; `aStopDuringAHeldCallReturnsAtOnce`,
10 cases; `workMadeReadyBesideAHeldFastCallGetsARunner`, 2; the held
direct buffer test; `aDelayFiresWhileEveryRunnerIsInC`, 4 cases, broken
ones included), in one filtered `swift test` a run, five times alone and
five beside twelve `gtimeout 1500 yes` loops (started by the script at nice
5, killed by pid, 0 alive after each kill), alternating
(`~/kajo-scratch/thin-tests-1221/runs/counts-plain/`, `counts-tsan/`,
`scripts/counts.sh`, `scripts/summarize.py`). Every run passed: 10 of 10
plain and 10 of 10 under ThreadSanitizer, no sanitizer report. Every
relocation run took one round (selected cycles: plain 12 to 24 alone and 7
to 17 loaded; under the sanitizer 4 for oldheap and 8 to 11 for fragment);
every Delay round was the first (none void, 0 extra readers). Times
(reported, medians of five): under the sanitizer oldheap 58.1 s alone and
101.2 s loaded, fragment 135.3 and 232.9 s, the Delay test 163 to 171 s,
the held-call stops 48 to 72 s.

### The gates

The Swift tier on 99f9cc86 (`just check c0ccea5d`, started detached into
`~/kajo-scratch/thin-tests-1221/check/`, toolchain swiftly's 6.4.2, Xcode
27.3/27C47): `clean-build` 21 s, `swift-test` rc=1 719 s, `tsan-load` rc=0
6345 s (no sanitizer report; the compiler shard 358 tests in 5583 s),
`kernel-test` 138 s, `jit-default` 140 s, `linux` 186 s, `apps` 171 s,
`new-check` 411 s; the last line `check-tier done swift failed=1 8131s`.
Its margins table has no THIN or PAST row; the new margins read
`relocation.<name>.rounds` 1 of 8, `foreign.followup.delay.rounds.*` 1 of 4,
`foreign.followup.delay.settle` 0.000 s.

By hand after the tier, through `gates-lib.sh`'s own definitions
(`scripts/byhand.sh`, into `check-byhand/`): `swift-test-load` rc=0 909 s,
`test-release` rc=0 468 s (the relocation tests at full size: one round,
34 and 7 selecting cycles), the Linux gate's `build vm-tests` rc=0 882 s
(785 tests, 0 failed, 0 sanitizer reports).

`swift-test`'s two failures, read: `workAfterIdlingGetsItsTurns` got its
answers and counted no turn between its two readings (`RunCounts(turns: 1,
emptyTurns: 1, waits: 1)` both times), so the work ran in a turn already
counted before the test read its baseline, an order the test does not
make; `aCallThatGoesAwayWhileTheWatcherDecidesToSleepIsSeen` holds the
scheduler lock in its hook for up to 10 s waiting for the long call, and
its line said `fired=2 heldInHook=false`: the call was not entered while
the hook held the lock. Both are said and not fixed here (the brief's
scope is three tests).

### Deviations

- Item 1's extra work is whole rounds on the same runtime, not a kernel
  that goes on until two cycles: each round's checksum is compared with the
  oracle's, so the oracle's comparison holds round for round with no
  change to the kernels.
- Item 3's settle and void rounds were not in the brief; the brief's
  starting position (an idle runner) was right and is made impossible by
  the test's order, not only printed.
- The counts ran the changed tests in one filtered process, not in the
  shards' layout.

## The main session's check

2026-12-21, by the rule written before the agent started
(`~/kajo-scratch/thin-tests-1221/verify/rule.txt`). The record is
`docs/decisions/129-thin-tests-1221.md`; what follows is what was run and
where it is, under `~/kajo-scratch/thin-tests-1221/verify/`.

- The diff from c0ccea5d to e5082952 touches six files under `Tests/`
  and this doc; the commits after aa9bb56a change this doc only.
- Each assertion the brief named is still there, read in the diff: two
  selecting cycles with the verifier runs, the oracle's checksum (at
  every round now), no verifier failure, the Delay test's `!met` and
  `met`, `kt_holding() == 1`.
- Item 1 by a run of the main session's own (`v3.sh`, `v3/`; a clone of
  c0ccea5d with `part1/seam-only.diff`, removed after): the start with
  the marker slowed 64 times failed both tests by their own assertion,
  1 run each, one selecting cycle in each of the three runs; the head
  under the same switch passed 3 runs of 3 for each test, in 2 rounds;
  with no switch, each test alone 5 times a commit, 0 of 10 failed on
  each commit, one round and 10 to 29 selecting cycles on the head, 10
  to 12 s an invocation on both.
- Items 2 and 3 read in the agent's files (`part2/`, `part3/`); the two
  failed tests of the tier counted again from `check/clause/` (3 of 10
  on the start, 2 of 10 on the head; the target-wait test 0 of 10 on
  each).
- Item 4: three rows counted again from the weekly runs' bundles, and
  `ForeignCSuites` (5100 s in `tsan`, 5279 s in `tsan-load`) with
  `ForeignAwayEndTests` (2683 and 2937 s) read there.
- The tier's `gates.log`, its shards' test counts (767, 17, 2, 358, 43),
  no sanitizer report, the margins table (no THIN, no PAST; the new
  margins at 1 round of 8 and 1 round of 4).

Not repeated: the agent's counts before the tier, its `swift-test-load`,
`test-release` and Linux VM tests by hand.

Decided: recorded and pushed with the tier as it read (`failed=1` on two
tests the module did not change); those two tests and what the
serialized suite's sanitizer time is made of are this module's follow-up
(below).

## The follow-up: the two tests the tier failed, and what the serialized suite's time is made of

Briefed 2026-12-21 by the main session after decision 129, while the
owner was away. Test code only, as the module: a change under `Sources/`
is a stop and a hand-back.

What is known (decision 129, `~/kajo-scratch/thin-tests-1221/check/`):

- `ForeignAwayFollowupTests.aCallThatGoesAwayWhileTheWatcherDecidesToSleepIsSeen`
  failed the module's `swift-test` (`heldInHook=false`) and, counted
  beside twelve loops, 3 of 10 on c0ccea5d and 2 of 10 on the head, in
  either case (`broken: false` with `inHook` false; `broken: true` with
  `inHook` false and the ready Process run). The agent's reading: the
  hook `watcherBeforeSleep` runs with the scheduler lock held and waits
  up to 10 s for the long call to be in C, and the Process that is to
  make the call can need that lock first.
- `TargetWaitTests.workAfterIdlingGetsItsTurns` failed once ("no turn
  ran the work", `RunCounts(turns: 1, emptyTurns: 1, waits: 1)` twice)
  and 0 of 20 counted. The agent's reading: the baseline is read after a
  turn that may already have run the work.
- `ForeignCSuites`, serialized, takes 5100 s of a weekly run's `tsan`
  and 5279 s of its `tsan-load`; `ForeignAwayEndTests` alone 2683 and
  2937 s. Nobody has read what those 45 minutes are made of.

Parts, in order:

1. The watcher's window test. First say, from the code, which lock the
   hook holds and which step of the Process needs it (a file and a line
   for each), and force the failure on the head with a switch by hand
   (a test-only delay at that step): the test must fail by its own
   assertion, 2 of 2. Then make the order. The test's claim stays: the
   long call goes away after the watcher's look and before its sleep,
   and with the second look left out the ready Process does not run.
   The hook may wait without anything the Process needs, or the window
   may be shaped another way; a round in which the call could not be
   made inside the window may be void and made again (bounded, the
   rounds a margin) only if no order can be made, and the doc says why.
   Both cases (`broken: false` and `true`) are counted after: 20 runs
   beside twelve loops, 0 failures, and under the forcing switch 2 of 2
   passes.
2. The target-wait test. The same: the reading with file and line, the
   failure forced on the head by hand, then the order (the baseline read
   before the work can have run, or the assertion on what the work
   itself counted). `TargetWaitTests`' claim stays: work that arrives
   after the target went idle gets its turns.
3. What `ForeignCSuites`' sanitizer time is made of. Each test of
   `ForeignAwayEndTests`, and every other test under `ForeignCSuites`
   that takes more than 60 s under the sanitizer in the weekly files,
   prints its body's own time as a margin of kind time; and the seven
   random suites decision 129 names and `ExitTerminationTests` print
   theirs. Then a table from one loaded sanitizer run of the compiler
   shard by hand: each such test's body time, and for
   `ForeignAwayEndTests` what the time is spent in (waits for a bound
   that must run out, joins, a broken case that waits its whole bound).
   Nothing is cut and no bound is changed in this part; what could be
   cut, and what it would stop testing, is a list in the doc for the
   main session.

The bar: no assertion weakened (each `#expect` of the two tests is still
there, by grep); no file under `Sources/`, `scripts/`, `kernel/`,
`tools/` or `lower/` changes; the Swift tier on the final commit through
`just check` into `~/kajo-scratch/thin-tests-1221/followup/check`, and
`swift-test-load` by hand after it; a failure of a test this follow-up
changed is the follow-up's until counted otherwise; a failure of another
test is counted on both commits under a clause written first, read for
its cause, and said.

Deliverables: "The follow-up as built" in this doc, what is not met
first; the forcing switches named; the table of part 3; the counts.

## The follow-up as built

Built 2026-12-21 by a build agent from 7c3fb4e4. Test code only (no file
under `Sources/`, `scripts/`, `kernel/`, `tools/` or `lower/`). The rule
was written first (`~/kajo-scratch/thin-tests-1221/followup/rule.txt`,
19:00:15, its hash in `rule-time.txt`).

### What is not met, first

- Neither natural failure was reproduced as itself. Each fix is shown by a
  forcing switch that gives the tier's own line (part 1: `inHook` false, and
  in the broken case the ready Process ran; part 2: `RunCounts(turns: 1,
  emptyTurns: 1, waits: 1)` twice); that the tier's failures had these
  causes is inferred from the same line, not seen.
- Part 1's fix takes away one way the Process can need the scheduler lock
  inside the window (a preemption). Any other step that takes the lock
  there (a stop whose work takes it, an interrupt) is not forced and would
  still make the hook's 10 s run out.
- Part 3's run is the compiler shard only. The seven random suites print
  their body times from now on, but no run of this follow-up read them by
  hand; the tier's `tsan-load` has them (below).
- The counts' `ps -o pid,nice` lists the `gtimeout` around each loop
  (nice 0); the `yes` under it ran at nice 5, read once with `ps -axo`
  (`part3/yes-nice.txt`), not printed by the count's own script.

### Part 1: the watcher's window

The lock and the step: `watcherLoop` takes the scheduler lock
(`Sources/KajoVM/Workers/Spares.swift:257`) and calls the hook
`watcherBeforeSleep` under it (`:264`, `:274`); the test's hook waits there
up to 10 s for the long call to be in C. The way to C takes no scheduler
lock while the watcher is awake (`awayBegin` and `awayRunner` in
`Workers/Safepoint.swift`), but a Process whose 5 ms slice ran out between
the gate's opening and `FT hold` is preempted at its budget check
(`Workers/Poll.swift`, `requeueCurrent`), and `requeueCurrent` takes the
scheduler lock (`Processes/Scheduling.swift:457`): the call is never made
inside the window.

Forced with `KAJO_WINDOW_SPIN=1` (by hand; the Process spins in Kajo code
after the gate opens, longer than a slice; the seam alone is
`followup/part1/seam-only.diff`): the head failed by its own assertion 2 of
2, both cases, `heldInHook=false`, and in the broken case the ready Process
ran.

The order: the test's VM has no time slice (`foreignShell(..., sliceMs:
0)`, a new parameter), so nothing preempts the Process on that path; the
reason is written at the test. The claim is unchanged. Under the switch
2 of 2 pass; plain, 20 runs beside twelve loops (`followup/runs/count20/`),
20 of 20 pass, every line `heldInHook=true`, the broken case
`ranWhileHeld=false` and the plain case `ranWhileHeld=true`.

### Part 2: the target-wait test

`DevTarget.run` counts a turn after `vm.runTurn` returns
(`Sources/KajoDev/Target.swift:127-129`); the work Process reads terminated
inside the turn that runs it, and the test read the count once at that
moment. Forced with `KAJO_TARGET_WAIT_SPIN=1` (by hand; a main-affine
spinner after each work Process keeps that turn going for its budget, and
the wait looks every 0.1 ms; the seam alone is `followup/part2/seam-only.diff`):
the head failed 2 of 2 with the tier's own line. The fix reads the count
with a wait (until a turn is counted after the work, bounded by the test's
quiet bound; margin `targetWait.work.<selector>.counted`); the assertion
is unchanged. Under the switch 2 of 2 pass; plain, the same 20 runs beside
twelve loops, 20 of 20 pass.

No `#expect` of either test changed (`git diff 7c3fb4e4` has no line with
`#expect`).

### Part 3: what the serialized suite's time is made of

`BodyClock` (both `Margins.swift` files) prints `body.<name>`, kind time,
when a test's body ends, and `body.<name>.<phase>` where a test names its
phases. It is in every test of `ForeignAwayEndTests` (with phases), every
other test under `ForeignCSuites` that read over 60 s under the sanitizer
in the weekly files, the seven random suites decision 129 names and
`ExitTerminationTests`. No bound changed and nothing is cut.

One run of the compiler shard under ThreadSanitizer beside twelve loops,
by hand (`followup/part3/`, `run-shard.sh`; the command line in
`command.txt`: `swift test --skip-build --ignore-lock --sanitize=thread
--scratch-path .build/tsan-followup --filter KajoCompilerTests --skip
'ToolsTests|PhoneTransportTests|ProjectDirectoryTests|DebuggerProtocolTests|DevelopmentAnswersTests'`):
358 tests passed in 3896 s, no sanitizer report. The table is
`part3/table.md` (`table.py`). What it says:

- `ExitTerminationTests` is the shard's long pole: its bodies add to
  3405 s of the 3896 (`anExitLeftByAReturnInsideAnother...` 1845 s over
  nine cases, 180 to 250 s each; `aTerminationAtEveryPoll...` 1013 s;
  `aSecondTermination...` 547 s). It is not under `ForeignCSuites`.
- `ForeignCSuites` spans 3566 s; the bodies of its tests read here add to
  1774 s, the largest `ForeignAwayFollowupTests.aDelayFires...` (173 s, of
  which the two broken cases 74 and 73: each waits its whole 60 s bound),
  `ForeignLengthTests.theLengthThatIsCheckedIsTheOneCReads` (173 s),
  `ForeignFollowupTests.aRunWithAnEphemeronEnds` (169 s, two engines),
  `ForeignCountsTests` (134 s, eight cases), the two binding-table tests of
  `ForeignCallTests` (128 and 112 s) and
  `ForeignAwayTests.everyWorkerInC...` (111 s).
- `ForeignAwayEndTests` spans 1010 s here (2683 and 2937 s in the weekly
  run) and its six bodies add to 96 s. Of those, making the VM is 5 to 9 s
  each (39 s in all), the two `terminate` sends 12 s each (each waits its
  unwinding bound once), the close and save waits 2 to 4 s (the bounds
  the tests hold on purpose) and the saved image's VM 9 s. The rest of the
  suite's span (about 900 s here) is not in its bodies: its tests wait for
  a thread of the shard's pool while the pool runs other tests, so the
  suite's reported time measures the pool, not the suite.

What could be cut (for the main session; nothing is cut here), with what
each would stop testing:

1. `ExitTerminationTests.anExitLeftByAReturnInsideAnother...` under a
   tier's sanitizer with `second: 0` only (about 1230 s less): a second
   termination one or two slices after the first would be tested in the
   plain gates and the weekly sanitizer gates only.
2. `aTerminationAtEveryPoll...` and `aSecondTermination...` under a tier's
   sanitizer on a stride of polls (every second or fourth): a termination
   landing at the polls skipped would be tested under the sanitizer only
   weekly.
3. The two broken cases of `aDelayFiresWhileEveryRunnerIsInC` and the
   broken case of `aCallEnteredAfterShutdownLookedIsBounded` under the
   sanitizer (each waits its whole 60 s bound; about 200 s): the broken
   variants would show their fault in the plain gates only (a row of
   `sizedTests`).
4. Nothing in `ForeignAwayEndTests`: its bodies are 96 s; its span is the
   pool's.

### The gates

The Swift tier on 20fd9698 through `just check 7c3fb4e4`
(`~/kajo-scratch/thin-tests-1221/followup/check/gates.log`, started
detached): `check-tier done swift failed=0 8385s`; `swift-test` 794 s,
`tsan-load` 6528 s (no sanitizer report), `kernel-test`, `jit-default`,
`linux`, `apps` and `new-check` rc=0. Its margins table has no THIN or
PAST row. `swift-test-load` by hand through `gates-lib.sh`
(`followup/check-byhand/gates.log`): rc=0 in 872 s. No other test failed,
so no clause count was needed. The tier is on the commit before this
paragraph, which changes only this file.

In the tier's `tsan-load` the seven random suites' bodies read 544.9 s
(`CallingC`, 23 cases) to 3881.4 s (`Part4`, 14 cases); each JIT suite's
longest case is `stopEveryPoll`, 1095 to 1383 s, and the random shard ran
3163 s.

## The main session's check of the follow-up

2026-12-21, under a rule written before the agent was restarted
(`~/kajo-scratch/thin-tests-1221/followup/verify/rule.txt`, W1 to W7).
The record is `docs/decisions/130-thin-tests-1221-follow-up.md`.

- W1: the diff from 7c3fb4e4 is 17 files under `Tests/` and this doc.
- W2: no line with `#expect` changed in either test. A slice of 0 is
  "never preempted" (`Sources/KajoVM/Workers/Run.swift:131`), read
  before the fix was believed.
- W3, the watcher's test by a run of its own (`verify/w3.sh`, `w3/`):
  7c3fb4e4 with the seam alone under `KAJO_WINDOW_SPIN=1` failed 1 of 1
  by its own assertions (`heldInHook=false` in both cases, and in the
  broken case the ready Process ran); the head under the switch passed
  3 of 3; with no switch the two whole suites (`ForeignAwayFollowupTests`
  and `TargetWaitTests`) ran 10 times beside twelve loops at nice 5,
  12 of 12 alive before and after each run, 0 failures.
- W4, the target-wait test under `KAJO_TARGET_WAIT_SPIN=1`: 7c3fb4e4
  with the seam alone failed 1 of 3 (the agent's count was 2 of 2: the
  switch does not fail every run); the head passed 3 of 3.
- W5: three rows of `part3/table.md` counted again from the run's own
  margin lines (`ExitTerminationTests` 3405 s, `ForeignAwayEndTests`
  96.2 s, the Delay test's four cases 173.3 s), and the same sums taken
  from the tier's `tsan-load` (3862 s, 200 s). Read beside the suites'
  own lines: `ExitTerminationTests` spans the whole shard in both runs
  (3896 and 5770 s) and is serialized, with no reason written where it
  was made so (09abb123); the main session found no global its cases
  share. Nothing was cut and no bound changed.
- W6: `check-tier done swift failed=0 8385s` on 20fd9698, every gate
  rc 0 with `leftover=0`, the shards' counts those of decision 129
  (767, 17, 2, 358, 43), no sanitizer report, no THIN and no PAST row.
- W7: the agent's forcing runs, its 20 loaded runs and its sanitizer run
  by hand were read, not repeated.

What the check changes: decision 129's "`ForeignAwayEndTests` alone 45 to
49 minutes" was a span (corrected in decision 130 and in `AGENTS.md`).
What comes of part 3's list: nothing is cut; `ExitTerminationTests`
unserialized is tried first, as step 0 of `docs/modules/resume-list.md`.
