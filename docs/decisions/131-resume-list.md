# 131. The resume list: a class is told after its image restarts

2026-12-22. Module: `docs/modules/resume-list.md` (the brief, "As built"
and "The main session's check"). Built by a build agent from 3c52d94b
(commits fafa25a2, 65b8af31, da1d0afc, a57dd423, bdc5b76e, a644ecc6,
f90b5cee), verified by the main session with a reading, both tiers' logs
and programs of its own while the owner was away. Kernel and test code
only: no file under `Sources/`, `scripts/`, `tools/`, `types/`, `lower/`
or `apps/` changed.

The owner asked on 2026-12-21 how a restarted image can handle native
memory and chose the first of two ways: "Approach 1. sounds good, no 2."
(decision 128). This is that way: a class joins a list and is told after
each restart, so that it opens or allocates again what it owns outside
the heap. Nothing of C memory is saved.

## What is not met, first

- **A restarted image run by `kajo run` that calls C does not exit.**
  Found by the main session's own program, after both tiers had passed.
  It is older than this module (since decision 121): the same binary with
  the starting commit's kernel does the same. The work inside the image
  is right; the process then waits for ever. A small program split it:
  a restarted run that only saves ends; one that keeps an `ExternalBytes`
  from before ends; one that makes a new `ExternalBytes` after the
  restart never ends. The cause is read, not forced by a variant:
  `Headless.resume` ends when no Process is alive or when the VM is
  quiescent twice, `isQuiescent` asks for no pending root beyond the
  finalization Semaphore's, and each resolved C binding holds its method
  by a pending root for as long as its entry lives
  (`Sources/KajoVM/Foreign/ForeignCall.swift`, where the entry is made).
  A fresh `kajo run` ends by another rule and does not show it; the
  tests of this module use `ShellVM`, which does not end by quiescence.
  So the author's own example (allocate again in the hook) works in an
  app or a serving target and hangs at the end of a command-line run. A
  follow-up fixes it.
- **The count is not bumped on every way out.** The brief said the
  resume is counted whatever the members do. It is counted after an
  Error. A hook that terminates the resuming Process (or a termination
  that lands on it mid-list) leaves `resumeCount` where it was, and
  every Process in `waitUntilResumed:` then waits for good. Read in the
  code by the main session; its program's run with such a member printed
  nothing, which agrees and proves little, since that run would not have
  ended either way. The four kernel steps had the same exposure before
  the list. The follow-up puts the count and the wake in an `ensure:`.
- **Step 0's trial was taken back, and the smaller suite buys less than
  the main session told the owner.** `ExitTerminationTests` unserialized
  took 907 s by itself where it took 3896 s, but the compiler shard under
  the loaded sanitizer read 3838 s against 3896: the calling-C suites
  (`ForeignCSuites`, serialized because they share C globals) became the
  long chain as soon as the other one was freed. The clause asked for
  600 s less. By the owner's answer ("yes to smaller suite", decision
  130) the smaller size was built: the shard by hand 3429 s, and in the
  tier the sanitizer gate 5900 s against 6528 s. That is about 10
  minutes off a tier, not the 20 to 40 the main session had estimated.
- The trial's run is not clean: the agent edited kernel files while it
  ran, and two tests that read the kernel's sources failed on the edits.
  It was not run again, because the time clause reads no either way.
- Other saved Processes are not held back until the list was told (as
  briefed; the owner has not answered that question). A Process that
  must wait for the list waits in `Smalltalk waitUntilResumed:`.
- An image saved at a poll (`kajo run --snapshot-at`) runs no kernel
  code when it resumes: nobody is told, the count stays, and a Process
  in `waitUntilResumed:` waits for good there. As before the list.
- `Smalltalk leaveResumeList:` takes any member off, the kernel's four
  among them; a program that takes `Delay` off loses its timers after a
  restart. Not refused.
- Found by the agent, not this module's and not read further: a loop of
  `ProcessorScheduler yield` reached no slow poll in 20 s, so a save at
  a poll never came while a Process spun on yields.

## What was built

- `Smalltalk joinResumeList: aClass` adds a class once, at the end. It
  refuses, with an Error that says why, anything but a class, a removed
  class, Smalltalk itself, and a class that does not understand
  `resumeAfterSnapshot` on its class side.
- `Smalltalk leaveResumeList:`, `resumeList` (a copy), `resumeErrors`,
  `lastResumeError`.
- After a restart `Smalltalk resumeAfterSnapshot` tells each member in
  the order of joining, the kernel's four first (Delay, Ephemeron, View,
  UIEventLoop). The list is copied under `Smalltalk registry:` and the
  sends are made outside it. Each send is guarded: an Error is one
  Transcript line (`resume list: <Class>: <text>`), counted and kept,
  and the next member is told. A removed class is skipped, and
  `ClassBuilder remove:` takes it off the list.
- `Smalltalk waitUntilResumed: aCount` waits on a Semaphore that the
  resume signals after the list was told; no clock.
- The image build starts the list in `initializeKernel`, before the
  classes' own `initialize`, so a class joins in its class-side
  `initialize`.
- The author's page (`docs/modules/ffi-call.md`, "Across a restart")
  and `docs/modules/image-processes.md` point at the list.
- Step 0: `ExitTerminationTests` under a tier's sanitizer gate runs its
  two every-poll tests at every second poll and its nested-exit test
  with no second termination (two rows of `sizedTests`); the plain gates
  of every tier and the weekly run run it whole. No assertion and no
  bound changed.

## Tests

- The kernel: `ResumeListTest`, 11 tests (298 kernel tests, 287 before).
- `ResumeListRoundTripTests`, six round trips over the snapshot fixture:
  told after the restart and not before, in the order of joining after
  the four; a raising member is one line and the next is told; a removed
  class is not told; a class that joined in a resumed image is told once
  after the next save; a waiter sees the whole list told; an image saved
  at a poll tells nobody.
- `ResumeListForeignTests` (under `ForeignCSuites`): a class that owns an
  `ExternalBytes` allocates again in its hook, a waiter writes and reads
  the new memory, the old memory is a ForeignError and its finalizer
  frees nothing in C.
- Broken variants by hand, each failing a named test: no guard, no skip
  of a removed class, no leave in `remove:`, no refusals, a join that
  adds twice, waiters signalled before the members.

## The tiers (both on a644ecc6; f90b5cee after it changes the doc only)

- Swift: `check-tier done swift failed=0 7754s` (8385 s in decision
  130's). Every gate rc 0 and `leftover=0`. Shards in both test gates:
  767 tests (44 suites), 17, 2, 365 (78 suites; 358 before), 43. No
  sanitizer report, no issue, no margin THIN or PAST.
- Smalltalk: `check-tier done smalltalk failed=0 999s`, eight gates rc 0.
- `just native-cc` by hand: 3 773 632 text bytes on the kernel image and
  3 773 596 on the Sample's, under the ceilings; no ceiling moved.

## The main session's check (rule written before the agent started)

| | What | Reading |
|---|---|---|
| X1 | the diff touches no product directory | pass: 23 files, kernel, tests, fixtures, docs |
| X2 | the brief's tests, item by item | pass: every named round trip is there |
| X3 | the kernel code read whole | pass, with the count's way out above |
| X4 | a program of its own | results right in every run; the run that does not exit found |
| X5 | one broken variant run by the main session | pass: with no guard the run ends at the raising member, `Unhandled Error: verify raise` |
| X6 | both tiers' logs | pass, as above |
| X7 | `scripts/canonical-tonel.sh --check` | pass: nothing listed |
| X8 | the agent's runs by hand | read, not repeated |

X4, the program: a class that owns an `ExternalBytes` joins in its
class-side `initialize`; the image is saved while one Process waits on a
Semaphore, one loops using the memory it read before the save, and one
waits in `waitUntilResumed:`. Each saved image was started twice,
interpreted and under the hot JIT, and once with every verifier. In
every restarted run: the list told in order, the waiter ran after the
whole list and read 42 from the new memory, the Semaphore's waiter went
on, the loop's use of the old memory was a ForeignError and no crash,
`resumeCount` 1. With a raising member between two others: one line,
`resumeErrors` 1, the member after it told. None of these runs exited by
itself (first finding above); the first launches did not exit either,
which was the program's own fault (it left two Processes waiting).

## Decided by the main session (the owner may reverse each)

- Recorded as it reads. The smaller suite stays under a tier's sanitizer
  gate.
- The names as built: `joinResumeList:`, `leaveResumeList:`,
  `resumeList`, `resumeErrors`, `lastResumeError`, `waitUntilResumed:`.
- Smalltalk does not join its own list.
- A follow-up before part 4d, briefed at the end of the module's doc: a
  restarted `kajo run` that called C ends (a forcing test first); the
  count and the wake in an `ensure:`; and, under a clause, the calling-C
  suites in a test shard of their own, which loses no test and is the
  next lever on the sanitizer gate's time.
- The kernel's four may leave the list; not refused for now.

## For the owner (not blocking)

Still open from the brief: should other saved Processes be held back
until the list was told? Built: no, a Process that must wait says so
with `waitUntilResumed:`. Recommended: keep it so.

## Not verified

- The list in an app or on a device.
- More than one class that owns C memory; a class that joins live in a
  serving target.
- `KAJO_TEST_SIZE=full` under the sanitizer after the size change (read
  in the code; the weekly run of 2026-12-28 is its first run).
- The agent's sanitizer runs by hand and its broken variants but one
  (read, not repeated).
- The cause of the run that does not exit, by a variant.
