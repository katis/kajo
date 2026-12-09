# The native tier's core: binding and unbinding while workers run

Brief, 2026-12-08, by the main session, written beside the Release
module's size part (the owner, 2026-12-08, on decision 82's fourth
question: "Agree on the others"). The Release module's parts 4 and 5
went first and are built (decisions 84 and 85): the lowering over
Cranelift is the one producer of native code and the C generator is
gone. Part 1 is done (2026-12-08, decision 86, "Part 1 as measured"
below): it measured and built nothing, and it changed four things in the
protocol, marked "(part 1)" below. Part 2 is built (2026-12-09, decision
87, "Part 2 as built" below): units, the one resume table and
publication while workers run; the core tier `failed=0` on a8da029.
Part 3 is built (2026-12-09, decision 88, "Part 3 as built" below):
unbinding by death and by a forward, retirement and the code epoch; the
core tier `failed=0` on cbbd00b (code 840cf55). The main session's
reading found one fault in it (a retired range given out on a stale
reading of the workers' words, `serviceRetired`), which the follow-up
fixed with its test first (2026-12-09, decision 89, "Part 3's follow-up
as built" below; its core tier read `failed=2` on addcc4e, both failures
on tests it did not touch). The four open questions were answered as recommended on
2026-12-08 ("accept all"). Its model is written and run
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
2). (Part 1: the table has four readers, and each must use the one
table: the generated return, a primitive method's activation,
`k_block_fallback` and `nativeResume`. The two in the middle index their
own module's table with the caller's index today. The table's address
is one load from the worker's state, by position 3's rule.)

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
   line. Part 1: `leaveVM`'s unlock of the safepoint mutex is enough,
   because every stop takes that mutex before it empties a line; no
   fence is added. Two conditions: the line stores come before
   `leaveVM`, and nothing empties a line outside a stop.)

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
  that group's method and so the unit alive. (Part 1: three places run a
  unit's code with no frame of the unit's methods: a primitive method's
  activation inside its wrapper, `k_overflow` and `k_block_fallback`.
  Only the code epoch below covers them.)

**Freeing.** A unit with no live group is retired in that stop. Its
resume range and (in the next module) its code memory are reused only
after a **code epoch** (part 1): every worker has passed a point where
none of a unit's code is on its C stack. Those points are the driver
between native entries, an interpreter poll or park with `inNative` 0,
and `leaveVM`. It is a word of its own, not module 6's epoch: that one
is stored at every poll slow path and every park, inside the wrappers
native code calls, and every pause frees every pending block, so a
worker parked twice in one wrapper call would return into freed code
(the model's `codeEpochOutsideWrappers`).

**The trampoline** (part 1). `kajo_enter`, through which the driver
enters native code, is under every native frame for a whole native run
and no epoch covers it. There is one, in a unit that is never retired
(open question 4).

What part 1 read of the lowering's shared functions (twelve at f68f9a1,
thirteen with `k_send`) is the table in "Part 1 as measured", item 4.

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

The resume table and the unit registry, the table's address in the
worker's state for its four readers (part 1); one enter trampoline that
belongs to no retirable unit; the group record's resume
indexes as global ones; publication as above (no method epoch: part 1
measured the hash at 1.37 µs a method); the
bound list; `kajo run --native <module> --bind-late` (the test vehicle:
the module's groups are published one at a time by a publisher thread
while the program runs); counters on the run line (groups published,
requests dropped, publications that compared a hash); a verifier at
every stop (every bound line's group belongs to a live unit and its
method's hash is the group's; every marker in a stack names a resume
point of a live unit).

### Part 3: unbinding and freeing

Bound methods weak; the bound list in the final mark's stop; unit
retirement and a code epoch of its own before reuse, stored only where
none of a unit's code is under the worker (part 1); `becomeForward`
through the same path; a retired unit's functions replaced by a trap in the test vehicle,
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
  reused with no epoch; a unit reused on module 6's epoch (part 1).
- A test that retires a primitive method's unit while a worker is inside
  its wrapper (part 1).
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

All four were answered as recommended by the owner on 2026-12-08
("accept all", decision 86's answers).

1. Does unbinding and freeing ship in this module or the next?
   Recommended: this one. Without it a development session leaks every
   replaced method and its code, and that session is the tier's whole
   use. (Part 1: about 155 KiB of code a test session; the weak walk
   costs 3.4 µs a final mark.)
2. May a module bound at start and units bound later exist in one
   process? Recommended: not yet. A development image has no module, and
   a Release app has no tier.
3. Who publishes: the thread that compiled, as a participant for the two
   stores, or a worker at its next poll? Recommended: the thread that
   compiled, if the model holds for it; a worker's poll is the fallback
   and costs a queue.
4. Where does the driver's trampoline live (part 1)? Recommended: in one
   unit made at start and never retired; for an ahead-of-time module,
   the module's own. The VM's Swift cannot make a call in the lowering's
   convention, so the VM cannot hold it itself.

## Part 1 as measured

By the build agent, 2026-12-08, from the starting commit d3b3f08 (clean,
nothing unpushed). Nothing under `Sources/`, `lower/`, `Tests/`, `scripts/`
or `apps/` is committed; every changed build is a scratch tree under
`~/kajo-scratch/native-tier-core/trees/` and a diff under `patches/`.
Toolchain: swift.org 6.4.2 (swiftly, first on PATH), Rust 1.100.1 through
each tree's `scripts/lower-build.sh`. Raw files are named relative to
`~/kajo-scratch/native-tier-core/`.

### What changes the protocol or the brief

1. **The code epoch is not module 6's epoch.** Module 6's epoch word is
   stored at every poll slow path and every park (`Relocation/Epoch.swift`,
   `Workers/Poll.swift:23`, `Workers/Safepoint.swift:61`), and both run
   inside wrappers (`nativePollSend`, `nativeInvoke` and the rest reach
   `pollSlow` and `park`); and every pause frees every pending block. A
   worker can park in two stops inside one wrapper call, so with that
   epoch a unit's code would be freed under a worker that returns into it.
   The code epoch counts a worker only at a point with no unit's code
   under it on its C stack: the driver between native entries, an
   interpreter poll or park with `native.inNative == 0`, `leaveVM`. The
   model's new switch `codeEpochOutsideWrappers` off is module 6's epoch
   and finds claim 4 (`runs/model-after.txt`). The brief's "an epoch as
   module 6 has them" is wrong in this sense.
2. **`kajo_enter` is unit code on the C stack for a whole native run**
   (`lower/src/lib.rs:1857-1875`, called by `drive`,
   `Native/NativeInterface.swift:380-385`). No epoch covers it. Part 2 needs
   one enter trampoline that no retirement frees (the VM's own, or a unit
   kept for good).
3. **The resume table has four readers, not two.** Besides the generated
   return and `nativeResume`, the primitive method's activation
   (`lib.rs:1617-1631`) and `k_block_fallback` (`:1552-1568`) index their
   own unit's `kajo_resume` with the *caller's* resume index, which in
   another unit is wrong. All of them must use the one table.
4. **A worker can be inside a unit's code with no frame of any of its
   methods**: inside VT_INVOKE from a primitive method's activation,
   VT_OVERFLOW from `k_overflow`, VT_SPECIAL from `k_block_fallback`. That
   method can be forwarded or die meanwhile (no frame names it), so its
   unit can retire; only the code epoch protects it. The brief's "a worker
   may still be in a shared function on behalf of another group's frame,
   which keeps that group's method and so the unit alive" holds for the
   other shared functions only.
5. **The method epoch is bumped by one stop only**: `becomeForward`, whose
   one production caller is the redefine primitive
   (`ObjectModel/LiveClasses.swift:627`). The install (97, 98), make (143),
   define (145) and remove (147) primitives change no entry's bytes. And
   the hash costs 1.37 µs a method, so the epoch is not needed (position 8).
6. **Leaving participation needs no added fence.** It ends with
   `pthread_mutex_unlock` of the safepoint mutex, a release paired with
   every stopper's lock of the same mutex; what the model calls a fence is
   that pair (item 3 below).
7. The brief counts thirteen shared functions "when the facts were
   collected". There were twelve at f68f9a1; thirteen now with `k_send`,
   which exists only with the cold send helper on (`lowered-subset`); and
   `kajo_enter` beside them.

### The facts (facts.md, collected at f68f9a1), at d3b3f08

| Fact | Now | Where |
|---|---|---|
| `KModule`, 112 bytes | held | `Native/NativeBinding.swift:4-14`, `:30-35` |
| `KGroup`, 56 bytes, sorted by hash, binary search | held | `NativeBinding.swift:15-16`, `:37-40`, `:149-161`; written by `lower/src/lib.rs:1899-1938` |
| `KResume`, 16 bytes, one table a module; the VM through `native.module + ModuleOffset.resume` | held | `NativeInterface.swift:62`; the lowering's `resume_entry` (`lib.rs:991-1000`), a GOT load in the object that ld64 relaxes to `adrp`+`add` in the dylib |
| generated code names its own table "for the return" | incomplete: the primitive activation and `k_block_fallback` read it too, with the caller's index | `lib.rs:1626-1630`, `:1563-1567` |
| side table, 16-byte lines {activate, group}, reserved for the entry table's capacity | held | `NativeBinding.swift:175-176`, `:196`, `:204`, `:212` |
| interface table 16 slots, 14 used | held; the lowering calls 13 (slot 3, `nativeDNU`, is not called) | `NativeInterface.swift:334-358`; `lib.rs:461-473` |
| binding in `VM.init` before the collectors install | held | `Workers/VM.swift:76-86` |
| refusal, then `nativeMethodHash` per method | held | `NativeBinding.swift:131-144`; `NativeLayout.swift:178` |
| write order: activate, group, root; plain stores | held | `NativeBinding.swift:196-199` |
| generated send: probe, `*(NTAB + m)`, tail call or slow | held; a miss goes to `k_send_rest` (the lookup is there), and the cold functions send through `k_send` | `lib.rs:1002-1054`, `:1423-1534` |
| generated return: empty context, caller's line `+ 8`, `rx[pc]`, the resume entry | held | `lib.rs:949-989` |
| `nativeResume` and its three callers | held | `NativeInterface.swift:50-68`, `:85-108`, `:370-399`, `:407-418` |
| `markCaller` writes `nativeMarkerBase + i`; nothing uses the index | held | `NativeInterface.swift:118-132`; `ObjectModel/Frames.swift:196`, `Processes/SavedProcesses.swift:253-257`, `Processes/Debugging.swift:125`, `:139` test the bound only |
| poll to native at `pollSlow`; return to native at `returnSlow` | held | `Workers/Poll.swift:95`; `Frames.swift:196` |
| native frames on the C stack across a wrapper's call | held, and `kajo_enter` under all of them | `lib.rs:1857-1875` |
| bound methods are roots; the only unbind is `becomeForward`'s | held; its one caller is the redefine primitive | `NativeBinding.swift:199`; `ObjectMemory/Become.swift:103-104`; `LiveClasses.swift:627` |
| 97/98, 143, 145-147 hold no native code | held | |
| constants folded (selectors, nil/true/false, the cache hash) | held | `lib.rs:1007`, `:1030` |
| a dylib stays loaded; `unbindNative` at the VM's end | held | `NativeBinding.swift:55-63`, `:220-226` |
| thirteen shared functions at f68f9a1 (the brief) | wrong: twelve then, thirteen now | `git show f68f9a1:lower/src/lib.rs`; `lib.rs:1826-1834` |

### Item 2: the model-step table

In `docs/models/native-tier.md`, "Part 1 of the module: the steps against
the code".

### Item 3: leaving participation

Read in the source (`leaveVM`, `Workers/Safepoint.swift:40-55`) and in
the release disassembly of `kajo` (inlined; `runs/leave-vm.otool.txt`):
`epochQuiesce` (a `stlur`, release), `pthread_mutex_lock` of the safepoint
mutex, `youngLeaveLocked`, `active -= 1` (a plain store under the mutex),
`pthread_cond_broadcast`, `pthread_mutex_unlock`. No `dmb`. The last
ordering operation is the unlock, a release; the publisher's store
buffer is not drained for its own later loads. What claim 3 needs is
weaker: that a stopper which empties the line sees the line stores first.
Every stop's work starts after `stopWorld` (`Safepoint.swift:160-193`)
holds the same mutex and has read `active` and `parked`; the publisher's
decrement of `active` (or its park) is under that mutex, so the
publisher's earlier line stores happen before the stopper's work, and the
stopper's clear is later in their modification order. Part 2 adds no
fence, under two conditions it must keep: the line stores come before
`leaveVM` in program order, and nothing empties a line outside a stop
taken through `stopWorld`. Not verified: `pthread_mutex_unlock`'s own
instructions (it is in the system's shared cache, not disassembled here).

### Item 4: the shared functions

From `lower/src/lib.rs` and the objects' disassembly
(`runs/position2/*.fib.otool.txt`: `blr` counts per function). "Re-reads"
means the wrapper answers through `nativeContinue`, which reads the line
again (`nativeResume`). "Kept by a frame" means the worker runs the
function on behalf of a live frame of a method of the same unit, which can
be neither forwarded (the running-frame rule) nor dead.

| Function | Line | Wrapper | After the wrapper's return | Polls, sends or another wrapper after it? | Unit kept by |
|---|---|---|---|---|---|
| `k_special` | 1376-1382 | VT_SPECIAL (re-reads) | go on: tail call of the caller's continuation; 0: return; a function: tail call | no | a frame |
| `k_exec` | 1384-1391 | VT_EXEC (re-reads) | as `k_special` | no | a frame |
| `k_fail` | 1393-1398 | VT_FAIL (answers nil) | return | no | a frame |
| `k_poll_jump` | 1400-1406 | VT_POLL_JUMP (parks; does not re-read) | go on: tail call of the continuation | no | a frame |
| `k_poll_send` | 1408-1418 | VT_POLL_SEND (parks; does not re-read) | go on: the send count, tail call of `k_send_rest` | **yes**: `k_send_rest` sends and may call VT_LOOKUP and VT_SEND_SLOW, which can poll and park | a frame (the sender's) |
| `k_send` | 1423-1473 | none (tail calls only; defined only with the cold send helper) | | no | a frame |
| `k_send_rest` | 1476-1534 | VT_LOOKUP (`lookupMiss`: no poll, no park, no lock: `Interpreter/Send.swift:236-243`, `Loader/Image.swift:562-583`), then VT_SEND_SLOW (re-reads) | after LOOKUP: the line, then a tail call or **VT_SEND_SLOW**; after SEND_SLOW: return or tail call | after LOOKUP, another wrapper; no stop can find a worker inside LOOKUP | a frame |
| `k_ret_slow` | 1536-1540 | VT_RET (re-reads) | return or tail call | no | a frame |
| `k_overflow` | 1543-1549 | VT_OVERFLOW (re-reads) | return or tail call | no | **the epoch only** (the callee has no frame yet) |
| `k_block_fallback` | 1552-1568 | VT_SPECIAL (re-reads the caller's line) | go on: the caller's resume entry from **this unit's table**, tail call | no | **the epoch only** (a closure holds the block method; a reshape can forward it) |
| `k_store_barriers`, `k_store_conflict` | 1571-1577 | VT_STORE_* (no answer) | `continue_cold`: the frame's line, its group's cold function, no null test | no | a frame |
| `k_remember` | 1578-1582 | VT_REMEMBER | as above | no | a frame |
| `kn_A<k>` of a primitive method | 1617-1631 | VT_INVOKE (re-reads the caller's line) | go on: the caller's resume entry from **this unit's table**, tail call | no | **the epoch only** (no frame of the primitive method) |
| `kajo_enter` | 1857-1875 | the native code itself (`blr`) | return to `drive` | everything | **nothing**: on the stack for the whole native run |

So the premise "no path from a wrapper's return to the function's end
polls" is false for `k_poll_send` and `k_send_rest`, and harmless there: a
live frame keeps their unit. Where only the epoch keeps a unit (`k_overflow`,
`k_block_fallback`, the primitive activation), no path after the wrapper
polls, sends or calls another wrapper. `kajo_enter` needs its own answer
(finding 2).

### Item 5, position 2: held

The generated return and send are the same in `lowered-subset`, `lowered`
and `lowered-plain` (`runs/position2/<config>.fib.otool.txt`; the linked
dylib `lowered.fib.dylib.otool.txt`). The return: `ldr` the caller's method
at `base + callerHdr`, `add` the side table, `ldr [line, #8]` (group),
`ldr [group, #0x20]` (rx), `ldr w, [rx, pc, lsl #2]` (index), the table's
address (a GOT `adrp`+`ldr` in the object, `adrp`+`add` once linked), then
`ldr [table, index, lsl #4]` and `ldr w, [entry, #8]`: each load after the
group's is at an address computed from the value just loaded. The send:
`ldr` the cache entry's method, `ldr [ntab, method]` (activate), `cbz`,
`br`. `nativeResume`, inlined into `nativeContinue`
(`runs/position2/nativeContinue.otool.txt`): the line's group, then
`codeLen`, `depth[pc]`, `rx[pc]` from the group; the resume table's
address from `native.module` (a load independent of the chain), then the
entry at the index just loaded. Held in these binaries; the compiler
promises no dependency (as in the relocation model).

### Item 6, position 3: held (W, one load from the worker)

The rule: `rule.txt`, written 2026-12-08 21:34:41 EET (`rule-time.txt`);
the first number of item 6 was measured at 21:42:36 (`runs/position3/
bench.txt`, its `# start` line). Arms: A and A2 two builds of d3b3f08, W
(`patches/position3-arm-w.diff`), G (`patches/position3-arm-g.diff`); the
product's lowering (`lowered-subset`), aligned `-enable-testing` builds,
ten runs rotated, 1 and 8 workers. Every launch's checksum, sends and
native sends agreed. The table: `runs/position3/read.txt`.

| Row | S | W: median / fastest / cycles / instructions | G: the same |
|---|--:|---|---|
| fib, 1 | 0.010 | 1.007 / 0.998 / 0.994 / 0.992 | 0.998 / 0.995 / 0.995 / 0.992 |
| fib, 8 | 0.054 | 1.019 / 0.994 / 1.006 / 0.993 | 1.011 / 0.996 / 1.003 / 0.993 |
| sends, 1 | 0.010 | 1.000 / 1.001 / 0.999 / 0.998 | 0.997 / 1.000 / 0.998 / 0.998 |
| sends, 8 | 0.011 | 0.922 / 0.999 / 0.981 / 0.998 | 0.946 / 0.999 / 0.989 / 0.998 |
| st-sends, 1 | 0.010 | 0.988 / 0.996 / 0.994 / 0.995 | 0.997 / 0.995 / 0.995 / 0.995 |
| st-sends, 8 | 0.028 | 1.050 / 0.995 / 1.006 / 0.995 (near) | 1.060 / 0.997 / 1.002 / 0.995 (near) |

Both forms cost nothing on every 1-worker row and are "near" on one
8-worker row (a median past the spread, the fastest launch and cycles
not). By the rule, near goes to the simpler form: part 2 builds **W**, the
table's address one load from the worker's state, for every reader of
the resume table (the return, the primitive activation, the block
fallback, `nativeResume`). Clauses: validity met; spread from A against
A2 met; interleaved and rotated met; cycles, instructions and fastest
beside every median met; one and eight workers met; the named row (A
against A2 past 3 percent at 8 workers: `fib` 0.946) is said, and the
decision was read on the 1-worker rows as the rule says. Beside it:
`mediaanalysisd` at 118 percent and `spotlightknowledged` at 92 percent
of a core at the start, `spotlightknowledged` at 99 at the end, load 3.7
to 4.0 (the file's `#` lines): the machine was not quiet.

### Item 7, position 4: held

`patches/position4-table.diff`: an empty side table from the VM's start,
nothing bound, so every budget check calls `interpreterLeavesForNative`.
A, A2 and P, seven runs rotated, the nine golden kernels interpreted, 1
and 8 workers (`runs/position4/read.txt`). Every 1-worker row costs
nothing (medians 0.998 to 1.007 against a spread of 0.010, instructions
within 0.0002); at 8 workers four rows are near (`alloc` fastest 1.033,
`fib` median 1.046 against 0.034, `ivars` 1.012, `walk` fastest 1.011) and
none costs, instructions within 0.0009. Beside it: `spotlightknowledged`
at 98 percent of a core, load 3.5 to 4.7.

### Item 8, position 5: held, 3.4 µs

`patches/count.diff` (the counting build) walks the bound list after the
weak slots in `runFinalMark` when `KAJO_P1_WEAK=1`, testing each entry as
a weak slot is tested and emptying an unmarked one's line (the methods are
still roots, so none is found dead). The st-closures image (kernel and
the closures fixture) with every method bound (`--full`, 3560), `--stress
cycle`, one worker, six launches with the walk off and six with it on,
interleaved; 18 final marks each (`runs/count/final.txt`, raw
`final-0.txt`, `final-1.txt`). The walk took 3.4 µs median, 6.9 µs at
most, for 3560 methods (the bound was 100 µs). The final mark's work to
the weak step's end: median 50 µs off and 61 µs on, each spread over 37
to 85 µs; the difference is inside that spread, and the walk's own time is
the number.

### Item 9, position 6: held

The counting build records every method an install replaces or removes
(`installInDictionary`) and every method `becomeForward` frees. In the
kernel's tests (`kajo test kernel.img`, 271 passed) and the tools' tests
(`kajo test dev.img`, the `tools-test` gate's form, 332 passed): 213
events each, the same list but for one removed method's hash (`runs/
count/replaced-kernel.txt`, `replaced-tools.txt`): 126 removed, 81
forwarded, 6 replaced by an install; 51 distinct methods, 827 bytecode
bytes. Their code under the product configuration: 21 of 213 match a
group of the kernel image's module exactly; the rest, methods the tests
compile, are taken at the median group of like bytecode length from the
same module (`runs/count/leak.txt`, per group sizes in
`groups-kernel-*.txt`): about 153 KiB (subset) and 155 KiB (`--full`) a
test run, against a kernel module of 3.3 MiB (subset) and 11.5 MiB
(full). The scripted `devsession` was read, not run (it needs the Mac
shell built from the counting tree): it replaces about four methods a
session (`benchAnswer`, `failingStep` saved and put back, `undefinedStep`
defined and removed; `apps/Shared/devsession/DevSessionBench.class.st`).
Well under a thousand, as the position said. Note that the "tools' tests"
here are the image's SUnit tests; the Swift `ToolsTests` that drive a real
target were not run.

### Item 10, positions 7 and 8: 7 wrong in its list, 8 held

Stops that would bump a method epoch: only `becomeForward`'s
(`Become.swift:49`), from the redefine primitive (`LiveClasses.swift:627`);
the others the position names change no entry's bytes (finding 5). No
new stop. The hash: `nativeMethodHash` over the st-closures image's 3560
methods, 25 passes in five launches, 4.87 ms a pass median (4.68 to 4.93),
**1.37 µs a method**, 0.15 percent of 0.94 ms of lowering (`runs/count/
hash.txt`, `hash-read.txt`). The comparison is made at every publication
and no method epoch is built.

### Item 11, positions 1 and 9: the model's runs

Before (`runs/model-before.txt`): 11 tests, every claim held in the three
configurations, each switch found its claim. After
(`runs/model-after.txt`, commit 7923afb): 12 tests; the default
configurations reach the same states (17 597, 508 116, 109 012); the new
switch `codeEpochOutsideWrappers` off finds claim 4 in 490 324 states
(finding 1). Position 1 holds as the model has it (release stores, no
lock, no stop); position 9 holds (`activate` first breaks only claim 1,
which is not safety). `just model-check` by hand: 70 tests in five runs,
rc 0 (`runs/model-check.txt`). The Swift tier the tier tool names for a
change under `models/` was not run (the main session's standing
decision: the models package shares no file with the root package).

### Recommendations for parts 2 and 3 (not edits of the brief)

- Part 2: the resume table's address in `NativeWorkerState` (W) for all
  four readers (five as first written; the list above has four); one `enter` trampoline outside every unit; the line stores
  before `leaveVM`, no added fence.
- Part 3: a code epoch word of its own, stored only where no unit code is
  under the worker (finding 1), with the test switch the model now has;
  a broken variant that uses module 6's epoch; a test that retires the
  unit of a primitive method while a worker is inside VT_INVOKE.
- Open question 1: the leak without unbinding is about 155 KiB of code a
  test session, and the weak walk costs 3.4 µs a final mark. Recommended:
  unbinding (both causes) ships in this module, where it is cheap and
  keeps dead methods from being roots; freeing code memory may wait for
  the module that has JIT memory, since the test vehicle's dylib frees
  nothing anyway.

### Not done, not verified

- `pthread_mutex_unlock`'s instructions were not read (shared cache).
- The scripted `devsession` and the Swift `ToolsTests` were not run.
- The leak's bytes for methods outside the kernel module are estimates
  from groups of like bytecode length.
- The machine was not quiet during items 6 and 7 (system indexing at
  about one core).

## Part 2 as built

By the build agent, 2026-12-08, from the starting commit 5efe47d (clean,
nothing unpushed). Toolchain: swift.org 6.4.2 (swiftly, first on PATH),
Rust 1.100.1 through `scripts/lower-build.sh`. Raw files are under
`~/kajo-scratch/native-tier-core/part2/` and named relative to it. The rule
(`rule.txt`) was written at 22:15:22 (`rule-time.txt`), before the first
number it reads (`runs/oracle-beside.txt`, 22:26:14).

### What is not met, said first

- Nothing of the bar is unmet on the tier: the core tier on the final code
  commit a8da029 read `failed=0` in 9103 s
  (`check/gates.log`, last line `check-tier done core failed=0 9103s`;
  part 5's took 8745 s). What follows is what the part does not do.

- **`publishOutsideParticipation` is not found under seeds**: 0 hits in
  2000 seeds (`runs/seeded-search-outside-2000.txt`). Its fault needs a
  whole forwarding stop to run between one publication's hash and its
  line store; the walk that keeps the token nine times in ten rarely gives
  the forwarding thread that long a run at that one point, and when the
  forward runs earlier the request is dropped by its comparison (the
  correct outcome). The unit test forces the order with a hook and fails
  1 of 1 run. The other two variants are found (below).
- **The late-bound oracle does not join `native-golden`**, by the rule: the
  gate took 180 s alone and `native-check.sh late` 150 s (83 percent, the
  bound 25). It runs by hand (`NATIVE_CONFIGS=lowered
  scripts/native-check.sh late`) and as the Swift suite's
  `theRingBoundLateAnswersAsBoundAtStart` and the late random programs in
  every test gate.
- **No method-replacing step in the random programs.** The vehicle's
  requests are fixed at the bind, from a module compiled ahead of time; a
  method made at run time has no group in any unit, and a replaced method
  stays bound (bound methods are roots in this part). The step waits for
  part 3 (unbinding by death, so a replaced method's group leaves) and for
  the next module (a compiler in the process, so a new method gets a
  group). What part 2 does test of replacement is the forward: a forward
  before a publication is dropped by its comparison
  (`aRequestAForwardOvertookIsDroppedByItsComparison`), and one that lands
  inside it waits for the publisher
  (`aForwardWaitsForAPublicationInsideParticipation`).
- The verifier's failures are counted (`nativeVerifierFailures`) and, under
  `Headless`, trap with their message; the tests record and count, so the
  quoted runs below give counts, not the message text.

### What changes the protocol or the brief

Nothing changes the protocol: every step is the model's, in the model's
order (`docs/models/native-tier.md`, "Part 2 of the module: the steps as
built"), so the model's code and tests are unchanged. Three things the
brief left to the code:

1. **A forwarding stop must rewrite the pending roots.** `becomeForward`
   rewrote the root registry, the class table and the heap, never the
   pending roots; a request's root would have named a freed entry after a
   redefine. `forwardPendingRoots` (`Processes/External.swift`) runs after
   the redefine primitive's `becomeForward` (`ObjectModel/LiveClasses.swift`)
   and after the test seam `VM.forwardMethods`. Then the publisher hashes
   the new method and drops the request, which is the model's step.
2. **The verifier needs the group each publication wrote.** Without the
   comparison, a forwarded request and the new method's own request both
   publish into one line; whichever comes second leaves a line that hashes
   right. The bound list keeps each publication's group and the verifier
   fails a line that names another one.
3. **`VMConfig` may not grow.** Its new fields first moved every later
   field of `VMConfig` and `VMState` and 82 functions of the hot path's
   objects differed by an offset (`runs/disasm-1/list.txt`). The units and
   the late-binding settings now sit behind one reference
   (`NativeTierConfig`) in the slot the module had; `runs/disasm-3/` is the
   result (below).

### How the vehicle gets its units

`kajo aot --units N` (and `NativeTest.units` in the tests) splits the
methods a configuration lowers into N units by their hash (`h0 % N`, so
methods of equal content share a unit) and lowers them one after another
into N objects, `kajo_native.o`, `kajo_native.1.o`, ...: unit u gets the
facts' constants `RESUME_BASE` (the sum of the earlier units' resume points)
and `UNIT` u, so its `rx` tables and its shared functions' packed resume
indexes are indexes of the one table. Each object is a dylib; `kajo run`
and `kajo test` take `--native` once per unit, unit 0 first (its
`kajo_enter` is the trampoline), and with `--bind-late` the units' groups
are requested at the VM's start and published one at a time by the
publisher thread while the program runs (`--bind-late-us` microseconds
apart, 0 by default). With `--count-unit-returns` (the lowering's
`LOWER_COUNT_UNIT_RETURNS`, never the product's) every generated return
compares the caller's group record's unit word with its own unit and
counts the crossings in the worker (`W_NCROSS`); the run line's
`nativeCrossUnitReturns` is the counter that shows a return crossed units.

### What was built

- **The one resume table** (`Native/NativeBinding.swift`): reserved once
  for `nativeResumeCapacity` (2^22 entries, 64 MiB of address space),
  never moved; each unit's `KResume` entries are copied into its range
  before any of its groups is findable. Its address is
  `NativeWorkerState.resume` (`W_RESUME`, in the slot the module's
  descriptor had, so no field moves), read by all four readers: the
  generated return, the primitive method's activation and
  `k_block_fallback` (all through `resume_entry`, `lower/src/lib.rs`, one
  `ldr` from the worker in place of a GOT `adrp`+`ldr`), and `nativeResume`.
  A module's descriptor ends with its resume base and unit (interface
  version 2), a group record with its unit (64 bytes).
- **Units**: `NativeUnit` (module, range, groups), the count of units
  registered `NativeUnitsShared.live` (a `VMWord`, a seeded point, a row
  in `CoreWordRuleTests`), the ranges refused when they overlap. Unit 0 is
  registered at the bind and is the trampoline unit (open question 4's
  recommendation): `NativeTierWorker.enter`, a field after
  `Worker.floatPath`, so no offset moves.
- **Publication** (`Native/NativeUnits.swift`, `publishNext`): the steps
  as the protocol says (the request a pending root since the bind, the
  unit's entries and then `live`, `enterVM` by the publisher's own worker
  at index workerCount + 2, the hash compared at every publication,
  `line.group` then `line.activate` as releasing stores, the bound list,
  `leaveVM`). No method epoch, no lock but the pending table's, no stop.
  The publisher is the thread that publishes as a participant (open
  question 3's recommendation): a thread of the VM (`VM.start`) or a test
  calling `VM.publishNativeNext`. A module bound at start and units bound
  later do not share a process (open question 2's recommendation: late
  binding binds every unit late; a bind at start binds every unit at
  start).
- **Readers**: Swift's loads of `line.group` acquire (`nativeGroup`), the
  unbind's stores are relaxed atomics in its stop; generated code is
  unchanged but for the table's address.
- **The verifier at every stop** (`verifyNativeAtStop`, from `stopWorld`
  when the stop verifiers are on): every non-empty bound line names a group
  of a registered unit, the group its publication wrote, with its
  `activate`, on an entry that holds a CompiledMethod whose hash is the
  group's (hashed once per bound method; a bind at start hashed them
  already); every native marker in a Process's stack is an index of a
  registered unit's range.
- **Counters** (the run line, `kajo test`'s native event): `nativeUnits`,
  `nativeBindLate`, `nativeRequests`, `nativeUnitsRegistered`,
  `nativeGroupsPublished`, `nativeRequestsDropped`, `nativeHashCompared`,
  `nativePublishedWhileRunning`, `nativePublicationStops` (counted in
  `stopWorld` when the publisher requests one), `nativeCrossUnitReturns`,
  `nativeVerifies`, `nativeVerifierFailures`; `nativeBound` is the bound
  list's length.
- **Bound methods stay roots**: a bind at start adds registry roots as
  before; a late-bound method keeps its request's pending root.
  `becomeForward` unbinds as before, through relaxed atomic line stores.

### Seams left for part 3

- `ObjectMemory.unbindNative` (`Native/NativeBinding.swift`): the unit's
  count of live groups falls here; retirement when it reaches 0.
- `publishNext` (`Native/NativeUnits.swift`), after the line stores: the
  unit's count of live groups rises here.
- `NativeBoundList` and `NativeBound.handle`: the bound list a final mark's
  stop walks as a weak list (`runFinalMark`, after the weak slots); a dead
  method's line emptied, its pending root released.
- `NativeUnitsShared`: retirement state and the code epoch word go beside
  `live`; `NativeUnit` gains its live-group count.
- `nativeResumeCapacity` and `writeUnitEntries`: a retired range is given
  out again only after the code epoch.
- The driver's trampoline stays unit 0's, which is never retired.

### Tests

All quoted lines are in the files named.

- **The model**: unchanged and run (`just model-check` by hand, rc 0,
  `gates/model-check.txt`).
- **`LateBindingTests`** (`Tests/KajoVMTests/Native/LateBindingTests.swift`):
  the ring of six methods in three units. The oracle at 1 and 4 workers:
  `late-binding ring workers=4 late=true answer=62016 sends=200664
  nativeSends=198112 requests=56 published=56 dropped=0 units=3
  registered=2 cross=152225 stops=0 verifies=0 failures=0`, the sends of
  the run bound at start (`runs/late-tests-2.txt`). Publication while a
  Process runs, the loop ending only after the counter says every request
  is published: `late-binding while-running requests=56 published=56
  whileRunning=56 iterations=77 nativeSends=214532 cross=164810
  toNativeAtPoll=732`. Ranges that overlap are refused; requests and
  late-bound methods survive collections.
- **The broken variants**, each a test switch with its row in
  `SwitchTableTests`, each failing the native verifier
  (`nativeVerifierFailures`) where its correct form reads 0
  (`runs/late-tests-1.txt`, again under the sanitizer in
  `gates/tsan-load-new.txt`):
  - `publishWithoutRecheck` (a forward before the publication): `recheck=true
    dropped=1 nativeVerifierFailures=0`, `recheck=false dropped=0
    nativeVerifierFailures=1` (a line naming a group of another hash or
    another publication's group);
  - `publishOutsideParticipation` (the forward lands between the comparison
    and the line stores, forced by a hook): `outside=false ...
    nativeVerifierFailures=0`, `outside=true ... nativeVerifierFailures=1`
    (a line on an entry that holds no method);
  - `publishLineBeforeUnit` (the unit's entries after the line and after
    leaving; a stop between): `broken=false ... nativeVerifierFailures=0`,
    `broken=true stopsAtLined=2 nativeVerifierFailures=1` (a group of no
    registered unit).
  - `activate` stored before `group` is **not built**: it fails no named
    check. The model finds only claim 1 broken, which is not safety: a frame
    that entered through `activate` and finds `group` empty at its return
    takes the slow return and goes on interpreted, as an unbound frame
    does, and no verifier can tell that from a publication still under way.
- **The random programs bound late** (`randomProgramsAgreeWithTheirModelBoundLate`,
  `Workers/RandomPrograms.swift`): thirty seeds in each of `oneWorker`,
  `eightWorkers`, `stopEveryPoll`, `preemptEveryPoll`, `perturbed`,
  `collectEveryAllocation`, `markingAlwaysOn` and `relocateEveryLiveBlock`,
  three units, the publisher thread with no pause: every answer the
  model's, no publication took a stop, the verifier silent, and per
  configuration publications while workers ran and returns that crossed
  units (`random programs stopEveryPoll late: published=2581
  whileRunning=2574 cross=1373`, `runs/random-late-3.txt`). A first form
  with 10 µs between publications let `perturbed` and
  `relocateEveryLiveBlock` end before any native code ran
  (`runs/random-late-2.txt`); the test drives to the edge now.
- **The late oracle on the twelve golden kernels and the kernel's and the
  tools' tests** (`NATIVE_CONFIGS=lowered scripts/native-check.sh late`,
  `gates/native-late.txt`, 96 s): every kernel bound late at 1 and 8
  workers ends with the checksum and the sends of the same units bound at
  start (`st-closures ok 210210000 ... 8w: late ms 195.5 published 3560
  while running 3548 crossings 59343666`), `crossings ok: 691327663
  returns crossed units over the twelve kernels` (`arith` and `floats`
  cross none: their methods return within a unit); `kernel ok: every test
  passed bound late, 3554 of 3554 requests published, 3550 while running,
  64031800 returns crossed units, no publication took a stop`, `dev ok:
  ... 4490 of 4490`.
- **Under ThreadSanitizer beside twelve busy loops**, the new suites once
  (`gates/tsan-load-new.txt`): `rc=0 s=575 loops_alive_at_end=12/12
  tsan_reports=0`, 13 tests passed. Its first run found a Swift access race
  (the publisher's cursor and the host's read of the thread handle were
  fields of one struct) and hung in the sanitizer's symbolizer against a
  concurrent `dlopen` (`gates/tsan-hang-sample.txt`); the cursor has its
  own allocation since. ThreadSanitizer sees none of the generated code.
- **The seeded scheduler** (`Tests/KajoVMTests/Seeded/SeededVariantTests.swift`,
  three new variants, the publisher on one thread, a forward or two empty
  stops on another, the verifier the check): `publishWithoutRecheck` hits
  200 of 200, `publishLineBeforeUnit` 13 of 200 (first at seed 10),
  `publishOutsideParticipation` 0 of 2000; unbroken 0 failing of 200 each
  (`runs/seeded-search-*.txt`). The gate holds the first two at seeds
  1 to 3 and 8 to 10; `just seeded` rc 0 in 101 s (`gates/seeded-2.txt`;
  its first run by hand failed at once because `script` read a socket for
  its stdin, not the tests: `gates/seeded.txt`).
- `SwitchTableTests` has the three rows, `CoreWordRuleTests` the rows
  `NativeUnitsShared.live` (a point) and `NativeUnitsShared.shutdown`.

### The hot path

- **`interpret` is the start's instruction for instruction**:
  `scripts/disasm-diff.sh` (in the scratch directory) builds both trees as
  `just arc-check` does and compares every function of the objects
  Dispatch, Send, Poll, Frames, Safepoint, Primitives, NativeInterface,
  Special, Interpreter and Run, each disassembled alone with an `adrp`'s
  page and the symbol annotations removed: `functions compared=399
  same=363 differ=36 unpaired=2` (`runs/disasm-3/list.txt`). `interpret`
  (1543 instructions), `pollSlow`, `pollAndSend`, `pollAtJump`,
  `specialSend`, `returnSlow`, `doReturn`, `superSend`, `enterVM`,
  `leaveVM` and `park` are the same. The 36 that differ, each by design:
  `stopWorld` and its 26 specializations (the publisher's stop counter and
  the native verifier), `markCaller`, `nativeResume`, `nativeContinue`,
  `interpreterLeavesForNative` (the acquiring load of the line, the one
  table), `drive` (the trampoline from the worker), and
  `Interpreter.bind`, `init`, `destroy` (units). The two unpaired are
  compiler helpers of `Interpreter.swift`.
- `just arc-check` rc 0 (`gates/arc-check.txt`).
- The product module: `native-golden`, `native-kernel-test` and
  `native-cc` rc 0, `scripts/native-sends.txt` unchanged, and the
  `lowered-subset` text 3 448 660 bytes on the kernel image (3 460 428 at
  the size part's measure, under its ceiling of 3 529 637): one
  instruction fewer at each resume (the table's address is one `ldr` from
  the worker where it was a GOT `adrp` and `ldr`).
- **The layout hash moves** (`W_RESUME` and `W_NCROSS` among the
  constants) and the interface version is 2: a module made by the starting
  commit's `kajo aot` is refused whole: `nativeRefused=interface_version_1,_this_VM's_is_2
  nativeBound=0` (`runs/old-module-refused.txt`).
- The aligned A/B: the rule's item 1b over the tier's own A/B (`check/ab/table.md`)
  against the start measured against itself in a clone of 5efe47d just
  before (`ab-control/table.md`; beside it, the TSan loops' load average
  still falling from 38, no process over 26 percent of a core,
  `runs/ab-control-beside.txt`): no row costs; two are near, `alloc` at 8
  workers (median 1.013, fastest 1.033, instructions 1.005, the clause's
  limit and not past it) and `ivars` at 1 (median 1.002 against a spread
  of 0.001, fastest 1.002, instructions 1.000); `interpret` is the same
  instruction for instruction, so both are placement
  (`runs/ab-read.txt`).

### The tier

The core tier on a8da029, the final code commit
(`check/gates.log`): every gate rc 0, `check-tier done core failed=0
9103s`. Against part 5's (`~/kajo-scratch/cranelift-part-5/check/gates.log`):
`swift-test-load` 616 s against 473 (the new tests: the late random
programs and `LateBindingTests`), `tsan-load` 2789 s against 2844,
`linux` 1027 s against 886, `soak` 253 s against 187, the rest within a
few seconds. The fuzzers built with libFuzzer (`build=ok`, 2.0, 3.2, 0.8
and 1.7 million runs). The matrices: the Mac's oracle ring rows
(`young=stw`) missed 5, 2 and 5 frames of 1200 (part 5's 7, 7 and 10),
the iPhone's 1, 5 and 8 (part 5's 1, 5 and 36), no fallback, no stop
verifier failure; the hog rows miss by design. No new margin is thin
(every `lateBinding.*` wait under 0.01 of its bound, `check/margins.md`).

### Gates by hand before the tier

On ea08156 and later code (`gates/summary.txt`): `arc-check` rc 0, the three
native gates rc 0 (229, 97, 138 s), `native-check.sh late` rc 0 (96 s),
`just seeded` rc 0 (101 s), `just model-check` rc 0, `just ios-check` rc 0,
`just apps` rc 0 (141 s), `scripts/check-tier-test.sh` rc 0, the Linux gate's
`build golden vm-tests` rc 0 (`linux-piece vm-tests rc=0 s=379 tests=547
shards_passed=3/3 rows_skipped=1 findings_skipped=1 failed_tests=0
tsan_reports=0`).

## Part 3 as built

By the build agent, 2026-12-09, from the starting commit bf06a67 (clean,
pushed). Toolchain: swift.org 6.4.2 (swiftly, first on PATH), Rust 1.100.1
through `scripts/lower-build.sh`. Raw files are under
`~/kajo-scratch/native-tier-core/part3/` and named relative to it. The rule
(`rule.txt`) was written at 03:16:14 (`rule-time.txt`), before the first
number it reads (the final mark's launches, `runs/final/beside.txt`,
03:40:05).

### What is not met, said first

- **The final mark's stop was measured with at most 1593 bound methods,
  not 3554.** The rule's setup (st-closures, three units bound late,
  `--stress cycle`, one worker) gives three final marks a launch, all while
  the publisher is still binding; the bound list read 1593 at the last.
  By the rule's text the head does not cost (below); the walk over a full
  kernel image's bound list was part 1's number (3.4 µs for 3560) and was
  not measured again.
- **The stop verifier costs more than the stop's own work.** With the
  kernel image bound late, a stop took 82 to 87 µs with `--verify-level
  off` and 496 to 507 µs with `stops`, idle (`runs/verifier-cost.txt`;
  `stops` turns on every stop verifier, so the native one's share is not
  separated). Beside twelve busy loops the stops spread 169 to 739 µs off
  and 629 to 1817 µs on. By the rule this is said: the verifier, which
  walks every bound method and every Process's frames, belongs at the
  pauses that follow its work (publications, unbinds, reuses), not at
  every stop. Not built here; it is the next module's to decide, since a
  compiler in the process publishes far more often.
- **The kernel's and the tools' tests retire no unit.** With three units
  of the kernel image, every unit keeps methods nobody replaces. Their
  part 1 count of 213 replacements is now: unbound by a forward 15 and by
  death 38 in the kernel's tests, 16 and 42 in the tools' (the rest were
  methods made at run time with no group, or removals of methods never
  bound); 53 and 58 requests were made at run time. No code is freed by
  them, because no unit retired: what would be freed is the unit, and a
  unit's text is about a third of the image's module. st-replace (below)
  is the program that retires units.
- **One test of part 2 failed once on Linux**, in a run by hand after
  part 3's fourth code fix: `groupsArePublishedWhileAProcessRunsThem`
  counted 55 of 56 publications while the Process ran (`whileRunning=55`,
  `gates/linux-4.txt`); it passed in the three Linux runs before it on
  part 3's code. Not counted on the starting commit.
- `publishOutsideParticipation` is still not found under seeds (nobody
  asked).

### What changes the protocol or the brief

1. **The code epoch's word is stored only in the driver**, around a native
   entry: E then the word just before the call, quiescent just after it
   (`codeEpochEnterNative`, `codeEpochLeaveNative`, `drive`). A worker has
   a unit's code on its C stack exactly between the two, so the brief's
   other points (a poll or park with `inNative` 0, `leaveVM`, `enterVM`'s 0
   then E) need no store: the word is already quiescent there. `enterVM`'s
   0-first, module 6's rule, is not needed: the relocator reads epoch
   words while a worker enters, but a retirement happens in a stop, and a
   native entry cannot straddle a stop (no poll between the line's load,
   the word's store and the call), so a worker that entered before the
   stop stored its word before it, and the publisher learns of the
   retirement through the unit's state the stop wrote. `pollSlow`, `park`,
   `enterVM` and `leaveVM` are the start's instruction for instruction.
2. **A worker that never leaves native code passes a point at its next
   native poll**: while a reuse waits (`codeEpochWanted` holds the
   retirement's E), `nativePollJump` and `nativePollSend` send a worker
   whose word is at or below it back to the driver (`nativeEpochWanted`),
   which stores the word anew and enters again. The bound is one poll
   countdown; measured 0.7 to 1.8 ms on the Mac and 7.9 ms on Linux
   against the rule's 1 s.
3. **A publication re-reads its unit's state under participation**: a stop
   may retire the unit after the publisher chose it. The request then goes
   to the range's next generation. The model gives each publication a unit
   of its own, so this step is below its grain; the argument is the hash
   comparison's.
4. **A range changes hands inside participation** (the next generation's
   entries, its state, the old unit's state): outside it a stop read a
   range half given out (the Linux gate, first form).
5. **Bound at start, methods stay roots**; only late-bound methods are
   weak (a Release app binds at start and never replaces a method). A
   forward unbinds in both.
6. **Lines are emptied at an unbind, not pointed at a trap**; the trap is
   in the retired range's resume entries, which nothing reaches once the
   lines are empty. The entries are checked by the verifier.

The model's code and tests do not change; its doc has "Part 3 of the
module: the steps as built" (`docs/models/native-tier.md`).

### How the vehicle retires and reuses

- **Later generations.** `kajo aot --units N --generations G` lowers every
  unit but unit 0 G - 1 more times, each copy with the same methods, the
  same range of the one resume table and a unit number of its own (files
  after the N units). `--unit-class <Class>` (repeatable) puts the methods
  of the classes named alone in units 1 and up. The binding knows a later
  generation by its range and its groups' hashes (`bindNative`); later
  generations bind only late. No fact is added: `FACTS_VERSION` stays 1.
- **Requests made at run time.** The install primitive (97) asks
  `nativeRequestAtInstall` for the installed method and the block methods
  of its literal frame; one whose content a unit of generation 0 has
  becomes a request with a pending root, queued under `requestLock` (which
  wakes the publisher).
- **Where a request goes** (`resolve`). Into the range's holder when it is
  registered; a request made at run time waits for the range's next
  generation when one exists and the holder has live groups (code made
  later goes into a later unit, as a compiler in the process makes a new
  one); once another unit holds the range, or the holder is empty, it
  goes in. A holder that retired defers the request to its next
  generation, or drops it when there is none (`nativeRequestsNoUnit`).
- **Retirement** (`retireUnit`, in the stop whose unbind emptied the
  unit's last line): the unit's state `retired`, E recorded and bumped,
  the trap (`kajo_native_retired_trap`, a named fatal error) written over
  every entry of its range, the publisher woken. Never unit 0 (the
  trampoline's), never without a publisher.
- **Reuse** (`serviceRetired`, the publisher, never waiting itself): once
  every worker's word is quiescent or past the retirement's E, inside
  participation, the next generation's entries over the range, its state
  `registered`, the old unit `released`; the waiting requests ready. With
  no later generation the range stays the trap's (`nativeRangesReleased`).
  While a retirement waits, the publisher thread waits 100 µs at a time;
  idle, it waits untimed on `requestCond`.
- **The counters that show a retirement with a worker in native code**:
  `nativeRetiredWhileInNative` (a worker parked inside a wrapper at the
  retirement's stop), `nativeCodeEpochWaits` with `nativeCodeEpochWaitMs`
  and `nativeCodeEpochWaitMaxMs`, and `nativeEpochLeaves`.

### What was built

- The bound list is a weak list (`nativeDeathPass`,
  `Native/NativeRetirement.swift`): in the final mark's stop after its
  commit point and its weak slots, by `isUnmarkedSnapshotEntry`
  (`nativeDeathsAtFinalMark`, `Marking/FinalMark.swift`), and in the
  stop-the-world mark after its weak slots (`ObjectMemory.mark`, through
  `CollectorState.nativeDeaths`). A late-bound method's pending root goes
  at publication. `becomeForward` unbinds through `ObjectMemory.unbindNative`'s
  hook (`nativeUnbindForward`). Every unbind: the line's two words
  emptied, the method out of the list (`NativeBoundList.remove`, with an
  index by oop), its unit's count down (`NativeUnitLife.groups`), the unit
  retired at 0.
- Each unit's life (`NativeUnitLife`: `state`, a `VMWord`; `groups`,
  `retiredAt`, `retiredStop`), the code epoch (`NativeBinding.codeEpochNow`,
  a `VMWord`), a word per worker of the table
  (`NativeBinding.codeEpochWords`, `NativeTierWorker.codeEpoch`, each a
  `VMWord` on a line of its own), `codeEpochWanted`; rows in
  `CoreWordRuleTests`.
- The verifier at every stop gains: no bound line of a retired unit, no
  bound entry with an empty line, each unit's count against the bound
  list, a publisher for every retired unit, the trap in every range no
  registered unit holds, every reuse since the last stop past its epoch;
  and, after each death pass, no frame of any Process (up to its saved
  sp, as `gatherRoots` scans) runs a method it unbound. Its last messages
  are kept (`VM.nativeVerifierMessages`).
- Four broken variants, held by `NativeTierConfig` as
  `NativeTierTestSwitches` (a field more in `VMTestSwitches` moved every
  later field of `VMConfig` and `VMState` by 8 bytes, and `pollSlow`,
  `park`, `enterVM`, `leaveVM` with them: `runs/disasm-1/list.txt`), a
  seventh struct in `SwitchTableTests`.
- Counters on the run line and in `kajo test`'s native event:
  `nativeUnboundForward`, `nativeUnboundDeath`, `nativeUnitsRetired`,
  `nativeRetiredWhileInNative`, `nativeRangesReused`,
  `nativeRangesReleased`, `nativeCodeEpochWaits`, `nativeCodeEpochWaitMs`,
  `nativeCodeEpochWaitMaxMs`, `nativeEpochLeaves`,
  `nativeRequestsAtRunTime`, `nativeRequestsDeferred`,
  `nativeRequestsNoUnit`, `nativeRequestsAlreadyBound`,
  `nativeRetiredUnitList`.
- Test seams: `VM.replaceMethods(_:)` and `replaceMethods(selectors:)` (a
  copy installed as the install primitive does, in a stop, with no
  allocation that falls back to a collection), `unbindNativeForTest`,
  `setNativeWrapperHook` with `parkIfStopRequested(worker:)` (a hook
  inside VT_INVOKE, VT_OVERFLOW and VT_SPECIAL),
  `serviceNativeRetired`, `nativeUnitStates`, `nativeUnitGroups`,
  `nativeCodeEpochWord(worker:)`.
- The late check (`scripts/native-check.sh late`) gains st-replace
  (`Tests/KajoVMTests/Fixtures/smalltalk/replace/`: Process 0 recompiles a
  ring of six methods thirty times from their sources while the others run
  it, in units of four generations) and the kernel's and the tools' tests'
  unbinds and retirements with the text bytes of the retired units. It is
  the gate `native-late` (`scripts/gates-lib.sh`), in the weekly run
  (`scripts/weekly.sh`), in no tier, owed by a change of
  `scripts/native-check.sh` (`scripts/check-tier.sh`;
  `scripts/check-tier-test.sh` checks the three).

### Tests (quoted lines from the files named)

- **RetirementTests** (`Tests/KajoVMTests/Native/RetirementTests.swift`,
  13 tests; `runs/retire-tests-7.txt`): death retires and reuses
  (`unboundDeath=6 retired=2 reused=2`, the ring then answers 15504 with
  native sends); a forward retires (`unboundForward=3 retired=1 reused=1`);
  part 2's stale entry (below); a publication into a unit that retired
  meanwhile goes to its next generation (`retired=1 reused=1 deferred=2`,
  verifier silent); a retirement with worker 1 inside VT_INVOKE,
  VT_OVERFLOW and k_block_fallback's VT_SPECIAL: `retiredWhileInNative=1
  reusedInside=0 reusedAtReturn=0 reusedAfter=1 epochWaits=1`, each; a
  retirement while a worker runs a native loop: `s=0.0017 bound=1.0
  leaves=1 preemptions=0 ... epochWaits=1` (the rule's item 3: met; 0.0079
  s on Linux); the race (four Processes run the ring and a native loop of
  unit 0 while the test replaces the ring's six methods and collects
  every 20 ms): `rounds=3 ... retired=4 retiredWhileInNative=4 reused=4
  leaves=8 ... stops=0`, every answer right.
- **Part 2's stale entry**, the test written first: with the forward's
  removal from the bound list taken out by hand, the copy that took the
  forwarded method's entry read `the bound line of entry 6768 names a group
  other than the one its publication wrote (unit 0)` beside `the bound line
  of entry 6768 is empty: unbound without leaving the bound list`
  (`runs/stale-entry-without-fix.txt`); with it, 0 failures. It cannot run
  on the starting commit, which has no request at run time.
- **The broken variants** (`NativeTierTestSwitches`, rows in
  `SwitchTableTests`), each failing the native verifier:
  - `nativeDeathKeepsLine`: `nativeVerifierFailures=2 ... the bound line
    of entry 6688 is on an entry that holds no method` (0 in order);
  - `nativeReuseWithoutCodeEpoch`: `reusedInside=1 ... the range of unit 1
    (retired at code epoch 1) was given to unit 4 while worker 1's code
    epoch word read 1`;
  - `nativeReuseOnStopEpoch` (two stops in one VT_INVOKE call): the same
    message;
  - `nativeDeathBeforeBound`: `nativeVerifierFailures=65 ... method 3520
    was unbound by death before the final mark's bound held, and is
    marked` (0 in order).
- **The random programs bound late with the method-replacing step**
  (`randomProgramsAgreeWithTheirModelReplacingMethods`, ten seeds in each
  of the eight stress configurations; the program's four helpers in units
  1 and 2 of three generations; a thread replaces them and collects while
  the program runs): every answer the model's; per configuration, e.g.
  `collectEveryAllocation replacing: ... unboundDeath=55 retired=50
  reused=35 retiredWhileInNative=15`. Part 2's test is unchanged beside
  it. The step first ran while `Runtime.stop` checked the heap, and the
  heap verifier read the step's allocations as corruption; it is joined
  before anything is read now.
- **The seeded scheduler**: four variants, each searched over seeds 1 to
  200 (`runs/seeded-search-*.txt`): `nativeReuseWithoutCodeEpoch` 80 hits,
  `nativeReuseOnStopEpoch` 22, `nativeDeathKeepsLine` 200,
  `nativeDeathBeforeBound` 108, each first at seed 1, 0 of 200 failing
  unbroken; the gate holds them at seeds 1 to 3. Part 3's points moved
  `publishLineBeforeUnit`'s first failing seed from 10 to 6 (10 hits of
  200); the gate holds it at 4 to 6.
- **Under ThreadSanitizer beside twelve busy loops**, the new suites once
  (`gates/tsan-load-new.txt`): `rc=0 s=571 loops_alive_at_end=12/12
  tsan_reports=0`, 26 tests.
- **The late check** (`check/native-late.txt`, the tier's run): `st-replace
  ok 1w: checksum 29610 as interpreted, units 9, unbound by death 180,
  retired 6 (6 with a worker in native code), ranges reused 6, ... epoch
  waits 3 (longest 0.311 ms)`; `st-replace ok 8w: checksum 572250 ...
  retired 6 (4 with a worker in native code), ranges reused 6`; the twelve
  kernels as part 2 had them; `kernel ok: every test passed bound late,
  3607 published of 3554 requests at the bind and 53 at run time ...;
  unbound by a forward 15, by death 38, units retired 0`.

### The hot path and the measurements

- **`interpret` is the start's instruction for instruction.** The
  disassembly diff (`runs/disasm-2/list.txt`): `functions compared=401
  same=392 differ=9 unpaired=3`. `interpret`, `pollSlow`, `park`,
  `enterVM`, `leaveVM`, `pollAndSend`, `specialSend`, `returnSlow`,
  `doReturn` and every `stopWorld` are the same. The nine that differ, by
  design: `drive` (the code epoch's two stores), `nativePollJump` and
  `nativePollSend` (the epoch's leave), `nativeInvoke`, `nativeOverflow`
  and `nativeSpecial` (the test hook, one load and a branch when it is
  nil), and `Interpreter.bind`, `init`, `destroy` (the binding's new
  fields). Unpaired: `nativeWrapperHookAt` (new) and two specializations
  of `stopWorld` that the two builds number differently. The first diff
  (`runs/disasm-1/list.txt`, 61 differing) found the switches' offset
  move. `just arc-check`: `names: 162 of 162 found`.
- **The aligned A/B** (the tier's, `check/ab/table.md`) read against the
  start against itself (`ab-control/table.md`, a clone of bf06a67 run
  before the tier) by the rule's item 1b (`runs/ab-read.txt`): no row
  costs. Near on the median alone: `alloc` 1w 1.005, `st-ivars` 1w 1.002,
  `st-sends` 1w 1.003, each with instructions 1.000 and `interpret` the
  same, so placement. `alloc` at 8 workers read 1.010 against the
  control's own 1.012: inside the spread.
- **A module bound at start**: the three native gates rc 0,
  `scripts/native-sends.txt` unchanged, the size ceiling held.
- **The final mark's stop** (`runs/final/read.txt`, the rule's item 2):
  the weak step's median 16.4 µs on the head against 11.5 µs on the start
  (the walk 4.9 µs, the bound 100 µs: met); the work to the sweep's setup
  105.6 µs against 100.8 µs (the bound 100 µs plus the start's spread of
  9.6 µs: met). Three final marks a launch, six launches a side, at most
  1593 bound methods (above). Beside it: load 2.4 to 3.5, mediaanalysisd
  at 31 percent of a core at the end (`runs/final/beside.txt`).
- No publication and no retirement took a stop of its own:
  `nativePublicationStops` 0 in every test and run (a reuse runs inside the
  publisher's participation, never a stop).

### The tier

The core tier on cbbd00b (`check/gates.log`): `check-tier done core
failed=0 9158s` (part 2's 9103 s), 23 gates, `native-late` among them
(owed by the change of `scripts/native-check.sh`). cbbd00b is a doc
commit; its code is 840cf55's, the final code commit (`git diff 840cf55
cbbd00b` names two docs). Against part 2's `gates.log`: `swift-test-load`
601 s (616), `tsan-load` 2806 s (2789), `soak` 274 s (253: the random
programs with the replacing step, about 20 s), `test-release` 222 s
(198), `linux` 1066 s of 3600 (1027), `native-late` 150 s (new here),
`seeded` 44 s and `arc-check` 7 s (214 and 62: builds the by-hand runs had
made), the rest within a few seconds. Test counts: the VM shard 555 (542),
the random shard 5 (4). No margin THIN (`check/margins.md`). The matrices:
the Mac's oracle ring rows (`young=stw`) missed 6, 8 and 1 frames of 1200
(part 2's 5, 2 and 5), the iPhone's 0, 6 and 7 (1, 5 and 8), one iPhone
`mainload` row under `young=stw` missed 2; no launch failed, no checksum
wrong, no fallback; the hog rows miss by design. The Linux pieces:
`vm-tests ... failed_tests=0 ... findings_skipped=1` and `vm-tests-load
... loops_alive=12/12`.

### Gates by hand before the tier

On 840cf55 and cbbd00b (`gates/summary.txt`, the last block): `seeded`
rc 0, `arc-check` rc 0, the three native gates rc 0, `native-late` rc 0,
`model-check` rc 0, `ios-check` rc 0, `apps` rc 0, `check-tier-test` rc 0,
the Linux gate's `build golden vm-tests` rc 0 (`vm-tests ... tests=561
shards_passed=3/3 ... failed_tests=0`). Earlier runs of the Linux gate on
part 3's code found three faults, each fixed (above): the trap's address
(a first guess, kept: it was not the cause), the range half given out
outside participation, the requests that waited for an empty holder.

### Not verified, found and not this part's

- `groupsArePublishedWhileAProcessRunsThem` (part 2's) read 55 of 56
  publications while running in one Linux run by hand (1 of the 5 Linux
  runs of part 3's code); not counted on the start.
- Read, not shown: the install primitive's dictionary and the make
  primitive's objects are allocated inside their stops through
  `ObjectMemory.allocate`, whose fallback collects with only the call's
  extra roots, not the stop's (a Process's stack is not among them). The
  test seam allocates with no fallback (`tryAllocateAny`).
- Read, not shown: VT_OVERFLOW and VT_SPECIAL hold the callee's or the
  block's raw method oop across `stackOverflow` and `specialSend`; a
  forward or a death there would free it under the wrapper whatever the
  code epoch does. The tests of those two wrappers unbind with the test's
  seam, which keeps the method.
- The verifier at every stop costs 5 to 6 times the stop's own work idle
  (above).
- Linux: KajoVM's warnings of the known kind are 38 (36 before): two more
  `unsafe String(format:)` in the run line's fields.
- The trap was never entered: nothing reaches a retired range once its
  lines are empty, and no test could make an entry into it without a
  crash; the verifier checks that every free range holds it.

### Open questions (each with a recommendation; the owner's)

1. Does the native verifier move from every stop to the pauses that
   follow its work (a publication, an unbind, a reuse)? Recommended: yes,
   in the module that compiles in the process (it publishes far more
   often); measured here at 5 to 6 times a stop's own work.
2. Does a request made at run time keep waiting for the range's next
   generation while the holder has live groups? Recommended: yes for the
   vehicle; the next module makes a new unit per batch and the question
   becomes how many units a range may have.
3. Are bound-at-start methods to stay roots? Recommended: yes (a Release
   app never replaces a method).

## Part 3's follow-up as built

By a build agent, 2026-12-09, from the starting commit 0110a25 (clean,
pushed; part 3 recorded as decision 88). Toolchain: swift.org 6.4.2
(swiftly, first on PATH), Rust 1.100.1 through `scripts/lower-build.sh`.
Raw files are under `~/kajo-scratch/native-tier-core/part3-followup/` and
named relative to it. The rule (`rule.txt`) was written at 2026-12-09
08:19:23 (`rule-time.txt`), before any number it reads; part 3's rule is
copied unchanged beside it (`part3-rule-copy.txt`).

### Item 1: a retired range given out on a stale reading

**Shown, then fixed.** `serviceRetired` read the workers' code epoch words
once, at the first retired unit of its pass, and judged every later unit
of the pass by that reading. The forcing test
(`aUnitRetiredDuringThePublishersPassIsJudgedByWordsReadAfterIt`,
`Tests/KajoVMTests/Native/RetirementTests.swift`) needs a point between
two units: a publisher hook's new point, `NativePublishPoint.serviced`,
called after each retired unit's range was handled, outside
participation. Unit 1 retires with no worker inside native code; at
`.serviced` for unit 1 (the reading already taken), the hook spawns
`deep: 3000`, waits until worker 1 is stopped inside VT_OVERFLOW for
`leaf:` (unit 2's code on its C stack), and retires unit 2 in a host stop.
On 0110a25 with only the hook added (`runs/item1-seam-only.diff`), the
test failed (`runs/item1-seam-only.txt`):

    retirement between-units oneReading=false fired=true inside=true reusedBefore=0 reusedWhileInside=2 unit2WhileInside=3 ... nativeVerifierFailures=0 ...
    Expectation failed: r.reusedWhileInside == 1 && r.secondStateWhileInside == NativeUnitState.retired
    ↳ unit 2's range was given out while worker 1 was inside its code

Unit 2's range was released (state 3) with worker 1 inside its code, and
the verifier was silent. With the fix (`runs/item1-commit.txt`):

    retirement between-units oneReading=false fired=true inside=true reusedBefore=0 reusedWhileInside=1 unit2WhileInside=2 reusedAfter=2 answer=4501500 nativeVerifierFailures=0 ... epochWaits=1 ...

- **The fix** (`Native/NativeRetirement.swift`, `serviceRetired`): the
  words are read for each unit, by `smallestCodeEpochWord`, after the
  acquiring load of that unit's state. Why that is late enough: the stop
  that retired the unit stored `retired` with a releasing store while
  every worker was parked. A worker that entered native code before the
  stop stored its word before it parked (no poll lies between the load of
  E, the word's store and the native call, `drive`), and its park and the
  stop's release order that store before the state's store; the
  publisher's acquiring load of the state then makes that word, or a later
  one, visible to the reading after it. A worker that enters after the
  stop loads E past the retirement's (the stop bumped E with a releasing
  store before any worker ran again). So the reading sees every worker
  that can have the unit's code on its stack.
- **The verifier.** The reuse check compared the reading the publisher
  decided by (`NativeReuse.smallestWord`) with the retirement's E: it
  finds a decision made against the words (the switches
  `nativeReuseWithoutCodeEpoch`, `nativeReuseOnStopEpoch`) and cannot see a
  stale reading of a quiescent worker. The publisher is a participant at
  the reuse, so the words are now read again there, inside participation,
  and recorded with the reuse (`NativeReuse.wordAtReuse`,
  `workerAtReuse`); the next stop fails a reuse whose word read at or
  below the retirement's E ("... was given to unit N with worker W inside
  its code: its code epoch word read V at the reuse"). A word at or below
  E there can only be a worker that entered before the retirement and is
  still inside: no later entry stores one. Neither check sees a worker
  that was inside at the decision and left before the reuse (wrong by its
  reading, safe by its time; the first check names it). Both checks are
  said beside them in `verifyNativeAtStop`.
- **The broken variant** `nativeReuseOneReading`
  (`NativeTierTestSwitches`, its row in `SwitchTableTests`) restores the
  one reading. `readOnceForThePassTheSecondUnitsRangeIsGivenOutUnderAWorkerInside`:

      retirement between-units oneReading=true fired=true inside=true reusedBefore=0 reusedWhileInside=2 unit2WhileInside=3 reusedAfter=2 answer=4501500 nativeVerifierFailures=1 ... messages=the range of unit 2 (retired at code epoch 2) was given to unit 5 with worker 1 inside its code: its code epoch word read 2 at the reuse

  The new check fails it; the old check alone was silent on the same
  order (the seam-only run above: `nativeVerifierFailures=0`).
- **Under seeds** (`SeededVariant.nativeReuseOneReading`: worker 1 runs
  the ring of units 1 and 2 while one thread retires unit 1 and then unit
  2, each in a stop of its own, and another asks for the ranges twice):
  **not found in seeds 1 to 200** (`runs/seeded-search-nativeReuseOneReading-2.txt`:
  `hits=0 of=200`, 0 of 200 failing unbroken). The window needs the one
  reading to find worker 1 outside native code, then its entry into unit
  2's code and unit 2's retirement before the publisher reads that unit's
  state; the forcing test holds the variant. The variant has no row in
  `variantGateSeeds` (said beside the table).
- **Found on the way: the verifier's marker check was wrong under
  retirement.** The first search read 6 failing seeds of 200 with the
  switch off (`runs/seeded-search-nativeReuseOneReading.txt`); the replay
  of seed 71 (`runs/seeded-replay-71.txt`) named `a native marker 162 in a
  frame of record 0 names no registered unit's range`. Part 2's check
  required a marker to lie in a registered unit's range; a marker is a flag
  (`returnSlow` takes any marker to the driver, which reads the caller's
  line again; generated code never indexes the table by one), and a frame
  marked before its caller's unit retired keeps a marker into a retired or
  released range. The check now asks that the index lie in some unit's
  range (`verifyNativeAtStop`). After it: 0 of 200 unbroken, every other
  variant's gate seeds still found.

**The readings that a stop can make stale**, in `serviceRetired`,
`publishNext`, `resolve` and `publisherLoop` (a stop can fall anywhere
the publisher is not a participant: everywhere in these functions outside
`enterVM` ... `leaveVM`, including inside `enterVM` while it waits for a
stop to end; never between `enterVM` and `leaveVM`):

| Value | Read where | Used where | What a stop in between can change | Why the use is right |
|---|---|---|---|---|
| the workers' code epoch words (`smallestCodeEpochWord`) | `serviceRetired`, once at the first retired unit (0110a25) | the decision for every later unit, outside participation, then the reuse after `enterVM` | retire a later unit while a worker it read as quiescent is inside that unit's code | **changed**: read per unit after the unit's state; the decision stays right through `enterVM`, since no worker can store a word at or below a retirement's E after it |
| a unit's state | `serviceRetired`'s loop condition, per unit (acquiring) | the decision, and the reuse inside participation | nothing for this unit: only the publisher moves `retired` to `released` | monotone; a stop during an earlier unit's `enterVM` can retire a unit of a lower index, which this pass no longer visits: `retireUnit` wakes the publisher (`wakePublisher`), and the loop's next pass sees it |
| `retiredAt` of a unit | `serviceRetired`, after its state | the decision and the reuse record | nothing: written once, in the retiring stop | |
| `wanted` (the smallest E still waited for) | accumulated over the pass | stored into `codeEpochWanted` at the end | a stop can retire a unit the pass did not visit | the wake above starts another pass, which sets it |
| `range`, `next` of a unit | `serviceRetired`, `resolve` | the reuse, the deferral | nothing: set at the bind | |
| the holder of a range (`own.holder`) | `resolve` | the target unit | nothing: the publisher's own state | |
| the holder's state | `resolve` (acquiring), outside participation | the target; then `publishNext` after `enterVM` | retire the holder (its last line emptied) | `publishNext` reads the state again inside participation and defers the request (part 3, unchanged) |
| the holder's live groups | `resolve` (relaxed), outside participation | whether a run-time request waits for the next generation | lower it (an unbind) | read above 0 and lowered to 0 in a stop: that stop retires the holder, and the request waits for the next generation, which the retirement makes free; read 0: no unbind can lower it and only the publisher raises it, so the request goes in and the state check under participation stands |
| the request's method (the pending root's value) | `publishNext`, at `.requested` (the hook only) and again after `enterVM` | the line stores, the bound list | forward the method (the pending root is rewritten) | read again inside participation, where no stop falls before the line stores (part 2) |
| the group of the target unit | `resolve` | the line stores | nothing: a group record of a module, constant while the unit is registered, which is checked inside participation | |
| `waiting` (`codeEpochWanted != 0`) | `publisherLoop`, before `requestLock` | the choice of a 100 µs or an untimed wait | retire a unit | `retireUnit` sets `wake` under `requestLock`, and the loop waits only when `wake` is clear under that lock; `codeEpochWanted` is written by the publisher alone |
| the shutdown flag, `queue.items` | `publisherLoop`, under `requestLock` | the wait | nothing a stop does | |

**The model.** Two retirements in one pass are outside its grain, and its
code and tests are unchanged (`docs/models/native-tier.md`, "Part 3's
follow-up: two retirements in one pass"): it holds one method, so at most
one unit retires in a run, and its reuse is one step that reads `needs`
and gives the range out together. A second unit is not a small change (a
second bound method that dies or is forwarded, a reading step apart from
the give-out step, `needs` kept per retirement).

### Item 2: a wrapper's raw method oop across a stop

How the interpreter's own send keeps its method across the three calls
(`Interpreter/Send.swift`): `send` finds the method in the lookup cache or
by `lookupMiss` (the receiver's class's dictionary) and passes the raw oop
to `invoke`, which passes it to `primitiveSend` or `activate`; `activate`
and `activateClosure` pass it to `stackOverflow` when the frame does not
fit. Nothing roots it until `activate` stores it in the new frame
(`hdr[Frame.method] = method`), which `gatherRoots` scans to the saved sp
and a forwarding stop rewrites. `save` before a primitive records the
caller's registers (`regs.method` is the caller's method). So the
interpreter is safe exactly where no stop can fall between the lookup and
the frame, and the native wrappers call the same three functions with the
same raw oop, taken from the same cache: they have the same root at the
same time.

- **VT_OVERFLOW (`nativeOverflow`): refuted.** `stackOverflow` has no
  point where a stop can fall: `grown` saves the registers and calls
  `growStack` (`Processes/StackGrowth.swift`), which mallocs a segment and
  takes the scheduler lock (no poll, no park, no heap allocation); then
  `activate` or `activateClosure` push the frame; the failure path's
  `Machine.fail` records an error. After it the callee is in that frame.
  The wrapper reads the raw oop afterwards only for the test hook. The
  test `aCalleeReplacedWhileAWorkerIsInsideVTOverflowIsHeldByItsFrame`
  stops worker 1 inside the wrapper (the hook, the only stop inside it),
  replaces `leaf:` in its class so that nothing but the frame holds the
  old method, and collects: `retirement death-inside=overflow
  answer=4501500 survived=true landed=false tries=200
  heapVerifierFailures=0 ... unboundDeath=0` (`runs/item2-death-1.txt`):
  the old `leaf:` survives with its line, no copy of `spin:` takes its
  entry, the Process answers right. A forward cannot land there in the
  product: the redefine primitive refuses while a frame runs a method of
  the class (`frameHolding`, `ObjectModel/LiveClasses.swift`); the seam
  `VM.forwardMethods` has no such rule, and a first form of this test
  that forwarded `leaf:` through it with the frame live tripped an
  assertion in `ObjectMemory.load` (`runs/item2-forward-2.txt`): that is
  the seam's misuse, not a path of the product.
- **VT_SPECIAL (`nativeSpecial`): refuted.** The block oop is computed
  only when a test hook is set and is read only by the hook.
  `specialSend` takes no method: a closure's `value` either runs
  `activateClosure` at once (no stop before the frame) or sends through
  `send(... poll: true)`, whose poll (`pollAndSend`) may park, after which
  the registers are restored and the send looks the primitive up again;
  the value primitive's `activateClosure` then reads the receiver from the
  stack (`(r.sp - argc).pointee`) and the block method from the closure
  (`ObjectModel/Closures.swift`, the first lines of `activateClosure`).
  The closure is on the stack, a root a forward rewrites. No new test:
  the hook's stop is after the frame exists, where the frame holds the
  block method, as for VT_OVERFLOW.
- **VT_INVOKE (`nativeInvoke`): read, not shown, not refuted.**
  `primitiveSend` uses the method after the primitive returns when it
  fails (`om.count(of: om.load(Oop(raw: method), MethodLayout.bytecodes))`
  and `activate(... method ...)`) and when it records an error
  (`om.load(Oop(raw: method), MethodLayout.selector)`), and a primitive
  can stop or park in between (an install, a make, a definition, `become:`,
  an instance walk, a polled byte primitive). No root holds the method
  during the primitive: no frame exists yet, `regs.method` is the
  caller's, and `frameHolding` does not see a method with no frame. A
  death needs the method removed from its class and a cycle completed
  while the primitive is inside; a forward needs a redefinition while it
  is inside. The interpreter's own send has exactly the same exposure
  (the same function, the same argument), older than this module; part 3
  removed the registry root that a late-bound primitive method had until
  then. Not shown here: it needs a primitive that stops behind another
  worker's stop and then fails (an install into a class whose dictionary
  would pass `Header.maxSlots` is refused inside the stop), with the other
  stop removing and collecting the method; no seam reaches that order
  without a change inside `primitiveSend`. The fix would hold the method
  where the stop's roots are gathered and a forwarding stop rewrites, for
  the primitive's length, and read it back after: inside `primitiveSend`
  (the interpreter's path too) or a root slot of the worker's state added
  to `gatherRoots`. Both touch what the brief reserves; left as a
  decision.

### Item 4: the install and make primitives' allocation inside their stop

- **Primitive 97 (install): shown.** `installInDictionary`
  (`ObjectModel/ObjectModelPrimitives.swift`) allocates the new method
  dictionary inside the install's stop with `om.allocate(...,
  extraRoots: [cls, sel, method])`; its fallback `collect(extraRoots:)`
  runs the promote-all hook with those roots only (`promoteAllForOldSpace`
  uses `extra ?? gatherRoots`, and `extra` is given) and marks from the
  class table, the registry and those roots. A Process's stack and the
  workers' registers are not among them. The test
  `anObjectHeldOnlyByAStackSurvivesAnInstallWhoseAllocationCollects`
  (`Tests/KajoVMTests/ObjectModel/InstallRootsTests.swift`, by hand with
  `KAJO_INSTALL_ROOTS_BY_HAND=1`) forces the fallback with the object
  memory's stress flag `collectAtEveryAllocation` (the same
  `collect(extraRoots:)` a full heap runs): a Process holds a new Array
  only in a temp and spins; another installs a method; the first then
  reads its Array (`runs/item4-shown.txt`):

      install-roots: held=true installed=true collections=2 answer=@1 error=Optional(primitiveFailed #at: (receiver MethodDictionary) primitive 1 in UndefinedObject>>holder at pc 43) verifierFailures=0 reports=[]

  The Array was freed and its entry reused by the new MethodDictionary;
  no verifier said so. The test fails and stays out of the gates until a
  module fixes it.
- **Primitive 143 (make): refuted.** `primMakeMethod` passes the stop's
  roots to the method heap (`roots: stop.roots() + [c.receiver, c.arg0]`,
  `ObjectModel/LiveMethods.swift`), and `LiveMethodHeap` gives them to
  every `om.allocate` as extra roots.

### Item 5: the native-loop test's bound

**What the 235 ms were.** Part 3's tier line
(`part3/check/swift-test-load.txt`): `s=0.2352 bound=1.0 leaves=1
preemptions=0 iterations=146611 ... epochWaits=1`. One leave at a native
poll, no preemption, one wait for the code epoch: the protocol did what it
does alone, once. The loop's work between two polls is one poll countdown
(microseconds; the run made 146611 iterations in all), so the 235 ms were
time in which the worker or the publisher thread did not run: the tier's
shards beside twelve default-QoS loops. The line carried no split. It does
now (`stopS`, the unbind's stop; `epochWaitMaxMs`, the publisher's wait
from its first sight of the retirement to the release): six runs beside
twelve loops and the Linux count in Docker (`runs/item5-loaded.txt`) read
2.5 to 8.5 ms in all, the stop 0.7 to 1.9 ms, the epoch wait 1.7 to 4.7
ms, `leaves=1 preemptions=0` each.

**The assertion now** (`nativeLoopRetirement`, `RetirementTests.swift`):
an order. A publisher hook at `.serviced` for unit 1 reads worker 1's code
epoch word the first time the unit reads released; the test asserts that
word is past the retirement's E (`wordAtRelease > retiredAt`: the worker
had left the code it was in and entered again), `leaves > 0` and
`preemptions == 0`. The wait ends on the release or on a quiet stretch in
which worker 1's word did not change (60 s, 600 s under the sanitizer);
the quiet stretch prints as `retirement.nativeLoop` (kind quiet) and the
total as `retirement.nativeLoop.total` (kind time). Alone
(`runs/item5-1.txt`): `noLeave=false reused=true s=0.0014 stopS=0.0008
epochWaitMaxMs=0.799 quietS=0.0006 quietBound=60.0 retiredAt=1
wordAtRelease=2 leaves=1 preemptions=0`.

**The broken form**: the switch `nativeNoEpochLeave`
(`NativeTierTestSwitches`, its row in `SwitchTableTests`; `VM.init` does
not give the workers the wanted epoch, so `nativeEpochWanted` never asks
them to leave). `withNoLeaveAtANativePollTheRangeWaitsForTheLoopToEnd`
runs the same body with a 2 s quiet bound: `noLeave=true reused=false
s=2.0010 ... quietS=2.0003 quietBound=2.0 ... leaves=0 preemptions=0 ...
reusedAtEnd=1`: the wait ended on its quiet bound with no release and no
leave, and the range went once the loop ended.

### Item 6: the final mark's stop with a whole image's bound list

By part 3's rule, item 2, unchanged (`part3-rule-copy.txt`), with this
follow-up's rule item 3 for the setup: the st-closures image (the kernel
and the closures fixture) lowered in three units with every method
(`kajo aot --units 3 --no-subset`: 3560 methods; part 3's product
configuration lowered 1593), bound late, `--stress cycle`, one worker.
Both trees (`git archive` of bf06a67 and of the head) carry part 3's
measurement print (`part3/patches/final-print.py`) and one more patch,
never committed (`patches/wait-published.py`): `--stress cycle` starts no
marking cycle until the publisher thread has published or dropped every
request of the bind (a flag the publisher loop sets when its first
`publishNext` finds nothing). Every final mark read has 3560 bound methods
(three a launch, six launches a side, interleaved start/head; 18 s from
09:17:56, load average 4.6 falling to 4.1 after the Linux counts; beside
it the owner's lghub_updater at 24 to 26 percent of a core and trustd at
2 to 19 percent; `runs/final/beside.txt`, `runs/final/read.txt`):

- the weak step's median: 19.7 µs on the head against 10.5 µs on bf06a67;
  the walk of 3560 bound methods 9.3 µs (bound 100 µs: met; part 1's
  number was 3.4 µs for 3560);
- the work to the sweep's setup: 107.6 µs against 97.4 µs, a difference of
  10.2 µs against the bound of 100 µs plus bf06a67's spread of 19.6 µs:
  met.

An unread trial launch of each side, run while the Linux counts ran,
read weak steps of 16 to 156 µs (`runs/final-trial/`): the machine's load
moves this number more than the walk does.

### Item 3: `groupsArePublishedWhileAProcessRunsThem` on Linux

**The rule** (`rule.txt` item 2, written before any count): counted only in
the Linux gate's own layout (`scripts/linux.sh vm-tests` of a tree,
`KAJO_TEST_SIZE` unset), at most ten runs: three on bf06a67, three on
0110a25, four on the head after the change; a run fails the test when its
log records an issue in it or its line reads `whileRunning` below
`requests`; the head must read 0 of 4.

**The counts** (`runs/linux/`, each run's whole `vm-tests.log` kept as
`<label>-<n>-vm-tests.log`): bf06a67 0 of 3, 0110a25 0 of 3, the head 0
of 4 (`whileRunning=56` of 56 in all ten; every run `failed_tests=0`). The
failure part 3 saw once (55 of 56) did not come in six runs before the
change, so "thin before" is not said, and the cause below is a reading:
no forcing condition was built.

**What the test asserted and what makes it true now.** It asserted that
every publication found a worker inside the VM (the counter
`nativePublishedWhileRunning` counts a publication when `othersInside`,
the safepoint's `active` less the publisher, is above 0). It did not make
that order: `unitRuntime` started the VM, and with it the publisher
thread, before the test spawned the Process. Worker 1 entered the VM at
its thread's start, found nothing ready and left; the publisher's wait
for "a worker inside" (`publisherLoop`, polling `othersInside` every 50
µs) could be met by that brief entry or by the spawn's own host entry,
and its first publication could then find nobody inside. The test now
spawns the Process before the VM starts (`start: false`, spawn,
`rt.start()`): worker 1's first entry finds it ready, and since the loop
never waits and a preempted Process is ready again at once, worker 1
stays inside until the test sets global 11, after the last publication.
The assertion is unchanged.

### The hot path

- **The disassembly diff** (`scripts/disasm-diff.sh`, part 3's, on `git
  clone --local` trees of 0110a25 and of 2348ce6, the final code commit;
  `runs/disasm-1/list.txt`, 08:46:47, after the commit at 08:39:04):
  `functions compared=404 same=404 differ=0 unpaired=0`. `interpret`,
  `pollSlow`, `park`, `parkLocked`, `enterVM` and `leaveVM` among them. No
  hot-path object changed: the follow-up's code is in `serviceRetired`,
  `verifyNativeAtStop` and `VM.init`, none of them in the objects the
  diff reads. `just arc-check`: `names: 162 of 162 found`.
- **The aligned A/B** (the tier's, `check/ab/table.md`) read by part 3's
  rule item 1b against part 3's control (`part3/ab-control/table.md`):
  no row costs. Near on the median alone at 1 worker: `st-closures` 1.009
  (control 0.999; fastest launch 1.006) and `st-sends` 1.010 (control
  1.000; fastest 1.002), each with instructions 1.000, the code identical:
  placement. At 8 workers the rows spread as the control's did (`sends`
  1.068, `st-ivars` 1.074; the control had `st-sends` 1.071 and `ivars`
  1.057), instructions at most 1.002: no row decides. `alloc` at 8
  workers 1.002 (control 1.012).
- **A module bound at start**: the three native gates rc 0 (by hand and in
  the tier), `scripts/native-sends.txt` unchanged, the product module's
  text 3 448 660 bytes under the ceiling of 3 529 637.

### The tier

The core tier on addcc4e, whose code is 2348ce6's (the commits after it
are docs): `check-tier done core failed=2 8865s`
(`check/gates.log`; part 3's 9158 s). 21 gates; every gate but two rc 0
and `leftover=0`. The two, neither on a test this follow-up wrote or
changed, counted under the rule's addendum (written at 12:34:18, after
`gates.log` and before any count; `runs/thin/`):

- `swift-test-load`, the compiler shard:
  `ServeSignalTests.aServingTargetEndsInOrderOnASignal(SIGTERM)`:
  `serve-signal SIGTERM status=15 reason=signal ms=45 socket_left=true`.
  Beside twelve loops, 0 of 10 on the head and 0 of 10 on 0110a25. Read:
  `serveTarget` (`Sources/kajo/main.swift`) prints the address and token
  lines and serves before it sets SIGTERM and SIGINT to be ignored and
  makes their sources; a client can open, evaluate and send the signal
  inside that window, and the default action ends the process. Under load
  the main thread can be off the CPU between the token line and
  `signal(SIGTERM, SIG_IGN)`. Older than this follow-up (decision 69's
  code), not changed here.
- `tsan-load`, the random shard: `randomProgramsAgreeWithTheirModel
  (exhaustedReserveOffload)`, `taken > 0` read 0. Under the sanitizer
  beside twelve loops, the head 0 of 2 and 0110a25 2 of 2. Read: under
  the sanitizer the configuration runs 10 small seeds, and the assertion
  is that one of them scavenged; nothing drives a program to fill a
  nursery, so it rests on the seeds' sizes and the load. (Corrected by
  the main session: the tally is `exhaustedScavenges`, a stop-the-world
  scavenge that kept objects in place because promotion found no block,
  not any scavenge.) The prompt's
  known thin `exhaustedReserve` is the same assertion.

Against part 3's `gates.log`: `swift-test-load` 558 s (601), `tsan-load`
2839 s (2806), `soak` 281 s (274), `test-release` 201 s (222), `linux` 997
s of 3600 (1066), `seeded` 44 s and `arc-check` 7 s on builds the by-hand
runs made (207 s and 64 s by hand), the rest within a few seconds. What the
new tests cost: the VM shard 560 tests (555), the new RetirementTests
cases about 3 s in a plain build (the broken native-loop variant's 2 s
quiet bound the most), under 2 s more under the sanitizer. Test counts:
the compiler shard 182, the tools 39, Linux 566 (`vm-tests ...
failed_tests=0 ... findings_skipped=1`, `vm-tests-load ... loops_alive=12/12
... findings_skipped=0`: the piece whose log can lack lines). The margins
(`check/margins.md`): one THIN, `relocation.runKernel.true.stw` 724 of
900 s under the loaded sanitizer (part 3 read 614), not this follow-up's;
every new margin under 0.01 of its bound. The matrices: no launch failed,
no checksum wrong, no fallback; the Mac's oracle ring rows (`young=stw`)
missed 2, 8 and 5 frames of 1200 (part 3's 6, 8 and 1) and one storm row
under `young=stw` 1; the iPhone's ring rows 2, 6 and 2 (part 3's 0, 6 and
7); the hog rows miss by design.

### Gates by hand, after the last code commit

On 19a6e7e (code 2348ce6, committed at 08:39:04), one after another from
09:18:29 (`gates/summary.txt`): `arc-check` rc 0, `native-golden` rc 0,
`native-kernel-test` rc 0, `native-cc` rc 0, `native-late` rc 0 (09:29:02;
`st-replace ok 1w: checksum 29610 as interpreted, units 9, unbound by
death 180, retired 6 (6 with a worker in native code), ranges reused 6`,
and at 8 workers `retired 6 (4 with a worker in native code), ranges
reused 6`, as part 3's; the kernel's tests `units retired 0`), `seeded`
rc 0 (seven old and four of part 3's variants at their gate seeds, the
new variant 0 of 20 unbroken), `model-check` rc 0 (12 tests in 2 suites),
`ios-check` rc 0, `apps` rc 0, the Linux gate's `build golden vm-tests`
rc 0 (`kernels=22 lowered=10`; `tests=566 ... failed_tests=0`). The new
and changed suites under ThreadSanitizer beside twelve busy loops
(`gates/tsan-load-new.txt`, 10:05:52): `rc=0 s=43 loops_alive_at_end=12/12
tsan_reports=0`, 29 tests. No gate script changed, so `check-tier-test`
was not owed.

### Not met, not verified, found

- **VT_INVOKE is neither shown nor refuted** (item 2 above): the method a
  primitive was invoked for is used after the primitive, which can stop,
  with no root; the interpreter has the same exposure; the fix is a
  decision.
- **The tier's two failures** are not this follow-up's by their counts
  (above); the tier was not run again.
- **`nativeReuseOneReading` is not found under seeds** in 200 (the forcing
  test holds it).
- **Item 3's cause is a reading**: the failure did not come in six runs
  before the change, and no forcing condition was built.
- **Item 4 is shown with a stress flag**, not with a heap filled by a
  program: the flag runs the same `collect(extraRoots:)` call a full
  heap's fallback runs.
- The model was not changed (item 1's second unit is not a small change).
- Found: the verifier's marker check was wrong under retirement (fixed,
  item 1); `kajo serve` ignores SIGTERM only after it serves (above); the
  random programs' "a seed scavenged" rests on ten small seeds under the
  sanitizer (above).

### Open questions (each with a recommendation; the owner's)

1. Does a module hold a primitive's method where the stop's roots are
   gathered and a forwarding stop rewrites, for the primitive's length
   (VT_INVOKE and the interpreter's `primitiveSend` alike)? Recommended:
   yes, with the install primitive's roots (item 4) in the same module,
   since both are "what a stop inside a primitive does not see"; its
   first part builds the forcing test for each.
2. Does `kajo serve` ignore SIGTERM and SIGINT before it prints its
   address? Recommended: yes, a small follow-up with the forcing test (a
   signal sent at the token line).
