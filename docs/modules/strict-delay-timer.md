# A strict timer for a Delay, measured first

## Status

Brief, 2026-12-03. Decision 68 (the Delay row) asked: "Is a Delay's timer
made strict, as a module of its own?" The main session recommended yes,
measured first and decided by a rule written first. The owner answered on
2026-12-03 in the words "Yes, as recommended" (to the six questions of the
night's report, this one among them).

## What it is

A Delay is the one timed wait a Smalltalk program has. Its timer is armed
with `asyncAfter` on the process's Delay queue (`startDelay`,
`Sources/KajoVM/Processes/External.swift`). The Delay row measured that the
timer of a 100 ms Delay fires 4 ms late in the mean and 10 to 13 ms late at
the most, on the Mac, the iPhone and the iPad, with the CPU free or beside
the storm; a 10 ms Delay's timer is 0.8 ms late. A probe in a command-line
process on the Mac said why: the system holds back a timer that is not
strict, and a strict one fired 0.1 ms late.

This module measures what a strict timer buys and costs in the shells and
on the devices, and lets a rule written before the numbers decide whether a
Delay's timer becomes strict. What it buys is lateness removed. What it may
cost is wake-ups and energy: a strict timer is not joined with other timers
by the system. If the rule does not choose a strict form, the timer stays
as it is and the module's product is the measurement.

## What is known

Check these before building on them.

- `startDelay` (`External.swift`, near line 289) roots the Semaphore, counts
  the timer in `VMLife` (`armTimer`), and calls `asyncAfter(deadline:)` on
  `VMLife.delays` (the serial queue `kajo-delays`, user-initiated, one for
  the process; decision 64). The block reads the time and calls
  `VMRef.timerFired`, which notes the lateness (`DelayLateness`) and pushes
  the signal if the VM still lives (decision 46).
- The probe (`~/kajo-scratch/delay-row/leeway/probe.swift`, three runs,
  `run-1.txt` to `run-3.txt`, a command-line process on the Mac, each timer
  alone, n = 100 an arm). Mean lateness in ms:

  | wait | `asyncAfter` | a timer source, leeway 0 | a timer source, leeway 0, strict |
  |---|--:|--:|--:|
  | 10 ms | 3.2 to 3.6 | 3.4 to 3.5 | 0.08 to 0.18 |
  | 100 ms | 4.9 to 6.0 | 5.3 to 5.5 | 0.09 to 0.12 |

  The longest strict one was 6.0 ms once (10 ms wait, run 1) and under
  1.4 ms otherwise. No wait of a second or more was probed.
- The row as built (`docs/modules/delay-row.md`, "As built"): the part
  `delays` of every matrix runs the idle scenario and the storm with 20
  tickers of 100 ms at priority 2 under `young=offload`, three runs. The
  timer's mean lateness there is 4.1 to 4.4 ms on all three machines; the
  Process's (the ticker's clock) 4.3 to 5.4 ms. The Delay queue's thread got
  user-initiated, priority 37/37, in every launch.
- A Delay costs 80 to 200 µs of worker CPU with the CPU free (the same
  doc, starting position 1). What that is made of was not measured.
- A row of a matrix carries the process's energy (`ru_energy_mj`,
  `ru_penergy_mj`) and CPU. It carries no count of wake-ups. The power
  experiment (`experiments/power/RESULTS.md`) read idle and interrupt
  wake-ups from `proc_pid_rusage`; the shells' telemetry
  (`Sources/KajoShellCore/Telemetry.swift`) reads the same call for energy.
- The last core tier is `~/kajo-scratch/seeded-points/check-2/` (66ef0e4:
  `gates.log`, 7616 s; the A/B's table; `matrix-mac/` and `matrix-iphone/`
  with the `delays` rows, 159 rows each). The last Swift tier is
  `~/kajo-scratch/offload-test/check/` (98b4a27, 3669 s).
- The Linux gate's kernel tests print the Delays' lateness on their line
  (`delaysFired=`, `delayLateMaxUs=`); on Linux libdispatch arms timers
  another way and nothing about its lateness is known.

## Starting positions

To be measured in part 1. Say where one was wrong.

1. In an app, and on the devices, the timer's lateness is the system
   holding back a timer that is not strict, as in the command-line probe:
   a strict timer on the same queue fires within 0.3 ms of its due time in
   the mean on every machine.
2. The lateness of the present form grows with the wait and is not a fixed
   share of it (3.3 ms at 10 ms, 5 ms at 100 ms). At 1 s and at 10 s it is
   not known; measure both.
3. A timer source for each Delay costs no more worker CPU for a Delay than
   `asyncAfter` does (within a tenth).
4. With 20 tickers of 100 ms the process wakes about 200 times a second in
   either form, because each Delay is a wake-up of its own already. A
   strict form adds under a tenth to the idle `delays` row's energy.
5. The Process's lateness falls by what the timer's falls: beside the
   storm it becomes about 1 ms in the mean.
6. A VM with no Delay pending arms no timer in any form: the idle row
   without tickers has the same wake-ups and energy.
7. No row outside `delays` moves: none fires a Delay.
8. On Linux the strict flag compiles and the kernel tests' Delay line does
   not get worse.

## The forms

- **N**, the present form: `asyncAfter(deadline:)`.
- **S0**: a one-shot timer source on the same queue, strict, leeway 0.
- **SP**: a one-shot timer source on the same queue, strict, leeway one
  hundredth of the wait. A Delay is then at most about 1 percent late by
  the system's choice: 0.1 ms for 10 ms, 1 ms for 100 ms, 600 ms for a
  minute.

A form is chosen for a VM at its making (a value of its configuration,
copied into `VMLife` as `delaysOnGlobalQueue` is), so that one binary runs
all three and a before and after is rows of one launch block. The shells
take `delaytimer=now|strict|percent` and `kajo run` and `kajo test` take
`--delay-timer`; each prints the form on its line.

A timer source works only while something holds it (decision 69). The
source of a pending Delay is held until it fires and is let go when it has
fired, whether the VM lives or has ended.

## Parts

1. **Instrument, build the forms behind the switch, measure; choose nothing
   before the rule.**
   - Wake-ups in every row: the process's idle and interrupt wake-ups from
     `proc_pid_rusage`, as counts over the window, beside the energy
     fields (`KajoShellCore`, outside the core). In the `delays` tables of
     `scripts/shell-report.py`.
   - The three forms behind the configuration value, default N.
   - The probe again with waits of 10 ms, 100 ms, 1 s and 10 s and with SP
     as a fourth arm (by hand, in the scratch directory).
   - Write the rule to a file, with its time, before any row of the forms
     is read. Its shape is below; its bounds come from the base against
     itself (N twice), measured first.
   - Rows, on the Mac, the iPhone, and the iPad if `xcrun devicectl list
     devices` shows it (say which were there): for each form, the idle
     scenario without tickers, the idle scenario and the storm with the
     row's tickers (20 of 100 ms, priority 2), and the idle scenario and
     the storm with 10 tickers of 10 ms; three runs, the forms interleaved
     launch by launch, each device line with its thermal state. One ticker
     of 1 s and one of 10 s in a longer idle launch for position 2.
2. **Decide by the rule.** The form the rule chooses becomes the default.
   If it chooses none, N stays the default and parts 3 and 4 shrink to the
   instrument's own.
3. **The after matrices** on the Mac and the iPhone (the tier's gates) and
   the iPad if attached (`scripts/device-rows.sh`, never while a gate or
   another measurement runs): `shell-report.py --bar` over every row beside
   the last core tier's.
4. **The doc**: "As built" at the end of this file, every number with its
   file.

## The rule's shape

The agent writes the rule with its numbers before the rows of the forms
are read. The main session's starting values:

- A strict form **passes lateness** when the timer's mean lateness is
  under 0.5 ms (S0) or under 1 percent of the wait plus 0.5 ms (SP) in
  every run of the idle and the storm rows, at 10 ms and at 100 ms, on
  every machine measured.
- A strict form **passes cost** when, against N in the same launch block:
  the idle row without tickers has the same wake-ups and energy within
  the base's own spread; the idle row with the row's tickers has energy
  no more than a tenth higher, or the base's own spread if that is
  larger; a Delay's worker CPU is no more than a tenth higher; and no
  `delays` row misses more frames than N's worst run.
- The wake-ups of the rows with tickers are reported for each form and do
  not decide alone: a program that waits on a Delay has asked for a
  wake-up.
- **Order:** SP before S0. The default becomes the first form that passes
  both. If none passes, N stays, and the doc says which clause failed on
  which machine and by how much.
- One form for all machines.

A bound may be loosened to the base's own spread, never tightened after a
row is read. Say each change from these starting values and why.

## Tests

Before the code where possible.

- A Delay fires in each form, and the lateness counter sees it
  (`DelayQueueTests`' suite still passes in each form: the timer's queue
  is still the serial one, with every global queue full).
- A VM ended with a Delay pending, in each form: no signal reaches the
  ended VM, the freed state made hostile as `DelayEndTests` does, and the
  end's report counts the timer.
- A source is let go after its Delay fired: after ten thousand Delays have
  fired, none of their sources is alive (a weak reference or a counter
  that the test reads; no wall-clock assertion).
- `ShellVM.close` with a Delay pending in each form answers at once with
  the same report.
- `ExtremeIntegerTests`: the delay primitive with minVal, maxVal, -1 and 0
  in each form; no trap in computing a deadline or a leeway.
- The seeded build still refuses a Delay.
- Broken variants, named in the doc, each failing a named check: the
  source not held past `startDelay` (the Delay never fires; the test waits
  on the counter with a bound and fails), and the source never let go
  after it fired (the count of live sources fails). A variant that is not
  a test switch is run by hand from a copy and never committed; a test
  switch gets its row in `SwitchTableTests`.
- New test files run once under ThreadSanitizer beside twelve busy loops
  before the tier.

## The bar

1. The rule's file has a time before the first row of the forms, and the
   default is what the rule chose.
2. If a strict form is the default: the `delays` rows' timer lateness is
   under the rule's bound in the after matrices on every machine, and no
   Delay is 100 ms late.
3. Every row of the after matrices: 0 failed launches, 0 wrong checksums,
   0 unjustified fallbacks. The old rows' bar columns are the last core
   tier's within the spread of three runs; a difference is named with its
   row.
4. The idle row without tickers: wake-ups and energy as before within the
   base's own spread, on every machine.
5. `just arc-check` passes. The aligned A/B's 1-worker rows are within the
   start's own spread; an 8-worker row outside it is read with the
   instructions ratio and the code compared (decision 66). A change of a
   structure's layout is said with the functions it moved.
6. The Linux gate passes, and the kernel tests' Delay line there is
   reported before and after.
7. The device rows carry each launch's thermal state, the forms are
   interleaved launch by launch, and a block that did not cool is said.
8. The core tier passes on the final code commit in one log.

## Rules of the house that bind here

From `AGENTS.md`; read each in full there.

- A dispatch source, a timer and a monitor work only while someone holds
  them; `_ = x` is not a lifetime.
- A timer handed to a queue holds what it will signal; cancelling a timer
  does not stop a handler that has begun; a lifetime is decided under a
  lock in a cell that outlives the object (`VMLife`).
- A test of a use after free makes the freed memory hostile.
- A probe has one arm more than its hypothesis needs; a relation read at
  one setting is not a law.
- A row built to show a load's cost is read beside its control.
- A rule's clause is no tighter than the measurement's own spread; a
  rule's file is committed or copied with its time before the numbers.
- A timed wait in a thread that has nothing to do is the whole idle cost
  of the VM: the idle VM arms nothing.
- Energy on iOS: what `ri_energy_nj` counts and what it does not; an
  energy counter is checked against a known workload on each chip before
  two devices are compared.
- A device comparison is read with each block's thermal state; wait for
  nominal between blocks, or interleave the rows.
- A type that replaces another keeps its size; a source line number is an
  operand.
- The toolchains differ on which Darwin calls are unsafe: a new line in
  the core is typechecked with `just ios-check`, `just apps` and `just
  linux build` before the tier.
- An answer measured on one system is that system's answer.
- A primitive checks its bounds one by one before any arithmetic on its
  arguments.

## Not in this module

- The host's timers (`UIEventLoop`, `ClientHost`'s serial queue).
- What a Delay's worker CPU is made of, and the Process's wake path.
- A timer wheel of the VM's own (one source for the process, re-armed to
  the earliest Delay). If a source for each Delay fails position 3, stop,
  keep N and bring the numbers back.
- The Delay queue's QoS, and a second queue.
- Any change to a model, to a concurrent protocol, or to a gate's list.

## Deliverables

- The code and tests above, committed as the work goes; part 1's
  instrument in a commit of its own, the rule's file committed or copied
  with its time before the rows.
- This file's "As built": the rule and its time, the tables for each
  machine, the bar item by item with the ones not met first, each starting
  position right or wrong, deviations, not done, found and not this
  module's, the open questions with what was built.
- `~/kajo-scratch/strict-delay-timer/`: the probe's runs, the raw rows of
  part 1 and of the after matrices, the tier's `check/`.

## Open questions

Build the recommended option; bring the decisions back.

1. Under SP a Delay of a minute may fire 600 ms late by the system's
   choice. Is one percent the right share for long waits? Recommended:
   yes, with no cap, so the rule a program can rely on is one sentence.
2. Does the form stay a value of a VM's configuration after the decision?
   Recommended: yes; a before and after stays one launch block, and no
   matrix row is added for it.
3. If the rule keeps N: do the wake-up fields stay in the rows?
   Recommended: yes.

## As built

Built 2026-12-03 by the build agent (Opus 5.5). This section is written as
the work goes; its first part, the rule, is committed before any row of the
forms is run.

### The rule (part 1), written before the rows of the forms

Written at 2026-12-03 17:37:09 EET (`~/kajo-scratch/strict-delay-timer/part1/rule.txt`,
its time and hash in `rule-time.txt`, `decide.py` beside it in `scripts/`),
after block A (form N against itself) and before block B. Copied here whole:

```
The strict Delay timer's rule (docs/modules/strict-delay-timer.md, "The
rule's shape"), written after block A (the base against itself) and before
any row of the forms (block B, block L) is run or read. Applied
mechanically by ~/kajo-scratch/strict-delay-timer/scripts/decide.py
(written before this file, 2026-12-03 17:14:40; its clauses are these).

What was read before this file: the probe's three runs (probe/run-1..3.txt,
a command-line process, not a row of the forms), two smoke launches
(work/smoke.txt: Mac strict, 3 s; work/smoke-iphone.txt: iPhone percent,
3 s; they are not rows and choose nothing), and block A on the three
machines (part1/<machine>/A.txt: form N only, as two arms now and now2).

Rows. Each machine (Mac W=7, iPhone and iPad W=5, the matrix's own),
`mode=scenario young=offload seconds=10`, through scripts/mac-shell.sh run
and scripts/device.sh run (part1.sh):
  I0  idle, no tickers
  I20 idle, 20 tickers of 100 ms, priority 2, spread  (the delays row)
  S20 storm, the same tickers
  I10 idle, 10 tickers of 10 ms, priority 2, spread
  S10 storm, the same tickers
Block A: three runs, each setting with arms now and now2 (both form N),
interleaved launch by launch. Block B: three runs, each setting with the
forms N (now), SP (percent) and S0 (strict) interleaved launch by launch,
the order rotated per run (now percent strict; percent strict now; strict
now percent). Block L: idle, 60 s, one ticker of 1 s, then one of 10 s,
each form; it reads position 2 and decides nothing.

Base spreads (block A, per machine; the six N launches of a setting as one
set, spread = max - min); they are printed below by `decide.py bounds`.

The rule (per machine, then over machines):
1. Lateness. A form passes lateness on a machine when, in every one of
   its three runs of I20, S20, I10 and S10 in block B, the timer's mean
   lateness (gc_delayLateMeanMs) is under 0.5 ms (S0) or under 1 percent
   of the wait plus 0.5 ms (SP: 1.5 ms at 100 ms, 0.6 ms at 10 ms).
2. Cost, against N in block B on the same machine (medians of three):
   a. I0: wake-ups (ru_idle_wkups + ru_int_wkups) and energy
      (ru_energy_mj) each differ from N's by no more than the base's spread
      of that quantity (block A, I0).
   b. I20: energy no more than max(1.10 x N's, N's + the base's I20 energy
      spread).
   c. A Delay's worker CPU, at I20 and at I10: (workers_cpu_ms less the
      form's own I0 median) x 1000 / (gc_delaysFired x 10/11) us, the
      median no more than max(1.10 x N's, N's + the base's spread of the
      same quantity in block A, now and now2 each against its own I0).
   d. Frames: for I20, S20, I10 and S10, the form's worst run misses no
      more frames (missed) than the larger of N's worst run in block B and
      the worst of block A's six launches.
   e. No launch of the form failed in block B.
3. Wake-ups of the rows with tickers are reported for each form and decide
   nothing.
4. Order: SP (percent), then S0 (strict). The default becomes the first
   form that passes 1 and 2 on every machine measured (Mac, iPhone, iPad).
   If none does, N (now) stays the default, and the doc says which clause
   failed on which machine and by how much.
5. One form for all machines.
Changes from the brief's starting values, and why: (2a) "the same wake-ups
and energy within the base's own spread" is read as |form - N| <= the
base's max - min over six launches; (2b) the base's spread is the
absolute range over six launches; (2c) a Delay's worker CPU is measured at
I20 and I10 both (the brief names no setting) and its base spread is the
range of the six per-launch values; (2d) "N's worst run" is widened to the
larger of N's worst in block B and block A's worst of six (the base's own
spread of the worst case; a bound may be loosened to the base's spread);
(2e) is added: a form that fails a launch is not chosen. No bound is
tightened.

Base spreads from block A (decide.py bounds, 2026-12-03 17:36:58):
## /Users/jonikatajamaki/kajo-scratch/strict-delay-timer/part1/mac/A.txt
I0_wk: n=6 min=2535.00 max=2562.00 spread=27.00
I0_mj: n=6 min=2251.80 max=2600.60 spread=348.80
I20_mj: n=6 min=2044.10 max=2416.60 spread=372.50
I20_us: n=6 min=78.02 max=89.55 spread=11.54
I10_us: n=6 min=69.99 max=96.43 spread=26.44
I20_missed: n=6 min=0.00 max=0.00 spread=0.00
S20_missed: n=6 min=0.00 max=0.00 spread=0.00
I10_missed: n=6 min=0.00 max=0.00 spread=0.00
S10_missed: n=6 min=0.00 max=0.00 spread=0.00
## /Users/jonikatajamaki/kajo-scratch/strict-delay-timer/part1/iphone/A.txt
I0_wk: n=6 min=1269.00 max=1331.00 spread=62.00
I0_mj: n=6 min=155.80 max=171.00 spread=15.20
I20_mj: n=6 min=157.80 max=177.50 spread=19.70
I20_us: n=6 min=135.54 max=140.44 spread=4.89
I10_us: n=6 min=120.65 max=127.55 spread=6.91
I20_missed: n=6 min=0.00 max=0.00 spread=0.00
S20_missed: n=6 min=0.00 max=0.00 spread=0.00
I10_missed: n=6 min=0.00 max=0.00 spread=0.00
S10_missed: n=6 min=0.00 max=0.00 spread=0.00
## /Users/jonikatajamaki/kajo-scratch/strict-delay-timer/part1/ipad/A.txt
I0_wk: n=6 min=1492.00 max=1690.00 spread=198.00
I0_mj: n=6 min=169.80 max=345.70 spread=175.90
I20_mj: n=6 min=182.10 max=200.50 spread=18.40
I20_us: n=6 min=196.01 max=216.68 spread=20.67
I10_us: n=6 min=177.55 max=186.54 spread=9.00
I20_missed: n=6 min=0.00 max=0.00 spread=0.00
S20_missed: n=6 min=0.00 max=0.00 spread=0.00
I10_missed: n=6 min=0.00 max=0.00 spread=0.00
S10_missed: n=6 min=0.00 max=0.00 spread=0.00
```
