# The native verifier's failure on Linux: who used the publisher's state

## Status

Brief, 2026-12-30, by the main session. Item 1 of `docs/OPEN.md`, "Next,
in order": a follow-up for a red a module's verification met (decision
164). A study with one small change to a slow path of the VM core: the
failure says who. No fix is asked before the cause is known.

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

## Checks

The builder's own tests; then the review (step 4a), since part 2 changes
the VM core; then the fast gate `just check` with what the diff owes.
`tsan-load` is the night's. `linux` is the main session's.

## Open questions

None for the owner.
