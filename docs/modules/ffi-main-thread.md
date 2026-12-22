# Calling C, part 4d: calls on the main thread

## Status

Briefed 2026-12-22 by the main session, after the resume list's follow-up
(decision 132), while the owner was away; revised the same day by the
owner's answer ("Revision 1" below: the mark only checks, a helper moves
the Process); built and verified the same day ("As built" and "The main
session's check" at the end; `docs/decisions/133-calling-c-part-4d.md`).
The sections before "Revision 1" are the brief as first written, with the
move from a binding that was never built.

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

## As built

Built 2026-12-22 by a build agent on 0c401f83 (step 0 76b45236, step 1
0b5f1ff8, c1865477 and its switch rows, steps 2 and 3 206035bc, the cost
work 1df1af27 and 8a5d1283). Work files in
`~/kajo-scratch/ffi/part4d/build/`.

### What is not met, said first

- **The core tier read `failed=2`** (`check-tier done core failed=2
  14681s` on 2b1d27c3, the final code commit; `build/check/gates.log`),
  and was not run again. Both failures are tests the part did not write,
  counted on both commits under a clause written first
  (`build/thin/clause.txt`, `count.txt`, beside twelve loops):
  `ForeignFastWayTests.readingsOfCallsBackToBackAreWhole` in
  `swift-test-load` (readings 6 of more than 100: its reader found worker
  3 outside a call; 1 of 10 on the start, readings 2, and 1 of 10 on the
  head: thin before the part) and
  `TypeCheckerTests.aTargetWithoutTheCheckerRefusesTheRequest` in
  `tsan-load` (no reply to `protocol.describe` in 60 s, the request's
  Process running; decision 122's shape; 0 of 3 on each commit, 42 s
  alone against 220 s in the gate: not reproduced). The part's diff reaches
  the first only through `awayCallsNow`, which differs by one load's
  offset, and the second through the kernel's new methods that
  `protocol.describe` lists. Every other gate `rc=0`, `leftover=0`; no
  margin THIN or PAST.
- **The pad build of the cost rule was not made.** Two rows read outside
  their spread at equal instructions (the buffer row interpreted at one
  caller, +7 percent on the final head but inside on 1df1af27; `labs` hot
  on 1df1af27), and C5's control (`sends`, no C call) reads 1.4 percent
  slower at equal instructions with `interpret` moved from 60 to 28 mod 64:
  read as placement by the rule's letter, with no second layout built.
- **C2 under the hot JIT is past the letter on one row.** The buffer call's
  worker instructions read +7.7 over the start's mean, where the start's
  own two arms differ by 9.5 (the compile thread's timing moves them);
  interpreted every row is +1.2 to +1.3.
- **The step 1 commit c1865477 did not stand alone**: its two new test
  switches had no rows in `SwitchTableTests` until the next commit.
- **The hop of the brief's step 3 was never built** (revision 1 came in
  step 1), so there is nothing of it to take out.
- **`ways-out.md` and `wakes.md` were written after the code**, for the
  same reason; a Process saved inside the helper's block is argued there,
  not tested.
- **The brief's tests not built as written**: the `kajo test` refusal is
  the kernel's own test only (no Swift test drives `kajo test` with a
  marked binding); the termination test terminates at delays that walk
  through the helper rather than at every poll; Linux runs the kernel's
  tests only (no Swift test of this part runs there).
- **The tools test's reading** (step 0) forced and fixed a fault of the
  test's own fake target, not the one decision 132 suspected; whether the
  failures of decisions 56, 83, 123 and 132 all had this cause is a
  reading (83's `Planted.class.st` in another target's directory is the
  same shape), not shown for each.

### Step 0: the tools test

`ClientHost` loses no line: a reply then a close, a close with the
client's bytes unread, a reset (`SO_LINGER` 0) after the bytes and a hold
before the close each lost 0 of 300 (`part0/forcing-1.txt`; a C probe of
the kernel's behaviour, 0 of 2000 each, `part0/probe.txt`). The fault is
the test's `FakeTarget`: `stop()` closed the listening number under a
thread that had not yet called `accept`; the number went to the next
socket made, and the late thread took the next target's connection and
answered with its own lines. Forced with a hold before `accept`: 20 of 20
connections stolen on the start (`part0/forcing-start.txt`), 0 of 5 after
(`stop()` wakes the thread with a connection of its own and closes after
it ended). Test: `aStoppedFakeTargetNeverTakesTheNextTargetsConnection`.

### Step 1: the main worker in C

Seven tests (`ForeignMainWorkerTests`, under `ForeignCSuites`: the C
library's globals; `ForeignMainServeTests` beside it), each run on the
start first (`part1/on-start/`):

| test | the start | now |
|---|---|---|
| a main-affine Process's call runs on the turning thread (first and later call, interpreted, hot) | yes | yes |
| a stop while the main worker's call is held, verify `all` | returns at once | same |
| young collections in `stw` and `offload` while held, verify `all` | 51 complete, answer 42 | same |
| a save waits; terminate answers false and names `kt_hold` | yes | yes |
| `ShellVM.close()` from another thread while the main worker is in C | **signal 11**: destroyed the VM under the turning thread | gives up by name, `destroyed: false`, `["kt_hold"]` |
| a serving `kajo --foreign on`, main worker in `sleep(30)`, SIGTERM | ended after 29.5 s, no line | ends in about 12 s with "the main worker is in the C function sleep: ending without it" and the close's line |
| 200 µs calls in 1 ms turns | 274 calls in one turn (84.6 ms) | 4 calls a turn (2.3 ms) |

Fixes: `VM.shutdown` waits while worker 0 is inside the VM and gives up
on its call by name past the bound (`shutdownIgnoresMain`, by hand
`KAJO_MAIN_CLOSE_BROKEN=1`: signal 11); a serving `kajo`'s signal starts
a watcher that ends the target from another thread when `run` has not
returned in 2 s and the main worker is in C (`ShellVM.mainWorkerCall`, a
checked member; `ServeEnding`; by hand `KAJO_SERVE_BROKEN=waitsForC`: no
end in 60 s); after any C call on the main worker the turn's deadline is
checked as primitive 150 does (`foreignMainAfterCall`, the switch
`noDeadlineAfterCall` in the suite: 274 calls). The young-collection
model's `mainAway` (the flipping worker makes the call, after its flip,
before it, and returning after the collection): every claim holds in each
form, sequentially consistent and the fast way; the proxy's scan off
loses Q (`docs/models/young-collection.md`).

### Steps 2 and 3, as revision 1 has them

- Both compilers take `<mainThread>` under `<errno>`'s rule, in the same
  words and order: `mainThread takes no argument`, `mainThread belongs to
  a binding`, `a binding has one mainThread`; kept as written. Nine corpus
  rows, one fuzz seed (`MainProbe-mainThread.class.st`),
  `Foreign class>>consumesPragmas`.
- The VM reads the pragma at the resolution (`ForeignSignature.mainThread`,
  `ForeignEntry.mainThread`) and refuses it there in a host with no
  `wakeMain` ("... is marked <mainThread> and this host turns no main
  worker (kajo run, kajo test)").
- A marked call: `ForeignEntry.callArgc` is -1 for it, so primitive 173's
  argument compare fails and its branch calls `foreignCallMarked` (out of
  line), which checks the mark (`foreignMainRefusal`: off the main worker,
  or on a main worker turned by a thread that is not the process's main
  thread unless `ForeignConfig.mainThreadStandsIn`) and makes the call.
  Primitive 176 checks before it takes any root. Primitive 175 says why:
  "... is called on the main worker only: send it inside
  ProcessorScheduler onMainDo: [...]".
- Primitive 27 (free, in the process primitives' range 20 to 34, so no
  dispatch outside the part's scope changed): fails in a host with no
  `wakeMain`, answers the receiver on the main worker, and off it is
  primitive 150's hop. `ProcessorScheduler onMainDo: aBlock` (kernel):
  a main-affine Process evaluates the block; any other moves with 27,
  evaluates the block inside `on: Error do:` (32 first, then `outer`; a
  resumed one moves back with 27) and `ensure: [self detachFromMain]`.
  Every way out and where the Process ends up: `part3/ways-out.md`; who
  wakes the main turn: `part3/wakes.md`.

Tests: `ForeignMainThreadTests` (`ForeignCSuites`): a marked binding off
the main worker, first and second call, `super`, `perform:`, interpreted
and hot (C called 0 times; `mainThreadNotChecked` calls it); inside the
helper on the turning thread, the hops counted, any again after, a
main-affine Process not moved (the helper with no way back, compiled by
the test, leaves it main-affine); the ways out (an error reaches the
sender's handler off the main worker, a return, nesting, a resumed
error); 60 terminations at delays through the helper, each ends, none
alive main-affine; `<errno>`, a buffer where it lies and copied, a span,
a refused length inside the helper; a main worker turned off the main
thread with no stand-in refuses (`mainThreadThreadNotChecked` calls C);
eight helper loops of 2000 beside plain callers, Delays and allocation,
both young modes, verify `all` (16 000 marked calls, 0 off the turning
thread); primitive 27 given a Process, a class and a method.
`ForeignMainRuntimeTests` (`MainThreadSuites`: it takes the test
process's main thread): over a `ShellRuntime`, `pthread_main_np`'s answers
1, 0 and the refusal. `ForeignMainServeTests`: the same three in a
serving `kajo --foreign on`. Kernel: `ForeignTest` gains two tests (300
kernel tests), `MainThreadProbe` (`getpid` marked).

### Step 4: the price

The rule's reading is `part4/rule-reading.md` (C2 interpreted +1.2 to +1.3
instructions a call; hot inside the start's spread, the buffer row +7.7
against a control spread of 9.5). One move to the main worker and back
around a marked `labs` from a background Process costs 5.1 to 6.6 µs a
round in a serving release `kajo` (20 000 rounds, three runs, interpreted
and hot); a marked call from a main-affine Process 64 to 67 ns against
61 to 63 ns plain. An idle serving target woke 0.00 times a second on the
start and on the head.

### The checks by hand and the tier

On the final code commit 2b1d27c3 (the last commit after it is this
doc's): `just ios-check`, `just arc-check` (check 6's numbers unchanged:
`foreignCall`, `foreignCallMade`, `foreignPrimitive` 0; 162 of 162
names), `just model-check` (134 tests), `just native-cc` (the kernel
image's product module 3 780 424 bytes under the ceiling 3 832 764; no
ceiling moved), `just seeded`, `just apps` (`ffi=0 KajoForeign=0` for
both shells), `just new-check` (`ffi=0 KajoForeign=0` for every product),
`scripts/canonical-tonel.sh --check`, the kernel's 300 tests, the new
suites under the loaded sanitizer (18 tests, `rc=0`, twelve loops alive
at the end, no report; `build/runs/tsan-new.txt`), the rule tests
(`PlatformRuleTests`, `CoreWordRuleTests`, `SwitchTableTests`,
`TallyRuleTests`, `ClosedShellCallsTests`), and the Linux pieces `build
kernel-test vm-tests` (300 kernel tests; 785 VM tests, 0 failed). The
first Linux build failed on the serving end's local function (a capture
Linux's Foundation refuses), fixed in 2b1d27c3 by moving the end to
`Sources/kajo/ServeEnd.swift`. The disassembly diff of the hot path's
objects, both trees fresh from `git archive`: 509 functions, 508 the
same, `interpret` among them; `awayCallsNow` differs by one load's offset
(a field of `ForeignTestSwitches`, which gained four switches;
`build/gates/disasm/reading.md`). The tier's aligned A/B reads every
one-worker instructions ratio at 1.000 (C6), with the loop's place
moved (32 to 0 mod 64) and `storeheavy` 1.071 and `st-sends` 1.026 in
time at equal instructions; the matrices `rc=0`. The suites the part
added: `ForeignMainWorkerTests` and `ForeignMainThreadTests` (under
`ForeignCSuites`: the C library's globals), `ForeignMainRuntimeTests`
(under `MainThreadSuites`: the main thread), `ForeignMainServeTests` (a
serialized suite of its own: a `kajo` process); toolchain swift.org
6.4.2 first on PATH, Xcode 27.3.

## The main session's check

2026-12-22, under `~/kajo-scratch/ffi/part4d/verify/rule.txt` (written
before the agent started; addendum 1 after the owner's answer). The record
is `docs/decisions/133-calling-c-part-4d.md`.

- The diff is inside the rule's scope; no field was added to `VMConfig`,
  `VMState`, `Worker`, `WorkerShared` or `VMTestSwitches`. Revision 1
  stands in this file paragraph for paragraph.
- The main session's program (`verify/mt/src`, `verify/serve.sh`): in
  `kajo run` a marked binding and the helper are errors at once; in a
  serving `kajo --foreign on` a marked `pthread_main_np` answers 1 inside
  the helper and is refused outside it, the Process is main-affine on
  worker 0 inside and not main-affine on a background worker after, by
  the block's value, an Error, a return and a nested helper; a
  main-affine Process is left where it is. Helper rounds beside a ticker
  and an allocating Process: 40 000 interpreted in effect, 504 000 with
  2336 methods compiled (`--jit all`), 16 000 with `--verify-level all`
  asked; wrong 0 each. Terminations inside the helper's loop: 300 to 600
  in each of five launches, every Process ended and none left
  main-affine. SIGTERM with the main worker in `sleep(30)`: ended in 12.1
  to 12.2 s with the line that names the function; the start 29.1 s.
- The model: the agent's tests pass. Five rules of the main session's
  choice off (`awayServicesOwedRounds`, `awayWaitsAtDoor`,
  `fastOpenerLoadsAfterStore`, `fastBackLoadsFlag`, `awayIsQuiescent`)
  found no violation in `mainAway`, two with the unbroken run's own state
  counts: the configuration shows the proxy's scan and nothing else.
- One `labs` call: +0.7 to +0.9 instructions interpreted, +0.75 hot (a
  spread of 2 to 4 between launches), 36 ns and 47 ns a call on both
  commits.
- The A/B's `storeheavy` 1.071 at equal instructions reads 1.005 in the
  product's own builds of the two commits (`sends` 1.004): the layout's.
- The disassembly diff from two fresh clones: 509 functions compared,
  508 the same, `interpret` among them; `awayCallsNow` differs.
- Found, older than the part (the start's binary reads the same): beside
  a Process that loops over short C calls other ready work waits about
  0.15 s a step on the same worker (twenty 10 ms Delays: 0.27 s alone,
  3.15 s beside one such Process, 6.3 s beside two, 0.22 s with eight
  workers); and an image saved with `Smalltalk snapshot:` inside a serving
  `kajo` answers no `session.open` when served again, which is why the
  save inside the helper's block was read on the saving side only.
- Read, not repeated: the agent's by-hand gates, forced runs, counts and
  cost rows.
