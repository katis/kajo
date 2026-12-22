# Calling C, part 4d: calls on the main thread

## Status

Briefed 2026-12-22 by the main session, after the resume list's follow-up
(decision 132), while the owner was away. Not built.

## What it is

Some C libraries must be called on the process's main thread (AppKit,
UIKit, most of Apple's frameworks, window and input libraries). A binding
says so with one more pragma, `<mainThread>`, and the VM makes that call on
the thread that runs the main worker, wherever the sender ran. The sender
goes back to where it was afterwards.

That makes a main worker in C an everyday thing, and the facts say it is
untested and unbounded today. So the part has two halves, in this order:

1. **The main worker in C, as it is today**: tests first, then the fixes
   they ask for.
2. **`<mainThread>`**: the pragma through both compilers, the hop to the
   main worker before the call, and the way back after it.

Nothing here lets an app call C; that is the next part. In this part the
hosts that have both C and a main worker that somebody turns are a serving
`kajo` started with `--foreign on` and the tests.

## What is known (the facts file, read at e02a2571)

`~/kajo-scratch/ffi/part4d/facts.md`, 158 numbered facts with a file and
line each, by a read-only reader. The ones this part stands on:

- **A C call made by a Process on worker 0 is not refused, not replaced
  and not bounded** (51, 61 to 65, 70). Nothing on a call's path reads
  `Worker.isMain`. Worker 0 goes away as any worker does; the run slots
  and the watcher leave it out, so nothing runs the main-affine Processes
  meanwhile; after the call nothing compares the clock with the turn's
  deadline, where primitive 150 does; `VM.shutdown` handles calls left in
  C only for workers with a thread of their own, and worker 0 has none.
- **No test sends a binding from a main-affine Process** (140), and no
  model configuration has the flipping worker make the call (157, 158).
  Part 3's record states the case in prose only.
- **"The main thread" is each host's convention** (5, 11 to 18). Nothing
  checks which thread turns worker 0. An app turns it on the main actor; a
  serving `kajo` on the process's main thread, in a semaphore loop with no
  run loop; the tests from a thread of their own; `kajo test` and a fresh
  `kajo run` never turn it. `ThisThread.isMain` exists in the platform
  module and has one reader, a log.
- **The hop exists** (24 to 26, 34, 35). Primitives 29 and 150 call
  `requeueCurrent` with the pc rewound by the send's length and the
  affinity set to main; the send is made again on worker 0. Their rule:
  "A primitive that can hop has no side effect before its affinity
  check". Primitive 150 never sets the affinity back. Primitive 32
  (`detachFromMain`) requeues with the affinity "any" and a result.
- **With no shell a view call fails before it hops** (33, 41, 43), "so
  headless code never waits for a main thread no one turns". A `ShellVM`
  sets the hook `wakeMain`; a plain `VM` (`kajo run`, `kajo test`) has
  none.
- **A binding's form passes through** (80 to 91): `foreignForm` in both
  compilers, which keep any other pragma as written; the VM's
  `foreignBinding`, which reads the pragmas at the resolution and refuses
  `<errno>` there when the engine cannot keep it; `Foreign
  class>>consumesPragmas`; the compilers' corpus and the fuzzer's seeds.
  The types package reads a binding by its primitive and the Tonel
  readers name no pragma.
- **The tests can stand on what exists** (136 to 149). `foreignShell`
  makes a `ShellVM` with the engine, the tests' C library and a
  `TestShell`, whose turns the test's thread drives; a `ShellRuntime` on
  the main actor takes the caller's options, so a test can hand it the
  engine and have worker 0 turned on the real main thread; no C test
  function reports its thread; `pthread_main_np` is itself a C function
  of the Mac's C library.
- **"No host has both C and a main run loop" was wrong for the tests**
  (121). The sentence stands in `docs/modules/ffi-views-errno.md`,
  `AGENTS.md` and `docs/PLAN.md`; the record of this part corrects it.

The main session read primitives 29, 32 and 150, the Process record and
the readers of `isMain` again and found them as the reader says.

## Starting positions (say where one was wrong)

1. **The pragma is `<mainThread>`**, unary, beside `<cfunction:>`,
   `<length:of:>` and `<errno>`, under the same rule in both compilers:
   refused outside a binding, with an argument, or twice.
2. **Where the call is made**: on the thread that is turning the main
   worker, inside its turn. A Process that is not on worker 0 hops there
   as primitive 150 does, before anything of the call has an effect (no
   use counted, no root taken, no buffer held, no count bumped), and the
   send is made again.
3. **The way back**: a Process that hopped for the call is "any" again
   when the call is over, by a requeue with the answer as primitive 32
   does. A Process that was main-affine already stays so. The fact "this
   Process hopped for a call" lives in the Process's record, in its
   padding, as `foreignErrno` does. List every way out of the call on the
   main worker (the answer, a refusal before C is called, an answer that
   cannot be made, a termination) and say for each where the Process ends
   up; a refusal's error is signalled after the way back, not on the main
   worker.
4. **Which hosts**: a host whose VM has no `wakeMain` hook turns no main
   worker, and a `<mainThread>` binding is refused there when it is
   resolved, before any library is looked up and before any hop, with a
   reason that says so. That is `kajo run` and `kajo test`.
5. **Which thread**: the host promises that its main worker is turned on
   the process's main thread, and the VM checks the promise at each such
   call with `ThisThread.isMain`: a call that would be made on another
   thread is refused before C is called. A host may say its turning
   thread stands in for the main thread (the tests); that is a field of
   `ForeignConfig`, not of a struct the hot path reads through.
6. **After any C call on the main worker**, plain or `<mainThread>`, the
   clock is compared with the turn's deadline as primitive 150 does, so a
   loop of calls ends its turn at the next poll.
7. **A plain binding sent by a main-affine Process is called on the main
   thread**, as today. The author's page says so in plain words: what may
   take long is forked.
8. **A call's path gains at most a test of one field of the entry it
   already holds and one of the worker's own flag.** The rule for what
   the part may cost is `~/kajo-scratch/ffi/part4d/rule.txt`, written
   before the agent started.
9. **No hot-path struct grows**: nothing new in `VMConfig`, `VMState`,
   `Worker`, `WorkerShared` or `VMTestSwitches`; the Process record keeps
   its size (`ProcessRecordLayoutTests`).

## Parts, in order

**Step 0. A tools test given its reading** (owed by decision 132; at most
half a day). `ProjectDirectoryTests.eachTargetWritesOnlyIntoItsOwnDirectory`
lost a `line` event before the `lost` event, once more. Force it: a hold
in the fake target between its reply and its close, a close with the
client's bytes unread, a read error after bytes arrived. If lines that
arrived before the end can be dropped by the host's reader, that is a
fault of `ClientHost` and is fixed with a test that fails before; if the
test's own order is at fault, the test makes its order. If nothing forces
it, say so and go on.

**Step 1. The main worker in C: tests first.** Each written and run on
the start before anything is fixed, and its reading on the start kept:

- a main-affine Process sends a plain binding: the call is made on the
  thread that turns worker 0 (a C test function answers its thread);
- a stop asked for while the main worker's call is held returns at once,
  and the stop verifier passes;
- young collections in both young modes complete while the main worker's
  call is held, at verify level `all`;
- `terminate` names the function, a save waits for the call;
- `ShellVM.close()` called from another thread while the main worker is
  in C: what does the start do? Wanted: it gives up by name after its
  bound, `destroyed: false`, the call listed;
- a serving `kajo --foreign on` whose main worker is in a long C call
  (`sleep`) gets SIGTERM: what does the start do? Wanted: it ends inside
  the close's bound with a line that names the call;
- a main-affine loop of calls of 200 µs each in a 1 ms turn: how many
  calls does one turn make? Wanted: the turn ends at the first poll after
  the call that passed the deadline.

Then the fixes the readings ask for, each with its broken variant, and
the model: a configuration of the young-collection model in which the
flipping worker makes the call, with every claim run. If a claim fails,
stop and report before any code.

**Step 2. `<mainThread>` through the compilers.** Both compilers under one
rule, the corpus rows, one more fuzzer seed, `consumesPragmas`, the VM's
reading at the resolution, the refusal of starting position 4.

**Step 3. The hop and the way back.** Starting positions 2, 3 and 5, in
the interpreter and under the hot JIT, on the first call of a binding
(the path through primitives 174 and 176) and on a later one.

**Step 4. The price and the pages.** The rule's rows; the price of one
`<mainThread>` call from a Process that is not on the main worker, said
as a number; the author's page in `docs/modules/ffi-call.md`; a "Built"
note in ADR 0017.

## Tests

Beside step 1's:

- the compilers' rule: each refusal of `<mainThread>` in both compilers,
  compared;
- in a host with no main worker turned (`kajo test`, the kernel's own
  test, on the Mac and on Linux): a `<mainThread>` binding is a
  `ForeignError` that says why, at once, and nothing waits;
- in `foreignShell` with the stand-in promise, interpreted and hot, on a
  binding's first call and on its second: from a Process that is not
  main-affine the function runs on the turning thread, the hop is
  counted, and afterwards the Process is not main-affine and runs on
  another worker; from a main-affine Process no hop is counted and it
  stays;
- the same through `super` and `perform:`;
- with `<errno>`, with a buffer passed where it lies and one copied, with
  a span, with a declared length that is refused: after each the Process
  is where it was, and nothing is left counted, rooted or held;
- a Process terminated while it waits in the main worker's queue for its
  call: it ends, and nothing is left counted, rooted or held;
- without the stand-in promise, turned by a thread that is not the
  process's main thread: refused before C is called (a counter of C calls
  made says 0), the Process back where it was;
- over a `ShellRuntime` on the main actor with the engine handed (under
  `MainThreadSuites`): `pthread_main_np` through a `<mainThread>` binding
  answers 1 from a background Process and through a plain binding 0;
- a serving `kajo --foreign on` beside the test bundle: the same two
  answers through an evaluate request;
- eight Processes that each make 2000 `<mainThread>` calls beside
  background callers of plain bindings, a Delay ticker and allocation, in
  both young modes at verify level `all`: every `<mainThread>` call ran
  on the turning thread (the C side counts the ones that did not), every
  answer right, every Process "any" at its end;
- each broken variant as a switch in the suite: the hop made after a
  use was counted; no way back; the thread not checked; no deadline
  check after a call;
- `SwitchTableTests` rows, `ExtremeIntegerTests` for any new primitive,
  and a test that passes a new primitive the VM's own objects.

## The bar

- Every claim of the young-collection model holds in the new
  configuration.
- `interpret` and the checked hot-path functions are the start's,
  instruction for instruction, or each difference is named.
- The cost rule reads yes (`~/kajo-scratch/ffi/part4d/rule.txt`).
- `just arc-check`'s check 6 holds with its numbers, or a moved number is
  written in the same commit with its reason.
- An idle serving target wakes no more often than on the start.
- The core tier on the final code commit, with the by-hand checks of
  `docs/PROCESS.md` before it (`just ios-check`, `just apps`, `just
  new-check`, the new suites once under the loaded sanitizer, the Linux
  VM pieces).

## Not in this module

Apps and the iPhone (the next part). A main worker for `kajo run` and
`kajo test`. A kind of call that is never made on the main worker.
Callbacks, Objective-C, structures. The view calls moved onto C
bindings. The random programs with a main-affine caller (said as not
reached if so).

## Deliverables

The code and tests above; "As built" in this file with what is not met
first; the author's page; the model's doc; the facts corrected where this
brief was wrong.

## Open questions (build the recommended option)

1. Does a Process go back after a `<mainThread>` call? Recommended and
   built: yes. A view call leaves its Process on the main worker, which
   suits user-interface code; a library call from a worker Process would
   otherwise move the rest of that Process's work onto the main thread
   without a word.
2. The name `<mainThread>`. Recommended: this one (the draft said `main`).
3. Should `kajo run` and `kajo test` turn a main worker on their main
   thread, so that a command-line program can use a library that needs
   it? Recommended: later, as a part of its own; it changes how every
   run ends.
4. A third kind of call that is never made on the main worker (for a
   function that may take long)? Recommended: no; the program forks, and
   the author's page says so.
5. A call that would run on a thread that is not the process's main
   thread: refused, or made with a warning? Recommended and built:
   refused.

## Revision 1 (2026-12-22, the owner's answer)

The owner, asked whether the marker should move the call or only check: "Yes, go with the check-only
marker and the helper". This replaces starting positions 2 and 3, step 3 and open question 1 of
`docs/modules/ffi-main-thread.md`. Steps 0 and 1 and the compilers' half of step 2 stand as written.

## What changes

1. **`<mainThread>` checks; it does not move the call.** A marked binding sent by a Process that is
   not running on the main worker is refused before C is called and before anything of the call has
   an effect (no use counted, no root taken, no buffer held, no count bumped): a `ForeignError` whose
   text names the function and says how to do it right (the helper's name). No hop from a binding, no
   flag in the Process record, no way back.
2. **On the main worker** a marked binding is called as any binding, after the thread check of
   starting position 5 (the turning thread is the process's main thread, or the host said it stands
   in). Starting positions 4, 6, 7, 8 and 9 stand.
3. **The helper**: one kernel method that runs a block on the main worker and answers its value, in
   the Process that sent it. Starting position: `ProcessorScheduler onMainDo: aBlock` (class side,
   beside `detachFromMain`): a Process that is main-affine already just evaluates the block; one that
   is not hops to the main worker, evaluates the block, and is "any" again when the block is left, by
   every way out (its value, an error that unwinds through it, a return out of it, a termination),
   through an `ensure:`. Built from what exists where it can be (the hop of primitives 29 and 150,
   primitive 32); a new primitive only if none of them is a plain hop, and then under the rules for a
   new primitive. Nested sends of the helper do nothing more.
4. **A host that turns no main worker** (`kajo run`, `kajo test`): the helper is an Error at once,
   before any hop, as a view call fails with no shell ("headless code never waits for a main thread no
   one turns"); a marked binding is refused at its resolution as starting position 4 says. The kernel
   needs a way to ask "does this host turn a main worker"; `View hasShell` is not it (a serving `kajo`
   has no views and does turn one).
5. Say in `part3/ways-out.md` every way out of the helper's block and where the Process ends up, and
   what a Process saved inside the block is after a restart.

## Tests (in place of the hop's tests in the brief's list)

- a marked binding sent off the main worker: a `ForeignError` that names the helper, a counter of C
  calls made says 0, nothing left counted, rooted or held; on a binding's first call and on its second;
  through `super` and `perform:`; interpreted and hot;
- inside the helper, from a Process that is not main-affine: the function runs on the turning thread,
  the answer is the block's value, and after it the Process is not main-affine and runs on another
  worker; from a main-affine Process: no hop counted, it stays;
- the ways out: an error signalled inside the block reaches the sender's handler with the Process off
  the main worker again; a return out of the block; a Process terminated at every poll of the helper
  (as `ExitTerminationTests` do, at a size the gates can carry) ends and leaves no Process main-affine
  that was not; a nested helper;
- with `<errno>`, a buffer passed where it lies and one copied, a span, a declared length that is
  refused, each inside the helper;
- in a host with no main worker turned (`kajo test`, the kernel's own test, the Mac and Linux): the
  helper is an Error at once and a marked binding a `ForeignError` that says why; nothing waits;
- without the stand-in promise, turned by a thread that is not the process's main thread: refused
  before C is called;
- over a `ShellRuntime` on the main actor with the engine handed, and in a serving `kajo --foreign
  on`: `pthread_main_np` marked, inside the helper, answers 1 from a background Process; plain, sent
  from a background Process, 0; marked and sent outside the helper, the `ForeignError`;
- eight Processes that each run the helper 2000 times around a marked call, beside background callers
  of plain bindings, a Delay ticker and allocation, both young modes, verify level `all`: every marked
  call ran on the turning thread (the C side counts the ones that did not), every answer right, every
  Process "any" at its end;
- broken variants as switches or kernel edits by hand, each with its failing run: the mark not
  checked; the thread not checked; no deadline check after a call; the helper with no way back.

## The cost rule

`~/kajo-scratch/ffi/part4d/rule.txt` stands; its C7 now reads: the price of the helper around one
marked call from a Process that is not on the main worker, and of a marked call from a main-affine
Process (see the rule's addendum).

## Open questions as they stand

1 is answered by the owner (check only). 2 to 5 stand. New, built as recommended: the helper's name
and place (`ProcessorScheduler onMainDo:`); the helper keeps the Process's priority (a normal-priority
Process on the main worker waits for a turn with budget left, which the author's page says).

Put this revision into `docs/modules/ffi-main-thread.md` as a section "Revision 1 (2026-12-22, the
owner's answer)" before "As built", word for word, in your next commit.
