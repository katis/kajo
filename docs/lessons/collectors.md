# Lessons: object memory and the collectors: stops, barriers, epochs, roots

Moved here as they were from AGENTS.md on 2026-12-23 (process 2). Each is one
finding of one module; the decision records in `docs/decisions/` hold the story.
A new lesson goes into the file of its area, and only when it would change what
the next person does.

 - Once objects move, host code may not read heap objects outside the VM.
   Inspection from Swift enters the VM like a primitive does.
 - Mutators must not set bits in a live object header that other workers
   read concurrently. Side tables (a byte map beside the entry table) are
   the pattern for marks set from the hot path.
 - In a stop-the-world protocol, a worker released from one stop must not be
   counted as parked for the next. This bug hid until two pauses came close
   together; the regression test is in experiments/generational-gc.
 - Blocking on a safepoint mutex at VM entry and exit is not VM work. Keep
   wait time and work time separate in every measurement.
 - In a generational heap, take the concurrent-marking snapshot at the end
   of a scavenge, when nothing is young. A snapshot taken while young
   objects exist loses old objects reachable only through them. The failing
   test is in experiments/concurrent-marking.
 - Concurrent collection needs old-space headroom proportional to the
   promotion rate. Fallbacks to stop-the-world are a provisioning failure to
   count and report, never to hide.
 - Survivor-space size, not the promotion age, decides whether an age field
   helps. Size the nursery to the live set per worker at a scavenge; N = 2
   against N = 4 changed nothing, 4 against 16 MiB changed promotion 15x.
 - Every invariant that leans on "nothing is young after a scavenge" breaks
   once survivor spaces exist: the claim bit, the remembered set, and the
   marking snapshot (survivors must be roots). Write the test before adding
   the age.
 - A post-store check needs seq_cst on the store and the following load of
   the state word; release/acquire lets them reorder and loses the store.
   The failed-check path must be one out-of-line call that redoes the store
   and runs the barrier, or register pressure costs more than the check
   (58 percent before, 1 percent after).
 - With the object table, concurrent relocation needs one atomic switch per
   object, a store check, pins for the two raw pointers the interpreter
   caches, and epoch freeing. Keep raw body pointers out of the interpreter
   and primitives; every one you add is a pin or a hazard slot.
 - In a concurrent collector the roots are the problem, never the copying.
   Any handshake protocol needs a barrier-on round before any stack is
   scanned; a single round is unsound even under sequential consistency.
   Write the lost-object test before the protocol.
 - Lists of heap references kept across a concurrent collection (remembered
   sets, deletion records) can name entries freed and reallocated meanwhile.
   Free such entries only after an epoch.
 - Interpreter registers are roots. The `result` register kept dead objects
   alive and only a test that must fail without the rule found it.
 - Pause maxima depend on the OS descheduling any VM thread. Report p50 and
   p99 with the max, name the slowest participant, and re-measure on device
   before trusting a maximum.
 - The object table costs 2x per cache-missing hop and 1.8 to 2x marking
   time against direct pointers on both machines; the phone's 4 to 7x was a
   power regime, not cache or translation reach (experiments/entry-locality).
   Entry locality (entries in the body's page) bought nothing: one page walk
   is under 5 percent of a 250 ns hop. Count dependent misses, not bytes.
 - Read the `verify:` message before naming the suspect. The test was
   called "parallel scavengers" and the failing check was the concurrent
   mark verifier in a different collector mode; the brief pointed at the
   wrong protocol and the agent had to find that out first.
 - Checksums do not see every lost object; the mark verifier does. Keep
   the verifiers running in at least one scenario per benchmark and treat
   one failure as a bug, never as noise.
 - `mach_vm.h` is unsupported in the iOS SDK; use the `vm_map` family with
   the same arguments. The double heap mapping needs no entitlement.
 - Verifiers at every stop (no parker returns while the stop works; workers
   and Process records name each other) cost nothing measurable and are
   what turns a broken-protocol test switch into a failing test.
 - The relocation model (docs/models/relocation.md) found four things the
   SPEC left to the code: `enterVM` must store epoch 0 before the current
   epoch or a block is freed under an entering worker's pointer; the
   relocator's scan of epoch words wants seq_cst, not acquire, for the
   argument to hold under C++ rules; "the relocator polls only between
   objects" is a liveness rule (a park between the CAS and the switch
   deadlocks every spinner in the post-store and hazard slow paths, so
   to-space allocation stays before the CAS); and reads of a new body rest
   on an address dependency the compiler does not promise, so the body
   address is always computed from the offset just loaded. Both halves of
   the post-store check must be seq_cst, each on its own.
 - A model with switches is believed only when each switch off finds its
   violation. The first run's "violation" of a claim was a modelling bug (a
   buffered revert at a pause) that also exposed an unstated fence in the
   SPEC; write both kinds of finding down.
 - Sweeping young entries from a per-nursery stash costs about 0.07 ms per
   4 MiB nursery, nearly all of a churn scavenge (p99 0.53 ms at 8 workers
   against the experiment's 0.32 with chunk bitmaps). The choice is behind
   the module boundary; the cost is a known item, not a surprise.
 - A slice's first budget check never preempts. The stress-mode livelock
   had a second form: a stop longer than the slice preempts the resumed
   Process at the send it was rewound to, forever (187k stops in 600 s
   under ThreadSanitizer). Any rule of the form "preempt when the deadline
   passed" needs "but not before this slice ran one instruction".
 - Parked workers join the parallel scavenge, so the main thread copies in
   every scavenge it is parked in. Report that time (`collectorNs`) apart
   from the turn's own CPU, and keep it out of the turn-overrun bound.
 - Every module 1 operation that assumes nothing young (collect, compact,
   become, forward, reshape, snapshot) runs a promote-all first through one
   hook, rather than each caller remembering to.
 - A snapshot-at-the-beginning barrier records stores, not loads. A
   referent held only weakly at the snapshot, read through its weak slot
   and stored into an already scanned object, was swept under a live
   reference. Weak reads during marking need a keep-alive barrier; the test
   that fails without it is in the marking suite.
 - The marking snapshot set is an old map, one bit per entry set exactly
   while the entry holds an old object, maintained by old allocation, the
   entry sweep and the lazy sweep. Copying it is 0.02 to 0.05 ms for
   millions of entries; a used bitmap would have cost an atomic per eden
   allocation and still needed the survivors subtracted.
 - A trigger must watch every resource a fallback can exhaust. `alloc`
   filled a 16.7 million-entry table before its blocks reached the
   occupancy floor and fell back with no cycle ever started; the entry
   table got a floor of its own.
 - A marking cycle is cheap to abandon; a lazy sweep is not. Once entries
   sit in pending runs, abandoning the sweep would leave them owned twice,
   so a module 1 operation finishes and applies the sweep in its pause and
   abandons only marking.
 - "If no pause comes" cannot be decided without a timer. The sweeper
   requests its own short apply stop when it finishes, unless a scavenge
   applied first; a module with no timed wait has no other way.
 - A terminated Process's result slot is a root. Tests that expect
   objects to be reclaimed must release the Processes that answered them,
   or the "dead" objects stay reachable through the host's Process roots.
 - A verifier at every pause can starve the program it verifies. An
   O(entries) relocation verifier at every host inspection stop kept the
   world stopped most of the time and the utility-QoS marker missed its
   bounds under load. Run a verifier at the pauses that follow the work it
   checks, and measure the verifier's own cost under load.
 - Any thread that reads entries between polls is an epoch participant,
   not only the mutators: the young collector reads other nurseries'
   holders, so collections and the relocator wait for its epoch word too.
 - A handshake protocol charges every participant a fee per round, so it
   wins where stops were long and loses where they were already short:
   under the storm the main thread stops 5 times less than stop-the-world,
   under `share` it stops more (195 against 139 ms per 10 s), because many
   cheap collections cost one 28 to 44 µs acknowledgement each. The
   acknowledgement on the main thread is the number to watch on device.
 - A collector's compare-and-swap on a live header must expect a concurrent
   atomic bit flip from a mutator (the read-only primitive's `or`): keep the
   foreign bit, retry, and count any other change as the bug it is. The
   "mutators never set bits in a live header" rule is about non-atomic
   writes.
 - A loader checks every structural invariant the collector relies on, not
   only the ones the snapshot writer could get wrong: the snapshot fuzzer's
   third crash named a nil object no root held, the collection after
   loading swept it while the memory still named it, and the same input
   crashes the commit module 8b started from. The fuzzer finds old bugs
   with new seeds; each is a loader refusal and a regression fixture.
 - An image's size follows the entry table's high-water mark, not the live
   objects: `Smalltalk at:` rebuilt the list of all classes once per
   recorded source, the garbage left the table's peak near 1.25 million
   entries, and the snapshot wrote them all (16 bytes each, after a
   collection) as a 20 MB image of 2.5 MB of objects. A build step that
   makes much garbage runs with a nursery or collects first; 8c's image
   saving inherits the fact.
 - A stop is not a resume point. Module 8a's install stop parks workers
   wherever they are (inside an allocation's stop, a young collection's
   wait, a primitive's own stop), and no register set of a Process parked
   there can be resumed later. The save first holds the scheduler so every
   running Process leaves its worker at a poll, where module 3's preemption
   already makes its registers exact, and only then stops. A new way of
   quiescing the VM is a new protocol: `docs/models/save-hold.md`.
 - A fallback the design promised is checked for every mode that can hit
   it. Module 4's precondition says a provisioning failure is counted and
   reported; the stop-the-world oracle's promotion reserve runs out on the
   ring scenario at 600 MiB and the VM traps instead (open, module 9a).
 - When a reserve runs out, suspect the fallback before the sizing. The
   oracle's promotion reserve was sized right; its full collection was a
   mark-sweep that frees only empty blocks, and a load keeping one object
   in twenty per block left old space past its limit for good. A fallback
   that cannot change the outcome is no fallback; it compacts now.
 - A trap that only the oracle mode reaches is still a trap: the
   concurrent modes avoided the exhaustion by sweeping lazily, so no
   headless matrix saw it until the shells ran the ring under every mode.
   The random programs now have a configuration with no reserve so the
   oracle is exercised where it is weakest.
 - A new object held only by the stop that allocated it is unrooted the
   moment its worker parks for another worker's stop. Module 10's first
   cycle trigger started marking from the allocating worker's own stop
   with the large object as its only root; the random programs crashed in
   release and reported "reachable but not marked" under
   `markingAlwaysOn`. An object that must outlive a collection it starts
   is a pending root on the normal young-collection path, never a local.
 - Every allocation path decides the collector's trigger. Module 5's
   trigger was decided at young collections; a Process allocating only
   large objects never filled a nursery, so no cycle ever started and old
   space fell back to full collections that went uncounted. A fallback
   that is not a counter is a fallback no test sees (module 10 counts
   old-allocation full collections as module 5's fallback).
 - A barrier belongs to the slot, not to the primitive that first needed
   it. `at:` had the weak keep-alive barrier; the array copy, `instVarAt:`,
   `slotAt:`, `shallowCopy` and the symbol table's bucket growth read the
   same slots without it, and only an outside review asked. When a read or
   a store gets a barrier, list every path that reads or stores that kind
   of slot in the same commit (the table is in
   `docs/modules/collectors-review.md`), and a new slot-reading primitive
   goes through `keepAliveRead`.
 - A word two modules share is changed with bit operations, never stored
   whole, and has a verifier that names both owners. Marking stored the
   barrier word and erased module 7's count; nothing failed, the young
   stress flag just stopped stressing after the first cycle. A stress
   mode needs a counter that shows its slow path is being taken, or it
   can be off without anyone knowing.
 - A fallback counter names the symptom; a fallback record names the
   cause. Module 5 counted the devices' fallbacks for two days as "old
   space" ones; the record (what ran out, the cycle's phase, the sweep's
   progress, the marker's QoS) showed the storm ran out of entries the
   lazy sweep had already freed but not yet applied, with the marker
   starved at utility on efficiency cores. Every counted fallback carries
   its record from the start.
 - Deciding a policy at every allocation of one kind oversteers: deciding
   the marker's QoS at every large allocation raised it for 747 of 749
   cycles on the iPad and stopped the main thread 60 percent longer.
   Decide at the collector's own points (young collections, the initial
   mark) and raise only for a cycle something is waiting on.
 - A setting that decides whether an image stops for a debugger lives in
   the host, never in the image: a value held in the image is saved with
   it and read by the next host, so a batch host would inherit a
   development app's choice. The host sets it before the image resumes
   and serving turns it on; the kernel reads it through a primitive that
   a release image answers false.
 - Standing stops reach a new client in the answer to its own open, not
   as replayed events: the answer is the one line that reaches exactly
   that client and cannot race with a stop that happens meanwhile.
 - A pass that runs inside a stop is bounded in work or moved out of it,
   and nothing is decided before the bound is known to hold: the final
   mark gives up before any ephemeron fires or weak slot is cleared, so a
   give-up changes nothing and the marker simply asks again. A bounded
   pass with a decision before the bound would need an undo.
 - Reorder two passes only after listing what each one reads of the
   other's result: the remembered filter ran before the ephemerons and
   dropped holders the ephemerons' tracing was about to mark, a bug
   since module 5 that no device, random program or fuzzer found; a
   reading of the stop's order while bounding it did.
 - A counter read when the program ends counts the cycles the collector
   finished, not the ones the program caused. The relocation round under
   the sanitizer and twelve loops ended with its second cycle planned at
   its initial mark but not at its final mark, the starved marker's pass
   at 0.14 s of CPU in 4.2 s, and the round read one selecting cycle. A
   test that counts a concurrent collector's work waits for the collector
   to go idle after the program ends (a long bound, not reaching idle a
   failure), and prints where the collector stood at the program's end
   so the next failure says which case it was.
 - A concurrent pass that runs ahead of another is cut off before a
   stop finishes the second one's work early: the relocator moves only
   snapshot entries, so a sweep applied ahead of an unfinished pass
   could evacuate a block with a live body still in it. When a stop
   publishes a pass's partial result, list every other pass that reads
   the same state and end or exclude each one first.
 - A loop that polls re-reads everything it holds of the heap after the
   poll: the object's body, and its length too. `zeroLongBytes` kept a
   length across a park in which a walk primitive handed the half-built
   object to a program that could `become:` it. And an object still being
   built is hidden from every heap walk by one mechanism (the building
   mark on its pending root), not by each walk remembering.
 - A stop per operation is a per-operation cost that grows with the
   workers: interning a Symbol in a stop was free on one worker and three
   quarters of the run on eight. Anything a program can do in a loop
   (intern, install, define) is measured at 8 workers before a stop is
   accepted as its mechanism.
 - A limit tuned to the mutator's speed is re-tuned at every speed change;
   a limit the consumer waits at is not. Three modules started the cycle
   sooner and each faster mutator brought the fallbacks back; a background
   worker that waits for the collector's progress fell back 0 times with
   the marker 4 and 16 times slower. The test of such a rule slows the
   producer (`--marker-slowdown`), and the main thread is never the one
   that waits.
 - What a fallback does inside itself must not ask for the fallback again.
   The full collection's own promote-all requested a full collection and
   withdrew it only below the soft limit, so a full heap ran full
   collections at every poll forever, on the starting commit too; it was
   found when a test first filled a heap and waited for the
   out-of-memory answer.
 - A fallback is justified by a number, not by a reading. Each one names
   its cause, its requester and the cycle that began after the wait and
   freed nothing; one with no such cycle is counted
   (`unjustifiedFallbacks`) and fails the verifier, so "the collector
   could not have helped" is a check and not a sentence in a doc.
 - A slowdown proportional to CPU cannot sit under a wall-clock bound. A
   marker made 16 times slower in CPU terms took 3 s alone and 45 s in a
   loaded suite, and the bound was won or lost by where a cycle happened
   to stand. A test slows the collector until the thing it tests has
   happened (the workers stalled, the request made) and then lets it run;
   what remains waits on the collector's own progress and fails only on a
   long quiet stretch, printing where it stood.
 - Before a row is built to reach a cost, bound whether it can. A wait for
   the collector needs a half filled faster than a collection runs; the
   fill takes 86 ms at the most the main turn's bound allows and the
   slowest collection took 29. Two numbers the events rows already had
   would have said the row would read 0; it was still worth building as
   the row that will show the day this stops being true.
 - Cancelling a timer does not stop a handler that has begun, so a
   lifetime is decided under a lock in a cell that outlives the object
   (`VMLife`), never by cancelling. And why a neighbouring path is safe
   is read in the code: the brief had the bridge's `ref` cleared at
   close; it never is, and the bridge was safe by another line.
 - A check that one line switches off is no check, and nothing said it was
   off. `Headless.configs` wrote false over the checked build's verifier
   default from the day it was written; the first kernel-test run with the
   verifiers on trapped before its first scavenge (the make primitive's old
   methods name young objects unremembered). Every run line and `kajo
   test` print the level they ran at and the count of verifier runs
   (`verify=on|off`, `verifies=N`); a gate that means to verify reads both.
 - A verifier's message says what each entry is, not only which. "Entry
   148628 names young @148629 and is not remembered" stood for a day as a
   fault seen once; with the class, the bits, the remembered word and "kept
   and moved from nursery 1 to 0 in scavenge N" in the same line, three
   counted runs of three named the path. Add the description to the
   message before looking for the condition.
 - A set keyed by where an object lies is derived again when the object
   moves. `placeKept` gave a kept body's new nursery to the holders already
   remembered for its old one; the young objects of the old nursery that
   named it (never remembered: same nursery) and the body's own references
   back were in no set, in the offloaded mode only, since module 7. When a
   pass changes an object's owner, list who named it under the rule "same
   owner needs no record" and what it names under the same rule.
 - A rare path gets a switch that forces it before it gets a fix. A
   nursery with no room for its own kept bodies came once in two
   twelve-minute runs under the suite's load; the test switch
   `keptAcrossNurseries` made it 612 verifier failures in 22 s, and the
   fix's broken variant (`keptAcrossWithoutRescan`) is a suite test.
 - A raw store is right only where nothing can be young. The make
   primitive shared `makeMethodObjects` with the image build, whose heap
   has no nursery, and stored a literal taken "as it is" into an old frame
   with `om.store`. Code shared between a build step and a running VM
   takes its stores through the heap it was given (`MethodHeap.storeLiteral`),
   and part 1's table (each store: holder, may the value be young, why) is
   the review of such a path.
 - A verifier's cost is per build, and so is its level. On in a release
   build the kernel tests take 13 s; in a debug build 346 s against 118,
   and the stall tests 4 to 12 times their time. A test that verifies says
   the level it ran at and asserts it (`verify=on`, `verifies` above 0),
   and a gate that does not verify says so on its command line.
 - Before switches become one level, list the combinations in use. Three
   levels in a line (off, stops, all) cannot say "the heap verifiers
   without the stop verifiers", which is what `test-release` ran; the
   brief's bar said no gate's verification would change and one did.
 - A Process that stops on an error prints its frames in the failure line
   that reports it. Three modules counted "nil does not understand
   #beginsWith:" in the tools test and briefed a suspect (the type
   service's key selects); the stopped Process's two frames named the
   test's own probe reading a new method's source. Print the stack before
   naming a suspect, and a brief's suspect is one candidate.
 - A table whose room comes back only through a collection asks for one
   when it is full. The Symbol table's holes are weak slots a final mark
   nils; old space at 208 MB started no cycle and four million dead
   Symbols filled a bucket. The trigger's list of resources is every
   structure a program can fill, the ones that hold no memory too.
 - A scheduler's reach is its list of points. `enterZero` was not found
   in 200 seeds because its window holds two atomics that are not heap
   words; a variant not found names the point that is missing, and that
   is a result. Choose the variants and the budget before the first
   search, and include one that is expected not to be found.
 - A probe of a race reads its counters after the system is quiet (the VM
   shut down: the collector thread joined with its queue empty and its
   last verifier call made), so no sleep and no bound decides what it
   counts; and it runs the suspected order and the proposed one in the
   same process, the same rounds, the same load.
 - An instrument pays on its first run. Decision 76 could say "one
   fallback at the sanitizer's size" only from release builds; the first
   loaded sanitizer run with the print on a pass read `fallbacks=1`, and
   "near, not reproduced" became a number under the sanitizer.
 - A path a stress run does not reach is reached by holding the state.
   19.2 million native stores under relocation at every cycle, every
   copy perturbed, gave 0 conflicts; the relocation tests' step
   functions, which hold one object in its relocating state, gave one
   at the first try.
 - An epoch is a claim about what a worker holds where the word is
   stored. Module 6's says "no body pointer here" and is stored inside
   the wrappers native code calls, where a unit's code is on the C stack,
   and every pause frees; borrowed for code it would free a unit under a
   worker parked twice in one wrapper call. A new thing freed by epoch
   gets its own list of points where the worker holds none of it before
   an existing epoch is borrowed. The brief said "an epoch as module 6
   has them", and a reading of two lines found it.
 - A stop that forwards rewrites every place that names an entry, and a
   new holder is a new place. `becomeForward` rewrote the root registry,
   the class table and the heap and never the pending roots, because no
   pending root had named a method before; a publication request's root
   would have named a freed entry after a redefinition. When a module
   keeps an entry across stops in a new kind of holder, list what each
   forwarding and freeing stop rewrites and add the holder to it.
 - A fault whose window needs another thread's whole stop is not found
   by a walk that keeps the token: `publishOutsideParticipation`, 0 of
   2000 seeds. A hook that holds the publisher at the one point and lets
   the stop run is its test, 1 of 1.
 - An epoch is stored where its claim changes, and nowhere else. The
   brief gave the code epoch five points, borrowed from module 6's list;
   "a unit's code is on this worker's C stack" becomes true and false at
   two, around the driver's native entry, and at the other three the word
   already held the value. A borrowed rule comes with its reason: "0
   first" serves a reader that runs beside the entry, and a retirement
   happens in a stop, which an entry cannot straddle.
 - Turning a root into a weak reference makes every raw holder of it a
   hazard. Bound methods were roots until part 3; two wrappers hold a
   method's raw oop across a call that can stop. Before a root goes,
   list who holds the thing across a stop.
 - A fallback's fault is shown through the stress flag that makes the
   fallback's own call, once the two call sites are read to be one. The
   install primitive's allocation inside its stop falls back to a
   collection with the call's three extra roots and no Process's stack;
   `collectAtEveryAllocation` makes that call at every allocation, and an
   Array held only by another Process's temp was freed and its entry
   given to the new MethodDictionary, with no verifier report.
 - A time printed with no split cannot be explained afterwards. Part 3's
   native-loop line read 0.235 s of a 1 s bound with one leave and no
   preemption, and nothing said which thread had not run. A line beside
   a bound prints the parts its wait is made of (the stop, the wait for
   the epoch); then the assertion can be the order and the time a margin.
 - A stop's closure that ignores its stop is read for what it allocates.
   The install primitive ran `stopWorld ... { _ in work() }` and gave its
   allocation three roots of its own; the stop it stood in offered every
   stack. A table of every allocation inside a stop with the roots it
   gives found that one site among sixteen, and one test seam.
 - A check that is skipped is replaced by a fact: no event since the
   last full check could have changed its answer. List the events
   (every stop a worker lives through, the step primitive), bump one
   word of the worker at each, and compare it with its value at the
   check. Then say what the skip costs after an event: the helper's
   early answer is off from a stop to the worker's next native entry,
   3.4 percent of `walk`'s calls under 32 stops.
 - A kernel run headless has no stop (`stops=0`), so a path guarded by
   "no stop since" reads its best case there: every one of `walk`'s 62.9
   million helper calls went on. Run such a path once with `--young stw`
   before its gain is quoted.
 - A participation holds off a stop, not the relocator's epoch frees. A
   brief let the compile thread read a Symbol's body "inside a
   participation"; the thread keeps no epoch word, so a block the
   relocator evacuated can be freed under the read. A thread with no
   epoch word reads only what is pinned for good, and a brief's safety
   sentence names the protection it leans on.
 - A default nobody asked for never stops a run. The command line's
   default save folder was checked at start as an explicit `--saves` is,
   so a program that saves nothing did not start under `HOME=/`. What a
   person named may stop with its reason; what the host chose for them
   fails only the operation that needs it, as a value.
 - A driver stops a block whose warm-up fails the way a launch would,
   and says so. The warm-up of the block above ended at the same 150 s
   wait; the driver went on for 93 minutes of a 148-minute run.
 - Release after marking, never before: free, close and unlock take the
   right to do it in one step first, and a termination between the two
   then leaks, which is the side to err on.
 - "Nothing is held across it" is checked by naming what is. The comment
   at the library's opening said so and the method's oop was held; it is
   safe because a stop waits, which is another sentence.
 - What is checked is what is used. A length cell was copied for C and then
   read again from the heap for the check; between the two another Process
   wrote it. When a value is made ready in one step and judged in another,
   the judge reads the made one, never the source a second time.
 - The one who leaves marks first and reads after; the one who waits reads
   the mark when it decides. Whichever comes second sees the other. An
   unwinder that read first and marked after had a window in which a
   termination was lost.
 - Four tiers for one follow-up is sixteen hours. Three failed on tests: a
   10 s wall clock on a marking cycle (10.01 s), new tests whose broken
   cases pass under load, a count with an order nobody forced. A
   follow-up's new suites, broken cases included, are counted five times
   beside twelve loops before its first tier, as its last ones were.
 - A part that leaves its feature off still changed what runs. The
   default way now passes through the new code (2 ns a call, a seq_cst bit
   and a read of every worker's word at each evaluation of a stop). The
   arm "the new code with its switch off" is read against the start, and
   the diff is read for what every caller runs now.
 - A repeat that starts from nothing asks each try for the whole thing.
   The relocation kernels were run again on a new runtime, up to three
   times, each run having to see two selecting cycles alone; where the
   collector is behind (the weekly run's layout, a marker slowed 64 times)
   every run read one and three tries read one three times. Rounds on the
   one runtime keep the collector's progress: two rounds were enough at a
   slowdown of 64 and of 256, each round's checksum compared with the
   oracle's. When a test repeats to reach an event, ask whether the
   repeat keeps what the earlier tries built.
 - A count that an end condition compares with a constant is read by
   everyone who adds a holder that stays. Calling C gave each resolved
   binding a pending root for its entry's life; a restarted `kajo run`
   ends when the pending roots are at most one, so since decision 121
   a restarted image that calls C never exited, and no test ended a
   restarted run that way. Found three modules later by a verifier's
   program of twenty lines. When a root, a queue entry or a thread is
   made to stay, grep for who compares that count.
 - An oop in a local of the VM is held by nothing while the function
   allocates or waits; ask of every such oop what else names the
   object. The callers of `keeping:` showed only the objects someone
   had thought of. The selector of a `perform:` nothing understands
   and the method of a new Process were in no caller's argument: the
   first found by a reviewer's probe, the second by a table of every
   site that allocates or can wait, with what holds each oop used
   after it (decision 156). Make that table before the design, not
   after the review.
 - A stop that can be waited for more than once is a retrying stop,
   whatever its flag says: search for the waits, not for the flag. A
   table of every caller of `stopWorld(retry: true)` called the
   allocation's stops sound; the slow way of an allocation is
   `stopWorld(retry: false)` inside `while true`, and `basicNew` reads
   its class's slot count before it. The review's probe made instances
   with another count (decision 157).
 - A wait that asks nobody (the epoch wait) needs every participant to
   move its word by its own progress, whatever it does. The table of
   "every shape" is made from the ways a worker can be inside the VM
   without a slow poll (short slices, a blocking region, a long
   primitive, away in C), not from the programs at hand: the brief's
   table had the first and not the second, which the review found by
   a run (decision 169).
 - A model of a protocol with a wait has a search for runs that never
   end, beside the search for bad states and deadlocks. The young
   collection's model found nothing with the fault in it until it had
   the slice as a step and a search for fair cycles (decision 169).
 - What a worker may keep across a point where its epoch word reads
   quiescent has two halves: no address into a body, and no oop it uses
   afterwards that no root named the whole time. An oop in a Swift
   value is named by nothing a collector scans, its entry can be given
   out again, and a check that compares oops afterwards finds them
   equal. `foreignResolve` read its structures' layouts before a
   library's opening and rooted them after; once collections ended
   inside the opening, C read a field by the old layout with no error
   (decision 170).
 - A root is taken right after the read it protects, and a debug
   build's no-stop scope from the read to the root says so to the next
   change. Checking again after the wait is not enough when the thing
   compared is the name that was reused (decision 170).
 - A change that lets collections end where they used to wait makes
   paths common that were rare: the proxy's scan of a worker's stack,
   and the collection of a worker's own nursery while it stands in a
   host's call. Each such path gets its own test; the second had none
   until a reviewer's probe (decision 170).
