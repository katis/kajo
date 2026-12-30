# A thread's port on Linux is its own for its life

## Status

Brief, 2026-12-30, by the main session. Item 1 of `docs/OPEN.md`, "Next,
in order": the fix of the fault decision 165 found. A change to the
platform module's Linux side (`Sources/KajoVM/Platform/`), with one new
invariant row.

## What happened

Decision 165 (`docs/modules/publisher-owner-linux.md`, "As measured"). On
Linux a thread's port, the number other threads read its CPU time by and
NAT-15 compares, comes from a table keyed by `pthread_t`
(`Platform/LinuxThreads.swift`). `PlatformThread.join` is two steps,
`pthread_join` and then the removal of the table's entry for that
`pthread_t`; glibc may give the value to a new thread between them. That
thread's first look registers it; the late removal takes its entry; its
next look gives it another port. `detach` has the same window. Shown on
Linux, 2026-12-30, by a case kept out of the tree
(`~/kajo-scratch/publisher-owner-linux/part1/PortAcrossJoinTests.swift.txt`):
in the first round a live thread read port 2 and then 3.

NAT-15's check then refuses the compile thread's own uses: the red
`linux` run of 2026-12-30 (164), by reading, once in the twelve loaded
runs whose lines are kept.

Beside it, from the same table: a creator can be answered an ended
thread's port, when that thread's entry was never removed (a raw
`pthread_join`, as the tests' `TestThread` makes), and
`startMarkerThread` stores that answer over the marker's own
(`Marker.swift:403`), so the marker's CPU time can read 0 on Linux; and
the table's `byPort` is never emptied.

## The rule

 1. **One port for a thread's life.** What `ThisThread.port()` answers a
    thread the first time, it answers every time until the thread ends,
    whatever other threads are created, end, are joined (by
    `PlatformThread.join` or by a raw `pthread_join`) or are detached
    meanwhile.
 2. **A creator's answer is the thread's own.** `PlatformThread.port` of
    a thread made by `create` is the port that thread reads of itself,
    from the moment `create` returns, and never an earlier thread's.
 3. **A port names its thread or nothing.** While the thread lives, the
    port's entry is its own (`fromPort`, the CPU-time read of
    `LinuxTelemetry.swift`). After the thread has ended and was joined,
    or ended detached, a holder of the old port is answered nil, never
    another thread; and the table holds no entry for it, so it does not
    grow by every thread the process ever made.
 4. **A detached thread that still runs keeps its port** and its entry
    until it ends.
 5. Two live threads never have one port, and a port is not given twice
    in a process (as today: 1, 2, 3 and on).
 6. Each of 1 to 4 has a test that fails without it, by a broken variant
    behind a test switch where the rule is the product's (the table's
    logic), and the invariant has its row (`PLAT-5`) in
    `docs/INVARIANTS.md` in the same commit as the code.
 7. Nothing else changes: the Mac's ports are the kernel's and are not
    touched; NAT-15's check (`mayUse`) is not touched; no new lock is
    taken on a path that runs when nothing failed that is held longer
    than the table's lock is today. No speed is claimed.
 8. `linux` compiles the change with no new warning, and the Mac's clean
    build and `ios-check` stay at 0.

## A way, for the builder to judge

The port in a slot of the thread itself (a pthread key, as the priority
label has in `LinuxPriority.swift`): given once, either by `create`
(which takes the number before `pthread_create`, hands it to the
trampoline and keeps it in the `PlatformThread` it answers) or at a
foreign thread's first look; the entry removed when the thread ends (the
key's destructor) and by nothing else. No path then looks a live thread
up by its `pthread_t`, which is what every way found in 165 goes
through. If the builder finds a way that holds the rule better, it
builds that and says why; if this way breaks something below, it says
what.

The table's logic should build and be tested on the Mac too (a type of
its own over `pthread_t` and a slot, the product using it on Linux
only, the clock the one Linux part), so that its tests run where a build
agent can run them. A build agent cannot run Linux: those runs are the
main session's, and the hand-back before the review says exactly what to
run there.

## Starting positions

From the main session's reading of c5f11a71; each is checked by the
builder before it is built on, and what does not hold is said first in
the hand-back.

 - A port is read or stored at: a worker's line (`Workers/Run.swift:114`),
   the young collector's (`YoungCollection/Owner.swift:153`), the
   marker's (`Marking/Marker.swift:343`, and the creator's store at 403),
   the owner word (`Native/NativeUnits.swift`, `ownPublisherState` and
   `mayUse`), `fromPort` (`Marking/Pacing.swift:227`), the CPU-time read
   (`Platform/LinuxTelemetry.swift:26`), `hasPort`
   (`Platform/ThreadIdentity.swift`).
 - No signal is sent by port.
 - `LinuxThreads.swift` has no branch for a seeded build.
 - The Mac's `PlatformThread` is said to be one pointer wide
   (`Platform/Threads.swift`); the Linux one is its own definition. Five
   places outside `Platform/` keep a `PlatformThread?` in a state struct.
 - A clean Linux build has 55 warnings, 39 of `KajoVM`, all of one known
   kind in `Headless.swift` (decision 63).
 - What reads the CPU time of a thread after it ended (a report read
   after a join) was not read: part 1.

## As measured (part 1, 2026-12-30, on 47994a4d)

By reading only. What did not hold of the starting positions, first:

 - **The list of a port's readers was not whole.** The CPU-time read has
   more callers than the list names, and three of them do not read a
   stored number but the creator's `PlatformThread.port` (the compile
   thread's, `Shell/Shell.swift:726`, `770`, `822`). The table below is the
   list.
 - The rest held as written: no signal is sent by port (no `pthread_kill`
   nor the like under `Sources/`); `LinuxThreads.swift` has no branch for a
   seeded build (that build is Darwin's only); five state structs outside
   `Platform/` keep a `PlatformThread?` (`Worker`, `YoungThread`,
   `NativePublisher`, the run slots' `watcher`, `MarkerThread`). The 55
   warnings of a Linux build cannot be read here.

### Who writes and reads a port

| Place | Thread | What it needs | After the thread's end |
|---|---|---|---|
| `Run.swift:114` a worker's `machThread` | the worker, once | its own port | the number stays in the line |
| `YoungCollection/Owner.swift:153` `collectorMachThread` | the young collector, once | its own | stays |
| `Marker.swift:343` `machThread` | the marker, once | its own | stays |
| `Marker.swift:403` the same word | the creator, after `create` | the marker's own port, before a worker starts (`stallsEnabled` asks for a number that is not 0) | stays |
| `NativeUnits.swift:970` the owner word | the publishing thread, once | its own; the same number at each later `own` (`mayUse`, 470) | the joiner stores 0 |
| `NativeUnits.swift:594` to `605` the refused use | any | the caller's own; is a stored port the caller's | not read |
| `Pacing.swift:226`, `227` `fromPort` | a stalling worker | the marker's `pthread_t`, while the marker lives (the marker is joined after the workers) | not read |
| `MarkingHost.swift:168`, `347`; `VM.swift:1068`; `YoungHost.swift:238` CPU time | a host | the entry's clock | nil, which they answer as 0 or nil |
| `Shell.swift:726`, `770`, `822` CPU time of the compile thread by `t.port` | a host | the same | the joiner has set `thread` to nil |
| `VM.swift:1086`, `Shell.swift:1152` `threadID(port:)` | a host | the number itself | the number |

**CPU time of an ended thread.** A host may ask a VM that was shut down:
the three stored words are never set back. Today the clock of an ended
thread reads as an error and the answer is nil. No reader under `Sources/`
keeps a report for after the join by this way: the compile thread's CPU
after its end is in the record it handed over
(`Clock.threadCPUNs`, its own clock), and so are the marker's and the
collectors' sums. So an entry that goes at the thread's end takes nothing
from anybody. One thing gets better: a clock id is made from the kernel's
thread id, which the kernel gives again, so an entry kept for good could
one day name another thread's clock.

### The table's writers, joins and detaches

 - `ThreadTable.port(of:verify:)` registers: by the creator in `create` and
   at every `PlatformThread.port` (`verify` false), by the thread itself at
   every `ThisThread.port()` (`verify` true).
 - `ThreadTable.joined` removes from `byThread` only, by `pthread_t`: from
   `join` and from `detach`. Nothing removes from `byPort`.
 - Under `Sources/` every `pthread_join` and `pthread_detach` is in
   `Platform/`. `join` is called by `VM.shutdown` for each worker,
   `stopWatcher`, `stopYoungCollector`, `stopMarkerThread` and
   `stopPublisherThread`; `detach` by `VM.shutdown` for a worker left in C.
 - Threads the table did not make: the host's (the main thread, a test's, a
   dispatch queue's) get an entry at their first look. None is joined by
   `join`, so none of their entries ever went.
 - The tests' raw joins: `TestThread.join` (`Processes/Runtime.swift:207`)
   and `MainThreadTests.swift:73`. A thread of theirs that read its port
   leaves both entries for good, and the next thread with its `pthread_t`
   has a creator that is answered the dead port.

### What `ThisThread.port()` costs today, by its code

`pthread_getcpuclockid`, the table's lock, one look in `byThread`, one in
`byPort`, the unlock: at each `own` of the publishing thread.

## Parts

 1. **Read.** Every reader and writer of the table and of a port, and
    what each needs after a thread's end; what reads CPU time of an ended
    thread; every `pthread_join` and `pthread_detach` in `Sources/` and
    what the tests' raw joins leave. Written into "As measured".
 2. **The table**, with its tests on both systems and its broken
    variants (rule 6), the row `PLAT-5`, and the switch table's rows.
    The case of 165 rewritten as a test in the tree that drives the
    product's own steps: it must be red on today's table (shown on the
    Mac through the shared logic and its broken variant) and green on
    the new one.
 3. **The marker's port.** `Marker.swift:403` stores the thread's own
    port or is not needed; a test that the marker's port answers a CPU
    time after the marker ran, which runs on Linux too.
 4. **NAT-15's message.** With rule 1, "the publishing thread itself,
    whose port changed" cannot be said truthfully any more. Either a
    test reaches the words and `hasPort` (through a broken variant of
    the table), or both go and the texts with them. The builder says
    which and why.
 5. **Texts.** `docs/modules/linux.md` where it describes the table,
    the head comment of `LinuxThreads.swift`, `docs/INVARIANTS.md`,
    `docs/CONTEXT.md` if a term is new, this brief's "As measured" and
    "As built".

Stop after part 5, edits committed and the builder's own tests passing,
for the review (step 4a).

## What is not asked

 - No change to NAT-15's check, to the Mac's ports, or to what a port is
   for its readers.
 - No change to how the VM starts, stops, joins or detaches its threads
   beyond what the table needs.
 - The tests' `TestThread` may keep its raw join: rule 1 holds with it.
 - No Linux run by the builder, no Docker.

## Checks

The builder's own tests on the Mac. Then the review, since the change is
in the core's platform module and about threads. Then the fast gate
without `linux`. The main session's: `linux` whole, several runs in a
row; the rule for them is written before the hand-back. The sanitizer's
pieces do not run on Linux (`docs/STATUS.md`, decision 63), so the new
table's tests on the Mac are what the sanitizer sees: `tsan-load` is the
night's.

## Open questions

None for the owner.
