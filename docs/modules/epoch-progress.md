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
