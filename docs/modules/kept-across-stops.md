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

## As measured

Part 1, 2026-12-26 evening, by the build agent, at a9141b8a (its product
code is 70faa291's). No product code was changed and no seam was needed.
Files are in `~/kajo-scratch/kept-across-stops/`. The tests are kept there
as patches (`made-order-test.patch`, `natural-probe.patch`), not committed.

### What the brief had wrong or did not have

- **A program with no stress flag reaches it, soon, and the VM dies.** See
  "With no stress flag" below. This was the brief's "not known".
- **A closure's home Context is held by the stack.** `materialize`
  (`ObjectModel/Frames.swift:104`) stores the Context in its frame's header,
  a stack word; a block's home is in a closure on the stack.
  `Closures.swift:32` is not a caller of this fault.
- **A caller was missing**: an address result of a C call
  (`Foreign/ForeignCall.swift:1893`). Its object is a LargeInteger only for
  an address past the SmallInteger range; else it is an immediate.
- **A stop that frees nothing is dangerous too.** An old object kept (a
  String past `largeLimit`, 8 KB) is lost to an initial mark: the snapshot
  has its entry, the roots do not, and the sweep frees it later. Read, and
  shown in the model; not shown in the VM.
- **"An oop names an entry" does not cover a forward.** A forwarding stop
  frees the entry it forwards from.
- **Starting position 6 cannot be built as written** (below).

### The made order

`made-order.txt`, one debug run. Worker 1 is held at the hook that
`doesNotUnderstand` already has before its two allocations. The test fills
its eden with garbage until exactly the arguments' Array fits (24 bytes of
room), and lets it go when the host's stop is requested. The Array is then
made by the fast path and the Message takes the slow path, which parks.

| young mode | the host's stop | parked in | `youngHeld` | the Array | the handler reads |
|---|---|---|---|---|---|
| offload | full collection | a wait (`waitServicing`) | the Array | freed | another object |
| offload | scavenge | a wait | the Array | freed | another object |
| stw | full collection | `stopWorld` | 0 | freed | another object |
| stw | scavenge | `stopWorld` | 0 | freed | another object |
| both | none (the control) | | | kept | 41 and 42 |

In offload mode the worker's `youngHeld` names the Array while the stop
frees it. The test puts the freed entry first in worker 1's stash, so that
the Message takes it and the wrong answer can be read ("the Message
itself"). Without that step a debug build ends at the assertion of
`ObjectMemory.store` (`earlier/made-order-1.txt`).

### With no stress flag

Release builds, six Processes that send a message nothing understands with
three arguments and compare them. No hook, no filled eden, no stress flag.

| program | nursery | stops | result | file |
|---|---|---|---|---|
| kasm loop | 256 KB | none | 600 million sends, 0 wrong | `loop-release-control.txt` |
| kasm loop | 256 KB | the host's full collection every 3 ms | the 2nd stop (10 ms) freed a kept Array; signal 11 | `loop-release-full.txt` |
| kasm loop | 256 KB | the host's scavenge every 3 ms | the 8th stop (38 ms) freed one; signal 11 | `loop-release-scavenge.txt` |
| kasm loop | 4 MB, the default | the host's full collection every 20 ms | the 5th stop (0.15 s) freed two; signal 11 | `loop-release-full-4MB.txt` |
| kernel image | 256 KB | none | 60 million sends, 0 wrong | `natural-release-control.txt` |
| kernel image | 256 KB | a Process: `Smalltalk garbageCollect`, 5 ms | signal 11 | `natural-release-gc.txt` |
| kernel image | 4 MB | the same, 20 ms | signal 11 | `natural-release-gc-4MB.txt` |
| kernel image | 256 KB | a Process: `FT allInstances`, 5 ms | signal 11, 2 of 2 | `natural-release-instances-256-1.txt`, `-2.txt` |
| kernel image | 4 MB | the same, 20 ms, 47 times | 0 wrong | `natural-release-instances-4MB.txt` |

The kernel rows are Smalltalk alone. They do not print which object was
freed, so that their crash is this fault is an inference: the same loop,
the control beside it, and the kasm rows, which print the freed Array first.
An earlier `allInstances` run ended at its 150 s bound with five of six
Processes not done; its cause was not looked at
(`natural-release-instances-256-first.txt`).

The path: a worker's eden is full at the Message (offload mode). It calls
`collectOwnNursery`, which sets `youngHeld` and waits in
`openYoungCollection` because another worker wants or has requested a stop.
It parks there. The stop scavenges or promotes, does not see the Array, and
frees it. The stops that do so outside the oracle mode: a full collection
(asked for, or a fallback), the reserve's scavenge, the instance walks
(`allInstances`, `pointersTo:`), a save, a class change.

**The sizes decide whether it is seen.** With two arguments the Array and
the Message are 24 bytes each and the pair divides the 192 KB eden: the
Array always meets the full eden, never the Message. 6873 stops found no
Array kept (`two-args/`). A test or a probe of this fault says its sizes.

### The three waits

| The worker, with an object kept | Is the object a root of what runs then? |
|---|---|
| Parked for another worker's stop | **No**, in either young mode. `gatherRoots` reads the stack, the registers, `primitiveMethod` and the pending table. Yes only inside `stallForCollector`, whose object is pending |
| Waiting for the young collections before its own stop (`waitForCollectionsLocked`) | **Only if `youngHeld` is set**, so from `collectOwnNursery` yes, from the allocation's own `stopWorld` no. It matters for the main worker: its allocation flips the eden with the object in it, `collectOwnNursery` returns and clears the word, the table is out of entries, `stopWorld` waits for that very collection and acknowledges H1 without the object. Read; the model shows it; not shown in the VM |
| Acknowledging a round inside `collectOwnNursery` | **Yes**: `scanOwnStack` reads `youngHeld` |

After a loss the allocation tries again, and its own stop's `keeping` list
gives the freed entry as a root.

### The callers

Read at 70faa291. "Nothing" is this module's.

| Caller | Keeps | What else holds it there |
|---|---|---|
| `Interpreter/Send.swift:474` | the arguments' Array | **nothing** |
| `ObjectModel/Frames.swift:252` | the arguments' Array | **nothing** |
| `Shell/ShellPrimitives.swift:156` | the request's String, old when past 8 KB | **nothing** |
| `Shell/ShellPrimitives.swift:262` | an event's String or boxed Float | **nothing** (an immediate needs nothing) |
| `Foreign/ForeignCall.swift:1893` | the address as an Integer | **nothing**, when it is a LargeInteger |
| `Foreign/ForeignStructures.swift:591`, `:593`, `:595` | the Array made ahead | the worker's own pending slot |
| `ObjectModel/Closures.swift:32` | the home Context | the stack |
| `ObjectModel/ObjectModelPrimitives.swift:196`, `:203` | the receiver | the stack |
| `Processes/Debugging.swift:96` | a selector | the method in a frame on the stack |
| `ObjectModel/Strings.swift:199`, `:243` (`allocateOld`) | the receiver of `asSymbol` | the stack |

The callers of `stopWorld` with `keeping:`:

| Caller | Keeps | What else holds it there |
|---|---|---|
| `InterpreterState.swift:301`, `YoungAllocation.swift:164` | nil and the allocation's object | what the allocation's caller has (above) |
| `YoungAllocation.swift:154` through `:312` (stw mode) | the same | the same: the stall's pending root is gone by then |
| `YoungCollection/Owner.swift:108`, `:119` | the allocation's object | `youngHeld`, which rounds read and stops do not |
| `Marking/Pacing.swift:163`, `:244`, `:250` | the stall's object | the pending table |
| `LargeObjects.swift:255` | the new large object | the pending table |
| `Strings.swift:285` | the receiver of `asSymbol` | the stack |
| `LiveClasses.swift:50`, `:56`, `:62`, through `:98` | one or two arguments | the stack |
| `LiveMethods.swift:164` | the receiver and an argument | the stack |
| `InstancePrimitives.swift:81`, `:85`, `:96`, `:163`, through `:140` | one argument | the stack |
| `ObjectModelPrimitives.swift:289` | the receiver and two arguments | the stack |

So the object of every `retry: true` caller outside the allocation is on
the stack. Three objects is the most, at `ObjectModelPrimitives.swift:289`.

### The starting positions

1. **Held**, and smaller than written: one word is enough. Only the
   allocation keeps an object nothing else holds, and it keeps one. That
   word can be `youngHeld`.
2. **Held by reading**: every line named is in an out-of-line slow path.
   `just arc-check` was not run.
3. **Held**: three at most.
4. **Held if the word is `youngHeld`**: no field is added.
5. **Held**, and no seam was needed.
6. **Wrong as written.** A worker parked in a slow allocation has the word
   set rightly, and the stop cannot tell it from a stray one. The places
   where the word must be 0 are the worker's own: its poll's park and
   `leaveVM`.

Decision 90's "`doesNotUnderstand` holds its handler the same way" is
another fault, and is fixed: the handler is in `primitiveMethod`, which
every stop reads.

### The model (part 2)

It had no kept word, so it could not refuse the code. It has one now:
`docs/models/young-collection.md`, "what a worker keeps". The code at
70faa291 is the switch `stopReadsKept` off, and is refused.

### Proposed for parts 3 and 4

- One word, `youngHeld`, set by `allocateYoungSlow` and `allocateOld` at
  their start and put back at their end to what it was.
  `collectOwnNursery` sets it to 0 when it returns, in the middle of
  `allocateYoungSlow`'s loop: it must put back what it found.
- `gatherRoots` reads the word of every worker, the test switch beside it.
- `forwardPendingRoots` rewrites the word, as it does `primitiveMethod`, or
  a stop may take a freed root. The callers need not read it back today:
  the product forwards only methods, and no caller of an allocation keeps
  one. That reason goes beside the code.
- `stopWorld` stays as it is: its other callers' objects are on the stack.
- Starting position 6 becomes a check, under `verifyStops`, at the poll's
  park and in `leaveVM`.
- The bar's probe gains the three-argument loop under real stops, which
  ends in a crash today: it must end with 0 wrong.

## Parts 3 and 4, amended after part 1

2026-12-26, by the main session, after reading part 1 and part 2 under a
rule written first (`~/kajo-scratch/kept-across-stops/verify-rule.txt`):
the made-order test applied from its patch failed 4 of 4 for the main
session too with its control passing (`verify-made-order.txt`), the
model's 65 tests passed (`verify-model.txt`), and four of the kept runs
without a stress flag were read (signal 11 in each). The kernel rows'
cause stays an inference. What follows replaces parts 3 and 4, the tests
and the bar where it differs from them. The proposals above are taken as
written unless a line here says otherwise.

**Part 3, the fix.**

 - One word of the worker, today's `youngHeld`. `allocateYoungSlow` and
   `allocateOld` set it at their start and put back what was there at
   every way out; `collectOwnNursery` puts back what it found. A new
   name is the agent's to choose if the old one now misleads; the
   comment in `Workers/Worker.swift` says who sets it and who reads it.
 - `gatherRoots` reads the word of every worker. The test switch for
   the broken variant (the stop does not read it) is beside that line.
 - `forwardPendingRoots` rewrites the word, with the reason the callers
   need not read it back written beside the code.
 - `stopWorld` does not change. Its doc comment gains the rule: its
   `keeping` is a root of the caller's own stop only, and an object that
   nothing else holds is in the kept word before the call.
 - The check that the word is 0 where it must be (the poll's park,
   `leaveVM`), under `verifyStops`, with its switch.
 - A row in `docs/INVARIANTS.md`: an object that only a local of the VM
   names is in its worker's kept word or the pending table across every
   point where the worker can park.

**Part 4, the callers.** The five whose object nothing else holds
(`Send.swift:474`, `Frames.swift:252`, `ShellPrimitives.swift:156` and
`:262`, `ForeignCall.swift:1893`) are covered by the fix with no change
of their own; say so for each, read at the final commit.

**Tests**, beside the brief's list:

 - `made-order-test.patch` becomes a committed test: four cases failing
   with the broken variant, passing without it, the control as it is.
   It says its sizes.
 - The second wait (the main worker before its own stop, after its
   flip) and an old object kept through an initial mark: a test in the
   VM for each if the order can be made without a new seam in product
   code; if not, say what was tried, and the model's refusal stands for
   it.
 - The three-argument loop under real stops, both programs (kasm and
   the kernel image), as a test with a bound on sends, not on time.

**The bar**, beside the brief's: the three-argument loop under the
host's full collection and under `Smalltalk garbageCollect`, 0 wrong and
no signal, three runs each at 256 KB and at 4 MB. The probe of the
structures build, 0 of 2400, three runs.

**Not this module's, found in part 1** (in `docs/OPEN.md`): primitives
97 and 98 check a method before a `stopWorld` in which they may park for
another worker's class change; the `allInstances` run that ended at its
150 s bound.

**When.** Part 3 starts 2026-12-27 after the night's summary is read.
The night of 2026-12-27 is the first with the structures build and reads
it alone.

## As built

Parts 3 and 4, 2026-12-27, by the build agent, from 809daad3. Written before
the review: no gate, no reading of the cost rule and no reading of the bar
has run. Files are in `~/kajo-scratch/kept-across-stops/`.

**The fix** (`Sources/KajoVM/Workers/KeptWord.swift`). `youngHeld` is now
`Worker.kept`, in the same place in the struct: a stop reads it, so "young"
misled. `allocateYoungSlow` and `allocateOld` set it at their start and put
it back at every way out. `gatherRoots` appends it, `forwardPendingRoots`
rewrites it, `scanOwnStack` reads it as before. `stopWorld` gained a comment.
The fast path of `allocate` has no change.

Three details that the amended section did not have:

- "Put back what was there" has one exception. When something was kept
  already and the word names the same object, `endKeeping` leaves the word
  alone: a forwarding stop may have rewritten it, and the old value would
  then name a freed entry.
- `verifyNothingKept` runs at every park of `park(_:_:)`, not only the
  poll's: a polled byte primitive's, the marker's and the publisher's too.
  None of them is inside an allocation that keeps something.
- A counter, `keptRoots`: kept words that a stop's roots took. The loop tests
  go on until it says that stops met a kept object.

`allocateLarge` keeps its object for the allocation alone, not for the polled
zeroing after it. Its one caller that keeps something is `shallowCopy`, whose
receiver is on the stack. Its comment says so.

**The switches** (`KeptTestSwitches`, behind `NativeTierConfig`, so that no
offset of `VMConfig` moves): `stopIgnoresKept`, `allocationSetsNoKept`,
`forwardLeavesKept`, `keptLeftSet`. The row is SAFE-18.

**The model** needed nothing more: `docs/models/young-collection.md` gained
the table from its rules to the code. Its rule `keptReadBack` is not built,
with the reason in `forwardKept`.

**The tests.**

| Test | What it makes | Its broken variant |
|---|---|---|
| `KeptAcrossStopsTests`, the made order | part 1's four cases and its control | the word not read: freed, 4 of 4; the word not set (stw): freed |
| an old object and an initial mark | the Array of three arguments is allocated old, the stop is an initial mark | the initial mark does not mark it |
| the main worker's own stop | the flip, an empty table, the collector held until the main worker waits for it | its H1 acknowledgement does not name the Array |
| a worker's own stop, for which it parks first | `stopWorld(retry: true, keeping:)`, and `allocateOld` with no nursery | the host's stop does not have the Array as a root |
| a forward | the word names a forwarded method | the word names the freed entry |
| a word left set | a poll's park and the way out of the VM | the verifier counts each |
| `KeptLoopTests`, `KeptKernelLoopTests` | three arguments under real stops, kasm and the kernel image, bounded in sends | below |

Both orders the brief left open could be made without a seam in product
code. Three of the broken variants would go on to take a freed root and end
the process, so there the test reads what the stop or the round took, and
then roots the object itself.

- Debug: all pass (`final-debug.txt`). Release: 20 runs of 20 pass
  (`release-twenty/`).
- The loops with the broken variant, release, by hand: the kasm loop ended
  with signal 11 twice and with wrong answers once (`broken-loop-1.txt` to
  `-3.txt`; `KAJO_KEPT_LOOP_BROKEN=1`). The kernel loop answered 4 to 9
  wrong sends for each of the five Processes beside the collecting one, 3
  runs of 3 (`broken-kernel-1.txt` to `-3.txt`; made with the switch's
  default changed in the working tree, because a `ShellVM` has no option for
  it). Only the switch differs, so part 1's inference stands: the kernel
  image's crash was this fault.

**Part 4, the callers**, read after the fix. None changed. Each gives its
object to `Machine.allocate(keeping:)`, whose one way on from the fast path is
`allocateSlow`, and so `allocateYoungSlow` or `allocateOld`, which set the
word before their first wait:

- `Interpreter/Send.swift:474`: covered; the made order is this caller.
- `ObjectModel/Frames.swift:252`: covered, the same two allocations.
- `Shell/ShellPrimitives.swift:156`: covered; a String past 8 KB is the old
  object of the initial mark's test.
- `Shell/ShellPrimitives.swift:262`: covered; an immediate value in the word
  is no reference, and every reader of a root takes one.
- `Foreign/ForeignCall.swift:1893`: covered, the same way.

After each allocation the caller stores its object with no wait between.

**Not done here**: the bar, the cost rule, `just arc-check` and the gates,
which follow the review.
