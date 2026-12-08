# The native tier's core: binding and unbinding while workers run

Brief, 2026-12-08, by the main session, written beside the Release
module's size part (the owner, 2026-12-08, on decision 82's fourth
question: "Agree on the others"). The Release module's parts 4 and 5
went first and are built (decisions 84 and 85): the lowering over
Cranelift is the one producer of native code and the C generator is
gone. Part 1 goes to a build agent alone, since 2026-12-08: it measures
and builds nothing, and open question 1 leans on its numbers. Parts 2
and 3 start after part 1 is verified. Its model is written and run
(`docs/models/native-tier.md`, `models/Sources/NativeTierModel/`): every
claim holds in three configurations and each rule off finds its claim.
What the model found is in that doc's "Results" and changes four things
here, marked "(the model)" below. The facts it builds on were collected
at f68f9a1 (`~/kajo-scratch/cranelift-tier/facts.md`), before the size
part added the shared function `k_send` and before part 5; part 1 checks
each one at its starting commit.

## Status

The owner, 2026-12-07, on the Cranelift experiment: "The results sound
good, we can proceed with Cranelift"; then (decision 79's answers) the
tier that compiles while an image runs serves development images only,
macOS first. Decision 79 showed the lowering runs in the process and its
code runs from memory mapped for JIT use. It bound everything before the
image started. This module is what is left of the core: native code that
arrives and leaves while workers run.

## What it is

Today a native module is bound once, in `VM.init`, before any worker
exists. Every table is written with plain stores and never changes
afterwards, except in a stop. Bound methods are roots and their code is
never freed.

A tier that compiles while the image runs needs three things the core
does not have:

1. **Publication**: a method's native code becomes findable while other
   workers send, return and poll.
2. **Several units of code** with one index space for resume points,
   because a return and a frame's marker name a resume point of a caller
   that may be in another unit.
3. **Unbinding and freeing**: in a development image methods are
   replaced all day. Code for a method nobody can run any more is freed,
   and the method stops being a root.

This module builds those three in the core and nothing of the compiler.
Its test vehicle is a module compiled ahead of time whose groups are
bound **one at a time while workers run**, and unbound again. So the
protocol runs in every gate, on Linux and under ThreadSanitizer (the VM's
side), with no JIT memory and no Cranelift in the process. Compiling in
the process and the memory it needs are the next module.

## What is known (check these before building on them)

- The tables, their writers and every reader (collected at f68f9a1,
  `~/kajo-scratch/cranelift-tier/facts.md`). In short:
  - The side table has one 16-byte line per method entry, {activate,
    group}, reserved for the entry table's whole capacity. It never
    grows or moves.
  - A generated send reads `activate` and tail-calls it. A generated
    return reads the caller's `group`, then `rx[pc]`, then
    `kajo_resume[i]` of **its own module**. `nativeResume` in the VM
    reads `group` and then the one module's resume table.
  - `markCaller` writes `nativeMarkerBase + i` into a frame, and it
    lives in a Process's stack across polls and sends. Read on
    2026-12-08: nothing uses the index. `returnSlow` tests only "at
    least `nativeMarkerBase`" and leaves for the driver
    (`interpreterReturnsToNative`), which finds the resume function
    through the frame's method's line again (`nativeResume`). The
    debugger and the saver test the same bound. So a marker is a flag,
    and nothing of a unit is reached through one.
  - After every wrapper native code asks `nativeContinue`, which reads
    the line again (`nativeResume`) and leaves for the interpreter when
    the group is gone. A stop can find a unit's shared function on a
    worker's C stack (the wrapper's caller); after the stop that worker
    runs the rest of that function and no more of the unit, unless the
    line still names it.
  - The interpreter enters native code at a poll
    (`interpreterLeavesForNative`) and at a return to a marked frame. Not
    at a send. So the dispatch loop does not change here.
  - The only unbind is `becomeForward`'s, in its stop.
  - Generated code folds literal oops and selectors as immediates. The
    method's literal frame keeps them alive, so code must not outlive its
    method.
- Decision 79: write access to JIT memory is per thread, so a thread that
  compiles is never a worker. A method takes 0.94 ms to lower without
  Cranelift's verifier (decision 81).
- A method made at run time is old at birth, read-only and pinned for
  good (module 8d). So a method dies only in an old-space cycle, and its
  body never moves.
- Weak slots are cleared and ephemerons fire in the final mark's stop,
  after its work bound is known to hold (the final-mark follow-up).
- Lessons that bind this design (AGENTS.md): a stop is not a resume
  point; a set keyed by where an object lies; every entry state needs
  one owner; lists of heap references kept across a concurrent
  collection; a signal queued for another thread holds what it will
  signal; what other workers can find is complete when it becomes
  findable; a stop per operation is a per-operation cost that grows with
  the workers.

## The protocol, as proposed (the model decides)

**Units.** A unit is one batch of compiled groups: its code, its group
records and a range of the resume table. A module compiled ahead of time
is one unit registered at start.

**One resume table.** A table reserved once, append-only, never moved. A
unit gets a range `[base, base + n)` before its code is made, so `rx`
holds indexes of the one table. It is needed by the generated return,
which indexes the table of its own module with the caller's `rx`, and by
`nativeResume`, which reads the one module's table; a callee in one unit
returns into a caller in another. A marker needs nothing of it (a flag,
above). An ahead-of-time module has base 0 and is alone (open question
2).

**Publishing a group** (by the publisher, which is a VM participant for
the length of the publication and no longer):

1. The request holds a pending root on the method from the moment its
   facts were read.
2. The unit's resume entries and group record are written whole.
3. Under participation the method's content hash is computed again and
   compared; a mismatch drops the request. (The model: comparing only
   when a method epoch moved reaches the same states while the request
   holds its root, so the epoch word is not built; starting positions 7
   and 8.)
4. `line.group` is stored, then `line.activate`, each a release store or
   stronger. (The model: release is enough; the order is a choice, not a
   safety rule.)
5. The method is added to the bound list. The pending root is released.
   The publisher leaves participation with its store buffer empty. (The
   model: without that a line store can land after a stop emptied the
   line.)

Readers stay as they are: plain loads, each later load at an address
computed from the value just loaded. A reader that finds `group` 0
takes the path it takes today for an unbound method.

**Unbinding** has two causes, both in a stop:

- `becomeForward`, as today, and now also the unit's count of live
  groups.
- **Death.** A bound method is not a root. The bound list is processed
  as a weak list in the final mark's stop, where weak slots are cleared:
  a bound method that is not marked has both words of its line cleared,
  leaves the list, and its unit's count falls. The test of "not marked"
  is the weak slots' own: a method made and bound while a cycle marks is
  not in the snapshot and stays. No frame can name a dead method, so no
  worker runs its group's functions; a worker may still be in a shared
  function of the unit on behalf of another group's frame, which keeps
  that group's method and so the unit alive.

**Freeing.** A unit with no live group is retired in that stop. Its
resume range and (in the next module) its code memory are reused only
after every worker has parked once more, an epoch as module 6 has them.
The epoch covers the worker a stop found inside one of the unit's shared
functions: it holds if no path from a wrapper's return to the function's
last instruction polls. Part 1 reads the lowering's shared functions for
that (the `k_` functions of `lower/src/lib.rs`: thirteen when the facts
were collected, `k_send` since) and writes the list down.

## Starting positions (to be measured in part 1; say where one was wrong)

1. Publication needs no lock and no stop: two sequentially consistent
   stores by a participant, with the readers unchanged. The model shows
   it under the store-buffer memory model, and shows a violation for the
   stores in the other order.
2. A reader's later loads are ordered after its first by address
   dependency in the code the lowering emits and in `nativeResume`.
   Read the generated return's instructions to check it.
3. One resume table for all units costs a generated return nothing: the
   table's address is a constant of the process or one load from the
   worker's state. Bound it on `fib`, `sends` and `st-sends` (a return
   through `group->resume` is the other form, one more dependent load).
4. `pollSlow`'s call of `interpreterLeavesForNative` whenever a side
   table exists costs an interpreted run with nothing bound less than
   the spread.
5. Making bound methods weak costs the final mark's stop under 0.1 ms
   for the kernel image's 3554 bound methods.
6. In a development session (the scripted `devsession`, the kernel's
   tests, the tools' tests) fewer than a thousand methods are replaced,
   and the code that would leak without unbinding is the number that
   says whether part 3 can wait.
7. The method epoch is bumped only by stops that already exist
   (`becomeForward`, the install, define, redefine and remove
   primitives); no new stop is needed.
8. The method epoch is not needed at all. Hashing a method again costs
   microseconds against 0.94 ms of lowering, so the publisher compares
   the hash at every publication, under participation, and position 7
   falls away. Measure the hash; the model has the switch.
9. The order of the two line stores does not matter for safety. A worker
   that entered through `activate` and finds `group` empty at its next
   return or wrapper takes the path an unbound frame takes today. If the
   model finds no violation with the order reversed, the rule is
   dropped and said, not kept as a habit; the publishing stores stay
   release or stronger, which the model must show is needed.

## Parts

### Part 1: the model, and measurements; nothing else is built

- The model exists (`models/Sources/NativeTierModel/`, its tests,
  `docs/models/native-tier.md`). Part 1 writes the model-step table
  against the code it will write, reads what leaving participation
  executes (a full fence, or one is added) and the lowering's shared
  functions (no poll between a wrapper's return and the function's end),
  and changes the model in the same commit as any change to the protocol.
- Counting builds, not committed: starting positions 3 to 6.
- The generated return's and send's instructions, in each of the
  lowering's three gate configurations, read for position 2.
- A rule written first for position 3's two forms.

### Part 2: units and publication

The resume table and the unit registry; the group record's resume
indexes as global ones; publication as above (no method epoch, unless
part 1 overturns positions 7 and 8); the
bound list; `kajo run --native <module> --bind-late` (the test vehicle:
the module's groups are published one at a time by a publisher thread
while the program runs); counters on the run line (groups published,
requests dropped, publications that compared a hash); a verifier at
every stop (every bound line's group belongs to a live unit and its
method's hash is the group's; every marker in a stack names a resume
point of a live unit).

### Part 3: unbinding and freeing

Bound methods weak; the bound list in the final mark's stop; unit
retirement and the epoch before reuse; `becomeForward` through the same
path; a retired unit's functions replaced by a trap in the test vehicle,
so that an entry into freed code is a named failure and not a crash
somewhere else; counters (groups unbound by cause, units retired, ranges
reused).

## Tests

- The model's tests: every claim in every configuration under the
  store-buffer model and under sequential consistency; each switch off
  finds its violation.
- Broken variants in the suite as test switches, each failing a verifier
  or a named check: `activate` stored before `group`; a publication with
  no hash comparison after a forwarding stop; a publication outside
  participation; a bound method kept bound after its death; a unit
  reused with no epoch.
- The random programs with late binding and with a method-replacing step
  (a program that recompiles a method it is running elsewhere), in the
  stress configurations, under the interpreter's model.
- The oracle: a run with every group bound late ends with the checksum
  and send count of the same run bound at start.
- The kernel's tests and the tools' tests with late binding.
- Under ThreadSanitizer the VM's side of every publication and unbind.
  The sanitizer does not see generated code; say so where it matters.
- The seeded scheduler: the publication's words are `VMWord`s and so
  scheduling points; the broken orders are searched under seeds.
- `ExtremeIntegerTests`, `SwitchTableTests`, `CoreWordRuleTests` rows
  for what is added.

## The bar

- The model: every claim holds, every switch finds its violation, the
  doc lists what the model found that this brief left to the code.
- With nothing bound late: `interpret` identical instruction for
  instruction (`just arc-check`, the A/B), and a module bound at start
  runs the golden kernels within the spread of the starting commit.
- Late binding: the oracle on twelve kernels at 1 and 8 workers; the
  kernel's and the tools' tests.
- Each broken variant fails its check.
- Counters: no publication took a stop; unbinds by cause; units retired.
- The final mark's stop with 3554 bound methods against the starting
  commit's, by its records.
- `just check`, the core tier, on the final code commit.

## Not in this module

Cranelift in the process, JIT memory and its entitlement, the thread
that compiles, what is compiled and when (the next module, macOS first).
The shells. Release apps: a module linked into an app is bound at start
as today. Any change to what generated code looks like beyond the resume
table's address. x86-64.

## Open questions

1. Does unbinding and freeing ship in this module or the next?
   Recommended: this one. Without it a development session leaks every
   replaced method and its code, and that session is the tier's whole
   use.
2. May a module bound at start and units bound later exist in one
   process? Recommended: not yet. A development image has no module, and
   a Release app has no tier.
3. Who publishes: the thread that compiled, as a participant for the two
   stores, or a worker at its next poll? Recommended: the thread that
   compiled, if the model holds for it; a worker's poll is the fallback
   and costs a queue.
