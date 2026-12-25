# Task groups as kernel classes

## Status

The brief, since 2026-12-25, by the main session. Nothing is built. The
design is part 2 of `docs/modules/remote-and-isolates.md` (decision 144),
which holds what is decided: D1 to D11, under the owner's delegation of
2026-12-24 ("Merge the proposals, I think I'm not needed here. Just make
sure the design makes it easy to do the right thing"). Where this brief
and part 2 differ, part 2 holds, and the difference is a finding.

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

## Parts

1. **Count and try, then stop.** Every starting position said right or
   wrong with its file; every fork site with what it does with the
   answer; today's path of an unhandled error in a forked Process; the
   three ways tried as throwaway classes outside the repository and
   measured under the rule above; which tests and expected results
   would move. Nothing is committed. The main session decides the way
   and position 2 from this, and amends this brief.
2. The model, then the classes and their tests in `kernel/`.
3. `fork` as a spawn (D1), the root group, and every site of the
   repository that keeps `fork`'s answer.
4. The unhandled error in development and in a release image (D2), the
   promise nobody asked (D8), `value` on the event loop.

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

The fast gate on the final commit. Because this is concurrent code in
the kernel that every Process will run through once D1 is in:
`tsan-load`, `seeded` and `soak` too, and the new tests alone 20 times,
plain and under the sanitizer. The rule's reading. `docs/CONTEXT.md`
gains the words (task group, task, promise, root group).

## Open questions, each answered as a starting position

1. May the root group be reached by name from any code? Starting
   position: no. Code is handed a longer-lived group (D1's last
   sentence); `TaskGroup root` is the kernel's own.
2. Is a group saved with an image, with its tasks? Starting position:
   yes, as the ordinary objects they are; a saved Process keeps its
   task by way a or b. Part 1 says what a saved and loaded image shows.
3. Does `forkAt:` keep its priority argument? Starting position: yes,
   and `spawn:` has no priority form until someone needs one.
