# The native tier's core: binding and unbinding while workers run

Brief, 2026-12-08, by the main session, written beside the Release
module's size part (the owner, 2026-12-08, on decision 82's fourth
question: "Agree on the others"). The Release module's parts 4 and 5
went first and are built (decisions 84 and 85): the lowering over
Cranelift is the one producer of native code and the C generator is
gone. Part 1 is done (2026-12-08, decision 86, "Part 1 as measured"
below): it measured and built nothing, and it changed four things in the
protocol, marked "(part 1)" below. Part 2 goes to a build agent next and
part 3 after it. Its model is written and run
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
