# Three thin tests of 2026-12-21, and what the week's tests cost

Briefed 2026-12-21 by the main session, after decision 128, while the
owner was away. Test code only; no file under `Sources/` changes. With a
build agent; nothing is built yet.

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
