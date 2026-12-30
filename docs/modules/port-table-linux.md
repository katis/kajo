# A thread's port on Linux is its own for its life

## Status

Brief, 2026-12-30, by the main session. Item 1 of `docs/OPEN.md`, "Next,
in order": the fix of the fault decision 165 found. A change to the
platform module's Linux side (`Sources/KajoVM/Platform/`), with one new
invariant row.

Recorded: decision 166.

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

## As built

### Not met, and not run here

 - **No Linux build has compiled this, and no Linux run has run it.** What
   stands in its place is below ("The Linux files on the Mac").
 - One order is outside the rule, and `PLAT-5` says so: a destructor of
   another thread-specific slot that asks for the port after this slot's
   own destructor ran is given a new port. Its entry goes the same way
   while the system still makes another round of destructors (glibc makes
   four). If the other destructor keeps setting its own slot and asks in
   the last round, after this slot's turn, the new entry is never taken out
   and can later name a `pthread_t` that is another thread's. The review
   searched: no key in Kajo has such a destructor (`priorityKey` and
   `seededKey` are made with none, the C sources have only `static
   __thread` in `dlmalloc.c`, `ImageLoadTally` lies in Foundation's thread
   dictionary without a `deinit`). Not excluded: a user's C library that
   calls back into Kajo from a destructor.
 - A host that read an entry just before its thread ended may read the
   clock just after: the clock is read outside the table's lock, as before
   (rule 7). It gets an error, unless the kernel gave the thread id again
   in between.

### Part 2: the table

`Platform/PortTable.swift` is the table's logic, a struct over a pthread
key, compiled on both systems and used by Linux's threads only
(`LinuxThreads.swift`). It names no `pthread_t` (its bits) and no clock (a
number), so its text is the same on both.

 - **The brief's way, with one step added.** A thread's port is in a slot
   of the thread. `PlatformThread.create` takes the number and an empty
   entry before `pthread_create`, hands the number to the trampoline and
   keeps it in the `PlatformThread`. A foreign thread gets one at its first
   look. The slot's destructor takes the entry out, and nothing else does;
   `join` and `detach` are the one system call each. No thread is looked up
   by its `pthread_t`.
 - **The step added: who fills the entry.** Both sides do. The thread, as
   its first act, so that whoever reads a port the thread stored finds it;
   the creator, after `pthread_create`, so that the port has its CPU clock
   when `create` returns (rule 2 with 3). The creator can come late, after
   a short thread has ended: it fills an entry that is there and empty, and
   never brings one back. Without that an entry of a dead thread would stay
   for good; its broken variant is `notesAnEndedThread`.
 - A slot that cannot be made or set ends the process with a message: a
   thread without one would have another port at each look.
 - **The locks.** `create` takes the table's lock twice and the new thread
   once at its start and once at its end, each for one change of a
   dictionary; before, each side took it once at the start and the joiner
   once. A look takes none.
 - **`ThisThread.port()`** was `pthread_self`, `pthread_getcpuclockid`, the
   lock, two looks in dictionaries and the unlock, after a call of
   `swift_once` for the table's static. After a thread's first look it is,
   on Linux: that call of `swift_once`, probably a call of `PortTable.port`,
   a call of `pthread_getspecific`, a compare and a load. No
   `pthread_getcpuclockid`, no lock, no look in a dictionary; no reference
   counted, no class, no existential. This is by reading and by a probe, not
   by a disassembly of a Linux build. The review's probe
   (`~/kajo-scratch/port-table-linux/review/once.swift`) shows that for
   `aarch64-unknown-linux-gnu` 6.4.4 at `-O` calls `swift_once` at every
   access to a `static let` (`once-aarch64-unknown-linux-gnu.ll`,
   `once-linux-644.ll`), where for the Mac it emits a load and a compare
   first (`once-arm64-apple-macosx26.0.ll`). The builder's disassembly
   (`build/glibc-shapes/disasm.txt`) is of the Linux file compiled for the
   Mac: it shows the rest, and `PortTable.port` as a function of its own in
   spite of `@inline(__always)`.
 - `PlatformThread` on Linux is the `pthread_t` and the port. In `Worker`
   the field after it stays where it was (an optional `pthread_t` took 9
   bytes of 16, this takes 13); the native records' offsets are computed
   from the type.

**The tests** (`PortTableTests`, both systems, a table of its own each; the
orders are made with semaphores). Seen red first on today's logic put into
the shared type (`broken/todays-logic.txt`, its source beside it), and each
runs the broken variant beside the product:

| Rule | Test | Today's logic, and the variant | The product |
|---|---|---|---|
| 1 | `aThreadKeepsItsPortWhenTheOneBeforeItIsJoinedLate` (165's case) | B reads 2, then 3 | 2, 2 |
| 2 | `aCreatorIsAnsweredTheThreadsOwnPort` | the creator is answered A's port, with A's clock | B's own, with B's entry, before B ran |
| 3 | `aPortNamesItsThreadOrNothing` | 20 of 20 ended threads named, 20 entries left | 0, 0 |
| 3 | `aCreatorDoesNotNoteAThreadThatHasEnded` | the entry is there after the end | none |
| 4 | `aDetachedThreadKeepsItsPortUntilItEnds` | 1, then 2; the entry never goes | 1, 1; gone at the end |
| 5 | `portsAreGivenOnceWhileThreadsComeAndGo` | 1600 threads: 1327 creators wrong, 1600 entries left | ports 1 to 1600, 0, 0 |

165's case is the first one: `joined`, the joiner's second step, is in the
shared type for the variant only, and under the product's logic does
nothing. `PlatformTests` has two tests on the product's own
`PlatformThread`, on both systems: `aCreatorsPortIsTheThreadsOwnAfterARawJoin`
and `aDetachedThreadsPortStaysItsOwn`. On Linux both would be red on
47994a4d; on the Mac they hold by the kernel's ports.

`aCreatorIsAnsweredTheThreadsOwnPort` was itself wrong at first: in 4 of 30
rounds its variant's arm failed, since it compared with what A's creator
had been answered, which under the variant can be the thread before A. It
compares with what A read of itself. Then 100 rounds quiet and 30 beside
twelve busy loops passed (`runs/rounds-quiet.txt`, `rounds-loaded.txt`).

**After the review.** The test's own waits in both suites have a ceiling of
120 s (`reached`), the one the tests' waits for a thread's end have: a wait
takes microseconds, so only a blocked thread meets it, and a loaded
sanitizer run stays far below. One that runs out records how far the order
got, lets the held threads go and ends the test. The detach test no longer
waits for an entry of a port that changed, which took it to that ceiling on
the old logic. What the threads hand the test is atomic, or an array of a
maker's own read after its join: the thread sanitizer on Linux does not see
`Synchronization.Mutex`. With `begin` made to block and a
ceiling of 1 s, each of the six tests that hold threads ended with its issue
(`broken/begin-blocks.txt`). One hang is left: a thread blocked in the
slot's destructor holds its joiner.

**The Linux files on the Mac.** `build/glibc-shapes/run.sh` compiles the
tree's `LinuxThreads.swift`, `LinuxPriority.swift`, `LinuxTelemetry.swift`,
`LinuxLocks.swift`, `Locks.swift` and `PortTable.swift` with strict memory
safety against a module named `Glibc` that declares glibc's types and
signatures (an integer `pthread_t`, a 32-bit key, the nonnull marks, written
from memory of its headers) over the Mac's calls, and runs the product's
own `create`, `join`, `detach` and `sample`. No warning in the six files;
five of six checks red on 47994a4d's files, none on these
(`build/shapes-old.txt`, `shapes-new.txt`). It is no Linux run: the thread
library, the clocks and the C headers are not Linux's.

### Part 3: the marker's port

`startMarkerThread`'s store stays: it makes the port visible before a
worker starts, which the marker's own store does not promise. With rule 2
it is the same number, so no order of the two stores matters.
`theMarkersPortReadsItsCPUTimeAfterACycle` runs on both systems; it does not
make the old narrow order, which rule 2's tests cover. The two parked tests
that could pass with nothing measured (165) now first wait until the
marker's port reads a CPU time.

### Part 4: the words go

`the publishing thread itself, whose port changed`, its constant, the
`hasPort` of both systems and `Platform/ThreadIdentity.swift` are gone. The
product can no longer refuse the publishing thread its own state for that
reason, so the words would never be true; and a test could reach them only
by breaking the process's one table on Linux, under every other test's
threads. A caller is a worker when its port is the one in the worker's line.
The refused path takes no lock now. `mayUse` is not touched. The next red of
NAT-15 on Linux, if there is one, is another thread and says which.

### Part 5: texts

`PLAT-5` with both variants, the switch table's struct and two rows,
`docs/modules/linux.md`'s table of forms, `docs/CONTEXT.md`'s port table,
a dated note in `docs/modules/publisher-owner-linux.md`.

### What ran

Debug, by name: `PortTableTests`, `PlatformTests`, `PlatformRuleTests`,
`CoreWordRuleTests`, `SwitchTableTests`, `InvariantsTests`,
`CompileRecordOwnerTests`, `CompileRecordTests`, `LinuxRowsTests` and the
four marker and young collector tests touched or beside them
(`runs/suites-final.txt`). A clean debug build has no warning of the Swift
compiler (`build/clean-build.txt`; its one line is clang's on an unused
argument). No gate, no sanitizer, no seeded build, no Linux, no device.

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
