# 170. A blocking region lets the epoch pass

2027-01-01. Brief and the builder's account: `docs/modules/blocking-epoch.md`.
Commits b0febe63 to dc82c5f8 (nine), on 58b7f830. Work files:
`~/kajo-scratch/blocking-epoch/`.

A worker inside a blocking region (a host's call: primitives 150, 164
and 29; the image saver's write; the opening of a C library) kept its
epoch word, polled nothing and began no slice, so another worker's young
collection waited in its epoch wait for as long as the region lasted,
and the relocator's evacuated blocks stayed held (decision 169's "found
beside"). Now the word is quiescent from `blockingBegin` to
`blockingEnd`, and `blockingEnd` stores it as `enterVM` does: 0, E, the
word.

## What is not met, first

 - **A stop still waits for a region.** The worker stays counted; a full
   collection, the marker's two pauses, a save and every other stop wait
   for the host's call, and once one is asked for every other worker
   waits with it. What is cured is the epoch wait alone: young
   collections with no stop asked for, and the relocator's frees. Going
   away, as a call to C does, would end it, and then each user must root
   what its frame names: a module of its own, not briefed.
 - **That no user of a region holds an address into a body, or uses an
   oop after it that no root named, is by reading.** The builder's first
   reading was wrong for one user of five (below), and so was the main
   session's. `holdsBody:` has no default, so a new user has to answer
   the first half; nothing asks the second. In `foreignResolve` a debug
   build's no-stop scope holds part of it (a park, a poll, an
   allocation's slow way between the reading and the rooting); a round's
   service alone there is by reading (FFI-43 says which).
 - **The model does not see an oop held where no scan reaches.** Its Q is
   always named by M's stack; claim 4 has force only in the forms that
   hold a pointer; the new forms are blind to the barrier, termination
   and new-half rules. Said in `docs/models/young-collection.md`.
 - **A host that comes back into the VM on the same worker from inside
   its call** is forbidden by `ShellCallbacks` and stopped by nothing.
   It was broken before and is in one point less so (the word is stored
   again at the region's end). As before: a stop asked for meanwhile
   never ends (the worker is counted twice and parks once; shown by the
   fifth reading's run), rounds scan a stack that runs, the worker's
   stack is not scanned afterwards until its next `enterVM`, and the
   outer Process's registers are overwritten. Not modelled, not tested.
 - **Places that block with no region**, older than this, read and not
   run: the kernel's event primitive (140) where the host's sink writes
   standard output or standard error (a generated app, `kajo run`,
   `kajo test` under a lock); 161; 148 and the file read beside it; the
   host's `wakeMain` and `release` callbacks (they only queue today).
   While one blocks its worker acknowledges no round.
 - **A slow opening made by the loader itself** is tested on the host's
   worker and on the Mac alone (a named pipe as the library); from a
   Process through primitive 174 the region is held by a test hook.
 - **The release bundle (`test-release`) was red by day, on a test older
   than this**: `ForeignParallelTests.theWatcherCountsNoCallSeenTwiceInAStop`
   waits for the watcher to take a look in a stop, and in about 3100
   stops of its 120 s it took none. Red on the head 2 of 2 and on the
   starting commit 2 of 2, the same afternoon, under a rule written
   first (below); the nights passed it in 59 to 276 stops. It enters no
   region after its library is open. Why the day differs is not known,
   and tonight's night runs it on this head.
 - **The cost's two rows of 164 do not meet the rule's own check** (the
   bench's client callback counted no call; the regions counted are
   right), and on 150 and 164 the head runs 26 instructions fewer than
   the base where a region costs 41 more on 29: not explained.
 - **A test of the new suites whose VM thread is truly stuck hangs in
   the VM's shutdown after its 600 s ceiling has reported.**
 - **The loaded sanitizer gate was red once by day, on one test, not
   explained.** `tsan-load` by day on 3b7a6336 (2027-01-01, 11424 s):
   one issue in about 1430 tests and no sanitizer report,
   `CloseWaitTests.aCloseWithAProcessForkingMainAffineProcessesReturns`:
   its wait for more than 5 Processes alive ran out of 150 s with the
   forker alone alive, and the close after it ended in 0.5 s. The wait
   itself takes 0.4 s alone under the sanitizer, on this head and on
   58b7f830 the same (medians 0.394 and 0.374 s quiet, 0.410 and 0.430
   beside twelve loops; forty runs, all green), so the module did not
   slow it; the whole test was 58 times its time alone in that gate and
   the wait about 375 times, so load in proportion does not explain it.
   The test enters no blocking region. Not shown to be the module's and
   not shown not to be (`docs/OPEN.md`).
 - **One night has run it**: 2027-01-02 on 3b7a6336, green, every gate
   (the loaded sanitizer in 9487 s with that test passing, the release
   bundle with the watcher's test in 249 stops, the seeded gate, `soak`,
   Linux with the VM's suites). Pushed after it. No weekly run, no plain
   `tsan`, no device.

## Expected results that moved

 - `scripts/check-hot-path-arc.sh`: the Rounds row names `blockingBegin`
   by its new arguments and has `blockingEnd` beside it (163 names where
   162).
 - `SwitchTableTests`: four rows more (`regionKeepsEpoch`,
   `regionBackSkipsZero`, `resolveRootsLate`, `whileOpening`);
   `InvariantsTests`' list of switches that break no rule one more.
 - `ForeignStateLayoutTests`' table of the switches' places: two rows
   more, and a row may now have no place (`whileOpening` is a closure,
   for which `offset(of:)` answers nothing); every other row is checked
   as before (the review's second and third readings).
 - `docs/INVARIANTS.md`: rows YOUNG-16, YOUNG-17 and FFI-43 new;
   YOUNG-15's words changed.
 - No golden checksum, fixture, size ceiling or skip table; the 198
   earlier result names of the two models keep their states and
   transitions. The seeded gate's held seeds did not move: the whole
   search (200 seeds a variant) gave every variant the same hits and
   first seed as the search kept from 169.

## Decided

 1. **A region whose user holds nothing is quiescent.** `blockingBegin`
    stores the quiescent word under the safepoint mutex, in the hold
    that sets the blocking mark, after the last owed round (a round's
    service advances the word). `blockingEnd` clears the mark under the
    mutex and then stores 0 (seq_cst), reads E (seq_cst) and stores the
    word (release), before the caller reads anything of the heap: the
    order of `enterVM`, for the relocation model's finding 1. Of the
    brief's two ways this is the second, the epoch rule alone.
 2. **A user says what it holds.** `holdsBody:` has no default. `true`
    keeps the word as before: the test primitive 39 alone, which now
    takes its address inside the region, as the model does.
 3. **The rule has two halves**: no address into a body across the
    region, and no oop used after it that no root named for the whole of
    it. A raw oop in a Swift value is named by nothing a collector
    scans.
 4. **What a binding is resolved from is rooted before its library is
    opened** (FFI-43): the method and every structure's class and layout
    are rooted right after they are read, for every way of resolving,
    and every refusal after gives each root back once.
 5. **The epoch part does not ask whether there is a young collection**:
    with `--young stw` a region did nothing at all, and the relocator
    runs there and reads the same words.
 6. **A stop's wait, the rounds' proxy and going away are not changed.**

## The review (step 4a): five readings

Each a fresh agent (Opus 5.6), not given the builder's summary nor an
earlier reading's findings; the builder was given each reading's
findings and stopped again after each.

 1. **One fault, shown by its run**: `foreignResolve` built its
    structures' guards (a class and a layout a guard, raw oops in a
    Swift array) before the region and rooted them after it. A layout
    the class let go of meanwhile was freed by a collection that now
    ends inside the region, its entry given out again as the class's
    next layout, rooted as if it were the old one and found equal by
    the staleness check: C read a field by the old layout (`fffffffffffe`
    where `fffffffe`), silently, for every later call. Partly older: with
    the word kept the entry was already free inside the region and the
    old code rooted a free entry. The brief's table called `layouts`
    Swift values; the main session read the table and did not open the
    function. Fixed (decision 4). Six smaller: places that block with no
    region; two waits with no end; a set of runs not alone; the cost's
    host count; a model text; a comment.
 2. No fault in the code (a short reading, by reading alone). Ten small:
    two rows that said more than a check holds; a refusal not counted in
    the roots' test; `blockingEnd` missing from the hot path table; the
    no-stop scope in `foreignResolve`; texts.
 3. No fault in the code or the model (the protocol's files read whole;
    a probe of its own). **A case with no test**: the region's worker's
    own nursery collected while it stands in the region, new with the
    change. Its probe: 50 of 50 collections ended inside the region and
    50 of 50 values whole; 0 of 50 without the proxy's scan. Added as a
    test with its variant. The held object's test did not make its
    object young; two tests left work running on a throw.
 4. No fault in the code or the model; its probe of the way back (a
    collection takes its epoch between the worker's load of E and its
    store) holds. **The new own-nursery tests waited on each other** when
    the collector thread woke late (about 377 turns of a loop used as a
    clock; shown with 3 ms after the collector's wake: failed after the
    ceiling). Corrected: the owner decides by its own flip. The builder
    found beside it that a ceiling's failure was recorded on a VM thread
    and the test printed "passed".
 5. Nothing to fix before the heavy checks (two probes of its own: a
    region from before H0 to after H1 and a second one over three
    collections, 5 of 5 whole, lost with the deletion barrier off). Two
    lines of the brief: the stop that never ends in a nested turn; a
    warning in the tests' build.

## How it was checked

 - **The main session's probe, written and run before the builder
   started and not shown to it** (`verify/probe-e.swift.txt`): a host's
   call held on the main worker while two background workers allocate.
   On 58b7f830, 3 of 3: the epoch moved 2 and then stood for the 20 s
   the probe gives, the longest epoch wait 19990 ms. On ddb6d7d9, 10 of
   10, and on 78e1faa6, 3 of 3: ten epochs in 49 to 54 ms with the call
   still held, the word quiescent, the longest epoch wait 0.48 to
   0.56 ms.
 - The builder's tests, red on the old Sources for each of the five
   users (the word 1, E 2, a nursery waiting, 0 of 3 collections) and
   for relocation (4 blocks evacuated, 4 held), green after; each broken
   variant shows its fault. 20 of 20 in debug and in release, alone and
   beside twelve busy loops, on the final tests.
 - `just model-check` (rc 0); the region that returns only after a
   collection deadlocks with the word kept, holds quiescent, breaks
   claim 4 quiescent under a pointer; the relocator's model breaks
   without the 0.
 - The cost, its rule dated before its builds: 29 on the main worker
   1.041 of the base (37 ns; a region costs about 1.5 ns and 41
   instructions more), 150 1.003, 164 1.016 and 0.917, controls 0.999 to
   1.028; bound 1.05. A first set stood beside two busy loops a script
   had left and is kept as void; the repeat read the same.
 - The docs check after each round.
 - On dc82c5f8: the fast gate, every gate in 1971 s (`swift-test`
   866 s, `kernel-test` 245 s, `jit-default`, `ios-check`, `arc-check`,
   `golden`, `model-check`, `linux` 211 s, `apps`); the seeded gate with
   the whole search, 325 s; `soak` 410 s; `test-release` red by day on
   the watcher's test, as on the commit before (below).
 - The new suites and 169's under the thread sanitizer, by a rule
   written into the script first (every run passes, no report): three
   runs quiet and two beside twelve busy loops, 16 tests each, no
   report (`verify/tsan/summary.txt`).

## The release bundle was red by day, on the watcher's test

`just check --only test-release,soak` on dc82c5f8 at 18:30: `soak`
passed (410 s), `test-release` failed (659 s) on
`theWatcherCountsNoCallSeenTwiceInAStop`, its fixed arm: no look of the
watcher in a stop in 3134 stops, the bound's 120 s. The builder had seen
the same test red in a release build run alone, on its head and on
58b7f830. The rule, before any run: the same gate by day on 58b7f830 in
a second working copy and on the head, base, head, base; "from the
range" if the base passes twice with 4 looks within 1000 stops and the
head fails twice, "older" if the base fails a run the same way.

| run | commit | looks in stops, fixed arm | variant arm |
|---|---|---|---|
| 18:30 | dc82c5f8 | 0 in 3134 | 16 in 3035 |
| 18:49 | 58b7f830 | 0 in 3149 | 0 in 3133 |
| 19:01 | dc82c5f8 | 0 in 3137 | 0 in 3136 |
| 19:10 | 58b7f830 | 6 in 2554 | 0 in 3129 |

Older, by the rule: all four red. The nights read 6 looks in 75, 59 and
72 stops (2026-12-25 to 27) and 5 or 6 in 200, 219, 231 and 276
(2026-12-29 to 2027-01-01): the test needs a stop to come while a
worker is in a call of a few nanoseconds and the watcher is awake, it
has needed more stops night by night, and by day it needs more than its
bound gives. Nothing was changed: the test's order is by chance and
making it (a call held in C when the stop is asked for) is its own
work. Not looked into: a day's gate is a child of the desktop app's
session and the night's of launchd.

## Found beside

 - A host that comes back into the VM inside its call (above): the lead
   is a stop in `enterVM`, or in `runMainTurn`, for a worker already
   inside, so that a silent fault is a loud one.
 - The watcher's test in the release bundle by day (above): the lead is
   a test that makes its order.
 - Places that block with no region (above).

## Leads

 - Going away for the users of a region, which would take the worker out
   of a stop's count.
 - A check for the second half of the rule: a region's user that reads
   the heap before its region and uses what it read after.
