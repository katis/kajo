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
