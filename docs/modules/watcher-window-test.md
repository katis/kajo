# The watcher's window test: what kept its Process from its call

## Status

Brief, 2026-12-30, by the main session. Item 1 of `docs/OPEN.md`, "Next,
in order" (its second half): a test of calling C that was red once in the
fast gate (decision 166). A study and a fix of the test. No change to the
product is asked.

## What happened

The fast gate's `swift-test` on 1768db1e, 2026-12-30, the compiler shard,
once: `ForeignAwayFollowupTests.aCallThatGoesAwayWhileTheWatcherDecidesToSleepIsSeen`,
its broken arm (`watcherNoRecheck`), failed at
`ForeignAwayFollowupTests.swift:221` (`inHook`) and, following from it,
at 223 (`!ran`). Its line:

    foreign followup window broken=true fired=2 heldInHook=false ranWhileHeld=true sparesStarted=1 watcherWakes=3

A green line of that arm reads `fired=1 heldInHook=true ranWhileHeld=false
sparesStarted=0` (the builder's 40 rounds alone the same hour, three gate
runs, one night). The second run of the gate on the same commit was green.
The module under test then (166) changed, on the Mac, a comment and the
text of a refused NAT-15 use.

The test's hook (`watcherBeforeSleep`) is called by the watcher with the
scheduler lock held (`Workers/Spares.swift`, `watcherLoop`). It opens the
Process's gate and waits up to 10 seconds for the Process's long call to
be in C (`kt_holding() == 1`). The wait ran out. Decision 130 found one
way that happens, a time slice that ends between the gate's opening and
the call (requeueing takes the scheduler lock), fixed it by giving the
test's VM no slice, and wrote under "Not verified": "Other ways the
watcher's Process can need the scheduler lock inside the window."

## What is not known

Which other way this was. Whether it is the test's (its Process needs
something the hook's holder blocks) or the product's (a step that should
not need the lock there).

## The rule

 1. **The way is found and forced.** Every step the Process can take
    between the gate's opening and its long call being in C that takes
    the scheduler lock, or waits for something its holder blocks, is
    named with its line; and for each, whether the red line's numbers
    fit it (`fired=2`, a spare started, three wakes). One of them is
    forced by a switch or an environment variable by hand (as
    `KAJO_WINDOW_SPIN=1` forced the slice's way), and the forced run
    fails with the red's line. A way that only reading supports is said
    as that.
 2. **The test makes its order.** With the fix the forced way no longer
    breaks the test, and what the two arms assert is unchanged: the
    product's arm still shows the ready Process run while C holds, the
    broken arm still shows it not run. The fix is in the test (or its
    helper); the hook's place in the watcher is the product's and stays.
 3. **A fault of the product is not fixed here.** If the way found is a
    step of the watcher's or the run slots' protocol that is wrong in
    itself, it is handed back with its case: a change there starts in
    its model (`models/`, `docs/models/run-slots.md`).
 4. **The C functions' state.** The test's functions keep their state in
    C globals (`Tests/ForeignTestFunctions/functions.c`: the gate, the
    hold, the counts). Whether another test of the same process can
    touch them while this one runs (which suites use them, which are
    serialized) is read and said; if it can, that is a way too.
 5. Counts are written before they are made. The natural red is rare
    (once in the kept runs), so rounds show little: the forced run is
    the evidence, and rounds only say that nothing got worse.

## Starting positions

From the main session's reading; each is checked before it is built on.

 - The hook's calls: `Workers/Spares.swift`, `watcherLoop`, the broken
   arm's branch (`noRecheck`) and the product's.
 - The test: `Tests/KajoCompilerTests/ForeignAwayFollowupTests.swift`,
   170 to 228; its VM has one worker and no slice; the Process polls the
   gate with short calls, each of which goes away and wakes the watcher,
   then makes the long call.
 - In the red line a spare was started and the hook's guard was passed
   twice; in a green line of the broken arm neither.
 - Decision 130 and `docs/modules/thin-tests-1221.md` have the slice's
   way and how it was forced.

## Parts

 1. Read (rule 1 and 4), into "As measured".
 2. Force the way; keep the forced run's output.
 3. Fix the test; the forced run passes; both arms keep their claims.
 4. Texts: the test's comment, `docs/modules/ffi-leave-vm.md` where it
    describes the test, this brief's "As built".

Stop after part 4 for the review (step 4a).

## What is not asked

No change under `Sources/` but a test switch, if forcing needs one (in
the form the others have, with its row). No change to what the test
claims. No device, no Docker.

## Checks

The builder's own runs; the review; the fast gate. `tsan-load` is the
night's.

## Open questions

None for the owner.
