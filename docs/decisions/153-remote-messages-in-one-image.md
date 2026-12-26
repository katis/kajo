# 153. Step R1: remote messages inside one image, as throwaway classes

2026-12-26. Two things by one build agent, checked by the main session
under a rule written first
(`~/kajo-scratch/remote-messages/verify-rule.txt`, its reading under
it). A small step on task groups, committed (b0146240): `wait` and
`run:` on the UI's event loop are errors in a development image. And
step R1 of `docs/modules/remote-and-isolates.md`: two connections
joined by a queue in one image, as classes outside the repository
(`~/kajo-scratch/remote-messages/try/`, findings in `r1.md` there).
Nothing of R1 is committed.

## What is not met, first

 - **The fast gate is not green on b0146240, twice, and the commit is
   not pushed.** `swift-test` failed in the agent's run and in the main
   session's one more run, each time on one test, a different one, that
   the change does not reach by reading (the diff adds one guard to
   `wait` and to `run:within:`; neither test uses a task group):
   - `ForeignFastWayTests.aCallThatGoesAwayUnderAStopperWakesIt`, the
     broken case: its wait for the worker to be held in C
     (`ForeignFastWayTests.swift:374`) never came, and the case took
     850 seconds where its waits are bounded by 120. Alone 20 of 20.
     Not explained.
   - `CloseBoundTests.aCloseWithAProcessThatCannotEndGivesUpAndSaysWhich`:
     the close returned in 0.003 seconds with no live Process. By
     reading, the Process is held by a host callback that sleeps three
     seconds: a clock in a test, and under the bundle's load the close
     came after it.
   Three of the day's four runs of `swift-test` failed, each on another
   test of this kind (151 has the first). The push waits for a whole
   night's run, as in 151, and these tests are the next agent's first
   part.
 - **The cost bound is not held with one worker.** A call with no
   argument and its `value`: 41.3 microseconds interpreted with one
   worker against a bound of 20; 70.0 with eight against 100, held. The
   bound was written before the numbers and is not changed.
 - **The JIT's arm did not run the call compiled.** `--jit hot` lowered
   one or two methods in a launch; its rows are the interpreter's
   (42.4 and 71.9). With every method compiled before the start, beside
   the rule and ten launches: 23.5 with one worker, still over.
 - **Task groups as built cost more than the part they were measured
   in.** `(group spawn: []) value` in a group that lives on: 13.8
   microseconds with one worker. Part 1 (149) measured a promise and
   its registration at 1.2; part 3 (152) built the classes and measured
   no cost, and its brief did not ask. The same task told by a
   Semaphore costs 3.2. By reading, each wait looks at every task the
   group still keeps for one that died.
 - **The line for each object does not stand as the default**, and
   **D10 does not stand as written** (below). Both were starting
   positions of the study for this step to break.
 - Not built in the try: the debugger's stop in a called method (the
   try catches every Error of a call to send it back), D9's default
   limit, a saved image with a `Remote` in it, a message that says an
   answer is wanted. No model and no sanitizer run for the try.
 - Not checked by the main session: the breakdown of where the time
   goes, the eight hangs that show the rule for a task with no turn,
   the mutation runs of the small step (read from kept files), the
   count of messages.

## The small step

`TaskGroup>>wait`, `TaskGroup class>>run:` and `run:within:` sent on the
UI's event loop are errors in a development image, as `Promise>>value`
is; a release image waits. Neither block of a refused `run:` is
evaluated and no clock starts. The class comment says that a block of
`run:` that handles the error `value` signalled still gets the group's
error from `run:`. Two tests (`testWaitOnTheEventLoopIsAnError`,
`testRunOnTheEventLoopIsAnError`), each failing in the Mac shell
without its refusal; TASK-15 names them. No expected result changed.

## What R1 found

37 tests of the try pass in 150 of 150 release runs (1 to 12 workers,
interpreted and `--jit hot`), and in 20 of 20 of the main session's
from an image it built. `<remote>` on a method works with no compiler
change.

**The tables, the counts and the Ephemeron work**, with four rules the
study did not have: a call's arguments become objects when the message
is taken, not when the call runs; an export with count zero stays
while a call is in its line; a `Remote` that comes again while its
Ephemeron is mourned is watched again; an answer that arrives after
its cancel gives its counts back. No release was found that drops an
object a call in flight needs.

**The line.** Calls to one object do not overlap and calls to two do.
Five short programs stand still under it, in every run:

    longPoll        p := api send: #next. api send: #put: with: 3. p value
    blockCallsBack  (api send: #each: with: [:x | (api send: #count) value + x]) value
    calledBack      (api send: #ask: with: other) value
                    "ask: asks other, which asks the first one back"
    twoMeet         two objects, each in a call that asks the other
    laterPromise    an argument that is a promise which a later call
                    to the same object settles

The study's own examples lead to the second and third (a block passed
by reference, a listener). A development session as a connection's
first object is the first: `proceed` would stand behind the call it is
to let go.

| Rule | answers of the five | order of 300 sends | lost of 2000 |
|---|---|---|---|
| the line | none | kept | 0 |
| re-entry for the waited chain | blockCallsBack, calledBack | kept | 0 |
| an error at the wait | the same two, as errors | kept | 0 |
| no line | all five | **lost** with eight workers | **1 or 2** in some runs |
| the holder steps aside at any wait | the same two and twoMeet | kept | 0 |

A call that waits in a line has no Process, so the tools' list of
Processes does not show it; the try's connection can print the chain
("call 2 #count waits for the line of RemoteShop, behind call 1
#each:").

**D10.** Nine short programs, run against a local receiver at once
(D10), against a local one in a task of its own, and against the peer.
Five give one answer with a local receiver and another with the peer:

    shown := 0. api send: #each: with: [:x | shown := shown + 1]. shown
        "2 at once; 0 against the peer: the answer was not waited for"

and the same for a non-local return out of a passed block, an argument
that does not pass (accepted locally, refused by the peer), a refusal
that comes at the send and not at `value`, and an Array changed after
it was sent (the peer has a copy). A task of its own mends five rows,
leaves three wrong and loses the order of sends. A fake that stands
behind a connection inside the image agrees with the peer on every row.

**Cost**, microseconds, medians of 30 launches, release build
(`runs/raw.txt`; the main session recomputed every median, and five
launches of its own gave 40.9 and 69.7 for the call):

| | 1 worker | 8 workers |
|---|---:|---:|
| a plain send | 0.021 | 0.020 |
| `[ ] fork` and its end | 0.31 | 9.8 |
| `group spawn: [ ]` and `value` | 13.8 | 23.3 |
| **a call and `value`** | **41.3** | **70.0** |
| three pipelined | 134.6 | 187.9 |
| a local send at once (D10) | 5.2 | 5.4 |

The Process is not the main cost: the same call with no Process of its
own takes 32.5, with a plain `fork` 33.6, with `group spawn:` 40.2.
The check of the mark is 2.5 of it and can be kept. About 21 was not
split. One call is 1 Process, 3 messages, 2 queue hops and 4
hand-overs.

**What the kernel's classes lacked** (the try went round each): a task
cancelled before its first turn runs no block and tells nobody; nobody
hears of a cancelled promise; a group cannot own a promise of a
subclass (D5); a group keeps ended tasks and what they answered until
its list is pruned; the cost of `value` above; by reading, an
independent group reports an error that a `whenBroken:` block hears;
an Ephemeron cannot be given up.

**What the study has wrong or leaves out**: a message that says an
answer will not be named again (the try sends `finish`); "one answer
comes back" and D8 do not fit together; `Remote` must itself refuse
`value`, `size`, `at:`, `at:put:` and `copy`, or `aBlock value` on a
passed block answers the `Remote`; a promise as an argument holds the
line; a refusal comes at the send; a `Remote` handed on to a third
side works and is not mentioned.

## Decided by the main session

 - **The default of an object's line is re-entry for the waited
   chain.** A call comes in while the holder waits for an answer the
   call is part of, and only then. That is what a plain send does in
   one Process: a method that calls out can be called back. An object
   or a method can say it needs no line (the long poll). D9's limit is
   the net for what still stands (two objects that meet, a promise
   settled by a later call), and the error names the chain. "No line"
   is not the default: a standstill can be seen and ended, a lost
   update cannot. Stepping aside at any wait is not: state changes
   under a method at every wait, which is what the line is for.
 - **D10 is withdrawn** (it was decided under the owner's delegation
   and is the owner's to restore): an eventual send to a local object
   does not run at once. A fake stands in for a server behind a
   connection inside the image, and a local eventual send goes the
   same way, so a test and the real peer cannot differ. The owner is
   told with the first program above. What that costs is the cost of a
   call, which is the next point.
 - **The bound stays, and no wire is built until a call is read
   against it again.** First the task group's own cost and the five
   things a call needed of it (a build step, the model first); then
   the call again in the try, the 21 microseconds split. If the bound
   is still not held with one worker after that, the record says what
   a call must do at the least and the main session asks whether 20 is
   the right bound for calls inside one image; it is not moved
   quietly.
 - **An error in an independent group is told once**: a promise that
   somebody asked before it broke tells who asked and is not reported.
   Built with the step above, if the reading of `hear:` is right.
 - **A class built from a measured prototype is measured again as
   built**, in its own brief. A lesson (`docs/lessons/measuring.md`).

## With the owner

 - D10 withdrawn, above: to restore if it reads wrong.
 - Nothing else from this step.
