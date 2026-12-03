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

Built 2026-12-03 by the build agent (Opus 5.5). Part 1's instrument is
95494db, the forms behind the switch ffdb600, the rule (the next section)
289b6c2, committed before any row of the forms was run, and 8a0714f, the
final code commit (the tier ran on it), makes the source's holder build on
Linux; this text is the commit after. The rule kept the present form: the
default is `now`, as before the module. Work files:
`~/kajo-scratch/strict-delay-timer/` (every path below is under it).
Toolchain: swiftly's swift.org 6.4.2 first on PATH, `clang` its own
(`work/env.txt`).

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
### What was built

- Part 1's instrument (95494db, a commit of its own): `ProcessUsage` in
  `Sources/KajoShellCore/Telemetry.swift` reads `ri_pkg_idle_wkups` and
  `ri_interrupt_wkups` and every scenario row carries `ru_idle_wkups` and
  `ru_int_wkups` over the window, beside `ru_energy_mj`;
  `scripts/shell-report.py`'s two delays tables end with the timer's form,
  the wake-ups and the energy, and the medians group by the form;
  `scripts/check-tier-test.sh` has a check for them (220 checks, 219 before).
- The forms (ffdb600): `DelayTimerForm` (`now`, `strict`, `percent`) and
  `VMConfig.delayTimer` (last in the struct, default `now`) in
  `Sources/KajoVM/Workers/VMConfig.swift`, copied into `VMLife` as
  `timerForm` at the VM's making (`Workers/VM.swift`, the same line).
  `startDelay` (`Processes/External.swift`) arms `asyncAfter` for `now` and,
  for `strict` and `percent`, a one-shot `DispatchSource.makeTimerSource(flags:
  .strict, queue: life.delays)` scheduled with leeway 0 or a hundredth of the
  wait (`DelayTimerForm.leewayNs`; primitive 25 bounds the wait to 0 to
  Int32.max ms, so the product fits). The life cell holds the source
  (`DelayTimerSource`, in `State.sources` under the cell's lock) from before
  `resume` until its block runs; `timerFired` takes it out under the lock and
  cancels it after the lock; its deinit cancels it again and counts it freed
  (`sourceCounts`: held, alive, made). A pending source is held past the VM's
  end until it fires into nothing, as `asyncAfter`'s block was.
  `Headless.Options.delayTimer` with the one refusal
  (`delay timer: now, strict or percent, not <name>`), `kajo run
  --delay-timer` and `kajo test --delay-timer`, the shells' `delaytimer=`;
  the run line, `kajo test`'s Delay line and every row's collector report
  (`gc_delayTimer`) name the form, and the scenario line carries
  `delaytimer=`.


### The rule's verdict: the default stays `now`

`decide.py decide` over the three machines' blocks A and B
(`~/kajo-scratch/strict-delay-timer/part1/decision.txt`): 78 clauses pass and 6
fail; SP (`percent`) does not pass and S0 (`strict`) does not pass, so N
(`now`, `asyncAfter`) stays the default and nothing in the product changes
but the instrument and the switch. Every lateness clause passed on every
machine. The six failures, by clause and machine:

| form | machine | clause | value | bound | by |
|---|---|---|--:|--:|--:|
| percent | Mac | 2a, I0 energy, \|form - N\| | 695.6 mJ (2179.7 against 2875.3) | 348.8 mJ | 346.8 mJ |
| strict | Mac | 2a, I0 energy, \|form - N\| | 436.1 mJ (2439.2 against 2875.3) | 348.8 mJ | 87.3 mJ |
| percent | iPad | 2b, I20 energy | 221.2 mJ | 214.0 mJ (1.1 x 194.5) | 7.2 mJ, +13.7 % against N |
| percent | iPad | 2c, I20 worker CPU per Delay | 250.9 us | 218.3 us (N 197.6 + 20.7) | 32.6 us, +27 % against N |
| strict | iPad | 2b, I20 energy | 258.2 mJ | 214.0 mJ | 44.2 mJ, +32.8 % against N |
| strict | iPad | 2c, I20 worker CPU per Delay | 229.1 us | 218.3 us | 10.8 us, +16 % against N |

The two Mac failures are not a cost of a form. In I0 no Delay is armed in
any form (the forms differ only inside `startDelay`; the I0 wake-ups agree
within 20 of 2557), the forms are lower than N, and N's own three I0 launches
of block B (2549.8 to 3026.2 mJ) lie partly outside block A's six (2251.8 to
2600.6 mJ). A reading made after the verdict, deciding nothing
(`part1/mac/X.txt`, `table-mac-X.md`: I0 only, arms now, now2, percent,
strict interleaved, five runs, 18:24 to 18:28) puts the Mac's idle energy at
2335.1 to 3003.2 mJ for N alone and 2335.1 to 3341.0 mJ over all twenty
launches; the clause's bound (348.8 mJ, the range of six launches) is tighter
than the measurement's own spread. The rule was not changed after the rows
were read; the owner's question 4 below asks what to do with it.

The iPad failures are a cost. On the iPad (A12X) a timer source for each
100 ms Delay raised the workers' CPU in the I20 row from 425 ms (418 to 444)
to 541 ms (percent, 538 to 552) and 501 ms (strict, 470 to 510) and the
wake-ups from 207 to 358 and 416 a second; the Mac's and the iPhone's
workers used less CPU in the same row under either source form than under N
(Mac 162 against 124 to 128 ms, iPhone 298 against 255 to 261 ms).

### Part 1's tables

Three runs of every setting and form, interleaved launch by launch, 45
launches a machine in block B, 30 in block A, 6 in block L, 0 failed
(`part1/<machine>/A.txt`, `B.txt`, `L.txt`; `table-mac.md`, `table-iphone.md`,
`table-ipad.md` by `scripts/table.py`). Medians of three, the range in
brackets where it matters. "Timer" is the VM's counter (`gc_delayLateMeanMs`);
"Process" is the tickers' own clock (`delay_mean_ms`); wake-ups are
`ru_idle_wkups + ru_int_wkups` per second of the window; energy is
`ru_energy_mj` over the window (the process's CPU energy: no DRAM, display or
render server); worker us per Delay is the workers' CPU less the form's own
I0 median, over the Delays fired in the window (fired x 10/11).

| machine | setting | form | timer mean ms | Process mean ms | wake-ups/s | energy mJ | workers CPU ms | us per Delay | thermal |
|---|---|---|--:|--:|--:|--:|--:|--:|---|
| Mac | I0 | now / percent / strict | - | - | 242 / 240 / 241 | 2875 / 2180 / 2439 | 10 / 12 / 11 | - | nominal |
| Mac | I20 | now | 4.231 | 4.349 | 294 | 2091 | 162 | 78.6 | nominal |
| Mac | I20 | percent | 0.838 | 0.888 | 415 | 2327 | 128 | 58.7 | nominal |
| Mac | I20 | strict | 0.047 | 0.091 | 440 | 2240 | 124 | 56.1 | nominal |
| Mac | S20 | now / percent / strict | 4.277 / 0.800 / 0.032 | 4.985 / 1.432 / 0.799 | 743 / 821 / 866 | storm | storm | - | nominal |
| Mac | I10 | now / percent / strict | 0.856 / 0.134 / 0.045 | 1.023 / 0.241 / 0.107 | 345 / 459 / 782 | 2547 / 2753 / 2928 | 694 / 749 / 610 | 75.0 / 75.0 / 60.3 | nominal |
| Mac | S10 | now / percent / strict | 0.785 / 0.115 / 0.029 | 1.493 / 0.720 / 0.197 | 799 / 798 / 949 | storm | storm | - | nominal |
| iPhone | I0 | now / percent / strict | - | - | 121 / 120 / 120 | 162.9 / 162.7 / 163.6 | 24 / 24 / 24 | - | nominal to serious |
| iPhone | I20 | now | 4.165 | 4.396 | 182 | 161.9 | 298 | 142.2 | nominal to serious |
| iPhone | I20 | percent | 0.944 | 1.043 | 313 | 163.7 | 261 | 119.0 | nominal to serious |
| iPhone | I20 | strict | 0.108 | 0.204 | 321 | 163.7 | 255 | 115.3 | nominal to serious |
| iPhone | S20 | now / percent / strict | 4.348 / 0.818 / 0.054 | 5.441 / 1.745 / 1.036 | 312 / 349 / 404 | storm | storm | - | nominal to serious |
| iPhone | I10 | now / percent / strict | 0.789 / 0.174 / 0.095 | 1.143 / 0.377 / 0.246 | 254 / 410 / 621 | 221.0 / 245.7 / 257.1 | 1123 / 1279 / 1256 | 121.9 / 129.8 / 125.9 | nominal to serious |
| iPhone | S10 | now / percent / strict | 0.762 / 0.112 / 0.099 | 1.755 / 0.642 / 0.561 | 341 / 396 / 584 | storm | storm | - | nominal to serious |
| iPad | I0 | now / percent / strict | - | - | 156 / 155 / 157 | 171.9 / 194.4 / 186.1 | 45 / 43 / 42 | - | nominal |
| iPad | I20 | now | 4.133 | 4.832 | 207 | 194.5 | 425 | 197.6 | nominal |
| iPad | I20 | percent | 1.053 | 1.354 | 358 | 221.2 | 541 | 250.9 | nominal |
| iPad | I20 | strict | 0.185 | 0.396 | 416 | 258.2 | 501 | 229.1 | nominal |
| iPad | S20 | now / percent / strict | 4.234 / 0.894 / 0.089 | 5.222 / 1.893 / 1.054 | 247 / 306 / 347 | storm | storm | - | nominal |
| iPad | I10 | now / percent / strict | 0.920 / 0.232 / 0.152 | 1.464 / 0.513 / 0.393 | 354 / 589 / 714 | 292.3 / 441.4 / 459.7 | 1633 / 1488 / 1420 | 181.1 / 151.5 / 142.7 | nominal |
| iPad | S10 | now / percent / strict | 0.822 / 0.154 / 0.073 | 1.838 / 0.828 / 0.612 | 306 / 359 / 447 | storm | storm | - | nominal, one fair |

"storm" rows: the storm's own energy and CPU (Mac about 320 J and 68.6 s of
workers' CPU, iPhone 31 to 39 J and 47.5 s, iPad 10.6 to 11.6 J and 48.5 s)
hide a Delay's; they are in the tables. No launch of block B missed a frame
on any machine (0 of 1200 in every row) and none fired a Delay 100 ms late.
The iPhone's block B ran from nominal to serious without waiting for nominal
between settings (each line has its state; the forms are interleaved launch
by launch, so each form ran at each state); the Mac and the iPad stayed
nominal except one iPad S10 percent launch that ended fair.

The longest timer lateness in the 100 ms rows (I20, S20; `gc_delayLateMaxMs`,
medians of three): N 10.4 to 12.6 ms on every machine, SP 1.8 to 3.8 ms, S0
0.8 to 4.2 ms.

Block L (idle, 60 s, one ticker; one launch each, deciding nothing):

| machine | wait | now: timer mean / max ms | percent | strict | thermal |
|---|---|---|---|---|---|
| Mac | 1 s | 70.6 / 75.5 | 8.3 / 10.0 | 0.068 / 0.75 | nominal |
| Mac | 10 s | 666.2 / 668.0 | 96.3 / 100.9 | 0.101 / 0.24 | nominal |
| iPhone | 1 s | 65.2 / 67.1 | 8.3 / 10.4 | 0.127 / 0.30 | serious, fair |
| iPhone | 10 s | 571.0 / 666.8 | 98.1 / 100.0 | 0.269 / 0.39 | nominal |
| iPad | 1 s | 64.2 / 67.0 | 8.7 / 10.0 | 0.278 / 0.52 | fair, nominal |
| iPad | 10 s | 665.1 / 666.9 | 97.2 / 97.9 | 0.166 / 0.21 | nominal |

Under SP two of the Mac's six 10 s Delays and one of the iPhone's were
100 ms late or more (the longest 100.86 and 100.03 ms, against a leeway of
exactly 100 ms). The Mac's strict launches
of block L read 19.4 and 20.4 J against 14.4 to 15.3 J for the other forms;
one launch each, with the Mac's idle energy spreading 2.3 to 3.3 J in 10 s
(the X reading), not read as a cost.

### The probe (by hand, a command-line process on the Mac)

`probe/probe.swift`, three runs (`probe/run-1.txt` to `run-3.txt`, 16:57 to
17:12), each timer alone on one serial user-initiated queue, the arms
interleaved timer by timer; mean lateness in ms, the three runs' range:

| wait | n | A `asyncAfter` (N) | B source, leeway 0 | C strict, leeway 0 (S0) | D strict, leeway 1 % (SP) |
|---|--:|--:|--:|--:|--:|
| 10 ms | 100 | 3.18 to 3.73 | 3.33 to 3.60 | 0.066 to 0.068 | 0.157 to 0.182 |
| 100 ms | 100 | 5.25 to 5.98 | 5.64 to 6.29 | 0.069 to 0.072 | 0.961 to 0.978 |
| 1 s | 20 | 31.7 to 35.4 | 3.76 to 5.26 | 0.076 to 0.078 | 4.97 to 5.24 |
| 10 s | 4 | 490 to 496 | 2.37 to 4.29 | 0.170 to 0.185 | 95.4 to 98.1 |

The longest S0 timer was 1.141 ms (10 ms, run 1) and under 0.31 ms
otherwise; SP uses its leeway (D's longest: 0.995, 1.236, 10.108 and 99.774
ms). The fourth arm says what the third could not: past 100 ms the timer
without the strict flag (B) is no longer late by a share of the wait, but
`asyncAfter` (A) is, about 3.2 to 3.5 percent at 1 s and 4.9 to 5.0 percent
at 10 s in this process and 5.7 to 7.1 percent in the apps (block L).

### The bar, item by item

Not met or not applicable first.

2. Not applicable: no strict form is the default. The after matrices'
   `delays` rows ran N (`gc_delayTimer=now` on every row); no Delay was
   100 ms late in any row of any after matrix.
7. Met, with one block not cooled. Every device line carries its thermal
   state and the forms were interleaved launch by launch; the iPhone's
   blocks B and L ran from nominal to serious without waiting for nominal
   between blocks (each form ran at each state; the tables give the states).
1. Met. The rule's file has the time 17:37:09 (`part1/rule-time.txt`), it
   went into this file in 289b6c2 at 17:37:15, and block B's first launch
   was at 17:37:19 (`part1/mac/B.txt.progress`). The default is what the
   rule chose: `now` (`part1/decision.txt`).
3. Met. The after matrices, 159 rows each, 0 failed launches, 0 checksums
   not ok, 0 fallbacks, 0 unjustified fallbacks: the Mac
   (`check/matrix-mac`, `work/bar-mac-after.md`), the iPhone
   (`check/matrix-iphone`, `work/bar-iphone-after.md`) and the iPad
   (`matrix-ipad/`, `work/bar-ipad-after.md`, by `scripts/device-rows.sh`
   outside the tier). Against the last core tier (66ef0e4,
   `~/kajo-scratch/seeded-points/check-2/matrix-mac`, `matrix-iphone`) and
   the iPad's last matrix (`~/kajo-scratch/delay-row/matrix-ipad`, 4f162f6):
   frames missed outside the hog rows Mac 11 against 20, iPhone 10 against 10, iPad 1
   against 1; main flips 714, 366 and 366 as before; stalls on the
   Mac 690 (longest 21.77 ms) against 686 (19.61 ms); Delays fired in the
   `delays` rows 12 697 against 12 692 (Mac), 12 688 against 12 639 (iPhone), 12 656 against
   12 671 (iPad), the longest timer 12.23, 12.68 (13.32 before) and 12.62 ms. One row
   named: the iPad's `stw` ring run 1 had its longest scavenge stop 15.96 ms
   against 11.51 to 12.75 ms in the baseline's three runs (runs 2 and 3:
   12.84 and 12.07; thermal fair, serious, serious); the ring fires no Delay
   and its code did not change. The
   iPhone's `stw` ring run 3 the same: 21.58 ms against 14.34 to 16.37 ms
   (runs 1 and 2: 16.28 and 15.87; every run of both matrices at serious).
4. Met. The idle row without tickers (the matrix's `scenarios` idle rows):
   the Mac's energy 2115 to 2954 mJ (median 2588) against 2249 to 2372
   (2309), a difference of the medians of 279 mJ inside block A's spread of
   349; the iPad's 178 to 188 mJ against 170 to 268; the iPhone's 160.4 to 178.9 mJ against 161.9 to 177.5. Wake-ups
   have no baseline row (the fields are new); the after rows read Mac 2538 to 2557 in the window (part 1's I0: 2535
   to 2562), iPad 1604 to 1694 (1492 to 1690), iPhone 1270 to 1272 (1269 to 1331).
5. Met. `just arc-check` passed (`check/arc-check.txt`: names 162 of 162,
   no retain or release on the checked paths, one jump table) and every
   checked function has the instruction count it had on 66ef0e4. The aligned
   A/B against 54ad665 (`check/ab/table.md`): 1-worker ratios 0.996 to 1.002;
   8-worker ratios 0.989 to 1.039, the three over 1.02 (`ivars` 1.029,
   `st-sends` 1.039, `storeheavy` 1.036) with instructions ratios 1.000
   to 1.001 and inside the start's own 8-worker spread of
   decision 66 (0.982 to 1.042). `VMConfig` gained a one-byte field at its
   end; no checked function's instruction count moved.
6. Met. `scripts/linux.sh build kernel-test` passed on 8a0714f and the tier's
   `linux` gate passed (676 s, VM tests 517 of 517 plain and beside twelve
   loops, 12 of 12 alive); the kernel tests' Delay line before and after is
   in "Linux" above.
8. Met. `just check origin/master` on 8a0714f, the final code commit:
   `~/kajo-scratch/strict-delay-timer/check/gates.log`, last line
   `2026-12-03 21:11:56 8a0714f check-tier done core failed=0 8055s`; the 22
   gates each `rc=0 leftover=0`.

### The starting positions

1. Right. In the apps on all three machines the present form's timer is
   4.1 to 4.3 ms late in the mean for 100 ms Delays and 0.76 to 0.92 ms for
   10 ms ones, and a strict one on the same queue 0.03 to 0.19 ms (S0, every
   run of the four ticker rows: Mac 0.028 to 0.048, iPhone 0.052 to 0.108,
   iPad 0.073 to 0.192), under 0.3 ms on every machine.
2. Right that the lateness grows with the wait, and at 1 s and 10 s it is
   close to a share: in the apps 64 to 71 ms at 1 s and 571 to 666 ms at
   10 s (5.7 to 7.1 percent; one launch each), in the probe 32 to 35 ms and
   490 to 496 ms (3.2 to 5.0 percent). Under SP the timer is late by about
   its leeway (8.3 to 8.7 ms at 1 s, 96 to 98 ms at 10 s); under S0 by 0.07
   to 0.28 ms at either wait.
3. Wrong on the iPad, right on the Mac and the iPhone. With 20 tickers of
   100 ms a Delay's worker CPU was lower under either source form than under
   N on the Mac (56.1 and 58.7 against 78.6 us) and the iPhone (115.3 and
   119.0 against 142.2 us), and higher on the iPad (229.1 and 250.9 against
   197.6 us, +16 and +27 percent). With 10 tickers of 10 ms it was lower or
   level on the Mac and the iPad and up to 6.5 percent higher on the iPhone.
   What a Delay's worker CPU is made of is not this module's (not
   measured).
4. Wrong. Under N the 20 tickers add about 50 to 60 wake-ups a second to
   the idle row (Mac 242 to 294, iPhone 121 to 182, iPad 156 to 207), not
   200: the system joins the timers. A source form adds 170 to 260 (Mac 415
   and 440, iPhone 313 and 321, iPad 358 and 416). The energy of that row:
   within the base's spread on the Mac (2091 to 2327 mJ, spread 372.5), +1
   percent on the iPhone (161.9 to 163.7 mJ), +13.7 and +32.8 percent on
   the iPad (194.5 to 221.2 and 258.2 mJ).
5. Right for S0, near for SP. Beside the storm (S20) the Process's mean
   lateness was N 4.99 / 5.44 / 5.22 ms (Mac / iPhone / iPad), S0 0.80 /
   1.04 / 1.05 ms, SP 1.43 / 1.75 / 1.89 ms.
6. Right for wake-ups and for the code: with no Delay pending no form arms
   anything (`aDelayFiresInEachForm`'s counts; the forms differ only inside
   `startDelay`), and the I0 wake-ups agree within 20 a 10 s window on every
   machine (bases 27, 62 and 198). The I0 energy agrees within the base's
   spread on the iPhone and the iPad and not on the Mac (the verdict's
   section: the Mac's idle energy spreads more than the six launches of
   block A said).
7. Right with the default unchanged: no row outside `delays` fires a Delay
   and the after matrices' old rows (below) are the last core tier's within
   their spread.
8. See "Linux" below.
### Tests and broken variants

- `Tests/KajoVMTests/Processes/DelayTimerTests.swift` (new):
  `aDelayFiresInEachForm` (three cases: twenty Delays of 30 ms fire, each
  noted once, no source held or alive afterwards, twenty made in a source
  form and none in `now`), `tenThousandFiredSourcesAreLetGo` (`strict`,
  `percent`: 10 000 Delays of 1 ms in rounds of 500 Processes, then none of
  their sources held or alive; the wait is on the counters, bounded at
  120 s, margin `delayTimer.sourcesLetGo.<form>`),
  `aDelayPendingWhenTheVMEndsInASourceForm` (`strict`, `percent`: the end's
  report counts the timer, the freed VM state overwritten with 0xA5 as
  `DelayEndTests` does, the source still held after the end, fires into
  nothing, counted late, and is let go),
  `theDelayPrimitiveTakesExtremeIntegersInEachForm` (primitive 25 with
  minVal, maxVal, -1, 0, Int32.max and Int32.max + 1 in each form: out of
  bounds the primitive fails into its fallback, in bounds it arms; 0 fires;
  Int32.max is the one timer pending at the end; the leeway of Int32.max ms
  computed without a trap), `theDelayTimerOptionTakesTheThreeNamesAndRefusesAnother`.
- `DelayQueueTests`: `aDelayFiresWhileTheGlobalQueueIsFull` and
  `theLatenessCounterNotesEveryDelay` run in every form (the margin of the
  first keeps its name for `now` and is `delay.globalQueueFull.<form>` for
  the others). `ShellCloseTests.aShellClosedWithADelayPendingFreesItsVM`
  runs in every form (`openShell` takes `delayTimer:`): the close destroys
  at once with the same report (`pendingRoots=1 timersPending=1
  undeliveredSignals=0`) and a source form's source is still held after it.
- No test switch: the form is a configuration value, so `SwitchTableTests`
  has no new row. The seeded build's refusal of a Delay is the first line of
  `startDelay`, before the form is read, unchanged.
- Broken variants, run by hand from a copy of ffdb600
  (`~/kajo-scratch/strict-delay-timer/broken/`, `External.swift.v1` and
  `.v2`, never committed):
  - v1, the source not held past `startDelay` (made and dropped, its deinit
    cancels it): `aDelayFiresInEachForm` fails for `strict` and `percent`
    (fired 0 of 20, the Processes still waiting at the 60 s bound) and
    `tenThousandFiredSourcesAreLetGo` fails (fired 0, 500 made, the round's
    wait ran out at 120 s) (`broken/v1-test.txt`); `now` passes.
  - v2, the source never let go after it fired (looked up, not removed):
    `aDelayFiresInEachForm` fails for both source forms (held 20, alive 20
    after every Delay fired), `tenThousandFiredSourcesAreLetGo` fails (held
    10 000, alive 10 000 of 10 000 fired), and
    `aDelayPendingWhenTheVMEndsInASourceForm` fails (held 1 after it fired)
    (`broken/v2-test.txt`).

### Linux

The Linux gate's build piece failed on ffdb600: Linux's Dispatch does not
mark `DispatchSourceTimer` `Sendable` and `DelayTimerSource` was a checked
`Sendable` class (`work/linux.txt`, `.build/linux/build-kajo.log`); 8a0714f
makes the holder `@unchecked Sendable` (the source is set once, `cancel` is
safe from any thread). Then `scripts/linux.sh build kernel-test` passed
(`work/linux-2.txt`: build 60 s, 45 warnings, 36 of them `KajoVM`'s as
before; kernel tests 271 of 271 at `verify=all`). The kernel tests' Delay
line, before (`work/linux-kernel-test-before.err`, the build of 12:45 the
same day) and after (`work/linux-kernel-test-after.err`, 8a0714f):

```
before: kajo test: delaysFired=1634 delayLateMaxUs=10188 delaysLate10ms=1 delaysLate100ms=0
after:  kajo test: delayTimer=now delaysFired=1633 delayLateMaxUs=8811 delaysLate10ms=0 delaysLate100ms=0
```

The source forms were not run on Linux: the gate's pieces take no option,
and the strict flag is known there only to compile.

### Gates

`scripts/check-tier.sh --dry-run origin/master` on 8a0714f named the core
tier, 22 gates, chosen by `External.swift`, `VM.swift` and `VMConfig.swift`
(`work/dry-run.txt`). `just check origin/master` on 8a0714f
(`check/gates.log`, swift.org 6.4.2 first on PATH, `clang` its own,
`work/env.txt`), last line `check-tier done core failed=0 8055s`, against the
last core tier (66ef0e4, `~/kajo-scratch/seeded-points/check-2/gates.log`,
7616 s):

| gate | here | before | gate | here | before |
|---|--:|--:|---|--:|--:|
| check-tier-test | 32 s | 32 s | test-release | 182 s | 87 s |
| clean-build | 20 s | 20 s | model-check | 36 s | 35 s |
| swift-test-load | 368 s | 361 s | soak | 63 s | 62 s |
| tsan-load | 2646 s | 2646 s | fuzz | 670 s | 608 s |
| ios-check | 20 s | 20 s | apps | 136 s | 132 s |
| arc-check | 61 s | 7 s | kernel-test | 132 s | 132 s |
| seeded | 231 s | 62 s | linux | 676 s | 727 s |
| golden | 73 s | 74 s | new-check | 279 s | 283 s |
| native-golden | 163 s | 163 s | ab | 335 s | 335 s |
| native-kernel-test | 92 s | 92 s | matrix-mac | 868 s | 823 s |
| native-cc | 40 s | 40 s | matrix-iphone | 932 s | 875 s |

The slower `arc-check`, `seeded`, `test-release` and `fuzz` are builds: the
core's sources changed, so each recompiled what the baseline's run found
built (`seeded`: 111 s build and 57 s for the default `kajo`, tests 61 s
against 60; `test-release`: a 99 s build against 0.5 s, the tests 71.8 s
against 75.2; `arc-check` read the same 147 functions with the same
instruction counts). Tests: 513 in 8 suites in the VM bundle (508 before:
the five tests of `DelayTimerTests.swift`), 180 in 35, 39 in 6, 3 and 2,
plain and under the sanitizer beside twelve loops; 0 ThreadSanitizer
reports; the Linux gate's VM tests 517 of 517 plain and loaded (12 of 12
loops alive). Fuzz: four targets, `libFuzzer build: ok`, 2 042 167 (kasm),
3 034 235 (snapshot), 760 752 (syntax) and 1 874 447 (protocol) runs in
601 s each. The margins table (`check/margins.md`, and against the last core
tier `work/margins-vs-baseline.md`) has no THIN or PAST row; the new rows
read under 0.01 of their bounds; the rows that moved most against the
baseline are none of the Delay tests (`marking.oldheapUnderConcurrentMarking`
0.31 to 0.51 in `tsan-load`, `longBytes.runLongWork.false` 0.40 to 0.53,
`generational.sharedYoungObjects...offload` 0.51 to 0.61); one run each,
cause not established.

The new tests' cost: alone, the VM bundle's new tests ran in 0.02 to 2.0 s
each (`work/test-vm-1.txt`, the extreme-integer test in its fixed form in
0.021 s); once under the sanitizer beside twelve loops, with every changed
Delay test, in 7.1 s for the VM bundle's and 34 s for the shell close's
three cases (`work/tsan-load-1.txt`, 12 of 12 loops alive, 0 reports);
in the gates their reported times are the cooperative pool's wait (259 to 264 s in `swift-test-load`) and their margins
are 0.000 of 120 s (`delayTimer.sourcesLetGo.*`). `tsan-load` took the
baseline's time to the second.

### Deviations

- The rule's clauses read the brief's starting values as written in the
  rule (its last paragraph): "within the base's own spread" as the range of
  block A's six N launches, a Delay's worker CPU at I20 and at I10, the
  frames clause widened to block A's worst, and a clause added that a form
  with a failed launch is not chosen. None was tightened. None was changed
  after a row of the forms was read; the Mac's I0 energy clause turned out
  tighter than the Mac's own spread and decided against both forms there.
- `decide.py` was written at 17:14:40 and the rule's text at 17:36:58
  (`rule-time.txt`); the rule names `decide.py`'s time, corrected once at
  17:37:09, before block B's first launch (17:37:19). The rule went into
  this file in 289b6c2 (17:37:15).
- Block A's arms are N twice in the same binary (`now` and `now2`, both
  `delaytimer=now`), not two builds.
- The supplementary I0 reading (`mac/X.txt`) and block L decide nothing;
  the rule names L as deciding nothing, and X was run after the verdict to
  read the clause that decided, on the Mac only.
- The worker CPU per Delay divides by the Delays fired over the launch (the
  `gc_` counter covers the warm-up) times 10/11, as the Delay row did;
  under a source form more Delays fire in the same window (each wait ends
  4 ms sooner), so the per-Delay figure falls on the Mac and the iPhone
  while the absolute CPU also fell there.
- The iPhone's block B and L ran without waiting for nominal between
  settings; the thermal state is on every line and the forms are
  interleaved launch by launch.
- `ShellTests.swift`'s `openShell` gained a parameter (one line), so the
  file's lines below it moved by one; `ShellCloseTests`'s test is now
  parametrized and keeps its name for `--filter`.

### Not done

- The source forms on Linux (the gate's pieces take no option; the strict
  flag compiles there).
- The seeded build's refusal of a Delay is not run (its trap cannot be a
  suite test; the line is above the form and unchanged).
- What a Delay's worker CPU is made of, and why a timer source costs the
  iPad's workers more CPU when it costs the Mac's and the iPhone's less (not
  this module's; not measured).
- A second reading of block L (one launch each).
- Parts 3 and 4 shrank to the instrument's own: the default did not change.

### Found, and not this module's

- `asyncAfter` holds a long timer back by 5.7 to 7.1 percent of its wait
  in an app (a 10 s Delay 571 to 666 ms late, block L) and 3 to 5 percent in
  a command-line process (the probe); a timer source without the strict flag
  and with leeway 0 does not (2 to 5 ms at 1 s and 10 s in the probe).
- The Mac's idle shell's process energy spreads 2.3 to 3.3 J in a 10 s
  window from launch to launch with nothing changed (`mac/X.txt`); the
  iPhone's 156 to 177 mJ and the iPad's 162 to 346 mJ in the I0 launches of blocks A and B.
- On the iPad a timer source per Delay costs the workers about a quarter
  more CPU at 200 Delays a second (425 against 501 and 541 ms) and the
  process 14 to 33 percent more energy; on the Mac and the iPhone it costs
  neither.

### Open questions, with what was built

1. One percent for long waits (SP's share, no cap). Built: `percent` with
   no cap, a form of the switch, not the default. Measured: SP's timer was
   late by about its leeway at every wait (0.11 to 0.23 ms at 10 ms, 0.80 to
   1.05 ms at 100 ms, 8.3 to 8.7 ms at 1 s, 96 to 98 ms at 10 s; a 10 s
   Delay crossed 100 ms twice on the Mac and once on the iPhone). The
   question stays open with the form; recommended as the brief had it if a
   source form is ever chosen.
2. The form stays a value of a VM's configuration. Built so (default
   `now`), as recommended: a later before and after is rows of one launch
   block with the same binary.
3. The wake-up fields stay in the rows with N kept. Built so, as
   recommended: every scenario row has `ru_idle_wkups` and `ru_int_wkups`.
4. New: the rule kept N on two grounds of different kinds. On the iPad a
   timer source per Delay is a cost (14 and 33 percent more energy and a
   quarter more workers' CPU at 200 Delays a second); on the Mac the clause
   that failed (I0 energy) measured nothing the forms can change, and its
   bound was tighter than the Mac's own spread. Does N stay? Recommended:
   yes, as the rule says; the iPad's cost alone would have failed both
   forms. If a Delay's lateness is to be removed, the next lever the brief
   left out is one strict timer for the process re-armed to the earliest
   pending Delay (a timer wheel), measured first on the iPad against N with
   this module's rows; recommended as a module of its own only if a program
   needs Delays on time (none of the matrices' rows does).
5. New: a rule's idle energy clause on the Mac. Six launches gave a spread
   of 349 mJ; twenty gave 1006 mJ with nothing changed. Recommended: a
   later rule that bounds the Mac's process energy takes its base from ten
   launches or more across the same blocks it compares, or bounds the Mac
   by wake-ups and CPU only (its energy counter reads the whole package's
   share of an idle app with a display link).
