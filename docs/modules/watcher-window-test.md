# The watcher's window test: what kept its Process from its call

## Status

Built and reviewed, 2026-12-30; the review's findings done, no gate run
yet. Brief,
2026-12-30, by the main session. Item 1 of `docs/OPEN.md`, "Next,
in order" (its second half): a test of calling C that was red once in the
fast gate (decision 166). A study and a fix of the test. No change to the
product is asked.

Recorded: decision 167.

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

## As measured

### Part 1: the steps, by reading (2026-12-30, on 3a6a4715)

The red run says more than its line. The test prints a margin when a
wait took longer than any before it under the name
(`printLargestMargin`). In the red run's broken arm:

- `foreign.followup.window.held` printed nothing, so the wait for the
  long call took no more than the 0.009 s of the arm before it;
- `foreign.followup.window.end` printed 0.002 s;
- the two arms took 12.07 s, against 7.13 s in the green run, of which
  5 s is the green broken arm's wait for a Process that does not run
  (the red arm's `ran` was true, and that wait's bound is 5 s in any
  case). So about 2 s are the two VMs and 10 s are the hook's.

So the hook's 10 seconds passed outside the test's three waits. Of what
the test's thread does after it arms the hook, one call is left:
`spawnRaw`. It had made the Process ready and had not returned.

**The way the numbers fit.** `ShellVM.spawn` makes the Process ready
(`Shell/Shell.swift:899`) and then reads its id with `vm.inspect`
(`:900`), which stops the world (`Workers/VM.swift:957`, `:1006`). In a
build with the stop verifier the stop's work takes the scheduler lock
(`Workers/Safepoint.swift:589`, `verifySchedule`, `:782`). The Process
runs from the moment it is ready. When the test's thread is off its core
for as long as the Process needs to compile its line and to poll the gate
three times, the window opens before the inspection, and then:

1. the hook holds the scheduler lock and waits for the long call;
2. the inspection has asked for the stop and waits for the scheduler
   lock in `verifySchedule`;
3. the Process, back from a poll of the gate or about to go on, waits at
   the door (`awayDoor`, `Safepoint.swift:274`) or at a poll (`park`) for
   that stop's end.

A ring of three, which the hook's bound ends. Then the stop ends,
`spawnRaw` returns, and the Process makes its long call at once (`held`
in milliseconds) with the forked Process still ready: it wakes the
watcher, which sees the call twice and starts a spare (`sparesStarted=1`,
`ranWhileHeld=true`), and goes to sleep again with the hook's guard
passed a second time (`fired=2`).

**Every step between the gate's opening and the long call** that takes
the scheduler lock, or waits for something its holder blocks. The
Process's path is: C returns from the gate, the door, a send or a few,
the first `FT hold` (its primitive fails, `Foreign call:receiver:arguments:`
resolves the function and calls it), away, C.

| step | where | does the red fit |
|---|---|---|
| a stop somebody else asked for, whose work takes the lock: the Process waits at the door, at a poll or in an allocation | `Safepoint.swift:274`, `:296`, `Poll.swift:27`; the work: `verifySchedule` `:782`, `gatherRoots` `:704`, `verifyNativeAtStop` (`NativeUnits.swift:1137`, with native code only) | yes, when the stop is the spawn's own inspection (above): the only stop that also explains where the 10 s went |
| the same, the stop a collector's (an initial mark after a young collection, a marker's stop, a full collection) | `YoungCollection/Owner.swift:219`, `Marking/` | the line's four counts, yes; the place of the 10 s only if the test's thread was late in `spawnRaw` as well, else `held` would read 10 s. Two rare things at once: unlikely, not strictly excluded |
| a young collection that stands in `claimAndScanParked` for the lock while the Process needs its eden half or a stop | `YoungCollection/Collect.swift:633` | as the row above; and the VM made no young collection in the six arms where it was counted (`part1/early-spare-1.txt` to `-3.txt`, `flips=0 own=0`) |
| going away with work waiting and the watcher asleep: it is woken under the lock | `Safepoint.swift:164`, `:205` | no: at the hook `watcherAwake` is true (every return from the watcher's wait is by a signal that follows the store of true, or from the timed wait, during which it is true); a wake of the condition with no signal would make it false, and then `held` would read 10 s |
| the slice ends | `Poll.swift:89` | no: the VM has no slice (decision 130) |
| more runners in Kajo code than asked for (`overCap`): a poll of the gate that lasted two of the watcher's looks got a spare before the window; the Process leaves at its next budget check | `Poll.swift:98`; its dequeue, `Run.swift:122` | no: the forked Process has run by then, so nothing is ready beside the long call, nobody wakes the watcher after the hook, and `fired` stays 1; `held` would read 10 s. The spare before the window has other outcomes too (below, "the void round") |
| a budget check with an outside signal to drain, a terminate or an interrupt | `Poll.swift:53`, `:60`, `:69` | no: the test has no Delay and asks for neither; a finalization signal needs a full collection |
| a save's hold, the stress stops, a step | `Poll.swift:36`, `:54`, `Processes/Debugging.swift` | no: none is on |
| the stack grows | `Processes/StackGrowth.swift:32` | no: 65536 words, the same path in every run |
| the resolve of `FT hold` | `Foreign/ForeignCall.swift:716` | no: it takes the foreign table's and the pending roots' locks, never the scheduler's; no Semaphore in the kernel's code on the way |

The hook is called with the lock held in both arms (`Spares.swift:297`,
`:308`), so both arms have this way. No step is wrong in itself: nothing
in the product waits for a Process while it holds the scheduler lock;
only the test's hook does. It is the test's fault.

**Rule 4, the C globals.** The functions this test uses with state are
the gate, the hold and the count, and since part 3 the pipe (`kt_fds`,
`kt_readers`), whose users are `ForeignAwayTests` and
`ForeignAwayFollowupTests` alone, both in `ForeignCSuites`.
`kt_pipe_open` does not reset `kt_readers`: a reader an earlier red test
left in C would break the wait for `kt_pipe_readers() == 1`. A reset there
would not be right: that reader, coming back later, would take the count
below 0. Every test that calls or resets one of
them is in `ForeignCSuites`, which is serialized, or in a helper of its
suites. The suites outside it that use the tests' library in the same
process (`ForeignCopyTests`, `ForeignSliceTests`, `ForeignMainRuntimeTests`,
the JIT's cache, the size read's, the start-over's and the structure
making's) call functions with no state of these
(`kt_fill_check`, `kt_strlen`, `kt_sleep_us`, `kt_is_main_thread`, the
echoes). `ForeignEngineTests` is of another bundle and calls the
stateless ones. So no other test touches them while this one runs, and it
is not a way.

**Starting positions.** All four hold. One of the brief's sentences is
narrower than it reads: "each of which goes away and wakes the watcher"
is true of a poll that finds the watcher asleep.

### Part 2: the way, forced

`KAJO_WINDOW_LATE_SPAWN=1` (by hand, read by the test) holds the
spawning thread after its Process is ready and before the inspection,
outside the VM, until the window is open or 2 seconds. It uses the hook of
`enterVM` the relocation tests have (`setEnterWindow`), so no switch of
the product is new. On the test as it was, 3 runs of 3 failed, both arms
each time (`~/kajo-scratch/watcher-window-test/forced/before-1.txt` to
`before-3.txt`; the seam alone: `forced/seam-only.diff`):

    foreign followup window broken=true fired=2 heldInHook=false ranWhileHeld=true sparesStarted=1 watcherWakes=2 spawnS=10.008 stops=2

The red's line but for `watcherWakes`, which read 2 in the three broken
arms and 2, 3 and 3 in the other three (the red: 3). It counts how often
the watcher slept before the third poll as well. The red's other signs
are there too: `held` in 0.003 s at most, `end` in 0.002 s, and the 10 s
in the spawn (`spawnS`, printed by the seam). That the natural red was
this way is inferred from these signs; it was not caught as itself.

A first form of the seam held the thread inside the VM and forced
nothing (`forced/inside-the-vm/`): the Process's compile makes a stop of
its own, which waited for the held thread.

### Part 3: what changes in the test, written before the change

The test's thread must be out of the VM before the window can open, and
the Process must not be able to reach the gate before that.

- The Process first reads a byte from the tests' pipe, in C, with nothing
  forked yet. The test arms the hook and writes the byte only after
  `spawnRaw` has returned and the Process reads. From then until the long call is in C the
  test's thread reads C's words and nothing of the VM.
- Arming later alone would not do: the Process would poll the gate, the
  forked Process ready beside it, for as long as the spawn takes, and a
  poll seen at two looks gets that Process a spare before the window. In
  the pipe there is no ready Process, so nothing wakes the watcher.
- Why both claims stand: from the byte on the Process does what it did
  (fork, poll, long call), the hook is called at the same place under the
  same guard, and no `#expect` changes.
- The line gains the VM's stops when the hook is armed and at the end. A
  stop is counted when it ends, so the two differ after a stop in the
  window and after one between the window and the line; a young collection
  is not a stop.

## As built

2026-12-30, on 3a6a4715. One test file and two documents; nothing under
`Sources/`, no switch, no expected result changed.

- `ForeignAwayFollowupTests.aCallThatGoesAwayWhileTheWatcherDecidesToSleepIsSeen`
  as part 3 says, in rounds since the review (below). No `#expect` it had changed; it gained two of its own
  order (the pipe opened, the byte written) and a wait with a margin
  (`foreign.followup.window.reader`: the Process is in the pipe's read
  before the hook is armed). A first form without that wait passed as well,
  but its count of stops at the arming missed the one the Process's own
  start makes (`runs/no-reader-wait/`: 1 and then 2).
- The seam `LateSpawn` in the same file, on only under
  `KAJO_WINDOW_LATE_SPAWN=1`.

What ran, debug, alone on the machine (`~/kajo-scratch/watcher-window-test/`):

| run | result | files |
|---|---|---|
| the test as it was, the way forced | 3 of 3 failed, both arms, the red's line | `forced/before-*.txt` |
| the test as built, the way forced | 3 of 3 passed; the spawn was held its 2 s and the window stayed shut (`windowOpen=false`) | `forced/after-*.txt` |
| as built, decision 130's way (`KAJO_WINDOW_SPIN=1`) | 1 of 1 passed | `forced/spin-after.txt` |
| as built, alone, nothing forced | 10 of 10 passed | `runs/alone-*.txt` |
| the suite `ForeignAwayFollowupTests` once | 4 tests passed | `runs/suite.txt` |
| the committed source (a comment and the seam's lifetime changed after the runs above): plain and forced, once each | 2 of 2 passed | `runs/final.txt`, `forced/final.txt` |

(These are of 7c12ae4d; the runs after the review are below.)

In all 17 passing runs of the test as built the product's arm read
`heldInHook=true ranWhileHeld=true sparesStarted=1` and the broken arm
`fired=1 heldInHook=true ranWhileHeld=false sparesStarted=0`, with
`stopsAtArm=2 stopsAtEnd=2` in both: no stop landed in the window.

### Not met

- The natural red was not caught as itself; that it was this way is
  inferred from its signs (part 1) and the forced run's same ones.
- A collector's stop or collection inside the window would still make the
  hook's wait run out. None was seen; `stopsAtEnd` past `stopsAtArm` would
  hint at a stop, and nothing on the line at a young collection.
- No run under load or a sanitizer yet.

### A poll seen twice before the window: the void round

Found while forcing, read further by the review, fixed after it. The hook
takes the window from the third poll on. If one of the first polls stays
in C over two of the watcher's looks (the Process's thread off its core
for half a millisecond or more in the call), the watcher gives the forked
Process a spare before the window, and no ready Process stands beside the
long call. Two outcomes:

- The watcher sleeps before the third poll. No later poll wakes it, the
  hook never comes and the gate stays shut: `fired=0`, and `held` and then
  `end` ran out at 120 s each, about four minutes an arm.
- The watcher, still awake, evaluates again after the third poll, finds
  nothing ready and calls the hook. The window opens and the long call is
  made in it, but the forked Process has counted already. **The product's
  arm passed and had shown nothing**; the broken arm failed at `!ran`.
  (The review's probe: 900 and 1100 microseconds, `review/probe-1.txt`.)

By reading, the test had both before this module. Now the hook stores the
count and the spares started as the window opens (`countAtWindow`,
`sparesAtWindow`; -1: the window never opened). A round is void when a
spare was started or the forked Process had counted before the window. It
is printed and made again on a new VM, four rounds at most
(the rounds made are the margin `foreign.followup.window.rounds.<broken>`,
printed on every way out, the failing one too); the fourth being void fails
the test and says why. A round that is not void asserts what the arm
asserted. The wait for `held` ends early when a spare is started and no
window is open; the gate is then opened, the hook told to let go, and the
call released once it is in C, so a void round costs a VM and no bound.

`KAJO_WINDOW_EARLY_SPARE=<microseconds>` (by hand) makes a call of that
length after the fork in the first round, or in the first
`KAJO_WINDOW_EARLY_SPARE_ROUNDS` rounds. Files in `forced/early-spare/`:

| run | result | files |
|---|---|---|
| 900, 1100 and 3000 microseconds, 2 runs each | 6 of 6 passed: round 1 void in both arms (`fired=0`), round 2 as before | `us*.txt` |
| 3000, every round | failed in both arms, as it must: four void rounds, then the words; 4.1 s in all | `every-round.txt` |
| a scratch form that gives up 100 ms later, so that the hook can come: 700, 900 and 1100, 3 runs each | 9 of 9 passed; in four product arms round 1 read `fired=1 countAtWindow=1 sparesAtWindow=1 heldInHook=true` and was void (the second outcome) | `late-give-up-*.txt`, `late-give-up.diff` |

The second outcome came in the product's arm only; in the broken arm the
review saw it, and the same line of the test voids it. At 700 the broken
arm's round 1 got no spare and counted, as it should.

After this change, nothing forced: 10 of 10 alone, every arm one round,
none void (`runs/review/alone-*.txt`); the suite once, 4 tests passed
(`runs/review/suite.txt`); `KAJO_WINDOW_LATE_SPAWN=1` and
`KAJO_WINDOW_SPIN=1` once each, passed (`forced/review-*.txt`). One
comment changed after these; the committed source ran once more
(`runs/review/final.txt`).

**The give-up is latched** (the second reading's finding). `until` looks at
its condition once more after its loop. The loop could end on "a spare and
no window open", the hook open the window, and the second look, the call
not yet in C, answer false: a red test for a round rightly void. The
closure now keeps its decision. Shown in scratch copies whose `until`
waits between the two looks for the window to open (20 ms at most) and
whose hook opens the gate 5 ms after it noted the window
(`forced/latch/gap.py`), 900 microseconds in three forced rounds, 6 runs
each: without the latch 2 of 6 runs were red at that `#expect`
(`forced/latch/red-*.txt`); with it 0 of 6, the order having come in 2 of
them (`givenUp=true openedAfter=true holding=0`, `green-*.txt`). The other
runs did not make the order: whether the hook comes at all after a spare
is chance. The gap of 2 ms alone made none in 5 runs
(`forced/latch/gap-2ms/`); the reviewer's made it once
(`review/gap-900.txt`).

After the latch, on the committed source (`runs/latch/`): 10 of 10 alone,
none void; `KAJO_WINDOW_LATE_SPAWN=1` once, passed; 900 microseconds in
three forced rounds once, passed in round 4 of both arms; every round
forced, failed as it must with its margin 4 of 4; the suite once, 4 tests
passed.
