# Calling C, part 4e: a loop of short C calls gives way, and what part 4d left

## Status

Briefed 2026-12-22 by the main session, after part 4d (decision 133), while
the owner was away. Not built.

## What it is

A Process that loops over short C calls keeps its worker far past its time
slice, and everything else that needs that worker waits. This part makes
such a loop give way, under a cost rule written first, and clears four
smaller things part 4d left. It comes before apps call C, because an app's
background work will be exactly such loops.

## What is known

Measured by the main session on 2b1d27c3 and on 0c401f83 (the same to the
millisecond), release `kajo`, a serving target with its default of one
background worker (`~/kajo-scratch/ffi/part4d/verify/out/serve-ticker-*.txt`,
`serve-off-parts.txt`):

- Twenty 10 ms Delays take 0.27 s alone, 3.15 s beside one Process that
  loops over `usleep(100)`, 6.3 s beside two; with eight workers 0.22 s.
- 2000 round trips through `ProcessorScheduler onMainDo:` take 0.03 s alone
  and 52.9 s beside two such callers.
- Part 4d's agent measured the same shape on the main worker (274 calls of
  200 µs in a turn of 1 ms) and fixed it there with a clock read after each
  call (`foreignMainAfterCall`, taken only when `Worker.isMain`).

Read, not forced: a slice's end is noticed at a budget check, which comes
every `pollEvery` (1024) polls; the loop makes about two polls a call and a
call takes 0.3 ms of wall clock, so a check comes every 0.15 s where the
slice is 5 ms. The watcher gives a spare runner only to a call it saw at
two looks half a millisecond apart (`watcherLoop`, `seen`), and calls of
0.3 ms back to back are never seen twice.

## Starting positions (say where one was wrong)

1. The reading above is right. Part 1 forces it before anything is built.
2. A clock read after every call on every worker is over the cost rule.
   It is measured once, as the ceiling of what a fix can gain.
3. Three candidates cost a plain call nothing or next to nothing:
   - **W, the watcher gives a runner for waiting work.** When ready work
     has waited longer than a slice and every runner was in C at each of
     the watcher's looks in that time, whatever the calls' numbers, a
     spare runner is given, as for a long call.
   - **D, the watcher ends the slice at the door.** The watcher marks a
     worker it finds in C with its slice passed; the worker's next way
     back takes the slow door, which ends the slice at the next poll.
   - **C, a call charges the countdown.** Each C call takes a fixed number
     of polls off the worker's poll countdown.
4. W and D change a protocol that has a model (`docs/models/run-slots.md`,
   the young-collection model's away configurations). The model is changed
   and run first, each new rule off finding its claim.
5. The main worker's fix of part 4d stays as it is unless the chosen
   candidate covers it at no cost; then it is said, not removed silently.

## Parts, in order

**Step 0, small things first.**
- a. `ForeignFastWayTests.readingsOfCallsBackToBackAreWhole` counts
  readings over two seconds of wall clock and fails 1 run in 10 beside
  load. It waits for its readings (a count, bounded by progress), keeping
  what it asserts.
- b. An image saved with `Smalltalk snapshot: 'name'` inside a serving
  `kajo` answers no `session.open` when served again with `kajo run <saved>
  --protocol` (3 of 3; the start too; `~/kajo-scratch/ffi/part4d/verify/
  ctl.sh` and `serve.sh` reproduce it; plain `kajo run <saved>` resumes and
  ends). Read to its cause, at most half a day. Fixed here if the cause
  lies in `Sources/KajoDev/`, `Sources/kajo/` or the kernel's development
  classes; else said, with the forcing kept.
- c. After b: a test that saves from inside `ProcessorScheduler onMainDo:`'s
  block and reads, after the restart, that the Process went on on the main
  worker and was "any" again when the block was left.
- d. A termination at every poll of the helper (`ExitTerminationTests`'
  harness), sized under a tier's sanitizer gate as its neighbours are.
- e. `VM.shutdown`'s wait for the main worker (`mainWorkerLeft`) has no
  bound while the main worker is inside the VM and not in C. It gets the
  close's bound and gives up by name, keeping the VM, as for a call in C.

**Part 1, measure (nothing of the product changes).**
- Force the reading: a counter of polls and of wall clock between two
  budget checks of a worker, in a scratch build, on the main session's
  row.
- The ceiling: a clock read after every call, as a cheating build.
- Each candidate as a cheating build, on the rule's rows.
- Hand nothing back here unless no candidate passes the rule on its
  cheating build; then stop and say so.

**Part 2, the model**, for W or D if one is chosen.

**Part 3, build the candidate the rule names**, with its broken variant as
a test switch, its forcing test (below) failing on the start, and the
rule's rows on the real build.

**Part 4, the pages**: `docs/modules/ffi-call.md` (the author's page: what
a loop of C calls does to other work, in one paragraph) and "As built"
here.

## Tests

- The forcing test, with no wall-clock assertion: one background worker; a
  Process loops over a C test function of a known length; a second Process
  waits on Delays. Asserted: the calls the looper makes between two
  consecutive wake-ups of the second Process, against the slice (a count
  both sides of which the test reads). It fails on the start.
- The same with two loopers, with a helper round trip in place of the
  Delay, interpreted and under the hot JIT with compiled code shown by its
  counters.
- The broken variant of the chosen candidate, as a switch with its row.
- Eight workers calling at once still make their calls (the counts add
  up); a stop beside them; a young collection beside them; `terminate` of
  a looper; a save.
- The random programs that call C run as they do.
- Step 0's tests, each failing before its fix where it has one.

## The bar

- The cost rule (`~/kajo-scratch/ffi/part4e/rule.txt`) reads yes.
- `interpret` identical instruction for instruction; every differing
  function of the hot path's objects named.
- An idle serving target wakes 0.00 times a second, as now.
- No struct the hot path reads through grows.
- The core tier on the final code commit; what it leaves is said first.

## Not in this module

Apps calling C. Any change to the time slice itself or to `pollEvery`. A
change to how the main worker's turn is budgeted beyond starting position
5. A fix for the no-reply to `protocol.describe` under the loaded
sanitizer (named in the prompt as thin).

## Deliverables

The code and tests, the model if changed, "As built" in this file with
what is not met first, the author's paragraph, and a hand-back.

## Open questions (build the recommended option)

1. Which candidate: the rule decides. If two pass, the one that changes
   no protocol (C) is built unless it gains less than half of what the
   other gains on the rule's gain rows.
2. Is it right that a looping caller loses its worker to waiting work at
   all, where today it keeps it? Recommended: yes; a slice is the VM's
   promise to every Process.
3. The served saved image: fixed here if small. Recommended as written in
   step 0b.
