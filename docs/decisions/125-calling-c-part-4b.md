# 125. Calling C, part 4b: calls from several workers at once

2026-12-19. Brief and record: `docs/modules/ffi-parallel-calls.md` ("As
built", "The main session's check"). Built by a build agent on ad600f3
(twelve commits to bdee452; the final code commit 6aa3361, then two
test-only commits and three of docs), verified by the main session while
the owner was away. The rule was written first
(`~/kajo-scratch/ffi/parallel/rule.txt`, its hash as it was).

## What is not met, first

- **The lock-free way is out of the tree, and the main session's rule took
  it out for a reason that does not hold.** With the fix of this part the
  lock-free way (part 4a's) scaled: eight workers made their four million
  calls in 37 ms, the time one worker needs for its half million (the main
  session's own rows: 37, 37, 36 to 37 and 37 to 39 ms at 1, 2, 4 and 8
  callers). The rule's clause d asked that a stop's time to safepoint
  beside eight callers be at most 1.5 times the mutex way's; it read 1.91
  (6.22 ms over 80 stops against 3.26), so by the rule the agent removed
  the lock-free way. The main session's control, run after: beside eight
  plain Smalltalk loops that call nothing, the same 80 stops take 6.8 to
  7.1 ms to reach their safepoint. The lock-free way's 5.8 to 6.5 ms is
  what stopping eight busy workers costs anyway; the mutex way's 2.9 to
  3.7 ms is low because its callers stand in a queue at the mutex. The
  clause compared with the wrong arm and its 1.5 was picked: the main
  session's fault.
- **So parallel callers still do not scale in the code that is kept.**
  Every call goes away and comes back through the safepoint mutex, which
  lets one caller through at a time: eight callers take 758 ms for their
  four million calls (the start 1614 ms; the main session's rows 814 to
  821 against 1551 to 1610). Two callers 109 ms, four 430 ms.
- **Clause Q3 could not be read as written.** It compares P(8) with twice
  P(1), and P (the time with calls less the same loop with none) is
  negative at one caller, a call of `labs` being cheaper than the loop's
  send of `abs`. The main session's rule again.
- **Two rows read worse than the start by more than the spread.** zero8
  (eight callers beside 150 full collections, the verifiers off) takes
  1242 ms for its rounds against 1181 and 1150, its callers making twice
  the calls meanwhile; and beside stops with every verifier on the watcher
  looks 903 times against 191 and 184, because it now stays awake through
  a stop, looking every 5 ms, where it used to give runners nobody could
  use.
- **`st-closures` at one worker reads 1.021 to 1.025** in the aligned A/B
  at equal instructions with `interpret` identical; with the head's loop
  moved to the start's place it still does, and the start moved to the
  head's place reads 1.003. It follows the head's code; which code is not
  established. Decision 115 recorded the same kernel, 2 percent, for where
  code lies.
- **Step 4 was built and taken out** with the lock-free way (the run
  slots' count kept by each runner's own word; its model stays).
- The new stop test costs about 75 s in each plain test gate and runs
  under the sanitizer in the weekly run only. No broken variant makes the
  rebind test or the per-worker count's test fail; both pass on the start.
  The first loaded sanitizer run reported 45 races, all in the tests' own
  C functions, fixed in the tests. No device row and no app row.

## What was built

- **What parallel callers fought over, found by leaving things out**
  (step 1). Each suspect left out alone moved little; all of them left out
  took eight callers the lock-free way from 3319 ms to 48. Put back one at
  a time: the reference count of the VM's calling-C state 1423 ms, of the
  binding's entry 1503, the run slots' count 473, the VM's shared count of
  calls 358; the engine's copy and the signature's arrays nothing. Decision
  124 recorded the shared counter as refuted by a scratch build without
  it; it was hidden by the others, and is corrected there.
- **The fix** (step 3): a call with integer, float or address arguments
  now takes no reference count and writes no line another caller writes.
  A worker reaches the calling-C state through an unretained pointer of
  its own (`Worker.foreign`), uses the entry its line names without a
  reference (the table keeps every entry until the VM's end), reads the
  signature as plain fields of the entry, calls the engine through a `let`
  of the state, and counts the call in its own line
  (`WorkerShared.foreignCalls`, summed by `VM.counters`). The rare paths
  are out of line.
- **A gate that holds it**: `just arc-check` counts the retain and release
  sites of the call's functions (check 6) and fails above the number
  written there: none in `foreignPrimitive`, `foreignCall` and
  `foreignCallMade` (the start: 36, 9 and 14).
- **One call costs 70 ns against 114** on one worker (69 against 108 under
  the hot JIT), by the agent's rows; by the main session's own program 49
  to 53 ns against 90 to 102.
- **The watcher beside stops** (step 5): a look taken while a stop is
  requested counts no call as seen twice, and the next look comes after
  5 ms. Before, every call it saw twice was seen in a stop (a worker whose
  call came back waits at its door, still listed as away) and it started
  spares that could not run.
- **The lock-free way decided again and removed** (step 6): the code of
  `Workers/Safepoint.swift` and `YoungCollection/Rounds.swift` is part 3's
  again, byte for byte.

## The rule, clause by clause

Q1 the start twice: a call 115.0 and 113.0 ns; rows at 2, 4 and 8 callers
differ by 15, 39 and 4 ms. Q2 go on (48 and 47 ms against 3319 and 3337).
Q3 not readable (above). Q4 yes (486 ms with the count, 26 without). Q5,
read on f0433ca, the last code with both ways: a yes (54.8 ns against 72.3
less 12); b yes (-11, -12, -14 ms against 113, 440, 725); c yes (1146 ms
against 1222); d no (6.22 ms against at most 4.89); e, f and g not read.
Q6 yes (70.4 ns against the start's 114.0, and 40.9 ns under part 4a's
start). Q7: the two rows above.

## The tier

`just check ad600f3` on ba556bf (the commit after it changes one doc):
`check-tier done core failed=0 14549s`, every gate rc 0, no leftover, no
THIN or PAST row (`~/kajo-scratch/ffi/parallel/check/`). Part 4a's took
14 371 s. The compiler shard has 323 tests (328: the lock-free way's 8
gone, 3 added).

## The main session's check

Under `~/kajo-scratch/ffi/parallel/verify/rule.txt`, written first, its
hash as it was. Files in `~/kajo-scratch/ffi/parallel/verify/`.

- **The code, read.** Each pointer that replaced a reference has a
  lifetime that holds: the state is a `let` of `VMLife`; every worker
  slot, the spares among them, gets the pointer and is summed; an entry
  leaves the table only into the retired list. `foreignCallByMethod`
  cannot reach the engine's call with no engine. Against part 4a's start
  the two protocol files have no diff at all. No fault found. One comment
  is stale (`ForeignTable.retired` still says a call holds a strong
  local).
- **The rows, by the main session's program** (three interleaved rounds,
  four arms; the time with calls, ms, at 1, 2, 4 and 8 callers): part 3's
  code 62, 221 to 227, 565 to 604, 1551 to 1610; the head 42 to 45, 154
  to 157, 448 to 475, 814 to 821; f0433ca the mutex way 43 to 47, 158 to
  162, 463 to 523, 771 to 835; f0433ca the lock-free way 37, 37, 36 to
  37, 37 to 39. The same loop with no call: 44 to 85.
- **The price of one call**, five interleaved rounds: part 3's code 90 to
  102 ns, the head 49 to 53, f0433ca the mutex way 51 to 57, the lock-free
  way 34 to 36.
- **A stop's time to safepoint, with a control of the main session's**
  (80 stops a launch, five rounds, ms): beside eight callers the mutex
  way 2.90 to 3.73, the lock-free way 5.82 to 6.54, the head 2.74 to
  3.21; beside eight plain loops with no call 6.76 to 7.14 on f0433ca and
  6.94 to 7.14 on the head.
- **The programs**, interpreted and hot, on the head: a 30 ms Delay
  beside workers asleep in C 34 to 40 ms; sleepers, the held buffer, the
  termination in C, the pipe (3000 of 3000) and churn with every verifier
  as before; idle and one long call 0 watcher wake-ups and 0 looks; zero8
  with every verifier wrong 0 in 3.0 to 3.6 million calls. A new one,
  rebind8: the binding compiled again and its class reshaped 150 times
  each while eight workers call it, every verifier on: wrong 0 in 710 604
  and 691 174 calls, 1200 verifier runs, and the VM's count exact to the
  call.
- **The lock-free way on f0433ca with every verifier**: zero8 wrong 0 in
  53.3 million calls, rebind8 wrong 0 in 11.2 million (its 150 rounds
  took 7268 ms against the mutex way's 4494: the round Process shares the
  workers with callers that really run); idle and one long call 0 looks.
- **The disassembly**, part 4a's start (fd924f7) against the head: 461
  functions compared, 460 the same, `Interpreter.init` differs (the
  worker's new field), none unpaired. Nothing of the lock-free way is
  left in the hot path.
- The tier's files, the doc's hunks (appended only), no process left, git
  clean, no token in a kept file.

## Decided by the main session (the owner may reverse each)

1. Recorded as it read: the fix stays, and the tree has no lock-free way.
2. **The lock-free way comes back as the default, as a follow-up of this
   part**, with step 4. This reverses the rule's verdict after its numbers
   were read, and is said as that. The reason is the control above: the
   one clause that read no measured the mutex way's queue, not a cost of
   the lock-free way. The follow-up's rule is written before its agent
   starts and after these numbers, and says so; its stop clause compares
   with eight plain loops in the same block.
3. The stale comment and the watcher's 5 ms in a stop (a spare for a call
   still in C after a stop may come up to 5 ms later; read, not measured)
   are items of the follow-up.
4. Part 4c (a view of a part of a buffer, errno, calls on the main
   thread) follows it.

## For the owner, not blocking

Should the lock-free way come back (decided yes above, 2)? It makes eight
workers' C calls take 37 ms where the kept code takes 820, and one call 35
ns where it takes 50; it costs a second protocol to keep proved (the model
and its tests exist) and, beside frequent stops, a Process that shares the
workers with busy callers runs slower.

## Not verified

The agent's sanitizer, release, seeded and Linux runs by hand (read, not
repeated); the new tests line by line; the run slots' model; what code
`st-closures` follows; the lock-free way under the hot JIT in the main
session's clone (it finds no lowering library); a device or an app.
