# The soak answered nil once

## Status

Found 2026-12-24 by the protocol gates of calling C from apps, part 3,
step 0 (decision 141), on dfdf3359: `soak` gave one wrong answer. It is
the next job, before part 3's table. Kind of change: until a cause is
known, a test fix (the failure must say more); if the cause is in the
product, a product bug fix or, in a collector or a safepoint, the core's
protocols.

## What happened

`randomProgramsAgreeWithTheirModel(exhaustedReserveOffload)`,
interpreted, seed 489 of 1000 (`~/kajo-scratch/ffi/apps/part3-step0/
check-protocol/soak.txt`, lines 2578 to 2588):

 - the root's error: `doesNotUnderstand #+ (receiver SmallInteger) in
   UndefinedObject>>root at pc 517`; it answered nil, the model 92194;
 - the run's line: `tasks=5 exhausted=0 kept=0 scavenges=14 ycLocal=0
   ycOffloaded=0 promoted=53 fullRun=0 reclaims=0 youngAllocs=318
   blocks=9 heap=15`. Nothing was exhausted and nothing was offloaded in
   it: 14 scavenges that promote everything, marking off.
 - `forks` was right (6); `processErrors` was not 0 (the root's own).

Counted by the build agent under a rule written first
(`.../part3-step0/thin/rule.txt`, `thin/hits.txt`): the configuration
alone, 1000 seeds a run, 0 of 60 runs on dfdf3359 and 0 of 60 on
e5a0efdd; the whole soak 0 of 6 and 0 of 6. No kept weekly or nightly
output (six weekly runs, one night) holds the same lines. So: seen once,
under the whole soak's load, not reproduced.

Read from the test by the main session, not shown
(`Tests/KajoVMTests/Workers/RandomPrograms.swift`, lines 320 to 353):
the root waits on every task's exit Semaphore (global 13), then adds, for
each task, the task's slot of the answers Array (global 12) and the sum
of what it published (global 10). An `add` with a SmallInteger receiver
fails this way when its argument is no integer. So one of these held:

 - a task's slot of global 12 was nil when the root read it: the root's
   `wait` on an exit Semaphore came back before that task stored (an
   early or a doubled signal), or the task's `at:put:` was lost (a store
   into a body that was being copied, or into the wrong body);
 - `sum:` answered nil for a published tree.

Which `add` lies at pc 517 says which of the two, and for which task.

## What to build

 1. **The failure says more.** When a random program's root ends with an
    error or a wrong answer, the test prints, before the VM is closed:
    which task and which of the two adds pc names (from the program's
    own source); every slot of globals 12 and 10 as the VM holds them now
    beside the model's value for it; for every task Process, whether it
    ended and with what result or error; the excess signals of every
    exit Semaphore. Shown by a planted fault in the test's own program
    (a task that does not store), not by waiting for the real one.
    A passing run prints nothing new and costs nothing.
 2. **A bounded hunt**, under a rule written before the first run: the
    random-program tests of the soak in a loop with item 1 in, as the
    soak runs them (all configurations at once in one process), until
    01:30 at the latest or the first hit. A hit is read with item 1's
    lines and followed to its cause. No hit is said as "not reproduced
    in N runs", with N.
 3. **Reading**, beside the loop and bounded by it: the three ways named
    above, in the code of a scavenge that promotes everything while
    another worker stores into an Array the root made, and of a
    Process's exit signal. What is found is written with file and line;
    a suspicion is called one.
 4. `scripts/seeded.sh` gives `script` a standard input it accepts
    (`< /dev/null`): from a background shell the gate ran no test and
    read `rc=1` (`.../part3-step0/check-protocol/seeded.txt`).

Not in this job: a stress mode, poisoned from-space, or the random
programs under the seeded scheduler for this configuration. They are
proposed to the owner (2026-12-24) and come after this reading says
which of them would have caught it.

## What it owes

The fast gate for items 1 and 4 (`failed=0`), and `scripts/seeded.sh`
run once alone from a background shell. If a cause is found in the
product: the failing test first, then the row of its kind in
`docs/PROCESS.md`. The soak is not called passed by a loop without a hit.

## As built

2026-12-24, by a build agent from 3e53e968: 00a292c5 (item 1), 8778e875
(item 4), 71278bd0 (the fix). Work files:
`~/kajo-scratch/soak-wrong-answer/`.

### The cause

The test's heap was too small. No part of the VM was wrong in what was
made again; the VM refused a request it had no room for.

 - A task of the program asks for a large Array (4096 to 8095 slots, a run
   of two blocks). When old space has no two free blocks side by side after
   a collection and a compaction, the primitive fails
   (`InterpreterState.swift:247`, `LargeObjects.swift:125`), the task's
   Process ends with `primitiveFailed`, its exit Semaphore is signalled as
   for every end (`Scheduling.swift:240`), and its slot of global 12 stays
   nil. The root then adds nil. So the brief's two ways were not all: the
   task itself can have ended before its store. The soak printed the root's
   error only, and that `processErrors` was not 0, not how many.
 - The arithmetic. A run never moves (`Compaction.swift:107`). With `k`
   tasks, `k` - 1 of them holding a run, one free block in each of the `k`
   gaps, the image's block and the block a compaction slides the small
   objects into, 3`k` blocks hold no run. The configuration's heap was
   2`k` + 5: too small from `k` = 5. Seed 489 has 5 tasks and 15 blocks.
   Module 10's failure at seed 803 was the same fault, and "two more
   blocks" did not close it.
 - pc 517 is the root's first add: task 0's slot of global 12.

### What shows it

Each under a rule written before it (`probe/rule.txt`, `rule2.txt`,
`rule3.txt`).

 - Made again on seed 489 at its own heap of 15 blocks: with one `yield`
   in each task while it holds its large Array (a preemption a loaded
   machine can give the plain program) 4 of 1826 runs give the soak's
   failure, with 30 yields 4 of 296 (`probe/ysame489-*.txt`). Every one is
   a task's `primitiveFailed #new:`, task 0 among them. Without a yield, 0
   of 2000; random sleeps at the polls gave none.
 - Over seeds 1 to 1000 with 30 yields only programs of 5 or 6 tasks
   failed: 53, 95, 432, 747, 785, and in `exhaustedReserve` 195, 220, 292,
   511 (`probe/yrange-30.txt`, `probe/fix-old-*-range-30.txt`).
 - `theExhaustedHeapHasARunForTheLastTask` lays the heap out by hand: at
   the old size it passes for 2, 3 and 4 tasks and fails for 5 and 6
   (`probe/fix-old-layout.txt`). Its first two forms passed for all: they
   left two free blocks side by side.
 - **Inferred, not seen:** that the soak's own hit was this. Its output did
   not print a task's error.

### The fix

`exhaustedHeap(tasks:)` is 3`k` + 2 blocks. With it: 0 failures in 2000
runs of seed 489 and in 1000 seeds, for 0, 1 and 30 yields, in both
configurations (`probe/fix-new-*.txt`). The configurations still reach
their edge: 157 and 156 seeds of 1000 count an exhausted scavenge, 187 and
211 before.

### Item 1

`Tests/KajoVMTests/Workers/RandomProgramReport.swift`. A failing program
prints `random-failure` lines before its VM is closed: the task and the
add its pc names, read from the root's own bytecodes; for every task how it
ended and with what error, its slots of globals 12 and 10 beside the
model's, its exit Semaphore's excess; the process errors, and old space's
blocks and refused large requests. A task's result is read from its Process
only while that lies in old space: the program keeps no reference to it,
and keeping one would change every program. Planted faults, all three kept
as tests: a task that stores nothing, one that stores a wrong answer, one
that ends with an error before its store.

### Item 3: read, no fault found

 - The exit signal. `finishLocked` signals once, under the scheduler lock,
   after the Process's end (`Scheduling.swift:217` to 240); `waitSemaphore`
   takes an excess signal or suspends under the same lock (403 to 413). The
   task's store comes before its end in its own program, and the lock
   orders it before the root's reading. No early or doubled signal found.
 - The store. In this configuration's run every young collection was a
   stop (`ycLocal=0 ycOffloaded=0`), so no body is copied while a worker
   stores; `at:put:` checks the entry again after its store
   (`ObjectMemory.swift:239`) for the relocator, which was off. A scavenge
   writes the entry once, after the body (`Scavenge.swift:406` to 457).
 - `sum:` answers nil on no path.
 - Read for this configuration, not for the others.

### Gates, on 71278bd0

 - `just check`: **`failed=1`** (`check/gates.log`). `swift-test` was
   `rc=1`: one test in the compiler bundle hung,
   `ForeignAwayTests.twoProcessesMeetInC`, its last case (8 workers, 8
   readers, `startsRule: true`, a broken variant by design). The process
   stood at 0 percent CPU for over twenty minutes; the build agent ended it.
   Which wait it stood in is not known (no `sample`); it had not printed
   its result line. The test calls C and is in none of the changed files.
   Kept in `hang/`. Suspicion, not shown: under the start's rule a stop
   waits for readers that are in C, so a host entry before the test writes
   its bytes waits for good. The other six gates `rc=0`.
 - `swift-test` once more, alone: `rc=0` (`check-swift-test/`).
 - `seeded` alone from a background shell whose standard input is a socket
   (`seeded-stdin.txt`): `rc=0`, 17 tests. The run before the change is
   part 3 step 0's `check-protocol/seeded.txt`: no test, `rc=1`.
 - The new tests and both configurations under ThreadSanitizer beside
   twelve busy loops: `rc=0`, 0 reports (`tsan-*.txt`).

### Item 2: the hunt

The rule is `rule.txt`, written before the first run. The loop ran the
soak whole on 8778e875, which has the old heap and item 1's report, since
only a hit there could say whether the soak's own failure was this one.
**Not reproduced by nature in 53 runs** (2026-12-24 20:16 to 2026-12-25
01:08, `hunt/hunt.log`): no wrong answer and no root's error in any
configuration. So the cause stands on the forced runs. One whole soak of
71278bd0, the new heap, passed too (`hunt/head-0.short`). Neither calls
the soak passed.
