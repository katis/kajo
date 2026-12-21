# A resume list that classes can join

Briefed 2026-12-21 by the main session, on the owner's answer of the
same day ("Approach 1. sounds good, no 2.", decision 128), while the
owner was away. From a reader's 93 facts with a file and line for each
(`~/kajo-scratch/ffi/resume-list/facts.md`, read at e5082952). Not built.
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
