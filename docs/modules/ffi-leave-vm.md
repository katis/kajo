# Calling C, part 3: the VM does not wait for a C call

## Status

Briefed 2026-12-17 by the main session, after part 2
(`docs/modules/ffi-buffers.md`, decision 122). The owner the same day, on
the main session's account of how Go makes a system call beside this
project's earlier plan (a helper thread for calls that block): "The Go
approach does sound good." Built by a build agent; nothing is built yet.

## What it is

Today a C function that takes a second holds up every Process for that
second: a stop of the world waits for the call, a young collection waits
for the calling worker's epoch word, a host that enters the VM waits, and
a function that waits for something another Kajo Process does can wait for
ever. After this part:

- a call runs on the worker's own thread, as today;
- while it is in C the worker counts as stopped: collections, marking and
  stops go on without it, and it waits at the door when it comes back
  during a stop;
- when every worker that could run Kajo code is in C and Processes are
  ready, another thread takes over until one comes back;
- nothing changes for the author of a binding. There is no "blocking"
  kind to declare.

## What is known

From the reader's facts (`~/kajo-scratch/ffi/leave-vm/facts.md`, read at
8ec77e0; letters and numbers are its own; check one before building on
it) and the main session's reading of the same code:

- A stop waits while `parked + 1 < active` and never looks at
  `blocking[]`, so a worker in C is waited for (A7). Young rounds already
  go on without it: an opener acknowledges for it and scans its stack from
  the flushed registers (A14, B13). What waits there is the epoch word,
  which the region keeps (`waitEpoch`, A16).
- **The young model already has the wanted stop**: its `worldCanStop`
  counts a blocking worker as stopped; the code does not (H2). Its switch
  `blockingRegionsKeepEpoch` off is the wanted epoch rule; it breaks claim
  4 only because the model's region holds a body pointer, and its end
  stores E with no 0 before it, which the code's rule needs (H1, A3).
- With part 2 no argument of a call is a body pointer the epoch protects:
  copies are in C memory and a run never moves (S3).
- A stop gathers the roots of a running Process from its worker's saved
  registers (E3, `gatherRoots`), so a worker that is away with its Process
  still on it has its stack scanned. `runningOn` stays; a young collection
  leaves such a record to the proxy's scan, which the blocking mark asks
  for (E3).
- Ready queues are global; nothing is queued on a worker (E6). The worker
  count and every per-worker table are fixed at `VM.init`, and the threads
  start in `VM.start` (E1, E2). The default is one background worker.
- A worker that comes back after stops has to do what `enterVM` and a
  park do: wait while a stop is requested, count itself, 0 then E into its
  epoch word, flush its lookup caches (`noteEpoch`), and bump the token
  that lets native code go on inline (B6, B8).
- A call made from compiled code keeps the code epoch for its length:
  the reuse of a retired range waits for it, and the compile thread then
  wakes every 100 µs (B9, B10, J1).
- A stop may now exchange or free what a call names. Today's reasons that
  it cannot are "every stop waits for a call" (D3, D4, C1); each place
  that says so is a place to read again.
- `VM.shutdown` joins the workers with no bound (D8). `awaitUnwinding`
  cuts a Process off after about a second, its exit blocks not run (F3).
- The save waits until no other worker that runs Processes is inside
  (G1), and a Process inside a primitive cannot be saved (G3).
- No seeded scenario and no random program makes a foreign call (H8). The
  engine a host hands the VM is made of closures, so a test in
  `KajoVMTests` can hand it one written in Swift.

## Starting positions (say where one was wrong)

1. **Away is a state of its own**, made from the blocking region and used
   by the foreign call only. The other blocking regions (a library's
   opening, the save's write, the shell's and the view's calls, the client
   transport) keep today's region and today's reasons; the doc lists them
   and why.
2. **Leaving.** Under the safepoint mutex, owed rounds served first: the
   worker is marked blocking (the openers' proxy and its scan go on as
   now) and no longer counted in `active`; a stopper waiting for it is
   woken. Its epoch word is quiescent. `inside` stays set, so that the save
   still sees it. The Process stays the worker's.
3. **Coming back.** Under the mutex: wait while a stop is requested or
   runs, count in `active`, clear the mark; then the epoch word as
   `enterVM` stores it, the caches and the token as a park leaves them.
   Nothing of the heap is read before that.
4. **What the call holds across C** is a short list, in the doc, each with
   who keeps it right: the arguments (173: the sender's stack; 176: a
   pending root for every object among them, an address too, where part 2
   rooted only buffers), the binding's method, the entry and its signature,
   the uses counted on an `ExternalBytes`, the C memory of the copies. After
   the call everything else is read again.
5. **A direct buffer stays its object's body.** It never moves, and a root
   keeps it alive. A `become:`, a reshape or a forward that names an object
   whose body C holds is refused with a line that says so (a counted list
   of such objects, asked in the stop); refusing is simpler than following.
6. **A stop and a save read such a buffer while C writes it.** For the
   collector it holds no references. A save waits for the calls, as today,
   because a Process in C cannot be saved; the doc says so.
7. **Another thread takes over.** The VM is made with a few spare workers
   (8 unless measured otherwise), their tables reserved and no thread or
   nursery memory used until one is needed. Never more than the asked
   number of background workers run Kajo code at once, but for the moment
   a call comes back: then the extra one goes idle at its next poll.
8. **Who notices.** Not the calling worker, whose calls are mostly 80 ns.
   One watcher thread, asleep with no timer while nobody is in C beside
   ready work. It is woken when a worker goes to C while work is ready, or
   work becomes ready while too few workers run, at most once until it
   sleeps again; while that lasts it looks every half millisecond or so,
   and a call it has seen twice gets a spare in its place. An idle VM wakes
   nothing (the rule of AGENTS.md).
9. **The main worker is never replaced.** A C call on it holds the user
   interface, as any long turn does; the rest of the VM goes on. Calls to
   the main thread from another Process are a later part.
10. **Ending a Process that is in C.** Nobody can stop C. `terminate`
    asks, waits its usual second, and answers false with the function's
    name; the Process is not cut off: when C returns it runs its exit
    blocks and ends. Today's cut-off skips them.
11. **Ending a VM with a call in C**: the close waits its quiet bound, then
    gives up with the function's name, frees nothing C may touch, and says
    so in its report; it never hangs.
12. **The price.** The region's two lock pairs are 19 ns of a call's 83.
    This part may keep them. A lock-free form (a state word a stopper
    claims with a compare-and-swap, as Go's) is priced by the model's work
    and named, not built, unless the locked form makes a call slower than
    part 2's.

## Parts, in order

**1. The model, before any code.** The young-collection model gains a call
that goes away: marked, not counted, quiescent, its Process's stack
scanned by proxy; stops that promote, free and forward while it is away;
its return during a round, during a stop, and after one. It holds no body
pointer across. The claims that stand there must hold, and each rule of
position 3 switched off must find its violation. The save-hold model gets
a worker that is away with a Process. Findings go into
`docs/models/young-collection.md` and `save-hold.md`.

**2. The table**: every mechanism that reads or changes what a worker or a
call holds (stop by stop, round by round, verifier by verifier), and why
it is right while the worker is away. Committed before the code. Part 2's
table of the direct buffer is revised with it: its column of reasons rests
on "a stop waits".

**3. Leaving and coming back** (positions 1 to 6).

**4. The spare worker and the watcher** (positions 7 to 9).

**5. Ending** (positions 10 and 11).

**6. What the earlier tests worked around** (below), the price, the page
for the binding's author.

## Tests (before the code where possible)

- **A stop during a held call returns at once**: a host's inspection, a
  full collection, a marking cycle's final mark, an install of a method, a
  redefined class, each while C holds; the call's answer and buffers right
  after. They wait for ever on the starting commit (a bounded wait says
  so).
- **Come back during a stop**: the worker waits at the door; held by a
  hook in the stop's work.
- **Collections go on**: other Processes allocate many nurseries while one
  call is held; the starting commit stalls.
- **Two Processes that meet in C**: one reads a pipe, another writes it
  later, with one background worker and with eight; and the same with the
  reader on every worker.
- **Every worker in C and work ready**: it runs; when the calls return, no
  more than the asked number of workers run Kajo code (counted); spares go
  idle and wake nothing (wake-ups of an idle VM counted, as the idle test
  does).
- **What a call holds**: each entry of position 4 dropped everywhere else
  while C holds, full collections run, entries reused; a young `ExternalBytes`
  named only by an address in 176's Array; a binding compiled again and
  removed while its call is out; `become:` both ways of a held buffer
  refused.
- **From compiled code**: the caller native, stops and a replaced method
  while C holds; the continuation is right (the token), the old code's
  range not reused under it.
- **Ending**: terminate, twice, while C holds: it answers within its bound,
  the Process runs its exit blocks after C returns and ends; a close while
  C holds gives its report and does not hang; one after C returned is as
  before.
- **A save while C holds** waits, and is right after.
- **The random programs make foreign calls**, through an engine in Swift
  that sleeps, yields or returns at once by the seed, with buffers of each
  path, in every configuration, natively and under the hot JIT.
- **Seeded**: a scenario with a call that goes away, and a variant for
  each rule of position 3.
- **Broken variants** in the suite where they damage nothing: no wait at
  the door, no 0 before E, no flush of the caches, not scanned by proxy,
  still counted as active. Each names the check it fails.
- **The workarounds go**: `ForeignDirectTests`, `ForeignMemoryTests` and
  `ForeignCallTests.aStopWaitsForACallAndNamesItsWorker` were written
  around "a stop waits"; the first two run with the concurrent marker and
  host entries, the third turns round.
- A test built narrower than its line here is said as narrower.

## The bar

- A held call adds nothing to a stop: time to safepoint with one worker in
  C for the whole run beside the same run without it.
- A call of `labs` no slower than part 2's 83 ns by more than 3 percent;
  1 KiB and 1 MiB of `crc32` inside part 2's spread.
- `interpret` and every checked function of the hot path the same, or each
  difference named with its reason. The A/B beside its control.
- An idle VM wakes as often as before: never.
- Both kernel test runs at `--verify-level all` right, one under
  `--foreign check`; the Mac and iPhone matrices level.
- The core tier `failed=0` on the final code commit.

## Rules of the house that bind here

`docs/PROCESS.md`'s constraints. A new way of quiescing the VM is a new
protocol: the model first. Every wait inside the VM is a place a stop must
reach, and every wait has its wake listed. A struct the hot path reads
through does not grow. A thread that never wakes by itself when idle. What
a stop does that nothing expected while a primitive ran is listed before
it is allowed (decision 90). From parts 1 and 2: try the work with small
programs before handing it back; what is checked is what is used, never
the heap read a second time.

## Not in this module

errno, calls made on the main thread for another Process, a view of a part
of a buffer, callbacks, structures, apps and the iPhone, task groups, the
other blocking regions, a lock-free region.

## Deliverables

The models and their docs, the code and its tests, "As built" at this
file's end, the author's page (`docs/modules/ffi-call.md`), ADR 0017's
"Built" note, the files under `~/kajo-scratch/ffi/leave-vm/`, the
hand-back's map.

## Open questions (build the recommended option)

1. Does `terminate` wait for C, however long? Recommended: no; it answers
   false after its usual bound, names the function, and the Process ends
   by itself, properly, when C returns. A task group, later, waits for it.
2. Does a save wait for C? Recommended: yes, as today.
3. How many spare workers? Recommended: 8; with all of them in C too, the
   rest waits, and a counter says it happened.
4. May a buffer C holds be exchanged with `become:`? Recommended: no, it is
   refused with its reason.

## As built

Built by a build agent from 2026-12-17, on 091593e. What is not met is said
first in each part and gathered at the end ("Not met").

### Part 1: the models

The young-collection model has a call that goes away, stops in four steps
(request, stop, work, release), a promote-all and a forward among a stop's
works, a lookup cache line and a ninth claim, nothing runs during a stop
(`docs/models/young-collection.md`, "Calling C, part 3"). The save-hold
model has a worker away with its Process (`docs/models/save-hold.md`). The
earlier configurations keep their state counts. `just model-check`: 110
tests, every one passing (`~/kajo-scratch/ffi/leave-vm/part1/model-check.txt`).

Each rule of position 3 switched off finds its violation, with one place
where the model says the brief's picture was wrong:

- not scanned by proxy: claim 1 (70 steps);
- still counted as active: deadlock (the call waits for a stop);
- no wait at the door: claim 9;
- no flush of the cache line: claim 1;
- the epoch word kept while away (today's region): deadlock with a
  collection the call waits for;
- **no 0 before E: holds in the young model.** Its rounds order a return
  (a drain round follows the copy and counts the returned worker), so the
  0 is the relocator's rule, not young collection's. The relocation
  model's `enterVM` is the door's epoch steps exactly, and without the 0
  it frees a block under the returning worker's pointer (42 steps;
  `theAwayCallsReturnNeedsTheZero`). The code keeps the 0.
- the token is not modelled apart: it is bumped by the same `noteEpoch`
  as the flush, and its broken variant is the code's (`goOnIgnoresStops`).

### Part 2: the table (written before part 3's code)

Read at 33beb05 (the code is 091593e's). "Away" is the state of a worker in
a C call after this part: not counted in `active`, marked blocking for the
young rounds, `inside` still set, its epoch word quiescent, its Process
still its own (`runningOn`, `current`), its registers flushed by
`primitiveSend`'s `save` before the primitive. While away, its thread
touches nothing of the VM: only its own C stack (the arena, the argument
array, Swift locals: the `ForeignEntry`, the closures), the C memory of the
copies, and the bodies of the direct buffers. It comes back through the
door (part 3) before it reads anything else.

**Stops.**

| mechanism | what it reads or writes of an away worker or its call | why it is right while away |
|---|---|---|
| `stopWorld`'s count (`parked + 1 < active`) | `active` | not counted: the stop does not wait. `awayBegin` broadcasts the safepoint condition, so a stopper already waiting sees it go. |
| `gatherRoots` | the Process's stack through `runningOn` and the worker's flushed `sp`, `receiver`, `method`; `regs.result`; `primitiveMethod` | flushed before the primitive and not written while away; the door orders the thread's later writes after the stop (the mutex). The stack holds the arguments of 173 and the binding's sender. |
| `forwardPendingRoots` (every forwarding stop) | writes `primitiveMethod`; rewrites 176's pending roots and the binding's entry root; bumps `ForeignState.generation` | the thread reads `primitiveMethod` back only after the door (`primitiveSend`); the copy back reads its object through the pending root after the door; the entry in use is a Swift reference the table's retired list keeps to the VM's end, and the line is stale from then on (looked up again next call). |
| `becomeForward` (redefine's methods, the host seam) | rewrites slots, registry, class table, the stop's root copies; frees the sources' entries | stack words are not rewritten (copies), as for a parked Process; a forwarded method a frame runs is refused (the running-frame rule reads the away Process's stack through its flushed registers). New: a source or target that is a body C holds directly is refused (position 5, below). |
| `becomeExchange` (`become:`) | swaps two entries | new: refused when either is a body C holds directly. A copied argument's object read again after the call (173's stack, 176's root) names whatever the exchange made it, as for a parked Process; the copy back re-checks bytes, read-only and long bytes. |
| a reshape (`commitReshape`) | instances in place, replaced methods forwarded | new: refused when a body C holds is an instance of a class it reshapes (no direct buffer is a user class's instance, so this is a second net); the binding's method forwarded while its call is out follows into `primitiveMethod`. |
| full collection, mark-sweep, the apply's frees | frees unreachable bodies and runs | the call's objects are held by roots: 173's by the sender's stack, 176's by pending roots (now every argument that is an object, an address among them, position 4), the method by `primitiveMethod` and the entry's pending root. |
| compaction | moves bodies | pins every live run (a direct buffer is a run); copies are in C memory. |
| promote-all, the stop-the-world scavenge | copies young bodies of every nursery, the away worker's too; resets its `NurseryAlloc` | the parallel phase's tasks are shared (an away worker does not join, as one outside does not); its stack is a root; the thread reads its allocation words only after the door, as a parker does. |
| the relocation selection stop (`pinFrames`) | frame-pins the words of every running frame, the away worker's current frame too | flushed registers; the pins end with the cycle. |
| the marker's initial and final marks | each worker's SATB buffer; roots | the buffer was last written before `awayBegin` (the mutex orders); roots as above. |
| the install and remove primitives (97, 98) | method dictionaries; the stop's roots | a binding replaced while its call is out keeps its method through `primitiveMethod` and its entry through the table; a new method is another oop and is resolved again. |
| redefine and remove (146, 147): the running-frame rule | the away Process's stack through its flushed registers | as for a parked Process: refused while a frame runs a method of the class. |
| the save | waits until no other running worker is `inside`; refuses a running record in its stop | `inside` stays set while away: a save waits for the call (position 6; the save-hold model). |
| host inspection (`inspect`, `withWorldStopped`, the tools' stops) | the heap | returns at once; the away Process reads as running (no frames reply: it is not stopped). |
| the stop verifiers | `verifySchedule` (current and record), parkers' wake-ups, the barrier word, `verifyNativeAtStop` (markers, units) | `current` and the record name each other while away; a door is not a park, so no wake-up is counted during the work; a native marker on the away Process's stack names a live unit (the code epoch, below). |
| the heap verifier | headers and pointer slots | a byte body's bytes are not read; C's writes into a direct buffer meet nothing. |
| a stop's parallel scavenge phase | parked workers join | an away worker does not: fewer helpers, the same work. |

**Young collection without stopping the world.**

| mechanism | what | why |
|---|---|---|
| `runRound` | proxies a worker outside or blocking | away is marked blocking: acknowledged by proxy with `scanOwnStack` over its flushed stack, `current`, `receiver`, `method` and `youngHeld` (0 in a call). Rounds owed at `awayBegin` are serviced first. A round opened while away is acknowledged by proxy, so the door owes none (as `blockingEnd`). |
| `claimAndScanParked` | skips records with `runningOn >= 0` | the proxy's scan stores the record's scan word. |
| `waitEpoch` (eden reuse) | every epoch word | quiescent while away: no wait for the call (the brief's "a young collection waits for the calling worker's epoch word" is gone; the model's `awayIsQuiescent`). |
| the main worker's flips | only the main worker flips its nursery | a main worker in C flips nothing; a collection already queued runs with main by proxy. |
| an owner's own collection | only its owner | an away background worker collects nothing; it allocated nothing during the call. |

**Epochs, hazards and native code.**

| mechanism | what | why |
|---|---|---|
| the relocator's epoch frees (`tryFreePending`) | every epoch word | quiescent while away; the door stores 0 (seq_cst), loads E (seq_cst), stores E (release) before any heap read (the relocation model's finding 1; part 1). |
| the relocator's hazard scan, hazard spins | hazard slots | none held across a call (`foreignCopyBack` takes slot 0 after the door). |
| a call's arguments | copies in C memory; direct buffers | a copy is not the heap; a direct buffer is a run, never relocated, young or evacuated. Nothing protected by the epoch is held across: why quiescence is sound (part 2's S3). |
| the native code epoch | a call made from compiled code keeps its word non-quiescent (native frames are on the thread's C stack) | correct and kept: a retired range is not reused under the call. Its cost: a reuse waits for the call, and the compile thread waits timed (100 µs) while `codeEpochWanted` is set (the facts' J1); said in "Not met" if a test shows it. |
| the go-on token (`goOn.stops`) | native code goes on inline after a VT_PRIM call while no stop came | the door runs `noteEpoch`, which bumps it when a stop ran meanwhile. |
| the lookup caches | oops | the door runs `noteEpoch`, which flushes them when a stop ran meanwhile (the model's `awayFlushesCaches`). |
| `primitiveMethod` read back | after the primitive | after the door. |

**The scheduler.**

| mechanism | what | why |
|---|---|---|
| ready queues | global | the away Process is not in them: it stays its worker's (`runningOn`). |
| terminate, interrupt (the attention word) | set on the worker | honoured at its first budget check after the door. `terminate` (kernel) waits its bound and then, for a Process in C, answers false naming the function instead of cutting it off (position 10). |
| suspend (the debugger) | the attention word | the same: at the first poll after the door. |
| allocation stalls | per worker | an away worker is not stalled. |
| external signals, Delays | drained at any budget check | by the other workers. |
| the main worker | its turn | a C call on it holds its turn (position 9); main-affine Processes wait. |
| run slots, spare workers, the watcher | part 4 | below in part 4. |

**What the call holds across C (position 4), and who keeps each right.**

| held | kept by |
|---|---|
| 173's arguments | the sender's stack, a root of every stop; read again after the door for the copies back |
| 176's arguments | a pending root for every argument that is an object (part 2 rooted only buffers; an address too now, so that an `ExternalAddress` and the `ExternalBytes` its slot 2 names stay alive); read through the roots after the door |
| the binding's method | `primitiveMethod`, a root of every stop, rewritten by a forward |
| the entry (`ForeignEntry`) and its signature | a Swift reference; the table and its retired list keep every entry and signature to the VM's end |
| the uses counted on an `ExternalBytes` | `ForeignState`'s use table under its lock, keyed by the cell's oop: new: the cell's object is held by the argument's root and a `become:` of a held body is refused; a `become:` of the cell itself (not a byte body) would leave the key naming the other cell, so the key is taken from the root again at `endUses` |
| the C memory of the copies | the call's own stack arena and malloc'd blocks, freed after the door |
| the bodies of direct buffers | the object's root; refused to `become:`, forward and reshape (a counted list per worker, `ForeignState.held`, written before `awayBegin` and cleared after the door, read in a stop) |

Everything else the primitive used before the call is read again after the
door.

**The other blocking regions** (position 1) keep today's region and its
reasons, and a stop still waits for each: a library's opening during
resolution (it holds `method` across, and a stop that waits keeps it the
same method), the save's host write (no heap, after the hold), the shell
call and the view call (primitives 29 and 150, the main worker only: the
user interface's own calls, short by design), the client transport
(primitive 164), the test primitive `slowPeek` (it holds a body pointer:
the model's `blockingLoad`). Making any of them away is a later part.

**Part 2's table of the direct buffer** (`docs/modules/ffi-buffers.md`)
rested its rows for full collections, compaction, `become:`, reshape,
forward, the save, the stop verifiers and the VM's end on "a stop, and every
stop waits for a call". The rows above replace those reasons: a root keeps
the object; compaction pins runs; `become:`, forward and reshape refuse a
held body; the save waits for calls; verifiers read no byte body; the VM's
end gives up and leaves the VM alive (part 5).
