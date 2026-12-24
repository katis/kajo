# 142. The soak's one wrong answer: a cause in the test's heap, forced and not seen

2026-12-25. Brief and as built: `docs/modules/soak-wrong-answer.md`.
Built by a build agent from 3e53e968 (00a292c5 the failure report,
8778e875 `scripts/seeded.sh`, 71278bd0 the heap, 32e0fed1 and be536b7a
the doc), verified by the main session under a rule written first
(`~/kajo-scratch/soak-wrong-answer/verify/rule.txt`).

## What is not met, first

 - **The fast gate on 71278bd0 reads `failed=1`, not 0.** `swift-test`
   was `rc=1`: `ForeignAwayTests.twoProcessesMeetInC`, its last case
   (8 workers, 8 readers, `startsRule: true`, a broken variant by
   design), hung. The process stood at 0 percent CPU for over twenty
   minutes and the build agent ended it. The other six gates were
   `rc=0`; `swift-test` alone once more was `rc=0`. The hang is not
   explained. The test was on origin/master before this change.
   - What its kept output shows (`hang/swift-test.compiler.txt`): the
     case's "started" line and nothing after it, not the line its
     bounded wait for the readers prints when it ends. So it stood
     before that wait or in a call that wait makes: making the shell,
     `FT pipeOpen`, the coordinator's spawn. Which one is not known.
   - Counted by the main session, the test alone: 20 of 20 runs passed,
     no hang, about 10 s each (`verify/count.log`).
   - That count is the test alone on a quiet machine. The hang was in
     the whole bundle. It says "not seen again", nothing more.
 - **That the soak's own nil was this cause is inferred, not seen.** The
   soak's output of 2026-12-24 printed the root's error and that the
   count of process errors was not 0, not a task's error. By nature the
   failure did not come again: 0 hits in 53 whole soaks at the old heap
   size, with the new report in. The cause stands on forced runs.
 - The soak is not called passed. One whole soak at the new size passed
   (`hunt/head-0.short`); the nights run it from here.
 - Pushed with `failed=1` said here: the hung test calls C, the change
   is two test files and one gate script, and none of them is in its
   path.
 - No expected result changed. The heap of two test configurations did:
   named to the owner, since it is the size at which a test passes.

## What was found

 - A task of a random program asks for a large Array, a run of two
   blocks. A run never moves. With k tasks, k - 1 of them holding a
   run and one free block in each gap, 3k blocks hold no run for the
   last task. The exhausted-reserve configurations' heap was 2k + 5: at
   or under 3k from five tasks on. Seed 489 has five tasks and 15
   blocks.
 - The task's `new:` fails, as it should in a heap with no room; the
   task ends with `primitiveFailed` before it stores its answer; its
   exit Semaphore is signalled as for every end; the root adds nil.
   Decision 141 read the one process error as the root's own, and the
   brief's three ways did not hold this one.
 - No part of the VM was wrong in what was made again.
 - Module 10's failure at seed 803 (`docs/modules/large-objects.md`)
   fits the same arithmetic; its two more blocks did not close it.

## What was decided

 - `exhaustedHeap(tasks:)` is 3k + 2 blocks: one more than the most that
   can hold no run, and one for small objects past a block. The edge is
   still reached, by fewer seeds (157 and 156 of 1000 count an
   exhausted scavenge; 187 and 211 before).
 - A random program that fails prints `random-failure` lines while its
   VM is open: which add the pc is, how each task ended and with what
   error, its slots beside the model's, its exit Semaphore's excess,
   the blocks in use and the large requests refused. Three planted
   faults are kept as tests.
 - `scripts/seeded.sh` gives `script` `/dev/null` as its standard input.
 - The reading of the exit signal, the store and `sum:` found no fault,
   for this configuration only.

## What was measured

By the main session:

 - Scope: four files (two under `Tests/`, `scripts/seeded.sh`, the
   module's doc); none under `Sources/`. `just check --dry-run` names
   no expected result.
 - The cause: `theExhaustedHeapHasARunForTheLastTask` at the old block
   counts (15 for five tasks, 17 for six, through
   `KAJO_EXHAUSTED_BLOCKS`) fails with `primitiveFailed #new:` and a
   block map with no two free blocks side by side
   (`verify/old-size.txt`); at the committed size it passes for two to
   six tasks (`verify/committed-1.txt`).
 - The report: the three planted faults pass and print a task's error
   and its slot beside the model (`verify/committed-1.txt`).
 - `just seeded` from a background shell: 17 tests, `rc=0`
   (`verify/seeded.txt`).

From the agent's kept files, read and not run again:

 - Forced on seed 489 at 15 blocks, a yield in each task while it holds
   its large Array: 0 of 2000 with no yield, 4 of 1826 with one, 4 of
   775 with five, 4 of 296 with thirty; every hit a task's
   `primitiveFailed #new:` (`probe/ysame489-*.txt`). Over seeds 1 to
   1000 with thirty yields only programs of five or six tasks failed.
 - At the new size: 0 failures in 2000 runs of seed 489 and in 1000
   seeds, with 0, 1 and 30 yields, both configurations
   (`probe/fix-new-*.txt`).
 - The hunt: rule written 19:07, its first run ended 20:16; 53 whole soaks on
   8778e875 to 01:08, each `rc=0` with no hit line (`hunt/hunt.log`).
 - Gates on 71278bd0 (`check/gates.log`): `check-tier-test`,
   `clean-build`, `kernel-test`, `jit-default`, `seeded`, `linux`
   `rc=0`; `swift-test` `rc=1` in 1811 s, then `rc=0` in 815 s alone
   (`check-swift-test/`).

## Not verified

 - `tsan-load`, `model-check`, the devices: the change is test files
   and a gate script and does not owe them. The night runs `tsan-load`.
 - The forced-run counts and the hunt were not run again by the main
   session.
 - Which tool would have found it sooner. The agent's reading: a line
   for each task's error at once; not a collection at every
   allocation, a poisoned from-space or the heap check, since nothing
   in the heap was wrong; the random programs under the seeded
   scheduler perhaps, since it depends on the schedule. Not tried.
