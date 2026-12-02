# Delays in the matrices: a row and two columns

## Status

Brief, 2026-12-02. The owner's answer to decision 64's question 3 ("Is a
burst of Delays under CPU starvation measured on its own?"), given on
2026-12-02 in the words "Choose the best possible options for the future".
The main session chose: not a measurement made once, but a row in every
matrix. The recommendation had been "not now; the lateness counter is on
every run line and the matrices are level". Read again for the answer, that
reason does not hold: no row of a matrix fires a Delay and no row carries
the counter (below).

## What it is

A Delay is the one timed wait a Smalltalk program has. Since the Delay
queue (decision 64) its timer fires while every thread of the process's
global queues is busy. Two things are still not measured anywhere outside a
test process on the Mac: how late a Delay's timer fires in an app under
load, and how late the Process that waited runs again. On the devices
neither has ever been read.

This module adds a row kind to the scenario matrix in which background
Processes wait on Delays for the whole window, alone and beside the storm,
and puts two numbers of every row into the report and its `--bar`: how late
the timers fired (the VM's counter) and how late the waiting Processes ran
again (measured in Smalltalk). After it, every core-tier run and every
weekly run reads Delays on the Mac and on the devices.

It is a measurement module. It changes no code under the core directories
and it fixes nothing it finds. A late Delay is a finding with its record.

## What is known

Check these before building on them.

- The shells' rows take their counters from `ShellVM.collectorReport`
  (`Sources/KajoVM/Shell/Shell.swift:768`), written as `gc_<name>` in
  `Sources/KajoShellCore/Scenario.swift` (near line 522). The Delay
  lateness is not in that report. It is on `kajo run`'s line only
  (`Headless.delayLatenessFields`, `Sources/KajoVM/Headless.swift:474`,
  from `VM.delayLateness`, `Sources/KajoVM/Workers/VM.swift:134`).
- The matrices of the last core tier
  (`~/kajo-scratch/delay-queue/check/matrix-mac/` and `matrix-iphone/`,
  6973f18): 0 rows with a field named `delaysFired`; the only fields with
  "Delay" in their name are `gc_freeDelayMeanMs` and `gc_freeDelayMaxMs`,
  which are the epoch frees'. `apps/Shared/smalltalk/` has no `Delay`.
- The loads are in `apps/Shared/smalltalk/Shell-Bench/ShellBench.class.st`:
  `startLoad:workers:` forks one Process for each background worker at
  priority 1; `storm` builds and drops trees for ever. The scenario's
  arguments are read in `Scenario.swift` (`mainalloc=`, `mainwork=`,
  `events=`, `hog=`); the result line is built there.
- The matrix: `scripts/shell-matrix.sh` (parts `drift golden scenarios
  events hog mainload drift`, 153 rows), `scripts/shell-report.py` (the
  tables, `--bar`, `KNOWN_FILES`, `unknown_files`), the fixtures of its
  test in `scripts/check-tier-test.sh` (near line 334). Times in the last
  core tier: `matrix-mac` 807 s, `matrix-iphone` 864 s
  (`~/kajo-scratch/delay-queue/check/gates.log`).
- On the Mac, in a release `kajo test` beside twelve busy loops, a Delay's
  timer was at most 10.3 ms late in the median of five runs and 23 ms in
  the worst run (`docs/decisions/64-delay-queue.md`, rule 3). That is a
  command-line process, whose user-initiated threads run at priority 31;
  an app's run at 37 (the lesson "A QoS override is worth what the
  process's ceiling lets it be").
- On one serial queue Delays that fall due together fire one after
  another (decision 64, "Found").
- Since 6f64f47 a change to `scripts/shell-matrix.sh` or
  `scripts/shell-report.py` owes the gate `matrix-mac` as well as
  `check-tier-test` (`script_owes` in `scripts/check-tier.sh`).

## Starting positions

To be measured in part 1. Say where one was wrong.

1. Background Processes that each wait on a Delay in a loop (tickers) can
   fire a thousand Delays or more in a 10 s window without being a load
   themselves: under a twentieth of one worker's CPU in the idle row.
2. The lateness a program sees is the Process's, not the timer's: the
   time from the Delay's due time to the first instruction after `wait`.
   Beside the storm it is larger than the timer's lateness, because the
   woken Process waits for a worker. The kernel has a clock a ticker can
   read for this; find it (`Delay>>noteRemainingAt:` reads one).
3. A ticker at a priority above the storm's 1 runs again within a
   millisecond of its signal on the Mac; at priority 1 it waits for a
   slice. The row uses the priority a program would use for a timed task;
   measure both before choosing.
4. On the Mac the timer's lateness beside the storm stays under 1 ms in
   the median and under 20 ms at the most. On the iPhone the storm's five
   workers fill the performance cores and the timer's queue shares what
   is left; the numbers there are not known.
5. A burst (a hundred Delays due in the same millisecond) shows the
   one-after-another cost of the serial queue as a longer tail than
   tickers spread in time. One of the two shapes is enough for the row;
   measure both once before choosing.
6. The new rows do not move the old rows' bar columns.

## Parts

1. **Instrument and measure; choose nothing before the rule.** Put the
   Delay lateness into `collectorReport` (so every row carries it), add the
   ticker load to `ShellBench` behind launch arguments (the count of
   tickers, the wait in milliseconds, the priority, spread or burst), and
   have the tickers keep the Process's lateness (count, mean, longest, how
   many over 10 ms and over 100 ms) for the result line. Then, on the Mac
   and on the iPhone (and on the iPad if `xcrun devicectl list devices`
   shows it; say which were there): the idle scenario and the storm, with
   three or four ticker settings, three runs each, interleaved, each device
   line with its thermal state. Write the rule that chooses the row's
   setting to a file, with its time, before the first row is read: the
   smallest setting that fires a thousand Delays or more in every run of
   the storm row while position 1 holds in the idle row. A table for each
   machine.
2. **The row kind.** A part `delays` in `scripts/shell-matrix.sh`, in the
   default parts before the last `drift`: the idle scenario with the
   tickers (the control: what the queue and the scheduler cost with the
   CPU free) and the storm with the tickers, under `young=offload`, RUNS
   runs each, into `delays.txt` (six rows a matrix by default). In
   `device-rows.sh` and the weekly run if they name parts.
3. **The report.** `scripts/shell-report.py`: `delays` in `KNOWN_FILES`, a
   table of the `delays` rows (the medians and every launch), and in
   `--bar` two columns over every row: Delays fired, and Delays late as
   the longest timer lateness and the longest Process lateness in ms, with
   the counts over 10 and over 100 ms. A row that fired no Delay reads 0
   and a dash, never a blank that could be read as "not late". A value the
   report does not know is UNKNOWN.
4. **The after matrices** on the Mac and the iPhone (and the iPad if
   attached), `--bar` over every row, beside the last core tier's
   (`~/kajo-scratch/delay-queue/check/matrix-mac` and `matrix-iphone`) for
   the old 153 rows. The devices through `scripts/device-rows.sh` only,
   never while a gate or another measurement runs.
5. **The doc**: "As built" at the end of this file, every number with its
   file.

## Tests

- `scripts/check-tier-test.sh`: a fixture with `delays` rows asserts the
  table and both `--bar` columns; a fixture row with a Delay late over
  100 ms asserts it is shown; a row with no Delay field at all (an old
  matrix) is read without an error and is not counted as late.
- A `ShellTests` case: a headless host with the ticker arguments runs
  until the counter has seen Delays fire (no wall-clock assertion), and
  the report it answers carries the lateness fields.
- A kernel-side or shell-side check that the Process lateness is never
  negative and that its count equals the tickers' completed waits.
- Broken variants, named in the doc: the report with the lateness fields
  left out of `collectorReport` (the `ShellTests` case fails), and the
  `--bar` reader made to drop a late row (the fixture test fails). A
  variant that is not a test switch is run by hand from a copy and never
  committed.
- A changed gate script is run once on its own before the tier.

## The bar

1. On each machine every `delays` storm row fires a thousand Delays or
   more, or the doc says what the rule allowed.
2. Every row of the after matrices: 0 failed launches, 0 wrong checksums,
   0 unjustified fallbacks.
3. The old 153 rows' bar columns are those of the last core tier within
   the spread of three runs; a difference is named with its row.
4. The timer's and the Process's lateness are reported as measured, with
   each launch's thermal state and, on the devices, the QoS and the
   priority the timer queue's thread got if it can be read without code
   under the core directories. A late Delay is a finding, not a failure.
5. The idle rows say what a Delay costs with the CPU free.
6. No file under the core directories changes
   (`scripts/check-tier.sh --dry-run origin/master` names the Swift tier).
7. The tier's gates pass on the final code commit in one log, the gate
   `matrix-mac` among them.

## Rules of the house that bind here

From `AGENTS.md`; read each in full there.

- A row that is meant to show a cost is checked to reach the cost.
- A load's default is measured for what it leaves of the turn before a
  row is built on it.
- A rule written before the numbers is committed, or copied with its
  time, before the numbers are run.
- A summary that classifies a field lists the field's every value first.
- A device comparison is read with each block's thermal state; a before
  and after on a device is run in both orders.
- A QoS override is worth what the process's ceiling lets it be: probe
  the priority a thread got before reasoning from its QoS.
- Timestamp events with the time they happened, never the time they were
  enqueued.
- A test that asserts an edge was crossed drives the system to the edge.
- A module that removes "never" says what it leaves of "late".
- A hand-back answers the question asked; the rows may hold another
  answer. After any device run, tabulate the bar's columns over every row.
- A changed gate script is run once on its own before the gate run.

## Not in this module

- Any change under the core directories. If the lateness cannot reach the
  row without one, stop before making it and say so.
- Any fix: the queue's QoS, a second queue, the scheduler's wake of a
  Process, the timers of the host's event loop.
- Delays on the main worker's Processes and the host's own timers
  (`UIEventLoop`); they are another path.
- Linux.

## Deliverables

- The code and tests above, committed as the work goes; part 1 in a
  commit of its own.
- This file's "As built": the rule and its time, the tables, the bar item
  by item with the ones not met first, each starting position right or
  wrong, deviations, not done, found and not this module's, the open
  questions with what was built.
- `~/kajo-scratch/delay-row/`: the raw rows of part 1 and of the after
  matrices, the tier's `check/`.

## Open questions

Build the recommended option; bring the decisions back.

1. Does the `delays` part run in every matrix (the core tier's two and
   the weekly run's three), about a minute more a machine? Recommended:
   yes; a row that runs once is the one-off measurement the answer chose
   against.
2. Two columns in `--bar`, or one? Recommended: two (fired, and late with
   both latenesses), so that "no Delay" and "no late Delay" stay apart.
3. If a device row shows the Process's lateness over a frame (8.3 ms at
   120 Hz) at the median, is that a module? Recommended: bring the row
   and its record first; the decision is the owner's.

## As built

In progress (the build agent, 2026-12-02). Sections follow as the parts land.

### Part 1: the instrument and the rule

Built: the timers' lateness in `ShellVM.collectorReport` (every row carries
`gc_delaysFired`, `gc_delayLateMeanMs`, `gc_delayLateMaxMs`, `gc_delaysLate10ms`,
`gc_delaysLate100ms`), `ShellVM.onDelayQueue(timeoutNs:_:)` (a block on the
Delays' timer queue, so a host reads the QoS and priority its thread got),
the ticker load in `ShellBench` (`startTickers:ms:priority:burst:`, `tick:ms:first:burst:`,
`note:in:hist:`, `stopTickers`, `tickersEnded`, `tickerReport`) and the
scenario's launch arguments `tickers=`, `tickms=`, `tickpri=`, `tickburst=`
with the line's `tickers= tick_ms= tick_pri= tick_burst=`, `delayq_*` and
(with tickers) `delay_*` fields.

The rule, written at 2026-12-02 23:03:38 EET before any part-1 row was read
(`~/kajo-scratch/delay-row/part1/rule.txt`, its time and hash in
`rule-time.txt`), copied here whole and committed with part 1:

```
The Delay row's rule (docs/modules/delay-row.md, part 1), written before any
part-1 row is read. Only work/try1.txt (one idle launch, 3 s, 10 tickers of
10 ms, a smoke test of the fields) was read before it, and it is not a
part-1 row.

Launches, on each machine (Mac, iPhone, iPad if attached), three runs,
interleaved (for each run: every setting below, idle then storm), each
launch `mode=scenario young=offload workers=W seconds=10` (W = 7 on the Mac,
5 on a device, the matrix's own), scenario idle and storm:
  C   no tickers (the control)
  S1  tickers=10  tickms=100 tickpri=2 tickburst=0   (about 100 Delays/s)
  S2  tickers=20  tickms=100 tickpri=2 tickburst=0   (about 200/s)
  S2p tickers=20  tickms=100 tickpri=1 tickburst=0
  S3  tickers=10  tickms=10  tickpri=2 tickburst=0   (about 1000/s)
  S4  tickers=100 tickms=100 tickpri=2 tickburst=1   (bursts of 100, about 1000/s)
  S4p tickers=100 tickms=100 tickpri=1 tickburst=1

Counts are over the tickers' whole life in a launch (warm-up 1 s plus the
10 s window, about 11 s), as the gc_ fields are: "a thousand Delays in a
10 s window" is read as delay_waits >= 1100 in the launch.

The rule. Among the settings at priority 2 (S1, S2, S3, S4), in the order
of their nominal rate and then spread before burst (S1, S2, S3, S4), the
row's setting is the first one that, on every machine measured:
  (a) fires delay_waits >= 1100 in every run of the storm row, and
      gc_delaysFired equals delay_waits in that run (every ticker ended);
  (b) holds starting position 1 in the idle row: workers_cpu_ms (the
      background workers' CPU in the 10 s window) under 500 ms (a twentieth
      of one worker) in every run;
  (c) launches without a failure in every run of both rows.
Priority: the row runs at priority 2 (the kernel's priority for UI and
timed work, above the storm's 1) when that setting passes; the p settings
are measured for starting positions 3 and 5 only and choose nothing,
unless no priority-2 setting passes and its p counterpart does.
If no setting passes on some machine, the row takes the first setting that
passes (a) and (c) on every machine, and the doc says which machine failed
(b) and by how much. If none passes (a), the row takes S3 and the doc says
what the rule allowed.
One setting for all machines (no per-machine value) unless the only way to
pass is a per-machine one; then the smallest per machine, said.
```
