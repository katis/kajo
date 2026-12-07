# A strict timer for a Delay, measured: the present timer stays, and a timer source for each Delay costs the iPad

The owner's answer to decision 68's question 1 (2026-12-03: "Yes, as
recommended": a Delay's timer is made strict as a module of its own,
measured before and after under a rule written first). Built by a build
agent on 2026-12-03 from the brief `docs/modules/strict-delay-timer.md`
(95494db the instrument, ffdb600 the forms, 289b6c2 the rule, 8a0714f the
final code commit, 2e2cf30 the doc) and verified by the main session from
the files. The module's own account is "As built" in the brief's file.
Work files: `~/kajo-scratch/strict-delay-timer/`.

The rule chose. It kept the present form: a Delay's timer is still armed
with `asyncAfter`. What the product gained is the instrument (the
process's wake-ups in every row) and a configuration value that names the
timer's form, so the three forms run in one binary.

## Not met and not verified, said first

- **A Delay is as late as before.** In the apps a 100 ms Delay's timer is
  4.1 to 4.3 ms late in the mean on the Mac, the iPhone and the iPad; a
  1 s Delay's 64 to 71 ms; a 10 s Delay's 571 to 666 ms (5.7 to 7.1
  percent of the wait; one launch each for 1 s and 10 s).
- **Two of the six failed clauses measure nothing a form can change.** On
  the Mac both source forms failed the idle row's energy clause, in a row
  in which no Delay is armed and the forms differ in nothing. The bound
  was the range of six launches (349 mJ); twenty launches read after the
  verdict range over 1006 mJ. The rule was not changed after the rows.
- **The iPad's cost is not explained.** With 20 tickers of 100 ms its
  workers used 425 ms of CPU under the present form (418 to 444), 541 ms
  under `percent` (538 to 552) and 501 ms under `strict` (470 to 510); the
  Mac's and the iPhone's workers used less under a source form in the
  same row. What a Delay's worker CPU is made of was not measured.
- **The size of the iPad's energy cost is not established.** The medians
  fail the clause (221.2 and 258.2 mJ against a bound of 214.0), but the
  present form's own three launches read 190.7, 194.5 and 263.5 mJ and
  the source forms' six 218.0 to 341.4 mJ. The worker CPU does not
  overlap; the energy does.
- **No clause read the energy of the 10 ms rows.** There the medians are
  higher under a source form on every machine (iPad 292 against 441 and
  460 mJ, iPhone 221 against 246 and 257, Mac 2547 against 2753 and
  2928); found by the main session reading the table.
- The source forms were not run on Linux; the strict flag compiles there.
- The seeded build's refusal of a Delay was not run (the line is above
  the form and unchanged).
- The iPhone's blocks ran from nominal to serious without waiting for
  nominal; every line has its state and the forms were interleaved launch
  by launch.
- `VMConfig` gained a one-byte field at its end. Whether an offset of
  `VMState` moved was not read: the 147 checked functions kept their
  instruction counts and the A/B's 1-worker rows read 0.996 to 1.002.
- Block L (the 1 s and 10 s Delays) is one launch for each form and
  machine. The Mac's `strict` launches there read 19.4 and 20.4 J against
  14.4 to 15.3 J for the other forms; not explained.
- Three margins rows moved against the last core tier, none a Delay
  test (`marking.oldheapUnderConcurrentMarking` 0.31 to 0.51 of its
  bound); one run each, cause not established.

## What was built

- **The instrument** (95494db): every scenario row carries
  `ru_idle_wkups` and `ru_int_wkups` (the process's wake-ups over the
  window, from `proc_pid_rusage`) beside `ru_energy_mj`;
  `scripts/shell-report.py`'s delays tables end with the timer's form,
  the wake-ups and the energy; `scripts/check-tier-test.sh` has 220
  checks.
- **The forms** (ffdb600): `DelayTimerForm` (`now`, `strict`, `percent`)
  and `VMConfig.delayTimer`, default `now`, copied into the VM's life
  cell at its making. `startDelay` arms `asyncAfter` for `now`; for the
  other two a one-shot timer source with the strict flag on the Delay
  queue, with no leeway (`strict`) or a leeway of a hundredth of the wait
  (`percent`). The life cell holds the source from before it is resumed
  until it fired, lets it go under its lock and cancels it after the
  lock; a source pending at the VM's end is held until it fires into
  nothing, as the `asyncAfter` block was.
- **The switch**: `kajo run --delay-timer` and `kajo test --delay-timer`,
  the shells' `delaytimer=`; one refusal for any other name. The form is
  on the run line, on `kajo test`'s Delay line and in every row
  (`gc_delayTimer`).
- 8a0714f: the source's holder is `@unchecked Sendable`, because Linux's
  Dispatch does not mark `DispatchSourceTimer` `Sendable` and the Linux
  build failed on ffdb600.

## The rule and its verdict

`part1/rule.txt`, 17:37:09, committed into the brief's file at 17:37:15
(289b6c2); the first launch of the forms' rows was at 17:37:19. Its
script `scripts/decide.py` was written at 17:14:40; both hashes are in
`part1/rule-time.txt` and the main session computed them again. The
bounds come from block A, the present form against itself (six launches
of each setting on each machine).

Per machine a form passes lateness (the timer's mean under 0.5 ms for
`strict`, under 1 percent of the wait plus 0.5 ms for `percent`, in every
run of the four ticker rows) and cost against the present form (the idle
row's wake-ups and energy within the base's spread; the 100 ms ticker
row's energy no more than 1.1 times or the base's spread; a Delay's
worker CPU at both ticker settings the same way; no more frames missed;
no failed launch). `percent` is tried before `strict`; one form for all
machines; if none passes, the present form stays.

`part1/decision.txt`: 78 clauses pass, 6 fail, the default is `now`. Every
lateness clause passed on every machine.

| Form | Machine | Clause | Value | Bound |
|---|---|---|--:|--:|
| `percent` | Mac | idle row, energy against the present form | 695.6 mJ apart | 348.8 mJ |
| `strict` | Mac | the same | 436.1 mJ apart | 348.8 mJ |
| `percent` | iPad | 100 ms ticker row, energy | 221.2 mJ | 214.0 mJ |
| `strict` | iPad | the same | 258.2 mJ | 214.0 mJ |
| `percent` | iPad | 100 ms ticker row, worker CPU a Delay | 250.9 µs | 218.3 µs |
| `strict` | iPad | the same | 229.1 µs | 218.3 µs |

On the Mac the forms read lower than the present form in the idle row,
where nothing is armed; the clause failed on the row's own noise. On the
iPad the worker CPU is the clear fact: all six launches of a source form
are above all three of the present form.

## Numbers

Medians of three launches of 10 s, the forms interleaved launch by
launch; the main session read the Mac's, the iPhone's and the iPad's
idle and ticker rows again from the raw files (`verify/B-*.txt`).

The row with 20 tickers of 100 ms (about 200 Delays a second):

| Machine | Form | Timer late, mean ms | Process late, mean ms | Wake-ups a second | Energy mJ | Workers' CPU ms | Worker µs a Delay |
|---|---|--:|--:|--:|--:|--:|--:|
| Mac | `now` | 4.231 | 4.349 | 294 | 2091 | 162 | 78.6 |
| Mac | `percent` | 0.838 | 0.888 | 415 | 2327 | 128 | 58.7 |
| Mac | `strict` | 0.047 | 0.091 | 440 | 2240 | 124 | 56.1 |
| iPhone | `now` | 4.165 | 4.396 | 182 | 161.9 | 298 | 142.2 |
| iPhone | `percent` | 0.944 | 1.043 | 313 | 163.7 | 261 | 119.0 |
| iPhone | `strict` | 0.108 | 0.204 | 321 | 163.7 | 255 | 115.3 |
| iPad | `now` | 4.133 | 4.832 | 207 | 194.5 | 425 | 197.6 |
| iPad | `percent` | 1.053 | 1.354 | 358 | 221.2 | 541 | 250.9 |
| iPad | `strict` | 0.185 | 0.396 | 416 | 258.2 | 501 | 229.1 |

The idle row with no ticker reads 242, 121 and 156 wake-ups a second (Mac,
iPhone, iPad), so the tickers add about 50 to 60 under the present form
and 170 to 260 under a source form: the system joins the timers of the
present form.

The row with 10 tickers of 10 ms (about 1000 Delays a second), `now` /
`percent` / `strict`: the timer 0.86 / 0.13 / 0.05 ms late on the Mac,
0.79 / 0.17 / 0.10 on the iPhone, 0.92 / 0.23 / 0.15 on the iPad; a
Delay's worker CPU 75.0 / 75.0 / 60.3 µs, 121.9 / 129.8 / 125.9 µs and
181.1 / 151.5 / 142.7 µs.

Beside the storm the Process's mean lateness for a 100 ms Delay was 4.99,
5.44 and 5.22 ms under the present form, 0.80, 1.04 and 1.05 ms under
`strict`, 1.43, 1.75 and 1.89 ms under `percent`.

Long Delays (block L, idle, 60 s, one ticker, one launch each; the
timer's mean lateness):

| Machine | Wait | `now` | `percent` | `strict` |
|---|---|--:|--:|--:|
| Mac | 1 s | 70.6 ms | 8.3 ms | 0.07 ms |
| Mac | 10 s | 666.2 ms | 96.3 ms | 0.10 ms |
| iPhone | 1 s | 65.2 ms | 8.3 ms | 0.13 ms |
| iPhone | 10 s | 571.0 ms | 98.1 ms | 0.27 ms |
| iPad | 1 s | 64.2 ms | 8.7 ms | 0.28 ms |
| iPad | 10 s | 665.1 ms | 97.2 ms | 0.17 ms |

The probe (a command-line process on the Mac, three runs, four arms) adds
one fact: a timer source without the strict flag and with no leeway is as
late as `asyncAfter` at 10 and 100 ms (3.3 to 6.3 ms) and 2 to 5 ms late
at 1 s and 10 s, where `asyncAfter` is 32 to 35 ms and 490 to 496 ms
late. That form was not run in the apps.

No launch of the forms' rows missed a frame and none fired a Delay 100 ms
late in the 10 ms and 100 ms rows.

## The bar

1. Met. The rule's time is before the first row of the forms and the
   default is what the rule chose.
2. Not applicable: no strict form is the default.
3. Met. The after matrices (Mac and iPhone in the tier, the iPad by
   `scripts/device-rows.sh` before it): 159 rows each, 0 failed launches,
   0 checksums not ok, 0 fallbacks, 0 unjustified. Frames missed outside
   the hog rows 11 (20 before), 10 (10) and 1 (1); main flips 714, 366
   and 366 as before; Delays fired in the `delays` rows 12 697, 12 688 and
   12 656, none 100 ms late. Two rows are named: the longest scavenge
   stop of a `stw` ring run was 21.58 ms on the iPhone (14.34 to 16.37
   before, every run at serious) and 15.96 ms on the iPad (11.51 to 12.75
   before). The ring fires no Delay. The iPhone's storm under `stw`
   missed one frame in one run (rows missing frames 4 against 3, frames
   10 against 10).
4. Met. The idle row's energy on the Mac has a median of 2588 mJ against
   2309, inside the base's spread; the devices are inside their earlier
   ranges. The wake-up fields are new and have no earlier row.
5. Met. `just arc-check`: 162 of 162 names found, the 147 functions with
   the instruction counts of the last core tier. The aligned A/B against
   54ad665: 1 worker 0.996 to 1.002; 8 workers 0.989 to 1.039 with
   instructions ratios 1.000 to 1.003; the three rows above 1.02 (`ivars`,
   `st-sends`, `storeheavy`) have fastest launches of 233 and 233, 179 and
   179, 271 and 273 ms (decision 72's reading: the floors agree).
6. Met. The Linux gate passed (517 of 517 VM tests plain and beside
   twelve loops, 12 of 12 alive). The kernel tests' Delay line there:
   1634 fired, the longest 10 188 µs late, before; 1633 and 8811 µs after.
7. Met, with the iPhone's blocks not cooled.
8. Met. `check/gates.log`: `2026-12-03 21:11:56 8a0714f check-tier done
   core failed=0 8055s`, 22 gates each `rc=0 leftover=0`, every line on
   8a0714f.

## Starting positions

1. Right. A strict timer on the Delay queue is 0.03 to 0.19 ms late in
   the mean in the apps on all three machines.
2. Right that the present form's lateness grows with the wait; at 1 s and
   10 s it is close to a share of it (5.7 to 7.1 percent in the apps).
3. Wrong on the iPad (a Delay's worker CPU 16 and 27 percent higher with
   100 ms tickers), right on the Mac and the iPhone in that row. With
   10 ms tickers it was lower or level on the Mac and the iPad and 3 to
   6.5 percent higher on the iPhone.
4. Wrong. 200 Delays a second are about 50 to 60 wake-ups a second under
   the present form, not 200.
5. Right for `strict`, near for `percent`.
6. Right for the wake-ups and the code; the idle energy clause failed on
   the Mac on noise.
7. Right: no row outside `delays` fires a Delay.
8. The strict flag compiles on Linux; the forms were not run there.

## Tests and broken variants

- `Tests/KajoVMTests/Processes/DelayTimerTests.swift`, five tests: every
  form fires twenty Delays and leaves no source held or alive; 10 000
  fired sources are let go (both source forms); a VM ended with a Delay
  pending in a source form, with the freed state overwritten; primitive
  25 with the extreme integers in each form; the option's three names and
  its refusal. `DelayQueueTests` (two tests) and
  `ShellCloseTests.aShellClosedWithADelayPendingFreesItsVM` run in every
  form. The VM bundle has 513 tests (508 before).
- Broken variants, by hand from a copy, never committed (`broken/`): the
  source not held (no Delay of a source form fires; the tests fail at
  their bounds on `fired == 20` and `timersPending == 0`); the source
  never let go (held 20 and alive 20 after twenty fired, 10 000 of 10 000,
  and 1 after a VM's end). The main session read both outputs.
- The options, quoted: `kajo test --delay-timer` printed `delayTimer=now
  ... delayLateMaxUs=10084`, `delayTimer=strict ... delayLateMaxUs=111`
  and `delayTimer=percent ... delayLateMaxUs=305` (three Delays each;
  the agent's runs). `kajo run --delay-timer` with each of the three
  names ran `fib` to its checksum and printed the form, and `soon` was
  refused with exit status 1 (`kajo test`: 2) (the main session's runs,
  `verify/kajo-run-options.txt`).

## Gates

The core tier on 8a0714f, 8055 s (7616 s on 66ef0e4, the last one). The
same or close: `tsan-load` 2646 s (2646), `swift-test-load` 368 (361),
`linux` 676 (727), `ab` 335 (335), `matrix-mac` 868 (823), `matrix-iphone`
932 (875). Longer because the core's sources changed and each gate built
them again: `seeded` 231 (62), `test-release` 182 (87), `arc-check` 61
(7), `fuzz` 670 (608). 0 ThreadSanitizer reports in the five bundles.
Fuzz: four targets, "libFuzzer build: ok", 0.76 to 3.0 million runs in
602 s each. The margins table has no THIN or PAST row.

## Corrections to the hand-back

- "The Mac and the iPhone use less worker CPU under the source forms"
  holds for the 100 ms row. With 10 ms tickers the iPhone's workers used
  3 to 6.5 percent more a Delay (the doc's table says so).
- The iPad's energy was handed back as a cost of 14 and 33 percent. The
  medians say so; the present form's own launches spread as widely
  (above). The worker CPU is the part that is shown.
- The hand-back quoted no `kajo run` with a valid form; the main session
  ran the three.
- The 10 ms rows' energy, higher under a source form on every machine,
  was in the table and in no sentence.

## Found, and not this module's

- `asyncAfter` holds a long timer back by a share of its wait: a 10 s
  Delay is about 0.6 s late in an app. A program that counts ticks of a
  1 s Delay in place of reading the clock runs 6 to 7 percent slow.
- The Mac's idle shell reads 2.3 to 3.3 J of process energy in a 10 s
  window from launch to launch with nothing changed.
- A Delay costs the workers 56 to 250 µs of CPU, by machine and form
  (decision 68 found 80 to 200 µs); what it is made of is not known.

## The open questions, as built

1. The 1 percent leeway with no cap: built as the form `percent`, not
   the default. Under it a 10 s Delay was 96 to 98 ms late in the mean
   and three of the Mac's and the iPhone's twelve crossed 100 ms.
2. The form is a value of a VM's configuration: built so.
3. The wake-up fields stay in every row with the present form kept:
   built so.

## Open questions

1. Does the present form stay the default? Recommended: yes. The rule
   says so, and the iPad's worker CPU alone would have failed both
   source forms.
2. Do the two source forms stay in the product as a configuration value
   (about 120 lines of `Processes/External.swift` and their tests), with
   no program choosing them? Recommended: yes, until a later timer
   module is measured against them in one binary; then the forms that
   lose are removed.
3. Is a timer that is on time and does not cost a source for each Delay
   the next module (one strict timer for the process, armed again for
   the earliest pending Delay), measured first on the iPad? Recommended:
   not now. It is a row of the plan as an idea; no program in the tree
   needs a Delay on time, and its first part would be to measure what a
   Delay's worker CPU is made of. The owner may want it sooner for the
   long Delays (0.6 s late at 10 s).

## The owner's answer, 2026-12-07

The main session reported the module on 2026-12-04 and asked whether it
takes the recommended options on the open questions of decisions 74 and
75. The owner, on 2026-12-07: "Yes, as recommended".

1. The present form (`now`) stays the default.
2. The two source forms stay in the product as a configuration value that
   no program chooses, until a later timer module is measured against
   them in one binary.
3. One strict timer for the process is not the next module. It stays a
   row of `docs/PLAN.md` as an idea.
