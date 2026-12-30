# Calling C, part 3: the VM does not wait for a C call

## Status

Briefed 2026-12-17 by the main session, after part 2
(`docs/modules/ffi-buffers.md`, decision 122). The owner the same day, on
the main session's account of how Go makes a system call beside this
project's earlier plan (a helper thread for calls that block): "The Go
approach does sound good." Built by a build agent ("As built", "The follow-up", "The main
session's check" and `docs/decisions/123-calling-c-part-3.md`).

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
| external signals, Delays | drained at any budget check | by the other workers; when every started runner is away and none is idle, by a spare the watcher starts (the follow-up's F1: this row said only "by the other workers", and there were none). |
| the main worker | its turn | a C call on it holds its turn (position 9); main-affine Processes wait. |
| run slots, spare workers, the watcher | part 4 | below in part 4. |

**What the call holds across C (position 4), and who keeps each right.**

| held | kept by |
|---|---|
| 173's arguments | the sender's stack, a root of every stop; read again after the door for the copies back |
| 176's arguments | a pending root for every argument that is an object (part 2 rooted only buffers; an address too now, so that an `ExternalAddress` and the `ExternalBytes` its slot 2 names stay alive); read through the roots after the door |
| the binding's method | `primitiveMethod`, a root of every stop, rewritten by a forward |
| the entry (`ForeignEntry`) and its signature | a Swift reference; the table and its retired list keep every entry and signature to the VM's end |
| the uses counted on an `ExternalBytes` | `ForeignState`'s use table under its lock, keyed by the cell's oop; a `become:` swaps bodies under oops, so the key still names the oop that `ExternalBytes>>free` reads; the cell's object is held by the argument's root |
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

### Parts 3 to 5: leaving, coming back, the spares and the watcher, ending

One commit: the three parts change the same functions (`awayBegin`,
`awayEnd`, the background loop), and their tests drive each other's paths.

**Leaving** (`awayBegin`, `Workers/Safepoint.swift`), called by
`foreignCallMade` in place of the blocking region, after every check and
copy into C memory and after the direct buffers are listed as held
(`ForeignState.hold`, a lock taken only by a call with a direct buffer):

1. take the safepoint mutex;
2. every round the worker owes is done by itself, its flushed stack
   scanned (`youngAwayLocked`; rounds opened later are acknowledged by
   proxy with the scan: `runRound` reads `away[]`);
3. its epoch word quiescent (release);
4. `active -= 1`, `away[i] = true`, `awayCount += 1`, the call named in
   `awayCalls[i]` (the entry unretained, the call's number, since when, the
   record);
5. a runner (a background or spare worker) adds one to the run slots'
   `away` (a relaxed store: the mutex is held);
6. broadcast the safepoint condition (a stopper waiting for it), unlock;
7. a runner with work ready and the watcher asleep wakes it (the scheduler
   lock, only then).

`inside[i]` stays set: a save waits for the call.

**Coming back** (`awayEnd`, the door), after C returned and before anything
of the heap is read:

1. take the safepoint mutex; wait on the safepoint condition while a stop
   is requested (from the request to the release);
2. `active += 1`, `away[i] = false`, `awayCount -= 1`, the call's name
   cleared, a runner's `away` less one; read the stop epoch; unlock;
3. the epoch word: 0 (seq_cst), E (seq_cst), E (release) (`epochEnter`);
4. `noteEpoch` with the stop epoch read under the mutex: the lookup caches
   flushed and the go-on token bumped when a stop ran meanwhile;
5. a terminate or an interrupt asked for meanwhile sets the countdown to 1,
   so it is taken at the first poll after the call (part 5);
6. the door's wait counted (`foreignDoorWaits`, `foreignDoorWaitNs`).

Then the held bodies are given back and the copies back and the answer are
made, as before. A stop verifier checks that `awayCount` did not fall while
a stop's work ran ("a worker came back from C while the stop's work ran").

**Position 5**: `become:` (primitive 8, both ways), the host's forward seam
and a redefinition (reshape and the forward of replaced methods) are
refused in their stop when C holds a body they name
(`foreignHeldRefusal`, counted `foreignHeldRefused`); `Object>>become:`'s
failure says why (primitive 180, `Foreign primHeld:`).

**Position 4**: 176 holds every argument that is an object by a pending
root for the call (part 2 rooted only buffers: the broken variant
`rootOnlyBuffers`).

**The spares and the watcher** (`Workers/Spares.swift`). A VM that may call
C (`VMConfig.spareWorkers`: a host handed it the engine and allows it) is
made with `ForeignConfig.spareWorkers` spares, 8 by default, between the
background workers and the host's, at most `Header.maxNurseries` workers in
all (so 6 with eight background workers); their worker structs, nurseries
and tables are made with the VM (the nursery region and the promotion
reserve count them: `VMConfig.workerSlots`, used by `Headless.configs` and
the tests' `Runtime`), their threads are not. Run slots: a runner holds one
while it runs a slice, its C call included; a dequeue takes one while
`holders - away < cap` (the asked number of background workers); a holder
over the cap gives it back at its next dequeue, and a budget check that
sees `holders - away > cap` leaves its Process there as a preemption
(`overCapLeaves`). The idle wait waits while no slot is free. The watcher
waits untimed while no runner is away beside ready work and a free slot;
woken (at most once until it sleeps), it looks every 0.5 ms, and a call it
has seen at two looks gets a runner: an idle one signalled, else a spare's
thread started (`sparesStarted`), else counted (`sparesExhausted`). Its QoS
is user-initiated, read back (`watcherQoS`, 25 in the tests' lines), and
`VM.shutdown` joins it; spares' threads are joined as the background
workers' are. The main worker is never replaced.

**Ending** (part 5). `Process>>awaitUnwinding` asks primitive 179 (`Foreign
primCallOf:`) when its bound runs out: a Process in C is not cut off, the
answer names the function (`Unwinding inC:function:after:`, on the
Transcript), and the Process runs its unwinding when C returns (the door's
countdown); `terminateReporting` does the same when the interrupt cannot be
asked. `VM.shutdown(awayBoundNs:)` waits for a worker still in C at most
its bound (the close's quiet bound, 5 s), then detaches its thread and
names the call (`abandonedCalls`); `VM.destroy` then frees nothing and
keeps the VM for the process's life (`VM.kept`); `ShellVM.close` says so on
stderr and answers `destroyed: false` with `callsLeftInC`; a live Process
in C is said with `inC=<function>`.

The tests, each with the rule it holds and the variant that fails it (the
start's rule is `awayStillCounted` with `awayKeepsEpoch`):

| test | holds | fails it |
|---|---|---|
| `ForeignAwayTests.aStopDuringAHeldCallReturnsAtOnce` (inspect, full collection, a marking cycle to its final mark, an install, a redefinition) | each stop returns within 0.1 s while C holds; the answer and the buffer right after | the start's rule: no stop returns within 1 s |
| `aCallThatComesBackDuringAStopWaitsAtTheDoor` | released inside a host stop, the worker waits at the door: nothing after the call runs during the stop; the door counted a wait | `awayNoDoor`: the call is counted and copied back during the stop; with the stop verifier on it traps (by hand) |
| `collectionsGoOnWhileACallIsHeld` | 360 000 allocations of two Processes end in 0.4 s while C holds, 92 young collections | the start's rule: none in 20 s |
| `twoProcessesMeetInC` (1 worker and 1 reader, 8 and 1, 8 and 8) | readers in read(2), the writer runs (on a spare when every worker reads) | the start's rule with no spares: the readers get no byte in 3 s |
| `everyWorkerInCThenTheAskedNumberRunAndAnIdleVMWakesNothing` | spares run the work; after the calls return no more than two run (sampled), `overCapLeaves` 3; then no idle, watcher or spare wake-up in a second | (none: a count) |
| `ForeignAwayHoldTests.anAddressNamedOnlyBy176sArrayKeepsItsMemory` | the memory is not freed under the call | `rootOnlyBuffers`: freed under the call (counted in C) |
| `aBindingCompiledAgainAndRemovedWhileItsCallIsOut` | the Process goes on right; the new binding calls its new function | (none) |
| `becomeOfAHeldBufferIsRefusedBothWays` | both refused, saying why; C's bytes in the program's buffer | `heldNotRefused`: exchanged; 39 844 of 40 000 bytes wrong in the program's buffer |
| `aSendAfterACallRunsAMethodInstalledDuringIt` | the send after the call runs the method installed during it (12) | `awayNoFlush`: the old method (11) |
| `aStackHeldOnlyByAnAwayWorkerIsScannedByProxy` | 51 collections of another nursery; the object whole (42) | `awayNotScanned`: by hand (it damages memory) |
| `RelocationTests.theDoorStoresEpochZeroFirst` | the relocator keeps the block under the returning worker | `awayNoZero` (`withoutTheZeroAtTheDoorTheBlockIsFreedUnderTheReturningWorker`): freed |
| `ForeignAwayEndTests.terminateTwiceWhileCHolds` | two terminates answer false within 3.5 s naming `kt_hold`; the ensure block runs when C returns, the send after the call does not (a statement with no send after it does: the follow-up's F6) | the start's kernel methods: the ensure block never runs |
| `aCloseWhileCHoldsGivesItsReportAndDoesNotHang` | the close returns, `destroyed: false`, `callsLeftInC: ["kt_hold"]` | the start's untimed join (`closeAwayBoundSeconds = .infinity`): no return while held |
| `aCloseAfterCReturnedIsAsBefore` | freed, no call named | |
| `aSaveWhileCHoldsWaitsAndIsRightAfter` | the save does not finish in 2 s while held; the saved image loads and holds the value stored after the call | |
| `RandomForeignPrograms` (every configuration, interpreted and under the hot JIT) | ten seeds each with calls that return at once, sleep, yield or fill a copied or direct buffer: every answer the model's | |

Part 2's tests that worked around "a stop waits": `ForeignCallTests.aStopWaitsForACallAndNamesItsWorker` turned round (`aStopDoesNotWaitForACall`); `ForeignDirectTests.aHeldDirectBufferStaysWholeWhileCollectionsRunAndAStopReturns` takes turns while C holds and asserts the stop returns; `aBufferHeldOnlyByTheCallStaysWhole` and `ForeignMemoryTests`' free run with the concurrent marker (they ran with `gc: "stw"`), the latter with a host stop and a state read while C holds.

### Part 6: the random programs, the seeded scenarios, the price

**Not met: a call's price.** A call of `labs` takes 111.4 ns on the head
against 83.8 on the start (release `kajo`, interpreted, one worker, seven
rounds interleaved; `~/kajo-scratch/ffi/leave-vm/part6/read.txt`), where
the bar allows 86.3; 1809 instructions a call against 1450. One KiB of
`crc32` reads 61.3 ms against 53.7 for its 280 898 calls (the same 27 ns
a call); one MiB is level (41.6 against 41.7 ms). A cheating build that
leaves out `awayBegin` and `awayEnd` (the call made with neither) runs the
same call in 76 ns: going away and coming back cost 37 ns and 517
instructions, where the start's blocking region cost about 11 ns (part 2's
arm B). Two cheap things were taken first (no broadcast when nobody waits,
the call's start in `ticks()`: 116.7 to 111.4 ns). What is left is two
safepoint mutex pairs, the seq_cst stores of the epoch word at the door,
the round check and the call's record. A fast path that takes no mutex
when no stop is requested and no round is owed (a Dekker pair: the away
word stored, then the worker's attention word read, both seq_cst, with
every stopper and round opener storing attention then reading the away
words) is the lever; it changes how a stop counts its workers, so it is a
protocol and needs the model first, and the brief lists "a lock-free
region" as not in this module. Not built.

**The random programs calling C** (`Tests/KajoVMTests/Workers/
RandomForeignPrograms.swift`). An engine written in Swift stands for C
(`rp_now` answers x + 1, `rp_sleep` sleeps, `rp_yield` yields, `rp_fill`
fills a buffer); a foreign step (12 percent a step, a stream of its own)
calls one of them, with a buffer of 16 bytes (copied) or 40 000 (passed
where it lies). Every configuration, ten seeds each, interpreted and under
the hot JIT: every answer the model's; 167 calls a configuration
interpreted and 334 under the JIT (its warm run and the checked run), door
waits from 0 (`plainBytecodes`, `perturbed`) to 270 (`stopEveryPoll` hot),
a spare started in 13 configurations of 23 interpreted and 16 under the JIT (`~/kajo-scratch/ffi/leave-vm/runs/rf-3.txt`). The bindings are kasm methods
with primitive 173 and the `cfunction:types:` pragma, whose type list is a
literal Array the assembler now reads (`#(#UInt32,#Void)`), resolved by a
test seam (`VM.resolveForeignForTest`). Under the sanitizer three seeds a
configuration, one in the three slow ones.

**The seeded scenarios** (`SeededVariant.awayNoDoor`, `awayNotScanned`).
Worker 1 runs forty C calls (a sleep, then an answer) while the host stops
three times; with `awayNoDoor` the stop verifier fails at seed 4 (13 hits
in 40 seeds, replayed); the gate holds it at seeds 4 to 6. `awayNotScanned`
is not found in 40 seeds and has no gate row: the young Array lies in the
away worker's own nursery, which no other collects there;
`ForeignAwayHoldTests.aStackHeldOnlyByAnAwayWorkerIsScannedByProxy` makes
it another worker's and, run by hand with `KAJO_AWAY_BROKEN=notScanned`,
traps at `KajoVM/ObjectMemory.swift:206` (an assertion of the object
memory). The scheduler's own engine sleeps and yields through the
platform's `Sleep`, so a C call is a point of the seeded build.

**Time to safepoint with a call held.** No stop waits for it: an inspect
stop, a full collection, a marking cycle's final mark, an install and a
redefinition each return in 0.000 to 0.097 s while C holds a call
(`aStopDuringAHeldCallReturnsAtOnce`; under the start's rule none returns
within 1 s), and a stop's time to safepoint with one worker in C reads
4.1e-05 ms (`aStopDoesNotWaitForACall`).

**The stop verifier** (in every stop): "a worker came back from C while
the stop's work ran" (`awayCount` fell between the stop's start of work
and its release). With `awayNoDoor` and the verifier on it traps
(`KAJO_AWAY_DOOR_VERIFY=1`: `KajoVM/Safepoint.swift:540: Fatal error: kajo
verify: a worker came back from C while the stop's work ran`); the door
test runs that variant with the verifiers off so that its own check fails.

**ThreadSanitizer found a race of the part's own** in the loaded run of
the new suites: the watcher wrote the number of spares started under the
scheduler lock while a budget check read the slot counts beside it with no
lock, a Swift exclusivity race on the run slots (three reports). Moving the
locked fields to an allocation of their own (f7331d3) did not end it: a
write reached through `r.pointee.locked.pointee` still read as a
modification of the run slots. Workers now hold a read-only pointer to the
run slots and the watcher writes its state through the pointer it loads
once (50dc4bb); the new suites then read no report beside twelve loops.

**Xcode's compiler asked for `unsafe` markers** that PATH's toolchain did
not (`just ios-check` and `just apps`, 12 warnings each): `AwayCall` and
`RunSlots` are `@safe` (32feab2).

### The checks by hand and the tier

On the final code commit 50dc4bb (by hand, files in
`~/kajo-scratch/ffi/leave-vm/gates/` with their start lines and times):

- The disassembly diff against 091593e (`disasm/run.log`, `disasm/out/`):
  422 functions compared, 385 the same, 37 differ, 49 unpaired (the new
  functions). `interpret` is the same. Those that differ: `pollSlow` (the
  over-cap check after the deadline), `stopWorld` and its 28
  specializations (the away workers, the door verifier), `parkLocked`,
  `noteStopWork` and `verifyBarrierWordLocked` (the safepoint state's new
  fields move its offsets), `primitive` (cases 173 to 180),
  `Interpreter.init` (`become:`'s refusal), `backgroundLoop` and
  `runMainTurn` (the run slots). The same set read on 2dc435c.
- `kajo aot`'s objects for six kernels: the start's byte for byte (12
  files of 12).
- The kernel's 285 tests at `--verify-level all`, interpreted, under
  `--jit all` and under `--foreign check`: 285 passed each,
  `foreignFindings=0`.
- `just seeded` (rc 0, `awayNoDoor` found at seed 4 and replayed),
  `just model-check` (rc 0), `just ios-check` (0 warnings after 32feab2),
  `just apps` and `just new-check` (rc 0, `ffi=0 KajoForeign=0` in every
  product), the Linux pieces `build kernel-test vm-tests vm-tests-load`
  (rc 0, 784 VM tests, twelve loops of twelve alive).
- The new suites under the sanitizer beside twelve loops: the first run
  found the run slots' race (three reports, above); after 50dc4bb the
  VM-side suites read no report and the Mac's away suites passed in
  409 s; no margin past 0.2 of its bound. In a release build: 11 and 51
  tests passed.
- The A/B (`ab-control/`): the start against itself at 1 worker 0.994 to
  1.006, at 8 workers 0.951 to 1.029; the head at 1 worker 0.988 to 1.001
  at equal instructions (the loop moved from 0 to 32 mod 64), at 8
  workers 0.989 to 1.039 (`fib` 1.039 and `sends` 1.037 with
  instructions 1.000; the control's own `sends` read 0.951).

The core tier on ca3b1c2 (the doc commit after 50dc4bb; code unchanged):
`failed=1` in 14 260 s (`~/kajo-scratch/ffi/leave-vm/check/gates.log`).
The one failure is `swift-test-load` on
`ProjectDirectoryTests.eachTargetWritesOnlyIntoItsOwnDirectory`, a test
this module does not reach and counted thin since decision 83 (2 of 40
on the head and 1 of 40 on the start there); counted again under a rule
written first (`~/kajo-scratch/ffi/leave-vm/thin/`): 0 of 15 on the
head and 0 of 15 on the start, beside twelve loops, so it is not shown
to be this module's. A reading of its failure line: the test's own
directory held `Planted.class.st`, the reply of the neighbouring test
`aConnectThatNamesADirectoryIsRefusedAndNothingIsWritten`'s fake target,
where `A.class.st` was expected; the two run side by side in one
process and their hosts keep their directories apart by address, so how
that reply reached this directory is not established. Every other gate
passed: `tsan-load` 6187 s (6005 on fa3645a), `swift-test-load` 830 s
(775), `test-release` 152 s (170); the tier's A/B inside its control
(1 worker 0.992 to 1.003, 8 workers 0.978 to 1.027, instructions 0.991
to 1.012); the Mac and iPhone matrices with no fallback and no
unjustified one (the hog rows miss their frames by design). Test counts:
VM shard 766 in 44 suites, random 17, resume 2, compiler 316 in 69
suites, tools 43, kernel 285, the Linux gate's VM pieces 784.

### Not met

- A call's price: `labs` 111.4 ns against 83.8 on the start (bar 86.3),
  1 KiB of `crc32` 14 percent slower; going away and coming back cost 37
  ns, mostly two safepoint mutex pairs. The lever (a path with no mutex)
  is a protocol change and not in this module.
- `awayNotScanned` is not found under seeds (0 of 40); its forcing test
  is by hand (a trap).
- The door's broken variant traps with the stop verifier on, so its
  suite test runs with the verifiers off and the verifier's message is
  recorded here from the run by hand.
- Not built: a test from compiled code that replaces a method while a
  worker is in C (the random programs under the hot JIT make calls, and
  the door's flush is held by its own test interpreted); a bound on how
  long `terminate`'s Transcript line waits.
- The tier read `failed=1`, on a test the module does not reach.

## The follow-up

**Not met, said first.**
- The tier passed only on its fourth run. The core tier on 76028e8 reads
  `check-tier done core failed=0 14070s`
  (`~/kajo-scratch/ffi/leave-vm/check-5/gates.log`). The three before it
  each failed, on tests and not on the follow-up's code:
  - 7ea8c4a: `failed=2`.
  - The three test gates again on 5ec8a43: `failed=2`.
  - 793d07b: `failed=2`.

  Four of the faults found on the way were in the follow-up's own new
  tests (two broken cases that could pass, a `defer` order, F2's hook);
  one was in its F3 count (fixed in 793d07b); three were part 3's own
  tests (a wall clock on a marking cycle, two broken variants that a
  concurrent collection or stop can hide); two are not the module's
  (below). Each is said below with its count.
- Two failures are not shown to be the follow-up's and are not explained,
  each counted on both commits under a rule written first:
  - `MarkerThreadTests.markingCompletesPromptlyAfterIdling` (a 3 s clock
    on a marking cycle) and the held-install case under the start's rule
    (`holdCall` never saw C hold the call) read 0 of 10 and 0 of 8 runs
    on each commit.
  - The Linux helper tally's zero is read in the lines as another suite
    taking the count, and was not counted.

  Neither test is changed but for `holdCall`'s failure line, which now
  says where the Process stood.
- F2(b), the store-buffering half, is fixed by orderings, not shown: no
  test reaches it.
- The seeded scheduler was not given the watcher (below, under F2).
- F3's count missing an episode was seen once under the loaded sanitizer;
  no forcing test was built for that order.
- `apps` and `new-check` failed once, on an `unsafe` marker that Xcode's
  compiler asks for and PATH's does not (`Spares.swift`, fixed in 7ea8c4a).
- The main session's four programs were run through its `run.sh`, which
  writes its images and build logs (`verify/out/<program>.img`,
  `<program>-build.txt`) without the tag, so those files are now the
  follow-up's builds. The run outputs carry the tag `-followup`.
- The price was not measured again. The new seq_cst operations are on the
  away path, in `makeReadyLocked` of a VM with spares, and in
  `pushExternal`'s push (it was a release CAS). The disassembly diff lists
  the same 37 functions as on 50dc4bb, and `interpret` is the same.
- One margin line was fixed after the tier: the F2 test printed its wait's
  margin in the broken case too, where it runs to its bound by design, and
  the margins table marked it PAST (the last commit, test only).

The main session sent the part back on 8fca07b with seven findings
(`~/kajo-scratch/ffi/leave-vm/verify/`). Each fault has a test that
failed on 8fca07b before its fix, F2's with its seam alone added
(`~/kajo-scratch/ffi/leave-vm/followup/f2-seam-only.diff`; the seams and
the tests before any fix: `seams-and-tests-before-fix.diff`). The final
tests were run on a tree of 8fca07b with that diff and the tests copied in
(`followup/before-3.txt`: each fails in its fixed case, 7 issues) and on
the head in debug and release (`after-3-debug.txt`, `after-3-release.txt`,
the release one all four). The earlier forms' runs are `before-1.txt`,
`before-2.txt`, `after-1.txt` and `after-2.txt`. The first release run of
the tests (`gates/release-new.txt` of the first pass) found two faults of
the tests' own: F4's busy loop ended before the shutdown looked in a
release build, and F2's hook took the watcher's first sleep at its start,
before the Process ran, holding the scheduler lock. Both now wait on a C
gate the Process polls (`kt_gate`, `kt_gate_polls`).

**F1, a fault: an outside signal was not delivered while every started
runner was in C.** `pushExternal` signalled only an idle worker. With every
runner away nobody drained the queue until a call returned, so a Delay of
30 ms took as long as the calls took, and a C call that waited for what a
delayed Process does never returned.

*Fixed.* An outside signal pushed while no worker is idle is work for the
watcher:
- `pushExternal` wakes it when it has something to do
  (`wakeWatcherIfWantedLocked`).
- Its `want` counts a pending signal as waiting work.
- A spare drains the queue at the top of its loop.
- The push is seq_cst, and so is each load of the queue's head that
  decides a wake.

*Test.* `ForeignAwayFollowupTests.aDelayFiresWhileEveryRunnerIsInC`, at 1
and 2 workers: every runner reads a pipe in C (the background workers and
the spare started for the reader past them), and a forked Process waits on
a Delay of 300 ms and then writes the bytes.

| | met | time |
|---|---|---|
| 8fca07b | no | ran out at 10 s, both cases |
| after | yes | 0.32 s and 0.31 s |
| broken variant `signalsNotWatched` | no | ran out at 10 s |

**Who now takes each thing an idle worker was woken for, when none is
idle and every runner is away** (`schedCond`):
- *A Process made ready* (`makeReadyLocked`: a resumed or signalled
  Process, finalization's Process): the watcher. This was so before.
- *An outside signal* (`pushExternal`: a Delay's timer, the host's
  `signalFromOutside` from the shell bridge's events and the protocol's
  posts, the finalization Semaphore's signal from a collector or the
  save's resume): the watcher. This is F1.
- *A save's release* (the hold's broadcast): the watcher
  (`wakeWatcherIfWantedLocked` after the broadcast). A runner cannot be
  away during the hold itself, since the save waits for every call; a call
  made after the hold ends is covered by its own wake.
- *Shutdown*: nobody has work to do; the watcher is stopped first and
  joined.

The collector threads (young collector, marker) and a stop's release wake
parked workers through the safepoint condition, not `schedCond`. An away
worker is not parked, and comes back through the door, which waits on that
condition.

**F2: the watcher could sleep through a wake-up.**

*(a) An interleaving.* The watcher read `away` == 0 and then stored its
sleep. A call that went away between the two found it awake and did not
wake it.

*Fixed.* The watcher stores `watcherAwake = false` (seq_cst), then looks
again (`watcherWantLocked`, seq_cst loads), and sleeps only if it still
has nothing to do. `awayBegin` stores `away` (seq_cst) and then loads
`watcherAwake` (seq_cst). Of the two, at least one sees the other: either
the watcher's second look sees the call, or the call sees the watcher
asleep and wakes it under the scheduler lock, which the watcher holds from
its second look to its wait.

*Test.*
`ForeignAwayFollowupTests.aCallThatGoesAwayWhileTheWatcherDecidesToSleepIsSeen`.
One worker. The Process reads a byte from a pipe, which the test writes
once its spawn has returned (docs/modules/watcher-window-test.md: the
spawn ends in a stop, and a stop in the window waits for the hook's
lock), forks a Process that counts in C, polls a C gate with short calls
(one that finds the watcher asleep wakes it), and then makes a long
call. The seam `watcherBeforeSleep` opens the gate at the watcher's
first "nothing to do" and holds it there until the long call is in C.

| | the forked Process ran while C held | spares started |
|---|---|---|
| 8fca07b with the seam alone | no | 0 |
| after | yes | 1 |
| broken variant `watcherNoRecheck` (8fca07b's sleep as a switch) | no | 0 |

*(b) Store buffering.* `makeReadyLocked` stored `readyAny` and loaded
`away`; `awayBegin` stored `away` and loaded `readyAny`; all four were
relaxed.

*Fixed.* All four are seq_cst now. The same goes for `pushExternal`'s push
against `awayBegin`'s load of the queue's head, and for the loads of
`away` in `runSlotTake` and `runSlotFree`. The latter make a runner going
idle read `away` after the watcher's last look in the scheduler lock's
order. Not shown by a test: no schedule on this machine is known to show
it.

*The seeded scheduler.* Not tried.
- (b) is out of its reach, as for `enterZero`: it runs one thread at a
  time, so its memory is sequentially consistent.
- For (a) it would need points on `away`, `readyAny` and `watcherAwake`.
  These are `Atomic`, not `VMWord`, so they are not points. A scenario with
  the watcher and a spare in the seeded build was not written.

**The watcher's states and wake paths.**

| state | where | leaves by |
|---|---|---|
| asleep | `watcherAwake` false, an untimed wait on `watchCond` | a wake path below, or shutdown (`stopWatcher` signals) |
| deciding | the scheduler lock held, between its first look and its wait | the second look: nothing, so asleep; something, so looking |
| looking | `watcherAwake` true, a wait of 0.5 ms between looks | nothing to do, so deciding; a call seen at two looks, so it signals an idle runner or starts a spare |

| wake path | does | removed by |
|---|---|---|
| `awayBegin` | stores `away` (seq_cst); with a ready Process or a pending signal and the watcher asleep, takes the scheduler lock and wakes it if it has something to do | `watcherNoRecheck` (the watcher's half of this pair) |
| `makeReadyLocked` | stores `readyAny` (seq_cst), loads `away` (seq_cst); a runner away and no idle worker: wakes it | (none) |
| `pushExternal` | pushes (seq_cst); no idle worker: wakes it if it has something to do | `signalsNotWatched`; `watcherNoRecheck` too (8fca07b's watcher whole, since 741e649) |
| the save's release | wakes it if it has something to do | (none) |

**F3: with the spares used up, the watcher looked every half
millisecond.** It did so for as long as the calls lasted (the main
session: 1214 looks and 574 counts in about 1.5 s).

*Fixed.* "Exhausted" (a runner away, work waiting, a slot free, no idle
runner and no spare left) is not something to do: the watcher sleeps
untimed. `sparesExhausted` counts each episode once, so the count follows
events, never time. An episode starts at the first evaluation that finds
the state, whoever makes it: the watcher, or a waker (`awayBegin`,
`makeReadyLocked`, `pushExternal`, a save's release). It ends at the first
evaluation that finds anything else (`RunSlotsLocked.exhaustedNoted`,
under the scheduler lock).

The first form of the fix counted only the watcher's own looks. Under the
loaded sanitizer (check-3, on 5ec8a43) the spare went to C after the
watcher's last look; `awayBegin` evaluated "exhausted" and woke nobody;
the count read 0 and the test failed. Corrected in 793d07b. That failure was seen once; no forcing test was built for this
order (a seam would be needed after the watcher's second look).

What wakes it:
- a call that goes away;
- work made ready, or a signal pushed, while a runner is away.

Nothing is lost while it sleeps:
- A runner that comes back from C takes the work itself at its next
  dequeue.
- A runner that goes idle looks at the work and at a free slot before it
  waits, reading `away` seq_cst.
- A slot freed later by another call wakes the watcher again, and the
  watcher then signals the idle runner.

*Test.* `withTheSparesUsedUpTheWatcherSleeps`: one background worker and
one spare, three readers in C; looks in one second while the calls last.

| | looks in a second | `sparesExhausted` |
|---|---|---|
| 8fca07b | 1294 | 785 |
| after | 0 | 1 |
| broken variant `watcherTimedWhenExhausted` | 1290 | 778 |

**F4: `VM.shutdown` could join a worker with no bound.** It looked once
for a call. A worker that ran Kajo code at that moment and entered C
afterwards was joined untimed: its slice goes on past `shutdown`.

*Fixed.* A worker's thread sets `exited` (`WorkerShared`, release) when it
leaves its loop. `shutdown` joins it once that is set. It gives up on it
(detaches it and names its call) when it is in C past the bound, counted
from the shutdown's start. A worker in Kajo code is still waited for, as
before: it ends at its next dequeue.

*Test.* `aCallEnteredAfterShutdownLookedIsBounded`: a Process polls a C
gate in a loop and then reads a pipe; `shutdown` with a 1 s bound is asked
while it polls, and the test opens the gate 0.3 s later.

| | ended within 8 s | `abandoned` |
|---|---|---|
| 8fca07b | no | `[]` (the join waited until the test wrote the pipe) |
| after | yes | `["kt_pipe_read"]` |
| broken variant `shutdownJoinsUntimed` | no | |

**F5: comments that still said "a stop waits for a call".** Corrected:
- `ObjectMemory/HeapAtomics.swift`: a direct buffer is safe because the
  call's root holds it and `become:`, forward and reshape refuse it, no
  longer because a stop waits.
- `Foreign/ForeignCall.swift`: the retired entries. A call may use one
  across a forward; it holds the entry itself, and the signature lives
  until the VM's end.
- `Tests/KajoCompilerTests/ForeignFollowupTests.swift` (a removal can land
  during a call, and the call goes on with its function).
- `Tests/KajoCompilerTests/ForeignCallTests.swift` (the header).
- `Tests/ForeignTestFunctions/include/kajo_test_functions.h` (`kt_spin_ms`).
- `ForeignEngine.swift` and `Safepoint.swift` keep the phrase, correctly:
  they describe the start's rule, which the broken variant restores.
- The author's page's "a stop that would change a class C's caller runs
  waits" was wrong; such a redefinition is refused.
- The records of parts 1 and 2 in `ffi-call.md` and `ffi-buffers.md`
  describe those parts as they were built and are not edited.

**F6: what runs after a terminated call.** The interrupt is taken at the
first poll after the door: the next send or backward jump.

The call's answer is stored, and a statement with no send after it runs
too. The main session's `after := true` ran; the send after it did not.
The author's page now says so, with `fd := Lib open: ...`: `fd` holds the
answer when the `ensure:` block runs. The hand-back's "the statement after
the call does not run" was wrong for a statement with no send.

**F7: the model.** The young-collection model's
`awayServicesOwedRounds` turns off the servicing of owed rounds at
leaving. Test: `ACallThatGoesAway.leavingWithoutServicingOwedRounds`.

| configuration | with it off |
|---|---|
| `away` | holds |
| `awayAcrossStops` | holds |
| `away(returnsAfter: .collectionDone(0))` | deadlock |

The deadlock in 14 steps (`followup/f7-model.txt`): W flips and C opens
H0, which counts M; M goes away owing H0; C waits for M's
acknowledgement, and M's call returns only after the collection. A round
proxies away workers only when it opens, so a round already owed when a
worker leaves is acknowledged by nobody.

In `away`, the call returns on its own, M acknowledges after the door,
and nothing is lost: the round was opened before M left. M still ran in
the VM then, and its stack had not changed since.

**The follow-up's checks by hand** (`followup/gates/`, `byhand.log`), on
82669b7, the last commit that changes code. 76028e8 after it changes one
test only. Earlier passes, which read the same but for what is said below,
are in `followup/gates/684a5a8/` (the Xcode three on 7ea8c4a) and
`followup/gates/793d07b/`.

| check | result |
|---|---|
| the main session's programs, `run.sh delay sleepers pipe holds-a0`, `OPTS="--workers 1"`, interpreted and hot | rc 0 each; the Delay 31 and 37 ms (2010 before); holds-a0 ends (it hit its timeout before); sleepers `sparesExhausted` 3 and 3 (574 before) |
| the new and the away suites under the loaded sanitizer | rc 1 in 1959 s, one case of 66 tests: part 3's no-flush broken case answered 12 (below); no report, 12 loops alive at the end. On 793d07b: rc 0 in 1972 s |
| the same in a release build | rc 0 in 218 s |
| `just seeded` | rc 0 in 205 s |
| `just model-check` | rc 0 in 65 s, 111 tests |
| `just ios-check`, `just apps`, `just new-check` | rc 0, 0 warnings (the first pass failed both builds on one warning, above) |
| the Linux pieces `build kernel-test vm-tests vm-tests-load` | rc 0 in 1755 s, 285 of 285 and 784 tests, 12 of 12 loops alive |
| the disassembly diff against 091593e | 422 compared, 385 the same, 37 differ, 49 unpaired: the same list as on 50dc4bb, `interpret` the same |

**The tier.** `just check 091593e` on 7ea8c4a, detached
(`~/kajo-scratch/ffi/leave-vm/check-2/`): `check-tier done core failed=2
14072s`. Every gate but two passed:

| gate | time | the first tier on ca3b1c2 |
|---|---|---|
| `swift-test-load` | 898 s | 830 s |
| `tsan-load` | 6122 s | 6187 s |
| `test-release` | 234 s | 152 s |
| `linux` | 1806 s | 1935 s |

The two failures:
- `swift-test-load`:
  `ForeignAwayTests.aStopDuringAHeldCallReturnsAtOnce(.finalMark,
  startsRule: false)`, `ended=false inS=10.012`. The case waits for a whole
  marking cycle, which is the marker thread's CPU, under a 10 s wall clock.
  Kept runs read 0.003 to 8.3 s (3.3 to 8.3 under the sanitizer, of 60).
  Under a rule written first (`followup/thin/rule.txt`, 10:44) it was
  counted alone beside twelve loops, eight runs a commit alternating: 0 of
  8 on 8fca07b (0.041 to 0.668 s) and 0 of 8 on 7ea8c4a (0.051 to 0.471 s;
  `followup/thin/count.txt`). Not shown to be the follow-up's. It fails
  only with the suite's load, which was not reproduced.
  *Fixed* in 5ec8a43: the case waits on `awayBound` (120 s, 600 under the
  sanitizer) and asserts that the cycle ended while C still held the call.
- `tsan-load`: one report, in
  `ForeignCopyNeededTests.withAShortObjectPassedWhereItLiesCsWritesAreLost(.collected)`,
  a broken variant (`directForAny`). C's write in `kt_hold_fill` raced the
  young collector's read in `copyBody`. The first tier ran the same case
  with the same counts and no report. Since part 3 a young collection runs
  while the worker is in C, so the two broken variants that give C a body
  the collector moves race by construction (`followup/thin/tsan-report.txt`).
  *Fixed* in 5ec8a43: both run in the plain gates only
  (`.plainGatesOnly`, the row `ForeignCopyNeededTests.brokenVariants` of
  `sizedTests`) and in every other build, as AGENTS.md says such a variant
  is.

**The three test gates again** on 5ec8a43, through the gate library
(`~/kajo-scratch/ffi/leave-vm/check-3/`): `done failed=2 7254s`.
- `test-release` passed in 263 s.
- `tsan-load` failed once, in my own F3 test: `sparesExhausted` read 0
  (the count's fault above, fixed in 793d07b). There were no reports, and
  the copies' broken variants were skipped. The held final mark read
  2.524 s of its 600.
- `swift-test-load` failed once, in a test this module does not touch:
  `MarkerThreadTests.markingCompletesPromptlyAfterIdling`, where cycle 1
  did not finish within its 3 s after idling. Its VM has no foreign
  configuration. In the kept plain test-gate outputs it read 0.53 ms to
  2409.6 ms (0.80 of the bound), and never ran out before. It was counted
  under a rule written first (`followup/thin/rule-marker.txt`), below.

Three runs of the follow-up's suite under the loaded sanitizer on the
fixed count (`followup/tsan-f3.txt`) read `sparesExhausted=1` and no looks
each time. Run 1 had one report, a fault of the F1 test's own: its `defer`
closed the pipe before the VM, and the Delay's Process, which the broken
case does not wait for, wrote to it. Corrected in 793d07b (the VM closes
first, in one `defer`, in both pipe tests).

The marker test's count under its rule (`followup/thin/count-marker.txt`):
alone, beside twelve loops, ten runs a commit alternating. Cycle 1 read
0 of 10 failures on 8fca07b (10 to 138 ms) and 0 of 10 on 793d07b (7 to
128 ms). Not shown to be the follow-up's. The test is not changed here; it
is named for the main session as thin, its wait a clock on the marker's
CPU.

**The tier on 793d07b** (`~/kajo-scratch/ffi/leave-vm/check-4/`): `check-tier
done core failed=2 14352s`. Every gate but two passed, `tsan-load`
included (6206 s). The two failures:
- `swift-test-load` (1161 s):
  `aStopDuringAHeldCallReturnsAtOnce(.install, startsRule: true)`. Its
  `holdCall` waited 120 s and C never held the call; the line says nothing
  more. Under a rule written first (`followup/thin/rule-install.txt`) the
  test was counted alone beside twelve loops, 8 runs a commit: 0 failures
  of 8 on 8fca07b and 0 of 8 on 793d07b. The compiler bundle's
  `ForeignCSuites` was counted 3 runs a commit: 0 of 3 on 8fca07b, and 2
  of 3 on 793d07b, both failures broken cases of the follow-up's own new
  tests (below). Not shown to be the follow-up's, and not explained. Per
  the rule, `holdCall` now says where the Process stood (its state, its
  answer, the call each worker is in) when C never holds the call.
- `linux`, the plain VM piece:
  `randomProgramsAgreeWithTheirModelWithDependencies(preemptEveryPoll)`
  read `primCalls=0` and every other field 0. The same run's `replacing`
  suite read 6434 calls for that configuration where the loaded piece read
  2981. `HelperTally.key(config)` is keyed by configuration alone, so the
  `replacing` suite took this suite's count ("a tally under a key is a
  tally", AGENTS.md; `followup/thin/linux-helper.txt`, logs in
  `check-4/linux-logs/`). Read from the lines, not counted. The follow-up
  touches neither file, and the loaded piece passed.

The follow-up's own tests, counted beside twelve loops
(`followup/thin/count-install.txt`, `count-suite5.txt`): two broken cases
passed when they must fail.
- **F4's** (`shutdownJoinsUntimed`): the Process polled the gate mostly
  inside C, so the broken check's re-reads kept finding it away until its
  bound. It then gave up and named `kt_gate`, as the fix does. The loop
  now runs Kajo code between polls (741e649).
- **F2's** (`watcherNoRecheck`), twice:
  - An outside signal woke the broken watcher through F1's wake. The
    broken variant is now 8fca07b's watcher whole, so F1's wake is left
    out too (741e649).
  - With one worker, a slice that ended while the spawned Process polled
    the gate ran the forked Process before the hold, with no spare
    started. The fork is now at priority 0, below the spawner's (82669b7).

Part 3's `aSendAfterACallRunsAMethodInstalledDuringIt(noFlush: true)`
answered 12 in the sanitizer run by hand on 82669b7, where the broken
variant must answer 11. The kept runs read 11 in 52 runs and 12 once
before. A stop the worker parks in between the door and the send flushes
its cache by the park's own `noteEpoch`, so under load the broken variant
can miss. The follow-up adds no stop. Corrected in 76028e8: the broken case
takes fresh VMs, up to five, until one shows the fault, and prints its
rounds. The fixed case stays a single round.

**The tier on 76028e8** (`~/kajo-scratch/ffi/leave-vm/check-5/`), started
after the checks by hand in one detached chain: `check-tier done core
failed=0 14070s`.

| gate | time |
|---|---|
| `swift-test-load` | 884 s |
| `tsan-load` | 6111 s |
| `test-release` | 250 s |
| `linux` | 1882 s |
| `ab` | 357 s |

Test counts:
- the VM shard: 766 tests in 44 suites;
- the random shard: 17;
- the resume shard: 2;
- the compiler shard: 320 in 70 suites;
- the tools phase: 43;
- the kernel: 285;
- the Linux gate's VM pieces: 784.

## The main session's check

Under a rule written before the build agent began
(`~/kajo-scratch/ffi/leave-vm/verify/rule.txt`), with programs of its own
(`verify/<name>/src`, `verify/run.sh`, bindings in `verify/lib`), in two
passes: on 8fca07b, after which the part went back with seven findings
(`verify/notes-first-pass.md`), and on c25ecba. The record is
`docs/decisions/123-calling-c-part-3.md`. Where a sentence above and one
here differ, this one is later.

- **The fault of the first pass, again on the head** (`verify/delay`,
  `verify/holds-a0`): every worker asleep in C for 2000 ms, a Delay of
  30 ms took 2010 ms at 1, 2 and 4 workers on 8fca07b and takes 35 to 40
  ms at 1 and 4 now, interpreted and hot; a reader in C whose writer waits on a
  Delay never ended on one worker (rc 124) and ends now.
- **The watcher**, read as a race between its sleep and each waker in the
  fixed code: it stores its sleep and looks again under the scheduler
  lock; `awayBegin`, `makeReadyLocked` and `pushExternal` each store
  their change and then read what decides a wake, seq_cst on both sides;
  an "exhausted" watcher is woken by nobody and needs nobody (a runner
  that comes back drains the signals at its next poll and takes ready
  work at its slice's end; a runner that goes idle looks before it
  waits). Nothing found. `verify/sleepers` on one worker: 61 looks and 3
  counts of "exhausted" where the first pass read 1214 and 574; an idle
  VM and one with a single long call read 0 looks.
- **What held** (both passes unless said): two Processes over two pipes, 3000 rounds,
  at 1, 4 and 8 workers, interpreted and hot; 150 rounds of a full
  collection, a compile and a class reshape beside six callers of calls
  of random length with every verifier on, a terminate and a save in the
  middle, the saved image resumed (first pass); `become:` of a held
  buffer refused with its reason and done after the call; an Array given
  to a call by the method overwritten during it; a `free` and a removed
  binding during a call; `terminate` on a Process in `usleep` answering
  false after 2 s with the function's name, twice, the Process ending
  when the call returned with its `ensure:` run; a serving `kajo` closed
  with a Process in C ending with status 0 after its bound and saying
  which call it left (first pass).
- **The models**, in a copy (`verify/models-second`), with rules of the
  main session's choice off: the proxy's scan off under sequential
  consistency loses the object; the door and the flush off together
  break both of their claims; the door off where no stop runs, and the
  epoch kept where the call may return at any time, break nothing, each
  for the reason the agent's tests give (no stop to meet; the deadlock
  needs a call that returns only after the collection).
- **The disassembly** of 091593e against the head, the main session's own
  build of both: 422 functions compared, 385 the same, `interpret` among
  them, 37 differ (the stop and its 28 specializations, `pollSlow`,
  `parkLocked`, `noteStopWork`, `verifyBarrierWordLocked`, `primitive`,
  the interpreter's initializer, `backgroundLoop`, `runMainTurn`), the
  agent's list.
- **The price**, the main session's program, five interleaved rounds:
  63 to 76 ns a call of `labs` on the start and 90 to 97 on the head interpreted, 97 to 102 on the head under the hot JIT (73 to 75 on the start in the first pass), so the follow-up's orderings added nothing a call pays.
- **The follow-up's suites** once on the head (8 tests, the last test
  commit among them): passed, and the broken window case prints no
  margin.
- **The tier** from its files (`~/kajo-scratch/ffi/leave-vm/check-5/`):
  every gate rc 0 with no leftover, `swift-test-load` 884 s, `tsan-load`
  6111 s, `test-release` 250 s; no THIN margin and one PAST, the broken
  window case's own wait, which the commit after the tier no longer
  prints; the Mac's and the iPhone's matrices with no fallback (the hog
  rows miss their frames by design); the Linux pieces 784 tests, twelve
  loops of twelve.
- **Read, not found wrong, and worth a line**: `VM.kept` is a
  `Synchronization.Mutex`, which ThreadSanitizer on Linux does not see
  (decision 63's open question); `shutdown` still waits with no bound
  for a worker that never leaves Kajo code, as before.
