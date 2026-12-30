# 165. The publishing thread's state on Linux: no other thread used it; a live thread's port can change

2026-12-30. Brief: `docs/modules/publisher-owner-linux.md` (its "As
measured" and "As built" hold the details). Commits cf4116a8, 783e8d94,
8a10c3e7, bcc81fe7 on ea8c2ec5. Row NAT-15, unchanged.

## What is not met, first

 - **The fault is not fixed.** This module was a study and a message;
   its brief asked for no fix. Until the port table is fixed, the VM
   tests on Linux can be red again as they were once on 2026-12-30
   (164): any test that expects no native verifier failure while a
   compile thread lives. The fix is the open list's item 1, to be
   briefed.
 - **That the red run of 164 was this fault is a deduction.** The fault
   is shown on Linux (below). The red run kept no message, and the four `linux` runs made after the
   message went in were green: no run has printed the new words for the
   real failure.
 - **Two of the rule's sentences are not held to their words.** Rule 2
   says the message is kept in the binding's messages: it is kept beside
   them, in four slots of its own, since the binding's list is written
   without a lock inside stops and participations and a refused caller
   can be anywhere; `VM.nativeVerifierMessages` answers both. Rule 3
   says the failure's path takes no lock a thread inside the VM could
   hold: on Linux it takes the port table's lock, a leaf the check's own
   `port()` has just released. Both kept by the main session.
 - **Part 3's test switch was not built.** The window is inside
   `Platform/LinuxThreads.swift`, which the brief closed and the Mac
   does not build. A copy of the table's logic as a Mac program, and a
   test case kept out of the tree, stand in its place.
 - **No test in the tree reaches the words "the publishing thread
   itself, whose port changed"** or the Linux `hasPort` behind them. The
   kept case reached `hasPort` once, in a container.
 - **Not run:** no sanitizer on the new code (the night's), no device, no
   weekly run.

## Expected results that moved

None. The VM shard has one test more (818 on the Mac, 835 in each Linux
piece); four rows were added to the core words' table for the new
atomics.

## What was found

 1. **No use of the publishing thread's own state by another thread.**
    Each of the 19 places under `Sources/` that reach the state, and the
    tests', has its row with the thread that makes it and what the owner
    word is then (the brief, "Every use and its thread"). The first and
    the last moments of the thread hold no use either.
 2. **On Linux a live thread's port can change.** A port there comes
    from a table keyed by `pthread_t`. `PlatformThread.join` is two
    steps: `pthread_join`, after which glibc may give the ended thread's
    `pthread_t` to a new thread, and then the removal of the table's
    entry for that `pthread_t`. A thread created between the two gets a
    port at its first look; the late removal takes that entry; its next
    look gives it another port. `detach` has the same window.
 3. NAT-15's check compares the owner word, a port, with the caller's.
    After such a change every later use by the compile thread itself is
    refused. In the red run the host's own uses up to the assertion are
    made while the word is 0, and the failure that counts without a
    message is this check's only: so the refused caller was the compile
    thread itself, by reading.

## Decided

 1. A refused use says who: `the publishing thread's own state used by
    another thread while it lives: the owner word reads <none | starting
    | port N>, the caller's port is M, the caller is <worker I of the VM
    | the process's main thread | neither a worker of the VM nor the
    main thread | the publishing thread itself, whose port changed>`.
    The last is told on Linux by the table's entry for the owner's port
    holding the caller's `pthread_t` and CPU clock
    (`Platform/ThreadIdentity.swift`).
 2. The first four refused uses of a VM are kept, with no lock of the
    VM: four slots beside the owner word, each taken by one
    compare-exchange. The check itself (`mayUse`), the thread table and
    how a thread starts and stops are not touched; the check's load and
    compare are the same instructions in each of the 17 functions that
    hold it.
 3. No fix in this module. What a fix has to hold is written for its
    brief: a thread's port is its own for its life; a creator is
    answered the thread's own port; a port names its thread or nothing.
 4. The case that shows the fault is kept out of the tree
    (`~/kajo-scratch/publisher-owner-linux/part1/PortAcrossJoinTests.swift.txt`):
    it drives `join`'s two steps itself, so it is no test of a fix, and
    in a whole suite it would make the fault in another test.

## The review (step 4a)

A fresh reviewer read the range without the builder's summary, in about
four minutes; it says what it read only in part (`docs/modules/linux.md`,
two lessons files). It found no error in the VM code and held the five
steps of the reading, each against the file. Seven things stood, all
texts or the kept case, written in bcc81fe7: the kept case cannot turn
green after the fix it suggested; no test reaches the branch meant to
give the evidence (the case now asks `hasPort` too); a sentence on the
disassembly said more than it showed (the check is the same in all 17;
around it 7 functions differ in the refused call's argument only, 6 also
in field offsets of a struct one pointer larger, 2 in registers, 2 more);
the rounds' binary was not recorded; the lock; one row missing. Two
turned out otherwise when the builder read them: the marker's stale port
needs a narrow race, and the two tests it reaches lose their CPU line
only. No product code changed after the review, so no second one ran.

## How it was checked

The rule was written before the work existed
(`~/kajo-scratch/publisher-owner-linux/verify/rule.txt`), its additions
before each run.

 - **The diff's limits**, by reading: `LinuxThreads.swift`, `mayUse` and
   the threads' start and stop untouched; under `Sources/KajoVM/` only
   the message.
 - **The uses**, by the main session's own search: 19 under `Sources/`,
   each with its row.
 - **The message**, by the main session's run of the three owner tests
   on bcc81fe7: each kept message has the owner word, the caller's port
   and what the caller is. Before the change the broken variant's test
   was red on an empty list (the builder's kept file, not a run of the
   main session).
 - **The fast gate without `linux`**, the builder's, read from its log,
   each rc=0 on bcc81fe7: `check-tier-test` 41 s, `clean-build` 21 s (0
   warnings), `swift-test` 781 s (1406 tests), `kernel-test` 155 s,
   `jit-default` 153 s, `ios-check` 24 s, `arc-check` 140 s, `golden`
   29 s.
 - **The fault on Linux**, the main session's run, what each outcome
   would mean written first: the kept case alone in a container of its
   own, on a copy of bcc81fe7. Round 1: the same `pthread_t`, the
   thread's port 2 and then 3; `hasPort` of its first port true on that
   thread and false on the test's. Shown.
 - **`linux`**, the main session's, four whole runs on bcc81fe7, one
   after another, each read before the next: Each ended rc=0 (1990, 1790, 1944 and 1866 s) with its six pieces green: 835 VM tests plain and 835 under load, twelve loops alive at the end of each loaded piece. None printed "whose port changed". The first compiled
   the Linux branch nobody had compiled, with no warning of its own (55
   warnings, the 39 of `KajoVM` all `Headless.swift`'s known kind).
 - **Not seen on the Mac**, the builder's rounds, their number and bound
   written first: the failing test with its configuration alone, 60
   rounds of 60; the seven hot-JIT random tests side by side, 10 of 10;
   twelve busy loops alive at each round's end. The Mac cannot show the
   order found; the rounds say no second way showed itself.

## Found beside the module

 - On Linux a creator can be answered the port of an ended thread
   (`PlatformThread.create`'s look and `port`), when that thread's entry
   was never removed: the tests' `TestThread.join` is a raw
   `pthread_join`. `startMarkerThread` stores the creator's answer over
   the marker's own, so in a narrow order the marker's CPU time reads 0
   on Linux, and the CPU lines of `aParkedVMDoesNotWakeItsMarker` and of
   the marker in `aParkedVMDoesNotWakeItsYoungCollector` pass without
   measuring. By reading.
 - The table's `byPort` is never emptied.
 - No signal is sent by port: the fault stops or signals no wrong thread.
 - `arc-check` keeps no disassembly of the functions that hold this
   check; the builder disassembled the gate's release `kajo` itself.

## Leads

 - The fix (the open list's item 1): the port in a slot of the thread
   itself, set once, would end every way found; the table's logic built
   and tested on the Mac too, since a build agent cannot run Linux.
 - With the fix, whether the words "whose port changed" and the Linux
   `hasPort` stay (a test must reach them) or go.
