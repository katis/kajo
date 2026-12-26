# 154. What a remote call needed of task groups, two tests that wait on progress, and the call's cost again

2026-12-26. Three parts by one build agent, checked by the main session
under a rule written first
(`~/kajo-scratch/remote-messages/part2/verify-rule.txt`, its readings
under it). Part A, tests only (44cbfa84): the two tests that failed
`swift-test` in decision 153. Part B, the model first (233ee112,
eed1e9f8, df931ad7): task groups get what step R1 went round. Part C,
nothing committed: the call in the try again
(`~/kajo-scratch/remote-messages/part2/r1c.md`, the classes in
`~/kajo-scratch/remote-messages/try/`).

## What is not met, first

 - **A call inside one image still does not hold its bound with one
   worker**: 30.2 microseconds interpreted against 20 (it was 41.3).
   With eight workers it holds: 42.5 against 100 (it was 70.0). The
   bound is R1's, unchanged.
 - **The `--jit hot` arm is again the interpreter's**: one method
   lowered in each of its 60 launches, and its rows read 30.9 and 43.6.
   Why the call's methods do not get hot in 2000 calls is not looked
   into. Beside the rule, ten launches with `--compile all` read 16.5
   with one worker and 36.1 with eight.
 - **The hang of `aCallThatGoesAwayUnderAStopperWakesIt` is not
   explained.** By reading, only two waits lie between the test's seam
   and C, and neither is held long. Of the case's 850 seconds, 720 are
   the wait's bound and C's own 600; about 119 are not accounted for.
   Nothing in `Sources/` changed. A second hang prints where each
   party stood.
 - **An expected result changed**: the size ceilings in
   `scripts/native-check.sh` (df931ad7). The kernel's native text grew
   4.2 percent, 4 160 456 to 4 336 664 bytes, the 15 new tests among
   it; the ceilings are the measured text and 2 percent, the script's
   rule (4 423 397 and 4 422 952).
 - **A test's expectation changed**:
   `testATaskOfAnIndependentGroupFailsAlone` asserted that an error it
   had asked for was reported as well. That was the fault decision 153
   named; it now asserts the report when nobody had asked, and none for
   who asks later.
 - The thread sanitizer has not run on the new kernel code; `tsan-load`,
   `linux`, `apps` and `new-check` are the night's.
 - One green fast gate is one. Whether `swift-test` is steady again is
   read from the nights.
 - Part C has no model and no sanitizer run, builds no debugger stop in
   a called method and no saved image with a `Remote`, and the chain
   that `TimedOut` prints is one side's half.
 - Not checked by the main session: the 300 release runs, 15 of the 18
   mutations, the split of the call, `--compile all`, the suites' 20
   runs alone.

## Part A: two tests

 - `CloseBoundTests`: the host callback that held the Process slept
   three seconds. It now holds until the close has given up (the
   scheduler's shutdown flag, read under its lock). With the close made
   4 seconds late the old form fails with the gate's own line and the
   new one passes.
 - `ForeignFastWayTests`: each case runs in a `FastCase`
   (`Tests/KajoCompilerTests/ForeignFastCase.swift`). A wait that runs
   out prints one line before the test throws: the holds, each worker's
   word, C's own counts, the counters, the Processes' states, the calls
   in C and the run slots; a reading that needs a VM lock is bounded at
   2 seconds. A failed case then lets C go, so it no longer holds the
   close for C's 600 seconds. Beside the brief; it comes after the
   line and before the throw, so the case still fails.
 - The bundle's load: the task group's tests take 2.5 of about 690
   seconds of kernel tests in `swift-test`, so they are not it. Three
   tests take about 455 of the 690
   (`testEveryMethodCompilesAsTheBootstrapDid`,
   `testEveryMethodMakesAsInstalled`,
   `testALongChainIsWalkedByALoop`), and the whole-kernel run runs
   every kernel test once more.

## Part B: task groups

Rows `TASK-17` to `TASK-21`; the model's page
`docs/models/task-group.md` (a sixth claim, five rules, and a second
small model of the wait on one signal); `docs/modules/task-groups-kernel.md`,
"As built (what a call needed)".

 - `Promise>>whenOver:` runs its block once however the promise ended,
   also for a task cancelled before its first turn. Whoever ends the
   promise runs the block, in an exit block. It counts as asking.
 - `TaskGroup>>promiseOf: aClass`: the group makes a promise of a
   subclass and owns it. It does not take one made elsewhere: such a
   promise has a lock of its own and could have been asked under it.
 - A subclass hears of its cancel through `whenOver:`; nothing added.
 - A group forgets a task at its last act, and keeps only the Process
   until it has ended.
 - No wait looks at every task: a last act tells of the signal its end
   will make, and only a signal nobody told of makes a waiter look for
   a task that died.
 - In an independent group an error somebody had asked for is told
   there and not reported as well.

The cost rule was written in the brief before any number (R1's
`spawn.value` row, interpreted release, medians of 30 launches, before
and after interleaved). All three readings are met; the main session
recomputed them from the raw rows.

| microseconds | before | after | rule | |
|---|--:|--:|---|---|
| one worker | 13.97 | 4.78 | at most 8 | met |
| eight workers | 23.13 | 10.63 | at most 1.05 of before | met (0.46) |
| 20000 tasks against 2000, one worker | | 0.99 | within 10 percent | met |

`fork` and its end, the only control the change does not touch, moved
by 2 to 5 percent. The other two rows beside it use the changed classes
and fell with them (a promise made, resolved and asked 2.15 to 1.85; a
task told by a Semaphore with eight workers 26.5 to 20.0).

## Part C: the call again

Median microseconds, 30 launches a cell, none bad.

| | 1 worker | 8 workers |
|---|--:|--:|
| `fork` and its end | 0.32 | 9.67 |
| spawn and value | 4.76 | 10.40 |
| call and value | 30.2 | 42.5 |
| three pipelined | 101.3 | 127.8 |
| a local send through a connection, and value | 33.0 | 50.5 |

 - What the brief asked for (the limit, the default rule, two
   `whenOver:`, the local receiver) took the call from 39.5 to 43.0;
   eight removals then took it to 30.6. The largest: a call with no
   argument looks at none (4.6), a promise in no group tells of its
   cancel itself (2.5), rarely used objects are made when used (2.4).
 - No part is large. One call is 617 sends, 178 primitive calls, 67.5
   misses of the lookup cache, one Process, two messages (three
   before). By arithmetic from single pieces the least such a call
   could cost with these classes is about 12, so 20 is not ruled out.
 - Under the default rule (re-entry for the waited chain, a limit of
   300 ms in the try): longPoll answers with its method marked
   `<remote: #noLine>`, blockCallsBack and calledBack answer, twoMeet
   and laterPromise end in `TimedOut` with the chain in the text; order
   is kept and none of 2000 is lost.
 - A local receiver behind a connection inside the image and the peer
   agree on all nine of Q3's programs. D10 stays withdrawn.
 - Still needing a way round: `whenOver:` counts as asking, so a
   connection puts `asked` back; the private `waitUnless:` is
   overridden for the line; a call catches every Error, so no debugger
   stops in it; an Ephemeron cannot be given up; the two Processes of
   the local connection never end; `lookupSelector:` is a scan in
   Smalltalk (0.7 microseconds in the method's own class, 4.7 when it
   is found in Object).

## What the main session checked

 - Scope: Part A is three files under `Tests/`; no commit touches
   `Sources/`; none touches the files a build agent may not.
 - The close test's diff by reading; the kept outputs of the made late
   close and the made hang.
 - The models, its own run: every package passes, the task group's 45
   tests among them.
 - The agent's gate (`part2/check/gates.log` on df931ad7): 17 gates
   `rc=0 leftover=0`, `failed=0 2384s`, `swift-test` 746 s.
 - Part B's three readings and Part C's medians, recomputed from the
   raw rows; 240 and 120 launches, none bad.
 - Its own images from HEAD: `TaskGroupTest` 87 of 87 in 20 of 20
   release runs (1 and 8 workers, interpreted and `--jit hot`); the
   three mutations of "a group holds no task" each fail their test on
   the final code; five launches read 4.82 and 10.77 for spawn and
   value.
 - Its own try image: 42 of 42 in 20 of 20; five launches read 29.9
   and 43.0 for the call; the programs four times (one worker once,
   eight three times), the same lines each time, nine of nine rows
   agreeing.

## Decided by the main session

 - **The bound stays, and it is not held.** It is not moved to the
   compiled arm after the numbers. No wire is built yet.
 - **Next for the cost, a step in the VM of its own**: `lookupSelector:`
   as a primitive, and the lookup cache measured (1024 lines, direct
   mapped; a call misses it 67 times, a spawn 4). Both are general, and
   both are the core's, so the step has its own brief and its own rule.
   The call is read against the same bound after it. If it still does
   not hold, the owner is asked whether an interpreted call inside one
   image needs 20.
 - **A way to hear of a promise's end that does not count as asking**:
   yes, when calls become kernel classes.
 - **A block of `onError:do:` runs also for an error somebody asked
   for**, as built. It is what the group does about a failure, and it
   runs the same whenever somebody asks; only the report depends on
   whether somebody had asked by then.
 - The six commits since 5932483b are pushed: the fast gate is green on
   df931ad7 with both tests mended.

## With the owner

Nothing new. D10's withdrawal (153) stands, and the two columns of Q3
support it.
