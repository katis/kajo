# A resume list that classes can join

Briefed 2026-12-21 by the main session, on the owner's answer of the
same day ("Approach 1. sounds good, no 2.", decision 128), while the
owner was away. From a reader's 93 facts with a file and line for each
(`~/kajo-scratch/ffi/resume-list/facts.md`, read at e5082952). Built
2026-12-22 ("As built", "The main session's check" and the follow-up's
brief at the end; `docs/decisions/131-resume-list.md`).
The owner was asked on 2026-12-21 whether other Processes should be held
back until the hooks have run and had not answered when this was
committed; the brief builds the recommended answer (no hold) and says
so in its open questions.

## What it is

An image that is saved and started again comes back in a new process.
The VM does not save what lived outside the heap: timers, native views,
C memory, files, sockets. Today the kernel repairs four such things
with a fixed list of four sends in `Smalltalk class>>resumeAfterSnapshot`
(Delay, Ephemeron, View, UIEventLoop), and no other class can be told.

This module makes that list one that classes join. A class that owns
something the VM does not save joins the list and is sent
`resumeAfterSnapshot` after a restart, so that it opens or allocates
again what it needs. The first use is native memory: a class that keeps
an `ExternalBytes` allocates a new one in its hook.

Nothing of C memory is saved (the owner: "no 2"). An address of the old
launch stays what it is today, a `ForeignError` when used.

## What is known (the facts file; the number is the fact's)

- The hook runs in the Process that sent `Smalltalk snapshot:`, after
  the primitive answered true in the resumed image (1, 5, 6). The other
  saved Processes are ready in their queues as they were saved and
  nothing holds them back: with several workers they run beside the
  hook, and a ready Process of a higher priority runs before it (8 to
  10). The finalization Process can run finalizers before the hook
  (11).
- A save at a poll (`kajo run --snapshot-at`, the tests' way in) runs
  no kernel code on resume, so no hook (19).
- No step is guarded: a step that raises ends the saver's Process (or
  stops it for the debugger), the later steps do not run and
  `resumeCount` is not bumped (22, 41). The one reader of `resumeCount`
  is a test that waits for it (23).
- None of the four steps reads another's state (40).
- The image build runs each class's class-side `initialize`,
  superclasses first, packages given with `--with` included (26, 27);
  a class defined live is sent no `initialize` (30).
- A removed class stays in the VM as `AnObsolete<Name>`; a collection
  that names it is no reason to refuse the removal (51).
- A handled error opens no debugger stop (58). `Transcript showLine:`
  writes one line (57).
- A kernel SUnit test cannot resume an image in its own run; the round
  trips are Swift tests over the fixture
  `Tests/KajoCompilerTests/Fixtures/snapshot/` (68, 69).
- Before a save there is one fixed send, `Delay prepareSnapshot` (42,
  43).

## Starting positions (say where one was wrong)

1. The list is an `OrderedCollection` of classes in a class-instance
   variable of `Smalltalk`, read and changed under `Smalltalk registry:`.
   `Smalltalk initializeKernel` sets it to the four in today's order
   before it runs the classes' `initialize` methods, so a class of the
   kernel or of a package joins in its own class-side `initialize`.
2. `Smalltalk joinResumeList: aClass` adds a class once (a second join
   changes nothing and keeps its place) and refuses, with an Error that
   says why, a class that does not understand `resumeAfterSnapshot` on
   its class side and an obsolete class. `Smalltalk leaveResumeList:`
   removes one. `Smalltalk resumeList` answers a copy.
3. `resumeAfterSnapshot` copies the list under the lock and sends
   outside it, in the order of joining. Each send is guarded: an Error
   is one Transcript line with the class and the error's text, a count
   (`Smalltalk resumeErrors`) and the last one kept as text
   (`Smalltalk lastResumeError`); the next member is told. An obsolete
   member is skipped. `resumeCount` is bumped whatever the members did.
4. `ClassBuilder remove:` takes a removed class off the list.
5. Other saved Processes are not held back. The guarantee the plan's
   row named ("saved Processes do not run ahead of the hooks") is not
   in this module: holding them is the VM's scheduler (a core change
   with a protocol of its own), and a hold deadlocks when a hook needs
   a lock that a held Process was saved inside. What a program has
   instead is what the kernel's own four have: a Process that must not
   run before the hooks waits for `Smalltalk resumeCount` to move, and
   this module gives that wait a name (`Smalltalk waitUntilResumed:`
   with the count read before the save, or the form the agent finds
   cleaner), with a test.
6. No before-save side. `Delay prepareSnapshot` stays the one fixed
   send.
7. The kernel's Foreign classes do not join: a stale address stays an
   error. The example and the test are a class of the tests' fixture
   that owns an `ExternalBytes` and allocates again in its hook.

## Parts, in order

0. A leftover of decision 130, which owes the same tier: the suite
   `ExitTerminationTests` runs its 23 cases one at a time
   (the `.serialized` trait, since 09abb123, with no reason written), and
   under the sanitizer their bodies add to 3405 to 3862 s, which is the
   length of the compiler shard and so of a tier's `tsan-load`. Each case
   makes its own image and VM and drives it from the test's own thread.
   Read first what the cases share (a global, a file, the process's
   queues); if nothing, take `.serialized` off and run the compiler shard
   once under the sanitizer beside twelve loops by hand, as decision 130's
   run was (`~/kajo-scratch/thin-tests-1221/followup/part3/run-shard.sh`,
   3896 s there). The clause, written here before any number: the change
   is kept if that run passes every test with no sanitizer report, takes
   at least 600 s less than 3896 s, and has no margin at 0.8 of its bound
   that the run at 3896 s did not have; otherwise it is taken back and the
   record says what the run read. No assertion, size or bound of the
   suite changes either way.
1. The list, the join and the leave, the guarded run, the counts, the
   removal. Kernel tests of the engine on probe classes that do not run
   the kernel's four (the run takes the members as an argument, so a
   test never detaches the views of the image it runs in).
2. The round trips, as Swift tests over the snapshot fixture: a joined
   class is told after a restart and not before; members are told in
   the order of joining after the four; a member that raises is one
   line, the next is told and `resumeCount` moves; a removed class is
   not told; a class that joined in a resumed image is told once after
   the next save; an image saved at a poll tells nobody (as today,
   asserted); every existing scenario still passes.
3. The same with calling C (the Mac): a fixture class that owns an
   `ExternalBytes` allocates again in its hook; a Process that waited
   for the resume reads and writes the new memory; the old address is
   still a `ForeignError`; C's free count does not move for the old
   memory.
4. The docs: a module doc with "As built"; the page of
   `docs/modules/image-processes.md` that names the two steps gets a
   pointer; the author's page (`docs/modules/ffi-call.md` or where the
   calling-C guide is) gets the pattern in ten lines: own native
   memory, join, allocate again.

## Tests

The list above, each with what fails without the rule: the guard (a
raising member ends the run on the starting shape), the obsolete skip
and the removal (a removed class is sent a message), the join's
refusals, the count bumped after a raise. A broken variant by hand is
enough where a seam would be needed.

## The bar

- Every kernel test, tools test and existing snapshot scenario passes;
  `scripts/canonical-tonel.sh --check` reads the kernel as the image
  writes it.
- No file under `Sources/` changes. If the hold of step 5 turns out to
  be needed for a test to be honest, stop and hand back.
- A diff under `kernel/` and `Tests/` owes the Swift tier; the
  Smalltalk tier's own gates that the Swift tier lacks (`build-image`,
  `dev-image`, `tools-test`, `compiler-tests`, `golden`,
  `mac-shell-tests`) are run through `just check --tier smalltalk` as
  well, both on the final commit.
- What counts the kernel is read before the tier: `just native-cc` by
  hand for the size ceilings (a ceiling that must move moves in the
  same commit with its reason, and the gates that script owes run), the
  types package's asserted test count, the build's warnings (a new
  pragma needs a consumer).
- The kernel's test count and the new tests' own times are said.

## Not in this module

- Holding other Processes until the hooks ran (a core module with a
  model, if the owner wants it).
- Saved contents of C memory (the owner: no).
- A before-save list.
- Repairs nobody has asked for: the event loop's timers after a resume,
  the protocol server, the tools' client.
- A hook for a save at a poll.

## Deliverables

`docs/modules/resume-list.md` with "As built", what is not met first;
the kernel changes in canonical Tonel; the tests; the two tiers'
`gates.log`; one run of each by-hand variant quoted.

## Open questions (build the recommended option)

1. The names: `Smalltalk joinResumeList:`, `leaveResumeList:`,
   `resumeList`, and the member's `resumeAfterSnapshot`. Recommended as
   written; the member's selector is the one the four already have.
2. Other Processes are not held back (starting position 5).
   Recommended: not in this module; said plainly in the author's page.
3. No before-save side. Recommended: none until a class needs one.
4. A member that raises is logged and counted and never stops for the
   debugger. Recommended: so, because a stop there would leave the
   image half repaired with nobody connected yet.

## As built

Built 2026-12-21 and 22 by a build agent from 3c52d94b. Kernel
Smalltalk, test code and docs; no file under `Sources/`, `scripts/`,
`tools/`, `types/`, `lower/` or `apps/` changed. Work files are in
`~/kajo-scratch/ffi/resume-list/build/`.

### What is not met, said first

- Step 0's trial (the suite unserialized) was taken back by its clause:
  the compiler shard under the loaded sanitizer read 3838 s against
  3896, where the clause asked at least 600 s less. The suite itself took
  907 s side by side against 3896 s serialized, but the shard's length is
  `ForeignCSuites`' (3838 s in that run, 3566 s in decision 130's), so
  the shard did not get shorter. That run was also read with this
  module's kernel files being edited under it: two tests that read the
  kernel's sources at run time failed on the edits
  (`theKernelWrittenOutIsTheKernelByteForByte`,
  `theBuildIsDeterministicBeforeInitialization`), and it is not a clean
  run of the trial; it was not run again, because the time clause reads
  no whatever those two read. By the owner's answer of 2026-12-21 ("yes
  to smaller suite", relayed by the main session) the smaller size was
  built instead (below). The shard then read 3429 s, still bound by
  `ForeignCSuites` (3429 s); `ExitTerminationTests` alone 2294 s.
- No hold of other saved Processes (starting position 5, as briefed): a
  Process that must not run before the list was told waits in
  `Smalltalk waitUntilResumed:`; nothing else waits for it.
- A loop of `ProcessorScheduler yield` reached no slow poll in 20 s
  (`slowPolls` 0), so a save at a poll never came while the scenario's
  Process spun on yields; the scenario spins without a yield. Found, not
  this module's, not read further.

### Step 0: ExitTerminationTests

What the cases share was read first: each builds its own Image and VM
from `exitsImage` (a global made once) and drives it from its own thread;
no other global, file or queue. The trial (fafa25a2, `.serialized` off)
under the clause: compiler shard under the sanitizer beside twelve loops,
`build/part0/trial-unserialized.tsan-load.compiler.txt`: 358 tests, 4
issues (the two tests above, from the edits), 0 sanitizer reports, no
margin at 0.8 of its bound, 3838 s. Taken back (65b8af31).

The smaller size (65b8af31), under a tier's sanitizer gate only (the
size `tier` and `compilerTestsUnderThreadSanitizer`): the two every-poll
tests terminate at every second poll (k odd), the nested-exit test runs
with `second` 0 only. Rows `ExitTerminationTests.everyPoll` and
`ExitTerminationTests.nestedSecond` of `sizedTests`; every case prints
`exit-size test= size= sanitizer= pollStep= seconds=`. No assertion or
bound changed. A plain run after (`build/part0/plain-after.txt`, 70 s)
prints the same 23 `exit-every-poll`, `exit-twice` and `exit-nested`
lines, polls landed included, as the plain `swift-test` of decision
130's tier (`~/kajo-scratch/thin-tests-1221/followup/check/bundles/swift-test.compiler.txt`):
`diff` of the sorted lines is empty. The compiler shard under the loaded
sanitizer by hand, as the trial's (`build/part0/smaller/`): 365 tests in
78 suites passed, 0 sanitizer reports, no margin at 0.8, 3429 s against
3896; `ExitTerminationTests` 2294 s serialized.

### Part 1: the list (da1d0afc)

`Smalltalk class`, category `#snapshots`, four class-instance variables
(`resumeList`, `resumeErrors`, `lastResumeError`, `resumeWaiters`):

- `joinResumeList: aClass` adds once at the end (a second join keeps the
  place) under `Smalltalk registry:`; refuses with an Error that says
  why: anything but a class ("the resume list takes a class, not ..."),
  a removed class ("takes no removed class"), Smalltalk itself ("runs
  the resume list and does not join it": its own hook would run the
  list again) and a class that does not understand
  `resumeAfterSnapshot` on its class side.
- `leaveResumeList: aClass`, `resumeList` (an Array, a copy),
  `resumeErrors`, `lastResumeError` (`'<Class>: <message>'`).
- `resumeMembers: aCollection` is the engine: each class in order,
  `isObsolete` skipped, each send in `on: Error do:`; an Error is one
  Transcript line `resume list: <Class>: <message>`, counted and kept,
  never a stop for the debugger. Answers how many raised.
- `resumeAfterSnapshot` copies the list under the lock, runs the engine
  outside it, then under the lock bumps `resumeCount` (whatever the
  members did) and takes the waiters, and signals them.
- `waitUntilResumed: aCount` (the brief's name) answers when
  `resumeCount` is above aCount, else waits on a Semaphore of its own
  that the resume signals; no clock.
- `initializeResumeList` (the kernel's four, Delay, Ephemeron, View,
  UIEventLoop) runs first in `initializeKernel`; `resumeListMembers`
  makes it too when an image was built with `--no-init`.
- `ClassBuilder class >> remove:` sends `Smalltalk leaveResumeList:`
  after the class is removed.

Kernel tests: `ResumeListTest` (11) on `ResumeListProbe`,
`ResumeListProbeA`, `ResumeListProbeB` and `ResumeListRaiser` in
`kernel/Tests/`, each 8 to 154 ms in a debug build
(`build/part1/resume-tests.txt`). The kernel's tests: 298 (287 before),
all passed (`build/part1/kernel-tests.txt`, debug, 395 s).
`scripts/canonical-tonel.sh --check` lists nothing.

Broken variants by hand (a copy of `kernel/` edited and built in
`build/part1/broken/`), each failing its test:

| variant | test that fails |
|---|---|
| no guard in `resumeMembers:` | `testARaisingMemberIsCountedAndTheNextIsTold` (errored) |
| no obsolete skip | `testAnObsoleteMemberIsSkipped` |
| no leave in `remove:` | `testARemovedClassLeavesTheList` |
| no obsolete refusal in the join | `testARemovedClassIsRefused` |
| no `respondsTo:` refusal | `testTheJoinRefusesWithItsReason` (errored) |
| a join that adds twice | `testAJoinAddsAClassOnceAtTheEnd`, `testALeaveRemovesAClassAndAnAbsentOneIsNothing` |

### Parts 2 and 3: the round trips (a57dd423)

`Tests/KajoCompilerTests/ResumeListRoundTripTests.swift` over the
snapshot fixture's new classes (`ResumeScenarios`, `ResumeMember` and
its subclasses A, B, C, Init (joins in its own class-side `initialize`,
which the image build runs), FirstTold, Raiser, Slow, and
`ResumeNativeBuffer`). Each resumed image is read after a Process in
`Smalltalk waitUntilResumed:` ended (a failure prints `resumeCount`,
`resumeErrors` and the transcript); the waits are `drive` bounds with
margins `resumeList.*`.

- `aJoinedClassIsToldAfterARestartInTheOrderOfJoining`: nothing told in
  the run that saved; resumed: Init, C, FirstTold, B; the four first;
  the Delay step had re-armed the pending Delay when FirstTold was told;
  `resumeCount` 1, `resumeErrors` 0.
- `aMemberThatRaisesIsOneLineAndTheNextIsTold`: Init, Raiser, A told;
  counts 1 and 1; one Transcript line
  `resume list: ResumeMemberRaiser: raised on resume`.
- `aRemovedClassIsNotTold`: a class defined live, joined and removed
  before the save is not told and no error is counted.
- `aClassThatJoinedInAResumedImageIsToldOnceAfterTheNextSave`.
- `aProcessThatWaitsForTheResumeSeesTheListTold`: a waiter at priority
  2 reads the log after `ResumeMemberSlow`, which yields 200 times first.
- `anImageSavedAtAPollTellsNobody` (a plain VM with `snapshotAtPoll`
  50): ResumeMemberA had joined, nobody told, `resumeCount` 0.
- Part 3, in `ForeignCSuites`: `ResumeListForeignTests.aClassThatOwnsCMemoryAllocatesAgainInItsHook`:
  `ResumeNativeBuffer` owns an `ExternalBytes` and allocates a new one in
  its hook; a Process that waited for the resume writes 42 and reads it
  back from the new memory; the old one is a ForeignError; dropping it
  runs its finalizer and C's free count does not move.

Bodies 2.4 to 3.8 s each in a debug build, three runs
(`build/part2/final-1.txt` to `-3.txt`); under the loaded sanitizer 9 to
83 s (`build/part0/smaller/`). The existing snapshot scenarios, the
shell's resume test, the saved-ExternalBytes test, the Tonel round trip
and the size table pass (`build/part2/existing.txt`).

Broken variants by hand (the kernel files edited in the working tree,
`swift test`, then restored from HEAD; `build/part2/broken/`):

| variant | what failed |
|---|---|
| no guard | the raise test: `resumeCount` stays 0, A not told, no line |
| the waiters signalled before the members | the waiter test (`seen=''`) and the C test (the waiter used the old memory: result nil) |
| no leave in `remove:` and no obsolete skip | the removed test: `resumeErrors` 1, list size 7 |

### Part 4: the docs (bdc5b76e)

`docs/modules/image-processes.md` points at the list where it names the
steps; `docs/modules/ffi-call.md`'s author's page has "Across a
restart": own the memory, join, allocate again, and wait with
`waitUntilResumed:`.

### Counts read before the tiers

`just native-cc` by hand (`build/runs/native-cc.txt`, rc 0): the
product module's text 3 773 632 bytes on the kernel image and 3 773 596
on the Sample's, under the ceilings 3 832 764 and 3 833 131 (no ceiling
moved). The types package's asserted count (36) and the no-warning build
of kernel, tools and types pass (`TypeCheckerTests`,
`build/runs/types-kernel.txt`); the kernel's image build prints no
warning. No Swift file under `Sources/` changed, so `just ios-check`
and `just apps` were not run by hand.

### The tiers

Both on a644ecc6 (this doc's first "As built" commit; the commit after
it changes this section only), started detached one after the other
(`build/tiers.sh`):

- `just check` (the Swift tier), `build/check/gates.log`: `check-tier
  done swift failed=0 7754s` (8385 s in decision 130's tier); `tsan-load`
  5900 s (6528), its compiler shard 365 tests in 5156 s (358 in 5770),
  0 sanitizer reports; `swift-test` 789 s. No margin THIN or PAST
  (`build/check/margins.md`).
- `just check --tier smalltalk`, `build/check-smalltalk/gates.log`:
  `check-tier done smalltalk failed=0 999s`, its eight gates `rc=0`.

### Names chosen

The brief's own: `joinResumeList:`, `leaveResumeList:`, `resumeList`,
`resumeErrors`, `lastResumeError`, `waitUntilResumed:`, the members'
`resumeAfterSnapshot`. Added: `resumeMembers:` (the engine) and
`initializeResumeList`.

### Deviations

- Smalltalk refuses to join its own list (not in the brief: its
  `resumeAfterSnapshot` runs the list).
- The poll scenario spins without a yield (above).

## The main session's check

Under a rule written before the agent started
(`~/kajo-scratch/ffi/resume-list/verify/rule.txt`, X1 to X8). The
record is `docs/decisions/131-resume-list.md`.

- X1, the diff: 23 files, all kernel, tests, fixtures and docs. Pass.
- X2, the brief's tests item by item: each named round trip exists and
  asserts what the brief names. Pass.
- X3, the kernel code read whole: the list is read and changed under
  `Smalltalk registry:` (a Mutex the same Process may enter again) and
  the sends are made outside it; the wait registers and reads the count
  under the same lock, so no wake is lost. Not met by the letter: the
  count is bumped after an Error, not after a termination of the
  resuming Process (below).
- X4, a program of the main session's own, written from the author's
  page (`verify/prog/src/`, `verify/x4.sh`, `verify/out/x4-log.txt`):
  the results were right in every restarted run, interpreted, under the
  hot JIT and with every verifier, with and without a raising member.
  No restarted run exited by itself.
- X5, one broken variant by the main session (the guard removed): the
  run ends at the raising member with `Unhandled Error: verify raise`
  (`verify/out/broken/`). Pass.
- X6, both tiers on a644ecc6: `failed=0` in 7754 s and in 999 s; the
  kernel's 298 tests, the compiler shard's 365; no sanitizer report.
- X7, `scripts/canonical-tonel.sh --check`: nothing listed. Pass.
- X8, the agent's sanitizer runs by hand and its other broken variants:
  read, not repeated.

What X4 found, split by a second small program (`verify/diag/src/`,
`verify/diag.sh`, `verify/out/diag-head/log.txt` and
`diag-startkernel/log.txt`): a restarted `kajo run` ends when the image
only saved, when a Process waited across the save in any of three ways,
and when an `ExternalBytes` was kept from before; it does not end when
the restarted image makes a new `ExternalBytes`. The same binary with
the starting commit's kernel does the same, so it is older than the
list. Read as the cause: `Headless.resume` ends on `isQuiescent`, which
allows one pending root (the finalization Semaphore's), and a resolved
C binding holds its method by a pending root for its entry's life.

## The follow-up: a restarted run that called C ends

Briefed by the main session on 2026-12-22, from the check above.

**What.** Three small things.

1. A restarted image run by `kajo run` that called C ends when its work
   is done. Facts: `Headless.resume` (`Sources/KajoVM/Headless.swift`)
   loops until no Process is alive or `vm.isQuiescent` read true twice;
   `isQuiescent` (`Sources/KajoVM/Workers/VM.swift`) answers false while
   the pending roots are more than the finalization Semaphore's one;
   `foreignResolve` takes a pending root for the binding's method
   (`registerPending`, `Sources/KajoVM/Foreign/ForeignCall.swift`) and
   the entry keeps it while it is in the table. Starting position: the
   quiescence rule does not count the roots the calling-C table holds,
   as it already adds the span slots held; the roots themselves stay.
   Before the fix: list every reader of `isQuiescent` and of
   `pendingRootCount`, and say for each what it should read.
2. `Smalltalk resumeAfterSnapshot` counts the resume and wakes the
   waiters in an `ensure:`, so a hook that terminates the resuming
   Process, or a termination that lands on it, still lets the waiters go
   on. The members after that point are not told; the method's comment
   and the author's page say so.
3. Under a clause: `ForeignCSuites` in a test shard of its own
   (`scripts/test-bundles.sh`), which loses no test. The compiler shard
   under the sanitizer is as long as that suite (5156 s in decision
   131's tier), and the suite's own bodies are about half its span: the
   rest is its tests waiting for a thread of a pool they share with 300
   other tests.

**Tests.**

- A forcing test for 1, first, failing on the start: the `kajo` beside
  the test bundle runs a fixture image that owns an `ExternalBytes` and
  saves into a directory of the test; the saved image is started again
  and must exit with status 0 inside a bound, its line printed, with the
  hook's new memory written and read. On the start it runs into the
  bound. Interpreted and under the hot JIT.
- For 1 also: a restarted run with a Process left waiting on a Semaphore
  for good still ends and says `leftWaiting=`, as it does today.
- For 2: a round trip with a member that terminates the active Process:
  `resumeCount` is 1, a waiter goes on, the member after it is not told,
  no error is counted. On the start the waiter never goes on.
- The tests name what they print; each wait is on the thing itself.

**The clause for 3**, written here before any run: the shard layout is
kept only if `tsan-load` through `scripts/test-bundles.sh` by hand,
beside twelve loops, passes every test with no sanitizer report and no
new margin at 0.8, takes at least 600 s less than 5900 s, and the plain
`swift-test` by hand takes no more than 60 s over 789 s. Otherwise it is
taken back by an edit and said. A change to `scripts/test-bundles.sh`
owes `check-tier-test`.

**Bar.** No assertion of an existing test changes. The tier the tool
names, on the final code commit, through `just check`, started
detached; `just check --tier smalltalk` as well if the tool's tier does
not run the kernel's tests in the release build's layout. If a core
file changes (`Workers/VM.swift` is one), the disassembly diff of the
hot path's objects is run on the final code commit and `interpret` is
the same.

**Not in it.** A hold of other saved Processes. Refusing the kernel's
four a leave. The yield loop that reaches no slow poll.
