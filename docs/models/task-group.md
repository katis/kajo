# Model: the task group's protocol

Task groups, part 2 (`docs/modules/task-groups-kernel.md`), 2026-12-26.
`models/Sources/TaskGroupModel/` (`TaskGroup.swift` the protocol,
`Configurations.swift` the programs), tests in
`models/Tests/TaskGroupModelTests/`, on the shared explorer (`ModelKit`).
It runs in `just model-check`; alone:

```
cd models && swift test --filter TaskGroupModelTests
```

It was written before the classes. Nothing in `kernel/` does this yet.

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
| A task's end | Its last act, then the end of its Process, when the VM signals the exit Semaphore (`finishLocked`): two steps |
| A VM error | The Process ends with no act of its own; only the exit Semaphore tells |

`run:` is: the block; wait until every task has ended; read the first
error; the `ensure:` (mark the group, mark and ask each task, wait for
each); a last critical section that reports an error `run:` does not
raise; the answer or the error.

## Claims

1. **Nothing outlives its group.** No task of an ended group is alive. In
   every state.
2. **An error reaches somebody once.** It is raised by `run:`, handled by
   the group or reported. Twice is seen in every state, never at the end.
3. **No deadlock.** When nothing can move, every Process has ended.
4. **`run:` answers last.** At the step in which `run:` answers, or a
   `cancel` from outside an independent group answers, every task has
   ended.

An error counts from the moment the task's bottom handler has it. An ask
that lands between the `signal` and that handler is a cancel that came
first. An error that an inner `run:` raises in a task is counted there,
and is a new error of that task.

## Results

All four claims hold in the 20 configurations with every rule on. The
whole suite takes 0.6 s (`~/kajo-scratch/task-groups/part2/run-4.txt`).

| Configuration | What it has | States |
|---|---|---|
| `failure` | A failure beside a task that only an ask ends | 203 |
| `failuresAgainstCancel` | Two failures, a waiting task, P0 terminated | 171203 |
| `spawnAgainstCancel` | A task spawns while P0 is terminated | 1937 |
| `handedOver` | Somebody outside spawns while `run:` ends | 2899 |
| `inC` | A task in C, a failure, P0 terminated | 8123 |
| `nested` | A `run:` in a task; failures inside and outside | 17128 |
| `nestedCancelled` | A `run:` in a task; P0 terminated | 1081 |
| `innerCancelsOuter` | An inner task cancels the outer group | 123 |
| `blockAsksValues` | P0's block waits for a value while another task fails | 139 |
| `blockAsksTheFailed` | P0's block asks the value of the task that fails | 26 |
| `blockAsksOneOfTwoFailed` | The same with two failures | 447 |
| `blockWaitsForASignal` | P0's block waits for a signal a task owes it | 446 |
| `blockFails` | P0's block fails, and so does a task | 1315 |
| `cleanupWaits` | A task's exit block waits for another task | 1699 |
| `dies` | A task dies of a VM error behind a waiting one | 86 |
| `blockAsksTheDead` | P0's block asks the value of a task that dies | 75 |
| `failedIsCancelled` | A promise's `cancel` against its task's failure | 7914 |
| `independent` | A failure, a waiting task, one in C, then `cancel` | 9152 |
| `cancellerTerminated` | The Process that cancels is terminated | 3836 |
| `handlerCancels` | Two failures whose handler cancels the group | 7164 |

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
| `failureIsWhole` | claims 2 and 3 | An ask lands in the task's handler. The error is lost, or it is recorded and nobody asks the others |
| `asksAreWhole` | claim 3 | Who cancels is terminated between two asks. The rest runs on |
| `markBeforeAsk` | claim 3 | The ask is refused (no turn yet), the task's first turn reads no mark, then the mark is set |
| `leavingReports` | claim 2 | The first error is recorded, then P0 is terminated or its block fails on its own. Nobody raises the recorded error |
| `waitSeesAnyEnd` | claim 3 | `run:` waits for the tasks in order. A later one dies of a VM error, and nobody stops the first |
| `cancelSkipsItself` | claim 3 | A task cancels its own group and waits for itself |
| `cancelWaitCanBeAsked` | claim 3 | Two tasks cancel their group and wait for each other; or an inner task cancels the outer group |
| `valueGivesTheFirst` | claim 2 | The block asks the value of a second failed task, whose error was reported: it is also raised |
| `valueSeesTheDead` | claim 2 | `value` raises the error of a task that died, and the group's wait finds it dead again |
| `copyIsKnown` | claim 2 | `value` raised a copy of the first error; compared with `==` it is another one, and the first is reported too. Reached only with `stopsTheBlock` off |
| `stopsTheBlock` | claim 3 | The block of `run:` waits for something a stopped task owed it, and is not a task, so nobody asks it |

"Whole" means that an ask waits for the end of it. In the kernel that is
an exit block: `[] ensure: [...]`. The wait of a `cancel` must not be in
one, or `cancelWaitCanBeAsked` is broken.

`stopsTheBlock` is the one rule with no way to build it from what is
there: the ask ends a Process, and cannot make it leave one block. (The block
could run as a task of its own; then a `^` out of it has no frame to
return to. Not modelled.) With
the rule off every other configuration holds
(`withABlockThatIsNotStoppedAndAsksPromisesOnly`): the block of `run:`
is safe when it waits for its tasks only through their promises.

## Does not hold

Two tests keep these, so that a change is seen.

 - **`terminate` of the Process in `run:`** ends it after about 1000 ms
   wherever it stands (`Process>>awaitUnwinding`), in the wait of its own
   cancel too. Tasks may be alive then, and a recorded error is lost:
   claims 1 and 2 (`cutOff`, 4640 states). An outer group's cancel has no
   such bound and is not concerned.
 - **Two handlers that cancel their group can stop each other** at the
   wait of their cancels. All claims hold, but what each block does after
   its `cancel` runs in neither (the probe `witnessHandlersStopped`: 3
   ends of 29). The sign-in example of
   `docs/modules/remote-and-isolates.md` has this form.

## Not modelled

 - That the Smalltalk does what the model says.
 - Time limits, `atMost:`, `whenResolved:` and `whenBroken:`, D8 (a
   broken promise nobody asked), the debugger's stop in a task.
 - A block of `run:` that handles the error `value` raised and goes on.
 - An ended task dropped from the group's list.
 - A task of an independent group that dies of a VM error, though the
   steps are there: no configuration has one.
 - An exit block of a task that never ends: it holds its group, as the
   brief says.
 - More than three tasks in a group, or groups more than two deep.
 - That something happens soon. An order the scheduler never makes counts
   here as any other.
