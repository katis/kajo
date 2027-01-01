# A worker's epoch word moves while it runs: a loop of yields kept a young collection from ending

## Status

Brief, 2026-12-31, by the main session. Item 1 of `docs/OPEN.md`, "Next,
in order": a fault of the VM's found beside decision 168 and not fixed
there. A change to a concurrent protocol (the epochs of the young
collection and of relocation): it starts in the model.

## What happened

With exactly two workers and the default young collector (`--young
offload`), a Process that loops in `ProcessorScheduler yield` keeps the
young collection of a Process on the other worker from ending. The
collection's wait for the epoch lasts as long as the loop does; if the
loop waits for the other Process, neither ends. Three kernel tests of
decision 168 stood still so in the fast gate, and their waits were
changed to sleep. The fault is older: the probe below shows it on the
kernel of af7bdb2b.

The probe (`~/kajo-scratch/epoch-progress/probe/`, an extension file
built into an image beside the kernel, `kajo run <image> --workers N
--jit off`): one Process makes 60 000 small Arrays; the Process that
forked it loops until it has ended or the loop has gone round 3 000 000
times, once without a yield in the loop and once with.

| workers | no yield | with a yield | slices | the longest epoch wait |
|--:|---|---|--:|--:|
| 1 | done, 60 000 | done, 60 000 | 6 | 0 ms |
| 2 | done, 60 000 | **not done: 43 673 of 60 000 when the loop gave up** | 3 000 007 | 288 ms, the loop's length |
| 3 | done, 60 000 | done, 60 000 | 23 530 | 0.4 ms |

With `--young stw` and two workers the yield arm is done. With four and
eight workers it is done. `ackMaxMs` is small in every row: the rounds
are answered, only the epoch is not.

## What the main session read, to be checked

Each of these is from reading and the probe, and is checked before it is
built on.

 - A collector's epoch wait (`YoungCollection/Collect.swift`,
   `waitEpoch`) ends when every participant's epoch word has passed the
   collection's epoch. It raises no attention: it counts on every
   worker's ordinary progress.
 - A worker moves its word in the poll's slow path (`Workers/Poll.swift`,
   `pollSlow`), when it parks (`Workers/Safepoint.swift`), and when it
   waits or leaves the VM (quiescent). `Relocation/Epoch.swift` has the
   word's three operations.
 - A slice's start sets the poll's countdown to `pollEvery`
   (`Workers/Run.swift`), or to 1 when the worker's attention word is
   set, which is how a stop and an open round are seen at once.
 - So a worker whose slices each end before `pollEvery` polls, and that
   always finds a Process to run, reaches neither a slow poll nor a
   wait, and its word stands. A yield ends the slice; with two workers
   and the other one inside its collection, the yielding worker takes
   the same Process again at once. With three workers the Process moves
   between two workers and each waits in between, by the slice counts.
 - If that is the mechanism, a loop of yields is only its shortest form.
   Two Processes that wake each other through Semaphores on one worker,
   or a stream of short Processes, would do the same while the other
   workers are busy, with any number of workers: an app whose workers
   all switch often would stand still at its next young collection.
   Not shown.
 - Relocation waits for epochs too. Whether its wait stands the same
   way (`--young stw` with relocation on) is not known.

## What is not known

 - Whether the mechanism above is the whole of it. The probe's rows fit
   it; nothing forced it.
 - Which other waits of a collector, a stop or a save count on a
   worker's slow poll without raising its attention.
 - What a worker holds between two slices, and at the other places its
   word could move: the epoch rule is a memory-safety rule (a worker
   whose word passed the epoch holds no pointer into an old eden or a
   body that moved), and a word moved at a wrong place is a crash that
   no test of this module would show soon.
 - Slices of native code (the JIT's and a compiled image's): whether
   they start, poll and end as the interpreter's do.
 - The main worker: its turns enter and leave the VM, so its word is
   quiescent between turns; inside a long turn it is a worker like the
   others, by reading.

## The rule, written before anything is built

 1. **A failing test first**, in the VM's tests: two workers, one
    Process that allocates until its nursery has been collected a
    written number of times, another that yields in a loop until the
    first has ended, bounded by a count of its own yields and never by
    a clock. Red on the starting commit, kept; it prints what it
    counted. The same for each other shape of the list below that
    stands still.
 2. **Every shape is tried, and the result said for each**, with one,
    two, three, four and eight workers, `--young offload` and `--young
    stw`, relocation on, interpreted and under the JIT's default: the
    yield loop; two Processes that wake each other through Semaphores;
    a stream of short Processes (each forks the next and ends); a
    Process that yields at a lower and at a higher priority than the
    one that allocates; the main worker's turn where a test can drive
    it. The table goes into "As measured" before any change under
    `Sources/`.
 3. **The model first.** The young collection's model
    (`models/`, `docs/models/young-collection.md`) checks safety and
    deadlock only, and its worker has no step for a slice that ends and
    a next one that starts with no slow poll and no wait. That step is
    added, and a check that shows this fault: a cycle on which every
    worker keeps taking steps and a collector's epoch wait never
    passes. How (a search for such a cycle, or a rule that every cycle
    of a worker's own steps that does not block moves its word) is the
    builder's choice, said with its reason and its limits. It reports
    the fault on the model as it stands and nothing after the change;
    every earlier configuration keeps its state counts or the change is
    explained; relocation's model the same if its wait shares the
    fault. The model and the code change in the same commit.
 4. **The fix makes the word move by the worker's own progress, or
    makes the waiter ask.** Two ways are seen: the word moves at every
    slice's boundary, where the registers are saved; or the epoch wait
    raises the attention of the workers whose word it waits for, as a
    round does. The main session leans to the first: it needs no new
    reader of the attention word. If it leaves a shape of rule 2
    standing, the second is added. The builder chooses by what the
    model and the table show and says why.
    For every place the word newly moves: what the worker holds there,
    said from the code, and the model's epoch rule passing with it.
 5. **A broken variant behind a test switch** removes what was added,
    in the form the others have (`scripts/broken-variants.sh`), and the
    test of rule 1 fails under it. A new row in `docs/INVARIANTS.md`
    names the rule and that test, in the same commit.
 6. **The cost has its rule before its numbers.** The change sits on
    the path of a Process switch or of the collector's wait, not in the
    dispatch loop. Written before any number: a loop of yields with one
    worker (Process switches a second) and the A/B kernels' rows are no
    slower than 1.02 of the base, on aligned builds with a control (the
    base built twice), three runs each way. If a hot path is touched
    after all (the dispatch loop, sends, primitives, allocation), `just
    arc-check` is run and the disassembly read. A row that reads worse
    is handed back with its numbers, not tuned away.
 7. Counts are written before they are made: how many runs of each
    cell, and how many must pass (all of them).

## Parts

 1. Read and measure (rules 1 and 2): the starting positions checked,
    the table, the red tests kept. "As measured" is committed.
 2. The model (rule 3): the step, the check, the fault shown on the
    model.
 3. The fix (rule 4), with the model's change, the test switch, the row
    (rule 5).
 4. The cost (rule 6).
 5. Texts: `docs/modules/young-collection.md` and `workers.md` where
    they describe the epoch and the poll, `docs/models/young-collection.md`
    (the step, the check, the limits), `docs/modules/relocation.md` if
    its wait changed, this brief's "As built" with what is not met
    first.

Stop after part 5 for the review (step 4a).

## What is not asked

No change to `pollEvery`'s default, to a slice's length, or to how the
scheduler picks a Process. No change to the kernel's tests: the waits
that decision 168 made sleep stay as they are, and `TaskGroupTest>>await:`
is left alone. No device, no Docker, no sanitizer gate (the night's).

## Checks

The builder's own runs: the tests of rule 1 red before and green after;
the table of rule 2 again after the fix, every cell done; the model's
tests; the broken variant; the VM's suites for the young collection,
relocation and the workers; the probe. Then the review. The fast gate
after the review, when the main session says go; `tsan-load`, `linux`
and the seeded build are the main session's and the night's.

## As measured

Part 1, 2026-12-31, on 27fd6159, before any change under `Sources/`. Work
files in `~/kajo-scratch/epoch-progress/`.

**What did not hold, first.**

 - "Every shape is tried": the table below is not every shape, which the
   review found. A worker inside a blocking region (a host call, `blockingBegin`)
   keeps its word for as long as the call lasts, and so holds another
   worker's young collection, with any slices. It is older than this module,
   is not cured by it, and is under "Seen beside it, not changed".
 - "A slice's start sets the countdown to 1 when the worker's attention word
   is set, which is how a stop and an open round are seen at once." Two words
   have that name. The one `runSlice` reads (`WorkerShared.attention`) is a
   terminate or an interrupt asked for one Process. Stops and rounds are in
   the flag word, which every poll loads whatever the countdown is
   (`safepointFlag`; `pollSlow`'s first load). The mechanism does not rest on
   the sentence.
 - "A stream of short Processes would do the same": it does not stand. Each
   Process forked is an allocation, so the streaming worker's own nursery
   fills, and its own collection's waits move its word. The other collection
   waits as long as that takes: up to 5 ms with two workers and 0.36 s with
   eight (`chains`).
 - The list of places that move the word was short, not wrong: also
   `serviceRounds`, `byteWorkPoll` when the flag word is not 0, a C call that
   goes away and comes back, and a collector's service points. A loop of
   yields reaches none of them.

**The mechanism is shown.** The tests are
`Tests/KajoVMTests/YoungCollection/EpochProgressTests.swift` in their first
form, run on this commit's `Sources/` (`red/swift-red-debug.txt`; the review
had their give-up count replaced, "As built"):

| test | read |
|---|---|
| two workers, a loop of yields | gave up after 1 003 405 yields, 1 000 000 of them with no progress of the allocating Process; the epoch wait 3.1 s, the loop's length |
| two workers, two Processes that wake each other | gave up after 1 001 408 rounds |
| four workers, three loops of yields | gave up |
| one turn of the main worker with a Process that yields | gave up: inside a long turn it is a worker like the others |
| the first again with `pollEvery` 2, so that every slice has a slow poll | ends after 16 177 yields, the longest epoch wait 0.004 ms |
| the word itself: the epoch goes from 1 to 2 beside a loop of yields | 1000 slices later the word is still 1 |

The fifth row is what forces the reading: nothing differs but whether a slice
reaches a slow poll.

**The table of rule 2** (`part1/table.sh`, `part1/table-base.md`): each cell
three runs, relocation on; the time is the longest epoch wait. "Stood": a
loop made 1 000 000 rounds before the allocating Process ended. `yields`,
`pairs`, `chains`, `yieldLow` and `yieldHigh` run one loop for each worker but
one; `yieldLow` and `yieldHigh` at a lower and a higher priority than the
allocating Process.

| shape | young | engine | 1 | 2 | 3 | 4 | 8 |
|---|---|---|---|---|---|---|---|
| yield | offload | interpreter | done 3 | STOOD 3 (92.8 ms) | done 3 (2.4 ms) | done 3 (0.7 ms) | done 3 (0.1 ms) |
| yields | offload | interpreter | done 3 | STOOD 3 (101.5 ms) | STOOD 3 (345.9 ms) | STOOD 3 (1127.9 ms) | STOOD 3 (1880.6 ms) |
| pair | offload | interpreter | done 3 | STOOD 3 (312.8 ms) | done 3 (0.2 ms) | done 3 (0.2 ms) | done 3 (0.3 ms) |
| pairs | offload | interpreter | done 3 | STOOD 3 (331.7 ms) | STOOD 3 (1147.9 ms) | STOOD 3 (3980.5 ms) | STOOD 3 (5967.0 ms) |
| chain | offload | interpreter | done 3 | done 3 (5.4 ms) | done 3 (0.1 ms) | done 3 (0.1 ms) | done 3 (0.1 ms) |
| chains | offload | interpreter | done 3 | done 3 (4.7 ms) | done 3 (27.5 ms) | done 3 (71.5 ms) | done 3 (359.1 ms) |
| yieldLow | offload | interpreter | done 3 | STOOD 3 (91.4 ms) | STOOD 3 (349.9 ms) | STOOD 3 (1111.2 ms) | STOOD 3 (1911.4 ms) |
| yieldHigh | offload | interpreter | STOOD 3 | STOOD 3 (93.2 ms) | STOOD 3 (344.0 ms) | STOOD 3 (1118.2 ms) | STOOD 3 (1790.4 ms) |
| yield | offload | JIT hot | done 3 | STOOD 3 (102.6 ms) | done 3 (0.8 ms) | done 3 (0.7 ms) | done 3 (0.1 ms) |
| yield | offload | compiled | done 3 | STOOD 3 (88.7 ms) | done 3 (0.7 ms) | done 3 (0.4 ms) | done 3 (0.2 ms) |
| yields | offload | JIT hot | done 3 | STOOD 3 (105.6 ms) | STOOD 3 (353.0 ms) | STOOD 3 (1165.5 ms) | STOOD 3 (1865.0 ms) |
| yields | offload | compiled | done 3 | STOOD 3 (89.9 ms) | STOOD 3 (285.6 ms) | STOOD 3 (958.1 ms) | STOOD 3 (1628.1 ms) |
| pair | offload | JIT hot | done 3 | STOOD 3 (318.4 ms) | done 3 (0.3 ms) | done 3 (0.2 ms) | done 3 (0.1 ms) |
| pair | offload | compiled | done 3 | STOOD 3 (276.3 ms) | done 3 (0.3 ms) | done 3 (0.2 ms) | done 3 (0.1 ms) |
| pairs | offload | JIT hot | done 3 | STOOD 3 (322.9 ms) | STOOD 3 (1202.2 ms) | STOOD 3 (3967.3 ms) | STOOD 3 (6233.1 ms) |
| pairs | offload | compiled | done 3 | STOOD 3 (259.6 ms) | STOOD 3 (900.8 ms) | STOOD 3 (3109.3 ms) | STOOD 3 (5902.9 ms) |
| chain | offload | JIT hot | done 3 | done 3 (6.9 ms) | done 3 (0.2 ms) | done 3 (0.1 ms) | done 3 (0.2 ms) |
| chain | offload | compiled | done 3 | done 3 (5.2 ms) | done 3 (0.1 ms) | done 3 (0.1 ms) | done 3 (0.1 ms) |
| chains | offload | JIT hot | done 3 | done 3 (7.3 ms) | done 3 (30.9 ms) | done 3 (73.6 ms) | done 3 (371.0 ms) |
| chains | offload | compiled | done 3 | done 3 (5.1 ms) | done 3 (26.2 ms) | done 3 (73.9 ms) | done 3 (366.4 ms) |
| yieldLow | offload | JIT hot | done 3 | STOOD 3 (106.6 ms) | STOOD 3 (363.4 ms) | STOOD 3 (1167.6 ms) | STOOD 3 (1885.8 ms) |
| yieldLow | offload | compiled | done 3 | STOOD 3 (79.6 ms) | STOOD 3 (285.8 ms) | STOOD 3 (936.6 ms) | STOOD 3 (1600.4 ms) |
| yieldHigh | offload | JIT hot | STOOD 3 | STOOD 3 (104.1 ms) | STOOD 3 (354.7 ms) | STOOD 3 (1169.2 ms) | STOOD 3 (1846.3 ms) |
| yieldHigh | offload | compiled | STOOD 3 | STOOD 3 (92.4 ms) | STOOD 3 (285.1 ms) | STOOD 3 (933.7 ms) | STOOD 3 (1598.4 ms) |

With `--young stw` every cell of every shape is done, 3 of 3, but
`yieldHigh` with one worker, which stands 3 of 3 in each engine.

 - With `--young offload` every shape but the streams stands wherever each
   other worker has a next Process, with two to eight workers, in all three
   arms. "With any number of workers" is shown.
 - What each arm covers, by `nativeEntries` over `slices` in the kept rows:
   `--compile all` entered native code once in every slice of every shape;
   `--jit hot` in 1 to 16 percent of the slices of the cells that stood, so
   it is mostly the interpreter with a compiler beside it. Native slices are
   covered by the compiled arm.
 - `yieldHigh` with one worker stands with `--young stw` too and with no
   epoch wait at all: the yielding Process has the higher priority and there
   is no other worker. That is the scheduler's rule, not this fault.
 - The first run of the JIT's arm was void: a bare `kajo run` interprets
   (`engine=interpreter`). The arms are `--jit off`, `--jit hot` with
   `jitLowered` above 0, and `--compile all` (`engine=compiled`).

**What was not known.**

 - *Relocation.* Its epoch is not waited for: `tryFreePending` looks and goes
   on, after each block, during the sweep, and at every pause, which frees
   all. So nothing stands; but beside a loop of yields no evacuated block is
   freed by epoch, with `--young offload` and with `stw` (3 of 3 blocks still
   held 1000 slices later, in both), until the next pause.
 - *Other waits.* From the list of every wait and spin in `Sources/KajoVM`: a
   stop asks through the flag word, a save through a stop, a run slot
   through the watcher, the code epoch's word is quiescent as soon as a slice
   ends (`drive`). None counts on a slow poll by itself. But a stop waits for
   every open young collection (`waitForCollectionsLocked`), and so do the
   next flip of the main worker and every later collection's opener once a
   stop is wanted: they stand behind this one.
 - *Native slices* start in `runSlice` and end as the interpreter's do
   (`drive`); a compiled loop of yields stands as an interpreted one does.
 - *What a worker holds between two slices*: nothing the rule protects; said
   from the code at the fix ("As built").

## As built

Parts 2 to 5, 2026-12-31. Work files in `~/kajo-scratch/epoch-progress/`.

**What is not met, first.**

 - The cost rule's first reading of one row was over the bound: the two
   Processes that wake each other read 1.021 of the base, the control 1.008.
   Under the clause written before for a near row it ran again with five runs
   and read 1.012, the control 1.020. Both are kept below.
 - The seeded build was not run. Its held seeds (`variantGateSeeds`) are an
   expected result this change can move: the epoch and a worker's word are
   scheduling points there (`VMWord`), so every slice's start has two points
   more and the same seed gives another interleaving.
 - `yieldHigh` with one worker still stands, 18 runs of 18, as it must: the
   scheduler's priority rule, seen in part 1. The count written before said
   so before any run after the fix, in an amendment.

**The fix.** One line at the top of `runSlice` (`Workers/Run.swift`): the
worker's epoch word moves as at a slow poll (`epochAdvance`: E acquire, the
word release). It is the brief's first way. Every slice begins there: a
background worker's, a slice of the main worker's turn, a test's
(`runOneSliceOn`), interpreted, compiled or entering compiled code
(`runSlice` calls `drive` for all). The second way, a waiter that raises the
attention word, is not added: no shape of the table and no form of the model
stands without it, and it would add a reader's rule to a word with two
meanings already. It would not help the one shape known to stand still, a
worker inside a blocking region, which polls no more than it begins slices.

**The one place the word newly moves, and what the worker holds there.** From
the code:

 - The slice before has returned from `drive`: the interpreter's registers in
   Swift locals and a native frame are gone, and the Process's own registers
   are saved in it as indices, never addresses (`suspendLocked`), or the
   Process has ended (`terminateCurrent`).
 - The hazard slots are taken and released inside one primitive
   (`hazardAcquire`, `hazardRelease`), and a primitive has returned.
 - The dequeue (`dequeueLocked`), the drain of outside signals and the main
   turn's bookkeeping read bodies through `om.load`, which derives the
   address anew at each access and keeps none.
 - What is left is `p`, an entry: the epoch rule protects bodies and deferred
   entries, and `p` is neither freed nor deferred, because its record names it
   and a record's Process is a root of rounds (`claimAndScanParked`) and stops
   (`gatherRoots`). The record and the stack are not on the heap.
 - Remembered and deletion buffers may name entries, as they may at a slow
   poll: they are published at rounds, and `freeDeferred` asks the entry's
   remembered word again after the epoch.
 - The bases of the method the slice runs are derived after the store
   (`restore`, `invoke`). Loads before the store cannot pass it (release);
   loads after it cannot pass the load of E (acquire), so they see every
   switch made before the E they claim. A store seen late leaves an older
   word, which only waits longer; that is why no 0 is stored first, as at a
   slow poll and unlike at an entry.

So a slice's start holds less than a slow poll does, where a Process's frame
is live. The model's claim 4 holds with the move and breaks when the word
moves under a held pointer.

**The model** (`docs/models/young-collection.md`, "2026-12-31"): the step
`slice`, the switch `sliceMovesEpoch`, and a search for a fair run that never
ends (`ModelKit/FairCycles.swift`). On the code as it was it finds one in
each of eight forms; with the move none, and every claim holds. The 141
distinct result lines of the earlier young-collection configurations (states,
transitions, longest trace) are the same before and after
(`model/a`, `model/b`). Relocation's model is unchanged: a slice's start is
its `poll` in a run with no pause.

**The broken variant** is a switch the suite turns on
(`YoungTestSwitches.sliceKeepsEpoch`), as every rule of the young collection
has, and not a row of `scripts/broken-variants.sh`: that list is for variants
a test process does not survive. `withTheWordKeptAcrossSlicesTheCollectionStands`
sees the worker stand under it, in every shape; the test of the word and the test of the
relocator's blocks turn it on too. The row is YOUNG-15. The switch took a
byte of padding: no field after it moved.

**The tests** (`EpochProgressTests.swift`), as they are since the three
readings of the review. In their first form a loop gave up after 1 000 000
yields with no progress of the allocating Process; in a release build that is
0.09 s, which a thread off the CPU reaches. In their second the allocating
Process made 100 000 objects, which fit in one slice: with the loop's worker
late into the VM it had ended before the two met, so the variant could fail
with the fault in place and the fixed arm pass having shown nothing. Now
nothing in a run is a fixed amount: the loops and the allocating Process go
on until the test ends them.

 - Each loop counts its rounds by the worker it runs on, and the test reads
   the VM's words with no stop. A worker *stood* when it made 10 240 more
   rounds while E and its own word stayed the same, the word below E and not 0
   (a worker stores 0 for a moment on its way in; E starts at 1). A round has
   a poll in it, so that many hold a slice's start or a slow poll (every 1024
   polls), and with the rule either takes E.
 - The broken variant runs until a worker stands, in all four shapes, and
   asserts that reading and that a collection was not done at that moment.
 - The fixed arm, and the arm with a slow poll in every slice, run until one
   worker has made 10 240 rounds beside the collections, as many as a stand
   takes, and three more collections have come after them, each with rounds of
   that worker since the last that counted; both are asserted. The third reading
   asked for the collections after the rounds: the rounds could all lie before
   the first collection that had to wait for the worker, and the run ended at
   the look that found E moved, before anyone knew whether the word would.
 - A Process that ends before the test ends it is a failure at once; what
   never comes is one after 1800 s.

20 of 20 in a debug build, 20 of 20 in a release build, and 20 of 20 of each
beside twelve busy loops (`runs/cr-*.txt`): the variant stood in 320 runs of
320, and no worker stood in the 400 others, each with at least 11 156 rounds
of one worker and three collections after its wanted rounds. In a scratch copy
that delays an idle worker after its wake, 5 of 5 at 0, 3 and 20 ms
(`runs/wake3-*.txt`): at 20 ms a stand came as late as E at 124. And the fixed
arm's own criterion with the switch on, an idle worker's wake 50 ms late and
15 ms at each collection's start (`runs/fault3.txt`): a stand in 30 runs of
30, in 16 of them after the wanted rounds had been made, the order that had
passed before.

**The table of rule 2 again** (`part1/table-head.md`): 720 runs, 702 done and
the 18 above. The longest epoch wait of any run is 9.9 ms, with eight workers;
with two to four it is at most 0.1 ms, where the loop's whole length stood
before. The streams of short Processes, up to 371 ms before, read at most
0.1 ms. The main session's probe (`runs/probe-head.txt`): with two workers its
yield arm is done after 41 106 yields, the longest wait 0.001 ms, where it
gave up at 3 000 000.

**The cost** (rule 6; `cost/rule.txt`, written before the builds;
`cost/bench.txt`): aligned builds, the base built twice, three runs an arm
with the arms' order rotated, the median. Nothing of Kajo ran beside it.
`interpret` and `runSlice` start at the same addresses in all three builds.
`yield` is 30 000 000 yields on one worker, `pair` 8 000 000 exchanges between
two Processes on one worker.

| row | base ms (fastest) | control / base | head / base | fastest head / base | instructions head / base | slices | checksums |
|---|--:|--:|--:|--:|--:|--:|---|
| yield:1 | 1733.4 (1732.2) | 1.002 | 1.013 | 1.012 | 1.0128 | 30000002 | equal |
| pair:1 | 2005.3 (2002.8) | 1.008 | 1.021 | 1.004 | 1.0077 | 16000002 | equal |
| alloc:1 | 2812.9 (2806.6) | 1.000 | 0.997 | 0.999 | 1.0000 | 1 | equal |
| alloc:8 | 442.9 (429.5) | 0.986 | 0.980 | 1.006 | 1.0029 | 8 | equal |
| arith:1 | 1788.3 (1740.3) | 0.999 | 0.999 | 1.002 | 1.0000 | 1 | equal |
| arith:8 | 247.2 (247.2) | 1.000 | 1.000 | 1.000 | 1.0000 | 8 | equal |
| fib:1 | 1358.9 (1356.4) | 0.999 | 0.998 | 0.999 | 1.0000 | 1 | equal |
| fib:8 | 178.3 (177.9) | 0.999 | 1.000 | 1.001 | 1.0000 | 8 | equal |
| ivars:1 | 1783.1 (1782.2) | 1.000 | 1.000 | 0.998 | 1.0000 | 1 | equal |
| ivars:8 | 233.2 (233.1) | 1.000 | 1.000 | 1.000 | 1.0000 | 8 | equal |
| sends:1 | 1647.6 (1647.2) | 1.002 | 1.003 | 1.002 | 1.0000 | 1 | equal |
| sends:8 | 216.6 (216.3) | 1.002 | 1.000 | 1.001 | 1.0000 | 8 | equal |
| storeheavy:1 | 2074.3 (2073.0) | 1.000 | 1.000 | 1.000 | 1.0000 | 1 | equal |
| storeheavy:8 | 271.5 (271.4) | 1.000 | 1.000 | 1.000 | 1.0000 | 8 | equal |
| st-closures:1 | 3199.0 (3190.0) | 0.995 | 0.997 | 0.999 | 1.0000 | 2 | equal |
| st-closures:8 | 414.4 (413.5) | 1.004 | 1.004 | 0.999 | 1.0000 | 9 | equal |
| st-ivars:1 | 1781.4 (1780.9) | 1.000 | 1.000 | 1.000 | 1.0000 | 2 | equal |
| st-ivars:8 | 232.9 (232.6) | 1.002 | 1.001 | 1.001 | 1.0000 | 9 | equal |
| st-sends:1 | 1370.6 (1370.6) | 1.002 | 1.001 | 1.000 | 1.0000 | 2 | equal |
| st-sends:8 | 180.2 (179.9) | 0.999 | 0.999 | 0.999 | 1.0000 | 9 | equal |

Again with five runs, for the near row (`cost/near.txt`):

| row | base ms (fastest) | control / base | head / base | fastest head / base | instructions head / base | slices | checksums |
|---|--:|--:|--:|--:|--:|--:|---|
| yield:1 | 1734.4 (1733.1) | 1.000 | 1.012 | 1.011 | 1.0127 | 30000002 | equal |
| pair:1 | 2003.9 (1994.7) | 1.020 | 1.012 | 1.007 | 1.0077 | 16000002 | equal |

A slice's start costs 16 instructions and about 0.7 ns of the 58 ns of a
yield. The kernels run one slice a worker, or two; their rows are controls.

**What was run**: the VM's suites for the young collection, relocation,
marking, the nursery, the workers and Processes in the release test build
(267 tests, `runs/suites-release.txt`), the random programs with ten seeds a
configuration (`runs/random-release.txt`), `just model-check`
(`model/model-check.txt`), `just arc-check` (`runs/arc-check.txt`), the
kernel's tests with two and with eight workers
(`runs/kernel-test-w2.txt`, `-w8.txt`). A debug
run of the same suites was stopped at 53 tests passed and none failed, for
its length. Not run, for after the review: `just check` and every other gate,
every sanitizer.

**Seen beside it, not changed**

 - **A blocking region keeps the epoch wait waiting** (the review). Rounds
   are acknowledged by proxy there; the epoch wait has no proxy, and
   `blockingBegin` keeps the word because a primitive may hold a body pointer
   (39 does). So a host call that lasts keeps every other worker's young
   collection from ending as long as it lasts. Users in the product:
   primitives 150, 164 and 29, the image saver's write and the opening of a C
   library. The review's run (`review/probe-hostcall.txt`, a 2 s host call on
   the main worker): `epochsDuringCall=[2, 2, 2, 2] mainWord=1
   collections=18 longestEpochWaitMs=2012.348458`. A region that is quiescent
   is a newly moved word: a module of its own, model first. Cured on
   2027-01-01: `docs/modules/blocking-epoch.md`.
 - Two more things happen at a budget check alone, and a worker with short
   slices alone reaches none within a turn. Outside signals are drained there
   inside a main turn; the turn ends at its budget, which its loop reads
   between slices. And the JIT's ticks and its flush after a publication
   (`jitBudgetCheck`; calls are counted elsewhere, where native code leaves
   for a method with none). So an interpreted method that runs only in short
   slices gets no tick and is asked for by its calls out of native code
   alone. By reading, the late flush costs speed and no fault, and no thread waits for it: a method bound while the worker holds it
   in its lookup cache stays interpreted at a send until the line is taken by
   another or a stop flushes the caches. A frame of a bound method still
   enters its native code at a slice's start (`drive`). How much speed it
   costs such a worker is not known.
 - A long byte primitive moves the word between chunks only while the flag
   word is set, so a collection may wait for the rest of one such primitive.
   It ends with the primitive.
