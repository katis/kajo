# The native verifier's failure on Linux: who used the publisher's state

## Status

Brief, 2026-12-30, by the main session. Item 1 of `docs/OPEN.md`, "Next,
in order": a follow-up for a red a module's verification met (decision
164). A study with one small change to a slow path of the VM core: the
failure says who. No fix is asked before the cause is known.

Recorded: decision 165.

## What happened

`linux` on 796dbdfd, the VM tests under load (`vm-tests-load`, twelve
busy loops beside the tests), once:
`randomProgramsAgreeWithTheirModelUnderTheHotJitSpecialSends`, config
`collectEveryAllocation`, seed 2, failed its line
`v[.nativePublicationStops] == 0 && v[.nativeVerifierFailures] == 0`
(`Tests/KajoVMTests/Workers/RandomPrograms.swift`): one or more counted
verifier failures, and the test's message, which prints
`VM.nativeVerifierMessages`, was empty. The program's answer was right.
The same piece was green in the run after it on the same commit and in
the six runs before whose lines are kept, the last with the same 834
tests. The commit under test changed nothing in `Sources/KajoVM/`.

Two places count `nativeVerifierFailures`
(`Sources/KajoVM/Native/NativeUnits.swift`): `nativeVerifierFailed`,
which first appends its text to the binding's messages, and
`publisherStateMisused`, which keeps none. So by reading, not from a
message, the failure was row NAT-15's: "the publishing thread's own
state used by another thread while it lives" (decision 138,
`docs/modules/jit-report-race.md`). The check is
`NativePublisherOwner.mayUse`: the owner word is 0 (no thread), the
calling thread's port, or `starting` from before the thread is made
until its first act (`ownPublisherState`).

## What is not known

 - Which use of the state it was, on which thread, and what the owner
   word held (a port, or `starting`).
 - Whether it is Linux's alone. On the Mac a thread's port is the
   kernel's (`pthread_mach_thread_np`). On Linux it is a number from a
   table keyed by `pthread_t` (`Sources/KajoVM/Platform/LinuxThreads.swift`):
   registered by the creator after `pthread_create` and by the thread
   itself at its first `ThisThread.port()`, whichever is first; an entry
   is removed at `join` and at `detach`; a stale entry is told apart by
   the thread's CPU clock id, and only when the caller is the thread
   itself. A thread whose port changed while it lives would fail the
   check on its own state.
 - Whether the load matters, or only the number of runs.

## The rule, written before any number

 1. **Every use has its thread.** Part 1's table lists each place that
    reaches the state (`own` on the publisher's pointer, and any other
    way to it that is found) with the thread or threads that can make
    it, by the code that calls it, and what the owner word holds then.
    No row says "unknown"; a row that cannot be settled by reading says
    what was read and what would settle it.
 2. **The failure says who, and a test fails without that.** After part
    2 a failure of NAT-15's check keeps a message in the binding's
    messages that names the owner word (none, starting, or the port),
    the calling thread's port, and what the caller is as far as the VM
    knows without a lock that the caller may hold (a worker of the VM by
    its index, the process's main thread, neither). The broken variant
    `jitReportReadsOwn` has a test that reads that message; it fails on
    the code before part 2.
 3. **Nothing else changes in what runs.** The check's fast path is as
    it was: one load and one compare, the slow path one out-of-line
    call. No lock is taken on the way to the message that a thread
    inside the VM could hold. No counter is added.
 4. **A reproduction is seen or it is not, and the number is said.**
    Part 3's rounds and its bound are written into the brief before the
    first round. "Not seen in N rounds" is a result.
 5. **A cause that is found is not fixed here** unless the fix is in
    the test or in a text. A fix in the VM, in the port table or in the
    start or the end of the publishing thread is a change to a
    concurrent protocol or to the platform layer: it is handed back
    with the case, and the main session briefs it.

## Starting positions (from reading, not from a run; part 1 checks each)

 - `own` is read in `NativeBinding.swift` (the bind, before any thread;
   the release of the compiled units at the binding's end),
   `NativeUnits.swift` (`takeRequest`, `resolve`, `publishNext`),
   `NativeRetirement.swift` (`serviceRetired`), `NativeCompile.swift`
   (`handOverRecord`, `compileRecord` under the broken variant,
   `compileStep`, `startCompileThread` before the word is `starting`,
   `stopCompiling`, `compileBatch` and what it calls) and
   `NativeDeps.swift` (`nativeRebindDefer`, `nativeRebindService`).
 - `startPublisherThread` and `startCompileThread` store `starting`,
   then create the thread; the thread's first act stores its port;
   `stopPublisherThread` joins and stores 0. Where the compile thread is
   stopped and whether its word is cleared before every later use (the
   binding's end, a VM closed while a worker is in C) was not read.
 - A test can drive the steps on its own thread when no compile thread
   runs (`VM.compileNativeNext`, `publishNext`).
 - The failing test runs the hot JIT with special sends; which threads
   it has besides the workers and the compile thread was not read.

## Parts

 1. **Read.** The table of rule 1, in this file ("As measured"), with
    the lines. The port table on Linux read for a way a live thread's
    port changes or two live threads share one: each way found or ruled
    out by the lines. The first and the last moments of the publishing
    thread read for a use by another thread between `starting` and the
    first act, and between the thread's end and the store of 0. If a
    use by another thread is found by reading: say it first, and go on
    to parts 2 and 3 so that a run shows it.
 2. **The message** (rule 2 and 3), with its test. The random programs'
    line prints it as it prints the others.
 3. **Try to see it on the Mac.** The failing test's own configuration
    and seed, repeated under load, the rounds and the bound written
    first. If part 1 named a window, a test switch that widens it (a
    broken variant in the form the others have, off by default, with its
    row in the switch table) and the run with it. What is seen is kept
    with its message.
 4. **Texts**: NAT-15's row if what holds it changed; "As built" here.

## What is not asked

 - No fix in the VM (rule 5). No change to `LinuxThreads.swift`.
 - No Linux run: Docker is the main session's. After the hand-back the
   main session runs the loaded Linux piece again with the message in,
   a number of times written first.
 - Nothing about the other verifier failures, which keep their text.

## As measured (part 1, 2026-12-30, on ea8c2ec5)

**Found by reading, first: on Linux a live thread's port can change.** No
use of the state by another thread was found. The way:

 1. A thread A has ended. Its joiner is in `PlatformThread.join`
    (`LinuxThreads.swift`), between `pthread_join(raw, nil)` (line 102)
    and `ThreadTable.joined(raw)` (line 103). A's `pthread_t` is free from
    line 102 on; the table's entry for it goes only at line 103.
 2. Any thread of the process creates a thread B, and glibc gives B the
    same `pthread_t`. The creator's look (line 96, `verify: false`) finds
    A's entry and answers A's port.
 3. B's first act (`ownPublisherState`) asks for its own port: the entry's
    clock is not B's, so B gets a new port, n (lines 49 to 54), and the
    owner word is n.
 4. A's joiner goes on: line 103 removes the entry of that `pthread_t`,
    which is B's now.
 5. B's next `ThisThread.port()` finds no entry and gets n + 1 or later.
    The owner word says n. From here every `own` of B's fails the check.

It needs a second VM (or any other joiner) ending at the moment a VM
starts, which the random programs' shard has all the time, and the joiner
stopped between two lines, which load makes likelier. It ends in what the
red run showed: failures counted, no text, a right answer. That the red
run was this is not shown: no run on Linux has printed the ports yet.

`detach` (lines 109 and 110) has the same window for a thread that has
ended, and a surer case: for a thread that still runs (a worker left in C
by `VM.shutdown`) line 110 removes a live thread's own entry, so that
thread's next port is a new one. Nothing reads it today: such a worker
stored its port once, at `backgroundLoop`'s start (`Run.swift:114`).

**The table's logic run.** `LinuxThreads.swift` builds on Linux only. Its
`ThreadTable`, `create` and `join` were copied into a program on the Mac
(`~/kajo-scratch/publisher-owner-linux/part1/table/main.swift`) with two
stand-ins: a Swift mutex, and the thread's id for its CPU clock. The rule
is beside it (`rule.txt`), written first.

| Run | Threads that read two ports in their life |
|---|---|
| the order made (join's two lines apart, a new thread between), 20 runs (`made.txt`) | 20 of 20: A 1, B 2, then 3 |
| nothing made, 8 threads that each create and join, 3 runs of 200 007 threads (`natural.txt`) | 4558, 4656, 4328 |
| the same with a `join` that removes the entry only when it still holds the joined thread's port, 3 runs | 0, 0, 0 |
| beside twelve busy loops, 12 of 12 alive at the end, one run each (`natural-loaded.txt`) | 4453; 0 with the other `join` |

These counts are of Darwin's `pthread_t` and of threads that do nothing
else. They are no rate for Linux.

### Every use and its thread (rule 1)

The word: 0, `starting`, or the port P the publishing thread stored. "The
publishing thread" is the compile thread, or the module files' publisher
thread; a binding has one `NativePublisher` and starts at most one of the
two (`VM.swift:403`). `ownState` is `fileprivate`; in its file it is
touched by `init`, `free` and `own` only, so `own` is the one way to it.

| Use | Reached from | Thread | The word |
|---|---|---|---|
| `NativeBinding.swift:436`, the spans' start | the bind | the one that makes the VM | 0: no thread was started |
| `NativeBinding.swift:502`, the units released | `unbindNative`, from `VM.destroy` (`VM.swift:598`) and the standalone interpreter's `destroy` (`Interpreter.swift:42`) | the host's | 0: `shutdown` joined and stored 0 (below); the interpreter starts none |
| `NativeCompile.swift:690`, and `handOverRecord` (411) called at 691 | `startCompileThread`, from `VM.start` | the host's | 0: `starting` is stored after, at 692 |
| `NativeCompile.swift:618` `compileLoop`; 650 and 659 `gatherWait`; 411 at the loop's end (641) | the compile thread's entry, after `ownPublisherState` (695) | the publishing thread | P |
| `NativeCompile.swift:669` `compileStep`, and what it calls: `takeRequest` (`NativeUnits.swift:650`), `serviceRetired` (`NativeRetirement.swift:291`; it calls 411 at 373 and `nativeRebindService`, `NativeDeps.swift:271`), `compileBatch` (745; 411 at its end and at 965), `stopCompiling` (734), `publishCompiled` (1001), `nativeRebindDefer` (`NativeDeps.swift:263`) | `compileLoop` | the publishing thread | P |
| the same | `VM.compileNativeNext` (`NativeCompile.swift:1170`), tests only | the test's | 0: no test that starts the thread takes a step itself. The files that take steps were listed by search (24 under `Tests/`, with `publishNativeNext` and `serviceNativeRetired`), and every `thread: true` in them read |
| `publishNext`: `takeRequest`, `serviceRetired`, `resolve` (`NativeUnits.swift:680`), 725, 751, `nativeRebindDefer` | `publisherLoop` | the publishing thread | P |
| the same | `VM.publishNativeNext` (`VM.swift:179`), tests only | the test's, or one thread it makes for it | 0: thread off, each by name (`LateBindingTests` 216, 268, 310, 351) or by default (`retireRuntime`) |
| `serviceRetired` | `VM.serviceNativeRetired` (`VM.swift:248`), tests only | the test's | 0: thread off (`JitTests.swift:436`, `RetirementTests.swift` 446, 456, 626, 636, the seeded variants) |
| `NativeCompile.swift:423` `compileRecord` | the reports, any thread; under `jitReportReadsOwn` only | any | P: the broken variant, the failure wanted. Off, the line is not reached |
| `CompileRecordTests.swift:48` | the hook `.lowered` | the publishing thread | P |
| `CompileRecordOwnerTests.swift:121` (part 2's test, 783e8d94) | `theMessageNamesTheOwnerWordAndTheCaller` | a thread of the test's, one at a time; no publishing thread was started | what the test wrote: `starting`, or 2^32, which is no thread's port. The refusal is wanted; the word is 0 again after each |

`enterTimed` and `leaveTimed` take the pointer `own` gave their caller.
`setNativePublishHook`, `nativeRequests`, `NativePublisher.handed` and
`.thread` are fields beside the state, not in it. A worker reaches none of
these: its requests go through the queue under `requestLock`.

**In the red run** the compile thread runs, no replacing step does
(`special` runs without it), and the assertion is read before the VM ends.
The host's own uses up to there are the bind and the start, both at 0. So
the failing use was the compile thread's own, at a port other than P. That
is a deduction from the table; the message is to show it.

### The first and the last moments

 - From `starting` (`NativeCompile.swift:692`, `NativeUnits.swift:876`) to
   the thread's first act: the host creates the thread, stores
   `ps.thread` and returns from `VM.start`. The workers run already
   (`VM.start` makes them first) and none uses the state. No use.
 - From the thread's last use (`handOverRecord`, 641) to the store of 0
   (`NativeUnits.swift:899`): `stopPublisherThread` waits in the join. No
   use. A reader on another thread takes the record handed over.
 - Not read before: **the compile thread is stopped in one place**,
   `stopPublisherThread`, for both kinds of thread: first in
   `VM.shutdown` (`VM.swift:415`), and by `endNativePublication`. It joins
   with no bound, stores 0, and forgets the thread, so a second call does
   nothing. A VM closed while a worker is in C has joined the publishing
   thread first; `destroy` then keeps the whole VM and never reaches
   `unbindNative`.

### The port table, the other ways

| A live thread's port changes, or two share one | Found |
|---|---|
| a late `joined` or `detach` (above) | yes |
| the thread's clock reads differently later | no: glibc makes the clock id from the thread's id, which it keeps; an error reads as -1, and a creator's -1 only makes the thread's own first look register anew, before it stores a port |
| the creator's registration overwrites the thread's own | no: with `verify: false` an entry that is there is answered, never replaced |
| two live threads, one port | no: one `pthread_t` belongs to one live thread, and a thread that looks for itself takes an entry only when the clock is its own |
| the number wraps | after 2^32 threads |

Beside it, not this module's, for the brief of the fix:

 - **The creator's look can answer an ended thread's port** (line 96, and
   `port`, line 114): with `verify: false` a stale entry is taken as it is.
   A stale entry needs no race: a thread joined by a raw `pthread_join`
   keeps its entry for good. The tests' `TestThread.join`
   (`Runtime.swift:207`) is one, and its thread has an entry once it read
   its port.
 - **The marker's port can stay the dead one.** `startMarkerThread` stores
   its look (line 114) into `machThread` after the thread was made
   (`Marker.swift:403`); the marker stores its own
   (`Marker.swift:343`). The dead port stays only in one order: the
   creator looks before the marker's first look, and stores after the
   marker's store. In the other orders the creator's look answers the
   marker's new port, or the marker's store comes last. So this end does
   need a race, a narrow one, where the stale entry does not.
 - **Then two tests measure less than they say.** `markerCPUNanoseconds`
   answers 0 when the port's clock no longer reads, so
   `aParkedVMDoesNotWakeItsMarker`'s line on CPU and the marker's in
   `aParkedVMDoesNotWakeItsYoungCollector` pass with nothing measured.
   Their lines on the marker's wake-ups are counts of the marker's own and
   still measure; so does the young collector's CPU, whose port only that
   thread stores.
 - **A joiner that waits for the table's lock** at line 103 widens part 1's
   window as a stopped joiner does; every `port()` of every thread takes
   that lock.
 - `byPort` is never emptied: an entry stays for each thread the process
   ever made.

### The starting positions

 - The list of uses: held; the lines are above.
 - The start, the first act, the stop: held. What was not read is above.
 - A test drives the steps when no thread runs: held, each caller read.
 - The failing test's threads: the test's own thread as host, the workers,
   the watcher, the marker, the young collector and the compile thread,
   and in the same process every other test of the shard with theirs.
 - "An entry is removed at `join` and at `detach`": held, and it is the
   fault: what is removed is whatever entry has that `pthread_t` then.
 - Part 3 asks for a switch that widens the window. The window is inside
   `LinuxThreads.swift`, which this brief does not change and the Mac does
   not build, so there is none. The program above and the case kept for
   Linux (As built) stand in its place.

## As built

### Part 2: the message

A refused use of the publishing thread's state now reads, in
`VM.nativeVerifierMessages`, and in the trap's line where failures trap:

> the publishing thread's own state used by another thread while it lives:
> the owner word reads port 11011, the caller's port is 3859, the caller is
> neither a worker of the VM nor the main thread

 - The owner word is `none`, `starting` or `port N`. The slow path reads it
   again: the check itself (`mayUse`) is not touched, so a word that moves
   between the two loads is shown as it is after. `none` can come from
   there only.
 - The caller is `worker I of the VM`, `the process's main thread`,
   `neither a worker of the VM nor the main thread`, or, beyond what rule 2
   asks, `the publishing thread itself, whose port changed`. On Linux the
   last is told by the port table's entry for the owner's port: its
   `pthread_t` and its CPU clock are the caller's
   (`ThisThread.hasPort`, `Platform/ThreadIdentity.swift`; on the Mac a
   thread keeps its port, so there it compares the two). It is what part
   1's order would print. **No Linux build has compiled that branch, and no
   test in the tree reaches it on either system**: the test compares its
   words only, and on the Mac a refused caller's port is never the
   owner's. If `hasPort` wrongly answered false, the message would say
   "neither" of the compile thread itself. The case for Linux asks it
   (part 3).
 - **No lock of the VM.** The words go into four slots beside the owner
   word (`NativePublisherMisuse`), each taken by one compare-exchange; the
   first four refused uses of a VM are kept, since after a port change
   every later use fails too. They are not in the binding's own list
   (`NativeBoundList.messages`), which is written inside participations and
   stops without a lock, where a refused caller may be anywhere.
   `nativeVerifierMessages` answers the list and then these, so each test
   that prints it prints them, the random programs' line among them: it
   needed no change.
 - **One departure from rule 3's words, on Linux.** The rule allows no lock
   "that a thread inside the VM could hold", and the port table's lock is
   one: the compile thread takes it at every `own`, also inside a
   participation. The slow path takes it again, in `port()` and `hasPort`.
   It is safe: the caller cannot hold it, since the check's own `port()`
   has just released it; and it is a leaf, held for one look or insert in a
   dictionary, with nothing waited for under it. On the Mac no such lock
   is taken.
 - **What a refused use costs on Linux**: that lock up to `workerCount` + 3
   times, the check's own included (three times when the caller is the
   publishing thread itself, which is asked first), and a string built,
   which only a build that traps reads. After a port change that is every
   later `own`, also when the four slots are full.
 - No counter is added; four `Atomic`s with their rows in the core words'
   table.
 - The fast path, in a release `kajo` before and after
   (`~/kajo-scratch/publisher-owner-linux/build/checks.py` counts it, output
   in `checks.txt`): 17 functions hold the check, 20 checks in all. The
   check's own load, compares and branches are the same in all 17; on the
   refused side the call's argument is another. In 7 nothing else differs.
   In 6 one to three loads or stores of `NativePublisher`'s later fields
   are 8 bytes further, since it has one more pointer. In 2
   (`compileRecord`, `gatherWait`) the same instructions use other
   registers. Two changed more, neither hot: `bindNative` (1624 to 1622
   instructions) and `unbindNative` (243 to 247), which inline the
   publisher's making and its `free`.

Tests, in `CompileRecordOwnerTests`: the broken variant's test reads the
owner's port, its own and "neither" from the message; before the change it
failed on an empty list (`build/owner-before.txt`).
`theMessageNamesTheOwnerWordAndTheCaller` has the other words, a worker by
its index, the order and the four kept of six.

**Since `docs/modules/port-table-linux.md` (2026-12-30)** a thread's port
on Linux is its own for its life, so the words `the publishing thread
itself, whose port changed` and `ThisThread.hasPort` are gone; a caller is a
worker when its port is the one in the worker's line, and the message takes
no lock on Linux either.

### Part 3: the rounds, written before the first

By part 1 the Mac cannot show the order found: a port there is the
kernel's. The rounds ask whether there is another way to the same failure.
Each round is one test process beside twelve busy loops, made as
`scripts/gates-lib.sh` makes a loaded gate's (`gtimeout 1500 yes`, one
replaced when it ends), the debug build, the loops alive counted at each
round's end (`rounds/rounds.sh`).

 - **A**: the failing test, config `collectEveryAllocation` alone
   (`KAJO_RANDOM_ONLY`), its ten seeds, seed 2 among them: 60 rounds, or
   what 60 minutes hold.
 - **B**: every random programs' test under the hot JIT, all their
   configurations side by side in one process, so that VMs start and end
   beside each other as in the red run: 10 rounds, or what 60 minutes hold.
 - Seen: a round whose log holds "used by another thread". A round red for
   another reason is kept and said.

**Not seen**, on part 2's sources: A in 60 rounds of 60 (09:19 to 09:34,
`rounds/A.txt`), B in 10 rounds of 10 (09:34 to 10:26, seven tests each,
`rounds/B.txt`). Every round passed with 12 of 12 loops alive at its end. So
no second way showed itself; the rounds could not show part 1's.

Which binary: both ran with `--skip-build`, and the rounds' files do not
record it. The files' times say it (read after the review): the debug test
binary was linked at 09:16:22, seven seconds after the last edit of a
source, and 783e8d94 took those sources at 09:19:38. It was still that
binary after the rounds, when a plain `swift test` found nothing to build
(`runs/suites.txt`). `A.txt` says `dirty=0` and `B.txt` `dirty=1`: during B
this document had one changed line, a type's name, committed with 8a10c3e7;
no source was changed.

**The case for Linux** is a test kept out of the tree:
`~/kajo-scratch/publisher-owner-linux/part1/PortAcrossJoinTests.swift.txt`.
It makes the order of part 1 with the real `PlatformThread.create`,
`ThreadTable.joined` and `ThisThread.port()`: join's two steps apart, a new
thread B with the same `pthread_t` between them. By reading it fails on
today's table.

 - **It shows today's fault and is no test of a fix.** It drives the two
   steps itself, so a fix inside `join` does not reach it: it would stay
   red on a right product, or no longer compile. It must be rewritten with
   the fix, or the fix gives the real `join` a seam between its steps that
   a test can drive.
 - **It runs alone**, by `--filter`. In a whole suite a thread of another
   test can take A's `pthread_t` after the raw join; the late `joined`
   then removes that live thread's entry, and the case makes the fault in
   the other test.
 - After the port it asks `ThisThread.hasPort` with B's first port: on B,
   true expected; on the test's own thread, false. This is the one run of
   the branch that names the publishing thread.

It was compiled and run on the Mac in a scratch copy, with a `joined` that
does nothing: 9739 and 9739, true and false, passed
(`runs/case-on-mac-2.txt`). It has not run on Linux.

What a fix has to keep, for its brief: the entry a joiner removes is the
joined thread's own, not whatever has that `pthread_t` by then. In the
copied table a `join` that notes the port before it joins, and removes the
entry only when it still holds that port, read no change in 800 000
threads. `detach` of a thread that still runs needs its own answer.

### Part 4: texts

NAT-15's row is as it was: the rule, its broken variant and the verifier's
words did not change. No test switch was added, so the switch table is as
it was.

### What ran

Debug, by name, on part 2's code: `CompileRecordOwnerTests`,
`CompileRecordTests`, `SwitchTableTests`, `InvariantsTests`,
`CoreWordRuleTests`, `PlatformRuleTests`, `PlatformTests` and the files
`JitTests`, `HotTests`, `LateBindingTests`, `RetirementTests`: 89 and 1
tests passed (`runs/suites.txt`). The random programs' tests under the hot
JIT ran in B. No gate, no sanitizer, no Linux, no device.

## Checks

The builder's own tests; then the review (step 4a), since part 2 changes
the VM core; then the fast gate `just check` with what the diff owes.
`tsan-load` is the night's. `linux` is the main session's.

## Open questions

None for the owner.
