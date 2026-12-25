# 149. Task groups, part 1: no way for a Process to know its group meets the cost rule; groups that are handed over are built first

2026-12-26. Part 1 of `docs/modules/task-groups-kernel.md`: a build agent
counted, tried and measured from eb63988c and committed nothing. Its
files are in `~/kajo-scratch/task-groups/` (`part1.md`, `runs/`). The
main session checked it under a rule written first
(`~/kajo-scratch/task-groups/verify-rule.txt`).

## What is not met, first

 - **The rule for the cost is not met by any way**, so `fork` is not
   changed. The rule was written before the numbers: fork and its end at
   most 1.5 times today's, and finding the group at a depth of 100
   frames in at most 200 ns.
    - Walking the stack to the task's frame (way a): 332 to 339 ns at
      depth 100, and the whole `fork` 3.55 and 3.66 times today's with
      one worker.
    - A table from Process to task under a lock (way b): 5.88 and 7.49
      times with one worker, and it keeps a Process that ended without
      unwinding while its task holds it.
    - A variable of `Process` (way c) was not built. A read of one costs
      18 to 38 ns. It is a change to the VM and to the image format.
    - A promise and its registration alone, with the group in hand, cost
      2.67 and 3.07 times today's `fork` with one worker: 0.4
      microseconds become 1.2. So the bound on `fork` cannot be met by
      D1 as designed, whichever way finds the group.
    - With eight workers nothing shows: a fork and its end cost about
      10 microseconds either way, the price of handing a Process to
      another worker.
 - The numbers are of throwaway classes on a machine with a load average
   of 3 to 4, with no thermal reading.
 - Two changes to the benchmark came after smoke runs were seen and
   before the kept rows: the depth of the loops, and the control moved
   into a task like the ways (in the first Process each end of the only
   other Process woke the host, which made the control slower). Both
   are written down with their times. The second makes the control
   faster; it is the aligned comparison.
 - Way c's verdict is reckoned, not measured.

## What was decided

 - **The rule is not changed after the numbers.** Whether `fork` may
   cost three times today's with one worker is the owner's question
   (below). Until it is answered, `fork` stays as it is, and D1, the
   root group and "the current group" are not built.
 - **The module is cut in two.** Built now: a group that is handed to
   the code that uses it (`TaskGroup run:`, `independent`, `spawn:`, the
   promise, cancelling, limits, the errors). It needs no change to
   `fork`, to `Process` or to the VM, and whoever does not use it pays
   nothing. A group made by `run:` nests without knowing the current
   group: its block runs in the caller's Process and `run:` cancels the
   group in an `ensure:`.
 - From part 1's findings, each in the brief's "Part 1 as found": a task
   that has not had a turn reads a mark of its own; the group waits on
   the exit Semaphore and not through `awaitUnwinding` (which cuts off
   after about 1000 ms and does not wait for C); each waiter of a broken
   promise gets a copy of the exception; the unhandled error's path
   tells the task's group; a Process that dies of a VM error breaks its
   promise from the exit Semaphore.
 - The model comes first and fits `ModelKit`.

## What the main session checked

 - Tree clean, nothing committed, no process left.
 - The medians, computed again from the 120 kept processes' rows: equal
   to the agent's table to the nanosecond; 30 rows a cell; no failing
   cell's rows reach its bound.
 - Its own release build at eb63988c and five rounds, interpreted, one
   worker, the agent's classes unchanged: today's `fork` 381 ns, group in
   hand 1215 (3.19), way a whole 1404 (3.68), way b whole 2943 (7.72);
   finding the group by way a 121 and 336 ns; a variable 38 ns.
 - The kept runs behind what is built on: `fork` in the block of `run:`
   lands in the outer group; a task with no turn refuses the ask; two
   Processes signalling one exception fail; the table's entries stay.

Not checked: the count of 105 fork sites beyond two of them; the
unhandled error's path in a serving image; the saved and loaded image.

## Questions for the owner

1. **May every `fork` become owned at this cost?** With one worker a fork
   and its end go from 0.4 to about 1.2 microseconds; with eight nothing
   shows. Recommended: yes. Whatever is forked does more work than a
   microsecond, apps run on several workers, and without it the short
   word keeps starting work that nobody owns. The other answer keeps
   `fork` as it is and makes groups the thing to reach for.
2. If yes: a Process knows its group by a new variable of `Process` in
   the VM (18 to 38 ns to read; the image format moves again), not by
   walking the stack (120 to 340 ns, no VM change). Recommended: the
   variable.
3. D8 can never fire in the root group, which never ends: a broken
   promise of a plain `fork` that nobody asked would only be reported as
   an unhandled error. Recommended: accept that.

## Found beside it

 - `terminate` of a Process that is stopped in the debugger leaves its
   stop in `Debugger stops`; 32 of those and no error stops any more.
   So today, without groups.
 - A release image's line for an unhandled `MessageNotUnderstood` does
   not name the message.
 - A fork and its end cost about 25 times more with eight workers than
   with one (10 microseconds against 0.4). Not looked into.
