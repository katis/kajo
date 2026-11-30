# The Delay queue

## Status

Briefed by the main session on 2026-11-30. The owner, the same day, asked
which of two follow-ups to build first after the weekly run and answered:
"Ok, do delay queue first, then the other one". The owner approved the
queue on 2026-11-23 (`docs/decisions/50-review-3-small-fixes.md`, the
answers); decision 57 (`docs/decisions/57-known-faults.md`) measured it on
the Mac, found that it changed nothing there and did not build it; decision
63 (`docs/decisions/63-linux.md`, question 10) found that on Linux a Delay
never fires while the global queue is full. Starting commit: the commit of
this brief (the last code commit before it is ccca827).

## What it is

A Delay is a timer that signals a Semaphore after some milliseconds.
`startDelay` (`Sources/KajoVM/Processes/External.swift`) arms it with
`DispatchQueue.global().asyncAfter`: the timer's block runs on the
process's shared queue, beside whatever else the process put there. When
every thread that queue may have is busy, the block waits for one.

This module puts the Delays' timers where a full shared queue cannot hold
them, on both systems, and makes the test that shows the fault on Linux
pass there. It is a change under a core directory
(`Sources/KajoVM/Processes/`), so its tier is the core tier.

## What is known

Check these before building on them.

- On the Mac a Delay fires 1 to 6 ms late while the default global queue is
  held full (the guard test `aDelayFiresWhileTheGlobalQueueIsFull`, 3 of 3
  on 183b5db; decision 57). The host's timers on the same queue never fired
  in 20 s on 0b53285 and fire 57 ms late on a serial queue of their own
  (`kajo-client-timers`, decision 50). Why the two differ on the Mac is not
  established.
- On the Mac, in the loaded sanitizer suite, a Delay was 100 ms or more
  late in 5 of 7 runs (maximum 259 ms), and a trial build with a queue
  still had 2 Delays past 100 ms (116.6). The queue is not expected to
  change the Mac's lateness.
- On Linux the same test reads `fired=0` in 20 s, 3 of 3 alone
  (`~/kajo-scratch/linux/part4/alone.txt`). It is skipped there as a
  finding: `linuxFindings` in `Tests/KajoVMTests/LinuxRows.swift`, the
  trait `.linuxFinding` on the test, `findings_skipped=3` in the gate's
  line.
- The test fills one queue only: `DispatchQueue.global()`, the default
  quality of service. The process has one global queue per quality of
  service.
- A timer holds the VM's life cell (`VMLife`), which decides under its lock
  whether the VM still lives, counts the timers pending and notes each
  Delay's lateness (`DelayLateness`). `VMLife` holds a
  `Synchronization.Mutex`.
- In the seeded build `startDelay` refuses a Delay (`seededRefuses`).
- The weekly run of 2026-11-30 on 5f3e7b4 ended `failed=0`
  (`~/kajo-weekly/2026-11-30/`): the Linux gate 716 s, `tests=508`,
  `findings_skipped=3`. The core tier's baseline is
  `~/kajo-scratch/linux/check/` (44e75bb, 7812 s, `failed=0`).

## Starting positions

Each is a candidate to be measured. Say where one was wrong.

1. **A serial queue of its own fires on Linux while every global queue is
   full.** A probe decides it before any line of the core changes: a small
   Swift program, run on both systems, that fills every global queue (each
   quality of service, a canary on each as evidence) and arms a 50 ms timer
   in each of these forms: (a) `DispatchQueue.global().asyncAfter`, as
   today; (b) `asyncAfter` on a serial `DispatchQueue` made for it; (c) a
   `DispatchSourceTimer` on such a queue; (d) a thread that waits on a
   condition with a deadline (the platform module's lock and condition).
   Each form: fired or not in 20 s, and how late, 5 runs.
2. **Why the Mac's Delay fires today.** The probe's form (a) on the Mac
   either fires with only the default queue full and not with every queue
   full, or fires in both cases. Say which, and if the cause is then known
   (the arming thread's quality of service, a thread the system adds),
   say it; if not, say that it is not established.
3. **A fix that moves the timer to another global queue is no fix.** It
   passes today's test and a program can fill that queue too. The test is
   changed to fill every global queue (with a canary on each), and part 1
   runs the changed test on the starting commit on both systems. If the
   Mac's starting commit fails it, the Mac has the fault too and the test
   forces it on both systems; that is a finding to say first.
4. **The queue lives in the VM's life cell, one per VM.** A timer already
   holds the cell, so the queue needs no global and lives as long as its
   last timer. The other form is one queue for the process. Part 1 counts
   what one per VM costs with 23 VMs side by side that each use Delays
   (threads alive, with `sample` or the thread count), and a rule written
   first chooses.
5. **The queue's quality of service is user-initiated**, as the host's
   timers'. Probe what priority its thread gets in a command-line process
   and say it.
6. **The idle cost stays zero.** With no Delay pending no thread of the
   queue exists and nothing wakes; the idle test passes unchanged and a
   `sample` of an idle VM shows no thread of the queue.
7. **The Mac's lateness does not change.** Read from the same loaded runs
   before and after, under a rule written first with the spread of the
   starting commit against itself.
8. **The hot path does not change.** `startDelay` is out of line; the
   function diff of the checked functions names the functions that differ,
   and they are `startDelay` and what belongs to `VMLife`.

## Parts

1. **Measure and force; build nothing in the core.** The probe (position
   1) on both systems; the test changed to fill every global queue, run on
   the starting commit on both systems (position 3); the Delay lateness of
   the starting commit in loaded runs (position 7); the cost of one queue
   per VM (position 4). The rule that chooses the form, the rule for
   "forced" and the rule for "the Mac's lateness did not get worse" are
   written to a file and committed, or copied with their time, before any
   count is read.
2. **The form the rule chooses.** If a Dispatch queue of its own fires on
   Linux, build it. If no Dispatch form fires on Linux while every global
   queue is full, stop after part 1: commit the doc with the probe's
   table and hand back. A timer thread in the platform module is a design
   of its own and is not built without a brief.
3. **The tests** (below).
4. **The Linux finding leaves the table.** The trait leaves the test, the
   row leaves `linuxFindings`, the gate's line reads `findings_skipped=2`
   and `kajo-linux-rows rows=0 findings=2`.
5. **The gates and the doc.**

## Tests

Before the code where possible.

- `aDelayFiresWhileTheGlobalQueueIsFull` with every global queue full,
  passing on both systems. Its count on the starting commit and after, on
  each system, alone and beside twelve loops; under the sanitizer and
  twelve loops on the Mac.
- A broken variant as a test switch that puts the timer back on the global
  queue (a row in `SwitchTableTests`). Where the fault shows (Linux, and
  the Mac if position 3 finds it there) a suite test asserts that the
  variant is found: the Delay does not end while the queue is full. Where
  it does not show, say so and keep the variant's run by hand.
- Many Delays: the lateness counter's test, and a test that many VMs side
  by side each get their Delays while the global queues are full.
- A Delay pending at the VM's end fires into nothing, as today
  (`DelayEndTests` unchanged and passing; `scripts/broken-variants.sh` run
  once, the `delay-end` variant as recorded).
- The idle test and the seeded suites unchanged and passing.

## The bar

1. On Linux the test passes 10 of 10 alone and in both test pieces of the
   gate; the gate's line reads `findings_skipped=2`.
2. On the Mac the test passes 10 of 10 alone, 3 of 3 beside twelve loops
   and 3 of 3 under the sanitizer and twelve loops.
3. The broken variant fails where the rule said it would, and its output
   is kept.
4. The Mac's Delay lateness is not worse under the rule written first.
5. `just arc-check` passes; the function diff names the functions that
   differ; the aligned A/B is inside the spread of the start against
   itself, with the instructions ratio beside every row.
6. An idle VM has no thread of the queue and the idle test passes.
7. The core tier ends `failed=0` on the final code commit, every gate
   `leftover=0`; the Mac's and the iPhone's rows are level with the
   baseline in every column of `shell-report.py --bar`.
8. No container of Kajo and no process of Kajo is alive at the hand-back.

## Rules of the house that bind here

`docs/PROCESS.md` whole. In `AGENTS.md`, these lessons most of all:

- An answer measured on one system is that system's answer.
- A timer on the process's global queue is as late as the queue is full.
- A timer handed to a queue holds what it will signal for as long as the
  queue does; cancelling a timer does not stop a handler that has begun.
- A timed wait in a thread that has nothing to do is the whole idle cost
  of the VM.
- A sanitizer sees the locks it intercepts and no others: a new lock is
  `LockedState`, not `Synchronization.Mutex`.
- A QoS override is worth what the process's ceiling lets it be.
- A natural count after a fix is not the fix's evidence when the count
  before could be 0; a rare path gets a switch that forces it.
- A broken variant's test reads a value the variant defines; a test switch
  with no row fails.
- A source line number is an operand; a type that replaces another keeps
  its size.
- A new file is read by every rule test of its directory
  (`PlatformRuleTests`, `SeededRuleTests`, `LinuxRowsTests`).
- A file's time is proof of order only until the file is edited.
- A wait prints through `printMargin`; no wait is lengthened, no retry
  added, no assertion weakened.

Docker is the owner's: only through `scripts/linux.sh`, or for the probe a
container named `kajo-linux-probe-<pid>` of the image `swift:6.4.2`, run
`--rm --network none` under `gtimeout` with the repository read-only and
the one build directory (`.build/linux`) mounted, the probe's source under
that directory. Nothing is pulled.

## Not in this module

- Delays in the seeded build (the refusal stays).
- `VMLife`'s `Synchronization.Mutex` and the core's three others
  (decision 63, question 11).
- Cancelling pending timers at a VM's end.
- The other two Linux findings; the sanitizer on Linux.
- The shells' and the apps' timers on the main queue.
- A timer thread in the platform module (part 2 says when to stop).

## Deliverables

The probe and its table for both systems; the rules with their times; the
form built; the tests and the broken variant's kept output; the Linux
table at two findings; "As built" at the end of this file (what was
measured, each starting position right or wrong, what was built, the bar
item by item with the ones not met first, deviations, not done, found and
not this module's, open questions with what was built); the core tier's
`gates.log` on the final code commit.

## Open questions

Build the recommended option; decisions only.

1. One queue per VM or one for the process? Recommended: what part 1's
   rule chooses; one per VM if its cost is not measurable.
2. The queue's quality of service. Recommended: user-initiated.
3. Does the test fill every global queue? Recommended: yes.
4. If the Mac's starting commit fails the changed test, is the record of
   decision 57 ("a Delay fires while the global queue is full") corrected?
   Recommended: yes, by the main session in this module's record.

## As built

Built from d956a23 by one build agent, 2026-11-30 onwards. Toolchain:
swift.org 6.4.2 through swiftly, first on PATH, its `clang` too
(`~/kajo-scratch/delay-queue/env.txt`). Work files in
`~/kajo-scratch/delay-queue/`.

### The three rules (committed before any count)

Written at 15:35:16 on 2026-11-30, before any number was read
(`part1/rules.txt`, copied with its time as
`part1/rules-copy-20261130-153519.txt`, its hash in
`part1/rules-stamp.txt`), and committed here as they were written:

```
Terms. "Every global queue full": the probe (or the test) queues, on each of
the five global queues DispatchQueue.global(qos:) for .background,
.utility, .default, .userInitiated and .userInteractive, 4 x
activeProcessorCount blocks that spin until released, then after 200 ms one
canary block on each queue; the queues are full when, 200 ms later, no
canary has run. A run in which a canary ran before the timer fired is not
counted for or against a form: it is reported as "not full" and repeated,
at most five extra runs per form and system; past that the form is
"undecided" on that system.

Rule 1, the form (and one queue per VM or one for the process).
 a. A timer form "fires" on a system when, with every global queue full,
    its 50 ms timer runs its block within 20 s while no canary has run, in
    5 of 5 counted runs of the probe on that system. It "does not fire"
    when it fails to in at least 1 of 5 counted runs.
 b. The form built is the first of these that fires on both systems:
    (b) asyncAfter on a serial DispatchQueue made for it, at the quality of
    service .userInitiated; (c) a DispatchSourceTimer on such a queue. If
    neither fires on Linux, part 2 builds nothing: the doc gets the probe's
    table and the module hands back (the brief's part 2). (d), a thread
    waiting on a condition, is measured for the table only; it is a design
    of its own and is not built here whatever it reads.
 c. One queue per VM or one for the process: the probe's cost mode makes
    23 serial queues (as 23 VMs would) or 1 (as one for the process), arms
    10 timers of 2 s on each queue, and reads the process's thread count
    before arming, at 1 s (timers pending), at 3 s (all fired) and at 10 s
    (idle), 3 runs each, on both systems. One queue per VM is chosen when,
    on both systems, the median thread count of the 23-queue runs exceeds
    the 1-queue runs' by at most 2 at each of the four readings. Otherwise
    one queue for the process.

Rule 2, "forced". The test aDelayFiresWhileTheGlobalQueueIsFull changed to
fill every global queue (as above, with a canary on each), run on the
starting commit's code alone, 3 times on each system (and 3 times beside
twelve busy loops on the Mac). On a system the fault is "forced" when the
test fails 3 of 3 alone, "not forced" when it passes 3 of 3 alone, and
"mixed" otherwise (said as found, and not counted as forced). A run whose
own line says the queues were not full (full=false) is not counted and is
repeated, at most three extra runs. The broken variant (the timer back on
the global queue) must fail where the fault is forced and is kept by hand
where it is not.

Rule 3, "the Mac's lateness did not get worse". Measured on the Mac with
the release `kajo test <kernel image>` beside twelve busy loops (`gtimeout
<bound> yes > /dev/null`), its line `delaysFired= delayLateMaxUs=
delaysLate10ms= delaysLate100ms=`. Part 1: the starting commit against
itself, two binaries of the same source (S1, S2), 5 runs each, interleaved
S1 S2 S1 S2 ... Part 2: the starting commit (S3) and the module's head (A),
5 runs each, interleaved S3 A S3 A ... For each of maxUs and late10ms let d
be |median(S1) - median(S2)| (maxUs: at least 1000 us). The lateness is not
worse when median(A) <= median(S3) + d for maxUs and for late10ms, and the
sum of A's late100ms is at most the sum of S3's plus the larger of
|sum(S1) - sum(S2)| and 1. Any run whose delaysFired differs from the
others' by more than 1 percent is reported, not dropped. Otherwise worse,
said first.
```

### Part 1: the measurements (built nothing in the core)

Said first: **the Mac has the fault too.** With every global queue held
full, the starting commit's Delay never fired in 20 s on the Mac, 3 of 3
alone and 3 of 3 beside twelve busy loops (`part1/test-start-mac/alone.txt`,
`load.txt`), as on Linux (3 of 3 alone, 3 of 3 beside twelve loops in the
container, `part1/test-start-linux.txt`). Decision 57's guard test held the
default queue only, and its "full" was weaker than it read: its three alone
runs printed `spinning=11 of 48` (`~/kajo-scratch/known-faults/part1/item1/full-queue-before/run-*.txt`)
and its suite runs `spinning=0 of 48` in 27 of 32 lines, so its spinners
never held every thread of the default queue. By the rule for "forced"
(rule 2) the fault is forced on both systems.

**The probe** (`scripts/probe.swift`, built with `swiftc -O -swift-version
6` on the Mac and in the container; the source and binaries under
`.build/linux/dq-probe/` while the module ran; driver
`scripts/probe-runs.sh`; raw lines `part1/probe-mac.txt`,
`part1/probe-mac-a2.txt`, `part1/probe-linux.txt`; table
`part1/probe-table.md` by `scripts/probe-table.py`). Each run fills the
named global queues (4 x 12 spinning blocks per queue; the Mac has 12
logical processors, the container 12), queues a canary on each, then arms
one 50 ms timer in one form. Forms: (a) `DispatchQueue.global().asyncAfter`
from the main thread; (a2) the same armed from a thread made by
`pthread_create` with default attributes, as the VM's workers are; (b)
`asyncAfter` on a serial queue of its own at user-initiated; (c) a
`DispatchSourceTimer` on such a queue; (d) a `Thread` waiting on a pthread
condition with a deadline (what `PlatformMutex` and `PlatformCondition`
wrap; written with pthread directly, the probe is outside the package).
"Fired while full" counts a run in which the timer's block ran while no
canary had run; every run here was counted (no canary had run before the
timer was armed in any run).

| system | queues held full | form | runs | counted | fired while full | late ms (min to max) | firing thread |
|---|---|---|---|---|---|---|---|
| linux | all | a | 5 | 5 | 0 of 5 | - | - |
| linux | all | a2 | 5 | 5 | 0 of 5 | - | - |
| linux | all | b | 5 | 5 | 5 of 5 | 2.26 to 26.59 | [qos=n/a policy=0 prio=0 nice=10]; [qos=n/a policy=0 prio=0 nice=2] |
| linux | all | c | 5 | 5 | 5 of 5 | 0.98 to 27.86 | [qos=n/a policy=0 prio=0 nice=10] |
| linux | all | d | 5 | 5 | 5 of 5 | 1.05 to 3.56 | [qos=n/a policy=0 prio=0 nice=0] |
| linux | default | a | 5 | 5 | 0 of 5 | - | - |
| linux | default | a2 | 5 | 5 | 0 of 5 | - | - |
| linux | default | b | 5 | 5 | 5 of 5 | 0.59 to 0.85 | [qos=n/a policy=0 prio=0 nice=0] |
| linux | default | c | 5 | 5 | 5 of 5 | 0.62 to 1.79 | [qos=n/a policy=0 prio=0 nice=0] |
| linux | default | d | 5 | 5 | 5 of 5 | 0.78 to 1.70 | [qos=n/a policy=0 prio=0 nice=0] |
| mac | all | a | 5 | 5 | 0 of 5 | - | - |
| mac | all | a2 | 5 | 5 | 0 of 5 | - | - |
| mac | all | b | 5 | 5 | 5 of 5 | 0.74 to 5.22 | [qos=userInitiated policy=1 prio=31] |
| mac | all | c | 5 | 5 | 5 of 5 | 0.93 to 4.82 | [qos=userInitiated policy=1 prio=31] |
| mac | all | d | 5 | 5 | 5 of 5 | 0.33 to 5.31 | [qos=default policy=1 prio=31] |
| mac | default | a | 5 | 5 | 0 of 5 | - | - |
| mac | default | a2 | 5 | 5 | 0 of 5 | - | - |
| mac | default | b | 5 | 5 | 5 of 5 | 0.21 to 6.21 | [qos=userInitiated policy=1 prio=31] |
| mac | default | c | 5 | 5 | 5 of 5 | 1.58 to 10.12 | [qos=userInitiated policy=1 prio=31] |
| mac | default | d | 5 | 5 | 5 of 5 | 2.55 to 9.44 | [qos=default policy=1 prio=31] |

The Mac's (a) to (d) runs used the probe built before (a2) was added; the
forms' code did not change after (`scripts/probe.swift` is the final
source). In the "firing thread" column the Mac's `prio=31` is the
scheduler priority of the thread that ran the block: a user-initiated
serial queue's thread in a command-line process runs at 31 on the Mac, as
AGENTS.md says of user-initiated there (position 5). On Linux every probe
thread reads policy 0, priority 0; the serial queue's thread ran at nice
10 (one run nice 2) when every queue was full and nice 0 when only the
default queue was.

By rule 1b the form is (b), asyncAfter on a serial queue made for it,
which fired 5 of 5 on both systems with every global queue full.

**Position 2, why the Mac's Delay fired before.** The probe's (a) did not
fire on the Mac with the default queue full, nor with every queue full,
whether armed from the main thread or from a default-attribute pthread (0
of 5 each). So the probe does not reproduce the old guard test's pass; the
old test's spinners held 11 of the default queue's threads alone and none
in most suite runs, so its queue was not held the way the probe holds it.
Why its Delay ran while its canary waited is not established.

**Rule 1c, one queue per VM or one for the process** (`part1/cost-mac.txt`,
`part1/cost-linux.txt`; 10 timers of 2 s on each of 1 or 23 serial queues,
the process's thread count before arming, at 1 s, at 3 s and at 10 s;
medians of 3):

| system | queues | before | pending | fired | idle |
|---|---|---|---|---|---|
| Mac | 1 | 1 | 2 | 3 | 2 |
| Mac | 23 | 1 | 2 | 7 (7, 8, 3) | 4 (4, 5, 2) |
| Linux | 1 | 1 | 2 | 3 | 2 |
| Linux | 23 | 1 | 2 | 25 (25, 25, 25) | 2 |

23 queues exceed one by more than 2 at the "fired" reading on both systems
(Linux: each serial queue whose timers came due took a thread of its own,
25 against 3), so the rule chooses **one queue for the process**. The
brief's starting position 4 (one per VM, in the life cell) was wrong by
the rule. The cost was measured with the probe's serial queues standing
for VMs, not with 23 VMs of a scratch build: a VM's Delay is one
`asyncAfter` on the queue, so the thread cost is the queue's.

**Rule 3, the start against itself** (`part1/lateness.txt`, raw outputs
`part1/lateness/`, `scripts/lateness.sh`, `scripts/rule3.py`): the release
`kajo test` on the kernel image beside twelve busy loops (12 of 12 alive at
every run's end), two builds of d956a23 from `git archive`
(`work/s1`, `work/s2`), interleaved, 5 runs each, every run 271 of 271:

| side | delaysFired | delayLateMaxUs | late10ms | late100ms |
|---|---|---|---|---|
| S1 | 1537, 1544, 1542, 1549, 1537 | 10483, 8891, 14461, 11859, 14780 (median 11859) | 1, 0, 1, 2, 2 (median 1) | 0 in all |
| S2 | 1544, 1552, 1554, 1533, 1554 | 15360, 11977, 18212, 10927, 13711 (median 13711) | 2, 3, 2, 2, 2 (median 2) | 0 in all |

The spread the rule takes: d(maxUs) = 1852, d(late10ms) = 1, d(late100ms
sum) = 1 (the floor). One S2 run's delaysFired (1533) is more than 1
percent from its side's median (1552); it is reported, not dropped.

In these runs a Delay was at most 18.2 ms late and none 100 ms, so this
load does not reach decision 57's loaded-sanitizer lateness (up to 259 ms);
part 2 reads a third start side (S3) against the head under the same rule.

### Part 2: what was built

`startDelay` (`Sources/KajoVM/Processes/External.swift`) arms each Delay's
timer with `asyncAfter` on `VMLife.delays`, which is
`VMLife.processDelays`: one serial `DispatchQueue` for the process, label
`kajo-delays`, quality of service user-initiated, a `static let` made at
the first Delay. Everything else of the timer is as it was: it holds the
life cell, `timerFired` decides under the cell's lock, the lateness is
noted. The test switch `VMTestSwitches.delaysOnGlobalQueue` (copied into
the cell at the VM's making, as `lateSignalsIgnoreEnd` is) makes
`VMLife.delays` the default global queue again: the broken variant. No
new lock; `VMLife`'s `Mutex` is unchanged (not this module's). The seeded
build's refusal is unchanged.

The form is the probe's (b) by rule 1b, and one queue for the process by
rule 1c (open question 1 as the rule chose, against the brief's
recommendation of one per VM; the cost was measurable). Open question 2:
user-initiated, as recommended. Open question 3: the test fills every
global queue, as recommended.

### Parts 3 and 4: the tests and the Linux table

In `Tests/KajoVMTests/Processes/DelayQueueTests.swift`:

- `FullGlobalQueues` holds every global queue full (4 x 12 spinners on
  each of the five, a canary on each) and prints the spinners per queue.
  "Full" is the rule's: no canary ran and spinners hold threads. A first
  version also required a spinner on every queue; on the Mac the higher
  queues take every thread the pool gives and the lower ones start none,
  so its first three runs read `full=false` with every canary still
  waiting (`part1/test-start-mac-strict-full/`); it was relaxed to the
  rule before any counted run.
- The suite `GlobalQueuesFull` (`.serialized`) holds the three tests that
  fill the queues: run side by side in one process they took each other's
  threads and the first run read `full=false` with 0 spinners
  (`work/head/first.log`).
  - `aDelayFiresWhileTheGlobalQueueIsFull`, changed to hold every global
    queue; its `.linuxFinding` trait is gone.
  - `theBrokenVariantsDelayWaitsForTheGlobalQueue`: with
    `delaysOnGlobalQueue` and every queue held full for 1 s, the Delay has
    not fired and its Process waits; let go, it fires at least 0.9 s late
    (a value the variant defines). The fault shows on both systems, so the
    variant is a suite test on both. Its wait after the release prints
    `kajo-margin name=delay.brokenVariantAfterRelease`.
  - `manyVMsEachGetTheirDelaysWhileTheGlobalQueuesAreFull`: 23 VMs, 4
    Delays of 50 ms each, every queue full; all 92 fire and every Process
    ends while no canary has run (`kajo-margin
    name=delay.manyVMsGlobalQueuesFull`).
- `theLatenessCounterNotesEveryDelay` unchanged.

`SwitchTableTests` has the row `VMTestSwitches.delaysOnGlobalQueue`.
The row `DelayQueueTests.aDelayFiresWhileTheGlobalQueueIsFull` left
`linuxFindings`; `LinuxRowsTests` prints `kajo-linux-rows rows=0
findings=2 linux=false` on the Mac (`work/head/rules.log`).

**Counts of the guard test** (each line its own `swift test` process):

| system | commit | alone | beside twelve loops | sanitizer and twelve loops |
|---|---|---|---|---|
| Mac | d956a23 (test changed) | 0 of 3 (`part1/test-start-mac/alone.txt`) | 0 of 3 (`load.txt`) | not run |
| Linux | d956a23 (test changed) | 0 of 3 (`part1/test-start-linux.txt`) | 0 of 3 (same file) | not run |
| Mac | 10de449 | 10 of 10 (`work/mac-head/alone.txt`) | 3 of 3 (`load.txt`) | 3 of 3, 0 reports (`tsan-load.txt`) |
| Linux | 10de449 | 10 of 10 (`work/linux-head/runs.txt`) | 10 of 10 (same file) | not run (the sanitizer on Linux is not this module's) |

Every failing start run read `fired=0` after 20 s with no canary run.
Every head run's line reads `full=true ended=true whileFull=true
canariesRan=none fired=1`; the Delay's lateness on the head was 1.0 to
10.0 ms on the Mac and the Process ended in 52.7 to 64.0 ms on both
systems. The same runs carried the other three tests of the suite and the
lateness counter's test: the broken variant was found in all 13 Mac runs
plain and loaded, all 3 under the sanitizer and all 20 on Linux
(`firedWhileFull=0 waitingWhileFull=true`, then 939.0 to 960.0 ms late);
the 23 VMs got their 92 Delays in every run. The sanitizer runs also took
the four `DelayEndTests`, `SwitchTableTests` and `LinuxRowsTests`: 12 tests,
0 ThreadSanitizer reports, 3 of 3 (`work/mac-head/tsan-load-*.log`, 12 of
12 loops alive at each run's end). Loops alive at every loaded run's end:
12 of 12, on both systems.

`DelayEndTests` unchanged and passing; `scripts/broken-variants.sh` run
once with `delay-end`: `broken-variant: delay-end expect=fail rc=1 4s ok`
(`broken/broken-variants.txt`).

### Position 6, the idle cost

`idleWorkersCostNothing` and `workAfterIdlingCompletesPromptly` pass on
the head (`work/idle/idle-test.log`: `idle: cpu ns per worker [0, ...]
wakeups 0`). A `sample` of the head's release `kajo run` 13 s into a
kernel whose two Processes each waited on a 50 ms Delay and then on a
Semaphore nothing signals (`work/idle/idle-delay.kasm`,
`work/idle/sample-idle.txt`) shows five threads: the main thread, the
marker, two workers and the young collector, each in
`_pthread_cond_wait`; no thread of `kajo-delays` and no dispatch worker.
That the Delays had fired at the sample is read from the kernel's order,
not from a counter.

### Position 8, the function diff

`scripts/disasm.sh` and `scripts/fndiff.py` (the Linux module's, copied)
on release `-enable-testing` builds of d956a23 and 10de449 from trees of
the same path length (`work/fndiff.txt`; the builds removed): **0 of the functions `just
arc-check` names differ**; 6 names it lists are found in neither build
(`storeRefused`, `primReplace`, `copySlots`, `nonLocalReturn`,
`attemptToModifyFromStore`, `attemptToModifyFromPrimitive`). Of the rest,
12417 in both, 34 changed, 34 added, 23 removed: `startDelay` (239 to 268
instructions) and `VMLife`'s new members, and, against the brief's
position 8, every function that copies or builds a `VMConfig`: the new
switch is one more byte (`___swift_memcpy459_8` became `460`, the
switches' `51` became `52`), which changes `VMConfig`'s and `VMState`'s
value witnesses, `VM.init`, `ShellVM.init`, `Headless.run`, `test` and
`configs`, `KernelRun`, `FuzzEntry.image` and `sourcesPath` (which
holds a `VMConfig` default). `VMConfig`'s stride and every later field's
offset are unchanged, which is why no checked function differs.

### Rule 3, the Mac's lateness after

`work/lateness.txt` (raw `work/lateness/`): S3 (the S1 build of d956a23)
and A (10de449, `work/a`) interleaved, 5 runs each, the release `kajo
test` beside twelve loops, 271 of 271 every run, 12 of 12 loops alive:

| side | delaysFired | delayLateMaxUs | late10ms | late100ms |
|---|---|---|---|---|
| S3 | 1545, 1547, 1560, 1558, 1555 | 11666, 11109, 7762, 10023, 9209 (median 10023) | 1, 1, 0, 1, 0 (median 1) | 0 in all |
| A | 1533, 1544, 1525, 1549, 1544 | 10539, 10130, 10303, 23424, 9470 (median 10303) | 1, 1, 1, 1, 0 (median 1) | 0 in all |

maxUs: 10303 <= 10023 + 1852; late10ms: 1 <= 1 + 1; late100ms: 0 <= 0 +
1. **Not worse** by the rule. One A run's maximum (23.4 ms) is the
largest of the 20 runs of either side; one A run's delaysFired (1525) is
more than 1 percent from its side's median (1544), reported, not dropped.

### The gates

`scripts/check-tier.sh --dry-run origin/master` on 6973f18 named the core
tier, chosen by `External.swift`, `VM.swift` and `VMConfig.swift`, 21 gates
(`check-dry-run.txt`; no gate script changed, so no `check-tier-test`).
`KAJO_CHECK_OUT=~/kajo-scratch/delay-queue/check just check origin/master`
on 6973f18 (the code of 10de449 and this doc): `check/gates.log`, last
line `2026-11-30 18:37:22 6973f18 check-tier done core failed=0 8000s`,
every gate `rc=0` and `leftover=0`, swift.org 6.4.2 on every line.

| gate | here (s) | baseline 44e75bb (s) |
|---|--:|--:|
| clean-build | 20 | 20 |
| swift-test-load | 367 | 360 |
| tsan-load | 2676 | 2586 |
| ios-check | 19 | 19 |
| arc-check | 61 | 14 |
| seeded | 218 | 223 |
| golden | 77 | 73 |
| native-golden | 164 | 163 |
| native-kernel-test | 91 | 92 |
| native-cc | 41 | 40 |
| test-release | 197 | 189 |
| model-check | 35 | 35 |
| soak | 60 | 63 |
| fuzz | 669 | 666 |
| apps | 131 | 142 |
| kernel-test | 132 | 132 |
| linux | 755 | 690 |
| new-check | 279 | 280 |
| ab | 336 | 335 |
| matrix-mac | 807 | 802 |
| matrix-iphone | 864 | 857 |
| all | 8000 | 7812 (with `check-tier-test`, 31) |

`arc-check` took 61 s against 14; a reading, not checked: the new switch
changed `VMConfig`, which nearly every file of the core reads, so its
incremental release build recompiled more. Its checks passed. The VM shard
of both test gates ran 506 tests in 7 suites (504 in 6 before: the two new
tests and the suite `GlobalQueuesFull`); `tsan-load` 0 ThreadSanitizer
reports in its five shards. The margins table (`check/margins.md`) has the
three new names, the largest fraction 0.01 (`delay.globalQueueFull`,
`delay.manyVMsGlobalQueuesFull`). The fuzzers: kasm 2040368, snapshot
3130161, syntax 802316, protocol 1546825 runs, each `build=ok`.

The Linux gate (`check/linux.txt`): `linux: ok build=2s:0 golden=30s:0
kernel-test=19s:0 vm-tests=330s:0 vm-tests-load=327s:0`; both VM pieces
`tests=510 shards_passed=3/3 rows_skipped=0 findings_skipped=2
failed_tests=0 tsan_reports=0 kajo-linux-rows rows=0 findings=2` (508 and
`findings_skipped=3` before). The guard test, the broken variant and the
23 VMs passed in both pieces (the pieces' logs kept in
`check-linux-logs/`). The loaded piece does not print its loops alive (a
known gap of decision 63).

**The aligned A/B** (`check/ab.txt`, d956a23 against the head) beside the
start against itself (`work/ab-self.txt`, raw `work/ab-self-bench.txt`: a local clone at d956a23
in the scratch directory running its own `scripts/ab.sh d956a23`, so both
sides are d956a23). At 1 worker every head row (0.991 to 1.007) is inside
the start's own spread (0.981 to 1.008). At 8 workers 16 of 18 are inside
the start's spread (0.955 to 1.077) and two are not: `fib` 0.952 (faster)
and `ivars` 1.096 (slower). The instructions ratio is 0.999 to 1.003 on
every row of both tables, and `ivars` at 8 workers reads 1.003 in both;
0 of the checked functions differ (above). Read as placement and the
8-worker noise the foundations module recorded (0.965 to 1.087 for
identical code), not shown.

**The matrices** (`check/matrix-mac.txt`, `check/matrix-iphone.txt`,
`shell-report.py --bar`, 153 rows each) against the baseline
(`~/kajo-scratch/linux/check/bar.txt`), the `all` row:

| column | Mac here | Mac baseline | iPhone here | iPhone baseline |
|---|---|---|---|---|
| launches failed, checksums not ok | 0, 0 | 0, 0 | 0, 0 | 0, 0 |
| rows missing frames, frames missed | 6, 3595 | 6, 3598 | 6, 3589 | 6, 3588 |
| fallbacks, unjustified | 0, 0 | 0, 0 | 0, 0 | 0, 0 |
| stalls (longest ms) | 729 (24.51) | 660 (24.12) | 0 | 0 |
| sweep stops, young on main, host's nursery | 0, 0, 0 | 0, 0, 0 | 0, 0, 0 | 0, 0, 0 |
| main flips, main waits | 714, 0 | 714, 0 | 366, 0 | 366, 0 |
| longest stop ms | 14.17 (scavenge, ring stw) | 13.27 (scavenge, ring stw) | 15.87 (scavenge, mainload storm stw) | 15.76 (scavenge, ring stw) |
| longest wait for a safepoint ms | 0.37 (scavenge, w3/stopper) | 0.53 (scavenge, w2/poll) | 6.82 (scavenge, marker/poll) | 5.42 (scavenge, marker/poll) |

The frames missed are the hog rows (3579 and 3576 of 3600, as before) and
the ring rows under the stop-the-world oracle (16 and 13). Level in every
column by reading; no column has a rule of its own here.

### The bar, item by item (the ones not met first)

5. **Not met in one part.** `just arc-check` passes; the function diff
   names the functions that differ (`startDelay`, `VMLife`'s members and
   every `VMConfig` copy, none of the checked ones); the A/B is inside the
   start's own spread at 1 worker and for 16 of 18 rows at 8 workers, with
   `fib` (0.952) and `ivars` (1.096) at 8 workers outside it; the
   instructions ratio is beside every row.
1. Met. Linux: 10 of 10 alone (and 10 of 10 beside twelve loops,
   `work/linux-head/runs.txt`), passed in `vm-tests` and `vm-tests-load`,
   `findings_skipped=2`.
2. Met. Mac: 10 of 10 alone, 3 of 3 beside twelve loops, 3 of 3 under the
   sanitizer and twelve loops (0 reports).
3. Met. The broken variant fails where rule 2 said (both systems): its
   suite test found it in every run on both systems and in every test
   gate.
4. Met. Rule 3: not worse.
6. Met. The idle tests pass; the sample shows no thread of the queue.
7. Met. `failed=0`, every gate `leftover=0`; both matrices level with the
   baseline by reading.
8. Checked at the hand-back (the hand-back says what was found).

### Starting positions, right or wrong

1. Right, on both systems: (b) and (c) fired 5 of 5 with every global
   queue full on Linux and on the Mac.
2. Neither of the brief's two cases: the probe's (a) fired in neither case
   on the Mac. Why decision 57's test passed is not established; its
   spinners did not hold the default queue the way the probe does.
3. Right, and more: the Mac has the fault too. The changed test fails 3 of
   3 on the starting commit on both systems.
4. Wrong by the rule: one queue for the process, not one per VM.
5. User-initiated as recommended; in a command-line process on the Mac the
   queue's thread ran at priority 31 (the priority a default-QoS thread
   also gets there, the probe's (d)); on Linux at nice 0 to 10.
6. Right: no thread of the queue at idle; the idle tests pass.
7. Right: not worse by rule 3.
8. Partly wrong: besides `startDelay` and `VMLife`, every function that
   copies a `VMConfig` differs, because the switch is one more byte of it.
   The checked functions do not.

### Deviations

- The cost of one queue per VM was measured with 23 serial queues in the
  probe, not 23 VMs of a scratch build (rule 1c says so).
- The probe's (d) uses pthread's mutex and condition directly, not the
  platform module's types: the probe is outside the package.
- `FullGlobalQueues`'s first "full" also required a spinner on every
  queue; it was relaxed to the rule's canaries before any counted run
  (the strict runs are kept apart).
- The three tests that fill the queues are one serialized suite, which the
  brief did not name.
- The guard test's lines carry the spinners per queue; its bound and its
  margin name are unchanged.
- The Linux runs of single tests used `scripts/lxp.sh` (the brief's form:
  `kajo-linux-probe-<pid>`, `--rm --network none` under `gtimeout`, the
  repository read-only at /src and `.build/linux` at /build). The start's
  tree for Linux was a `git archive` of d956a23 with the changed test,
  under `.build/linux/dq-start`, removed at the end.

### Not done

- The Linux sanitizer pieces (not this module's).
- A start-against-itself A/B before the tier: it was run after, once.
- The probe on the iPhone or the iPad; the iOS app's Delays were not
  measured. `just ios-check` and `just apps` build the change for iOS.

### Found and not this module's

- `just arc-check` names six functions found in neither build here
  (`storeRefused`, `primReplace`, `copySlots`, `nonLocalReturn`,
  `attemptToModifyFromStore`, `attemptToModifyFromPrimitive`); decision 62
  named four.
- With the process's one serial queue, Delays that fall due at once run
  one after another; the lateness counter's test read a mean of 32.8 ms
  for 20 Delays of 30 ms once while the guard test held every queue full
  in the same process (`work/head/second.log`), 8.8 ms in another run
  (`first.log`). Under rule 3's load nothing was worse; a burst of Delays
  under CPU starvation was not measured on its own.
- Swift Testing's reported time for the guard test in the Linux VM piece
  was 114 s for a body of about 0.5 s: the cooperative pool (AGENTS.md's
  lesson), not this test.

### Open questions, with what was built

1. One queue per VM or one for the process? Built: one for the process, as
   part 1's rule chose (its cost per VM was measurable: 25 threads against
   3 on Linux when 23 queues' timers came due). Recommended: keep it.
2. The queue's quality of service. Built: user-initiated. Recommended:
   keep it.
3. Does the test fill every global queue? Built: yes. Recommended: yes.
4. Is decision 57's record corrected? Recommended: yes, by the main
   session in this module's record: the Mac's starting commit fails the
   changed test 3 of 3, and decision 57's guard test did not hold the
   default queue (11 of 48 spinners alone, 0 in most suite runs).

Large builds removed before the hand-back, their sizes in
`sizes-removed.txt` (the start's Linux tree and its build under
`.build/linux`, the probe's directory there, the two start builds and the
head's for rule 3, the function diff's two builds, the sanitizer build and
the start-against-itself clone).
