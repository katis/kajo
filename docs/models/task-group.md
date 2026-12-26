# Model: the task group's protocol

Task groups, part 2 (`docs/modules/task-groups-kernel.md`), 2026-12-26;
`cancel`, `wait` and handlers as decided after it, the same day; the
refusals of `wait` in part 3, before the classes; `whenOver:`, an error
told once and the wait's own model after decision 153, the same day.
`models/Sources/TaskGroupModel/` (`TaskGroup.swift` the protocol,
`Configurations.swift` the programs, `TheWait.swift` the wait), tests in
`models/Tests/TaskGroupModelTests/`, on the shared explorer (`ModelKit`).
It runs in `just model-check`; alone:

```
cd models && swift test --filter TaskGroupModelTests
```

It was written before the classes. They are `TaskGroup`, `Promise` and
`GroupTask` in `kernel/Processes/`; which test holds which rule there is in
`docs/INVARIANTS.md`, `TASK-1` to `TASK-10`, `TASK-16`, `TASK-17` and
`TASK-19` to `TASK-21`.

## What it models

One or two groups, each made by `run:` or `independent`; the Process in
`run:` (P0), two or three tasks, a group inside a task, and Processes
outside that hold the group or terminate P0.

All the group's state is under its lock or a Semaphore, so the model is
one of interleavings and does not use `ModelKit`'s memory model. A step is
one critical section, one Semaphore operation or one ask. Spawn is finer:
it takes the lock, reads "cancelling", registers, starts and lets go in
five steps, because an ask lands at any send, inside a critical section
too.

| The protocol's step | In the kernel |
|---|---|
| The ask | `primInterrupt: 1`. Refused by a Process with no turn yet and by an ended one. Taken before the asked Process's next step |
| An ask in an exit block that has begun | The block runs to its end first (`Process>>terminateUnwinding`). `run:`'s cancel is in an `ensure:`, so it is such a block |
| An ask of a task in C | Taken when C returns |
| An ask of a Process that holds the lock | `Mutex>>critical:` gives the lock back; what the section had done stays |
| A task's last act | An exit block that is the first frame of its Process: an ask at its first send finds it |
| A task's end | Its last act, then the end of its Process, when the VM signals the exit Semaphore (`finishLocked`): two steps |
| A VM error | The Process ends with no act of its own; only the exit Semaphore tells |

`run:` is: the block; wait until every task has ended; read the first
error; the `ensure:` (mark the group, mark and ask each task, wait for
each); a last critical section that reports an error `run:` does not
raise; the answer or the error.

`cancel` is: mark the group, mark and ask every task, answer. It waits for
nothing, whoever sends it and to whichever group. A task that cancels its
own group is asked too, so it ends in its `cancel`; in its handler it goes
on to the handler's end, and then ends. `wait` answers when every task has
ended. It is refused with an error for every group the sender runs inside:
the group of its own task, one whose `run:` block it is in, and every group
outside those. For the last, a group remembers the group it was made in: the
one whose `run:` block its maker was in, or else the one of its maker's
task. The block of `onError:do:` (the handler) runs in the task that failed,
in an exit block; an error of its own, such as a refused `wait`, is reported
and ends the handler.

**A promise with no task** belongs to a group too: its cancel, in one step,
cancels it, and `wait` and `run:` wait until it is settled. **`whenOver:`**
gives a promise a block that runs once the promise is over, however it
ended. Whoever ended it runs the block: the task as its last act, who
resolved or cancelled it, who stopped the group, who found the task dead;
or the sender, when it was over already. It does that before anything else,
and no ask is taken until it has. **`whenBroken:`** stands for every way to
ask: in an independent group an error that somebody has asked for by then is
told there, and not reported.

## What this means for a caller

 - After `cancel` nothing has ended yet. Tasks may still run their exit
   blocks, a handler or a C function.
 - `wait` is how one knows. `group cancel. group wait` is the pair. The
   exit of `run:` does both, so who uses `run:` needs neither.
 - Code after a `cancel` of the task's own group does not run, but in a
   handler.
 - A `cancel` can be sent from a handler, from an exit block and from the
   UI's event loop: it takes the group's lock for a moment and waits for
   no task.
 - `cancel` followed by `wait` in a handler can wait for ever: no ask ends
   a handler. It is safe when nothing in the other group waits for the
   handler's task or its group ("Does not hold"). A handler should send
   `cancel` and leave the wait to who owns the group.
 - `wait` for a group that the sender runs inside is an error, however far
   out that group is. The block of `run:` waits for a task through its
   promise.

## Claims

1. **Nothing outlives its group.** No task of an ended group is alive. In
   every state.
2. **An error reaches somebody once.** It is raised by `run:`, handled by
   the group or reported. Twice is seen in every state, never at the end.
3. **No deadlock.** When nothing can move, every Process has ended.
4. **`run:` and `wait` answer last.** At the step in which one answers,
   every task of its group has ended.
5. **A handler that began runs to its end.** Seen at the end of every
   run: no ask cuts it. (An error of the handler's own ends it, and is
   reported; a handler whose Process dies of a VM error would be the
   exception, and no configuration has one.)
6. **A block given with `whenOver:` runs once.** Twice is seen in every
   state, never at the end.

An error counts from the moment the task's bottom handler has it. An ask
that lands between the `signal` and that handler is a cancel that came
first. An error that an inner `run:` raises in a task is counted there,
and is a new error of that task.

## Results

All six claims hold in the 44 configurations with every rule on. The
whole suite, the wait's model with it, takes 2.3 s
(`~/kajo-scratch/remote-messages/part2/model-2.txt`).

| Configuration | What it has | States |
|---|---|---|
| `failure` | A failure beside a task that only an ask ends | 203 |
| `failuresAgainstCancel` | Two failures, a waiting task, P0 terminated | 171203 |
| `spawnAgainstCancel` | A task spawns while P0 is terminated | 1937 |
| `handedOver` | Somebody outside spawns while `run:` ends | 2899 |
| `inC` | A task in C, a failure, P0 terminated | 8123 |
| `nested` | A `run:` in a task; failures inside and outside | 17128 |
| `nestedCancelled` | A `run:` in a task; P0 terminated | 1081 |
| `innerCancelsOuter` | An inner task cancels the outer group | 273 |
| `blockAsksValues` | P0's block waits for a value while another task fails | 139 |
| `blockAsksTheFailed` | P0's block asks the value of the task that fails | 26 |
| `blockAsksOneOfTwoFailed` | The same with two failures | 447 |
| `blockWaitsForASignal` | P0's block waits for a signal a task owes it | 446 |
| `blockFails` | P0's block fails, and so does a task | 1315 |
| `cleanupWaits` | A task's exit block waits for another task | 1699 |
| `dies` | A task dies of a VM error behind a waiting one | 86 |
| `blockAsksTheDead` | P0's block asks the value of a task that dies | 75 |
| `failedIsCancelled` | A promise's `cancel` against its task's failure | 7914 |
| `independent` | A failure, a waiting task, one in C, then `cancel` and `wait` | 15136 |
| `cancellerTerminated` | The Process that cancels and waits is terminated | 8192 |
| `handlerCancels` | Two failures whose handler cancels the group | 15163 |
| `oneHandlerCancels` | One failure, the same handler; a task in C | 5614 |
| `handlerAgainstCancel` | `cancel` and `wait` from outside while a handler runs | 61052 |
| `handlerUnderRun` | An independent group in a task, its handler cancels it; P0 terminated | 8872 |
| `handlerCancelsOuter` | The inner group's handler cancels the outer group; P0 terminated | 2099 |
| `handlerCancelsOuterThatWaits` | The same; the outer task's exit block is `inner cancel. inner wait` | 3268 |
| `handlersCancelEachOther` | Two groups whose handlers cancel each other | 1197 |
| `handlerWaitsForAnother` | A handler sends `cancel` and `wait` to a group that owes it nothing | 3557 |
| `taskCancelsItsOwn` | A plain task cancels its group, then would wait for ever | 232 |
| `taskInRunCancelsItsOwn` | The same from the block of a `run:` in the task | 162 |
| `taskWaitsForItsOwn` | A task sends `wait` to its own group | 203 |
| `waiterIsAsked` | A task waits for a group nobody cancelled; P0 terminated | 1318 |
| `independentDies` | A task dies of a VM error; `cancel` and `wait` | 798 |
| `innerWaitsForOuter` | A task of an inner `run:` sends `wait` to the outer group | 108 |
| `innermostWaitsForOutermost` | The same with a group between the two | 342 |
| `runInTheBlock` | A `run:` in the block of another, in one Process; a task of the inner one waits for the outer, where a task dies | 669 |
| `runInTheBlockTerminated` | The same two groups, a failure in each; P0 terminated | 8946 |
| `blockWaitsForItsOwn` | The block of `run:` sends `wait` to its own group; a task dies | 513 |
| `handlerWaitsForOuterThatWaits` | `handlerCancelsOuterThatWaits`, and the handler sends `wait` after its `cancel` | 3268 |
| `overAgainstCancel` | `whenOver:` from outside for a task that only an ask ends and for one that ends, while the group is cancelled | 10316 |
| `overUnderRun` | The same in the block of `run:`, for a task that fails and one it stops; P0 terminated | 15271 |
| `overOfTheDead` | `whenOver:` of a task that dies of a VM error | 978 |
| `overOfAPromise` | A promise with no task: one resolves it, one gives it a block, P0 cancels the group and is terminated | 4822 |
| `overOfAPromiseUnderRun` | The same in a `run:`; a task fails and resolves, P0 terminated | 13101 |
| `askedInAnIndependentGroup` | `whenBroken:` from outside for a task that fails and one that dies, before or after | 582 |

### The brief's rules, each off

| Rule off | Finds |
|---|---|
| `spawnReadsUnderLock` (reads "cancelling", then takes the lock) | claims 1 and 4 |
| `askBeforeWait` (asks one and waits for it, then the next) | claim 3, when a task's exit block waits for a later task |
| `failureAsks` | claim 3 |
| `firstTurnReadsMark` | claim 3 |
| `endFromExit` (reads a flag the task sets as its last act) | claim 4 |

### Found: rules the brief does not state

Each is this model's, on by default, and breaks a claim when it is off.

| Rule off | Finds | What happens |
|---|---|---|
| `spawnIsWhole` | claim 3 | An ask lands between register and start. The task never starts and the group waits for it |
| `lastActComesFirst` | claim 2 | An ask lands at the first send of a task, before the exit block that holds its last act is there. The task was only cancelled and ends as one that died. Found by a test in a release build, not by the model: the model had no such step until then |
| `failureIsWhole` | claims 2 and 3 | An ask lands in the task's handler. The error is lost, or it is recorded and nobody asks the others |
| `asksAreWhole` | claim 3 | Who cancels is terminated between two asks. The rest runs on |
| `markBeforeAsk` | claim 3 | The ask is refused (no turn yet), the task's first turn reads no mark, then the mark is set |
| `leavingReports` | claim 2 | The first error is recorded, then P0 is terminated or its block fails on its own. Nobody raises the recorded error |
| `waitSeesAnyEnd` | claim 3 | `run:` waits for the tasks in order. A later one dies of a VM error, and nobody stops the first |
| `valueGivesTheFirst` | claim 2 | The block asks the value of a second failed task, whose error was reported: it is also raised |
| `valueSeesTheDead` | claim 2 | `value` raises the error of a task that died, and the group's wait finds it dead again |
| `copyIsKnown` | claim 2 | `value` raised a copy of the first error; compared with `==` it is another one, and the first is reported too. Reached only with `stopsTheBlock` off |
| `stopsTheBlock` | claim 3 | The block of `run:` waits for something a stopped task owed it, and is not a task, so nobody asks it |

"Whole" means that an ask waits for the end of it. In the kernel that is
an exit block: `[] ensure: [...]`. The wait of a `wait` must not be in
one, or `waitCanBeAsked` (below) is broken.

`stopsTheBlock` is the one rule with no way to build it from what is
there: the ask ends a Process, and cannot make it leave one block. (The block
could run as a task of its own; then a `^` out of it has no frame to
return to. Not modelled.) With
the rule off every other configuration holds
(`withABlockThatIsNotStoppedAndAsksPromisesOnly`): the block of `run:`
is safe when it waits for its tasks only through their promises.

### `cancel`, `wait` and handlers, each rule off

| Rule off | Finds | What happens |
|---|---|---|
| `cancelNeverWaits` | claim 3 | Two handlers that cancel each other's group, or their own, wait for each other; so do a handler that cancels the outer group and the outer task's exit block |
| `cancelAsksItsSender` | claim 3 | A task cancels its group and goes on to a wait that nothing ends |
| `handlerIsWhole` | claim 5 | A second handler's `cancel`, or one from outside, stops the first handler |
| `leavingWaits` | claim 4 | P0 is terminated; `run:` is left after its cancel with a task alive |
| `waitRefusesItsOwn` | claim 3 | A task waits for its own end |
| `waitRefusesInTheBlock` | claim 3 | The block of `run:` waits for its group. A task dies of a VM error, which only `run:`'s own wait takes for a failure, and nobody asks the others |
| `waitRefusesOuter` | claim 3 | An inner task, or a handler, waits for the outer group, whose task waits for the inner group |
| `waitLooksAllTheWayOut` | claim 3 | The same from two groups further in |
| `groupRemembersTheBlock` | claim 3 | A Process that is no task sends `run:` in the block of another `run:`. The inner group remembers no task, so its task's `wait` for the outer group is not refused; a task of the outer one dies and P0 is in the inner `run:` |
| `waitCanBeAsked` | claim 3 | A task waits for a group nobody cancelled. The ask of the task does not end that wait |

The brief says that a group remembers the task that made it. That is not
enough: the last row is what it misses.

Two sentences of the brief are not rules: off, nothing breaks in any of
the 44 configurations.

 - "The sender is asked last" (`senderIsAskedLast`). A cancel's asks are
   whole, so the sender takes its own ask after them in any order. That it
   is asked is the rule.
 - "In its handler the sender is not asked" (`handlersSenderIsNotAsked`).
   A handler is whole, so the ask is taken after it. With
   `handlerIsWhole` off too, claim 5 breaks.

### `whenOver:` and an error told once, each rule off

| Rule off | Finds | What happens |
|---|---|---|
| `everyEndTells` | claim 6 | The code before: only a value and an error told anybody. A task cancelled before its first turn, or later, and a promise cancelled with its group end in silence |
| `tellingIsWhole` | claim 6 | An ask lands after the promise is over and before the block has run: it never does |
| `givesUnderLock` | claim 6 | `whenOver:` reads that the promise is not over, the promise ends, and the block is given to nobody |
| `askedIsNotReported` | claim 2 | The code before: the error is reported, and who asked is told too |
| `askedIsReadWithTheBreak` | claim 2 | Whether somebody asked is read a step before the promise breaks; one who asks between the two is told of an error that is reported |

## The wait

The model above takes "a wait sees any end" as one step. `TheWait.swift` is
that step: the Semaphore that the VM signals at the end of every Process of
the group, the waiter that leads (it waits on that Semaphore) and those that
follow (each on one of its own), and how a wait knows that a task has died
without looking at every task.

**`owed`** is the number of signals that somebody has told of, less the
number taken. A task's last act tells of the signal of its end; who settles a
promise or stops a group tells of its own. A Process that died of a VM error
told nobody. So once `owed` is below zero a signal has come that nobody told
of, and then, and only then, a waiter looks at every task. A death's signal
can come while another task has told and not ended: `owed` is then zero, and
falls below it when that one ends, which wakes who waits.

A clock (`valueWithin:`) signals the same Semaphore and tells nobody. That
costs a look, no more. Every doubt goes that way: `owed` may be too low, and
is never too high.

Its claims: **nobody sleeps for ever**; **a wait answers when what it waits
for is so**; **looks are for the dead** (no more looks than deaths, clocks
and asks). They hold in nine configurations.

| Configuration | What it has | States |
|---|---|---|
| `oneAfterAnother` | Three tasks that end, two asked for by value, and a `wait` | 6422 |
| `aDeathBesideTwo` | A death, a task that only an ask ends, three waiters | 12721 |
| `aDeathNobodyAsksFor` | The same; nobody waits for the task that died | 1498 |
| `twoDeaths` | Two deaths | 2740 |
| `aLeaderIsAsked` | A waiter is asked at any step, a death's signal in its hands | 2261 |
| `aFollowerIsAsked` | One of three waiters is asked; no death | 2309 |
| `aClock` | A clock; no death | 1814 |
| `aClockAndADeath` | Both | 7309 |
| `aPromiseAndADeath` | A promise that somebody resolves, and a death | 4058 |

| Rule off | Finds | What happens |
|---|---|---|
| `lastActsTell`, `othersTell` | looks | Every end, or every promise settled, looks like a death: the cost comes back |
| `countsBeforeItTakes` | sleep | A leader takes a signal and is asked before it counts it: `owed` is too high, and a death is never looked for |
| `countsWhatItDrains` | sleep | A leader that takes the rest of the signals with it does not count them: the same |
| `askedLeaderCounts` | sleep | A leader is asked with a death's signal in its hands and does not count it: the same |
| `firstLookReadsTheCount` | sleep | The next waiter goes to sleep beside a count that is below zero |
| `asksAgainBeforeItLooks` | looks | Two waiters find the same signal, and both look |
| `aLookSettlesTheCount` | looks | After a clock's signal the count stays below zero, and every wait looks |
| `leaderWakesTheOthers` | sleep | Those that follow sleep on |

## Does not hold

Three tests keep these, so that a change is seen.

 - **`terminate` of the Process in `run:`** ends it after about 1000 ms
   wherever it stands (`Process>>awaitUnwinding`), in the wait of its own
   cancel too. Tasks may be alive then, and a recorded error is lost:
   claims 1 and 2 (`cutOff`, 4640 states). An outer group's cancel has no
   such bound and is not concerned.
 - **`cancel` and then `wait` in a handler** can wait for ever, claim 3:
   two handlers that do it to each other's group
   (`handlersWaitForEachOther`, 744 states). Neither runs inside the
   other's group, so neither `wait` is refused. (A handler that does it to
   a group it runs inside is refused.)
 - **A task of an independent group that dies of a VM error** is found by
   `wait` only. With `cancel` alone nobody reports it, claim 2
   (`independentDiesUnseen`, 99 states).

## Not modelled

 - That the Smalltalk does what the model says.
 - Time limits (but for a clock's signal in the wait), `atMost:`,
   `whenResolved:`, D8 (a broken promise nobody asked), the debugger's stop
   in a task, the UI's event loop.
 - That a `whenOver:` block fails, or never ends: it holds its Process, as
   any exit block does.
 - An error that a handler gets and that somebody has asked for: both are
   told, on purpose.
 - A block of `run:` that handles the error `value` raised and goes on.
 - An ended task dropped from the group's list. The classes drop it at its
   last act and keep its Process until that has ended; `wait` waits for the
   Process, which is the rule `endFromExit`.
 - A handler that dies, or that signals another error than a refused
   `wait`.
 - An independent group that lives longer than the group it was made in: a
   `wait` of its task for that group is refused too, though it could end.
 - An exit block of a task that never ends: it holds its group, as the
   brief says.
 - More than three tasks in a group, or groups more than three deep.
 - That something happens soon. An order the scheduler never makes counts
   here as any other.
