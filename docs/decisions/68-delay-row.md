# Delays in the matrices: a row and two columns

The owner's answer to decision 64's question 3 (2026-12-02: "Choose the
best possible options for the future"; the main session chose a row in
every matrix against its own earlier recommendation). Brief and as built:
`docs/modules/delay-row.md`. Built on 2026-12-02 and 03 by a build agent
(Opus 5.5), verified from its files by the main session. Commits 1258e30
(part 1), 4f162f6 (parts 2 and 3, the final code commit), 1afbc03 (the
doc). Work files: `~/kajo-scratch/delay-row/`.

## Not met and not verified, said first

- One wait of a test of another area was THIN in the tier's loaded
  sanitizer gate: the project test's evaluate read 251 s of its 300 s
  (0.84), against 116 to 156 s in the 27 loaded sanitizer runs before.
  Two repeats of the gate on the same code read 133 and 144 s. It is
  recorded as seen once, 1 run of 3 on this code; its cause is not
  established (the section "The thin row" below).
- Why the timer of a Delay is late is read, not established in the
  shells: a probe in a command-line process on the Mac says the system
  holds back every timer that is not strict. It was not run in an app or
  on a device.
- The iPhone's whole after matrix ran at thermal state "serious" (it was
  hot from part 1 and did not cool); the baseline's ran at "serious" too.
  One old row is outside the baseline's three runs there: the ring under
  `young=stw`, run 3, longest stop 18.22 ms against 14.63 to 15.69. Its
  two other runs read 15.17 and 14.90. Cause not established.
- No before and after on a device in both orders. The module changes no
  code that the old rows run, other than fields added to the result line;
  the old rows are compared with the last matrices.
- `TICKERS`, `TICKMS`, `TICKPRI` and `TICKBURST` (the matrix script's
  overrides) were not run with values other than the defaults.
- What a Delay's 0.1 to 0.2 ms of worker CPU is made of was not measured.
- The device matrices ran after the tier, by `scripts/device-rows.sh`;
  neither is a gate of the Swift tier.

## What was built

- **The timers' lateness in every row.** `ShellVM.collectorReport` carries
  the VM's Delay counter, so every row of a matrix has `gc_delaysFired`,
  `gc_delayLateMeanMs`, `gc_delayLateMaxMs`, `gc_delaysLate10ms` and
  `gc_delaysLate100ms`.
- **Tickers.** `ShellBench` (the scenarios' Smalltalk) starts background
  Processes that each wait on a Delay in a loop and note how late they ran
  again: the microsecond clock after `wait` minus the time the ticker
  asked to be woken. Launch arguments `tickers=`, `tickms=`, `tickpri=`,
  `tickburst=`; the result line's `delay_*` fields.
- **The Delay queue's thread.** `ShellVM.onDelayQueue(timeoutNs:_:)` runs
  a block on the queue the Delay timers fire on; the scenario reads the
  quality-of-service class and the priority its thread got (`delayq_*`).
- **The part `delays`** in `scripts/shell-matrix.sh`, before the last
  `drift`: the idle scenario and the storm, each with 20 tickers of 100 ms
  at priority 2, under `young=offload`, three runs each. A matrix has 159
  rows (153 before). The device script and the weekly run name no parts,
  so they have it too.
- **The report.** `scripts/shell-report.py`: tables of the `delays` rows,
  and two `--bar` columns over every row: Delays fired, and Delays late
  (the longest timer lateness and the longest Process lateness, with the
  counts at 10 ms and at 100 ms or more). A row that fired none reads 0
  and a dash; a row of an older matrix reads "?"; a value that is not a
  number is UNKNOWN; a row with a Delay 100 ms late is named in the notes.
  A late Delay changes no exit status.

No file under the core directories changed.

## The rule and what it chose

Written 2026-12-02 23:03:38, before the first part-1 launch (23:04);
`part1/rule.txt` with its hash, and whole in the module's doc. Among four
settings at priority 2, the first that fires 1100 Delays or more in every
storm run of a launch while the idle row's background workers use under
500 ms of CPU in the 10 s window, on every machine.

| Setting | Result |
|---|---|
| 10 tickers of 100 ms | fails the count: 1051 to 1064 waits |
| **20 tickers of 100 ms** | **passes: idle CPU 170 to 192 ms (Mac), 271 to 283 (iPhone), 414 to 446 (iPad)** |
| 10 tickers of 10 ms | fails the CPU bound: 571 to 1687 ms |
| 100 tickers of 100 ms, due together | fails the CPU bound |

Part 1: 42 launches a machine on the Mac, the iPhone 13 Pro and the iPad
Pro, 0 failed (`part1/table-<machine>.md`).

## Numbers: the row as built

From the after matrices' `delays.txt` (the Mac's is the tier's own
`check/matrix-mac`; the devices' are `matrix-iphone` and `matrix-ipad`),
read again from the raw rows by the main session. Three runs of each row;
about 2100 Delays a launch.

| Machine | Scenario | Fired | Timer late, mean / longest ms | Process late, mean / longest ms | Thermal |
|---|---|---|---|---|---|
| Mac | idle | 2122 to 2123 | 4.28 to 4.31 / 12.20 | 4.40 to 4.45 / 12.43 | fair |
| Mac | storm | 2107 to 2114 | 4.29 to 4.33 / 12.20 | 4.98 to 5.03 / 12.56 | fair |
| iPhone | idle | 2122 to 2125 | 4.10 to 4.13 / 12.64 | 4.32 to 4.34 / 12.92 | serious |
| iPhone | storm | 2108 to 2117 | 4.25 to 4.42 / 12.29 | 5.21 to 5.36 / 17.50 | serious |
| iPad | idle | 2113 to 2124 | 4.18 to 4.34 / 12.38 | 4.79 to 4.97 / 13.45 | fair, serious |
| iPad | storm | 2102 to 2114 | 4.21 to 4.37 / 12.20 | 5.29 to 5.40 / 19.12 | fair, serious |

- No Delay was 100 ms late, timer or Process, in any row of any matrix.
- In every row the timers fired exactly the waits the tickers completed,
  20 of 20 tickers ended, and no wait ended early.
- The Delay queue's thread was user-initiated at priority 37 on every
  machine in every launch. The storm does not reach it.
- The Process's median lateness on the devices is 5.6 to 6.4 ms, under a
  frame at 120 Hz (8.3 ms); its 99th percentile is 6.8 to 9.6 ms (over
  a frame in every storm row and in the iPad's idle rows).

**What the rows say.** The storm is not what makes a Delay late. The
timer of a 100 ms Delay is as late with the CPU free as beside the storm:
4.1 to 4.4 ms in the mean and up to 12.6 ms, on all three machines. Beside
the storm the Process adds 0.7 ms (Mac) to 1.0 ms (devices) in the mean
for its wait for a worker. The lateness grows with the wait, but less
than in proportion: part 1's 10 ms Delays fired 0.77 to 0.93 ms late in
the mean (`part1/table-<machine>.md`, setting S3).

## The timer's lateness, probed by the main session

A Delay's timer is armed with `asyncAfter` on the Delay queue
(`startDelay`, `Sources/KajoVM/Processes/External.swift`). The main
session's reading was that `asyncAfter` allows itself a slack of a tenth
of the wait. A probe checked it: `~/kajo-scratch/delay-row/leeway/`
(`probe.swift`; `rule.txt`, written 2026-12-03 01:36:28, before the first
run at 03:01, its hash in the directory's `rule-time.txt`). Three arms on
one serial user-initiated queue, interleaved, 100 timers each, in a
command-line process on the Mac: A `asyncAfter`, B a timer source with
leeway 0, C the same with the `strict` flag. Three runs (`run-1.txt` to
`run-3.txt`); the mean lateness in ms:

| Wait | A `asyncAfter` | B leeway 0 | C strict |
|---|---|---|---|
| 100 ms | 4.88, 5.28, 6.03 | 5.53, 5.48, 5.29 | 0.120, 0.098, 0.085 |
| 10 ms | 3.63, 3.21, 3.22 | 3.40, 3.45, 3.44 | 0.180, 0.089, 0.078 |

Under the rule the reading **does not hold**: a timer with leeway 0 is as
late as `asyncAfter`. What the third arm adds: a strict timer is 0.08 to
0.18 ms late in the mean (its longest 6.0 ms in run 1 and under 1.4 ms in
every other cell). So the lateness is the system holding back timers that
do not ask to be exact (timer coalescing), not the Delay queue, not the
load and not `asyncAfter`'s own slack.

What the probe does not say: the number in an app. Its 10 ms timers were
3.2 to 3.6 ms late; the shells' 10 ms Delays were 0.8 to 0.9 ms late. A
command-line process and an app are treated differently, and by how much
was not measured. The Mac was not idle during the runs (Spotlight's
indexer at 37 to 50 percent of a core); the arms were interleaved.

## The bar

All seven items of the brief are met, read from the files:

1. Every `delays` storm row fired 2102 to 2117 Delays.
2. 159 rows a matrix, three matrices: 0 failed launches, 0 checksums not
   ok, 0 fallbacks, 0 unjustified fallbacks.
3. The old 153 rows against the last core tier (6973f18) and, for the
   iPad, the weekly run of 2026-11-30:

   | Column | Mac | iPhone | iPad |
   |---|---|---|---|
   | Frames missed outside the hog rows | 15 (16 before) | 11 (13) | 1 (2) |
   | Main flips | 714 (714) | 366 (366) | 366 (366) |
   | Stalls, longest ms | 689, 20.96 (729, 24.51) | 0 (0) | 0 (0) |
   | Longest stop ms | 11.89 (14.17) | 18.22 (15.87) | 12.75 (13.95) |
   | Longest wait for a safepoint ms | 0.39 (0.37) | 6.24 (6.82) | 2.79 (1.71) |
   | Young collections on the main thread, sweep stops, main waits | 0 (0) | 0 (0) | 0 (0) |

   The one row outside the baseline's runs is the iPhone's, named above.
4. Both latenesses are in every `delays` row with the launch's thermal
   state and the queue's priority.
5. The idle rows are the cost with the CPU free (above).
6. `scripts/check-tier.sh --dry-run origin/master` named the Swift tier;
   `git diff --name-only 97d0749..HEAD` has no core path.
7. The tier passed in one log, `matrix-mac` in it.

## Starting positions

| | Position | Result |
|---|---|---|
| 1 | Tickers are no load themselves | Right at 100 and 200 Delays a second. Wrong at 1000: a Delay costs 80 to 90 µs of worker CPU on the Mac, 120 to 135 on the iPhone, 185 to 200 on the iPad |
| 2 | The Process is later than the timer beside the storm | Right, by 0.7 to 1.0 ms in the mean |
| 3 | Priority above the storm's matters | Right. At priority 1, a hundred Delays due together beside the storm ran their Processes 92 ms late in the mean on the Mac and 179 to 181 ms on the devices |
| 4 | The timer is under 1 ms late in the median on the Mac | Wrong: 4 ms for a 100 ms Delay, idle or loaded. Right for the maximum (under 20 ms) |
| 5 | A burst shows the serial queue's cost | Wrong for the timer (the burst's tail is shorter). Right for the Process with idle workers: the iPad's idle burst had 2150 waits 10 ms late or more in three runs |
| 6 | The new rows do not move the old ones | Right, but for the one iPhone row |

## Tests

- `Tests/KajoCompilerTests/DelayRowTests.swift`, two cases (spread and
  burst): a headless host runs four tickers until the VM's counter has
  seen 40 Delays fire, stops them, and asserts the five fields, no early
  wait, every wait noted once, and the timers' count equal to the
  tickers' completed waits. No wall-clock assertion.
- `scripts/check-tier-test.sh`: 213 checks (204 before); nine for the
  Delay columns and tables.
- `ClosedShellCallsTests`: `onDelayQueue` is a checked member.
- Two broken variants, by hand from copies, not committed: the lateness
  fields left out of `collectorReport` (`broken/v1-test.txt`: the test
  fails), and `--bar` dropping a late row (`broken/v2-check-tier-test.txt`:
  the delays row and the all row fail).

## Gates

`just check origin/master` on 4f162f6: `check/gates.log`, last line
`2026-12-03 00:57:15 4f162f6 check-tier done swift failed=0 4687s`. Every
line names 4f162f6; every gate `rc=0 leftover=0`. `check-tier-test` ran
first and `matrix-mac` last: the first run of a gate that decision 67's
rule added to a Swift tier.

| Gate | Here | The last Swift tier (6f64f47) |
|---|---|---|
| check-tier-test | 31 s | 31 s |
| clean-build | 20 s | 21 s |
| swift-test | 315 s | 313 s |
| tsan-load | 2821 s | 2657 s |
| kernel-test | 132 s | 130 s |
| linux | 149 s | 98 s |
| apps | 129 s | 130 s |
| new-check | 276 s | 275 s |
| matrix-mac | 814 s | 807 s (core tier, 6973f18, 153 rows) |

Tests: 506 in 7 suites, 179 in 34 (178 in 33 before), 39 in 6, 2 and 3,
in the plain gate and in the loaded sanitizer gate; 0 ThreadSanitizer
reports. The Linux gate's 51 s more are its build piece (51 s against 2:
`Shell.swift` changed and `KajoVM` was compiled again); golden 12 kernels,
kernel tests 271 of 271 at `verify=all`. No process and no container of
Kajo was alive after the run. The devices attached and used: the iPhone
13 Pro and the iPad Pro; no build waited on a prompt.

## The thin row

The tier's margins table has one THIN row:
`protocol.evaluate.aSessionsProjectRebuildsTheImageItEdited`, 251 s of
300 (0.84) in `tsan-load`. The hand-back called it "not this module's".
The main session read its history: 116 to 156 s (0.39 to 0.52) in the 27
loaded sanitizer runs of the margins tables before. In the tier's run the
module's new test, whose first case builds an image of the kernel and the
scenarios' Smalltalk, ran beside it. Neither "not this module's" nor "the
new test caused it" was shown.

The rule, written first (`~/kajo-scratch/delay-row/thin/rule.txt`,
2026-12-03 01:32:50, four seconds before the first run): two more
`tsan-load` gates on the module's code; both at 156 s or under, the 251 s
is one run of three and nothing changes; either over, the module moved
the row and owes a remedy before the record is pushed.

| Run | The gate | The row | The new test, reported | The project test, reported |
|---|---|---|---|---|
| The tier (4f162f6) | 2821 s | 251 s | 509 s | 752 s |
| Repeat 1 (1afbc03) | 2591 s | 133 s | 196 s | 525 s |
| Repeat 2 (1afbc03) | 2698 s | 144 s | 235 s | 568 s |

(`thin/check-load-1`, `thin/check-load-2`: each `rc=0 leftover=0`, 0
ThreadSanitizer reports, no THIN and no PAST row. 1afbc03 is 4f162f6 with
the doc.) Under the rule: seen once, nothing changes. In all three runs
the project test started while the new test's first case ran, so the
overlap alone does not make the row thin. A reported time holds the
test's wait for a thread of the pool; the new test's own waits read under
0.4 s in every run.

## Corrections to the hand-back

- "The sanitizer gate took 164 s more; the new test's body is about 1 s,
  so most of it is not the test (not established)": the conclusion stands
  and the evidence is the repeats. The same code took 2591, 2698 and 2821
  s, a spread of 230 s, and the last Swift tiers took 2612, 2788 and 2657
  s. The test is not 1 s there: it builds an image, was reported at 196
  to 509 s in the gate and took 39 s alone under the sanitizer beside
  twelve loops (`work/tsan-load-1.txt`).
- "A THIN margin, not this module's": not shown by the hand-back; the
  section above.
- "The timer's lateness follows the wait, about 4 percent of it": 4
  percent at 100 ms and 8 to 9 percent at 10 ms, in part 1's own table.
- The device matrices are in `matrix-iphone/` and `matrix-ipad/` of the
  work directory, not under `check/`.
- The Linux gate's slowdown "cause not established": it is the build
  piece (above).

## Found, and not this module's

- **A Delay's timer is held back by the system** (above): 4 ms for a
  100 ms Delay with the CPU free, on every machine. A strict timer would
  remove it at a cost in wake-ups that was not measured. Not briefed; the
  first open question.
- **A Delay costs 80 to 200 µs of worker CPU** (80 to 90 on the Mac, 120
  to 135 on the iPhone, 185 to 200 on the iPad, from part 1's 1000 Delays
  a second). What it is made of was not measured. Not briefed.
- **A Process at the storm's own priority is no clock.** At priority 1, a
  hundred Delays due together beside the storm ran their Processes 92 ms
  late in the mean on the Mac and 179 to 181 ms on the devices: they wait
  their turn among the storm's Processes, as the scheduler is built. The
  row's tickers run at priority 2 for that reason.
- **The new test builds an image of its own**, the only test that builds
  the scenarios' Smalltalk. It costs 39 s alone under the sanitizer. A
  shared image for such tests is not built.
- The iPhone's ring row under `young=stw` with an 18.22 ms stop in one
  run of three, at thermal state "serious".

## The open questions, as built

1. The `delays` part runs in every matrix (about 80 s more a Mac matrix).
   Built as recommended.
2. Two `--bar` columns. Built as recommended.
3. No device row's Process lateness was over a frame at the median;
   nothing to bring under that question.

## Open questions

1. Is a Delay's timer made strict, as a module of its own? It is a line
   in a core file (`startDelay`), so it owes the core tier. The new row
   measures it before and after on the Mac and the devices, and a rule
   written first weighs the lateness removed against the wake-ups added
   (the power experiment's counters). Recommended: yes, measured first
   and decided by that rule; not started.
2. Decision 66's question is still open (the A/B's arms interleaved).

## The owner's answer, 2026-12-03

The main session listed six questions of the night in its report of
2026-12-03 and asked whether it takes the recommended option on each. The
owner: "Yes, as recommended".

1. A Delay's timer is made strict as a module of its own: the core tier,
   the `delays` rows before and after on the Mac and the devices, the
   wake-ups counted, and a rule written first that weighs the lateness
   removed against the wake-ups added. The rule decides whether the strict
   timer stays. A brief follows.
2. Decision 66's question was answered the same day (the interleaved
   measurement is made).

## Since, 2026-12-03

Question 1 is built and measured: `74-strict-delay-timer.md`. Three forms
of a Delay's timer ran in one binary on the Mac, the iPhone and the iPad
under a rule written first. A strict timer is 0.03 to 0.19 ms late, but a
timer source for each Delay cost the iPad's workers a quarter more CPU,
and the rule kept the present form. Every row now carries the process's
wake-ups.
