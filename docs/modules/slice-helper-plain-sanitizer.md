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

## Open questions

None before part 1. If the product is at fault and the fix is not
small, how it is fixed comes back as a question.
