# 169. A worker's epoch word moves at every slice's start

2026-12-31, recorded 2027-01-01. Brief: `docs/modules/epoch-progress.md` (its "As measured"
and "As built" hold the tables). Twelve commits on 27fd6159 before this record (six by the build agent,
six by the main session). One line under
`Sources/` (`Workers/Run.swift`), a test switch, three comments; the
young collection's model and a new search in `models/`; one test file;
the texts. The fault is the one decision 168 found and did not fix.

## What is not met, first

 - **A fault of the same kind is found and not fixed: a blocking
   region.** A worker inside one (`blockingBegin`: primitives 150, 164
   and 29, the image saver's write, the opening of a C library) keeps its
   epoch word; its rounds are acknowledged by proxy and the epoch wait
   has no proxy. A host call that lasts keeps every other worker's young
   collection from ending for as long as it lasts, and every stop behind
   it. Shown by the review's run: a 2 s host call on the main worker,
   `mainWord=1`, E 2, `longestEpochWaitMs=2012`. Older than this module
   (the same was found and cured for calls to C by going away,
   `docs/modules/ffi-buffers.md`), named in no text until now, and the
   brief's table of "every shape" did not have it. Making a region
   quiescent moves the word at a new place: its own module, model first.
   The next job.
 - **Two smaller places a word can stand**, read and not changed: a long
   byte primitive moves it between chunks only while the flag word is
   set (it ends with the primitive); and what a budget check alone does
   (outside signals inside a main turn, the JIT's ticks and its cache
   flush after a publication) a worker with short slices reaches late.
   The flush costs speed and no fault by reading; how much is not known.
 - **The tests took four forms.** The first three each had a clock in
   them and were found by three readings of the review, not by the
   builder's runs or mine ("The review" below).
 - **One cost row read 1.021 against 1.02** at its first reading (two
   Processes that wake each other; the control 1.008) and 1.012 at the
   second with five runs (the control 1.020), under the clause for a
   near row written before the builds. A yield costs 1.2 to 1.3 percent
   more: 16 instructions, about 0.7 ns of 58.
 - **`yieldHigh` with one worker still stands**, as it must: a Process
   of higher priority that only yields never lets a lower one run. The
   scheduler's rule, not this fault; `--young stw` shows it too.
 - **The loaded sanitizer gate was red once**, on a kernel test that
   asserted more than the VM promises; older than this module, the test
   corrected ("The loaded sanitizer gate was red once" below).
 - **The fast gate was red once after that**, on a Swift test that
   plants a word in a worker it takes to be idle; older than this
   module too, the test corrected (below).
 - **The loaded sanitizer gate was red a second time, by day, on the
   final Sources**, on three tests of the remote calls (168). Not from
   this module by a night and by a pair of runs; the first of the three
   is left to the weekly run under the sanitizer and the cause is
   decision 168's code, open ("The loaded sanitizer gate was red a
   second time" below). No tier's sanitizer gate has run by day since
   that correction; the night of 2027-01-02 is its first run.
 - **The main session's first comparison for that red was void**: the
   two sides ran on different engines, and three runs of 35 minutes were
   spent before it was read (below).
 - **The fast gate was red once more, on the head with this record**
   (aa159e01 and the texts): 13 of 14, `swift-test` red on
   `ForeignAwayTests.aStopDuringAHeldCallReturnsAtOnce`, the final mark
   under the start's rule, whose wait for C to hold a call ran out at
   120 s. Known and not explained (`docs/OPEN.md`: 128, 129, 153); the
   only change since the green gate on 4eb96856 is a table that the
   plain gate reads as empty. A second run of `swift-test` on the same tree was green, 868 s (`gate8/`).
 - **One night has run it** (2027-01-01, green, 19 of 19 gates), on
   4eb96856. No weekly run, no plain `tsan`, no device.

## Expected results that moved

Four, all by the main session.

 - `Tests/KajoVMTests/Seeded/SeededVariantTests.swift` (265db822): the
   held seeds of three broken variants. `stopReleasedAsParked` 2, 3, 4
   to 4, 5, 6; `nativeReuseOnStopEpoch` 1, 2, 3 to 12, 13, 14;
   `fastStopperLoadsFirst` 15, 16, 17 to 4, 5, 6. A slice's start is a
   new scheduling point, so a seed names another interleaving. Chosen
   from the whole search of seeds 1 to 200 on the final Sources: all 32
   variants pass unbroken, the 27 that are found replay 10 of 10, these
   three are found at 43, 17 and 19 seeds of 200.
 - `kernel/Tests/TaskGroupTest.class.st` (3c4d170a): one assert of
   `testATaskInACCallEndsWhenTheCallReturns` is narrower (below).
 - `Tests/KajoCompilerTests/InstallInTheStopTests.swift` (4eb96856): one
   helper's VM runs without the stop verifiers (below).
 - `Tests/KajoCompilerTests/KernelImageTests.swift` (aa159e01): the
   table of kernel tests a tier's sanitizer gate leaves to the weekly
   run has a fourth, `RemoteTest>>testAnErrorGoesDownALongChain`
   (below). The plain gates run it whole.

## Decided

 1. **A slice's start moves the worker's epoch word** (`epochAdvance` at
    the top of `runSlice`), as a slow poll does. Row YOUNG-15; the
    broken variant is the switch `YoungTestSwitches.sliceKeepsEpoch`.
    The brief's first way. The second (the epoch wait raises attention)
    is not built: no shape of the table and no form of the model stands
    without it, and it would not help a worker in a blocking region,
    which polls nothing.
 2. **What the worker holds there**, from the code and read by the main
    session and the review: the slice before has returned from `drive`
    (registers saved as indices, a native frame gone); hazard slots are
    taken and released inside one primitive; the dequeue and the drain
    read through `om.load`, which keeps no address; what is left is `p`,
    an entry its record roots, and pointers into records and stacks. A
    turn of the main worker has stored the word in `enterVM` before its
    first slice, so a turn started under something else gains nothing
    new from this line. A slice's start holds less than a slow poll.
 3. **The model has the step and a search for runs that never end.**
    `slice` with the switch `sliceMovesEpoch`; `ModelKit/FairCycles.swift`
    looks for a strongly connected component in which every thread
    either steps or is somewhere unable to (weak fairness). With the
    word kept it reports one in each of eight forms while the safety and
    deadlock search finds nothing; with the move none. The control (the
    word moved under a held pointer) breaks claim 4 in all eight. The
    earlier configurations' 141 result lines are unchanged. The model
    does not see the scheduler, a slice's length, preemption, the main
    turn, native code or a host call that does not return; and its
    worker holds nothing at `slice` by construction.
 4. **The mechanism was forced, not only read**: the same loop with
    `pollEvery` 2 ends under the broken variant; with E moved from 1 to
    2 the looping worker's word reads 1 a thousand slices later.
 5. **What 168's reading had wrong**: the word `runSlice` reads to set
    the countdown to 1 is a terminate or interrupt asked for one
    Process, not stops and rounds (those are in the flag word every poll
    loads); a stream of short Processes delays a collection and does not
    hold it (forking allocates); and it is not a fault of two workers:
    it stood with two to eight wherever every other worker had a next
    Process.

## The review (step 4a): four readings

Four fresh Opus 5.6 review agents, each given the brief, the commits and
the rules, none the builder's summary nor an earlier reading's findings.
Findings that had to be fixed: 6, 4, 2, 0.

 - **First, of 61a39c8b** (the fix): no path found on which the word
   moves at a slice's start under a held body pointer; every caller of
   `runSlice` walked. Six findings, all stood: the blocking region's
   fault (shown by a run; older, named nowhere); the tests' give-up
   count was a clock (1 000 000 yields are 0.09 s in a release build: a
   thread off the CPU that long failed the fixed arm, and the broken
   variant's test passed for any reason a loop gave up); the model's
   list of what it cannot see; a sentence of `workers.md` and the row
   YOUNG-15 said more than the code and the tests hold; the `--jit hot`
   arm is mostly the interpreter.
 - **Second, of 3ddb0f9d** (the tests read E, the word and the worker's
   own rounds): the fixed 100 000 allocations were a clock too. With the
   loop's worker late out of its idle wait they fit in one slice: the
   variant red with the fault in place, the fixed arm green with 7
   rounds beside it. Shown with a 3 ms sleep after an idle worker's
   wake, and nearly met in one of the builder's own kept runs (a stand
   at E 13 where the others were at 2). And a word of 0, stored for a
   moment on the way into the VM, read as behind at both looks.
 - **Third, of 5d8dde39** (nothing in a run is a fixed amount): the
   fixed arm ended at the look that found E moved, so its wanted rounds
   could all lie before the first collection that had to wait for the
   loop's worker; with the switch on and two delays it passed. The
   collections are now counted after the rounds, each with rounds of the
   same worker since the last (the builder's form; the reviewer's sketch
   counted epochs alone, which would count while the loop's worker is
   idle). And "the JIT's counting": only its ticks and its cache flush
   are at a budget check.
 - **Fourth, of e11346dc**: nothing that must be fixed. A comment
   claimed more than the count shows (a counted collection is not shown
   to have waited for the worker); one order still passes with the
   fault, and needs another worker out of the VM for 17 s or more; the
   watch printed nothing until it ended. Fixed by the main session in a
   few edits (0afe8c44), the suite 5 of 5 after.

What the readings did not find and a night must: anything under a
sanitizer, in the seeded build, on Linux.

## How it was checked

Kept under `~/kajo-scratch/epoch-progress/verify/`; the rule
(`rule.txt`) is dated before the build agent started.

 - **The rule's items A to I** on 61a39c8b (`check.txt`): the failing
   test's suite 20 of 20 in a debug build, and the broken variant's test
   shows the loop giving up with `sliceKeepsEpoch`; the main session's
   probe (the yield loop of 168) done 10 of 10 with 2 workers and with
   1, 3, 4 and 8, the epoch wait's 99th percentile 0.002 to 0.049 ms
   where it read 288; a probe the builder had not seen (two Processes
   that wake each other through Semaphores beside one that allocates)
   not done 3 of 3 before and done 10 of 10 after; `just model-check`
   green with the suite that asserts the fault with the move out; the
   place the word newly moves read by the main session; the cost's rule
   dated before its first build.
 - **The seeded gate**: red on 0afe8c44 (three held rows), green after
   the seeds moved (265db822), 234 s.
 - **The fast gate** on 4eb96856: 14 of 14, 2151 s (`gate5/`).
 - **Linux with the VM's tests** on 4eb96856: build, golden, kernel tests
   501 of 501, stop 4 of 4, 850 VM tests in three shards, none failed,
   no sanitizer report (`linux-vm2.txt`).
 - **The loaded sanitizer gate by day**: red on 265db822 (one test,
   below), red on 4eb96856 (three tests, below; `gate6/`).
 - **The night of 2027-01-01** on 4eb96856
   (`~/kajo-nightly/2027-01-01`): green, 19 of 19 gates, `tsan-load`
   9912 s, `test-release`, `soak`, `seeded`, `model-check`, the four
   fuzzers, the native gates, `linux`, `apps`, `new-check`, the Mac
   matrix. Its A/B against the night before (ebffab47): every row of
   nine kernels at 1 and 8 workers between 0.974 and 1.002, checksums
   the same. One margin past its bound there: `startOverBound.end`,
   0.640 s of 0.500 under the loaded sanitizer (1.01 the night before).
 - After the table's correction (aa159e01): the parts' own test under
   the sanitizer lists four left out and 497 run. The fast gate, 13 of
   14 (`gate7/`; above). A second run of `swift-test` on the same tree was green, 868 s (`gate8/`). No whole sanitizer gate.

## The loaded sanitizer gate was red once, on a kernel test

On 265db822 `tsan-load` ended rc=1 after 11956 s with one failure in 525
tests: `TaskGroupTest>>testATaskInACCallEndsWhenTheCallReturns`,
"Assertion failed" after 28.9 s, no sanitizer report. The soak beside it
was green. The rule for the diagnosis was written before the first run
(`epoch-progress/verify/red-tsan/rule.txt`); each step is 30 runs of the
one test with the sanitizer build beside twelve busy loops.

 - **Older than this module.** The head failed 6 of 30, the commit before
   the module (27fd6159, built the same way in a second working copy)
   2 of 30. Six against two is not a difference 30 runs show, and none is
   claimed. The nights of 12-29, 12-30 and 12-31 passed it by chance.
 - **Which assert.** A copy of the test that prints each value before it
   asserts (7 of 30): every failure the same. After the cancel the task
   was not in C, it had made one round, it left its loop by reading
   `stop` and its promise held a value: `p isCancelled` was false. The
   Process had ended each time.
 - **Not the native tier alone.** `--jit off`: 1 of 30, the same way.
   With it the task's blocks run as native code and the way back from an
   interpreted primitive into them is longer in a debug build.
 - **The order, read from a run.** A second working copy of the head
   with a line printed at the call, the return, the ask, the poll that
   takes it and the interrupt run (never committed; 6 of 30): in every
   failing run the interrupt was asked 0.2 to 3 ms after C had returned,
   the worker's away word "inside", and the return had read no attention.
   In the 15 runs where every ask found the worker away, the poll and the
   interrupt came 60 to 130 microseconds after the return, each time.
   Between a return and the next call the task spends about 8 ms in that
   build under that load, a third of its round.
 - **So the VM did what it says.** An interrupt asked while C holds the
   call is taken at the first poll after the return (calling C, part 5);
   one asked of a Process that runs is taken at its next budget check, up
   to `pollEvery` polls later. The test set `stop` right after the cancel
   and asserted "cancelled" in every try, also where the task was not in
   C after the cancel; there the task may read `stop` first and end with
   its value.
 - **The test, corrected** (3c4d170a): a try asserts `isCancelled` when
   the task was in C after the cancel, and otherwise that the promise is
   cancelled or resolved; the Process ended and the exit block ran once
   in both. It prints how many tries ended with a value. The corrected
   test passed 30 of 30 with the same build and load; 4 of those runs
   had a try that ended with a value.

## The fast gate was red once after it, on another test

On 3c4d170a the fast gate ended with 13 of 14 gates green and
`swift-test` red: the compiler shard's process trapped on "kajo verify:
a worker keeps an object outside an allocation" (`keptLeftSet`, the
stop verifier of SAFE-18 at `leaveVM`). The message is in no kept log
before. The rule first (`epoch-progress/verify/red-kept/rule.txt`).

 - **Which test.** `InstallInTheStopTests.aMethodAWorkerHasACopyOfRefusesTheRedefinition`
   alone: 0 of 200 quiet, 12 of 600 beside twelve busy loops, in either
   of its rounds.
 - **Older than this module.** The commit before it, built the same way
   in a second working copy: 18 of 600 beside the load.
 - **By reading, not forced.** The test's helper plants a method in the
   other background worker's `kept` word inside primitive 146's stop and
   clears it after the run. The run's spawn wakes both workers; the one
   that finds no Process goes idle again through `leaveVM`, where the
   verifier reads its words. Beside a load it can still be on that way
   when the word is planted.
 - **The test, corrected** (4eb96856): that helper's VM runs without the
   stop verifiers. The planted word is the test's own breach of the rule
   they hold; what the test asserts is the own stop's check and its
   broken variant, which read the words themselves. The corrected test
   beside the load: 0 of 600.

## The loaded sanitizer gate was red a second time, on a remote test

On 4eb96856 `tsan-load` by day ended rc=1 after 11857 s with three
failures, all in kernel part 1 of 3, none a sanitizer report:
`RemoteTest>>testAnErrorGoesDownALongChain` after 3967 s ("Expected
'Error: no' but was 'no answer to call 3002 #child after 300000 ms'"),
then `testAnObjectOfThisImage` and `testCancelsAnywhereLeaveNothing`,
each at a check that waits for the collector. The rule first
(`epoch-progress/verify/red-chain/rule.txt`).

 - **From kept runs, no run**: the test is of 2026-12-30 and had never
   run in this gate by day before the module. The kernel tests' summed
   time in this gate is about four times the night's by day, on seven
   kept runs of 12-27 to 12-29 as on the two with the fix; the plain
   kernel-test gate reads 244 to 248 s before and 244 to 245 s after.
 - **The first comparison was void.** A probe copy of the test that
   prints what its last promise had counted of the connection's clock,
   run with `kajo test` on the sanitizer build of the head and of
   27fd6159. The head ran on the hot JIT (547 s quiet, 744 and 746 s
   beside twelve loops; 55 to 56 percent of the limit counted) and the
   base interpreted, since no lowering was built in its working copy;
   `kajo test` said so in the first line of its output and the main
   session read it after three runs of 35 minutes.
 - **The night decides for the gate**: the test passed in 3247 s on
   4eb96856 where it took 3147 s the night before on ebffab47, 1.03
   times, against a line of 1.5 written first.
 - **The aligned pair** (the gate's kernel parts run interpreted;
   `--jit off`, quiet, alone): the error came after 2017 s on 27fd6159
   and after 1907 s on 4eb96856, and on both the last promise stood at
   299750 ms of 300000. Not from this module.
 - **What it is**: both runs ended on the same turn of the
   connection's clock, the last before the limit. A connection's limit
   is counted in turns of its clock (`RemoteConnection>>sweep`), and a
   turn walks every standing call inside the connection's lock; with
   3000 standing, under the sanitizer on the interpreter, a turn of
   250 ms took 1.6 s. When the older promises reach the limit they are
   failed and cancelled, and the last, first seen a turn later, then
   gets the real error. Seen in the same turn as the others it fails
   with them: the gate's text names call 3002, the last.
   Shown by a run with the limit doubled: the chain
   ended by itself after 2183 s at 520250 ms of 600000, so its own
   need on that build is above the limit the test gives it; the image
   was idle 0.06 s after that end and 186 s after the limit's.
 - **The two other failures** are read as what the 3000 cancelled calls
   left standing for the tests after it in the same image; not forced.
 - **The test is left to the weekly run under the sanitizer**
   (aa159e01), in the table check time made for tests a tier's plain
   gates check whole. Its outcome there was the limit and not the
   chain. `testAConnectionEndsWithALongLine` (3129 to 5034 s in this
   gate) stays: it passed every run and ends by a close.

## Found beside

 - Relocation waits for no epoch, so nothing stood there; but beside a
   loop of yields no evacuated block was freed by epoch until the next
   pause. Now freed (the test `evacuatedBlocksAreFreedBesideShortSlices`).
 - A stop waits for every open young collection, so stops, the main
   worker's next flip and every later opener stood behind this fault.
 - The first JIT arm of the builder's table was void (a bare `kajo run`
   interprets); `--jit hot` entered native code in 1 to 16 percent of
   the slices of the cells that stood. Native slices are covered by the
   `--compile all` arm.

## Leads

 - Blocking regions quiescent, each user checked for a held pointer
   (39 keeps its word): the next module.
 - `byteWorkPoll`: the advance above the flag test, with the model's
   line and a test.
 - An epoch wait that tells who it waits for (a counter of the slowest
   participant, as rounds have `ackSlowest`), so the next shape is read
   from a run's line.
 - The model's `blockingLoad` in a form that returns only after the
   collection, to show the blocking region's fault.
 - What the late cache flush costs a worker whose slices are all short.
 - A cancel asked of a task that runs is read at the worker's next
   budget check, up to `pollEvery` polls later (the attention word is
   read at a budget check and at a return from C only). Whether an ask
   should make the next poll that check, as a return from C does, was
   not asked; the task that ends with its value meanwhile is a legal
   end.
 - A gate's log says "Assertion failed" for a kernel test with several
   asserts; which one took a probe copy and 30 runs.
 - The remote calls' clock (168): a turn that costs by the calls that
   stand, inside the connection's lock; a limit that a slow turn
   stretches; a test whose pass under the sanitizer was which turn first
   saw its last promise. Before the weekly run of 2027-01-04 runs that
   test under the sanitizer again.
