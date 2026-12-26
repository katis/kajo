# What a worker keeps while it waits for another worker's stop

## Status

Brief, 2026-12-26, by the main session while the owner was away ("Keep
working on this, independently"). A fault of the core that the
structures build found beside its own work (decision 155) and did not
fix. `docs/PROCESS.md` lets a follow-up for a bug a module found start
without asking. The owner may reverse the decision to build it, and
each choice below.

## What it is

An allocation that finds no room may be given one object to keep alive
while it collects: `m.allocate(cls, slots: n, keeping: o)`. The object
is one that nothing else holds yet, most often one made a line above.
`doesNotUnderstand:` is the clearest case: it makes the Array of the
arguments, then the Message, and until the Message names the Array only
a local of the VM does.

The object is kept only when this worker is the one that collects. When
another worker stops the world first, this worker parks for that stop,
and that stop does not know the object. A collection in it frees the
object, and the caller goes on with an oop that names a freed entry.

The same question stands for every `stopWorld(..., keeping: [...])`:
the list is a root of the caller's own stop only, and the caller may
park for another's stop before its own.

This module shows the fault with a test that makes the order, fixes it
in one place that every stop reads, and reads every caller.

## What is known

Check these before building on them. Commit 70faa291.

- **The slow allocation.** `Machine.allocate(_:slots:keeping:)`
  (`Sources/KajoVM/Interpreter/InterpreterState.swift:194`) passes
  `extra` to `allocateSlow`, which goes to `allocateYoungSlow`
  (`Nursery/YoungAllocation.swift:58`) or `allocateOld`
  (`InterpreterState.swift:262`). Both build `keep = [nilObject, extra]`
  and call `stopWorld(vm, w, retry: false, keeping: keep)` in a loop
  (`YoungAllocation.swift:164`, `InterpreterState.swift:301`).
- **The stop.** `stopWorld` (`Workers/Safepoint.swift:505`): while a
  stop is requested it calls `parkLocked(vm, w, via: .stopper)` and,
  with `retry: false`, answers false; the allocation tries again. Its
  `keeping` reaches nothing before its own stop: it is handed to
  `StopContext` at line 574, and `gatherRoots(vm, keeping)` (line 691)
  starts from the stopper's list. `gatherRoots` reads, of every worker:
  the stack of the Process it runs, `regs.receiver`, `regs.method`,
  `regs.result`, `primitiveMethod`; and the pending table.
- **Three other ways a worker holds an object across a wait**, each for
  one kind of wait:
  - `w.pointee.youngHeld` (`Workers/Worker.swift:65`), set in
    `collectOwnNursery` (`YoungCollection/Owner.swift:21`): a root of
    this worker's round acknowledgements only
    (`YoungCollection/Rounds.swift:75`). No stop reads it.
  - `registerPending` (`Processes/External.swift:293`): a slot of the
    pending table, read by every stop. Used by `stallForCollector`
    (`Marking/Pacing.swift:106`) and `startCycleAfterLargeAllocation`
    (`ObjectMemory/LargeObjects.swift:239`, whose comment states this
    fault: "a stop's `keeping` covers only the stopper's own stop").
    It takes a lock and answers -1 when the table is full.
  - A worker's own slots in the pending table (`foreignSpanBase`,
    `foreignOwnSlots`, `Foreign/ForeignCall.swift:1082`): stored with
    no lock. The structures build holds what it makes ahead of C in
    the fifth (`foreignHoldRoot`, `Foreign/ForeignStructures.swift:889`).
- **The callers that keep an object nothing else holds** (read by the
  main session, not run): `Interpreter/Send.swift:474` and
  `ObjectModel/Frames.swift:252` (the arguments' Array of a Message);
  `Shell/ShellPrimitives.swift:156` and `:262` (a String, a value just
  made); `ObjectModel/Closures.swift:32` (a home context just
  materialized). Callers whose object is likely on the stack as well:
  `ObjectModel/ObjectModelPrimitives.swift:196`, `:203` (the receiver),
  `Processes/Debugging.swift:96` (a selector), `ObjectModel/Strings.swift`.
- **The callers of `stopWorld` with `retry: true` and a `keeping:`**:
  `LiveClasses.swift`, `LiveMethods.swift:164`, `InstancePrimitives.swift`,
  `ObjectModelPrimitives.swift:289`, `Strings.swift:285`,
  `YoungCollection/Owner.swift:108`, `:119`, `Marking/Pacing.swift:163`,
  `:244`, `:250`, `Nursery/YoungAllocation.swift:154`, `:312`,
  `LargeObjects.swift:255`. Most keep a primitive's receiver and
  arguments, which the stack holds; not each was read.
- **The fault, shown once under stress** by the structures build's
  agent: six workers, `nurseryStress: "scavenge"`, each sending a
  message nothing understands and reading `e message arguments`: wrong
  in 868 of 2400 sends. One worker with the stress, and six without
  it: none (`~/kajo-scratch/ffi/structures-build/keeping-probe.swift`,
  `keeping-probe.txt`, `keeping-probe-control.*`). The probe makes no
  order; it is a count, not a test.
- **Not known**: whether a program without a stress flag can meet it.
  Without the flag a full eden goes to `collectOwnNursery`
  (`YoungAllocation.swift:112`), which sets `youngHeld`; the stop is
  taken when the table is out of entries or the reserve refuses. In
  `collectOwnNursery` the worker can still park for another worker's
  stop, and that stop does not read `youngHeld`.
- Decision 90 (`docs/modules/primitive-stops.md`) fixed a neighbour: a
  worker's word holds its primitive's method (`primitiveMethod`), a
  root of every stop. Its record ends "found and not fixed:
  `doesNotUnderstand` holds its handler the same way". Part 1 reads
  whether that is this fault or another one.
- An oop names an entry of the object table, so a moved body does not
  change it. The danger is a freed entry, not a moved pointer.
- The model of the young collector (`docs/models/young-collection.md`,
  "Stops in steps") says a stop owns of a worker "its Process's stack
  and its held words". The code's stop does not read every held word.

## Starting positions

To be measured or read in part 1. Say where one was wrong.

1. One place holds what a worker keeps: a word (or a few) of the worker
   that every stop's `gatherRoots` reads and every round's
   `scanOwnStack` reads, set by the slow allocation and by `stopWorld`
   before the first park and cleared when they return. `youngHeld`
   becomes that word or is read by stops too. Recommended over
   `registerPending` for every slow allocation: no lock, and no table
   that can be full.
2. The fix is in the slow paths only. `allocate`'s inlined fast path
   and the dispatch loop gain no instruction. `just arc-check` is read
   after it.
3. A caller's `keeping:` list of a stop has at most three objects. If
   one has more, say which.
4. Adding a field to the worker moves no offset that native code or the
   interpreter reads by number. `Workers/Worker.swift` says which
   fields are last for that reason; check it and the tests that hold
   the offsets.
5. The fault can be shown without a stress flag by a test that makes
   the order through a seam: worker B is in its slow allocation with an
   object kept, worker A's stop runs a full collection, B goes on and
   reads the object. If no seam exists at B's park, one is added (a
   test switch, off in product code).
6. The stop verifier (`verifyStops`) can tell a kept word left set
   after its owner returned, as it tells a stray span slot.

## Parts

**Part 1 measures and reads; it changes no product code.**

 - The test of starting position 5, failing, kept in scratch with its
   run. If the order cannot be made, say why and what was tried.
 - Each caller of `allocate(..., keeping:)`, `allocateAny`,
   `allocateOld` and of `stopWorld(..., keeping:)`: a table in this
   file ("As measured") with what it keeps and what else holds that
   object at that line (the stack, a register, nothing).
 - For each of the three waits a worker can be in with an object kept
   (parked for a stop; waiting for the young collections before its own
   stop; acknowledging a round): is the object a root of what runs
   then? Read from the code and from the model.
 - Whether a program with no stress flag can reach it, with the path
   written out, or the reason it cannot.
 - What the model has of it today, and what it must gain.

**Part 2, the model.** `models/Sources/YoungCollectionModel` and
`docs/models/young-collection.md` in one commit: a worker's kept word,
a stop that frees what no root names, and a configuration switch for a
stop that does not read the word, which the model refuses. If the
existing model's "registers" already stand for it and nothing can be
added that the model could refuse, say so in the doc and build no
model code.

**Part 3, the fix**, by starting position 1 unless part 1 refuted it. A
test switch for the broken variant (the stop does not read the word),
the test of part 1 passing with the fix and failing with the switch. A
row in `docs/INVARIANTS.md`. The comment in `LargeObjects.swift` and
its `registerPending` stay unless the fix makes them needless; if it
does, say so and leave the removal out (not this module's).

**Part 4, the callers.** Every caller from part 1's table whose object
nothing else holds: covered by the fix, with one test for
`doesNotUnderstand:` under the made order. The probe of the structures
build, run again: 0 wrong of 2400.

## Tests

Before the code where possible. Each waits on progress, makes the order
it asserts and prints what it compared.

 - The made order: fails at 70faa291, passes with the fix, fails with
   the broken variant.
 - `doesNotUnderstand:` with the arguments read back, under the made
   order.
 - A `stopWorld(retry: true, keeping:)` caller that parks first, with
   the kept object read after its own stop.
 - The verifier's line for a kept word left set (starting position 6),
   with its switch.
 - The model's refusal, if part 2 builds one.

## The bar

 - The made-order test fails before and passes after; its broken
   variant fails.
 - The probe: 0 of 2400 wrong, three runs.
 - `just arc-check` green; the allocation's fast path and the dispatch
   loop unchanged in the disassembly (say how it was compared).
 - No new warning on a clean build.
 - The fast gate `failed=0` on the final commit; then `tsan-load`,
   `seeded`, `model-check` and `soak`, as `docs/PROCESS.md` asks of the
   core's protocols.
 - A cost rule, written here before any number. Two programs, kept in
   scratch before the first run: a loop that makes and drops small
   Arrays (the fast path and the eden's collections), and a loop that
   sends a message nothing understands and reads its arguments. One
   worker and eight, aligned release builds of the start and the final
   commit, seven rounds, medians: the final over the start at most 1.02
   in each row, with the start against itself as the control. If the
   control passes 1.02 the reading is not valid and is taken again.

## Rules of the house that bind here

`AGENTS.md` whole. Above all: the hot paths have no ARC traffic and a
slow path is one out-of-line call; no global mutable state; an atomic
on a heap word goes through `atomicWord`; a new rule has a test that
fails without it and its row in `docs/INVARIANTS.md` in the same
commit; a concurrent protocol's change starts in its model, in the same
commit; a test waits on progress, never on a clock. A commit that
changes an expected result is named in the hand-back's first lines.
`docs/lessons/collectors.md`, `docs/lessons/tests.md`.

Step 4a of `docs/PROCESS.md`: stop for the review when the edits are
committed and the new tests pass alone, before any gate.

## Not in this module

 - The structures build's fifth slot stays as it is.
 - `registerPending`'s full table (`largeTriggersUnrooted`).
 - Any change to what a stop does, to the rounds, or to when a worker
   parks.
 - The plain result made after C beside a structure (decision 155).

## Deliverables

The commits; "As measured" and "As built" at this file's end; the
model's doc if it changed; the INVARIANTS row; the kept files of every
run under `~/kajo-scratch/kept-across-stops/`; a hand-back as
`docs/PROCESS.md` step 5 has it.

## Open questions

Build the recommended option; decisions only.

 - One word or a few for what a worker keeps (starting position 3
   decides).
 - Whether `youngHeld` and the new word are one. Recommended: one, if
   the rounds' reading of it does not change.
