# Three thin tests of 2026-12-21, and what the week's tests cost

Briefed 2026-12-21 by the main session, after decision 128, while the
owner was away. Test code only; no file under `Sources/` changes. Built
by a build agent on 2026-12-21; "As built" at the end.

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
read 11 to 13 s for both tests, the bimodal time the reported duration of
two tests side by side gives). Every head run took one round (12 to 24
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
where every passing broken line in seven weekly runs read 1. An idle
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
