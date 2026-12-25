# 151. In the task group's model `cancel` never waits, and waiting is `wait`

2026-12-26. Two short runs of a build agent on the model
(`models/Sources/TaskGroupModel/`, `docs/models/task-group.md`), after
decision 150 left the case of two handlers that cancel open. The first
run stopped and committed nothing; the second is dc414220. Checked by
the main session under rules written first
(`~/kajo-scratch/task-groups/part3a/verify-rule.txt`, `part3b/`).

## What is not met, first

 - **The fast gate failed on dc414220: `swift-test` `rc=1`, `failed=1`.**
   One of its bundles hung in `ForeignAwayTests.twoProcessesMeetInC`,
   8 workers and 8 readers with the start's rule, the hang of decision
   142. The build agent ended that one process of its own run, so about
   95 compiler tests have no verdict on this commit. The commit changes
   only the models' package and a page, and nothing of it runs in that
   test. It was not pushed on that reasoning: the night of 2026-12-26
   runs this head whole, and the push waits for it.
 - New about that hang: its last line is "entering: the coordinator's
   spawn", and the same shape without the start's rule had just passed.
 - **The main session's first rule was wrong.** "A handler runs to its
   end, and a cancel sent by a task of the group does not wait"
   deadlocks when a handler cancels another group than its own (597
   states, a trace of 28 steps, seen in a run of the main session's own
   on a scratch copy).
 - **Five cases do not hold and are kept as tests of the model:**
   `terminate` cuts a Process in `run:` off (150); `cancel` then `wait`
   inside a handler can wait for ever; a task of an inner `run:` that
   waits for the outer group hangs; `wait` in the block of `run:` on its
   own group does not see a task that died of a VM error; a task of an
   independent group that dies of a VM error is reported by nobody when
   nobody waits.
 - Not modelled: a handler that signals an error, dies or waits for its
   own group; time limits, `atMost:`, D8.

## What was decided

 - `cancel` marks the group, marks and asks every task, and answers. It
   waits for nothing, whoever sends it.
 - `wait` answers when every task has ended. The exit of `run:` is
   `cancel` and then the wait.
 - A block given with `onError:do:` runs to its end, in the failing
   task, inside an exit block.
 - A task that cancels its own group ends in its `cancel`, outside a
   handler.
 - Chosen over the build agent's wider rule ("a cancel sent from inside
   any handler waits for nothing"), which also held in its probes:
   this one needs no knowledge of who sends a cancel, and a `cancel`
   sent on the UI's event loop cannot hold it.
 - For part 3, in the brief (items 6 to 9): `wait` is refused for the
   sender's own group, for every group it runs inside and in the block
   of the group's own `run:`, modelled before it is built.

## What the main session checked

 - The first run: tree clean, nothing committed; the deadlock in its
   own run of the patch on a scratch copy.
 - The second: four files, all of the model; its own run of the model's
   tests, `rc=0`, 29 tests; the five claims in the four configurations
   the brief named (1 197, 3 268, 232 and 61 052 states); each of six
   new rules off breaks a named claim.
 - The gate's failure, once, from the kept files. Not run again.

For a caller: after `cancel` nothing has ended yet, and `wait` is how
one knows.
