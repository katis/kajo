# 158. The watcher's count of waited looks is kept across its sleep: the weekly run's red, fixed

2026-12-28. One build agent, nine commits (303256a0 to 77034108; the
only change to product code is 9485efb7). The brief, what was measured
and what was built: `docs/modules/watcher-count-across-sleep.md` ("As
measured", "As built", "After the review", "The heavy checks"); why it
was asked: `docs/modules/slice-helper-plain-sanitizer.md`. Fourth build
under step 4a of `docs/PROCESS.md`. Checked by the main session under
three rules, each written before the hand-back it reads was opened
(`~/kajo-scratch/watcher-count/verify/rule-part1.txt`,
`rule-part23.txt`, `rule-final.txt`, the readings at their ends, the
main session's own runs in `verify/`).

The red: the weekly run of 2026-12-28 failed one gate of 35, plain
`tsan`, on `ForeignSliceTests.twoLoopersGiveWayToTheHelper` (13 slow
rounds of 24, bound 6). The product was at fault. Rule W of part 4e
counts the watcher's looks at which work waited with every runner away
in C, and gives the work a runner at a slice's worth of them. The count
was set to 0 each time the watcher slept, and the watcher sleeps
whenever its evaluation finds no runner away: a Process that calls C
and then works on the answer made that happen again and again, and the
count seldom came to ten. FFI-22 did not hold for such a Process.

## What is not met, first

 - **`tsan-load` was red in the module's own heavy checks, on another
   test.** `ForeignFastWayTests.aReadingOfACallIsOfOneCall`, its broken
   case, read `kt_hold` where `kt_count` is wanted; no sanitizer
   report; 9920 s of the gate's 10800. It is the line of decision 143,
   now seen twice in `tsan-load`. Read by the main session: the test
   asks one reading of a call's record (`awayCallForTest`), its hook
   filters seam points by their number, and this module changes the
   watcher's count and adds one seam point of the watcher: it cannot
   reach the reading. The build agent tried 143's lead (another worker
   writes the next record) under a rule written first: not shown, the
   Process stayed on its worker in 40 runs of 40. The
   gate was not run again: a red on a listed test is read against its
   entry (`docs/lessons/process.md`). The night's gates are its next
   reading.
 - **The whole plain `tsan` gate has not run on the fix.** It is the
   weekly run's (2.4 h); next on 2027-01-04. What ran: the failing test
   alone under the plain sanitizer, ten of ten with 0 slow rounds in
   both engines (the start: one of ten), and `ForeignSliceTests` whole
   under it once.
 - **Claim 3 of the run slots' model ("no runner early") is not held,
   by choice** of the main session, for the owner to overturn. Work
   taken while the watcher sleeps and other work made ready look the
   same to it, so the new work can get its runner at its first look
   that finds every runner away in place of its tenth: early by at most
   a slice's worth of looks less one. That is looks, not time: the main
   session's "5 ms" was wrong as a bound (nine such looks take at least
   4.5 ms, and longer when the runners are often in Kajo code). Never a
   runner for no work. The code before did not hold the claim either
   (both between two looks). The other way, a word every worker writes
   when a dequeue empties the queue, was not built. No test makes an
   early runner in the product; the model does.
 - **"Gets a runner" says more than is checked.** Claim 2 and FFI-22
   hold that the watcher acts. Its act signals an idle runner or starts
   a spare and ends the count; that runner takes a slot only while the
   looper is in C, and when the looper is back in Kajo code by then the
   work waits another slice's worth of counted looks. Read, not shown,
   as the reason the longest round at 512 KB is still 152 ms (39 to 46
   acts for 24 rounds). `docs/models/run-slots.md` says it under "Not
   modelled"; the lead is in `docs/OPEN.md`.
 - **Two of the review's findings in the new test were fixed by
   reading**, not by a run that fails before the fix: the first call's
   wait (making the order needs a seam between `awayRunner`'s load and
   its lock) and the void door (no call was seen twice with calls of
   3 ms). No test tells a count that ends at a sleep with no work from
   one that never ends at a sleep; in the model both hold the same
   claims.
 - **The cost rule was read before the review**, against step 4a: the
   brief, the main session's, put it there. The review changed no file
   under `Sources/`, `lower/`, `kernel/`, `tools/` or `types/` (git's
   same objects in 76669d37, where the rule was read, and in the final
   commit), so the readings stand. Binaries were not compared.

## What was built

 - **The model first** (303256a0). The run slots' model lets the
   watcher evaluate and sleep between looks, and has when the count
   ends as a rule with five values. With the count ended at every sleep
   (the code until now) it finds claim 2 broken under both memory
   models: not an ordering. `loopingCalls` 4529 states (2517 under
   sequential consistency), 5017 (2807) with the broken rule,
   `workTakenAndMadeAgain` 30411 (17284).
 - **The fix** (9485efb7): one condition in `watcherLoop`. At a sleep
   the count ends only when no work waits (a ready "any" Process or a
   watched outside signal), the question the look itself asks. No
   word, no wake, no ordering added; nothing a worker runs changed.
   The broken variant `watcherCountEndsAtSleep` is the watcher until
   now. FFI-22's row names claim 2 and both variants.
 - **A made-order test**, `ForeignWaitedCountTests
   .theCountOutlivesTheWatchersSleep`, with a new seam point
   `AwaySeamPoint.watcherLooked`: each call of a looper goes away only
   once the watcher sleeps, stays in C until the watcher has looked
   once, and the look ends only once C has returned. Two kinds of
   waiting work, a ready Process and an outside signal nobody drains.
   The watcher acts at look 10 of 10; the broken variant sees 41 looks
   and never acts. A round the order cannot vouch for is void (a call
   seen twice before the act, a call not held, a drained signal), up
   to eight rounds.

## As read

 - The helper test alone under the plain sanitizer: 10 of 10, 0 slow
   rounds of 24 in both engines.
 - Release, no sanitizer, a looper that hashes a String after its
   call, three runs a row, slow rounds of 24 and the longest round,
   the broken variant in the same binary as the start: 8 KB 4, 1, 4
   and 111 ms against 0, 0, 0 and 14 ms; 32 KB 9, 10, 7 and 268 ms
   against 0 and 14 ms; 128 KB 18, 13, 14 and 429 ms against 0 and
   21 ms; 512 KB 24, 24, 24 and 1121 ms against 0 and 152 ms. One
   looper beside a Delay at 128 KB: 12 of 12 wake-ups slow against 0.
 - Part 4e's cost rule, unchanged, its readings written before any
   number, aligned builds, the start's binary twice as the control:
   yes. R2 within 0.2 instructions a call in six rows; R3 eleven rows
   of twelve inside the spread and one at 1.044 that a second layout
   reads as placement (37319 against 37315 and 37308 us, both modes in
   both arms); an idle target wakes 0.00 times a second; `interpret`
   the same instruction for instruction. Its rows are loops of almost
   nothing but calls: they price the change where it hardly acts.
 - The new suite alone on the final commit: debug 20 of 20, release
   20 of 20, plain sanitizer 10 of 10; the main session's five debug
   runs the same.
 - The gates on 86970cbf: `check-tier-test`, `clean-build`,
   `swift-test` 834 s, `kernel-test`, `jit-default`, `ios-check`,
   `arc-check` (162 of 162 names), `golden`, `model-check`, `seeded`
   300 s, `soak` 574 s green; `tsan-load` as above. `linux`,
   which a build agent may not run, by the main session on
   77034108 (the same code): green, 1993 s.
 - No expected result changed, and no bound or measure of an older
   test.

## The review

No fault in the product change; five findings, all five stood when the
main session read them against the code, all in the test or a doc
(`~/kajo-scratch/watcher-count/review-findings.md`):

 1. The outside-signal half of the new condition had no test: with it
    removed nine tests passed. Fixed: the test's second kind of work;
    with the half removed only that case fails.
 2. The test's first call was not held until the watcher slept, so the
    look's hook could wait, holding the scheduler lock, for a looper
    that was waiting for that lock. A wait that runs out, never a wrong
    pass. Fixed by reading.
 3. A call that goes the mutex way was counted as returned and not as
    made. Fixed and shown: such a call voids the round.
 4. In the model an act takes the work; in the code it may give no
    runner. One sentence under "Not modelled".
 5. A call seen twice after a right act voided the round. Fixed by
    reading.

The reviewer said it had printed the main session's own readings of
parts 2 and 3 (`verify/rule-part23.txt`) after reading the diff, the
test and the watcher: its agreement with those readings is weighed
with that; none of its five findings is in that file.

## Lessons

`docs/lessons/tests.md` (a condition of two halves; a hook that waits
with a lock held), `docs/lessons/process.md` (the cost rule after the
review; the main session's readings out of the reviewer's reach; a
bound said in the unit the code counts).
