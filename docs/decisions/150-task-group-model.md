# 150. The task group's model: four claims hold with seventeen rules, and five things the brief had wrong or open

2026-12-26. Part 2 of `docs/modules/task-groups-kernel.md`: a model of
the group's protocol on `ModelKit`, by a build agent from 0e1b1618
(c64f66b4, d199a58b). The model: `models/Sources/TaskGroupModel/`; its
page: `docs/models/task-group.md`. Checked by the main session under a
rule written first (`~/kajo-scratch/task-groups/part2/verify-rule.txt`).
No file of the product changed and no expected result moved.

## What is not met, first

 - **Nothing says the Smalltalk will do what the model says.** No class
   exists yet. Part 3 owes that, and the rows of `docs/INVARIANTS.md`.
 - **Two things do not hold and are kept as tests of the model:**
    - `terminate` of the Process in `run:` cuts it off after about
      1000 ms, also in the wait of its own cancel. Tasks can be alive
      then and a recorded error can be lost.
    - Two handlers that both cancel their group can stop each other
      before the rest of either block runs. The study's sign-in example
      has this form.
 - **A failure does not stop the block of `run:`.** The kernel cannot
   end one block of a Process. A block that waits for something other
   than a promise of the group can hold `run:` for ever.
 - Not modelled: time limits, `atMost:`, `whenResolved:`,
   `whenBroken:`, D8, the debugger's stop, more than three tasks, more
   than two levels.
 - That an ask can land between a spawn's register and its start is
   from reading `Mutex>>critical:`, not from a run.

## What was found

The four claims (nothing outlives its group; an error reaches somebody
once; no deadlock; `run:` answers last) hold in 20 configurations of 26
to 171 203 states, with the brief's five rules and twelve more that the
model needed. Each rule has a broken variant that breaks a named claim.
The brief was wrong in two places: the first error is lost when `run:`
is left another way after a task failed, so the `ensure:` reports it;
and waiting for the tasks one after another misses a later task that
died of a VM error, so the wait wakes at any end.

## What was decided

In the brief, "Part 2 as checked": the block of `run:` is not stopped
and is told so in the class comment; a refused `spawn:` answers a
cancelled promise; `terminate`'s bound stays; and for the two handlers,
part 3 first models "a handler runs to its end, and a cancel sent by a
task of the group does not wait", and stops if that does not hold.

Part 3 owes the fast gate and the new tests 20 times plain and under
the sanitizer. The long gates come with `fork` as a spawn, if the owner
says yes to it (149).

## What the main session checked

 - Scope: six files, none under `kernel/`, `Sources/`, `Tests/` or
   `scripts/`; the brief only appended to.
 - The agent's fast gate on d199a58b: six gates `rc=0`, `failed=0
   1197s`. The two "known issues" of one test and the one margin line
   that does not parse are in the last gate before it too.
 - Its own run of the model's tests: `rc=0`, 21 tests; each of the
   brief's five rules off breaks the claim the agent names, with a
   trace; the traces of the five findings read.

## For the owner, to overturn if it reads wrong

 - Inside `run:`, wait for a task through its promise only.
 - `terminate` of a Process in `run:` can leave its tasks ending on
   their own after about a second.
