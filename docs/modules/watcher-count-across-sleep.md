# The watcher's count across its sleep

## Status

Brief, 2026-12-28, by the main session. The fix for the one failed gate
of the weekly run of 2026-12-28 (plain `tsan`,
`ForeignSliceTests.twoLoopersGiveWayToTheHelper`), which part 1 of
`docs/modules/slice-helper-plain-sanitizer.md` showed to be the
product's fault. `docs/PROCESS.md`: a failed night is the first job,
and a follow-up for a bug a module found starts without asking. It
meets a rule already decided (FFI-22); it decides no new one. The fix
of `docs/modules/size-read-before-allocation.md` waits behind it.
Part 1 is done ("As measured"); parts 2 and 3 wait for the answer to the
open question.

## What it is

Rule W of part 4e (`docs/modules/ffi-call-slices.md`): work that has
waited a slice's worth of the watcher's looks, each of which found
every runner holding a slot away in C, gets a runner. The count of
those looks is `waitedLooks` in `watcherLoop`
(`Sources/KajoVM/Workers/Spares.swift`).

The watcher sleeps whenever its evaluation finds nothing to do, and
`watcherState` finds nothing to do when no runner is away at that
moment. A Process that calls C and then works on the answer is in
Kajo code at some of the looks. Each such pass sleeps and sets the
count to 0 with the work still waiting; the looper's next call wakes
the watcher and the count starts again. So the count reaches a slice's
worth only by a run of looks that all fall inside calls: W still
counts looks in a row, which commit 3784c358 meant to end.

For a program: other work waits 0.2 to 1.1 s beside such a Process
while a spare runner is idle. FFI-22 ("Work that waits beside short
calls back to back gets a runner") does not hold.

## What is known

Shown by part 1 unless it says "read"; the files are in
`~/kajo-scratch/slice-helper-sanitizer/part1/`, and the main session
read them (`../verify/rule.txt`).

 - Read by the main session: `Spares.swift` 289 to 299 sets
   `waitedLooks = 0` and waits when `watcherWantLocked` answers no want
   at two readings, whatever waits; the comment at 262 says a look that
   finds a holder in Kajo code does not count.
 - Alone under the plain sanitizer the helper test fails 9 runs of 10
   (`start-rc.txt`), 6 to 23 slow rounds of 24 without the JIT.
 - The same binary with one change, the count kept across a sleep
   while work waits (`probe2.patch`, a switch read from the
   environment): 5 of 5 pass under the sanitizer with 0 slow rounds,
   where 5 of 5 fail without it, interleaved (`tsan-keep-*.txt`,
   `tsan-off-*.txt`).
 - Release, no sanitizer, each looper hashing a String after its call,
   three runs a row, slow rounds of 24 without and with the count
   kept: 8 bytes 0 0 0 and 0 0 0; 8 KB 5 5 5 and 0 0 0; 32 KB 10 14 11
   and 0 0 0; 128 KB 21 21 24 and 0 0 0; 512 KB 24 24 24 and 0 0 0. The
   longest wait: 18, 220, 270, 429 and 1121 ms against 6, 12, 13, 21
   and 162 ms.
 - One looper beside a Delay has the fault too (`delay-14-off-*.txt`).
 - With the count kept W acts 11 to 45 times a run where it acted 0 to
   14 times. Part 4e's cost rule was not run on it.
 - The model (`models/`, `RunSlots.swift`; `docs/models/run-slots.md`)
   takes the watcher's later looks one after another and never
   evaluates or sleeps between them: its count cannot be lost, so it
   could not find this.
 - The experiment is not the fix: a count kept across a sleep can
   outlive its work (the work drained while the watcher slept, new work
   after it gets a runner early). Not closed.
 - The loaded sanitizer gate is thin on the same test: 5 of the
   allowed 6 in one run of part 1, 1 slow round on the nights of
   2026-12-25 and 2026-12-26.

## Starting positions

Claims for part 1 to make or refute; each was written from part 1's
report and one reading of the code.

 1. The model with the evaluation and the sleep between later looks,
    and W's count as the code has it, reaches a state the present
    model cannot: work has waited through a slice's worth of looks
    that found every runner away, and the watcher has not acted and is
    asleep. That state is the fault, and the code as it is becomes the
    model's broken variant.
 2. The order can be made in a test without the sanitizer and without
    a clock, through the hook the watcher already calls before it
    sleeps (`watcherBeforeSleep`) or one beside it: a looper in Kajo
    code at chosen looks. It fails on the starting commit.
 3. When the count ends is one of these, and the model says which
    holds FFI-22 without giving a runner for work that has not waited:
    the count is kept across a sleep only while work waits at the
    sleep, and is set back by the first look that finds none; or the
    count is replaced by the time since work began to wait, read at a
    look. Say which is smaller and which the model can hold.
 4. The fix touches `watcherLoop` and nothing a worker's fast way
    reads: no new word, no new wake, no new ordering.
 5. The price: part 4e's cost rule as it was written
    (`~/kajo-scratch/ffi/part4e/rule.txt`), the final commit against
    the starting commit, reads yes. The acts and the spares started a
    run are said beside it.

## Parts

 1. **The model and the made order; build no fix.** Positions 1 to 3:
    the model's new step with the code as it is as its broken variant,
    in the same commit as its doc; the made-order test as a patch in
    scratch with its failing run. Under "As measured" here. If the
    model shows the fix needs a new word, a new wake or a new
    ordering, hand back: that is a decision.
 2. **The fix** in `watcherLoop`, by position 3 as the model holds it:
    the made-order test, the broken variant behind a test switch (the
    present code), its row in `SwitchTableTests`, FFI-22's row in
    `docs/INVARIANTS.md` naming it, the comment at the count said
    right.
 3. **The cost**, position 5, and the tests of the bar. Then stop for
    the review (`docs/PROCESS.md`, step 4a) before any heavy check.

## Tests

Each prints what it compared, waits on progress and makes the order it
asserts.

 - The made-order test of position 2: fails on the starting commit and
   with the broken variant, passes on the final commit.
 - `twoLoopersGiveWayToTheHelper` and `aLoopOfShortCallsGivesWayToADelay`
   keep their bounds and their measures. No bound moves.
 - The rows of part 1 (a looper that hashes a String after its call)
   are a measurement kept in scratch, not a test with a clock.

## The bar

 - The helper test alone under the plain sanitizer: ten of ten on the
   final commit (the start: one of ten).
 - Part 1's release rows on the final commit, three runs a row: 0 slow
   rounds in every row, the longest waits said beside the start's.
 - The model: the new step, the present code as a broken variant that
   the model finds, `model-check` green; the counts of states before
   and after in the doc.
 - A rule written before any number: part 4e's cost rule, unchanged,
   final against start, aligned builds, with its control. A row over
   its bound is not met and is said first.
 - `ForeignSliceTests` whole: debug, release five times, plain
   sanitizer.
 - After the review: `just check` and `just check --only
   tsan-load,seeded,model-check,soak` on the final commit. The whole
   plain `tsan` gate is the weekly run's.

## Rules of the house that bind here

 - A change to a concurrent protocol starts in its model and the model
   changes in the same commit. The watcher's sleep and wake are that
   protocol.
 - A new rule in the VM has a test that fails without it (a broken
   variant behind a test switch) and its row in `docs/INVARIANTS.md`
   in the same commit.
 - A test waits on progress, never on a clock; makes the order it
   asserts; prints what it compared.
 - A speed claim is decided by a rule written before the numbers, on
   aligned builds, with a control.
 - A commit that changes an expected result is named in the
   hand-back's first lines. None should change.

## Not in this module

The time slice, `pollEvery`, the half millisecond between looks. Rule
D. The watcher's rule for a call seen at two looks. The allocation's
fix. Any other test of the plain `tsan` gate.

## Deliverables

"As measured" and "As built" here; the model's step and its doc; the
fix, the test, the switch and the rows; the kept runs in
`~/kajo-scratch/watcher-count/`; a hand-back that says first what is
not met and whether an expected result changed, with the map of the
files a reviewer needs.

## As measured

Part 1, 2026-12-28, by a build agent on c6f4ca07. Work files:
`~/kajo-scratch/watcher-count/` (file names below are there). **Parts 2 and
3 are not built.** The fault is shown in the model and by a made order.
Each of position 3's two ways mends it, and each can give a runner to work
that has not waited, which position 3 rules out. The way that does both
needs a word that every dequeue which empties the queue writes. That is the
question at the end. No product
or test file is changed; no expected result changed.

### The positions

1. **Made.** The model's watcher now evaluates and may sleep between two
   looks (`docs/models/run-slots.md`, "The watcher's count across its
   sleep"). With the count ended at every sleep, as the code has it, claim 2
   (waited work gets a runner) breaks in `loopingCalls`, under store buffers
   and under sequential consistency: not an ordering. States of
   `loopingCalls`: 2536 and 1285 before, 4529 and 2517 after
   (`model/start.txt`, `model/check.txt`; `just model-check` rc 0, 68 s).
   The new steps also found a step of the old model that no mutex allows (a
   runner's wake and unlock in one), which read as a lost wake; it is
   corrected and no older answer changed.
2. **Made, with a hook beside the old one.** `made-order-test.patch` (the
   seam and the test, no fix). One background worker; each call of the
   looper stays in C until the watcher has done one look, and the next goes
   away only once the watcher sleeps. `watcherBeforeSleep` alone is not
   enough: nothing tells a test that a look has read the runners
   (`watcherLooks` is counted before the reading), so the patch adds
   `watcherLooked`, called at the look's end. On the starting commit, debug,
   no sanitizer, it fails 10 of 10 (`runs/start-*.txt`), each run the same:
   41 looks found the work waiting and every runner away, the watcher slept
   after each, no call was seen twice, and it acted 0 times. With the count
   kept while work waits (`experiment-kept.diff`, one line, in a scratch
   clone and nowhere else) it passes 10 of 10 (`runs/kept-*.txt`): the act
   comes at look 10 of 10. Not run under the sanitizer, beside load or in a
   release build.
3. **Refuted in part.** Both ways hold claim 2. Neither holds "without
   giving a runner for work that has not waited" (claim 3): when the work is
   taken while the watcher sleeps and other work is made, the watcher wakes
   to "work waits" and cannot tell the two apart, so the new work gets its
   runner at its first look. "Set back by the first look that finds none"
   does not help, since no look falls in between. The time since work began
   to wait has the same gap, and is the larger change (a clock read and a
   second form of the rule). **The code as it is does not hold claim 3
   either**: the same happens between two looks, half a millisecond apart.
   In looks the early act is as early in both; what the kept count changes
   is that the window is as long as a sleep, which has no bound.
4. **Holds for claim 2, not for claim 3.** The count kept while work waits
   is one condition in `watcherLoop`. Claim 3 needs a word written by a
   worker under the scheduler lock where a dequeue, or the termination of a
   ready Process, empties the queue (the model's `whenTheQueueWasEmptied`,
   which holds all three claims). It needs no new wake and no new ordering.
5. **Not run.** There is no fix to price.

### What an early runner costs

Read, not measured. An act takes a slice's worth of counted looks whoever's
work they found, so a kept count adds no act that was not paid for by ten
looks at which work waited and every runner was away. The act signals an
idle runner, or starts a spare: at most eight in a VM's life, idle and
untimed after. No program sees another answer.

## Open questions

When does W's count end? It is asked because the brief sends a new word back
as a decision, and position 3 cannot be met without one.

 - **A. Kept across a sleep while work waits** (recommended). It meets
   FFI-22, changes one condition in the watcher's own thread and nothing a
   worker runs. An early runner stays possible, as it is today, and claim 3
   stays in the model as not held.
 - **B. A, and ended when the queue was emptied.** It holds claim 3 too, at
   the price of a word written by workers at each dequeue that empties the
   queue.

**Answered 2026-12-28 by the main session, for the owner to overturn:
A.** The owner's word for a choice of this kind, the day before:
"Choose whatever makes sense for a production grade implementation and
future development PoV".

 - The runner that A can give early is early by at most a slice's
   worth of looks (5 ms at the default): new work gets it at its first
   look with every runner away in place of its tenth. It is never a
   runner for no work, since the act asks for work at that look. Read
   in `watcherLoop`, not measured.
 - The code before this module does not hold claim 3 either (the
   model's `whichWaysNeverGiveARunnerEarly`): B would buy a promise the
   product has never made, with a store by every worker at a dequeue
   that empties the queue.
 - A touches the watcher's own thread and nothing a worker runs.

Owed with A: the comment at the count and the model's doc say the
bound (early by at most a slice); claim 3 stays in the model as not
held, by choice.
