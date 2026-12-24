# 141. Calling C from apps, part 3, step 0: the switches lie last; a resumed image answers nothing old

2026-12-24. Module: `docs/modules/ffi-apps.md` ("Part 3, step 0" and "As
built, part 3, step 0"); `docs/modules/development-protocol.md`. Built by
a build agent from e5a0efdd (a63f3104 the switches, dfdf3359 the resumed
image, 29b5c0f7 the docs), verified by the main session under a rule
written first (`~/kajo-scratch/ffi/apps/part3-step0/verify/rule.txt`).
Both items were decided, not done, since decision 134.

## What is not met, first

 - **The protocol gates read `failed=2`, not 0.**
   - `soak` gave one wrong answer:
     `randomProgramsAgreeWithTheirModel(exhaustedReserveOffload)`,
     interpreted, seed 489: the root's `doesNotUnderstand #+`, nil where
     the model says 92194. The program calls no C and has no shell.
     Counted under a rule written first: 0 of 60 runs of the
     configuration and 0 of 6 whole soaks, on this code and on the start
     alike. Seen once, not reproduced, cause not known. The soak is not
     called passed. Its hunt is the next job
     (`docs/modules/soak-wrong-answer.md`).
   - `seeded` ran no test: `script` refuses a standard input that is a
     socket, as a background shell's is. Run again with `< /dev/null`:
     17 tests, `rc=0`.
 - The step was pushed all the same, by the rule's clause written before
   the reading: the failing program runs none of the changed code, and
   no arm of the count shows a hit.
 - 0b is not the fault behind the missing reply to `session.open` (102,
   114, 136): 102's test saves no image, and in 114's and 136's nothing
   served at the save. That line stays open.
 - Expected results changed: none. No kernel checksum moved.
 - An image of this kernel needs this VM (an older VM refuses primitive
   160's argument and serves nothing). An older image in this VM serves
   as before, without the new rule.
 - Read, not tested: a protocol server stopped and started again in one
   running app numbers its connections from 1 under the same
   registration, so an old request could answer a new client there.
 - Not verified: a device; a resumed image in an app; the `run:` check
   for a request forked and not yet started has no forcing test; Linux
   beyond the fast gate's pieces.

## What was decided

 - **0a.** `switches` is the last stored field of `ForeignState` and of
   `ForeignConfig`; a new switch goes after the last one. No field a call
   loads moves when a switch is added (FFI-31,
   `ForeignStateLayoutTests`). Not chosen: a reference, which costs a
   load at each read on the call's path.
 - **0b.** A resumed image keeps nothing of the old serving. Its hook
   ends the old protocol Process, registers a new Semaphore with the new
   host, starts a new protocol Process, and then terminates the request
   Processes the image was saved with: they unwind and answer nobody.
   The request that saved the image goes on and answers nobody; one
   stopped for the debugger keeps its stop (DEV-14).
 - A reply and a request carry the Semaphore of the serving they came
   under. Primitive 161 sends a reply on, and primitive 160 gives a
   request out, only for the Semaphore registered with the host now
   (DEV-13; broken variant `ShellBridge.anyRegistrationPasses`). The
   kernel alone cannot close the time between the resume and the hook:
   only the host knows that nothing is registered yet.
 - `start` and the hook both run under `Smalltalk registry:`, so a start
   beside the hook finds the old serving or the new one.
 - A reply is taken only once its result is written, so a request ended
   while writing still gets an error reply.
 - A release image is not changed.

## What was measured

 - 0a, under a rule written before the numbers, the start built twice as
   the control: instructions a call are equal (for example `labs`
   interpreted 1104.39, 1104.40 and 1104.40 on the head); time on the
   head is 0.1 to 1.6 percent over in all twelve rows, inside the bound
   of 3 percent. The main loop lies at 56 mod 64 against 28; no second
   layout was run.
 - The fast gate on dfdf3359: `failed=0` in 2046 s, 14 gates.
   `tsan-load` `rc=0` in 7113 s with no report; `model-check` `rc=0`.
 - The 11 new tests, each alone: 20 of 20 plain and 20 of 20 under the
   sanitizer.
 - Before the fixes: the three layout tests fail on the old order; four
   of the six resumed-image tests fail on a63f3104.
 - The main session: none of `lower/`, `models/`, `scripts/` in the
   diff; the 11 tests 3 of 3; a switch planted after the first one fails
   the layout check and names the places; with every registration
   passing, `anOldRequestsReplyBeforeTheHookReachesNoNewClient` fails;
   the gate lines and the count read from their files. A switch planted
   after the last one a call reads and before `awaySeam` passes: the
   check holds what the rule says, not the comment's "last".
