# 133. Calling C, part 4d: calls on the main thread

2026-12-22. Module: `docs/modules/ffi-main-thread.md` (the brief, "Revision
1 (2026-12-22, the owner's answer)", "As built" and "The main session's
check"). Built by a build agent from 0c401f83 (commits 76b45236, 0b5f1ff8,
c1865477, 229bb893, 206035bc, 1df1af27, 8a5d1283, 2b1d27c3, and f1199a8a and
e0e6286f which change docs only), verified by the main session with a
reading, the tier's logs, a program of its own against a serving `kajo`,
the model with rules of its own choice off, instruction counts and a
disassembly diff of its own while the owner was away.

Some C functions may only be called on the process's main thread (most of
AppKit and UIKit). This part first tests and fixes C calls made on the main
worker, which were untested and unbounded, and then gives a program two
things: a mark on a binding that checks, and a helper that runs a block on
the main worker.

## The owner's question and answer

The brief as first written had the mark move the call: a binding marked
`<mainThread>` sent from any Process would run on the main worker and the
Process would go back afterwards. While the agent was in step 1 the owner
asked: "why the marker, is it a common pattern? Can't the app just do the
call in code meant for the main thread?" The main session laid out three
strengths (a mark that moves the call, a mark that only checks, no mark)
and the owner chose: "Yes, go with the check-only marker and the helper".
Revision 1 of the brief was written the same hour and sent to the running
agent, which had built nothing of the move from a binding, so nothing was
taken out.

## What is not met, first

- **The core tier read `failed=2`** (`check-tier done core failed=2
  14681s` on 2b1d27c3, the final code commit) and was not run again. Both
  failures are tests the part did not write:
  - `ForeignFastWayTests.readingsOfCallsBackToBackAreWhole` in
    `swift-test-load`: 6 readings where more than 100 are asserted. The
    test counts, for two seconds of wall clock, how often a reader finds a
    worker inside a call; beside load the calling Process may hardly run.
    The agent's count beside twelve loops: 1 of 10 on the start (2
    readings) and 1 of 10 on the head (50), so it was thin before the
    part. The diff does reach the call's path (one more test after a call
    on the main worker, one compare changed), so "cannot reach" is not
    claimed; the count is the evidence.
  - `TypeCheckerTests.aTargetWithoutTheCheckerRefusesTheRequest` in
    `tsan-load`: no reply to `protocol.describe` in 60 s, the shape
    decision 122 recorded. 0 of 3 on each commit alone; not reproduced.
  Every other gate read `rc=0` with `leftover=0`, no sanitizer report, no
  margin THIN or PAST. `tsan-load` took 6548 s (5910 s in decision 132's
  tier).
- **The cost rule's deciding clause is past its letter on one row.** A
  buffer call under the hot JIT reads 7.7 instructions more than the
  start's mean where the rule allows 6; the start's own two arms differ by
  9.5 on that row, because what the compile thread has published by a
  given call differs from launch to launch. The clause had no spread for
  the hot rows, which is the main session's fault (the rule's own list of
  lessons names "no tighter than the measurement's own spread").
  Interpreted, where the same C path runs, every row reads +1.2 to +1.3.
  The main session's own count of a `labs` call: +0.7 to +0.9 interpreted
  (two runs of three launches), +0.75 hot with a launch-to-launch spread
  of 2 to 4. Decided: accepted.
- **The pad build the rule asks beside a placement reading was not made by
  the agent.** The tier's aligned A/B reads `storeheavy` 1.071, `st-sends`
  1.026 and `sends` 1.014 at one worker at equal instructions, with the
  main loop moved from 32 to 0 mod 64 and `interpret` identical. The main
  session ran a second layout, the product's own release builds of the
  start and the head, five launches each interleaved: `storeheavy` 1.005
  and `sends` 1.004 at an instructions ratio of 1.0000. The cost follows
  the layout of the A/B's builds, not the code.
- **A save made inside the helper's block is not tested.** The agent
  argued it. The main session's row saved such an image (the saving side
  reads right: main-affine on worker 0 inside, the marked call answers 1,
  not main-affine after) but could not read the restarted image, because
  of an older fault, below.
- **The model's new configuration shows one rule.** `mainAway` (the worker
  that flips makes the call) finds its claim broken with the proxy's scan
  off. Five other rules of the main session's choice turned off found no
  violation in it (owed rounds not serviced, no door, the fast way's
  opener loading first, no load after coming back, the epoch kept): two of
  them explore the very state counts of the unbroken run. The
  configuration has no stop and no second opener, so "the claims hold the
  fast way" cannot fail there. Those rules are shown for a background
  worker by the older configurations; that the main worker takes the same
  code is read, not modelled.
- **Tests narrower than the brief's list**, each said by the agent: the
  `kajo test` refusal is the kernel's own test only; termination is tested
  at delays that walk through the helper, not at every poll; no Swift test
  of the part runs on Linux; commit c1865477 did not stand alone (two
  switches without their table rows until the next commit); two lists the
  brief asked for before the code were written after it.
- **Read and not tested** (the main session's reading): `VM.shutdown` now
  waits, with no bound, while the main worker is inside the VM and not in
  C, so a close made from inside a main turn hangs where it was a crash
  before (the rule that a close is not made from inside a turn is older
  and is not enforced); a serving `kajo`'s watcher looks once, two seconds
  after the first signal.
- **Under `--jit hot` the main session's rows compiled nothing**
  (`jitLowered=0`: the rows are short); they were run again under `--jit
  all` with low thresholds (2336 methods compiled, 3.95 million entries
  into compiled code).

## Found on the way, older than the part, not fixed

- **Beside a Process that loops over short C calls, other ready work
  waits about 0.15 s a step.** In a serving `kajo` (one background
  worker) twenty 10 ms Delays take 0.27 s alone, 3.15 s beside one
  Process that loops over `usleep(100)` and 6.3 s beside two; with eight
  workers 0.22 s. The start's binary reads the same to the millisecond
  (272, 3152, 6305 against 277, 3146, 6319). The helper's round trip
  suffers alike: 2000 rounds in 0.03 s alone and 52.9 s beside two such
  callers. Read, by arithmetic and not by a forcing build: a time slice
  is checked every 1024 polls, the loop makes about two polls a call and
  a call takes 0.3 ms, so the check comes every 0.15 s; and the watcher
  gives a spare runner only to a call that has lasted half a millisecond.
  The agent met the same on the main worker (274 calls of 200 µs in a 1 ms
  turn) and fixed it there with a deadline check after each call; a
  background worker has none.
- **An image saved with `Smalltalk snapshot: 'name'` inside a serving
  `kajo` and served again answers no `session.open`.** 3 of 3 images on
  the head and 2 of 2 on the start (a save by an ordinary Process, by a
  main-affine one, and from inside the helper's block); the same image
  run with plain `kajo run` resumes its three Processes and ends with rc
  0. Cause not established. The protocol's own test of a saved image
  saves through the host and passes.

## What was built

**Step 0, the tools test.** `ClientHost` loses no line (each condition
decision 132 suspected was forced: 0 of 300 lost each). The fault was the
test's own fake target: `stop()` closed its listening number under a
thread that had not yet called `accept`, the next socket got the number,
and the late thread took the next target's connection. Forced on the
start: 20 of 20 connections stolen; 0 after. Whether every earlier failure
of that test (decisions 56, 83, 132) had this cause is a reading.

**Step 1, the main worker in C.** Seven tests, each run on the start
first. Five passed there (the call runs on the turning thread, a stop
returns at once, young collections complete, a save waits, `terminate`
names the function). Two did not:
- `ShellVM.close()` from another thread while the main worker is in C
  freed the VM under the turning thread (signal 11). Now `VM.shutdown`
  looks at worker 0 too and gives up on its call by name; the VM is kept.
- 200 µs calls in a 1 ms turn: 274 calls in one turn (84.6 ms). Now the
  turn's deadline is checked after any C call on the main worker
  (`foreignMainAfterCall`): 4 calls a turn.
- A serving `kajo` whose main thread is in C ended on SIGTERM only when C
  returned (29.5 s for `sleep(30)`, 29.1 s in the main session's run). Now
  a watcher thread ends it from outside: about 12 s, with a line that
  names the function (12.1 to 12.2 s in the main session's three runs).

**Steps 2 and 3, as revision 1 has them.**
- Both compilers take `<mainThread>` on a binding under `<errno>`'s rule
  (no argument, only in a binding, once), in the same words.
- The VM refuses a marked binding at its resolution in a host that turns
  no main worker (`kajo run`, `kajo test`), and refuses a marked call that
  is not on the main worker, or whose main worker is turned by a thread
  that is not the process's main thread (unless the host says its thread
  stands in, `ForeignConfig.mainThreadStandsIn`, which the tests use).
  The refusal comes before any effect of the call and names the helper.
  A plain call's path gains no test for the mark: a marked entry's
  argument count for the fast compare is -1, so it leaves at a compare the
  path already makes (`foreignCallMarked`).
- `ProcessorScheduler onMainDo: aBlock`: a main-affine Process evaluates
  the block in place; any other moves to the main worker (primitive 27),
  evaluates it, and is "any" again by every way out through an `ensure:`
  (primitive 32). An Error in the block is handled by the sender's
  handler after the move back; a resumed one moves to the main worker
  again. In a host that turns no main worker it is an Error at once.

**The price.** Through the helper from a background Process 5.1 to 6.6 µs
a round; a marked call from a main-affine Process 64 to 67 ns against 61
to 63 plain; an idle serving target wakes 0.00 times a second on both
commits (the agent's numbers).

## The main session's check

Under a rule written before the agent started, with an addendum after the
owner's answer and before any hand-back
(`~/kajo-scratch/ffi/part4d/verify/rule.txt`).

- **The diff's scope**: inside the rule's list; no field added to
  `VMConfig`, `VMState`, `Worker`, `WorkerShared` or `VMTestSwitches`;
  `ForeignTestSwitches` gained four switches.
- **The brief in the repository** holds revision 1 paragraph for
  paragraph (10 of 10 after its title).
- **A program of its own** (`verify/mt/`), release `kajo`:
  - `kajo run`, interpreted and hot: the marked binding is a
    `ForeignError` and the helper an `Error`, each naming `kajo run`, rc 0
    at once.
  - A serving `kajo --foreign on`, through `kajo eval`: `pthread_main_np`
    plain answers 0; marked outside the helper is the refusal that names
    the helper; marked inside answers 1 with the Process main-affine on
    worker 0 inside and not main-affine on a background worker after;
    from a main-affine Process plain, marked and the helper all answer 1
    and it stays; an Error is handled off the main worker; a return out
    of the block and a nested helper leave it "any".
  - Eight Processes of helper rounds beside a Delay ticker and an
    allocating Process: 40 000 rounds under `--jit hot`, 504 000 under
    `--jit all`, 16 000 with `--verify-level all` asked: wrong 0, inside
    off worker 0 0, main-affine after 0, each time. With the two
    `usleep` callers as well: 2000 rounds right in 52.9 s on one
    background worker (the older finding), 16 000 in 0.17 s on eight.
  - 300 to 600 terminations of a Process that loops through the helper,
    at delays that walk through the loop, five launches: every one ended,
    no Process left main-affine, the helper works after. A Process
    terminated while it waits for a main worker held in C for 0.4 s:
    ended, its block never ran.
- **The model**: the agent's four tests pass; five rules of the main
  session's choice off, above.
- **Instructions of one `labs` call**: above.
- **The tier's log**: read line by line; the shards' counts are the
  start's plus what the part added (compiler 385 in 83 suites, tools 44).
- **The disassembly diff**, both trees cloned and built fresh: 509
  functions compared, 508 the same, `interpret` (1543 lines) among them;
  `awayCallsNow` differs.
- The agent's by-hand gates, its forced runs on the start, its counts of
  the two failed tests and its cost rows were read, not repeated.

## Decided (the main session; the owner may reverse each)

- Recorded and pushed with the tier as it read.
- The cost rule's one row past the letter is accepted.
- The helper's name and place stay `ProcessorScheduler onMainDo:`; it
  keeps the Process's priority; an Error in its block is handled after
  the move back.
- Step 0 of the next module that owes a core tier: a slice check after a
  C call on every worker, under a cost rule that has a spread for its hot
  rows; the readings test waits for its readings and not for two seconds;
  a forcing reading of the served saved image, and then the save inside
  the helper's block as a test.
- Next is apps: an app calls C. It needs a facts reader and a brief.

## Open with the owner (none blocking)

- The name `<mainThread>` and the helper's name.
- Whether `kajo run` and `kajo test` should turn a main worker one day.
- Whether an Error inside the helper's block should be handled on the
  main worker or, as built, after the move back.

## Not verified

- Why a served saved image answers no `session.open`.
- The slice reading by a build that checks after every call.
- A save inside the helper's block, read after a restart.
- A termination at every poll of the helper.
- The new suites on Linux; an app or a device.
- Whether `--verify-level all` took effect in the serving target (it
  prints no verify line).
