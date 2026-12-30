# 167. The watcher's window test: its own spawn could block its Process; a round that shows nothing is made again

2026-12-30. Brief: `docs/modules/watcher-window-test.md` (its "As
measured" and "As built" hold the details). Commits da078d67, 57528803,
7c12ae4d, e1635cbe, 97c2d499 on 3a6a4715. A test and its texts; nothing
under `Sources/`.

## What is not met, first

 - **That the red of 2026-12-30 came this way is inferred.** The forced
   run prints the red's line (`fired=2 heldInHook=false ranWhileHeld=true
   sparesStarted=1`) and the red run's margins put the lost 10 seconds
   inside the spawn; the natural red was not caught again.
 - **A collector's stop inside the window is not excluded**, for the red
   and for the test as it now is: a stop or a young collection that
   lands there would still make the hook's wait run out. None was seen
   (the line now prints the stops at the arming and at the end).
 - **The changed test has not run under load or under a sanitizer.** How
   often a round is void under load is not measured; four void rounds
   in a row fail the test. The margin
   `foreign.followup.window.rounds.<arm>` is the reading, first in
   tonight's `tsan-load`.
 - **The window opening with the count already 1** (the second outcome
   below) was seen voided in the product's arm only, and only with a
   scratch variant that gives up later; in the broken arm by reading.

## Expected results that moved

None.

## What was found

 1. **The way.** `ShellVM.spawn` makes the Process ready and then reads
    its id with an inspection, which stops the world. In a build with
    the stop verifier that stop takes the scheduler lock. The test's
    hook is called by the watcher with that lock held and waits up to 10
    seconds for the Process's long call to be in C. If the test's thread
    is late between the two steps of the spawn, the window opens first:
    the hook holds the lock and waits for the Process, the stop waits
    for the lock, the Process waits for the stop. Decision 130 fixed
    another such way (a time slice that ends) and named the others as
    not verified.
 2. **It is the test's.** Nothing in the product waits for a Process, a
    stop or the safepoint while it holds the scheduler lock; only this
    hook does (the review read nearly every taker of the lock).
 3. **A second weakness, older than this module** (found by the review,
    shown by its probe): a poll that stays in C over two of the
    watcher's looks gets the forked Process a spare before the window.
    Then either the hook never comes and two waits ran out at 120
    seconds each, or the window opens with the count already 1 and the
    product's arm passed with no ready Process beside the call: a
    product without its second look could pass that round.

## Decided

 1. The Process first reads a byte from the tests' pipe, with nothing
    forked. The test arms the hook and writes the byte only after the
    spawn has returned and the Process is in that read; from then until
    the long call is in C the test's thread loads atomics only.
 2. A round in which a spare was started, or the count was not 0, before
    the window is void: it shows nothing and is made again on a new VM,
    four rounds at most; a fourth void round fails the test with words
    that say so. A void round ends at once (the wait for the call gives
    up when a spare was started and no window is open; the gate is
    opened; the hook is let go). A round that is not void asserts what
    each arm asserted before, unchanged.
 3. A round given up stays given up: the wait's helper reads its
    condition twice, and the window can open between the two looks.
 4. Three by-hand variables beside `KAJO_WINDOW_SPIN`:
    `KAJO_WINDOW_LATE_SPAWN=1` (the way, through the existing enter
    hook; plain runs only, never under a sanitizer),
    `KAJO_WINDOW_EARLY_SPARE=<microseconds>` and
    `KAJO_WINDOW_EARLY_SPARE_ROUNDS`.
 5. Nothing in the product changes: the hook's place in the watcher and
    the stop verifier's use of the scheduler lock stay.

## The review (step 4a)

A fresh reviewer read `3a6a4715..7c12ae4d` without the builder's summary
(six minutes; it says what it read in part): each link of the way held
in the code; no product order that waits as the hook does; with the
second look removed another way than the switch, in a scratch copy, the
product's arm fails as it should. Its finding 1 was the second weakness
above, which the builder had described as a red only; the builder
answered with the void round (e1635cbe). The same reviewer read that
commit: voiding cannot hide a failure of the claim (a round is void only
for what came before the window; a watcher that always starts spares
early gives four void rounds and a failed test), and one race of the new
code, shown with the gap made wide: the give-up's condition could go
back to false between the helper's two looks and record an issue on a
round that was then rightly void (decided 3, 97c2d499). Low, taken: the
seam's comment, four sentences of the texts, the rounds margin printed
on every path.

## How it was checked

The rule was written before the work existed
(`~/kajo-scratch/watcher-window-test/verify/rule.txt`), its additions
before each new commit.

 - **The diff's limits**, by reading: a test file and two documents; no
   `#expect` of either arm changed.
 - **Forced red, then green**, the main session's runs on 97c2d499: with
   `KAJO_WINDOW_LATE_SPAWN=1` the test as of 57528803 (the forcing in,
   the fix not) fails in both arms with the red's line and the spawn
   taking 10.0 seconds; the final test passes, `heldInHook=true` in both
   arms, the ready Process run in the product's and not in the broken
   one.
 - **Void rounds**, the main session's run: an early spare forced for
   three rounds gives three void rounds and a good fourth in both arms,
   the rounds margin 4 of 4. The builder's: forced on every round, the
   test fails in 4 seconds, as it must.
 - **Unforced**, the main session's: the test alone 20 of 20, one round
   an arm, none void.
 - **The latch**, the builder's, in a scratch copy with the gap between
   the helper's two looks made wide: red 2 of 6 before, 0 of 6 with it,
   the order made in 2 of those 6.
 - **The fast gate**, the builder's, from its log on 97c2d499:
   `check-tier-test` 41 s, `clean-build` 21 s, `swift-test` 939 s (1416
   tests), `kernel-test` 154 s, `jit-default` 153 s, each rc=0.

## Found beside the module

 - The wait helper of these tests (`until`) reads its condition once
   more after its loop: a condition that can go back to false makes a
   red of a wait that ended well. Every other condition passed to it in
   this file stays true once true.
 - `kt_pipe_open` does not reset the pipe's count of readers: a reader
   abandoned by an earlier red test would break the next pipe test's
   count.

## Leads

 - Whether the stop verifier needs the scheduler lock for the whole of
   its look, or a test's hook could be called without that lock held,
   was not asked: either would remove this class of wait from the tests.
