# Task groups as kernel classes

## Status

The brief, since 2026-12-25, by the main session. **Parts 1 to 3 are
built (2026-12-26, decisions 149 to 152; "As built (part 3)"), and what a
remote call needed of them (153; "As built (what a call needed)" at the
end).** Part 4 waits for the owner.
Part 1 ran (decision 149, "Part 1 as found" below) and stopped the work
as this brief told it to: no way for a Process to know its group stands
under the rule for the cost. So the module is cut in two. **The first
cut, parts 2 and 3 below, is built now: groups that are handed to the
code that uses them.** `fork` as a spawn, the root group and everything
that needs "the current group" wait for the owner's answer on the cost.

The design is part 2 of `docs/modules/remote-and-isolates.md` (decision
144), which holds what is decided: D1 to D11, under the owner's
delegation of 2026-12-24 ("Merge the proposals, I think I'm not needed
here. Just make sure the design makes it easy to do the right thing").
Where this brief and part 2 differ, part 2 holds, and the difference is
a finding. Where "Part 1 as found" and an older sentence of this brief
differ, that section holds.

The facts below are a reading of the tree at cb4cd4e7, each with its
file. Each is checked before it is built on.

Kind of change (`docs/PROCESS.md`): a feature outside the core, in
`kernel/`, as long as starting position 1 holds. If it does not, the
work stops (part 1).

Its order: after stage 0 (148). Before step R1 of the study (remote
messages inside one image), which needs the promise this makes.

## What it is

Today `[...] fork` starts a Process nobody owns. If what started it goes
away, it goes on. If it fails, whoever started it never hears.

A task group owns what it starts. Two things hold:

1. When the group ends, everything in it has ended.
2. An error in a task always reaches somebody.

A promise is what a task answers: a value that is not known yet.

## In this module

 - `TaskGroup run: [:group | ...]`: answers when everything in it has
   ended; the first error stops the others and is raised where `run:`
   was sent; however the block is left, nothing of the group runs on.
 - `TaskGroup independent`: each task ends on its own; `onError:do:`,
   `cancel`.
 - `group spawn: [...]` answers a `Promise`.
 - `[...] fork` is `spawn:` in the group of the running Process and
   answers its promise (D1). Every Process has a group; an image has a
   root group.
 - `Promise`: `value`, `valueWithin:`, `cancel`, `whenResolved:`,
   `whenBroken:`, `isResolved`. One kind of promise (D4): step R1 will
   resolve the same class from a message's answer, so nothing in it may
   assume a Process behind it.
 - `TimedOut`. A time limit is a cancel with a clock.
 - `atMost:`. Groups nest; cancelling a group cancels the groups its
   tasks made.
 - Cancelling is not an error: `ensure:` blocks run, no `on:do:` sees it.
 - A group asks every task to stop before it waits for any.
 - A task in a C function ends when the function returns, and the group
   waits for it.
 - An error nobody handles: in a development image the debugger stops in
   that task and the rest runs on; in a release image the task ends, the
   error is logged and goes to the group, the rest lives (D2).
 - A promise that breaks and that nobody asked by the time its group
   ends is the group's error (D8).
 - `value` on the UI's event loop is an error in a development image
   (the owner's answer 10); `whenResolved:` is the form there.

## Not in this module

The arrow `<-`, a remote reference, the wire, a connection as a group
(D7), the default limit of a wait for another image (D9), a call that
belongs to a group (D5: only the place where a promise is registered
with its group is built, because D8 needs it), `ifUnavailable:` and
`retry:within:`, an HTTP client, a screen of a real app. No compiler
changes. Nothing of stage 1.

## What is known (check these first)

 - `BlockClosure>>fork` answers a Process and is typed so
   (`^<Process>`); `forkAt:` calls `fork:with:priority:main:exit:` with
   the selector `#forkedValue` (`kernel/Methods/BlockClosure.class.st`).
   That method is `Object`'s (`kernel/Objects/Object.class.st`), so any
   object can be the receiver of a new Process's first method.
 - `Process` is sealed and its 13 instance variables are the
   scheduler's; the VM names each by its place
   (`Sources/KajoVM/Processes/ProcessLayout.swift`, `size = 13`). A
   saved image holds Processes. So a fourteenth variable is a change to
   the VM and to an image format: the core.
 - `Process>>terminate` runs the pending `ensure:` blocks in the Process
   and the sender waits for it to end, at most about `Process
   unwindBudgetMs`; `terminateReporting` shows the two steps (ask:
   `primInterrupt: 1`; wait: `awaitUnwinding`). A Process inside C is
   answered by `Unwinding inC:function:after:`
   (`kernel/Processes/Process.class.st`).
 - `thisContext` exists and the unwinding walks it
   (`findNextUnwindContextUpTo:`).
 - Sites that fork, by a search for `] fork`, `forkAt:` and
   `newProcess`: 34 in `kernel/`, 8 in `apps/Shared/smalltalk`, 1 in
   `types/`, none in `tools/`. Outside tests the files are
   `DevProtocol`, `Ephemeron`, `TypeService`, `ShellBench`, `ShellDemo`.
   About 25 sites keep what `fork` answers in a variable.
 - The try of the proposal is in
   `~/kajo-scratch/structured-concurrency/try/src/` (209 lines, one
   worker, never a product): six cases passed there. It showed that a
   group must ask all before it waits for any. It ends a task with
   `terminate` from a helper Process, and copies an error by class and
   text to raise it in another Process.

## Starting positions (to be checked; say where one is wrong)

1. **No change to the VM.** The study says so. "A Process knows its
   group" is then held in Smalltalk. Three ways, to be tried and
   measured in part 1:
   a. the bottom frame: the new Process starts in a method of its task
      (`fork:with:...` takes a selector and an argument), and the
      current task is found by walking `thisContext` to that frame;
   b. a table from Process to task, weak in its keys, under a lock;
   c. a fourteenth variable of `Process`, set at the fork. This is not
      position 1: it is the core, image version 8.
2. **A promise holds its Process, and `fork`'s old answer is asked of
   the promise.** What the 25 sites send to the answer decides how: part
   1 lists each message. Nothing is decided about a promise answering
   `terminate` or `isTerminated` until that list is read.
3. **Cancel is `terminate` in two steps**, the ask and the wait, with no
   helper Process for each task.
4. **An error crosses to the waiting Process as the same exception
   object**, signalled again there, not as a copy by class and text.
   Part 1 says what today's exceptions allow (a second `signal`, the
   signaller's context gone).
5. **The debugger's stop in a task needs nothing new**: today's path of
   an unhandled error in a forked Process is the one a task takes. Part
   1 reads it in a development image and in a release image.
6. **A root group is made by the image build's `initializeKernel`** and
   every Process the VM or the kernel starts without a group is in it:
   the first Process, the development protocol's, the tools'. The root
   group never ends and is `independent`.
7. **The group's protocol is written as a model first** (`models/`, a Swift
   package, the tool the others use): spawn against cancel, a failure against cancel,
   the last end against `wait`, a nested group. Its two invariants are
   the two things under "What it is". If the models' tool does not fit a
   protocol in Smalltalk, say so in part 1 and say what would.
8. **The cost of `fork` under D1 is bounded by a rule written before the
   numbers** (below).

## The rule for the cost (written 2026-12-25, before any number)

Measured on aligned release builds, interpreted and under the JIT, one
worker and eight, medians of at least 30 runs each, with today's `fork`
as the control in the same run:

 - M1: fork an empty block and wait for its end, 10 000 times.
 - M2: `TaskGroup current` (or what the way calls it) at a depth of 5
   frames and of 100 frames, in a loop.
 - M3: twelve tasks spawned in a group and the group waited for.

A way of position 1 stands if M1 is at most 1.5 times the control and M2
at a depth of 100 is at most 200 ns. If a and b both stand, a is taken
(no lock, no table). If neither stands and c would, the work stops and
the main session decides. M3 is reported, with no bound.

## Part 1 as found (2026-12-26, decision 149)

Raw files: `~/kajo-scratch/task-groups/` (`part1.md`, `runs/raw.txt`).
Medians of 30 runs in ns, release build, each side run inside a task;
in brackets the ratio to today's `fork` in the same run.

| | interpreted, 1 worker | interpreted, 8 | JIT hot, 1 | JIT hot, 8 |
|---|---|---|---|---|
| M1 today's `fork` and its end | 398 | 9961 | 419 | 10073 |
| M1 group in hand (promise, registration) | 1220 (3.07) | 9657 (0.97) | 1117 (2.67) | 9937 (0.99) |
| M1 way a, whole | 1413 (3.55) | 9234 (0.93) | 1531 (3.66) | 9299 (0.92) |
| M1 way b, whole | 2982 (7.49) | 9011 (0.90) | 2460 (5.88) | 9468 (0.94) |
| M2 way a, depth 5 / 100 | 123 / 337 | 141 / 339 | 118 / 332 | 135 / 334 |
| M2 way b, depth 5 / 100 | 384 / 384 | 387 / 386 | 162 / 163 | 164 / 164 |
| M2 a variable of the Process (way c's floor) | 38 | 38 | 18 | 18 |
| M3 twelve tasks, way a | 20832 (5.03) | 108068 (1.23) | 19497 (4.34) | 109193 (1.21) |

**The rule's reading: no way stands.** Way a fails M2 at depth 100 in
every setting (the bound is 200 ns) and M1 with one worker. Way b fails
M1 with one worker and M2 interpreted, and its table keeps a Process
that ended without unwinding while its task holds it. Way c would meet
M2, and was not built. On M1 no way can stand as the bound is written:
a promise and its registration alone cost about three times today's
`fork` with one worker (0.8 microseconds more) and nothing that shows
with eight, where handing a Process to another worker costs about 10
microseconds either way. The rule is not changed after the numbers.
Whether `fork` may cost that is the owner's (decision 149).

The numbers are of throwaway classes, with a load average of 3 to 4 on
the machine. The main session computed the medians again from the raw
rows and ran five rounds of its own (149).

What part 1 found, and what the main session decided on each:

 - **A group made by `run:` needs no "current group".** Its block runs
   in the caller's Process, and `run:` cancels the group in an `ensure:`.
   So cancelling the outer task cancels the inner group through the
   unwinding. Nesting of `run:` is built on that.
 - **`fork` in the block of `run:` goes to no group** until D1 is built.
   Said in the class comment; the form is `group spawn:`.
 - **Position 3 is partly wrong.** Asking all and then waiting works
   without a helper Process (twelve tasks with a 50 ms `ensure:` each
   ended in 51 to 60 ms). But: a task that has not had a turn refuses
   the ask (`primInterrupt:` answers false), so a task reads a
   "cancelled" mark of its own before its block; and `awaitUnwinding`
   cuts a Process off after about 1000 ms and does not wait for C, so
   the group waits on the exit Semaphore the VM signals however a
   Process ends. A cleanup that never ends then holds its group. That
   is the first thing a group promises; it is shown, not hidden.
 - **Position 4 is right for one waiter and wrong for two**: two
   Processes that signal one exception object at once fail
   (`PrimitiveFailed` in the first one's `return:`). Each waiter gets a
   copy, with the frames read as text in the task that failed. Try the
   copy first.
 - **Position 5 is right for the stop and wrong for the group**: the
   group is not told. The unhandled error's path gains one send that
   finds the task from the failing frame (way a's walk; it is an error's
   path, not `fork`'s) and tells its group.
 - A Process that dies of a VM error runs no `ensure:`: its promise is
   broken from the exit Semaphore.
 - `fork`'s answer is kept at 28 sites of 105; outside tests at six,
   which send `terminate`, `isTerminated`, `==` and `id`.
   `DevProtocol class>>isProtocolProcess:` compares it with `==` and
   would answer false for a promise, silently. `UIEventLoop` forks
   directly (`fork:with:priority:main:exit:`). These are D1's, later.
 - Position 6 (the root group) and D8 in it are D1's, later. D8 can
   never fire in a group that never ends: said to the owner with D1.
 - Position 7 is right: `ModelKit` fits, all the group's state is under
   a lock. The seeded scheduler runs only the assembler programs, so
   the kernel's tests cannot use it.
 - While the debugger holds a failed task, in development: the siblings
   run on and `run:` waits. The failure counts when the developer lets
   the task go. A starting position.

## Parts

1. Done (above).
2. **The model** of the group's protocol in `models/`, on `ModelKit`:
   spawn against cancel, a failure against cancel, the last end against
   the wait, a task with no turn yet, a task in C, a group inside a
   task. Its claims: no task of an ended group is alive; every error is
   raised by `run:`, handled, or reported once; no deadlock. Its rules
   to turn off: spawn checks "cancelling" under the lock; ask before
   wait; a failure asks the others; a task with no turn reads its mark;
   the end is read from the exit Semaphore.
3. **The classes and their tests in `kernel/`**: `TaskGroup` (`run:`,
   `independent`, `spawn:`, `cancel`, `atMost:`, `onError:do:`),
   `Promise`, `TimedOut`, the unhandled error's send to the group (D2),
   D8 for a group that ends, `value` on the UI's event loop. No change
   to `fork`, to `Process` or to the VM.
4. **After the owner's answer on the cost**: `fork` as a spawn (D1), the
   root group, how a Process knows its group, an `independent` group
   made inside a task, the sites that keep `fork`'s answer. Not built
   now. Nothing of parts 2 and 3 may make it harder.

## Tests

In `kernel/Tests/`, each making the order it asserts and waiting on
progress, never on a clock:

 - the six cases of the try;
 - a nested group cancelled from outside; a time limit; `atMost:`;
 - a task in a C call when its group is cancelled;
 - cancel against a spawn, and a failure against a cancel, each forced
   in both orders;
 - a group left by an error, by a return out of the block, and by a
   terminate of the Process in `run:`: nothing of it runs on;
 - D8 and its opposite (a broken promise that was asked is not the
   group's error);
 - eight workers: the cases above under the seeded scheduler if the
   kernel's tests can use it; say if they cannot.

A rule of the group that a test can break gets a broken variant: at
least "waits before it asks" and "a failure does not stop the others".

## What it owes

Parts 2 and 3: the fast gate on the final commit (with `model-check`,
which it lists when `models/` changes), and the new tests alone 20
times, plain and under the sanitizer. `docs/CONTEXT.md` gains the words
(task group, task, promise). A row in `docs/INVARIANTS.md` for each
rule the classes keep, with the model's claim and the test.

Part 4, when it is built, because every Process then runs through this:
`tsan-load`, `seeded` and `soak` too.

## Open questions, each answered as a starting position

1. May the root group be reached by name from any code? Starting
   position: no. Code is handed a longer-lived group (D1's last
   sentence); `TaskGroup root` is the kernel's own.
2. Is a group saved with an image, with its tasks? Starting position:
   yes, as the ordinary objects they are; a saved Process keeps its
   task by way a or b. Part 1 says what a saved and loaded image shows.
3. Does `forkAt:` keep its priority argument? Starting position: yes,
   and `spawn:` has no priority form until someone needs one.

## The model as built (part 2, 2026-12-26)

`models/Sources/TaskGroupModel/`; the page is
`docs/models/task-group.md`, with the claims, the state counts and each
rule's broken variant. The four claims hold in 20 configurations, with the
brief's five rules and twelve more that the model needed. Three things in
this brief are not enough as written:

 - **The first error can be lost.** The `ensure:` of `run:` cancels the
   group. If the Process in `run:` is terminated, or its block fails,
   after a task's error was recorded, nobody raises that error. The
   `ensure:` must report it.
 - **`run:` can wait for ever.** Waiting for the exit Semaphores one after
   another does not see a later task die of a VM error, so nobody stops
   the earlier ones. The wait must wake at any task's end.
 - **The block of `run:` is not stopped by a failure.** It is no task. If
   it waits for anything but a promise of the group, `run:` never answers.
   The kernel has no ask that leaves one block. Not solved: a question for
   the main session. With promises only, the claims hold without it.

What the classes owe beside that, each a rule with a variant in the model:
register and start, a failure's way to the group with its asks, and a
cancel's mark and asks each run in an exit block (`[] ensure: [...]`), and
the wait of a `cancel` does not; the mark comes before the ask; a `cancel`
sent by a task does not wait for that task; `value` in the block of a
stopped group raises the group's first error, takes over the error of a
task that died, and the copy it raises is known as the original.

Two things do not hold and are kept as tests: today's `terminate` cuts a
Process in `run:` off after about 1000 ms, its tasks alive; and two
handlers that both cancel the group can stop each other before the rest of
either block runs.

## Part 2 as checked, and what part 3 builds (2026-12-26, decision 150)

The main session ran the model's tests itself and read the traces. Its
decisions on what the model found, each a starting position that the
owner may overturn:

1. **The lost error and the wait in order**: as the model has them. The
   `ensure:` of `run:` reports a recorded error that `run:` does not
   raise; the wait wakes at any task's end and takes a task that died
   as a failure.
2. **The block of `run:` is not stopped by a failure.** It runs in the
   caller's Process, and the kernel cannot end one block of a Process.
   Inside `run:` a task is waited for through its promise: `value` in
   the block of a stopping group raises the group's first error. A
   block that waits for anything else that a task owed it holds `run:`.
   The class comment says so. The block is not run as a task of its
   own, because `^` out of it must go on working.
3. **A `spawn:` that a stopping or cancelled group refuses answers a
   promise that is already cancelled**, not an error. `value` of a
   cancelled promise, in a Process that was not itself asked to stop,
   signals `TaskCancelled`, an Error; in the block of a group that
   stopped for an error it signals that error.
4. **`terminate` from outside keeps its bound.** A Process in `run:`
   that is terminated is cut off after about 1000 ms, also in the wait
   of its own cancel. Its tasks have been marked and asked by then
   (the mark and the asks come first and are quick) and end on their
   own; an error recorded and not yet reported can be lost. Known, kept
   as a test of the model, not changed in part 3. A cancel by a group
   has no bound.
5. **Two handlers that cancel the group.** Modelled first as "a handler
   runs to its end, and a cancel sent by a task of the group does not
   wait" (2026-12-26, a run that stopped and committed nothing; its
   patch and probes are in `~/kajo-scratch/task-groups/part3a/`). That
   deadlocks when a handler cancels another group than its own: each
   handler waits for the other group's task, and no ask can end a
   handler. The main session saw the trace in a run of its own. A
   wider rule of the build agent's ("a cancel from inside any handler
   waits for nothing") holds in its probes. Decided instead, to be
   modelled before anything is built, because it needs no knowledge of
   who sends a cancel and also keeps a cancel off the UI's event loop
   from waiting:
    - **`cancel` never waits.** It marks the group, marks and asks
      every task, and answers, whoever sends it.
    - **The sender, when it is a task of the group**: in its handler it
      is not asked (it is failing and ends after the handler);
      otherwise it is asked last, so it ends in its own `cancel`.
    - **A handler runs to its end**: the block of `onError:do:` runs in
      the failing task inside an exit block.
    - **Waiting is `wait`**, a word of its own: it answers when every
      task has ended. The exit of `run:` is `cancel` and then the wait.
      A task that sends `wait` to its own group is refused with an
      error.
   Claim 4 becomes: `run:` and `wait` answer last. The fifth claim: a
   handler that began runs to its end. If the claims do not hold so,
   the wider rule is the second try, and the run says which held.

   **As modelled (dc414220, decision 151): the four rules hold.** All
   five claims hold in 32 configurations; the wider rule was not
   needed. "Asked last" and "not asked in its handler" turned out not
   to be rules: a cancel's asks are whole, and a handler is whole, so
   the ask of the sender is simply taken after its handler.
6. **`wait` is refused with an error for the sender's own group, for
   every group the sender runs inside, and in the block of a group's
   own `run:`.** The model has the first; it shows the other two hang
   (an inner task that waits for the outer group; the block of `run:`
   that waits while a task dies). A group remembers the task that made
   it. Modelled before it is built.
7. **`cancel` and then `wait` inside a handler can wait for ever** (two
   handlers that do it to each other). Kept as a test of the model. A
   handler sends `cancel` and leaves the waiting to the group's owner;
   the class comment says so.
8. **A task of an independent group that dies of a VM error** is found
   by `wait` or by whoever asks its promise. With neither, the VM's own
   line for the death is the only report. Part 3 says what that line is
   today.
9. **A task that cancels its own group ends in its `cancel`**, outside
   a handler. `primInterrupt:` refuses the active Process, so the
   classes end it by its own `terminate`. Part 3 checks that this
   unwinds as an ask does.

Part 3 is then: the model's change for 6 first; `TaskGroup`, `Promise`,
`TimedOut`, `TaskCancelled` and their tests in `kernel/`, each rule of
the model's page as the classes' rule; the unhandled error's send to the
group; D8 for a group that ends; `value` on the UI's event loop;
`atMost:` and time limits, which the model leaves out and the tests
must hold alone.

## As built (part 3, 2026-12-26)

`kernel/Processes/`: `TaskGroup`, `Promise`, `GroupTask` (what `spawn:`
starts), `SharedSignal` (a wait that any task's end wakes).
`kernel/Exceptions/`: `TaskCancelled`, `TimedOut`. Tests in
`kernel/Tests/TaskGroupTest`. Nothing under `Sources/` changed. The rules
are `TASK-1` to `TASK-16` in `docs/INVARIANTS.md`.

### What is not there

 - **A task that dies of a VM error is silent when nobody waits.** Item 8
   above expects a line of the VM's own. There is none: the VM keeps the
   error for its host and counts it (`errors=` at the end of `kajo run`).
   `wait` and `value` find the death, and their text cannot name the cause:
   no primitive answers it.
 - The rules that need an ask between two given sends (register and start,
   the mark and the ask, the asks of one cancel) are held by the model and
   by the form of the code, an exit block. No test forces that order.
 - A block of `run:` that handles the error `value` signals and goes on
   gets the same error again from `run:`. Not modelled.
 - `wait` and `run:` on the UI's event loop were not refused here. They are
   since the step after this part (decision 152): errors in a development
   image, as `value` is, and a release image waits.

### How it is made

 - **Waiting.** One Semaphore is the exit Semaphore of every Process of a
   group. One waiter waits on it; when it wakes it wakes the others, and
   each looks again under the group's lock. So `wait`, `value` and `run:`
   see any end, and a waiter that is terminated leaves nobody asleep.
 - **The group a Process is in** is found by walking marked frames
   (`GroupTask>>runTask`, `TaskGroup>>evaluate:`), when a group is made,
   at `wait` and on an unhandled error's path. Not at `spawn:` or `value`.
 - **A group remembers the group it was made in, not the task that made
   it.** The model showed why (`groupRemembersTheBlock`): a `run:` in the
   block of another, by a Process that is no task, has no such task.
 - **Item 9: `terminate` is not what an ask does.** The active Process's
   own `terminate` cuts an exit block that has begun; an ask lets it end.
   So a task that cancels its own group is sent `terminateUnwinding`, what
   the VM sends for an ask. Shown: with `terminate` two tests fail.
 - **The Process of a task begins in `ensure:` itself**
   (`GroupTask>>start:`). With the exit block entered a send later, an ask
   could land before it: a task that was only cancelled ended with no last
   act and was taken for a failure. A debug build never showed it; a
   release build did in 46 of 60 runs, and in none of 360 since. The model
   had no such step. It has it now (`lastActComesFirst`).
 - **An error is told once.** `run:` signals it, or a block of
   `onError:do:` gets it, or it is written on the Transcript as `Unhandled`.
   So a release image does not log an error that `run:` signals: if nobody
   handles it there, it is logged there, with the frames of the task
   first. An error the group has a block for stops no debugger.
 - **A copy for each waiter** (`Exception>>detached`) keeps class,
   variables and, as text, the frames of the task (`origin`).
 - **In a development image** the task stops; `debug terminate` tells the
   group, then unwinds. `proceed` lets the task go on and nothing failed.
   Seen on a serving `kajo run --protocol`, both ways.
 - **D8** concerns a promise with no task behind it, which
   `TaskGroup>>promise` makes and step R1 will settle. A task's own error
   reaches the group when it happens, asked or not.
 - **Time.** `valueWithin:` and `TaskGroup run:within:` take milliseconds;
   `10 seconds` is a number of them (`Integer>>seconds`). The clock of
   `run:within:` is a task of the group. An independent group has no limit
   of its own.
 - **`atMost:`** queues what has no place; `spawn:` never waits.
 - **The event loop's Process** is the one `UIEventLoop` keeps
   (`isActive`). `whenResolved:` sent there runs its block there through
   `UIEventLoop class>>soon:`, not `after:do:`: only a development host has
   timer events, so in a release app `after:do:` answers nil and does
   nothing. A release image that sends `value` there waits.

### Shown

 - Each of 27 rules taken out by hand, on a copy of `kernel/`, fails or
   hangs a test (`~/kajo-scratch/task-groups/part3/mutate-2.txt`, `mutate-3.txt`, `mutate-4.txt`). Two of
   them are kept as classes in `kernel/Tests/`:
   `TaskGroupThatWaitsBeforeItAsks`, `TaskGroupWhoseFailureStopsNobody`.
 - `TaskGroupTest` alone, 20 times plain and 20 under the thread
   sanitizer, with 1, 2, 4 and 8 workers: 40 of 40 passed, 70 tests
   each, no sanitizer report
   (`~/kajo-scratch/task-groups/part3/twenty.txt`).
 - The native module of the kernel grew by 9.8 percent (4 145 032 bytes of
   text; 3 895 700 without the new tests, where the night before had
   3 774 140), so the size ceilings in `scripts/native-check.sh` moved.
 - In a target that serves, an error that nobody handles stops its task and
   `run:` waits for the developer. The kernel's tests run there too
   (`testRunOfTheWholeKernelReplies`), so a Process of the test lets those
   tasks go: 20 of 20 runs through the protocol passed. Any other test with
   a failing task in a `run:` will hang there without one.
 - The five tests of the event loop do something only where a shell runs
   (`mac-shell-tests`); `kajo test` prints that it has no loop.

## As built (what a call needed, 2026-12-26)

Step R1 used these classes unchanged and went round five things (decision
153). Built here, the model first (`docs/models/task-group.md`: claim 6, five
rules, and "The wait"); rows `TASK-17` to `TASK-21`. Files:
`~/kajo-scratch/remote-messages/part2/`.

 - **`Promise>>whenOver:`** runs its block once, however the promise ends,
   with the promise. Who ends it runs the block, in an exit block: a step
   that can end promises is `SharedSignal>>change:`, which takes what it
   ended and tells it before it answers. So the block of a task that was
   cancelled before its first turn runs in the task's last act, that of a
   promise cancelled with its group in who cancelled it. It should be short:
   a group waits for it. The blocks of `whenResolved:` and `whenBroken:` are
   as they were: one of `whenResolved:` can be lost to an ask that lands
   between the value and the block.
 - **`TaskGroup>>promiseOf:`** makes a promise of a subclass that the group
   owns; `promise` is `promiseOf: Promise`. The group makes it, and does not
   take one that is made already: a promise is read and settled under its
   group's lock, and one with a lock of its own could have been asked under
   the other.
 - **A subclass hears of its cancel** by sending itself `whenOver:`. Nothing
   was added for it. That counts as asking, so a promise that hears of its
   own end is never the group's unasked error (D8).
 - **A group forgets a task at its last act**, and a promise with no task when
   it is settled (one that broke unasked stays for D8). It keeps the
   Process until that has ended, because `wait` answers after that, and the
   Process answers nil. The group's tasks are a list through the tasks.
 - **No wait looks at every task.** The model's `owed`: a last act tells of
   the signal that its Process's end will make, and only a signal nobody told
   of makes a waiter look for a task that died.
 - **An error is told once in an independent group.** The reading of `hear:`
   was right, and a test asserted it (`testATaskOfAnIndependentGroupFailsAlone`
   expected the report of an error it had asked for). The group's
   `onError:do:` block runs for an error that somebody asked for too: it is
   what the group does about a failure, not a report.

**The cost**, the rule of `prompt-2.md` written before the numbers.
`(group spawn: []) value` in an independent group that lives on, release
build, interpreted, medians of 30 launches, before and after interleaved
(`runs/b-raw.txt`), microseconds:

| | before | after | the rule | |
|---|--:|--:|---|---|
| 1 worker | 13.97 | 4.78 | at most 8 | met |
| 8 workers | 23.13 | 10.63 | at most 1.05 of before | met (0.46) |
| 1 worker, 20000 tasks in a launch | 13.87 | 4.74 | within 10 percent of 2000 | met (0.99) |

The controls beside it: `fork` and its end 0.36 and 0.37, a task told by a
Semaphore 3.25 and 3.19, a promise made, resolved and asked 2.15 and 1.85.

**Shown.** 87 tests. Each of 18 rules taken out by hand on a copy of `kernel/`
fails or hangs a test (`mutate-1-full.txt`), two more in the Mac shell, for
the event loop (`mac/mutate.txt`). `TaskGroupTest` passed 300 of 300 release
runs, 1 to 12 workers, interpreted and `--jit hot`. The first 100 had two
failures, both of a new test that did not make its order: an ask of a Process
that runs is taken at a later poll, up to a thousand sends on.

**The native module** of the kernel grew by 4.2 percent with this (4 160 456
to 4 336 664 bytes of text, the tests among them), so the size ceilings in
`scripts/native-check.sh` moved again.
