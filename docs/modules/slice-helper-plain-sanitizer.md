# The helper test under the plain sanitizer

## Status

Brief, 2026-12-28, by the main session. The weekly run of 2026-12-28
(6007cc82, `~/kajo-weekly/2026-12-28/`) had one failed gate of 35,
plain `tsan`, on one test:
`ForeignSliceTests.twoLoopersGiveWayToTheHelper(hot: false)`.
`docs/PROCESS.md`: a failed night is the first job. The failure is not
new: decision 138 met it (alone under the plain sanitizer, 4 of 4 on
its fix and 3 of 4 before it) and left it unexplained in
`docs/OPEN.md`. It is older than decisions 156 and 157.

Small and bounded on purpose. Part 1 shows and explains; part 2 is
built only if the fix is a few lines. The fix of
`docs/modules/size-read-before-allocation.md` waits behind this and is
the next job.

## What it is

Two Processes loop over C calls of 100 microseconds on one background
worker, and a third makes 24 rounds of `ProcessorScheduler onMainDo:`.
The test reads the loopers' count of calls at the end of each round
and allows at most a quarter of the rounds (6) to come after
`pollEvery` (1024) calls or more. Before the watcher's rule W
(`docs/modules/ffi-call-slices.md`) every round waited for both
loopers' budget checks, 2048 calls.

The weekly run, plain sanitizer, interpreted: **13 rounds of 24**.
With the hot JIT in the same gate: 4. Under the loaded sanitizer the
same night: 3 and 4. In every kept run of the plain, the loaded and
the release suites (about thirty, `~/kajo-scratch/*/check*/`, and the
weekly's three): 0 and 0.

## What is known

Read by the main session in the weekly's `tsan.txt`, line 5510 on:

    foreign slice helper hot=false ended=true wrong=0 log=[15151, 17170,
    17178, 17192, 17201, 17442, 19247, 21292, 23343, 25390, 27013, 28315,
    29297, 29675, 31535, 33576, 35602, 35714, 37652, 37912, 37926, 38683,
    39798, 40175, 41263] largestStep=2051 pollEvery=1024 spares=2
    waited=8 acts=20 lowered=0 entered=0

 - Six of the steps are within 30 of 2048: on those rounds the
   helper waited for both loopers' budget checks, as on the start.
   That reads as the watcher giving no runner in those rounds, not as
   a slow one. A reading, not shown.
 - The bound counts calls and the watcher works by time (two looks
   half a millisecond apart, a slice of 5 ms). A call is 100
   microseconds of C in any build; the looks, the start of a spare
   runner and the interpreter are slower under the sanitizer. But 1024
   calls are a tenth of a second, two hundred looks: slowness alone
   does not obviously explain it.
 - The sanitizer reported no race in either gate of that night (0
   lines of "WARNING: ThreadSanitizer").

## Starting positions

Claims for part 1 to make or refute.

 1. The test fails alone under the plain sanitizer as 138 said: so
    many of ten runs, each line kept.
 2. On a slow round, what the watcher saw and did: its looks, `seen`,
    whether work was waiting, whether a spare was free, from counters
    or a trace through a test's hook. No debugger.
 3. Whether the product is at fault (the watcher leaves ready work
    waiting a tenth of a second beside calls, which would be wrong in
    any build and only shown by the sanitizer's timing) or the test
    (its measure does not hold under the sanitizer, and why).
 4. Why the loaded gate passes where the quiet one fails.
 5. If the product is at fault: the same order made without the
    sanitizer, by a hook that makes a look slow or holds a spare.

## Parts

 1. **Show and explain.** Positions 1 to 5 under "As measured" in this
    file. If the cause is in the product and its fix is more than a
    few lines, or changes how a runner is given or taken
    (`docs/models/run-slots.md`), hand back there: that is a brief of
    its own and may be a decision.
 2. **The fix, if it is small.** In the product: with a made-order
    test that fails without it, its broken variant and its row. In the
    test: only by a rule said before any number of the new form, with
    what the old measure got wrong; the test still fails with
    `watcherIgnoresWaitedWork`.

## Tests

Each prints what it compared, waits on progress and makes the order it
asserts. The existing margin lines stay.

## The bar

 - The test alone under the plain sanitizer passes ten times of ten on
   the final commit and fails on the starting commit as part 1 showed.
 - `ForeignSliceTests` whole: plain debug, release five times, and
   under the plain sanitizer.
 - The broken variant of the helper test still fails.
 - If product code changed: the build stops after its own tests for
   the review (`docs/PROCESS.md`, step 4a), then `just check` and
   `just check --only tsan-load,seeded,model-check,soak` on the final
   commit. If only a test changed: `just check --only
   check-tier-test,swift-test`. The whole plain `tsan` gate (2.4
   hours) is the weekly run's, not the agent's.

## Rules of the house that bind here

 - A change to how a runner is given or taken is a change to a
   concurrent protocol: stop and say so; the model changes first.
 - A new rule in the VM has a test that fails without it and its row
   in `docs/INVARIANTS.md` in the same commit.
 - A bound is not moved after a number. A commit that changes an
   expected result (the test's bound or its measure) is named in the
   hand-back's first lines.
 - A test waits on progress, never on a clock.

## Not in this module

The time slice and `pollEvery`. The watcher's design. The allocation's
fix. Any other test of the plain `tsan` gate.

## Deliverables

"As measured" in this file; the fix and its test if part 2 is built,
with "As built"; the kept runs in `~/kajo-scratch/slice-helper-sanitizer/`;
a hand-back that says first what is not met and whether an expected
result changed.

## As measured

Part 1, 2026-12-28, by a build agent on 3e49542c. Work files:
`~/kajo-scratch/slice-helper-sanitizer/part1/` (file names below are
there). **The product is at fault, in every build. Part 2 is not built**:
the fix changes when the watcher gives a runner, and the model does not
have the step that is wrong. No product or test file is changed.

### The cause

The watcher's rule W is written to count looks *since work began to
wait* (`docs/modules/ffi-call-slices.md`, "Part 3"; the comment in
`watcherLoop`): a look that finds a holder in Kajo code does not count,
and does not set the count back. The code does set it back. At the top
of each pass `watcherWantLocked` says "nothing to do" when no slot is
free, and with one background worker no slot is free whenever one looper
is in Kajo code. The watcher then goes to sleep and sets `waitedLooks`
to 0, with the work still waiting. The looper's next call wakes it some
30 microseconds later and the count starts again. So W still counts
looks in a row, the form commit 3784c358 meant to replace: ten passes
running must each find a slot free. From `trace-1-helper.false.false.txt`,
4605 ms in, work waiting throughout and two runners idle:

    look  away=1 waited=3
    sleep away=0 waited=3
    wake  away=1 waited=0
    look  away=1 waited=1

### The positions

1. **Shown, and worse than 138 said.** The test alone under the plain
   sanitizer failed 9 runs of 10 (`start-1.txt` to `start-10.txt`,
   `start-rc.txt`, `start-table.txt`). Rounds past the bound (6 allowed):
   interpreted 6, 13, 13, 22, 20, 21, 21, 17, 23, 15; hot 5, 7, 8, 10, 7,
   10, 11, 6, 4, 15. No sanitizer report.
2. **Shown** (a trace through a test's hook, `probe.patch`, taken out
   again; `trace-sum.txt`, `trace-read.txt`). In the waiting Process's 24
   waits, three runs, interpreted: 3287 to 3733 looks, 75 to 77 percent
   of them with every runner away, no call seen at two looks, 1864 to
   2775 sleeps with the work still waiting. A wait of 176 ms had 266
   looks, 193 with every runner away, and a count that never passed 5 of
   10. The brief's reading holds: no runner was given, not a slow one.
   A runner could always be had: a spare stood idle (every look of one
   run) or was not started (most looks of the two others; at most 2 of
   the VM's spares were ever started).
3. **The product.** The same binary with the count kept across a sleep
   while work waits (`probe2.patch`, three lines, an experiment and not a
   proposed fix) passed 5 of 5 under the sanitizer, 0 slow rounds in
   both engines, largest step 97 to 386 calls; without it 0 of 5
   (`tsan-keep-*.txt`, `tsan-off-*.txt`, interleaved). The test's
   measure is right: it found the fault. Its bound is not to be moved.
4. **Shown in part.** In three runs beside twelve loops (`loaded-*.txt`,
   `loaded-sum.txt`; the probe build) against three quiet ones after them
   (`quiet-*.txt`): the watcher slept with work waiting at 23 to 33
   percent of its looks against 55 to 60, so a count reached 10 more
   often; and 2 to 13 looks a run saw one call twice (the older rule,
   which acts at once), against 0. 13 to 43 acts came in the waits
   against 1 to 4. That calls and wake-ups take longer beside load is the
   likely reason for both; it was not measured. The loaded gate is no
   proof that W works: one of the three read 5 of the allowed 6.
5. **Shown, release build, no sanitizer, no hook that slows anything.**
   Each looper hashes a String after its call (one primitive, no poll),
   so its Kajo part has a length. Three runs a row, both arms
   interleaved, interpreted (`rel-<doublings>-off|keep-*.txt`):

   | String | Kajo part, about | slow rounds of 24 | longest wait | with the count kept: slow, longest wait |
   |---|---|---|---|---|
   | 8 bytes | 0 | 0, 0, 0 | 18 ms | 0, 0, 0; 6 ms |
   | 8 KB | 11 us | 5, 5, 5 | 220 ms | 0, 0, 0; 12 ms |
   | 32 KB | 42 us | 10, 14, 11 | 270 ms | 0, 0, 0; 13 ms |
   | 128 KB | 170 us | 21, 21, 24 | 429 ms | 0, 0, 0; 21 ms |
   | 512 KB | 680 us | 24, 24, 24 | 1121 ms | 0, 0, 0; 162 ms |

   The Kajo part is worked out from the longest waits of the last two
   rows (1.3 us a KB), not measured by itself. The hot JIT reads the
   same way. At 512 KB the watcher looked 32 700 times a run, found every
   runner away every time and never acted. The trace was on in these
   rows; with it off, at 32 KB, 2 of 2 failed and 2 of 2 passed with the
   count kept (`notrace-12-*.txt`). One looper beside a Delay has the
   fault too: at 128 KB all twelve wake-ups came at the budget check,
   683 calls, W acting 0 times (`delay-14-off-*.txt`, 2 of 2).

So a Process that calls C and then works on the result for a few tens
of microseconds, which is what an app's background work does, holds
other work back for 0.1 to 1.1 s with spares unused. Part 4e's rows had
loops with almost nothing but calls in them, and could not show it.

### Where this brief was wrong

 - "In every kept run ... 0 and 0": not so (`../history.txt`, 213 kept
   lines). The loaded gate read 1 slow round in the nights of 12-25 and
   12-26 and in 138's core tier, and the address sanitizer 1 and 1.
 - The numbers it read in the weekly's log are right, and so is its
   doubt that slowness alone explains them.

### Why the model did not find it

`RunSlots.swift`'s watcher takes its later looks one after another (from
state 7 to 8 and back) and never evaluates or sleeps between them, so
its count has no way to be lost. The product's does both at every pass.
`docs/models/run-slots.md` says W's timing is the rows' to show.

### What a fix has to settle

 - The model first: later looks go through the evaluation and the sleep,
   the count's reset there is a rule, and the code as it is now is its
   broken variant.
 - When the count ends. Kept across a sleep, it can outlive its work:
   work drained while the watcher sleeps and new work after it would get
   a runner early. The experiment did not close this.
 - The price. With the count kept W acts 11 to 45 times a run (rows of
   8 KB and more, and the sanitizer's) where the same binary without it
   acted 0 to 14 times. Part 4e's cost rule (its idle rows and the
   loopers' own calls a second among them) was not run on it.
 - A test without the sanitizer: the 128 KB row fails on the start in
   every run of both tests here.

## Open questions

None before part 1. After it: is W's count kept across the watcher's
sleep while the same work waits (model first)? Recommended: yes, as a
brief of its own; the test and its bound stay as they are and stay red
in the plain `tsan` gate until then.
