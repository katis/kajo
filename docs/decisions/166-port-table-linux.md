# 166. A thread's port on Linux is its own for its life: it lies in a slot of the thread

2026-12-30. Brief: `docs/modules/port-table-linux.md` (its "As measured"
and "As built" hold the details). Commits 8b84ee9c, eb9146ed, 1768db1e on
47994a4d. Row PLAT-5, new.

## What is not met, first

 - **The fast gate was red once.** The builder's `swift-test` on
   1768db1e ended rc=1 on one test of the compiler shard,
   `ForeignAwayFollowupTests.aCallThatGoesAwayWhileTheWatcherDecidesToSleepIsSeen`,
   its broken arm: `fired=2 heldInHook=false ranWhileHeld=true
   sparesStarted=1`. Read to its line: the test's hook holds the
   scheduler lock and waits up to 10 seconds for the Process's long call
   to be in C; the wait ran out, so the order the test asserts was never
   made, and its second expectation fails only for that. Why the Process
   did not reach its call is not known. On the Mac this module's product
   diff is a comment and the text of a refused NAT-15 use, and the new
   table is called by its tests only: by reading the diff cannot reach
   it. The main session's second run of the gate on the same commit,
   its rule written first, ended rc=0 (822 s, 1416 tests). The red is
   not made green by that; it has its own line in the open list.
 - **`linux` was red once.** The third of the main session's runs on
   1768db1e ended rc=1: five pieces green, the loaded VM tests among
   them, and the plain VM tests red on one test,
   `RelocationTests.withoutThePinRuleTheFrameObjectIsMoved`, at line
   177: the object its Process's frame holds was not frame-pinned after
   the final mark. Read to its line: the tests' helper waits until the
   Process is running and then marks, but the method makes two sends
   before it stores the object in its temp, so "running" comes before
   the frame holds anything. No code on that path asks for a port; by
   reading the diff cannot reach it. Shown on the tree before the fix:
   with that window made a million loop turns wide (a probe in a scratch
   copy), both tests of the helper fail at the same line. Not shown:
   that run 3's red was this window; 200 loaded rounds of the two tests
   on each tree, before and after the fix, were all green. A fourth whole run, its rule written before it, ended rc=0. The
   red is not made green by that; it is the open list's item 1.
 - **No sanitizer has run the Linux side.** The sanitizer's pieces do not
   run on Linux (`docs/STATUS.md`, decision 63). The table's logic is
   the same type on both systems and the Mac's `tsan-load` runs its
   tests at night; the thin Linux layer over it (`LinuxThreads.swift`)
   is run by `linux` without a sanitizer.
 - **One order is outside the rule**, and PLAT-5 says so: a thread whose
   other slots' destructors ask for its port as it ends is given
   another, and one given in the system's last round of destructors
   keeps its entry. No key of Kajo's has such a destructor (by the
   review's search); a C library of a user's that calls back into Kajo
   from a destructor is not excluded.
 - **That the red `linux` run of 164 is gone is not shown by runs.** It
   came once in twelve loaded runs; here the loaded piece was green in
   each of the four runs and no run printed a refused use but the two
   tests that make one. What shows the fault
   gone is the rule's tests on Linux and the reading: nothing gives or
   removes a port by `pthread_t` any more.
 - **A CPU-time read still reads the clock outside the table's lock**, as
   before: a thread that ends in between reads as an error, unless the
   kernel has given its thread id again by then.
 - **Not run:** no night, no device, no weekly run, no seeded build.

## Expected results that moved

 - The table of wordings inside
   `CompileRecordOwnerTests.theMessageNamesTheOwnerWordAndTheCaller`
   has three rows, was four: the words removed (decided 4).
 - The VM shard has 828 tests on the Mac, was 818; each Linux piece 845,
   was 835.
 - No golden checksum, size ceiling, fixture or skip row moved.

## Decided

 1. On Linux a thread carries its port in a thread-specific slot (a
    pthread key). `PlatformThread.create` takes the number before
    `pthread_create`, hands it to the trampoline and keeps it in the
    `PlatformThread` it answers; a thread `create` did not make gets one
    at its first look. The slot's destructor takes the entry out as the
    thread ends, and nothing else does: `join` and `detach` are one
    system call each. Nothing gives or removes a port by `pthread_t`.
 2. Both the new thread and its creator fill the entry, so it reads from
    the moment `create` returns; the creator fills it only while it is
    still there and empty, so a late creator cannot bring back an ended
    thread's entry.
 3. The table's logic is a type of its own (`Platform/PortTable.swift`),
    built on both systems and used by Linux's threads only, so its tests
    run on the Mac. The table as it was is its broken variant
    `keyedByThread`; a second, `notesAnEndedThread`, breaks decided 2.
    Each of the rule's points has its test with the variant as an
    argument, seen red on the old logic first.
 4. NAT-15's words "the publishing thread itself, whose port changed" and
    `hasPort` go, with `Platform/ThreadIdentity.swift`: they can no
    longer be true (but in the order outside the rule). A refused use
    still says the owner word, the caller's port and whether the caller
    is a worker, the main thread or neither. `mayUse` is untouched.
 5. `startMarkerThread`'s store of the marker's port stays: it is now the
    marker's own number always. The two parked tests first wait until
    the marker's port reads a CPU time, so their CPU lines measure.
 6. The Mac's ports are the kernel's and are not touched.

## What the brief had wrong

The list of a port's readers was incomplete: the CPU-time read has more
callers, three of them for the compile thread in `Shell/Shell.swift`,
through the creator's `PlatformThread.port`. They read 0 or nil after the
thread's end, as before.

## The review (step 4a)

A fresh reviewer read `47994a4d..eb9146ed` without the builder's summary,
in about five minutes; it says what it read in part. No fault in the
product code; each order of the creator's note, the thread's start and
its end gone through, a failed `pthread_create`, a foreign thread, both
detaches and a raw join. Four things stood, in 1768db1e, tests and texts:
one new test kept its ports under a lock the sanitizer does not see on
Linux (each maker now fills its own array); the tests' waits had no
bound (120 s now, a wait that runs out says how far the order got); "As
built" described the Mac's machine code as Linux's (on Linux every look
calls `swift_once`, as the old table's static did; by a probe of emitted
code, not a Linux disassembly); the order outside the rule was wider
than the comment said (the last round of destructors). For this record:
`theMarkersPortReadsItsCPUTimeAfterACycle` passes on the old table too;
it checks that the port reads and is not rule 2's guard. No product code
changed after the review but one comment.

## How it was checked

The rule was written before the work existed
(`~/kajo-scratch/port-table-linux/verify/rule.txt`), its additions before
each run.

 - **The diff's limits**, by reading: under `Sources/KajoVM/` the
   platform files, a comment in `Marker.swift`, the message's code;
   `mayUse` and the Mac's ports untouched. The main session read
   `PortTable.swift` and `LinuxThreads.swift` whole for decided 1.
 - **Red first**: the builder's kept run of the six tests on the old
   logic in the shared type (port 2 then 3; a creator given an ended
   thread's port; 20 of 20 ended threads still named; 1327 of 1600
   creators wrong).
 - **The fast gate without `linux`**, the builder's, from its log on
   1768db1e: `check-tier-test` 41 s, `clean-build` 20 s (0 warnings),
   `kernel-test` 155 s, `jit-default` 154 s, `ios-check` 24 s,
   `arc-check` 139 s, `golden` 29 s, each rc=0; `swift-test` rc=1 (819
   s), then the main session's second run rc=0 (above).
 - **The new tests on the Mac**, in that second run: passed, each
   printing what it compared, each variant's arm showing its fault.
 - **The first Linux build and the new tests on Linux**, the main
   session's, in a container of its own on a copy of 1768db1e: built
   with the 55 known warnings and no other; the port table's, the
   platform's and the marker's tests passed and printed what the
   hand-back said they would (late join 2 and 2; the creator answered
   the thread's own port with its clock; nothing named after the end;
   1600 threads, 1600 ports, none changed, none left; the marker's port
   read 2 190 750 ns). The three owner tests need the lowering's
   library, which that container did not have: a fault of the run, and
   they are read from the gate's runs.
 - **`linux`**, the main session's, four whole runs on 1768db1e, each
   read before the next: runs 1, 2 and 4 ended rc=0 (1924, 1831 and 1849 s), the six pieces green in each: the build with no warning beyond the 55 known, 22 golden kernels, the kernel's 398 tests, the 4 stop cases, 845 VM tests plain and 845 under load, twelve loops alive; run 3 ended rc=1 (1784 s) on the one relocation test (above), its other five pieces green. The owner tests' lines are in each; the
   words "used by another thread" come only from the two tests that
   make them.
 - **The red relocation test**: 200 rounds of the helper's two tests in
   a container beside twelve loops on each tree (0 red, 0 red), then the
   probe on the old tree, its meaning written first (both fail at line
   177).
 - **Rounds**, the builder's: the two new suites 100 of 100 quiet and 30
   of 30 beside twelve loops; before a fault in one test's own broken
   arm was fixed, 4 of 30 were red.

## Found beside the module

 - The relocation helper `framePin` waits for less than it asserts
   (above): two tests, `aFramePinnedObjectIsNotMoved` and
   `withoutThePinRuleTheFrameObjectIsMoved`.
 - The red test above (`ForeignAwayFollowupTests`): its hook waits, with
   the scheduler lock held, for something that may need that lock. Seen
   once; 40 of 40 alone the same hour. Decision 130 fixed one such way
   (a time slice that ends) and said the others were not verified.
 - The functions that test uses keep their state in C globals
   (`Tests/ForeignTestFunctions/functions.c`); whether another test of
   the shard can touch them meanwhile was not read.

## Leads

 - 165's kept case does not compile against the new table (`joined` is
   the variant's only); rule 1's test in the tree takes its place.
 - `fromPort` makes a `pthread_t` from an entry; if the thread ends
   between the look and the use the value may be another thread's. Its
   one caller does nothing with it on Linux today.
