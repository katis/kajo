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
