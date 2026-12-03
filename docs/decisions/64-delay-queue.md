# The Delay queue

The owner's answer to decision 63's question 10 (2026-11-30: "Ok, do delay
queue first, then the other one"). Briefed and built 2026-11-30
(`docs/modules/delay-queue.md`, with "As built"). Core tier. The module's
final code commit is 10de449; the tier ran on 6973f18 (10de449's code and
doc text) and the doc's last commit is 39e3e24.

A Delay's timer is armed on one serial queue of the process, not on the
process's shared global queue. Before, a Delay never fired while every
thread of the global queues was busy, on Linux and, as this module found,
on the Mac too.

## Not met, and not verified, said first

- The bar's item 5 is not met in one part. Two 8-worker rows of the
  aligned A/B lie outside the start's own spread (0.955 to 1.077): `fib`
  0.952 and `ivars` 1.096 (`~/kajo-scratch/delay-queue/check/ab.txt`
  against `work/ab-self.txt`). The other 16 rows are inside it, every
  1-worker row is (0.991 to 1.007 against 0.981 to 1.008), the instructions
  ratio is 0.999 to 1.003 on every row, and no function `just arc-check`
  names differs between the two builds. The main session read the two
  tables row by row: the start against itself shows the same pattern at 8
  workers as the start against the head (`arith` 1.077 and 1.053, `fib`
  0.955 and 0.952, `ivars` 1.071 and 1.096, `sends` 0.959 and 0.971,
  `st-closures` 1.066 and 1.065, `storeheavy` 1.048 and 1.069). The
  pattern belongs to the A/B's second side, whatever code it holds. Its
  cause is not established.
- The start-against-itself A/B was run after the tier, once, not before.
- `arc-check` took 61 s against 14 in the baseline. The agent reads it as
  a larger rebuild after `VMConfig` changed; the gate's output holds no
  build lines, so this is not checked. Its checks passed.
- Why decision 57's guard test passed on the Mac is not established (see
  "Decision 57 corrected").
- Not measured: Delays on the iPhone or the iPad outside the matrices; the
  sanitizer on Linux; a burst of Delays that fall due together under CPU
  starvation, on its own.
- That the Delays had fired before the idle VM was sampled is read from
  the kernel's order, not from a counter.

## What was built

- `startDelay` (`Sources/KajoVM/Processes/External.swift`) arms each timer
  with `asyncAfter` on `VMLife.delays`, which is `VMLife.processDelays`:
  one serial `DispatchQueue` for the process, label `kajo-delays`, quality
  of service user-initiated, a `static let` made at the first Delay. The
  rest of the timer is as it was: it holds the life cell, `timerFired`
  decides under the cell's lock, the lateness is noted. No new lock. The
  seeded build's refusal of a Delay is unchanged.
- `VMTestSwitches.delaysOnGlobalQueue` is the broken variant: the timers
  go on the default global queue again. It has its row in
  `SwitchTableTests` and a suite test on both systems.
- `Tests/KajoVMTests/Processes/DelayQueueTests.swift`: `FullGlobalQueues`
  holds every global queue full (48 spinning blocks on each of the five
  queues and a canary on each; the queues are full while no canary has
  run). The serialized suite `GlobalQueuesFull` holds
  `aDelayFiresWhileTheGlobalQueueIsFull` (changed to fill every queue),
  `theBrokenVariantsDelayWaitsForTheGlobalQueue` and
  `manyVMsEachGetTheirDelaysWhileTheGlobalQueuesAreFull` (23 VMs, 4 Delays
  each).
- The row `DelayQueueTests.aDelayFiresWhileTheGlobalQueueIsFull` left
  `linuxFindings`. Two findings stay there.

## Numbers

All paths are under `~/kajo-scratch/delay-queue/`.

The three rules were written at 15:35:16 on 2026-11-30 (`part1/rules.txt`,
a copy with its time and its hash beside it) and committed as 4251980 at
15:35:24. The first file with a count is `part1/probe-mac.txt`, 15:39:55.

The probe (`scripts/probe.swift`, `part1/probe-table.md`; raw
`part1/probe-mac.txt`, `probe-mac-a2.txt`, `probe-linux.txt`) arms one 50 ms
timer in each form while the named global queues are held full. Each cell
is the runs of 5 in which the timer's block ran while no canary had run.

| form | Mac, every queue | Mac, default queue | Linux, every queue | Linux, default queue |
|---|---|---|---|---|
| (a) `asyncAfter` on the global queue | 0 | 0 | 0 | 0 |
| (a2) the same, armed from a default pthread | 0 | 0 | 0 | 0 |
| (b) `asyncAfter` on a serial queue | 5 (0.74 to 5.22 ms late) | 5 (0.21 to 6.21) | 5 (2.26 to 26.59) | 5 (0.59 to 0.85) |
| (c) a timer source on a serial queue | 5 (0.93 to 4.82) | 5 (1.58 to 10.12) | 5 (0.98 to 27.86) | 5 (0.62 to 1.79) |
| (d) a thread waiting on a condition | 5 (0.33 to 5.31) | 5 (2.55 to 9.44) | 5 (1.05 to 3.56) | 5 (0.78 to 1.70) |

Rule 1 chose (b), the first form that fires 5 of 5 on both systems.

Rule 1c chose one queue for the process. With 10 timers of 2 s on each of
23 serial queues or on 1, the process's thread count when the timers came
due (medians of 3; `part1/cost-mac.txt`, `cost-linux.txt`):

| system | 1 queue | 23 queues |
|---|---|---|
| Mac | 3 | 7 |
| Linux | 3 | 25 |

The guard test, each run its own process (the main session counted each
file again):

| system | commit | alone | beside twelve loops | sanitizer and twelve loops |
|---|---|---|---|---|
| Mac | d956a23 with the changed test | 0 of 3 | 0 of 3 | not run |
| Linux | d956a23 with the changed test | 0 of 3 | 0 of 3 | not run |
| Mac | 10de449 | 10 of 10 | 3 of 3 | 3 of 3, 0 reports |
| Linux | 10de449 | 10 of 10 | 10 of 10 | not run |

Every failing run reads `ended=false fired=0` after 20 s with
`canariesRan=none` (`part1/test-start-mac/alone.txt`, `load.txt`,
`part1/test-start-linux.txt`). Every head run reads `full=true ended=true
whileFull=true canariesRan=none fired=1`; the Delay was 1.0 to 10.0 ms
late on the Mac (`work/mac-head/`, `work/linux-head/runs.txt`). Twelve of
twelve loops were alive at the end of every loaded run.

The broken variant in the tier's gates
(`check/bundles/swift-test-load.vm.txt`): `delay-queue broken full=true
firedWhileFull=0 waitingWhileFull=true canariesRan=none ... ended=true
fired=1 lateMaxMs=952.053667`. The 23 VMs there: `delay-queue vms=23
perVM=4 full=true ended=true canariesRan=none ms=50.728083 ... fired=92
lateMaxMs=1.358916`. `scripts/broken-variants.sh delay-end`:
`broken-variant: delay-end expect=fail rc=1 4s ok`
(`broken/broken-variants.txt`).

Rule 3, the Mac's lateness beside twelve loops (the release `kajo test`,
5 interleaved runs a side, 271 of 271 in every run; `part1/lateness.txt`,
`work/lateness.txt`):

| side | `delayLateMaxUs`, median (runs) | `delaysLate10ms`, median | `delaysLate100ms`, sum |
|---|---|---|---|
| start S1 | 11859 | 1 | 0 |
| start S2 | 13711 | 2 | 0 |
| start S3 | 10023 (11666, 11109, 7762, 10023, 9209) | 1 | 0 |
| head A | 10303 (10539, 10130, 10303, 23424, 9470) | 1 | 0 |

By the rule (the start's own spread: 1852 µs, 1, 1) the lateness is not
worse. One head run reached 23.4 ms, the largest of the 20 runs. This load
does not reach decision 57's loaded-sanitizer lateness (up to 259 ms), and
this module does not claim to change it: it removes "never fires", not
"fires late when the CPU is taken".

The idle cost: the idle tests read `cpu ns per worker [0, ...] wakeups 0`
(`work/idle/idle-test.log`), and a sample of an idle VM after two Delays
shows five threads, none of the queue (`work/idle/sample-idle.txt`).

The function diff of d956a23 against 10de449 (`work/fndiff.txt`): 0 of the
functions `just arc-check` names differ; 34 changed, 34 added, 23 removed
elsewhere: `startDelay` (239 to 268 instructions), `VMLife`'s new members,
and every function that copies or builds a `VMConfig`, which is one byte
larger (its stride and every later field's offset are unchanged).

## Gates

`~/kajo-scratch/delay-queue/check/gates.log`, last line `2026-11-30
18:37:22 6973f18 check-tier done core failed=0 8000s`; the baseline is
`~/kajo-scratch/linux/check/` on 44e75bb, 7812 s with `check-tier-test`
(31 s), which did not run here because no gate script changed. Every line
names 6973f18, swift.org 6.4.2, `rc=0` and `leftover=0`.

| gate | here (s) | baseline (s) |
|---|--:|--:|
| swift-test-load | 367 | 360 |
| tsan-load | 2676 | 2586 |
| arc-check | 61 | 14 |
| seeded | 218 | 223 |
| test-release | 197 | 189 |
| fuzz | 669 | 666 |
| apps | 131 | 142 |
| linux | 755 | 690 |
| matrix-mac | 807 | 802 |
| matrix-iphone | 864 | 857 |

Every other gate is within 4 s of the baseline. The VM shard runs 506
tests in 7 suites (504 in 6 before); the other shards 178, 3, 2 and 39 as
before; 0 ThreadSanitizer reports in the five shards of `tsan-load`. The
fuzzers each say `build=ok`: kasm 2040368, snapshot 3130161, syntax 802316,
protocol 1546825 runs. The margins table has no THIN and no PAST row, as
the baseline; the three new names use at most 0.01 of their bounds.

The Linux gate (`check/linux.txt`): `linux: ok build=2s:0 golden=30s:0
kernel-test=19s:0 vm-tests=330s:0 vm-tests-load=327s:0`; both VM pieces
`tests=510 ... findings_skipped=2 failed_tests=0 ... kajo-linux-rows rows=0
findings=2` (508 tests and `findings_skipped=3` before).

## Verified by the main session

From the files, not from the hand-back: the six commits, their trailers
and that 6973f18 to 39e3e24 changes the doc only; the working tree clean
and no process or container of Kajo alive; every line of `gates.log`; the
test counts and the sanitizer report counts of the ten shard outputs; the
rules' file times against the first count file; every run of the guard
test on both commits and both systems; the broken variant's and the 23
VMs' lines in both test gates; decision 57's `spinning=11 of 48`, three
of three files; the A/B table beside the self table, row by row;
`shell-report.py --bar` over both matrices and both baselines, every
column.

The matrices, the `all` row: the Mac missed 3595 frames against 3598 (the
hog rows and the oracle's ring rows, as before), 0 fallbacks, 729 stalls
(24.51 ms longest) against 660 (24.12), longest stop 14.17 ms against
13.27; the iPhone missed 3589 against 3588, 0 fallbacks, 0 stalls, longest
stop 15.87 ms against 15.76, longest wait for a safepoint 6.82 ms against
5.42, the marker the last parker in both. Level in every column.

One claim of the hand-back does not hold as written. It says `just
arc-check` "asks for six functions it never finds", `nonLocalReturn`
among them; the gate's own output of this run lists `nonLocalReturn` with
262 instructions. The six are what the function diff's tool could not
pair, not what the gate does not find. The gate's own list is the next
follow-up's first step.

## Decision 57 corrected

Decision 57 recorded that a Delay fires on the Mac while the global queue
is full, and for that reason did not build the queue the owner had
approved. Its guard test queued 48 spinning blocks on the default queue;
its three runs alone printed `spinning=11 of 48`
(`~/kajo-scratch/known-faults/part1/item1/full-queue-before/`), and the
agent reads 0 of 48 in 27 of 32 suite lines. The test did not hold the
queue. With every global queue held full and a canary on each, the
starting commit's Delay never fired in 20 s on the Mac, 6 runs of 6, and
the probe's form (a) did not fire with only the default queue held full
either, 0 of 5.

So the Mac had the fault. Decision 57's other measurement stands: the
trial queue changed nothing in how late a Delay fires under CPU load.
Decision 63's "on Linux, where libdispatch runs a timer's block on the
global queue's threads" described both systems. Two lessons in `AGENTS.md`
carry a note to this record.

## Decided

By the rules written first, and the owner may reverse each:

- The form is `asyncAfter` on a serial queue.
- One queue for the process, not one for each VM. The brief's starting
  position was one for each VM, in the life cell. The queue is a constant
  of the process, not reached through a VM's state; it is immutable and
  holds no thread while nothing is queued on it.
- The queue's quality of service is user-initiated. In a command-line
  process on the Mac its thread ran at priority 31, the priority of
  default busy loops there; on Linux at nice 0 to 10.
- The test fills every global queue.

## Deviations

- The cost of one queue for each VM was measured with 23 serial queues in
  the probe, not with 23 VMs.
- A first form of "full" asked for a spinner on every queue. On the Mac
  the highest queue takes every thread the pool gives and the lower ones
  start none, so it read `full=false` with every canary waiting; it was
  put back to the rule's canaries before any counted run (the strict runs
  are kept in `part1/test-start-mac-strict-full/`).
- The three tests that fill the queues are one serialized suite. Side by
  side in one process they took each other's threads
  (`work/head/first.log`).

## Found, and not this module's

- With one serial queue, Delays that fall due together run one after
  another. The lateness counter's test once read a mean of 32.8 ms for 20
  Delays of 30 ms while another test held every queue full in the same
  process (`work/head/second.log`), 8.8 ms in another run.
- The aligned A/B's second side reads a fixed pattern at 8 workers
  whatever code it holds (above). Not briefed.
- Swift Testing reported 114 s for the guard test in the Linux VM piece
  for a body of about 0.5 s: the cooperative pool, a known lesson.

## Open questions

1. One queue for the process, as the rule chose, or one for each VM as the
   brief first had it? Recommended: keep one for the process (25 threads
   against 3 on Linux when 23 queues' timers come due).
2. The queue at user-initiated? Recommended: keep it.
3. Is a burst of Delays under CPU starvation measured on its own?
   Recommended: not now; the lateness counter is on every run line and the
   matrices are level. A module when a device row shows Delays late.
4. Is the A/B's second-side pattern at 8 workers looked into? Recommended:
   yes, as a small measuring follow-up (the start against itself, the
   sides swapped), because every core module reads those rows.

## The owner's answer, 2026-12-02

To the four questions, and to decision 65's one: "Choose the best possible
options for the future". The main session chose for each, and the owner may
reverse each.

1. One queue for the process. Kept as built. An app holds one VM; the
   handler on the queue takes a lock and pushes a signal; a queue for each
   VM cost threads where a process holds many VMs.
2. The queue at user-initiated. Kept. A row that shows Delays late on a
   device is what would open it again.
3. Changed from the recommendation. Not a measurement made once: a row in
   every matrix that fires Delays alone and beside the storm, with the
   timer's lateness and the waiting Process's lateness in the row and in
   `--bar`, on the Mac and the devices. Read for this answer, the
   recommendation's reason ("the lateness counter is on every run line and
   the matrices are level") does not hold: the counter is on `kajo run`'s
   line only, the shells' rows take their counters from
   `ShellVM.collectorReport`, which leaves it out, and no scenario of the
   shells fires a Delay (0 rows with `delaysFired` in the matrices of
   6973f18; no `Delay` under `apps/Shared/smalltalk/`). Briefed as
   `docs/modules/delay-row.md`.
4. Yes. Measured the same evening: `66-ab-second-side.md`. The pattern
   came a third time on two builds of one commit, so it is not this
   module's; its cause is not decided.

## Since, 2026-12-03

Delays are measured in every matrix, on the Mac and the devices:
`68-delay-row.md`. No Delay was 100 ms late in any row. A 100 ms Delay's
timer fires about 4 ms late with the CPU free or beside the storm; the
queue's thread ran user-initiated at priority 37 in every launch.
