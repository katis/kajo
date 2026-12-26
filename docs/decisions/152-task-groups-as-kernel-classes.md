# 152. Task groups are kernel classes, for groups that are handed over

2026-12-26. Part 3 of `docs/modules/task-groups-kernel.md`, by a build
agent (commits e113b1dc to 061dfd9d, ten), checked by the main session
under a rule written first
(`~/kajo-scratch/task-groups/part3/verify-rule.txt`, its reading under
it). `fork` is unchanged and goes to no group: that is part 4, with the
owner.

## What is not met, first

 - **An expected result changed: the size ceilings of the native module**
   (`scripts/native-check.sh`, commit 4ea91e39): 3 832 764 to 4 227 932
   for the kernel image, 3 833 131 to 4 228 152 for the Sample's. The
   module's text grew by 9.8 percent (3 774 140 to 4 145 032 bytes), 3.2
   percent of it the classes and 6.6 the 70 tests, which that
   configuration lowers too. The ceilings are the measured text and 2
   percent, the script's rule; the final gate reads 4 159 332 and
   4 159 548. The script was outside the brief's three places; the
   agent said so.
 - **A kernel test's expected value changed**:
   `ReflectionTest>>testInstanceVariableNames` now names `#origin`, a
   new variable of `Exception`.
 - **Three rules of the model have no kernel test that forces their
   order**: no ask between register and start, the mark before the ask,
   the asks of one cancel whole. The model holds them and the code's
   form does (an exit block).
 - **A task that dies of a VM error is silent when nobody waits.** The
   VM prints no line for the death; it keeps the error for its host and
   counts it. `wait` and `value` find the death and cannot name its
   cause.
 - **`wait` and `run:` on the UI's event loop are not refused**, only
   `value` and `valueWithin:`. The three event-loop tests do something
   only where a shell runs (`mac-shell-tests`).
 - **A block of `run:` that handles the error `value` signalled and goes
   on gets the same error again from `run:`.** Not modelled.
 - **The brief was wrong three times.** A group must remember the group
   it was made in, not the task (a `run:` in the block of another, by a
   Process that is no task, has no task). A task's own `terminate` does
   not unwind as an ask does: it cuts an exit block that has begun, so
   `cancel` ends its sender with `terminateUnwinding`. And item 8
   expected a line of the VM's that does not exist.
 - **A fault that only a release build showed**, found by the agent's
   own second gate (`mac-shell-tests`): an ask could land at a task's
   first send, before its exit block was entered, and a task that was
   only cancelled counted as one that died, in 46 of 60 release runs.
   The Process now begins in `ensure:` itself, and the model has the
   step (`lastActComesFirst`).
 - The agent's two slips: one command wrote a small file under `/tmp`
   and removed it; one search of the session's output files read text
   of another agent's log, of which nothing was kept.

## What is built

`kernel/Processes/`: `TaskGroup` (`run:`, `run:within:`, `independent`,
`spawn:`, `cancel`, `wait`, `onError:do:`, `atMost:`, `promise`),
`Promise` (`value`, `valueWithin:`, `cancel`, `isResolved`,
`whenResolved:`, `whenBroken:`), `GroupTask` (what `spawn:` starts),
`SharedSignal` (a wait that any task's end wakes).
`kernel/Exceptions/`: `TaskCancelled`, `TimedOut`. 70 tests in
`kernel/Tests/TaskGroupTest`, two broken variants as classes beside it.
Rows `TASK-1` to `TASK-16` in `docs/INVARIANTS.md`. The module's page
has "As built (part 3)".

Changed in classes that were there, all outside the brief's list and
each needed by it:

 - `Exception`: a variable `origin`; `detached` (a copy to signal in
   another Process, with the task's frames as text); `reportUnhandled`.
 - `UnhandledError>>defaultAction` finds the task from the frames and
   tells its group; `DebugStop>>terminateReplyTo:session:` tells the
   group when a developer ends a stopped task. A Process that is no
   task pays one walk of its marked frames, on an error's path only.
 - `Delay`: `start:`, `stop`, `hasPassed`; `rearm` rounds up to a whole
   millisecond.
 - `Integer>>seconds` (a number of milliseconds).
 - `UIEventLoop class>>soon:` and `isActive`: a block handed to the loop
   from any Process, as an event of its own.

The model (e113b1dc, 061dfd9d): 38 configurations, the five claims hold;
`wait` is refused for the sender's own group, for every group around it,
and in the block of a group's `run:`. Two of the five cases that did not
hold now hold by refusal; three are kept as tests that do not hold.

## What the main session checked

 - Scope: 25 files; none under `Sources/`, `Tests/`, `lower/`, `apps/`,
   `tools/`, `types/`.
 - The agent's fast gate on 061dfd9d: 17 gates `rc=0`, `failed=0 2436s`.
   The hang of `twoProcessesMeetInC` did not come.
 - Both ceilings recomputed from the kept sizes.
 - The model's tests in a run of its own: `rc=0`, 32 tests; the six new
   configurations with the agent's state counts and no violations; each
   of the five new rules off breaks the claim its test names.
 - `TaskGroupTest` on an image it built from `kernel/` at 061dfd9d (226
   classes): 10 of 10 rounds in a debug build, 1 and 8 workers,
   interpreted and under the JIT; 30 of 30 in a release build, 1 to 12
   workers. 70 of 70 each.
 - The two variants each change one method, and their tests assert the
   wrong answer.
 - `BlockClosure`, `Process` and `ProcessorScheduler` are not in the
   diff.

Not checked by the main session: the 27 rules the agent took out by hand
on a copy; the 40 runs under the sanitizer (read from the kept file); a
development image's stop and `debug terminate`, `proceed` (read from the
kept run).

## Decided by the main session

 - **An error is told once**, as the model's second claim has it: an
   error that `run:` signals or that a block of `onError:do:` gets is
   not also logged. The brief's "logged and goes to the group" is read
   so. If nobody handles it where `run:` was sent, it is logged there,
   with the task's frames first.
 - **`wait` and `run:` on the UI's event loop become errors in a
   development image**, as `value` is (the owner's answer 10: waiting
   is allowed, not on the UI). Built with the next step on task groups.
 - **A line for a Process that dies of a VM error** is wanted. It is a
   change to the VM, so it is not part of this module; on the open list.
 - **A new concurrent suite runs in a release build before its gate.**
   A lesson (`docs/lessons/tests.md`).
 - `run:` signals the group's error even when its block handled the
   copy that `value` gave it: the group did fail. Stays, said in the
   class comment with the next step.

## With the owner

 - An unhandled error in a task stops the debugger in that task, also
   when the code around `run:` would have handled it (D2 as written).
   Recommended: keep, and look again after some use.
 - `10 seconds` is a plain number of milliseconds. Recommended: yes for
   now; a class for a length of time later.
 - The native module is a tenth larger with the kernel's tests lowered
   into it. Whether a Release app's module should hold the kernel's
   tests at all is older than this module and is not decided here.
