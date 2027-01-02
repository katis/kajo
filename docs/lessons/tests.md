# Lessons: writing tests: waits, orders, forcing tests, broken variants, sanitizers, fuzzers

Moved here as they were from AGENTS.md on 2026-12-23 (process 2). Each is one
finding of one module; the decision records in `docs/decisions/` hold the story.
A new lesson goes into the file of its area, and only when it would change what
the next person does.

 - ThreadSanitizer does not see the copy of a whole struct that holds
   references (a dictionary, an array, a string): the compiler copies it
   through an outlined function whose loads carry no instrumentation, so
   a thread that copies such a struct while another writes it crashes
   with no report, and a clean sanitizer run says nothing about it (read
   for one struct on Swift 6.4.4, debug; decision 138). A single field
   read directly is reported. State one thread owns is kept from the
   others by a check of who calls, not by the sanitizer.
 - ThreadSanitizer cannot see that two mappings of the same memory alias.
   Any protocol built on a double mapping is covered by tests and the
   ordering argument only; say so where the mapping is created.
 - A timed wait in a thread that has nothing to do is the whole idle cost
   of the VM: the marker's 1 ms wait woke the phone 130 to 580 times a
   second while every other VM thread woke zero times; untimed, 0.08.
   Idle threads wait untimed, and before removing a timeout audit every
   transition the wait depends on for a signal under the lock and add a
   test that work after idling completes within a bound.
 - A wall-clock assertion in a test (a 300 ms spinner accrued 200 to 400 ms,
   N wakeups in a window) fails under load. Assert agreement between two
   readings of the same quantity, or run until a CPU budget is spent. The
   idle test's CPU probe was the latest instance: a 50 ms window gave the
   spinner 23 ms under ThreadSanitizer and twelve busy loops; it now spins
   until the probe has seen 30 ms. A CPU bound is not safe either when the
   sanitizer inflates the work it bounds: the main-thread hog's turn, bounded
   at 20 ms of CPU for a 1 ms budget, cost 24 and 28 ms in the full suite
   under ThreadSanitizer (alone it passes every run on two commits); such a
   bound gets a sanitizer value of its own through `underThreadSanitizer`.
 - "Wait until the Process is running" is not "wait until its frame holds
   the object": the state is set before the frame is installed. Tests that
   need a value on a stack wait on a flag the program sets after the store.
 - A test that fails only under CPU load is a real schedule-dependent bug.
   Run the suite under load on purpose (a dozen busy loops) as part of the
   gate; the lost-object bug in ADR 0008's deferred entry frees was idle-safe
   in 20 runs and failed 1 in 4 under load.
 - A lock inside the struct it guards is a Swift exclusivity race to
   ThreadSanitizer when one thread reads the lock through the struct while
   another writes a field under it. The lock lives beside the struct, not in
   it; this is the same rule as one sub-state per lock.
 - Timers in tests (pending-root delays) at 80 ms fired early under load
   relative to the test's own clock; 1.5 s is the floor for a timer a test
   waits on.
 - A test variant whose broken protocol is a data race by construction
   (a released worker running inside the next stop) is a ThreadSanitizer
   report, not a failing check. Skip only that variant under the sanitizer
   and keep it in every other build, as trapping variants are run by hand.
 - Every mutator load of a state word or a slot that a relocator may write
   concurrently is a relaxed atomic load, for ThreadSanitizer and for C++;
   on arm64 it is the same `ldr`. The compiler does not merge atomic
   loads, so a send and a return that read the method's state word five
   times cost 4 to 6 percent until they read it once.
 - ThreadSanitizer does not intercept `vm_allocate` and `vm_deallocate`,
   so its shadow survives address reuse and two tests whose side tables
   happened to share an address were reported as a race. Reserve with
   `mmap` and `munmap`, which it intercepts.
 - Pins for good are not a test switch. Turning them off moved a running
   method's bytecodes; the block was freed by epoch and reused as to-space
   under the worker's pc. Only frame pins can be switched off in a test.
 - A concurrent pass that polls at every object makes one object of
   progress per stop under a stop storm (a host polling counters every
   0.5 ms under ThreadSanitizer left a cycle unfinished in 30 s). Poll
   every N objects or bytes, still only between objects.
 - A stop request must wake every participant waiting inside the VM, on
   whatever condition it waits: an opener waiting for a wanted stop slept
   through the request and the stop waited for it forever (the suite hung
   once, the marker's final mark against two openers). Every wait inside
   the VM is a place a stop must reach; the stop request broadcasts, and
   a requester leaving `stwWanted` wakes the openers.
 - Tests that count work under ThreadSanitizer and load assert on what
   must have started, not on what completed: ten small random programs
   completed no marking cycle in a loaded sanitizer run and the tally
   failed; counting cycles started is the honest assertion.
 - A header-bit test in the store path costs about two cycles per store and
   shows only on a kernel that does nothing but store (`storeheavy` 1.07 on
   one worker, 1.10 on eight, parity with the bit out of the mask); the
   kernels that load as well do not see it. The read-only bit is that cost;
   ADR 0009's Built note raises it for the owner.
 - Once immediates beyond SmallInteger exist, every "is this a reference"
   test is the full low-nibble pattern. Six insertion-barrier sites tested
   `raw & 1`; with one put back the VM dies with signal 11 under the random
   programs. Test the SmallInteger bit first (one `tbnz`), then the rest, so
   the common case stays one instruction.
 - A fuzz target is also a leak test. The bootstrap compiler's Scope held
   its Variables and each Variable its Scope, every compilation leaked, and
   the syntax fuzzer ran out of memory after 4.5 minutes. A tree of scopes
   has one owning direction (`unowned` back references) and a test that a
   compilation frees them.
 - A test that asserts parallelism happened (four scavengers, a stop that
   lands while workers run) fails on a loaded machine unless it runs long
   enough to see it. Make the work longer or repeat the round; never weaken
   the assertion to pass when the parallelism did not occur.
 - When a tool writes files a person also edits, the tool's output is the
   canonical form and a test asserts byte identity. 8e's image writes
   `kernel/` out byte for byte as it was read; the rewrite to that form was
   its own commit, checked method for method on both builds, so a round
   trip has no normalizing step that can drift.
 - A test that routes around a trap with a configuration switch is hiding
   a bug. 8e's tests turned the nursery off so a host save would pass the
   verifier; the VM's end left young objects nowhere and cached entries in
   no free list. The follow-up made `destroy` leave the image whole and
   the switch went. When a test needs a special configuration, the reason
   is written beside it, and "otherwise it traps" is a bug report.
 - A limit no input has reached is a limit no test has reached. No object
   passes one 32 KiB heap block, so the kernel's growable collections
   capped at 2048 elements and a protocol reply over a block could not be
   written; nothing noticed until 9c built an image of 2000 classes.
   `LargeArray` behind the collections, a merge sort in place of the
   insertion sort that cost 5.3 s for 5000 items, and JSON lines carried
   in pieces both ways answered it in the kernel until module 10 built
   the large-object space (runs of blocks, old at birth, never moved,
   image version 5) and the kernel went back to plain Arrays. When a
   module's first big input is its gate, build the big input first.
 - A test that assumes the headless host fails on every real one.
   `ViewWrapperTest` (9c) expects view kinds UIKit does not have and a
   timer refused without a host; the Mac shell's and the iPhone's tests
   mode failed 3 and 4 of 202, and no gate ran those modes after 9a. A test
   of a protocol with several hosts asks the host what it supports: since
   815b512 `View class>>supports:` probes the host by creating and
   releasing one view of the kind, a refused kind must raise a clean
   Error, read-backs the protocol has no get for are asserted only where
   the wrapper keeps its properties, and 202 of 202 pass headless, in the
   Mac shell and on the iPhone.
 - A counter bumped after its lock is let go is read with a bounded wait,
   never once. The Process tests read `terminations` the instant the last
   Process read as terminated; the count landed after, a race as old as
   module 3 that 9c's release gate was the first to lose.
 - A fuzz seed larger than libFuzzer's default `max_len` (1 MiB) runs
   truncated and is refused at once, so a 16.8 MB seed buys no coverage;
   check each seed's size against the target's `max_len` when adding it.
 - A wait for a report that runs on a global queue is a wait for the
   queue's thread, not a bound: 9d's 10 s wait for the listener's
   pause-ended report ran out under twelve busy loops without the
   sanitizer (10b's first gate run). A wait for something that must come
   is long everywhere (120 s), with the assertion unchanged.
 - A constant wait is found by a trace, not by its suspects. The brief
   named the Local Network permission, Bonjour and the token store for
   the Debug sample's 35 s to its first frame; a per-step launch trace
   put all 35.0 s in `ProcessInfo.hostName` on the main thread (a name
   lookup iOS never answers, result "localhost"). Nothing in a launch
   waits on a name or the network before the window, and the
   development half starts after the first frame with a clock bound.
 - A new test's own faults are found by the gates, not by its author's
   run: SIGPIPE from a write to a socket the server closed (raw test
   sockets set `SO_NOSIGPIPE`), autoreleased Foundation reads in a loop
   with no pool (ThreadSanitizer's allocator ran out), twenty connects at
   once against a listen backlog of 16. Run a new suite once under the
   sanitizer with a dozen busy loops before the three-hour run meets it.
 - A reviewer's example is checked against the standard before it becomes
   a test. The report's `outer` example answers 2 under ANSI, not the 20
   it claimed; the test was written from the standard's text and
   separates old from new behaviour by a value neither could produce by
   accident.
 - A wait loop on `pgrep -f <name>` whose own command line holds the name
   waits for itself. Two such loops outlived the AOT agent and the main
   session killed them. Wait on a pid or on a file, bounded.
 - A seed count is part of a gate's time. A thousand seeds per
   configuration, each compiling generated C, did not finish in the soak's
   bound; the native random programs run a hundred and the thousand stay
   the interpreter's. Time a new test at the gate's size before the gate.
 - A broken variant's test reads a value the variant defines. The
   broken-flush test first read a dead stack word and trapped under load;
   garbage is not a failing check. It reads a stale SmallInteger now.
 - Tests of a new engine cannot fail on the starting commit, which has no
   engine. Their evidence is the broken variants (the send count left out,
   no flush at a poll, fp kept across a stack growth run by hand), each
   failing a named check or trapping with a recorded message.
 - A waiter waits for the pass that frees what it needs, and the records
   say which pass that is. The brief had the sweep freeing the ring's
   blocks; relocation frees twenty times more (the ring keeps one node in
   twenty per block), so a waited-on cycle that skipped relocation fell
   back again and one that gave relocation the reserve did not.
 - A wait on a thread needs the thread to exist. The marker started after
   the workers, and a VM driven slice by slice from a test never starts
   one: an extreme `basicNew:` waited there forever. A wait checks that
   what it waits for is running (`stallsEnabled`), and the thread waited
   on starts first.
 - A wait's broken variant removes every wake path. Leaving out the
   progress bump at a stop's release hung nothing, because the phase going
   idle and the epoch frees also wake the waiter; the hang came with both
   removed. List the wake paths (the doc's transition table) and say
   which variant removes which.
 - A test script no gate runs is wrong by the next module.
   `check-tier-test.sh` had failed since AOT 1 added three gates to the
   list it checks. A script's own test runs in the tier that changes the
   script, or it is not a test.
 - A module's tests are a cost in every later gate run: over three
   modules (review-fixes part 2, AOT 1, the allocation stalls)
   `swift-test` went from 401 to 618, 1017 and 1329 s and the two
   sanitizer gates from 109 to 176 minutes together. Read the gate times
   against the previous module's `gates.log` at the hand-back, not
   against a number in a doc (the stalls hand-back's "against 401" was
   three modules old and was recorded as the module's own cost), and say
   what the new tests cost.
 - Tests run side by side share the process's queues. Five kernel-test
   VMs in the suite starved the timers another test's client waits on
   (`DispatchQueue.global().asyncAfter`), and a reconnect test failed 6
   times in 8; the first answer, a longer wait, was reverted. The number
   of parts was set by failures counted at each (five, three, two), and
   what limits it is written down as the next thing to fix.
 - A test's reported duration is not its body's. Swift Testing counts
   the time a synchronous test waits for a thread of the cooperative
   pool: a 0.1 s body read 408.8 s, and "the stall tests take the suite's
   whole length" was the pool. Tests whose time matters print their
   body's own time, and a margin against a bound is read from that.
 - A test checks its claim, not everything that happens after it. The
   justified-fallback test ran each heap to out of memory through 41 to
   58 full collections though four stalls decide its rule and another
   test owns the out-of-memory answer; under the sanitizer and load that
   was 1043 to 1352 s against 27 to 42. When a test nears its bound, ask
   first what its claim needs.
 - A wait that runs out is a failed check before anything reads the
   result. The growth test's Process did not finish in its 600 s under
   the sanitizer and load, the helper read its nil result and the trap
   took the whole test process, every other test's result with it. A
   helper that waits records the failure and returns; it never unwraps
   what the wait was for.
 - A mechanism that answers nil on the test host has never been tested.
   `DevClient` armed its request timeouts on `UIEventLoop` directly;
   headless that call answers nil, so no tools test had ever had a
   timeout and the rule "a request ends" was unchecked. A timer, like a
   socket, goes through a seam the fake records and the test fires.
 - A test that asserts an edge was crossed drives the system to the
   edge. The ring ran a fixed length and peaked at 488 to 494 blocks of
   the 512 a stall needs, on either side by how the cores were shared;
   repeating the round stayed short of it. Slow the producer until the
   thing has happened (a counter says so), then let it run.
 - A broken variant tests the checker as well as the product. Run with a
   project that has no module, `new-check` failed as it should and also
   left two stray files in the directory it ran from, a fault the passing
   runs never reach. Look at what a failing run leaves behind.
 - A race test starts its racers at a gate. Eight Processes spawned one
   after another and walking the same names raced only when a later one
   caught up with the first before the names ran out, and in a busy suite
   none did in 40 rounds; with each Process marking a slot and spinning
   until all are marked, the race came in round 1 to 3 of 150 runs. Repeat
   rounds are a net under a driven race, never the drive.
 - A failure seen only in the full suite is reproduced with the suite's
   load, not with busy loops. Thirty runs alone, loaded and under the
   sanitizer failed 0 of 120; both tests beside the random programs (23
   VMs at once) failed 1 in 30 with the weekly's own line. Before fixing a
   thin test, find the condition that makes it fail and keep it for the
   after table.
 - A method no test runs and nothing sends is unverified however long it
   has been there. `BlockClosure>>ifError:` raised a second error inside
   its own handler from the day it was written; a type checker over the
   image was the first thing to read it.
 - A new slow kernel test moves other tests to other parts and so changes
   what runs before them. A test that reads image-wide state (the next
   free class index) failed 2 of 2 after a neighbour that removes classes;
   such a test puts the state where it needs it first (a collection here).
 - A test of a use after free makes the freed memory hostile. A VM ended
   with a Delay pending passed under ThreadSanitizer when nothing reused
   its state; the reproducing test overwrites 4096 allocations of the
   state's size with 0xA5, and then fails 3 of 3 with the first crash's
   own frames.
 - A wait is checked for who can make its condition true.
   `ShellVM.close` waits for the pending-root count to fall after
   `shutdown`, when no worker drains any more; it has waited its whole
   3 s and leaked the VM at every close with a Delay pending.
 - A hand-run that must crash under ThreadSanitizer is run with
   `TSAN_OPTIONS=abort_on_error=0`. Without it the test helper sat in
   `abort` at 100 percent CPU for 15 minutes and its report was lost.
 - An unwind block covers everything from the first state change, and the
   test terminates at every poll in turn. The first `Monitor>>wait` fix
   left two polls outside its `ifCurtailed:` (the mutex's signal: the
   monitor held for ever; the `ifCurtailed:` send: a dead waiter). Reading
   found one, `preemptEveryPoll` with a termination after each of the 15
   slices found both.
 - `swift test` writes to a file in blocks, up to 35 minutes late. A
   script that waits for one of its lines runs it under a pseudo-terminal
   (`script`), or waits for the process.
 - A thin test that is not the module's is still counted with the head's
   own rate beside the start's. "Head 3 of 4, start 0 of 2, no mechanism
   in the diff" is what is known; neither "the module caused it" nor "it
   was thin already" is, and the record says the counts.
 - An inner wait longer than the outer one renames the failure. The
   probe's drive bound under the sanitizer (150 s) outlasted `until`'s
   60 s, so a probe stopped at an error read as "the step never held";
   in a plain build the stop cost 30 s and the test passed. A helper
   that waits says why it gave up, at each level.
 - A margin printed by a passing test is read by a tool or by nobody.
   The main-worker stall test printed its body's time in thirteen loaded
   runs, 79 to 170 s against a 180 s deadline, and the first reader was
   the run that failed at 191. A time a test prints beside a bound is
   tabulated where the gates are read, or the bound is not a clock.
 - A wait for a reply is quiet-bounded, with what counts as activity
   named and printed: requests pending and replies dispatched, read from
   the client, and a ceiling for a request that pends for ever. A clock on
   the whole step is a bound on the CPU the step was given.
 - A wait that runs out in every passing run is a sleep, and only a table
   of value against bound shows it. The host-timer test's 120 s wait for
   the global queue's threads read 120 of 120 s in both sanitizer gates
   with the test passing, since the day it was written; the margins
   table's first run put it in its second row.
 - A line that carries a bound is printed from the expression the wait
   uses, because no test can check it: the broken variant that printed
   another bound failed nothing. Say so where the helper is, and read the
   diff for it.
 - A test process's tests share one pool of as many threads as cores. The
   plain VM bundle took 655 s quiet and 705 to 725 s under twelve loops:
   it waited on the pool, not on the cores. Shards, each a process with
   a pool of its own, took the plain gate from 747 to about 300 s. Before
   a slow suite is made smaller, ask what it waits on.
 - Regrouping tests changes what runs beside what, and that finds waits.
   With the VM tests beside them the frames replies passed the tools'
   30 s timeout; the tier failed twice on the module's own layout before
   the tests that talk to a target got a phase of their own. A new layout
   is run under the loaded sanitizer before its numbers are quoted.
 - A test left out of a gate is a row of a table a test reads
   (`sizedTests`), with the gate that still runs it whole named in the
   row; a skip with no row fails. "The weekly run has it" is a claim the
   weekly summary prints (`## Test sizes`).
 - "Look again once" after a wait fails when others take what the wait
   freed: 2 of 16 000 interns failed after their stall. The retry's end is
   a fact (a collection left the bucket full), never a count.
 - A gate's kill is checked by pid for the test process, not only the
   driver: a hung test helper was orphaned to launchd and ran nine hours
   after `gtimeout -k`. And a leftover is evidence before it is a
   leftover: its sample named the untimed wait (`ShellVM.closeOnce`) that
   two hours of lost block-buffered output could not.
 - "Terminate all, then wait for all" is two readings of a set that grows
   between them. `terminateAll` took one snapshot; a Process forked after
   it by one still running was terminated by nobody and the close waited
   for ever (5 of 5 with a forcing test, once in about twelve gate runs
   without). An operation over "every X" on a running system repeats
   until a round finds nothing new, and gives up on a quiet bound saying
   what is left.
 - Tests that run side by side share every global of the test file. Two
   tests kept one tally under the same key and the first to end emptied
   the other's; it stood for a week as "the collector may not stall under
   load". When an assertion on a sum fails thinly, print each add and each
   take with its time before reasoning about the product.
 - A test that asserts how many Processes stand where puts them there in
   order. Two Processes forked one after the other, the first to wait
   inside a Mutex and the second to wait for it, were asserted to be
   three live with the evaluating one; when the second took the Mutex
   first it ran its empty block and ended, and the count stayed 2 (once
   in seven plain gates). The first signals from inside before the second
   is forked. This is "a race test starts its racers at a gate" turned
   round: an order a test needs is made by the test.
 - What the language does not promise, a gate asserts on what the
   compiler emits. No Swift document allows memory used as plain integers
   in one place and as `Atomic` in another; probes of each operation,
   their instructions compared in `just arc-check`, turn "it works on
   this compiler" into a check that fails on the next one. Say which
   toolchains and targets the gate reads; here it is PATH's, for the Mac.
 - A virtual clock's step is a parameter of every loop that waits on it.
   The slowed marker spins until its CPU time has passed a bound; at a
   nanosecond a read four runs took 115 s, at a microsecond 0.15 s.
 - A test that reads source has a planted case for each form it must
   find. The scheduler's rule test ended its pattern with `\b`, and
   Swift's default word boundaries join `Seeded.isScheduled` into one
   word; it matched nothing of that form until the planted test said so.
 - A sanitizer sees the locks it intercepts and no others. On Linux
   ThreadSanitizer does not see `Synchronization.Mutex` (a futex there,
   `os_unfair_lock` on Darwin): 213 of the first run's 215 reports were
   one table under it, and a twenty-line probe said why. A lock type is
   probed under the sanitizer on each system before code goes under it;
   `LockedState` is seen on both.
 - A test that says a resource is full proves it in its own line. Decision
   57's guard test queued 48 spinning blocks on the default global queue;
   11 ran alone and none in most suite runs, and its pass stood for three
   modules as "the Mac's Delay fires while the queue is full". A canary on
   every queue that must not have run, and the spinners counted per queue,
   showed the Mac's Delay never fired in 20 s, 6 runs of 6.
 - Tests that take a resource of the whole process are one serialized
   suite. Three tests that each fill every global queue, run side by side,
   took each other's threads and read `full=false` with no spinner running.
 - A table that must name every member turns "nobody thought of it" into
   a failing test. The tier tool had a list of the scripts that owe its
   test and no word on the others; ten scripts could change without the
   gate they are. A row for every file under `scripts/`, `none` with its
   reason among them, and an unknown file fails.
 - A list the compiler cannot keep is kept by a table test. A taken word
   declared `Atomic` again compiles, and the seeded build silently loses
   half its word points; `CoreWordRuleTests` has a row for every `Atomic`
   and `VMWord` of the core and fails on the one that moved.
 - A counter that a test asserts per event is checked for what it counts
   per. The young verifier runs once after each drain of the collector's
   queue, not once per collection; a test that opened two collections one
   after the other and waited for two runs was right only while the
   collector thread took the mutex back before the woken test thread ran,
   an order the test did not make.
 - Before a wait for something that must come is made longer, show that it
   comes late and not never. The offloaded-collection test's wait had gone
   from 10 s to 120 s after one failure; with its two collections in one
   drain of the collector's queue the second verifier run never comes and
   no length holds. Whether that first failure was this one is not known;
   a counter read after the system is quiet would have said.
 - A probe is a copy of a test's steps, not the test. After the probe
   showed the mechanism the test itself was counted, unchanged and
   changed, under an addendum to the rule written before either run: 3 of
   100 with the gate's own failure line, then 0 of 100.
 - A first failing seed is one draw; hits of N seeds is the rate. "The
   seed moved from 47 to 1571" was a rate that fell from 80 in 2000 to 1,
   and a search that stops at its first failure cannot say so. Count
   every seed of the budget when a strategy or a set of points is judged.
 - A lateness read at one wait is not the timer's lateness. Decision 68
   read 4 ms at 100 ms; the same timer is 0.6 s late at 10 s in an app.
   Rows for a timer cover the waits a program uses, the long ones too.
 - A committed probe lets whoever verifies repeat a check on seeds the
   builder never ran. Part 1 checked seeds 2001 to 4000; the main session
   ran 4001 to 6000 with the same suite in three minutes, under a rule of
   its own written first, and "one more range" became two.
 - A gate's seeds test the strategy as well as the switches. With the
   default set back to 0.5 and the new seeds kept the gate failed on three
   variants. After a change of strategy or of points the gate's seeds are
   found again in the same module, and the change's broken variant is the
   old setting under the new seeds.
 - A seeded run's cost is its hand-overs. The gate's random programs ran
   49 million steps in 158 s under the walk at 0.9 and 54 million in 363 s
   under 0.5: a hand-over is a real signal and a wait between two threads.
   A strategy's price is read in the gate's time as well as in its hits.
 - A count a passing test prints is a margin, and it is read as one. The
   broken variant's "N lookups" read 5 to 64 percent of the possible in
   21 passing release runs, the cut already visible, and the first reader
   was the run that read 0. What a test prints beside an assertion is in
   the margins table or nobody reads it.
 - A test made smaller for a slow build is counted at the smaller size
   for the thing it asserts, not only timed. 150 000 iterations in place
   of 400 000 took the ring from five fallbacks to one, and "at least
   one" then rests on one event.
 - What an assertion compares is printed on every run, the passing ones
   too. The fragmentation test prints its fallbacks only when it fails,
   so the kept sanitizer runs could not say how near the passing ones
   were.
 - A guard that ends a hang is sized in time at the slowest build's speed
   and sits under the wait above it. Twenty million lookups at a debug
   build's 32 µs each would have outlasted the helper's 600 s wait, and
   the hang would have ended as the wait's failure with the ceiling's
   message never printed.
 - A port inherits the original's test gaps without the original's other
   nets. The random programs store into objects only through `at:put:`,
   which the VM runs, so no stress configuration ever drove an inline
   store in either producer; the C generator's store had the sanitized
   compile over it and the lowering's has nothing. Before a port is
   called tested, list for its most delicate path which test reaches it,
   by a counter.
 - Changing a generated test program empties every cache keyed by it. The
   random programs' new steps made new native modules in each gate: the
   Linux gate went from 1086 to 2217 s of a 3600 s bound. Read a gate's
   time against its bound after a change to what the tests generate.
 - A short fuzz run of a slow target is a replay of the corpus. With the
   lowering in the loop the fuzzer ran 557 inputs a second, the corpus
   of 45 738 files took 82 s of a 60 s run and no mutated input ran.
   Read the `INITED` line and the runs after it before a run is counted
   as fuzzing.
 - A sanitizer gate that hangs may be a report. ThreadSanitizer's
   symbolizer deadlocked against a concurrent `dlopen` while it wrote a
   race report, in tests that load libraries side by side; the sample of
   the hung process named both. Sample a hung sanitizer run before
   looking for a hang in the product.
 - A forcing test that needs a new seam is shown to fail on the starting
   commit with the seam alone added, and that diff is kept. The stale
   reading's test needed a hook between two units of the publisher's
   pass; the start with only the hook gave out the second unit's range
   under a worker inside its code, the verifier silent. The failure is
   then the product's, not the seam's and not the fix's.
 - A new seeded scenario is run unbroken over its whole budget first, and
   its failing seeds are read before the broken build's. The scenario for
   the stale reading failed 6 seeds of 200 with its switch off: part 2's
   verifier required a frame's native marker to name a registered unit's
   range, and a marker is a flag that outlives its unit's retirement. The
   check was written before a unit could retire, and part 3 added the
   state without reading the check again.
 - Before a forcing test for a missing root is read, list who else holds
   the object. VT_INVOKE's line read `freed=false` on the start, 3 of 3:
   a module bound at start keeps its methods as roots, so the test
   reached the path and could not fail on it.
 - A forcing test prints its evidence before the step that can trap. A
   method freed under a worker was to be seen as a wrong answer through
   a decoy in the reused entry; no copy took the entry in 300 tries and
   the run trapped on the freed entry's load. The line `freed=true`,
   printed before the release, is what the start's three runs have.
 - A margin is printed only where its value can differ from its bound.
   The exhausted edge's margin read 100 of 100 seeds in a plain build,
   where the bound is the count, and the margins table marked it PAST; a
   false PAST costs the next reader a real one.
 - A wait for "nominal" before a device block buys the block's start,
   no more: the iPhone went from "nominal" to "serious" within three
   minutes of launches. Read a device verdict in cycles and clock beside
   milliseconds, and keep the hot pass as a row.
 - A workload's time is read with its fixed waits taken out. The
   kernel's test run is 11.4 s of which three tests sleep 6 s; "4.7
   percent faster natively" over the whole run was 10 percent over the
   work, and the owner was told the smaller number. Sum the tests' own
   times, list the largest, and read the process's CPU beside the wall
   clock before a ratio of two runs is quoted.
 - A limit suspected in a dependency is read in the dependency's source,
   at the pinned version, before a test is built for it. A 512 MiB code
   half against an arm64 branch's 128 MiB reach looked like a fault;
   cranelift-jit reserves a veneer for every branch and the worry took
   ten minutes of reading to end.
 - Unit tests of a second language need a gate of their own. The
   lowering's Rust tests failed for three modules after the facts'
   version changed, because every gate reaches the lowering through
   Swift. "A test script no gate runs is wrong by the next module" holds
   for `cargo test` too.
 - When tests stop sharing state, each assertion is counted alone on the
   starting commit before it is kept. With tallies of its own the
   bound-late random test read no return across units under `perturbed`
   in 2 runs of 3 on the start: the other test's crossings had been
   passing that assertion since part 3.
 - A forcing test for "a fault here is caught" can find the fault. The
   test of the lowering's panic catch needed a line that does not parse
   and found that the refusal's own message cut the line inside a
   character and aborted the process. A message built from untrusted
   text cuts at a character's boundary.
 - A failed wait's history is one grep over the margins tables kept in
   `~/kajo-scratch/`. The session-open wait read 0.02 to 0.61 s in fifty
   tables and 6.6 s once, then no reply at all in 30 s: a wait with no
   middle is something that did not happen, not something slow, and a
   longer bound would not have met it.
 - A new suite's sanitizer run by hand is read for its margins, not only
   its exit status. The compile thread's tests passed under the loaded
   sanitizer by hand, and one of them read 512 of 600 s in the tier.
 - A test of "a thread acts while a program runs" is run in a release
   build before the tier. Three new tests passed every debug and
   sanitizer run by hand and failed 3 of 3 in `test-release` and `soak`,
   where the program ended before the compile thread's first batch. "A
   fixed amount of work is a clock at the build's speed" was a lesson
   already; the release build is where that clock is shortest.
 - A test that asks once for something whose refusal says "try again"
   waits for nothing. The tools tag test asked for a class removal
   once, another Process held the class, and the wait ran out with the
   reason in its own failure line.
 - A margin that grows three tiers in a row is a failure with a date:
   `aSessionsProjectRebuildsTheImageItEdited` read 251, 262 and 290 of
   300 s. THIN is read against the earlier tiers' values, not only
   against the bound.
 - A stress run is of the tests' final form. The agent's run under a
   preemption at every poll was of tests it then rewrote, and three of
   its four failures were the first form's waits; the final form, run by
   the main session, passed 10 of 11.
 - A test that drives a registry keyed by the running Process runs in a
   Process of its own. A kernel test called the protocol's request runner
   in its own Process; run through `test.run` that Process was the
   request's, its pending entry was replaced, and the whole kernel's
   `test.run` never replied in a serving target.
 - A deadline whose history reaches three quarters of its bound runs
   out one day, and a table that marks THIN at 0.8 never marked it. The
   shared-objects test's wait read 127 to 442 s of 600 in forty-nine
   loaded sanitizer tables and ran out in the fiftieth, with nothing in
   its line to tell late from never. Read a margin's largest kept value
   and its spread beside its mark; and a wait that gives up prints
   where each thing it waited for stood.
 - A test that waits on the main actor holds every test beside it that
   hops to the main thread. A `@MainActor` test waited 53 s for the
   compile thread's counters and a serving test's view call ran out its
   60 s in the loaded sanitizer gate; alone both pass. A wait in a
   `@MainActor` test runs off the main thread, and a new suite's waits
   are read for which thread they hold.
 - The same shape twice in one suite is a pattern at 0 of 3 each time.
   Two tests of `DevelopmentAnswersTests`, each opening a session on a
   target with a stop standing, got no reply at all to `session.open`
   (decision 102 at 30 s, part B at 60 s), each counted 0 of 3 alone and
   recorded as not the module's. Before a second "not shown to be this
   module's" is written about a suite, grep the decisions for the first.
 - After a protocol gains a way out, every held seeded variant is
   searched again. A poll that leaves after an unbinding stop took
   `nativeReuseOnStopEpoch` from 22 hits of 200 to 0, because the leave
   stores the word the variant needs stale.
 - A broken variant that does not fail names what already holds. The
   inlined send with no room check answered right 3000 calls deep: the
   stack's guard word and the frame's reserve absorbed it. Such a check
   is recorded as argued, and the variant stays by hand.
 - Suites whose tests take the main thread sit under one serialized
   parent suite. Four no-replies of a serving target in four modules,
   each counted 0 of 3 alone, were a neighbouring test waiting on the
   main actor; a seam that holds the main thread for N seconds made the
   failure with its own line on the start, 1 of 1.
 - A test of a switch sets every switch it reads. The commit that turned
   the forms on by default failed the special sends' tests, whose counts
   had been written with the forms off by default.
 - A margin called growing is read in every kept run of its present
   form. "94, then 161, then 200 seeds since the default changed" was a
   suite that had read 200 twice a part earlier; six runs read 94 to 258
   of 300, which is a rate near the ceiling, not a trend.
 - The gate that found it asks for what no test asked for. The part's
   suites, fourteen random configurations, the verifiers at `all` and 810
   launches of the rule's block passed over the fault; the kernel's tests
   with every method compiled (`native-jit` under `--jit all`) hung on it,
   because only there is a method recompiled in a reused entry while its
   old code is bound. A part that changes what is compiled runs `kajo test
   --jit all --verify-level all` by hand before its rule's block.
 - A test written while fixing a fault is a new test like any other: its time
   alone is read against its wait's bound, and it runs once under the loaded
   sanitizer, before the tier. Two of the main session's own failed a tier:
   a race of 20 000 refusals took 21 s alone under a 30 s clock and printed
   no margin, and a stack table asked of the sanitizer's frames the room it
   asks of the builds people run.
 - A design that gives a worker a new state is read against every wake of
   the condition workers wait on. Outside signals were delivered by waking
   an idle worker or at a running worker's poll; once a worker could be in
   C, "none idle and none running" existed and a Delay of 30 ms waited 2 s
   for a call to return. The part's own table of what reads an away worker
   had no row for who wakes whom. List the wakes, and for each say who
   takes it in the new state.
 - The fault above passed two models, the seeded scheduler, the random
   programs and a four-hour tier, and a program of twenty lines found it
   in a minute: a Delay beside a call that blocks. A new mechanism is
   tried by the verifier in the smallest program that mixes it with each
   older mechanism a user would mix it with (timers, pipes, saves,
   terminates), before the diff is read for elegance.
 - A thread that sleeps untimed on a flag says it sleeps, looks again, and
   only then waits; its waker stores its change and then reads the flag;
   both seq_cst. The watcher read "nobody away" and then stored its sleep.
   This is the post-store check's shape, and it was known here; a new
   sleeper is read for it by name.
 - A broken variant is the old code whole. F1's wake, left on, woke the
   watcher whose missed wake-up F2's broken case was to show, and a loop
   that sat in C let the broken shutdown give up the way the fix does;
   both passed under load. When two fixes land together, each broken case
   turns off everything the other fix added to its path.
 - A part that adds a kernel class or a test greps for what counts them:
   a test count asserted in a test, the size ceilings of `native-cc`. The
   first tier failed on the types package's count of 35, and `native-cc`
   by hand on the Sample image's ceiling. Stopping that tier left 24 of
   its load processes, each `gtimeout` in a process group of its own;
   after a stopped tier, list by tag and kill by pid.
 - A line "N runs to see" is a margin nobody tabulates. Six weekly runs
   of seven printed one for the relocation kernels and the first reader
   was the run that failed three times. A test that repeats its round prints
   the count as a margin (runs of the allowed), or the repeat hides the
   edge it was a net under.
 - A failure line built from a global says what some test left there.
   "The Process: terminated, answer 4000" read as "the call was made";
   4000 is a C global the case before also set. A diagnostic reads what
   this case made: a count taken at the case's start and at its failure.
 - A tier that cannot start before the weekly run is started by a
   detached script that waits for the weekly's own done line, bounded,
   with the toolchain's environment and none of the session's. And a
   wait's bound is the latest the awaited thing can end: the weekly run
   took 6 h 21 min where 4 h 14 was expected, and the watcher's bound
   came an hour before the tier's end.
 - A check added to every stop is read for its orderings before the
   seeded gate meets it: a stop verifier that read the span slots
   seq_cst added scheduling points to every seeded stop, a held
   variant's gate seeds stopped failing (`just seeded`), and the reads
   went to relaxed in a commit of their own. And a record on
   a hot call's path has a test of its size: `ForeignArgument` had grown
   past 72 bytes with part 4c and one test now holds it.
 - A broken variant's "this must not happen" holds only where nothing but
   the fixed mechanism could make it happen, and the test's own machinery
   is on that list. An idle spare runner takes an outside signal with the
   watcher's wake left out, so the Delay test's broken case read "ran"
   once in a sanitizer gate; the test now puts every runner into C before
   the Delay falls due and voids a round in which it could not. Before a
   broken case is asserted, list who else can do the job (an idle runner,
   a timed wait, a poll) and close each or void the round.
 - Serializing suites is paid in gate time, and under the sanitizer the
   serialized parent becomes the shard. The suites that share the tests'
   C globals run one at a time under `ForeignCSuites`; a week of calling C
   took that parent to 5100 s in `tsan` and 5279 s in `tsan-load`, and
   the compiler shard from 3386 to 6116 s. When a suite joins a
   serialized parent, add its sanitizer time to the parent's and read the
   sum against the gate's bound; a C global of its own is the other way.
   (Decision 130: those numbers are spans, which count the wait for a
   pool thread; the shard's length was `ExitTerminationTests`, serialized
   too, and the calling-C suites' bodies are about half their span.)
 - In a shard that runs its tests side by side, each test's reported time
   is about the shard's length (810 s for fifteen of the random
   shard's seventeen), so a table of growth by test says nothing there. Read such a
   shard by its `Test run` line and by what was added to it (seven new
   parameterized suites), and a serialized suite by its children.
 - A test hook that waits under a lock for another thread lists every way
   that thread can come to need the lock, the scheduler's own ways among
   them. The watcher's window test held the scheduler lock until its
   Process was in C; going into C takes no such lock, but a Process whose
   time slice ends on the way is put back in its queue under it, and the
   hook waited 10 s for a Process that waited for the hook (2 to 3 runs
   of 10 beside load). A test that needs one thread to reach a place
   while another holds a lock runs with no time slice, or opens the gate
   after it lets the lock go.
 - A shard is as long as its longest chain of tests that run one at a
   time, so find the suite whose span is the shard's before a cause is
   named. Decision 129 named the calling-C suites, which must be
   serialized; the compiler shard under the sanitizer was to the second
   as long as `ExitTerminationTests`, a suite serialized for no written
   reason whose 23 bodies add to 3405 to 3862 s there (212 s in the plain
   gate). Before a serialized suite's tests are cut, ask whether it needs
   to be serialized.
 - A forcing switch is quoted with its rate. "Fails under the switch"
   was 2 of 2 in the agent's count of the target-wait test and 1 of 3 in
   the main session's on the same code; three passes of a fix under a
   switch that fails one run in three prove less than they read, and the
   two counts together (3 of 5 before, 0 of 5 after) are what is said.
 - Whether a diff can reach a failed test is read in the test before the
   test is counted. The tier's one failure was a tools test that makes no
   VM, and the follow-up changed two files of the VM the test never calls;
   the agent counted it 0 of 20 on each commit, alone, where it takes
   0.015 s. The reading is cheaper than the count and says more.
 - A sum of printed body times is a floor when not every test prints one.
   "The calling-C suites' bodies are about half their span" summed the
   long tests only; in a shard of its own the suite took 4655 s of the
   5156 it took beside the others, and the brief built on that sentence
   failed its clause.
 - A table test is run after the declaration it tables is added, before
   the hour-long run it would fail. A new `Atomic` with no row in the core
   words' table failed a clause run of 103 minutes in both gates.
 - A test that joins on Processes prints each one's error, not only the
   root's. The soak's one wrong answer was read for a day as the root's
   own error: the output said that the count of process errors was not 0
   and printed the root's `doesNotUnderstand`. A task had ended with
   `primitiveFailed #new:` before its store; one line for each task would
   have named it at once (decision 142). The report is taken while the VM is
   still open, and its planted faults are kept as tests.
 - A heap sized "so the live data fits" counts what cannot move. The
   exhausted-reserve programs' heap had two blocks per task for a run of
   two; runs never move, so k - 1 runs with one free block in each gap
   leave no run in 3k blocks. The test that shows it lays that worst
   case out by hand: its first two forms left two free blocks side by
   side and passed at every size (decision 142).
 - A new suite of concurrent code runs in a release build, many times,
   before its gate. The task group's tests passed 40 of 40 in a debug
   build and under the sanitizer while 46 of 60 release runs failed: an
   ask landed one send earlier than a debug build ever let it (decision
   152).
 - A test of what one side hands another looks at what the other side
   got, not at what comes back through the same code. The test of a
   structure's class changing under callers read a field back that the
   same plan had packed and unpacked and C never wrote, so it passed
   while a fifth of the calls gave C a word of no layout (decision 155;
   the review agent's probe looked at C's word).
 - A test that reads a verifier's count turns the verifier on. The
   level is the build's unless a test names one, and a release build's
   is off: a structure test that expected the stop verifier to report
   a slot passed in a debug build and under both sanitizers and failed
   in `test-release`, which only the night runs (the night of
   2026-12-27). `Swift.max(VerificationLevel.build, .stops)`.
 - "The stress was there" is made, not counted afterwards. A test that
   ran its callers a fixed number of rounds and then expected two
   marking cycles got one under the thread sanitizer in a loaded run;
   one that read a count of collections 200 ms after letting a thread
   go got none, where two earlier nights had read exactly one. A count
   of 1 where 1 is the bound is a clock already (the night of
   2026-12-27).
 - A bound that prints no time gives yes or no. `protocol.describe`
   had a plain 60 s and no margin line, and failed three gates in a
   month with "no reply": nobody could say slow or stuck. With a
   margin line it read 37 and 40 s under the loaded sanitizer, against
   0.17 s with no load (decision 156). Every request a test waits for
   prints its time against its bound.
 - A test that names a collector's mode asserts the mode it got. A
   test VM whose heap has no region for nurseries runs the
   stop-the-world young mode and says nothing: the first runs of a
   part 1 were that by mistake, and by its source so was the probe of
   a review that meant to run with a nursery (the size read before an
   allocation, 2026-12-27). The check is one line,
   `hasYoungCollection`.
 - A condition that is an "or" has a test for each side. The watcher
   keeps its count at a sleep when a Process is ready or when an
   outside signal waits; the made-order test made only the first, and
   with the second side deleted nine tests passed. The review found it
   by deleting the side and running the suites (decision 158). Delete
   each side once and see a test fail.
 - A hook that waits for another thread while it holds a lock names
   every lock that thread can take, from the first moment the hook can
   see it. A look's hook waited, the scheduler lock held, for a
   looper's return from C. The looper's count was raised a few lines
   before the place where it takes that lock to wake the watcher, and
   only the later calls were held until the watcher slept: a wait that
   runs out after 120 s on the first call, found by reading (decision
   158).
 - Two counts a test compares are raised on the same paths. A test
   counted its calls at a seam only the lock-free way reaches and
   their returns at a hook every call reaches: one call the other way
   and its hold was silently off for the rest of the round (decision
   158). Count both for the same calls, and print the ones left out.
 - A broken variant's fault is held until it has been looked at, not
   for a pause. The symbol table's broken insert published an entry
   and filled it 20 ms later; in one gate no reader looked in those
   20 ms and the test found 0 faults of 51,150 lookups. The insert now
   waits at a hook until a reader has looked twice (with the pause at
   1 microsecond the old test read 0 in 13 rounds of 40; decision 159).
 - A number measured in one VM is used in another only when the same
   worker does the same work in both. A test measured a heap's room
   after a removal and filled a second heap by it; the worker that ran
   the removal kept a block with room, and when the same worker
   redefined, the stubs fitted with no collection. It failed on the
   commit before the change it was blamed on (decision 159).
 - A loop that waits for chance goes on until the thing has happened.
   20,000 calls were to meet a full eden with one object in hand; in
   one gate none did. The loop goes on until the class has changed,
   ten times as many rounds at most, and the line says the count
   (decision 159).
 - A wait for a Process is on the VM's progress in every bundle. The
   module's own test waited 240 s by the clock for 20,000 calls of C
   and their refusals; alone under the sanitizer its four cases take
   432 s, and under the night's load the wait ended with 1,688 calls
   made. `waitAllTerminatedOnProgress` is the VM bundle's; a test in
   the compiler bundle counts the same words and the calls of C
   (decision 159).
 - A test of a timer voids a round by the timer's own clock. A timer
   never fires before its time, so what a test reads sooner than the
   Delay's milliseconds after the spawn was read with the Delay
   pending; a round read later is void and runs again with a longer
   Delay. A 2 s Delay was read as pending after the test's own thread
   had taken more than 2 s under the loaded sanitizer (decision 159).
 - A hook that holds a worker in place of a wait of the VM answers
   everything that wait answers. A test held a worker at an allocation
   until a stop was asked for. No stop is asked for while a young
   collection is open, and the collection needed the held worker's
   round and its epoch word: both waited 120 s. The first repair
   answered the rounds alone and did not cure it; the epoch word was
   the second half. It was green in five gates and a night before
   another Process met a full eden at that moment (decision 160).
 - A ceiling counted in events is a clock unless each event needs
   progress. "At most 1000 stops" took 0.17 s when the Process had not
   begun: a stop with nothing running ends at once. A stop counts
   toward the ceiling only when the VM has read a chunk since the last
   one that counted, and a test holds that (decision 160).
 - A case of a test that cannot make its order says so and ends its
   Process. A haystack shorter than one chunk never polled, the
   exchange never landed, and the run hung beside the tests after it
   (decision 160).
 - An exit test says nothing under the thread sanitizer. Its child is
   started without the sanitizer's library and ends with SIGABRT before
   the body: an empty body fails three of three, and a test that
   expects only a failure passes whatever the product does. Such a
   test is off there by name, and the empty body's kept stderr is the
   evidence (decision 162).
 - A cause read from a log line is looked for in a green run's log
   before it is written. "Invalid dyld module map detected" was given
   as why a child died; every green run prints it (decision 162).
 - A depth test of new syntax nests it through the new code, not only
   through the parser. The arrow's case nested parentheses in an
   argument and read exactly what keyword arguments read; the dearest
   new path was a block in the argument, through the new code
   generation, and the review found it missing (decision 164).
 - A case that shows a fault by making the faulty steps itself is
   evidence, not the fix's test. The case for the port table copied
   `join`'s two lines apart: a right `join` would leave it red or not
   compiling, and in a whole suite it would make the fault in another
   test. It stays out of the tree and runs alone (decision 165).
 - A test's wait for another thread has a ceiling, and a wait that runs
   out says how far the order got and lets the held threads go. The
   port table's tests waited on semaphores with none; a fault that
   blocks would have shown as a hung shard that prints nothing
   (decision 166, found by review).
 - A test waits for the state it asserts, not for one that comes
   before it, and a window read out of a test is shown by making it
   wide. The relocation helper waited until its Process was running and
   then expected the frame to hold an object the method stores two sends
   later: red once on Linux in years of runs, and 400 loaded rounds
   could not repeat it. A loop of a million turns before the store, in
   a scratch copy, made it red every time with the old wait and green
   with the new one, which waits for a word the method sets after the
   store (decision 166).
 - A hook that holds a lock of the product waits for nothing that can
   need that lock, and the test's own thread counts: here the spawn's
   inspection stops the world, the stop's verifier takes the scheduler
   lock, and the Process waited for the stop while the hook waited for
   the Process. What the test does around its window is finished before
   the window can open (decision 167; decision 130 had fixed one such
   way and named the rest as not verified).
 - A round that did not make the order shows nothing: it is void and
   made again, a bounded number of times, and it is told by what came
   before the checked moment only, so that voiding cannot hide a wrong
   answer. The window test's product arm passed when a spare had run
   the forked Process before the window; the review found it with one
   sleep of 900 microseconds (decision 167).
 - A condition given to a wait goes from false to true and stays. A
   helper that reads it once more after its loop made a red of a round
   whose give-up was true at the first look and false at the second
   (decision 167, found by the second reading).
 - A kernel test runs in three ways, and a new test class is run in all
   three before it is handed back: under `kajo test`; through a serving
   target (`kajo run --protocol` and `kajo test --target`), where an
   error that nobody handles stops its task for a debugger; and with
   two workers, as the one Swift test that runs the whole kernel does.
   The builder, the review and the main session ran one and eight
   workers under `kajo test`, and the fast gate was red twice on what
   the other two ways show (decision 168).
 - A task that a test lets fail handles its error in the task, or the
   test's class has the stand-in for the developer
   (`TaskGroupTest>>setUp`, `RemoteTestCase>>setUp`): in a serving
   target the failed task waits for a developer, and so does whoever
   waits for the task (decision 168).
 - A wait that loops in yield is a load on the scheduler, and it met a
   fault of the VM's with two workers. A test's wait sleeps between
   its looks or waits on a promise or a Semaphore; it still ends when
   the condition is true and fails with its words at the ceiling
   (decision 168).
 - A test that ends a Process on something shared (the local
   connection, a class-side queue) closes it in an `ensure:`. One left
   the shared connection behind a dead leader and the suite was green
   only by the order of its tests (decision 168, the third reading).
 - A fixed amount of work in a test is a clock at the build's speed: a
   count of yields, of allocations, of rounds. It is none only when
   each event needs the other side's progress. The tests of a
   collection that stands took three forms with one in each (a million
   yields are 0.09 s in a release build; 100 000 allocations fit in
   one slice when the other worker wakes late; the fixed arm ended
   before the first collection that had to wait), each found by a
   reading of the review and none by a run (decision 169).
 - A test of a fault of timing reads the fault's own definition from
   the VM, with no stop: there the epoch, the worker's word and the
   worker's own rounds ("the word stood below the epoch over 10 240 of
   its rounds"). A look that stops the world hangs behind a collection
   that stands (decision 169).
 - Whether a test can pass with the fault, or fail without it, is
   shown by one sleep at the point of the window, not by load: 3 ms
   after an idle worker's wake showed both in five runs (decision 169).
 - An assert about an ask that lands later (a cancel, a terminate, an
   interrupt) holds for the state the test read after the ask, and no
   other. A test cancelled a task in a C call, set its stop flag and
   asserted "cancelled" in every try; where the task was no longer in
   C the ask is read at its next budget check, and it had ended with
   its value in 6 of 30 runs under the loaded sanitizer (decision 169).
 - A test with several asserts prints each value before it asserts it
   (`check:is:`): a gate's log keeps "Assertion failed" and the test's
   name, and which assert took a probe copy and 30 runs (decision 169).
 - A test that writes a worker's state by hand owns the time between
   the write and its undo, and "idle" is not a state it holds: a spawn
   wakes every idle worker, and the one that finds nothing is still on
   its way back for a while. A word planted in "the idle worker" met
   the stop verifier at that worker's `leaveVM` in 18 of 600 runs
   beside a load, and in none of 200 quiet ones (decision 169).
 - A limit a test does not mean to reach is part of its outcome on a
   build slow enough, and a limit counted by the tested code's own
   clock hides it: the clock slows with the work. Print how much of the
   limit was used. A chain of 3000 calls passed for nights under the
   sanitizer at 299750 ms of 300000 (decision 169).
 - Where a test's order needs a hook on another thread to come first,
   the thread under test must not be able to run past that point
   meanwhile: it decides by something it wrote itself. A test of a
   worker's own nursery gave the collector thread about 377 turns of a
   loop to wake in and then stood 600 s with both waiting; 3 ms after
   the collector's wake showed it (decision 170).
 - A ceiling's failure is recorded on the test's own thread. Recorded
   on a VM's thread the run ended with issues while each test printed
   "passed" (decision 170).
 - A test that needs its object in a certain state (young, unmoved,
   still unreferenced) makes that state by order and fails when it is
   not so; a state that is only usual lets the test pass without its
   subject. A test of what a region's stack holds could find its object
   promoted already (decision 170).
 - A test that throws in the middle lets go of what it holds: a
   `defer` opens its gates, joins its threads and ends its VM, and what
   can fail (a pipe made) comes before the VM starts (decision 170).
 - A test that holds a worker on a gate of its own and then calls the
   host is calling beside what it holds. If anything in that call stops
   the world, the call waits for the test's gate and the test for the
   call. The holder is started after the calls that need not meet it, so
   the order is made; here the host call had a stop it did not need
   (decision 172).
 - An order of two messages that a program meets by chance is made in
   the test by reading the state that the second message must find (a
   line with one call aside and one returning), bounded by the test's
   ceiling, with words of its own when the order did not come about
   (decision 173).
 - A rule that is two conditions has a test for each alone. With
   either condition of the re-entry check taken out in a scratch copy,
   all 115 committed remote tests passed: where a call was to be kept
   out, the other condition kept it out too (one line per object,
   part 2; the three programs that hold them are owed with part 3).
