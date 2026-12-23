# Kajo

Kajo is my dream programming language project.

I want a Smalltalk that renders native UI (for now, macOS and iOS) and makes live development possible.

Performance must be considered carefully and research of multithreaded and state-of-the art VM designs is needed.
iOS doesn't allow JIT, so a snappy VM and GC is needed. We don't want to make scrolling and animations choppy.

We must find a way to make development smooth (no VM to UI thread delay), while making it hard to lock up the UI thread by accident.

## Use cases
 - Develop iOS app remotely and live from Macbook, with a Smalltalk developer UI in the Macbook with AI agent integration
 - Debug, with all the Smalltalk magic
 - Build and release an iOS or Macbook app

## Design principles:
 - Live, image based development is the key
 - Research state-of-the art
 - But also experiment and invent, be creative
 - Do not lock in a tight roadmap, a step or two at a time, rest are ideas
 - References are for inspiration and research, not for copy-paste. This is a greenfield project, no legacy cruft.

## Development principles:
 - Experiment technical details carefully before locking in designs.
 - "Modules hide decisions, not just data"
 - Use TDD wherever possible

## Process

How a module goes from a brief to a pushed, recorded commit (the roles of
the owner, the main session and a build agent, the brief's shape, the
constraints on every agent, verification from files, how this file and
`docs/PLAN.md` are edited, the weekly run and the scratch directory) is
`docs/PROCESS.md`. Read it before starting or verifying a module.

## Implementation language

Swift, for the VM core and the native shells alike (ADR 0001). Smalltalk for
everything above the primitives. The choice was made by building the same VM
slice in Rust and Swift and benchmarking it; see
`experiments/vm-language-bench/RESULTS.md`.

### What the experiment taught us about Swift

Performance:
 - Swift `-O` matched Rust within 1 to 8 percent on dispatch, sends and
   allocation kernels once code alignment was controlled. A raw `-O` build
   looked 17 to 31 percent slower, and almost all of that was where the loop
   landed in memory, not safety checks. Benchmark with alignment in mind, and
   do not read a single run as a language verdict.
 - `-Ounchecked` bought nothing the alignment did not. Keep `-O`.
 - A `switch` over bytecodes compiles to one jump table, but a `case a, b:`
   sharing a body split it into two tables plus a compare and cost 12 percent.
   One opcode per case in the dispatch loop. Check the arm64 assembly when
   touching it (`swiftc -S` or `otool -tV`).
 - Zero ARC traffic in the hot path is achievable but only by design: VM and
   worker state are structs in raw memory, state is passed by value or
   pointer, no classes or existentials inside the interpreter, GC, allocation
   or send paths. Grep disassembly for `swift_retain` and `swift_release`
   after changes there.
 - The hot path must opt out of traps explicitly: `&+ &- &* &>>`,
   `truncatingIfNeeded:`, `unsafelyUnwrapped`. Everywhere else keep the
   default trapping arithmetic and bounds checks; they are a safety net.
 - Runtime exclusivity enforcement cost nothing measurable. Leave it on.
 - Pad every per-worker state struct to its own 128-byte cache lines. The
   first experiment's "allocation scales only 4.3x" was partly false sharing
   between adjacent worker structs; padded, compute kernels scale 7.4 to
   7.7x and allocation 5.3x, the rest being single threaded marking.
 - Pass interpreter registers as scalars into slow paths. Passing the
   register struct by memory spilled all of them on every send.
 - `@inline(__always)` did not inline the send path; `@_transparent` did.
 - Clean release builds take about twice as long as the Rust equivalent.
 - The VM module cross compiled for iOS without changes. `just ios-check`.

Safety:
 - The VM core is raw pointer code in any language; the compiler verifies
   nothing about the shared heap. Correctness comes from the tag scheme, the
   header format, the safepoint protocol, tests, and ThreadSanitizer run as a
   gate (`swift test --sanitize=thread`), not as a report.
 - `KajoVM` builds with strict memory safety on, so every unsafe construct
   must be written with the `unsafe` keyword and the trusted surface is
   greppable. Keep that surface small and inside the object memory, GC and
   interpreter. Nothing outside the core should need `unsafe`.
 - Swift 6 strict concurrency is irrelevant inside the core. Raw pointers are
   `Sendable` and workers are `pthread`s, so the checker sees no sharing. It
   matters at the VM to shell boundary: shells are `@MainActor`, messages
   from VM threads to shells are `Sendable` snapshots, and a VM thread
   touching a view is a compile error. Use it there.
 - VM workers are OS threads, never Swift `Task`s. Do not block the
   cooperative pool.
 - Avoid global mutable state in the VM. Everything hangs off one VM state
   struct reached through a pointer; this also keeps Swift 6 mode free of
   `nonisolated(unsafe)`. But that struct must hold pointers to separately
   allocated sub-states, one per lock. Writing different fields of a single
   struct under different locks is reported by ThreadSanitizer as a Swift
   exclusivity race.
 - A closure written inside a `@MainActor` method is main-actor code, and
   Swift 6 traps at runtime when GCD or a VM thread runs it. Build callbacks
   handed to other threads outside main-actor context.
 - Timestamp events with the time they happened, never the time they were
   enqueued, or a stall between the two is invisible to every measurement.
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
 - A slow path called from the interpreter loop must be one out-of-line call
   with nothing of the current instruction live across it. One extra call
   site cost 20 percent through register pressure before it did any work.
 - Collector threads at low QoS land on the efficiency cores when workers
   are busy and run at a third to a half of their speed. Set their QoS
   deliberately; it decides whether the collector keeps up.
 - In a generational heap, take the concurrent-marking snapshot at the end
   of a scavenge, when nothing is young. A snapshot taken while young
   objects exist loses old objects reachable only through them. The failing
   test is in experiments/concurrent-marking.
 - Concurrent collection needs old-space headroom proportional to the
   promotion rate. Fallbacks to stop-the-world are a provisioning failure to
   count and report, never to hide.
 - `Atomic` is non-copyable, so a struct holding one inline becomes
   `~Copyable`. There is no clean way to treat a raw object header word as an
   atomic; parallel marking will need its own design.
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
 - ThreadSanitizer cannot see that two mappings of the same memory alias.
   Any protocol built on a double mapping is covered by tests and the
   ordering argument only; say so where the mapping is created.
 - In a concurrent collector the roots are the problem, never the copying.
   Any handshake protocol needs a barrier-on round before any stack is
   scanned; a single round is unsound even under sequential consistency.
   Write the lost-object test before the protocol.
 - An owner that keeps allocating during its own collection is a root
   source: its fresh eden must be scanned and stores into it snooped.
 - Lists of heap references kept across a concurrent collection (remembered
   sets, deletion records) can name entries freed and reallocated meanwhile.
   Free such entries only after an epoch.
 - Keep per-object atomics and side-table scans out of copy loops. One CAS,
   one fence and one hazard-slot scan per object halved the copy rate.
 - Interpreter registers are roots. The `result` register kept dead objects
   alive and only a test that must fail without the rule found it.
 - Pause maxima depend on the OS descheduling any VM thread. Report p50 and
   p99 with the max, name the slowest participant, and re-measure on device
   before trusting a maximum.
 - The iPhone runs this interpreter twice as fast as the M2 Max on one
   thread and slower across workers; four of its six cores are efficiency
   cores. Any collector or marker thread at utility QoS runs on them and
   can be 5x slower; on a phone QoS decides whether a cycle completes.
 - Device numbers carry a thermal state. The phone went from nominal to
   serious in 12 minutes of matrix and ran up to 15 percent slower; cooling
   took 7 minutes. Log `ProcessInfo.thermalState` on every result line,
   repeat the first kernel at the end, and compare only configurations run
   back to back.
 - The object table costs 2x per cache-missing hop and 1.8 to 2x marking
   time against direct pointers on both machines; the phone's 4 to 7x was a
   power regime, not cache or translation reach (experiments/entry-locality).
   Entry locality (entries in the body's page) bought nothing: one page walk
   is under 5 percent of a 250 ns hop. Count dependent misses, not bytes.
 - A single latency-bound thread on an idle iPhone P cluster runs in one of
   two regimes from launch to launch, the slow one 2.5 to 4x per miss, for
   every representation. A thread that only spins on the other P core
   removes it. Before reading a single-thread device number, check the
   per-launch spread and whether the rest of the cluster was idle.
 - Default pthread attributes give workers QoS `default` on Darwin, not
   user-initiated. Log the QoS each thread actually got on every result
   line; the first three experiments' workers ran at `default`.
 - The phone core overlaps little independent work with an outstanding miss
   (55 ns of multiply-adds per hop added nearly all of itself; the M2 Max
   hid it). Interpreter work per object is not free under a miss there.
 - Any variant that ties block size to page size makes block size a
   correctness parameter and forces a second arena for large objects. Do
   not pay that for a locality gain you have not measured.
 - Energy on iOS: `ri_energy_nj` from `proc_pid_rusage` is the process's
   CPU energy; `ri_billed_energy` is work others did on its behalf and falls
   when the app gets busy. Per-thread and per-core-type energy comes from
   `proc_pidinfo(PROC_PIDTHREADCOUNTS)`, a private flavor that worked on
   iOS 27. Neither counts DRAM, display or the render server; say so.
 - The phone's single-thread slow regime is not a power-saving state: 1.4
   to 1.5x the CPU energy per hop at a higher clock and half the IPC. A
   `wfe` loop on the other P core prevents it for 0.3 W; a spin costs 2.9 W;
   timers and a utility-QoS spin do not prevent it (experiments/power).
 - Below about 50 MB/s of allocation the whole app, main thread included,
   runs on efficiency cores whatever QoS you ask for, and the collector's
   QoS changes energy by under 10 percent. QoS matters from 100 MB/s up;
   there the marker at utility costs a fifth of the energy per cycle and
   kept up, and the young collector at utility made the main thread wait.
   Mixed is the device policy: collector user-initiated, marker utility.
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
 - An empty Smalltalk turn on every 120 Hz frame costs nothing beyond the
   display link itself.
 - A test that fails only under CPU load is a real schedule-dependent bug.
   Run the suite under load on purpose (a dozen busy loops) as part of the
   gate; the lost-object bug in ADR 0008's deferred entry frees was idle-safe
   in 20 runs and failed 1 in 4 under load.
 - Read the `verify:` message before naming the suspect. The test was
   called "parallel scavengers" and the failing check was the concurrent
   mark verifier in a different collector mode; the brief pointed at the
   wrong protocol and the agent had to find that out first.
 - Every entry state between generations needs exactly one owner. An entry
   that is "used but in no young log" is read as old by the snapshot and
   the sweep; deferring a free without hiding the entry from the old-space
   collector let two collectors free it. Whenever a protocol adds an
   in-between state, list every reader of the entry table and every
   verifier's skip rule and make them agree in the same commit.
 - Checksums do not see every lost object; the mark verifier does. Keep
   the verifiers running in at least one scenario per benchmark and treat
   one failure as a bug, never as noise.
 - Strict memory safety cost the object memory 211 `unsafe` sites in 2,200
   lines and forced no design change; the SDK differences (`mach_task_self_`
   needs `unsafe` on macOS and warns on iOS) go behind one accessor.
 - A plain release build strips every internal function nothing public
   calls, so a disassembly check of internal hot paths needs
   `-enable-testing` and a separate scratch path (`just arc-check`).
 - A lock inside the struct it guards is a Swift exclusivity race to
   ThreadSanitizer when one thread reads the lock through the struct while
   another writes a field under it. The lock lives beside the struct, not in
   it; this is the same rule as one sub-state per lock.
 - `mach_vm.h` is unsupported in the iOS SDK; use the `vm_map` family with
   the same arguments. The double heap mapping needs no entitlement.
 - A generated `Opcode(rawValue:)` was an out-of-line call per bytecode and
   cost a third of fib. The dispatch loop decodes with one compare
   (`Opcode.decode`), and `just arc-check` asserts the loop is exactly one
   indirect branch and one jump table so the regression cannot return
   silently.
 - Frame links (caller pc, fp, hdr) are SmallInteger offsets and indices,
   never addresses. Methods move under compaction and stacks will move with
   Processes; with offsets nothing inside a stack needs fixing after either.
 - A loader's stack-depth check must trace every path through the method; a
   linear scan is unsound for untrusted input, and a unary
   `doesNotUnderstand:` at the deepest operand slot pushes one word past the
   computed maximum. Frames reserve that word and a guard past the stack end
   catches the next such case.
 - Class, Method and MethodDict are sealed from Smalltalk (no primitive
   writes, creation or become; no ivar access in their methods) or a
   verified method's bytecodes could be rewritten at run time. Slot reads
   through `slotAt:` (primitive 117) are allowed since module 8b: the
   kernel's reflection needs them and a read rewrites nothing. Since
   module 8d a method enters a class from Smalltalk only through the make
   primitive (143), which runs the one bytecode verifier on what the
   compiler handed over and makes it read-only and pinned before any other
   Process sees it, and the install primitives (97, 98), which refuse the
   sealed classes and release images. Since module 8e a class is defined,
   reshaped or removed from Smalltalk only through the define, redefine and
   remove primitives (145 to 147), which re-check the image build's class
   rules with the build's own code (`ClassRules`), make and verify every
   recompiled method against the new shape before anything changes, and
   refuse while any frame runs a method of the class. Since module 9b the
   sealed classes take a method from Smalltalk only when the verifier finds
   it can do nothing but send: no instance-variable access, no slot store,
   no primitive, no become (the owner's provisional answer to "what about
   extensions?"). The development protocol (9b, `Sources/KajoDev/`, ADR
   0011) is a trust boundary of the same kind: every request is parsed and
   checked in the target, a malformed request is a reply, a release image
   does not serve, and the pairing token is never written to a file. The
   image's client side (9c, primitive 164, `KajoDev.ClientHost`) is the
   same boundary from the other side: the host owns the sockets and the
   token never enters the image, the image sees the transport's operations
   (targets, connect, send, close, timer, and since 9d and the
   project-directory follow-up pairing, project and chooseProject, the
   last three answered by the host's own table or its own panel: the
   image names no token and no directory), every received line is checked
   and a bad one is a `client.error` event, never a trap. Since 9d the
   same server listens on TCP with a Bonjour advertisement, development
   images only and only when asked, three wrong tokens close a connection
   and ten failures in a minute pause the listener; and no token passes
   through the image at all, typed ones included: the target picker's
   Pair asks the host, which takes the token in a secure field of its own
   (the `pairing` op) and keeps it. The primitive is the trust boundary,
   not the compiler.
 - A stress mode that preempts at every poll livelocks: a Process preempted
   at a send is resumed at that send and preempted again. Every slice must
   execute at least one instruction; the stress flag lets the first poll of
   a slice through, and that configuration is its regression test.
 - A lock-free push is not a lock-free wakeup. Waking an idle worker that
   waits untimed needs the scheduler lock, or the signal can land between
   its check and its wait and be lost. The push stays lock-free; the wake
   takes the lock.
 - Incremental builds hid 82 unmarked unsafe constructs; the strict memory
   safety warnings appear only on a clean build. Clean-build before
   counting or claiming the unsafe surface.
 - A rule whose broken variant traps (register flush before a stop) cannot
   live in the suite; run it by hand and record the trap message in the
   module doc. Rules whose broken variants fail a verifier go in the suite
   as test switches (parked count, publish order, result register).
 - Verifiers at every stop (no parker returns while the stop works; workers
   and Process records name each other) cost nothing measurable and are
   what turns a broken-protocol test switch into a failing test.
 - Put the interpreter state at offset 0 of the worker, so the interpreter's
   state pointer is the worker pointer and the hot path pays no second load.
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
 - The young-collection model (docs/models/young-collection.md) found that
   a relaxed store followed by the barrier's seq_cst load of the remembered
   word can be overtaken by that load (C++ and ARMv8 both allow `str` then
   `ldar` to reorder), so a concurrent collector's clear-then-scan misses
   the store and nobody re-arms the holder. Every store that a barrier's
   load follows is seq_cst or has a seq_cst fence before the load; the
   experiment's array-copy primitive got this wrong. The same model showed
   the owner's new-half scan alone covers amendment 7 and the snoop is
   belt and braces, that the wake from a quiescent wait must store epoch 0
   like `enterVM`, and reproduced both the single-round loss under
   sequential consistency and the deferred-entry double free.
 - In a shared working tree never `git mv`: it stages the rename for every
   agent, and another agent's commit by name can carry it. Move with plain
   `mv` and add the new path when committing.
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
 - Timers in tests (pending-root delays) at 80 ms fired early under load
   relative to the test's own clock; 1.5 s is the floor for a timer a test
   waits on.
 - Device iteration is fast: about one second per launch over `devicectl`,
   with stdout streamed. Design device benchmarks as one kernel per launch
   so a crash costs one run and thermal state is logged per launch.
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
 - A test variant whose broken protocol is a data race by construction
   (a released worker running inside the next stop) is a ThreadSanitizer
   report, not a failing check. Skip only that variant under the sanitizer
   and keep it in every other build, as trapping variants are run by hand.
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
 - Every mutator load of a state word or a slot that a relocator may write
   concurrently is a relaxed atomic load, for ThreadSanitizer and for C++;
   on arm64 it is the same `ldr`. The compiler does not merge atomic
   loads, so a send and a return that read the method's state word five
   times cost 4 to 6 percent until they read it once.
 - A verifier at every pause can starve the program it verifies. An
   O(entries) relocation verifier at every host inspection stop kept the
   world stopped most of the time and the utility-QoS marker missed its
   bounds under load. Run a verifier at the pauses that follow the work it
   checks, and measure the verifier's own cost under load.
 - ThreadSanitizer does not intercept `vm_allocate` and `vm_deallocate`,
   so its shadow survives address reuse and two tests whose side tables
   happened to share an address were reported as a race. Reserve with
   `mmap` and `munmap`, which it intercepts.
 - Pins for good are not a test switch. Turning them off moved a running
   method's bytecodes; the block was freed by epoch and reused as to-space
   under the worker's pc. Only frame pins can be switched off in a test.
 - Block stamps alone do not keep an allocator out of a block being
   evacuated: a selected block with a tail is still in the pool. Selected
   blocks leave the pool at selection.
 - A concurrent pass that polls at every object makes one object of
   progress per stop under a stop storm (a host polling counters every
   0.5 ms under ThreadSanitizer left a cycle unfinished in 30 s). Poll
   every N objects or bytes, still only between objects.
 - The marker is a stopper too, and at utility QoS twelve default-QoS busy
   loops starved one final mark to 20 s. A QoS policy for a thread has to
   cover every role it plays, the stopper role included. Module 7 settled
   it: a stopper outside the worker table is raised to user-initiated for
   its stop and restored afterwards, counted as `stopperQoSRaises`.
 - For an A/B of two binaries, build both with
   `-align-all-nofallthru-blocks=5 -align-loops=32`: `storeheavy` was 6
   percent slower in plain builds and 0.3 percent in aligned ones, and a
   build with the check removed was within 0.5 percent of a build with it.
 - A stop request must wake every participant waiting inside the VM, on
   whatever condition it waits: an opener waiting for a wanted stop slept
   through the request and the stop waited for it forever (the suite hung
   once, the marker's final mark against two openers). Every wait inside
   the VM is a place a stop must reach; the stop request broadcasts, and
   a requester leaving `stwWanted` wakes the openers.
 - Any thread that reads entries between polls is an epoch participant,
   not only the mutators: the young collector reads other nurseries'
   holders, so collections and the relocator wait for its epoch word too.
 - A handshake protocol charges every participant a fee per round, so it
   wins where stops were long and loses where they were already short:
   under the storm the main thread stops 5 times less than stop-the-world,
   under `share` it stops more (195 against 139 ms per 10 s), because many
   cheap collections cost one 28 to 44 µs acknowledgement each. The
   acknowledgement on the main thread is the number to watch on device.
 - Tests that count work under ThreadSanitizer and load assert on what
   must have started, not on what completed: ten small random programs
   completed no marking cycle in a loaded sanitizer run and the tally
   failed; counting cycles started is the honest assertion.
 - An agent's background `until` loop waiting for a line in an output file
   outlives the agent when the line never comes, and the session counts
   the agent as still waiting. Waits in agent sessions are bounded or
   rely on the harness's own completion notice.
 - A bigger dispatch loop costs register allocation before it costs
   instructions: with the 50-case v1 switch, inline fast paths spilled the
   heap and table bases and the loop loaded `fp` and `hdr` as one vector
   pair and unpacked them at every dispatch (5 to 23 percent on every v0
   kernel). The remedy was the disassembly, not the instruction count:
   fast paths that need extra live values run out of line as one call from
   their own case, hot pointers are not neighbours in the register struct,
   and an empty frame's context word is an immediate so the return compares
   against a constant. The loop keeps one jump table.
 - A header-bit test in the store path costs about two cycles per store and
   shows only on a kernel that does nothing but store (`storeheavy` 1.07 on
   one worker, 1.10 on eight, parity with the bit out of the mask); the
   kernels that load as well do not see it. The read-only bit is that cost;
   ADR 0009's Built note raises it for the owner.
 - `just arc-check` depends on the toolchain: swift.org 6.4.2 hoists the
   jump table's address into a register (named by a section label) and
   inlined a Swift array append into `runRound`, so module 7's own commit
   failed the check on the toolchain the mini uses while passing Xcode's.
   The script reads both forms now and the append is out of line. Run the
   gates on the toolchain first on PATH and say which one in the doc.
 - Once immediates beyond SmallInteger exist, every "is this a reference"
   test is the full low-nibble pattern. Six insertion-barrier sites tested
   `raw & 1`; with one put back the VM dies with signal 11 under the random
   programs. Test the SmallInteger bit first (one `tbnz`), then the rest, so
   the common case stays one instruction.
 - A collector's compare-and-swap on a live header must expect a concurrent
   atomic bit flip from a mutator (the read-only primitive's `or`): keep the
   foreign bit, retry, and count any other change as the bug it is. The
   "mutators never set bits in a live header" rule is about non-atomic
   writes.
 - An image loader guards every slot read by the holder's size and kind
   before trusting it: the snapshot fuzzer flipped one bit, a well-known
   class's name became a Character, and the loader dereferenced it (signal
   11 in release). The runtime verifier is not the loader's trust boundary:
   it skips a deferred free's body on purpose (the body may be reused), so
   a snapshot with a deferred-free entry whose offset lay outside the heap
   passed it and the marker read the offset; the loader now refuses what a
   promote-all makes impossible (young and deferred-free entries). And a
   fuzz run can silently be the fallback driver: the libFuzzer build failed
   because swiftly refuses `TOOLCHAINS`, so 600 s of "fuzzing" was replay
   and mutation without coverage, and the first coverage-guided run found
   the second crash in 3.8 million inputs. Read the "libFuzzer build: ok"
   line before counting a fuzz gate.
 - A loader checks every structural invariant the collector relies on, not
   only the ones the snapshot writer could get wrong: the snapshot fuzzer's
   third crash named a nil object no root held, the collection after
   loading swept it while the memory still named it, and the same input
   crashes the commit module 8b started from. The fuzzer finds old bugs
   with new seeds; each is a loader refusal and a regression fixture.
 - A fuzz target is also a leak test. The bootstrap compiler's Scope held
   its Variables and each Variable its Scope, every compilation leaked, and
   the syntax fuzzer ran out of memory after 4.5 minutes. A tree of scopes
   has one owning direction (`unowned` back references) and a test that a
   compilation frees them.
 - A gate that counts warnings hides errors: `just ios-check` lacked
   `-package-name`, every file failed to typecheck, and a check that grepped
   for warnings read it as clean. A gate reads the exit status and the
   error count first.
 - An image's size follows the entry table's high-water mark, not the live
   objects: `Smalltalk at:` rebuilt the list of all classes once per
   recorded source, the garbage left the table's peak near 1.25 million
   entries, and the snapshot wrote them all (16 bytes each, after a
   collection) as a 20 MB image of 2.5 MB of objects. A build step that
   makes much garbage runs with a nursery or collects first; 8c's image
   saving inherits the fact.
 - Placement decides single A/Bs even with the alignment flags: one plain
   aligned link of module 8b was 12 to 36 percent slower on every kernel
   with `interpret` identical instruction for instruction, while
   `-enable-testing` aligned builds of the same commits ran at parity.
   Before attributing a slowdown to code, diff the disassembly of the hot
   functions; if it is identical, the number is the linker's.
 - A stop is not a resume point. Module 8a's install stop parks workers
   wherever they are (inside an allocation's stop, a young collection's
   wait, a primitive's own stop), and no register set of a Process parked
   there can be resumed later. The save first holds the scheduler so every
   running Process leaves its worker at a poll, where module 3's preemption
   already makes its registers exact, and only then stops. A new way of
   quiescing the VM is a new protocol: `docs/models/save-hold.md`.
 - A test that asserts parallelism happened (four scavengers, a stop that
   lands while workers run) fails on a loaded machine unless it runs long
   enough to see it. Make the work longer or repeat the round; never weaken
   the assertion to pass when the parallelism did not occur.
 - An operand that fits one byte is checked where it is encoded: the
   assembler trapped on a keyword send of more than 255 arguments, a bug as
   old as the bootstrap compiler that the syntax fuzzer found only in 8c's
   gate run. Every count a bytecode encodes has a refusal and a test at
   its limit.
 - Inlining moves ARC: when the poll's snapshot trigger was inlined into
   `pollSlow`, the arrays it built were retained on the poll path and `just
   arc-check` caught it. Anything that allocates Swift objects stays out of
   line from the paths the check covers.
 - A check runs in the mode the product builds in. `just ios-check`
   typechecked in Swift 5 mode and never saw that Swift 6 mode flags
   `mach_task_self_` as an unsafe global, which Xcode's iOS build of the
   package did; the recipe now passes the package's language mode. Second
   time this gate hid something (8b: `-package-name`); a gate's command
   line is compared with the real build's before it is trusted.
 - A budget renewed by frames starves when no frames come. The shell's
   frame account renewed on the display link, so with no link running
   (headless modes, an occluded window) normal-priority main Processes
   waited forever; it renews by the clock and a turn that left work
   schedules the next. Any allowance tied to an external tick needs a
   clock fallback.
 - Scripted UI measurements need the display awake and the app's launch
   unprompted: an asleep display delivers no frames, and after a crash
   AppKit's "reopen windows" alert held every scripted launch. The macOS
   shell holds a display-sleep assertion while it measures and sets
   `ApplePersistenceIgnoreState`.
 - A fallback the design promised is checked for every mode that can hit
   it. Module 4's precondition says a provisioning failure is counted and
   reported; the stop-the-world oracle's promotion reserve runs out on the
   ring scenario at 600 MiB and the VM traps instead (open, module 9a).
 - A table that is one object has a hard capacity (one block, 4095 slots,
   until module 10's large-object space). 8b's sources table was one IdentityDictionary whose
   Array could not pass 4095 slots; at 1550 methods it died in an
   unhandled error and the build went on with 14 sources missing, because
   the build read only VM errors. Tables that grow with the kernel are
   split (per class), and a Process that ends without an answer fails the
   step that ran it.
 - Recursion over untrusted input is bounded against the smallest stack it
   runs on. A binary chain of thousands of sends overflowed the Swift
   stack in code generation (ASan, `just fuzz syntax`); the parser holds
   chains to the nesting limit. The limit is still deep enough to
   overflow a 512 KB thread in a debug build at about 100 (open, 8d).
 - A refusal is a value, not a trap, at a boundary that takes Smalltalk's
   input: the make primitive answers the verifier's reason as a String
   the kernel turns into a CompileError. Skipping the verifier there made
   a mutated method run and trap in the object memory; the seeded
   mutation test and the make-and-run fuzz mode exist to catch that.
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
 - A recursion limit is set from a measurement on the smallest stack the
   code runs on, per construct, in a debug build: blocks cost 9.5 KB per
   level there, so 256 levels needed 2.4 MB and a 512 KB test thread died
   at about 100. Chains became loops; the rest is bounded at 32.
 - An invariant the loader checks on load binds every live change. The
   loader requires every method to fit its class and every class index to
   name a class, so a reshape forwards the old methods to their recompiled
   versions (closures follow) and a removal keeps the class object as
   `AnObsoleteFoo`; an image saved after either still loads. Read the
   loader's rules before designing a change the image must survive.
 - A sentinel in a field is a state every reader must handle. A Process on
   its first slice has a saved pc of -1, and the interrupt delivery that
   stepping relies on refused it; found by 9b's gate run, not by its
   tests, because every test stepped a Process that had already run.
 - A hook that resets everything it finds races with everything built
   before it. The saver's resume hook detached every view wrapper,
   including the ones a 9a test built before the hook ran; the test only
   failed under 9b's heavier gate load. A test that builds after a resume
   waits for the resume to have happened (`Smalltalk resumeCount`).
 - Keep a slow feature off the fast path by deciding it where the slow
   path already is. Stepping is decided in `pollSlow` for the stepped
   Process only, as an interrupt it runs when next resumed; `interpret`
   stayed identical instruction for instruction, which `just arc-check`
   and the disassembly diff showed, not the bench alone (fib moved 1.2%
   from link placement).
 - When a tool writes files a person also edits, the tool's output is the
   canonical form and a test asserts byte identity. 8e's image writes
   `kernel/` out byte for byte as it was read; the rewrite to that form was
   its own commit, checked method for method on both builds, so a round
   trip has no normalizing step that can drift.
 - A gate that finishes ten times faster than it used to has changed; find
   out what it skipped before counting it. 8e's clean build took 10 s from
   an empty scratch path (a toolchain compilation cache), so the full
   strict-memory-safety typecheck of `just ios-check` carried the
   0-warnings check that run.
 - A test that routes around a trap with a configuration switch is hiding
   a bug. 8e's tests turned the nursery off so a host save would pass the
   verifier; the VM's end left young objects nowhere and cached entries in
   no free list. The follow-up made `destroy` leave the image whole and
   the switch went. When a test needs a special configuration, the reason
   is written beside it, and "otherwise it traps" is a bug report.
 - Closing one escape, look beside it for the same shape. The read
   primitive followed a link in the last path component; the write's
   temporary file, opened with `O_TRUNC` next to it, followed one too.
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
 - A path never exercised is a path never tested, even when its code
   is tested. 9d's remote session was measured Mac to Mac on the Mac's
   own address, so neither macOS Local Network privacy (every LAN host
   "No route to host" for the session's process tree) nor the two script
   bugs in the phone's path (a token copied onto a directory, the first
   address in the phone's list being the USB link's) showed until the
   first device run. A row that stands in for the device is a row that
   does not test the device's path; say so in the doc and run the real
   one as soon as the owner's part is done.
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
 - A measurement on an idle machine is not the easy case. Typing missed
   up to 170 frames of 1258 idle and 1 to 18 under the storm load, with
   the VM's longest turn 13 to 15 ms either way; the misses are not the
   VM's and are not explained yet. Measure idle and loaded both, and do
   not take the loaded number as the worst.
 - A secret's rule covers the whole path, including the convenient one.
   9c kept tokens in the host and then let the target picker take a typed
   one through a Smalltalk String; the owner closed it in 9d with a
   secure field the host owns, so pairing a phone is reading its screen
   and typing into the host, and no method can ever see a token.
 - A descriptor closed twice closes someone else's. 9b's client could
   close its socket again from `deinit`; by then the number belonged to a
   Bonjour resolver, which lost its socket under 9d's tests. Close once,
   mark it closed, and assert in the tests that a closed thing is closed
   exactly once.
 - A gate that waits on a prompt is a blocked gate, not a slow one.
   `codesign` sat at 0 percent CPU for minutes inside the device build
   three times; the agent reported it and measured Mac to Mac instead of
   answering a keychain prompt it was not allowed to touch. Report what
   blocks and what was done without it.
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
 - A primitive checks its bounds one by one before any arithmetic on its
   arguments; `stop - start + 1` trapped on minVal and maxVal. Every
   primitive that takes an integer is called with minVal, maxVal, -1, 0
   and count + 1 by one seeded test (`ExtremeIntegerTests`), and a new
   primitive is added to it.
 - A log nothing trims is a leak in an app that runs for days, and an
   append under a mutex is an allocation under it. Logs are `RecordRing`s
   with running totals; reports take sums from the totals, percentiles
   from the records kept, and say how many were dropped.
 - An outside review is a verification layer of its own. The gates, the
   models and the fuzzers had all passed the code in which pull request 1
   found three bugs a program can hit; it read for paths that lacked what
   their neighbours had, which no test of ours was looking for. A pull
   request diffs from the merge base, so a review of existing files needs
   a base branch without them and a head that is the base plus the files.
 - Xcode builds every Swift package in its Debug configuration `-Onone`
   with `DEBUG`, whatever the app's settings say, so a development app got
   a checked, unoptimized VM (fib did not finish in two minutes). Only a
   package trait reaches a dependency's build, and only a package can set
   one: a generated app has a local `KajoPin` package that enables
   `KajoAppBuild`. Xcode's index-while-building refuses whole-module
   flags, so the Debug VM is still 2.6 to 4.0 times slower than Release.
   A product's build mode is decided by whoever builds it; read the
   compile line (`just new-check` does).
 - Xcode links a package product in every configuration, and dead
   stripping does not remove an unreferenced Swift module (1224 `KajoDev`
   symbols stayed in a Release binary). "Not in the release build" is a
   property of the linked binary, checked on it by symbol, string and
   import (`just new-check`), never inferred from the source's `#if`.
 - An `unowned` reference is a lifetime claim every asynchronous path must
   keep. 9a's runtime scheduled its follow-up turn holding itself strongly
   while its platform was `unowned`; the shells' hosts live for the
   process, so the trap waited for 11a's short-lived test hosts under
   ThreadSanitizer. Work scheduled for later holds its owner weakly.
 - A measurement launch of a Mac app behind other windows is napped
   (333 frames missed in one window). Measurement modes hold an activity
   against App Nap as well as the display-sleep assertion.
 - A thermal state is a label, not a clock. The iPad's performance
   cluster fell from 2.3 to 1.3 GHz under sustained load while the state
   read "fair", and its one-thread clock never fell at "serious". Log each
   thread's clock and IPC (cycles and instructions per CPU second from
   the per-thread counters) beside the thermal state.
 - Event latency on the main thread follows its busy fraction: an event
   that falls due inside a turn waits for the rest of it. Past half busy
   the median is a waiting event; report the busy fraction with every
   latency percentile.
 - An energy counter is checked against a known workload on each chip
   before two devices are compared (`mode=spin`: N threads for a fixed
   CPU time). The A12X reports less per cycle on a performance core than
   on its own efficiency core; that is a coefficient, not a measurement.
 - Over Wi-Fi the first request after an idle gap of a quarter second or
   more costs about a beacon interval (100 ms) on both devices: the radio
   dozes. A latency maximum over Wi-Fi is read beside the target's own
   time for the same request id (`requests-<tag>.txt`,
   `scripts/link-probe.sh`), or it says nothing about the target.
 - A hand-back answers the question asked; the rows may hold another
   answer. The investigation's storm rows missed frames in 14 of 49
   launches and its report, about latency, did not say so; reading the
   raw rows for the bar's own columns (frames missed, fallbacks) found
   that every miss was a counted fallback. After any device run, tabulate
   the bar's columns over every row, whatever the run was for.
 - A fallback counter names the symptom; a fallback record names the
   cause. Module 5 counted the devices' fallbacks for two days as "old
   space" ones; the record (what ran out, the cycle's phase, the sweep's
   progress, the marker's QoS) showed the storm ran out of entries the
   lazy sweep had already freed but not yet applied, with the marker
   starved at utility on efficiency cores. Every counted fallback carries
   its record from the start.
 - A QoS policy decided once per cycle cannot answer a resource that
   empties mid-cycle. The marker's raise was decided at the initial mark
   from old space alone; the entry table emptied while it swept. A policy
   is re-decided at every young collection while a cycle runs and watches
   every resource a fallback can exhaust, the same list as the trigger's.
 - A starved thread cannot raise itself. The policy asked the marker to
   rise, but at utility on a saturated phone it never reached the poll
   where it reads the request; the allocation that needs the cycle raises
   the marker from its own thread and waits a bounded time, outside every
   stop, with its object a pending root.
 - Deciding a policy at every allocation of one kind oversteers: deciding
   the marker's QoS at every large allocation raised it for 747 of 749
   cycles on the iPad and stopped the main thread 60 percent longer.
   Decide at the collector's own points (young collections, the initial
   mark) and raise only for a cycle something is waiting on.
 - A sentinel in the count field is free only when the field is never
   more than the truth: an index below the sentinel is in bounds either
   way, so the hot check `i < count` stays and only its failure path asks.
   A count in words would have cost three instructions on every byte
   bounds check, small objects included; measure the candidate on the
   header layout before writing the readers.
 - "Cheaper" is per direction. Pieces won for the replies the image
   writes (half the old-space bytes) and one String for the lines the
   image reads (18 percent faster round trips); a transport measured in
   one direction would have picked wrong for the other.
 - A fuzz seed larger than libFuzzer's default `max_len` (1 MiB) runs
   truncated and is refused at once, so a 16.8 MB seed buys no coverage;
   check each seed's size against the target's `max_len` when adding it.
 - A setting that decides whether an image stops for a debugger lives in
   the host, never in the image: a value held in the image is saved with
   it and read by the next host, so a batch host would inherit a
   development app's choice. The host sets it before the image resumes
   and serving turns it on; the kernel reads it through a primitive that
   a release image answers false.
 - Standing stops reach a new client in the answer to its own open, not
   as replayed events: the answer is the one line that reaches exactly
   that client and cannot race with a stop that happens meanwhile.
 - Two Transcript sends per line (`show:` then `cr`) interleave under
   concurrent Processes; a line is one send (`showLine:`).
 - A wait for a report that runs on a global queue is a wait for the
   queue's thread, not a bound: 9d's 10 s wait for the listener's
   pause-ended report ran out under twelve busy loops without the
   sanitizer (10b's first gate run). A wait for something that must come
   is long everywhere (120 s), with the assertion unchanged.
 - A stop's duration is measured from its request, and whatever a stopper
   waits for before requesting is a field of its own. Module 3's
   StopRecord counted the wait for open young collections, with the world
   running, as time to safepoint; two days of device rows said the final
   mark took 7 to 20 ms when its stop took 0.5, and the brief that
   followed named the wrong phase. Instrument first, then brief.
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
 - A constant wait is found by a trace, not by its suspects. The brief
   named the Local Network permission, Bonjour and the token store for
   the Debug sample's 35 s to its first frame; a per-step launch trace
   put all 35.0 s in `ProcessInfo.hostName` on the main thread (a name
   lookup iOS never answers, result "localhost"). Nothing in a launch
   waits on a name or the network before the window, and the
   development half starts after the first frame with a clock bound.
 - A script that talks to a relaunched process re-reads its address
   each time. The round trip's fallback kept the first launch's port,
   the rebuilt app listened on a new one, and `starts_with_change=0`
   was the script connecting to nothing; a step that gets no answer is
   a `FAILED` line, never a measured zero.
 - Bound an optimization with a cheating build before building it. A
   build that trusted the method cache line without comparing class and
   selector put the ceiling of a per-site inline cache at 2 percent, and
   removing the poll countdown put its ceiling at 1.1; neither was built.
   The leaner activation had no such bound, was built two ways in four
   register layouts, and lost on `arith` and `ivars` to spilled `true`
   and `false`. The time was in dispatches, not in the send's lookups:
   fusing pairs cut dispatches to 0.62 to 0.84 and cycles per send to
   0.61 to 0.82.
 - A fused instruction replaces only the first opcode byte. Operands,
   offsets, jump targets, the pc-to-source map, saved pcs and stepping
   stay those of the plain code, a fast path that does not apply runs
   the first part alone and dispatches the intact second, and the
   verifier's one new rule (the second part follows, plain) is what
   keeps a `push_int` operand from being read as a temp index (the
   hand-run broken variant answered 47 for 9). Every tool that compares
   bytecodes compares the plain form (primitive 166).
 - A faster mutator is a heavier load on every provisioning rule. The
   Mac's ring under the stop-the-world young mode fell back 26 to 32
   times a run against 20 to 28 with the interpreter 20 to 40 percent
   faster, every one a soft limit crossed with no cycle running; a
   trigger tuned on one interpreter speed is re-measured after a speed
   change, in the mode that falls back first.
 - A summary that classifies a field lists the field's every value first.
   `ok=-1` on a golden row means no checksum is published at that worker
   count; `--bar` read everything but `ok=1` as a failed checksum and the
   first weekly run's Mac matrix failed on 24 rows that were fine. Each
   value a writer can emit is named by the reader, and the ones it does
   not know are counted as unknown, never folded into pass or fail.
 - A pin is what the build system can resolve, not what the design
   drew. SwiftPM refuses an absolute `binaryTarget` path, and a thin
   package with any Swift source is compiled for every architecture of
   an Any Mac Release build, which arm64-only frameworks cannot serve;
   so a generated project names the checkout's package of binary targets
   directly and no Swift is compiled from any package. Try the pin's
   shape in both configurations before the generator writes it.
 - A Bonjour name can outlive the process it named: two of three phone
   round trips resolved the rebuilt app's name to the previous launch's
   port. A script that talks to a relaunched process has the address
   from the launch's own console as its fallback, and the by-name step
   says which path answered.
 - A frame gap with no stop, no long turn and a free main thread may be
   the display's. The first idle row's 272 to 595 missed frames (five
   matrices, 2026-11-07 to 09) were the Mac mini's display turned off by
   powerd inside the window: the golden launches before it woke the
   display without holding it, so with the user idle powerd asked for an
   off at every exit, and one landed in the first scenario window though
   that launch held a display assertion from its link's start. Every
   measurement launch holds `PreventUserIdleDisplaySleep` from `main`;
   read `pmset -g log` beside any gap no stop explains, and the gap
   records (`gaps100`, `gap_max_at_ms`, `trace gap`) say where it sat.
   The matrix's warm-up launch is not a row.
 - A counter read when the program ends counts the cycles the collector
   finished, not the ones the program caused. The relocation round under
   the sanitizer and twelve loops ended with its second cycle planned at
   its initial mark but not at its final mark, the starved marker's pass
   at 0.14 s of CPU in 4.2 s, and the round read one selecting cycle. A
   test that counts a concurrent collector's work waits for the collector
   to go idle after the program ends (a long bound, not reaching idle a
   failure), and prints where the collector stood at the program's end
   so the next failure says which case it was.
 - A benchmark's gap is split before it is attacked. The collections
   program read as "the library is 3.9 times slower"; its four parts,
   each with sends per element and a ratio net of start-up, showed one
   part at 15 times (the stream, eight sends per character), one whose
   time was mostly Integer printing, and two at the interpreter's own
   ratio with nothing for the kernel to do. The two library fixes took
   the whole from 3.9 to 2.8 times; the guessed cheap wins (String hash
   and equality, `do:` loops, growth by doubling) were already there.
 - A brief's premise is measured before it is built. The sweep-stop brief
   asked for headroom because "the sweep is slower than consumption";
   the records showed the sweep three to four times faster than the
   allocators and the cycle simply started too late, and the ring's
   cascade was not the trigger at all but a fallback whose mark-sweep
   left old space at the limit and suppressed the next cycle. Both fixes
   came from the record, not the brief; a module's part 1 is always the
   instrumentation, and parts 2 to 4 are decided from what it printed.
 - A concurrent pass that runs ahead of another is cut off before a
   stop finishes the second one's work early: the relocator moves only
   snapshot entries, so a sweep applied ahead of an unfinished pass
   could evacuate a block with a live body still in it. When a stop
   publishes a pass's partial result, list every other pass that reads
   the same state and end or exclude each one first.
 - A primitive that clears a protection bit checks every reason the bit
   was set. Primitive 93 refused the sealed classes' instances and so let
   a program make a verified method's bytecodes writable: read-only was
   set by the make primitive, by the loader and by `beReadOnly`, and only
   one of the three was asked. What the VM makes read-only it also pins
   for good, and the clear refuses the pin.
 - A loop that polls re-reads everything it holds of the heap after the
   poll: the object's body, and its length too. `zeroLongBytes` kept a
   length across a park in which a walk primitive handed the half-built
   object to a program that could `become:` it. And an object still being
   built is hidden from every heap walk by one mechanism (the building
   mark on its pending root), not by each walk remembering.
 - A report made under a lock is called by the caller after its unlock,
   never sent to a global queue: under the sanitizer and twelve loops no
   thread of the queue ran the block in 120 s, and the earlier answer
   to the same test, a longer wait, had only moved the bound. When a wait
   for something that must come runs out twice, remove the queue, not
   the bound.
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
 - A whole-tree review by readers with one area each finds what the
   gates cannot: 42 findings in code every gate had passed, the worst a
   primitive that undid the verifier's guarantee. Each reviewer was told
   to read for the invariant its neighbours keep and to name the path;
   the fixes' tests were then run on the starting commit, and the ones
   that passed there were said to pass.
 - A changed gate script is run once on its own before the gate run.
   `device-rows.sh` assigned to `status`, which zsh keeps read-only, and
   died in the fourth hour of a `just check`; the script's own test had
   not run the changed lines. The same for a variable's name in any
   script a gate sources: `status`, `path` and `argv` are zsh's.
 - Two implementations of one rule are compared on inputs written for
   the rule's edges, not only on the inputs that exist. The compilers
   agreed on every method of the image for six modules; a corpus at
   and past each limit and a fuzz mode that runs both found four
   disagreements in a day, one of them the reference's own bug (the
   assembler took 257 temps the heap verifier refuses). When they
   disagree, ask which one the trust boundary agrees with.
 - A signal queued for another thread holds what it will signal. The
   bridge's post read the Semaphore under its lock and signalled after
   it with no root; a re-registration between the two could free the
   Semaphore and the drain signal whatever took its entry, an excess
   signal that on a Mutex's Semaphore breaks mutual exclusion. The
   root is taken where the object is still known to be held and the
   drain releases it.
 - A net is built under every way a request can end, not under each
   cause as it is found: an `ensure:` block for what unwinds and a
   reaper for what does not (a VMError ends a Process without
   unwinding). The reaper exists only while requests pend, so the
   idle image still has no timed wait.
 - A place the host writes is decided by the host, as a secret is kept by
   it. The image passed its client's project directory to `connect`, so
   any method in a development image could have the host write class
   files anywhere the user can; the host now keeps a directory per
   target, set by host code or chosen in the host's own panel, and the
   image may only ask which it is. When an operation of a boundary takes
   a path, a name or an address from the less trusted side, ask whose
   decision it is before validating the value.
 - A hand-back's number with no baseline gets one before it is recorded.
   "58 frames of 273 missed, nothing here touches the frame path" was
   true and proved nothing; five interleaved launches of the starting
   commit's shell missed 43 to 48 and the head's 43 to 57, which is the
   sentence the doc now has.
 - A poll at a send is not a resume point. The native engine's first poll
   handed the interpreter the pc after the send with the send's operands
   still on the stack ("doesNotUnderstand #+ (receiver Adder)", found by
   `--stress stop`). Registers that belong to an instruction in progress
   are continued by the engine that holds them; only a bytecode pc with
   its traced depth is handed to the other engine.
 - A second engine is a faster mutator on every provisioning rule at once.
   Native code at 3 to 10 times the interpreter took the oracle ring row
   from 8 to 9 soft-limit fallbacks a launch to 16 to 17 on the Mac and
   gave the iPhone's row its first. Every matrix runs in both engines, and
   the row that falls back first is read first.
 - Generated code is compiled in pieces and its size is a bar item. One
   47 MB C file took 293 s and 7.9 GB at `-O1`; the same code in files of
   150 groups 14 to 28 s on ten cores at `-O2`. Straight-line code per
   method came to 13 to 27 MB of text per image against a 2 MB app binary;
   measure a generator's output on the largest image, not on the kernels.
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
 - Swift's `case a, b, c where cond` applies the condition to `c` only. A
   "without" build inlined two of three cases and the step read as no
   difference. Write the condition on each pattern, and check that an A/B
   switch switches before believing a null result.
 - A switch nobody ran is a switch nobody tested. The hand-back listed the
   generator's fuzz mode (`KAJO_FUZZ_AOT=1`) as built and no file recorded
   a run of it; the main session ran it. A hand-back quotes one run of
   every switch and mode the module adds.
 - Tests of a new engine cannot fail on the starting commit, which has no
   engine. Their evidence is the broken variants (the send count left out,
   no flush at a poll, fp kept across a stack growth run by hand), each
   failing a named check or trapping with a recorded message.
 - A first measurement at a new worker count measures everything, not the
   module that made it: `collections` had never run at 8 workers and takes
   7 times its 1-worker time in both engines. The run line's own counters
   named the cause in one reading (200 000 stops, one per new Symbol,
   each 86 µs to reach a safepoint at 8 workers against 0.7 at 1). Record
   it as found, hand it on, and keep it out of the module's own ratios.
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
 - A before and after on a device is run in both orders. The first pair
   ran the module's shell second, hotter, and it missed more frames; the
   second pair, the other way round, did not. The thermal state on each
   line said which block was hot but not what the block would have done
   cool.
 - A hand-back's explanation is checked against the row's scenario. A
   141 ms wait for a safepoint in the ring was put down to the large
   fill that does not poll; the ring makes no large object. And a
   correction is checked as the claim was: the main session then wrote,
   and pushed in three files, that `gc_scavSlowest` is the scavenger
   that copied longest and that the row named no last parker. It is the
   last parker of the longest scavenge stop and the row said 7, the
   marker. Read the line of code that prints a field before saying what
   it measures. What a record holds (`slowest`, `slowestVia`) is printed
   where the rows are read, for every stop kind and by name.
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
 - The toolchains differ on which Darwin calls are unsafe
   (`pthread_from_mach_thread_np`: Xcode's and the iOS SDK yes, swift.org
   6.4.2's macOS overlay no), the third gate run lost to this. A line
   that adds a Darwin call under strict memory safety is typechecked
   with `just ios-check` and `just apps` before the long run, and is
   written so that the `unsafe` is needed in each (another unsafe
   operand in the same expression).
 - Work files live outside the session's temporary directory. A restart
   of the session emptied its scratchpad under `/private/tmp` mid-module:
   the running agent's measurements and every earlier module's gate
   outputs, the baselines later modules compare against, were gone.
   Prompts, record scripts, gate outputs and baselines go in
   `~/kajo-scratch/<module>/`, and an agent commits its doc as it goes.
 - Tests run side by side share the process's queues. Five kernel-test
   VMs in the suite starved the timers another test's client waits on
   (`DispatchQueue.global().asyncAfter`), and a reconnect test failed 6
   times in 8; the first answer, a longer wait, was reverted. The number
   of parts was set by failures counted at each (five, three, two), and
   what limits it is written down as the next thing to fix.
 - A slowdown proportional to CPU cannot sit under a wall-clock bound. A
   marker made 16 times slower in CPU terms took 3 s alone and 45 s in a
   loaded suite, and the bound was won or lost by where a cycle happened
   to stand. A test slows the collector until the thing it tests has
   happened (the workers stalled, the request made) and then lets it run;
   what remains waits on the collector's own progress and fails only on a
   long quiet stretch, printing where it stood.
 - A QoS override is worth what the process's ceiling lets it be. A
   command-line process on macOS runs user-initiated and user-interactive
   threads at priority 31, the priority of default-QoS busy loops; an
   app's user-initiated is 37. A raise that keeps the marker ahead of
   load in the shells does nothing in a test process or a headless host.
   Probe the priority a thread actually got before reasoning from its QoS.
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
 - The toolchain first on PATH is every compiler the gates call, not only
   `swift`. Homebrew's LLVM ahead of swiftly's made the native gates
   compile with one clang and fail at link; a gate run records its PATH
   (`env.txt`) and a script that calls `clang` says which one it found.
 - What is made before a lock is made by every loser of it. The brief's
   order made the Symbol and then took the table's lock; eight workers
   interning the same bytes in step made 137 000 Symbols a run for
   nothing, each an old allocation, and the native run read 1.63 times
   its 1-worker time against 1.35 with the lock first. Under a lock that
   decides a winner, do the lookup again first and make the object only
   when it will be published.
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
 - An index pays for itself only past a size. Buckets for every literal
   frame made the common small method 17 percent slower to compile; the
   frame is searched whole up to 32 literals and indexed past that.
   Measure the small case of anything built for the large one.
 - A size lever is priced in speed before it is named the answer. The
   machine outliner halved the native module and halved its speed, and
   it hid inside `-Oz`; `-Oz` without it saved 13 percent. Measure a
   flag's parts apart, and state the rule that will choose before the
   numbers are read (`part1/rule.txt` carries its time).
 - A last resort in the brief can be the cheapest lever in the table.
   Compiling only loops and what they send cost the kernels 0.3 percent
   and took 62 percent of the code; sharing tails and folding at link,
   which the brief ranked above it, found nothing. Bound every lever,
   the unloved ones too.
 - A build phase's product is declared as its output and a change in it
   forces the link. The first native library was built and then not
   linked again when it changed; a generated project's shape is tried
   with a second, changed build as well as a clean one.
 - A starting position that says "it may be enough" is opened before
   the measurement is planned around it. The brief had `kajo-frames=` as
   perhaps enough for a Release app to report frames; it lived in the
   Debug-only half, a Release build printed nothing, and part 1 had to add
   code before it could measure. What a brief's part 1 needs from the
   product is checked for existence when the brief is written.
 - A device comparison of two engines is read with each block's thermal
   state before its verdict. Four matrices in a row put every iPhone row
   at "serious", where the interpreted ring missed 137 frames against 10
   on the cool phone the same morning, and the one iPad block still partly
   at "fair" was the one that missed nothing. Both orders do not help when
   the device never cools between blocks: wait for nominal between
   blocks, or interleave the rows.
 - A broken variant tests the checker as well as the product. Run with a
   project that has no module, `new-check` failed as it should and also
   left two stray files in the directory it ran from, a fault the passing
   runs never reach. Look at what a failing run leaves behind.
 - A test known to be thin is named in the next agent's prompt. The weekly
   run failed three gates on two interning tests an hour before a build
   agent started on the same commit; told so, the agent could have read a
   failure of those lines for what it was. They passed, one at round 33 of
   40.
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
 - A row that is meant to show a cost is checked to reach the cost. The
   brief took the matrix's `local` rows as the price of the main worker's
   own collections; the only rows that fill the main worker's nursery (the
   events and hog rows, one or two flips a launch) ran `offload` only, so
   no row of the removed mode had collected on the main thread since
   module 7. A counter of the thing itself (collections on the main
   thread, flips) in every row is what showed it.
 - When a configuration goes, each switch of the model is checked to still
   change something. `mainOpensWhileWanted` had only ever been exercised by
   the configuration that was removed; on and off gave equal state counts
   and every test passed. A switch whose two settings explore the same
   states is not tested; the model's tests now compare the two counts.
 - A list and its change event are two publications; a test that waited for
   the first reads the second with a wait of its own. The Bonjour browser
   updates its list and then posts the event, and the test's second check
   lost that gap once under the sanitizer and twelve loops.
 - A question to the owner is checked against the rows as a claim is. The
   main session asked for a scenario "that fills the main worker's
   nursery" and named the storm with 1000 events; that row was in the
   matrix already, flipping once or twice a launch, and the module's doc
   said so. The owner answered a question whose example was a no-op.
   Before a question leaves, read the rows for the thing it says is
   missing.
 - A load's default is measured for what it leaves of the turn before a row
   is built on it. The shells' frame load (`mainwork=60000`) was sized on
   the Mac; on the devices it fills the 3 ms turn and up to every frame
   turn is preempted under the storm, which no column of the bar showed.
   Preempted turns over turns is read beside every main-thread number.
 - Before a row is built to reach a cost, bound whether it can. A wait for
   the collector needs a half filled faster than a collection runs; the
   fill takes 86 ms at the most the main turn's bound allows and the
   slowest collection took 29. Two numbers the events rows already had
   would have said the row would read 0; it was still worth building as
   the row that will show the day this stops being true.
 - A file's time is proof of order only until the file is edited. The
   rule's file was corrected after the device rows and its mtime moved
   past them. A rule written before the numbers is committed, or copied
   with its time, before the numbers are run.
 - A rule's clause is no tighter than the measurement's own spread. "No
   kernel slower by more than 1 percent at 1 or 8 workers" could not be met
   at 8 workers by any build: one side's five runs of `floats` spanned
   0.969 to 1.175 in cycles. Measure the base against itself first, and
   write the rule's bounds from that spread.
 - Twenty-four instructions in the dispatch loop are enough to move its
   registers. Fused sends that jumped into the one existing send spilled
   `true` and a base register; a path that is shared is not a path that is
   free. Read the spills in the disassembly for every case added, the
   small ones too.
 - A syntax change is checked against every reader of source, not only
   the compilers. Both Tonel readers end a method's pattern at the first
   `[`; a type such as `Array[E]` in a pattern would have cut every typed
   method there, and the optional-types experiment found it by scanning,
   before any parser was written.
 - What a release image must not hold is decided by where it is stored,
   before the feature is built. Types as pragmas would be literals in every
   method of every image and types as class metadata would ship with the
   class; kept as source text and built into tables only where the checker
   is loaded, a release image holds none.
 - A method no test runs and nothing sends is unverified however long it
   has been there. `BlockClosure>>ifError:` raised a second error inside
   its own handler from the day it was written; a type checker over the
   image was the first thing to read it.
 - A flag is not a strip. `kajo build-image --release` and `kajo seal`
   only set the image header's flag: a release image keeps every class
   comment and every method source, byte for byte the size of the plain
   one. Types 1's brief put class-level types "beside the comment, which a
   release image drops"; what a release image holds is read with `grep` on
   its bytes and its size, never from the flag's name.
 - A count from a script is checked on three rows by hand before a brief
   quotes it. `features.py` cut each line at its first `^`, which can sit
   inside a block type, and the brief's 15 overloaded selectors were 6.
 - A new slow kernel test moves other tests to other parts and so changes
   what runs before them. A test that reads image-wide state (the next
   free class index) failed 2 of 2 after a neighbour that removes classes;
   such a test puts the state where it needs it first (a collection here).
 - A signature needs a method to be written on. 45 of the slice's 622
   restated an inherited method in a subclass and could not move inline;
   when data moves from a side file into source, count first what has no
   place there.
 - A timer handed to a queue holds what it will signal for as long as
   the queue does. `startDelay` gives `asyncAfter` a `VMRef` that nothing
   cancels; a test VM that ended with a 600 s Delay pending was signalled
   after its end (SEGV in the sanitizer gate, Types 2). Since the Delay
   fix (075d2a4) the timer holds the VM's life cell and a late one does
   nothing; a bounded wait in a service is still a reason to ask what
   the bound leaves behind.
 - A test of a use after free makes the freed memory hostile. A VM ended
   with a Delay pending passed under ThreadSanitizer when nothing reused
   its state; the reproducing test overwrites 4096 allocations of the
   state's size with 0xA5, and then fails 3 of 3 with the first crash's
   own frames.
 - Cancelling a timer does not stop a handler that has begun, so a
   lifetime is decided under a lock in a cell that outlives the object
   (`VMLife`), never by cancelling. And why a neighbouring path is safe
   is read in the code: the brief had the bridge's `ref` cleared at
   close; it never is, and the bridge was safe by another line.
 - A wait is checked for who can make its condition true.
   `ShellVM.close` waits for the pending-root count to fall after
   `shutdown`, when no worker drains any more; it has waited its whole
   3 s and leaked the VM at every close with a Delay pending.
 - An operation that can fail quietly answers what it did. `close`
   returned nothing, so 33 of the suite's 61 closes leaked a VM and an
   image for months and every test passed; with a report the leak is one
   `#expect`. And a brief's "several" is counted in part 1: the cause of
   most leaks was a 100 ms reaper Delay nobody had suspected.
 - A rule every member of a type must keep is kept by a test that reads
   the source: `ShellVM`'s table test names a public member that neither
   checks the closed flag nor is exempt with a reason, and a checked one
   whose check was removed. A list in a doc is right on the day it is
   written; the brief's own list had four members wrong.
 - A hand-run that must crash under ThreadSanitizer is run with
   `TSAN_OPTIONS=abort_on_error=0`. Without it the test helper sat in
   `abort` at 100 percent CPU for 15 minutes and its report was lost.
 - A rule that ends a construct at "anything but X" is scanned against
   every file before it is built. The brief ended a signature at a
   comment; 762 method entries would have become signatures the day a
   bracket was forgotten. The token after the pattern decides, comments
   skipped.
 - A count taken with part of the data switched off is not a baseline for
   the data switched on. The side files' 21 diagnostics were counted with
   Object's 15 class-side signatures never applied; placing them on
   Behavior made them apply and gave 30. Before a number becomes a bar,
   ask what the tool that produced it skipped.
 - A feature kept out of a product is kept out by where its entry point
   lives. The `diagnostics` request is an extension in the checker's own
   package, so an image without the package has no name of it and answers
   the protocol's own "unknown request"; a request in the kernel would
   have put a checker's name in every release image.
 - A brief's tier is decided by where its tests live, not only by where
   its product code lives. Types 3's brief said the Smalltalk tier
   because no Swift under `Sources/` would change, and asked in the same
   document for a real-target test, which lives in `Tests/` and owes the
   Swift tier (72 minutes against 9).
 - A request per thing shown is checked against the reply of the next
   scope up. The brief had one `diagnostics` request per method shown;
   the class-scope reply already holds every method's diagnostics, so
   one request per class selection marks the selectors table too and
   showing a method asks nothing.
 - An annotation is kept for what it makes known, and counted by it. The
   brief expected `species ^<Self class>` to remove diagnostics; it
   removed none and made 11 more receivers and 16 more results known.
   Read the known-receiver and known-result counts beside the
   diagnostic count.
 - A check that one line switches off is no check, and nothing said it was
   off. `Headless.configs` wrote false over the checked build's verifier
   default from the day it was written; the first kernel-test run with the
   verifiers on trapped before its first scavenge (the make primitive's old
   methods name young objects unremembered). Every run line and `kajo
   test` print the level they ran at and the count of verifier runs
   (`verify=on|off`, `verifies=N`); a gate that means to verify reads both.
 - A timer on the process's global queue is as late as the queue is full.
   The host's 1 s reconnect timer fired 4.7 to 26.8 s late in the sanitizer
   suite, each time in the same millisecond as every other overdue timer;
   an outage past 30 s then failed the requests it was to send again. A
   host's timers run on a serial queue of its own (57 ms with the global
   queue full, never in 20 s before). The VM's Delay timers have the same
   shape and are not changed yet.
 - A late timeout hides slow replies. With the timers on time, a reply over
   30 s fails where a late timer used to let it through; the class
   hierarchy (15 to 27 s) and the first frames reply (15 to 21 s) under the
   sanitizer suite are margins the fix exposed, on the starting commit too.
 - A reply that recompiles is measured under the slowest build that waits
   for it. A frames reply compiled every frame's method again to find its
   variables: 9 s alone under the sanitizer, 18 to 30 s in the suite,
   against a 30 s timeout; a stop keeps them per method now (6 to 12 s).
 - A gate failure on a test the module did not write is counted on both
   commits under a rule written first, on the smallest set of suites that
   has the suite's load. Head 0 of 12, starting commit 1 of 12: the module
   did not cause it. Why it failed 3 of 4 of the module's gate runs and
   none of 18 before is not established, and the record says so.
 - A failure message prints every clause of the condition it waited for.
   The reconnect test's line printed six fields and the one clause that
   was false (the debugger's state, the frames replies counted) was not
   among them; the first agent could not name the condition and the second
   began by adding the fields and a host log of timers armed and fired.
 - An unwind block covers everything from the first state change, and the
   test terminates at every poll in turn. The first `Monitor>>wait` fix
   left two polls outside its `ifCurtailed:` (the mutex's signal: the
   monitor held for ever; the `ifCurtailed:` send: a dead waiter). Reading
   found one, `preemptEveryPoll` with a termination after each of the 15
   slices found both.
 - Bounding a queue's array costs moves: `OrderedCollection>>grow`
   recentring under half full took a queue of 10 through a million pairs
   from a 1 048 576-slot array to 32 slots and from 134 to 158 ms. The
   memory was the finding; the time is said beside it.
 - `swift test` writes to a file in blocks, up to 35 minutes late. A
   script that waits for one of its lines runs it under a pseudo-terminal
   (`script`), or waits for the process.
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
 - A brief that restates an owner's answer is read against the answer for
   each build. "The build's own level" and "the release-build kernel gate
   only" disagree for a debug build; the agent saw it, took the owner's
   words and said so first in its hand-back.
 - Before switches become one level, list the combinations in use. Three
   levels in a line (off, stops, all) cannot say "the heap verifiers
   without the stop verifiers", which is what `test-release` ran; the
   brief's bar said no gate's verification would change and one did.
 - A cheating build that loses objects bounds nothing. The barrier's
   early return for an old holder lost objects on 3 of its 4 rows; the
   rule, written first, named a sound fallback (count how many slow-path
   calls leave at the remembered-bit test) and the bound came from that.
   Write the fallback into the rule before the cheat is run.
 - The tier's A/B table is read when every gate passed. The first tier
   run of part 2 was `failed=0` and its table had st-closures 4.4 percent
   slower: the SmallFloat path, inline, grew `specialSend` from 764 to
   1004 instructions and the closure activation in the same function lost
   a register. A change measured on the kernel it is for (`floats`, 0.43)
   is measured on every other kernel before the tier, not by it.
 - A counter decides a module before a brief does. One relaxed counter
   (`weakOnlyCopies`) on four loads said the weak pass of the concurrent
   young collector would save 2 objects in 1.37 million promotions; the
   reviewer's estimate had no number. And a load meant to show the cost is
   checked to reach it: Symbols are old at birth, so interning and
   dropping a million read 0 of 0.
 - A thin test that is not the module's is still counted with the head's
   own rate beside the start's. "Head 3 of 4, start 0 of 2, no mechanism
   in the diff" is what is known; neither "the module caused it" nor "it
   was thin already" is, and the record says the counts.
 - A Process that stops on an error prints its frames in the failure line
   that reports it. Three modules counted "nil does not understand
   #beginsWith:" in the tools test and briefed a suspect (the type
   service's key selects); the stopped Process's two frames named the
   test's own probe reading a new method's source. Print the stack before
   naming a suspect, and a brief's suspect is one candidate.
 - What other workers can find is complete when it becomes findable:
   records first, then the install, or both under the lock its readers
   take. `Behavior>>compile:classified:` installed a method and then
   recorded its source; with two workers no preemption is needed for a
   reader to stand in that gap. Closing it, the same shape was beside it
   twice (a reshape's remade methods, a new class's definition).
 - An inner wait longer than the outer one renames the failure. The
   probe's drive bound under the sanitizer (150 s) outlasted `until`'s
   60 s, so a probe stopped at an error read as "the step never held";
   in a plain build the stop cost 30 s and the test passed. A helper
   that waits says why it gave up, at each level.
 - A natural count after a fix is not the fix's evidence when the count
   before could be 0. The bundle under the sanitizer read 0 of 3 after
   and 0 of 2 before; the forced condition (a wait at the one place: 3 of
   3 before, 0 of 3 after; the kernel tests 20 of 20 and 0 of 20) is the
   evidence, and that a natural failure had this stack is inferred from
   the same error at the same step, not seen.
 - A margin printed by a passing test is read by a tool or by nobody.
   The main-worker stall test printed its body's time in thirteen loaded
   runs, 79 to 170 s against a 180 s deadline, and the first reader was
   the run that failed at 191. A time a test prints beside a bound is
   tabulated where the gates are read, or the bound is not a clock.
 - A fix for a failure that was not reproduced is recorded as a reading.
   The tag test failed once and 0 of 6 counted runs; the condition that
   forces its shape (the tools' event loop held 70 s) was built from the
   reading, so 3 of 3 before and 0 of 3 after says the new wait bears a
   held loop, not that the weekly run's loop was held. The record keeps
   the two sentences apart.
 - A wait for a reply is quiet-bounded, with what counts as activity
   named and printed: requests pending and replies dispatched, read from
   the client, and a ceiling for a request that pends for ever. A clock on
   the whole step is a bound on the CPU the step was given.
 - Fixing one class of bound, grep for the class. The stall tests'
   follow-up moved every stall test with a per-wait bound to waits on the
   collector's progress and left the one with a loop deadline; it failed
   eight days later.
 - A wait that runs out in every passing run is a sleep, and only a table
   of value against bound shows it. The host-timer test's 120 s wait for
   the global queue's threads read 120 of 120 s in both sanitizer gates
   with the test passing, since the day it was written; the margins
   table's first run put it in its second row.
 - A name a tool compares across runs holds nothing that changes per run.
   The first margins table named a wait `holdsTokenFor:` with its port, so
   the row was new in every gate and every week; found by reading the
   tier's own table, fixed before the hand-back.
 - A line that carries a bound is printed from the expression the wait
   uses, because no test can check it: the broken variant that printed
   another bound failed nothing. Say so where the helper is, and read the
   diff for it.
 - An inventory measures before it lists. 370 of the 551 waits under
   `Tests/` never pass 5 percent of their bound in a loaded run; the rule
   that drops them was written before the values were read, and the table
   has 225 rows a person can read in place of 551.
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
 - A number printed against a bound is checked for what it races. The
   `class.hierarchy` round trip of 36.9 s "past a 30 s timeout" was
   measured to the dispatch, which the timeout does not race; the reply
   arrived at 16 to 25 s, behind a `session.open` that built the whole
   protocol description to count it.
 - A test left out of a gate is a row of a table a test reads
   (`sizedTests`), with the gate that still runs it whole named in the
   row; a skip with no row fails. "The weekly run has it" is a claim the
   weekly summary prints (`## Test sizes`).
 - A target the module does not meet is said first in the record, with
   the next lever and why it was not taken. Check time's 30 minutes was
   61; the lever left (the VM tests at a tier size under the sanitizer)
   trades coverage, and that is a decision, not a detail.
 - A primitive moved inside a lock takes its refusal inside too. The
   install ran primitive 97 under `Smalltalk registry:` so that readers
   saw the pragma index whole; a refused install then signalled with the
   registry held, and a handler or a debugger stop there held every
   reader of a source. Catch in the block, signal after it; and when a
   block gains a lock, list what can signal or stop inside it.
 - A rule is not decided from one run of a noisy setting. One loaded
   sanitizer run had Delays at most 22.7 ms late and the doc said the rule
   did not decide; five of the next seven had one past 100 ms.
 - An approved fix is still measured against its own counter before it is
   committed. The Delay queue changed nothing alone, loaded or under the
   sanitizer, and a guard test showed a Delay fires while the global queue
   is full; the counter is what was built. The host's timers on the same
   queue did starve (decision 50); why the two differ is not established.
   (Decision 64: the guard test did not hold the queue; held, the Mac's
   Delay starved too. The counter's part of the lesson stands.)
 - "Look again once" after a wait fails when others take what the wait
   freed: 2 of 16 000 interns failed after their stall. The retry's end is
   a fact (a collection left the bucket full), never a count.
 - A table whose room comes back only through a collection asks for one
   when it is full. The Symbol table's holes are weak slots a final mark
   nils; old space at 208 MB started no cycle and four million dead
   Symbols filled a bucket. The trigger's list of resources is every
   structure a program can fill, the ones that hold no memory too.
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
 - A process is found again by something it carries, not by its parent or
   its group. `swift test`'s helper sits in a group of its own, so
   `gtimeout` missed it and its parent became launchd; a tag in the
   environment (`KAJO_GATE_TAG`) finds it whatever it became.
 - Tests that run side by side share every global of the test file. Two
   tests kept one tally under the same key and the first to end emptied
   the other's; it stood for a week as "the collector may not stall under
   load". When an assertion on a sum fails thinly, print each add and each
   take with its time before reasoning about the product.
 - A handle read under a lock is not held by the lock once it is let go.
   The server's accept loop read its listening number under the lock and
   called `accept` after the unlock; `stop()` closed the number between
   the two, a new server was given the same number, and the stopped
   server's loop took the new one's first connection and closed it (30 of
   30 with a hold in the window). What a thread
   will make a system call on is entered and left as an operation of the
   thing that owns it, and the close waits for the last one out.
 - A call that is there to wake a blocked thread is probed for whether it
   wakes it. `shutdown` on a listening socket answers ENOTCONN on Darwin
   and wakes no `accept`; the server's `stop()` made that call and the
   loop ended only because the close made `accept` fail. A twenty-line C probe said so before the type was designed.
 - A new refusal is read at every caller that took the old failure for
   something else. A poll refused after a close answered what a poll that
   ran out answered, and the reader counted a closed connection as one
   that stayed unpaired too long. When an operation gains a third answer,
   list who reads the other two.
 - A test that asserts how many Processes stand where puts them there in
   order. Two Processes forked one after the other, the first to wait
   inside a Mutex and the second to wait for it, were asserted to be
   three live with the evaluating one; when the second took the Mutex
   first it ran its empty block and ended, and the count stayed 2 (once
   in seven plain gates). The first signals from inside before the second
   is forked. This is "a race test starts its racers at a gate" turned
   round: an order a test needs is made by the test.
 - A hand-back that counts a failure it did not cause still owes the
   cause a reading. "0 of 3 on both commits, neither cause is shown" left
   the tier failed and the next step unclear; reading the test's twelve
   lines named the order it lacked, and a delay in a copy forced it 3 of
   3. Count first under a written rule, then read the failing test before
   handing back.
 - A check that looks names up says which names it did not find. The
   foundations agent's disassembly diff printed a line per checked
   function found, and `interpret` was not among them: objdump names an
   object's first function by the section's first label (`ltmp0`). "0 of
   the checked functions differ" was said of a list without the dispatch
   loop; the main session compared it directly. A tool that reads a list
   prints the size of the list and each member it could not pair.
 - A type that replaces another keeps its size, or the layout is a
   change of its own. A one-byte enum in place of a four-byte C enum
   moved every later field of `VMConfig` and `VMState` and changed 48
   checked functions by one offset; a four-byte struct changed none.
 - A source line number is an operand. Removing an `import` line moved a
   `fatalError`'s line, an immediate in a trap path inlined into 20
   checked functions. When the bar is "identical instruction for
   instruction", an edit keeps its file's line count or the diff is
   expected and said.
 - A grep cannot tell an operating-system call from the core's own method
   of the same name (`read`, `close`, `free`, `signal`): the brief's
   counts of file calls were the core's own methods. The inventory asks
   the compiler (typecheck each file with its imports removed). And it
   sees only the configuration it typechecks: the opcode-counting build
   (`#if`) was missed and did not compile for three commits. An inventory
   and a source rule say which `#if` branches they read.
 - What the language does not promise, a gate asserts on what the
   compiler emits. No Swift document allows memory used as plain integers
   in one place and as `Atomic` in another; probes of each operation,
   their instructions compared in `just arc-check`, turn "it works on
   this compiler" into a check that fails on the next one. Say which
   toolchains and targets the gate reads; here it is PATH's, for the Mac.
 - A rule kept everywhere becomes a seam. Every lock, wait, thread and
   sleep of the core went through the platform module, and every wait
   loop yields every 64 spins, so a scheduler went under a whole VM with
   two edited lines and no new point in any loop. The brief's starting
   position (wait loops need points) was wrong for that reason; read what
   a rule already gives before briefing work around it.
 - The cheapest proof that a product build did not change is the two
   binaries' code sections compared byte for byte. The tier's own A/B
   sides differed in 8 bytes of 2.5 million, four immediates that are
   the length of the source path each side is built from. A function
   diff that pairs names is the second proof, not the first.
 - Identical code read 0.965 to 1.087 at 8 workers in the tier's A/B,
   wider than the start against itself measured alone (0.982 to 1.042).
   A row at 8 workers inside a tier run decides nothing without the
   instructions ratio and the code compared.
 - A scheduler's reach is its list of points. `enterZero` was not found
   in 200 seeds because its window holds two atomics that are not heap
   words; a variant not found names the point that is missing, and that
   is a result. Choose the variants and the budget before the first
   search, and include one that is expected not to be found.
 - Under one thread at a time a data race is no race, but the protocol
   fault behind it is still there: `countReleasedAsParked`, which its own
   test skips under the sanitizer, failed the stop verifier at seed 47.
   A verifier is what lets a seeded run see such a fault.
 - A virtual clock's step is a parameter of every loop that waits on it.
   The slowed marker spins until its CPU time has passed a bound; at a
   nanosecond a read four runs took 115 s, at a microsecond 0.15 s.
 - A test that reads source has a planted case for each form it must
   find. The scheduler's rule test ended its pattern with `\b`, and
   Swift's default word boundaries join `Seeded.isScheduled` into one
   word; it matched nothing of that form until the planted test said so.
 - A lesson about a scratch tool is checked against the gate it copied.
   Decision 61 said a check that looks names up says which it did not
   find; `just arc-check` itself asks for `storeRefused` with 8 arguments
   (it has 9), `copySlots` and two more, finds none and prints nothing.
   (Decision 65: five names, not four; the gate now names each and fails.)
 - A hand-back's count is counted again from its file. "12 of 20" was 11,
   and "twelve loops" was a file that says 1 alive; neither changed a
   verdict, and both were found by reading the file the sentence named.
 - A port's size is measured by the other system's compiler before the
   port is planned. An inventory made with Linux's compiler in both `#if`
   branches gave 168 errors, every one in the platform module, the
   protocol code and the CLI's main file; no other file of the core
   needed a change. A grep could not have said so.
 - A sanitizer sees the locks it intercepts and no others. On Linux
   ThreadSanitizer does not see `Synchronization.Mutex` (a futex there,
   `os_unfair_lock` on Darwin): 213 of the first run's 215 reports were
   one table under it, and a twenty-line probe said why. A lock type is
   probed under the sanitizer on each system before code goes under it;
   `LockedState` is seen on both.
 - An answer measured on one system is that system's answer. Decision 57
   measured that a Delay fires while the Mac's global queue is full and
   did not build the queue; on Linux, where libdispatch runs a timer's
   block on the global queue's threads, the Delay never fires. A "changed
   nothing" is recorded with the system it was measured on.
   (Decision 64: the Mac's measurement was wrong as well; its test did
   not hold the queue.)
 - Two equal builds do not show that a build is reproducible. The Mac's
   two kernel images were equal byte for byte; Linux's differ in five
   bytes of a dead object's stale contents, which a snapshot writes with
   its block's used bytes. A claim of reproducibility needs a second
   environment or a reason.
 - A rule about where a gate runs says what happens when the gate cannot
   pass. The size rule, written first, put all six Linux pieces in the
   weekly run; the sanitizer piece dies in the sanitizer's own check
   after two hours and the rule had no clause for it. A piece that cannot
   pass runs by hand with a row in the plan, not weekly to fail.
 - A table of what a system lacks gets no row for what fails there.
   Three tests fail on Linux in code the Mac runs; they went into a table
   of their own that the gate counts in its line, so a skip that is a
   fault is never read as a skip that is a missing facility.
 - A new file is read by every rule test of its directory. The first
   tier run failed six minutes in on `DescriptorRuleTests` reading the
   new `LinuxSockets.swift`. Run a directory's rule tests after adding a
   file to it, before the tier.
 - A loaded run that takes no longer than the plain one is checked for
   its load. The loaded Linux piece took 293 s against 300 and printed
   nothing of its loops; the same line run alone had 12 of 12 alive.
   A piece that runs under load prints the count alive at its end.
 - A test that says a resource is full proves it in its own line. Decision
   57's guard test queued 48 spinning blocks on the default global queue;
   11 ran alone and none in most suite runs, and its pass stood for three
   modules as "the Mac's Delay fires while the queue is full". A canary on
   every queue that must not have run, and the spinners counted per queue,
   showed the Mac's Delay never fired in 20 s, 6 runs of 6.
 - A process's global queues share one pool of threads, and on the Mac the
   highest class takes every thread while the lower queues start none. "A
   spinner on every queue" is not what full looks like there; no canary
   having run is. And a test that fills one of several shared queues would
   pass a fix that only moves to another: fill them all before the fix.
 - "One for each X" is priced at the number of X a process holds. 23
   serial queues whose timers came due together held 25 threads on Linux
   where one queue held 3; the rule written first chose one queue for the
   process against the brief's starting position.
 - Tests that take a resource of the whole process are one serialized
   suite. Three tests that each fill every global queue, run side by side,
   took each other's threads and read `full=false` with no spinner running.
 - The start is measured against itself before a tier's A/B is read, and
   the two tables are read row by row. The start against itself showed at
   8 workers the pattern the head showed (`ivars` 1.071 and 1.096, `fib`
   0.955 and 0.952, `st-closures` 1.066 and 1.065): the A/B's second side
   has a pattern of its own, and two rows "outside the spread" were 0.003
   and 0.019 past it.
   (Decision 66: it came a third time on one commit; cause not decided.)
 - A finding about a gate is checked against the gate's own output. The
   hand-back said `just arc-check` never finds `nonLocalReturn`; the
   gate's output of the same run lists it with 262 instructions. The six
   names were what a second tool could not pair.
 - A module that removes "never" says what it leaves of "late". The serial
   queue makes a Delay fire with every global queue full; it does not make
   one fire sooner when the CPU is taken, and on one queue Delays that
   fall due together run one after another.
 - A count of matches is not a count of names. `just arc-check` failed when
   it found fewer symbols than it had names; six names match a function and
   its specialization, so 151 symbols for 147 names read as all found while
   five names matched nothing, three since their functions gained an
   argument. A check over a list keeps the set of names it saw and names
   each one it did not see.
 - A gate's failure path has a way to be run without an edit of the gate.
   `KAJO_ARC_PLANT` adds one wanted name for a run; the planted run (exit
   2, the name printed) is the evidence that a stale name fails, which a
   clean run cannot give.
 - A change to a gate's own script does not owe that gate unless the tier
   tool says so. `scripts/check-hot-path-arc.sh` is under no core
   directory, its change named the Swift tier, and the Swift tier has no
   `arc-check`; the gate was run by hand. When a gate script changes, read
   the dry run's list for the gate itself before the tier starts.
   (Decision 67: the tier tool says so now, with a row for every script.)
 - A recommendation's reason is checked when the answer is chosen, as a
   claim is. "The lateness counter is on every run line and the matrices
   are level" stood under a question for two days; the counter is on the
   headless line only, the shells' rows never carried it, and no scenario
   fires a Delay, so the matrices said nothing. "Every" is counted on the
   rows the sentence leans on.
 - A measurement that does not reproduce the thing says what it left out
   before a second form is tried, and the rule that nothing else is read
   is written first. The 8-worker rows alone showed no pattern in four
   arms; the comparison's own loop, with the 1-worker rows before them,
   showed it on six kernels of six.
 - A median of five over launches that spread 10 percent above a floor is
   not a number to compare. At 8 workers each kernel reaches the same
   fastest time in every arm (`ivars` 233 ms) and single launches land up
   to 10 percent above it; on one commit the median ratio moved 6.5
   percent while instructions stayed within 0.5. Print every launch of a
   row before reading its median.
 - Arms run one after another are also times. The arm that showed the
   pattern ran first, straight after the builds, and the pattern sat in
   its first three runs; "one binary twice: gone" cannot be told from
   "later: gone". Arms that are to be compared are interleaved run by
   run.
 - A table that must name every member turns "nobody thought of it" into
   a failing test. The tier tool had a list of the scripts that owe its
   test and no word on the others; ten scripts could change without the
   gate they are. A row for every file under `scripts/`, `none` with its
   reason among them, and an unknown file fails.
 - A test of a script is shown to fail in a scratch clone. Two broken
   variants of the tier tool (a row removed, the owed gates never added)
   each failed its test, in a `git clone --local` of the tree with the
   edited scripts copied in; the working tree was not touched.
 - A row built to show a load's cost is read beside its control. The
   storm row alone would have said "a Delay is 4 ms late beside the
   storm"; the idle row beside it read the same 4 ms, so the storm was
   not the cause. A new load row has the same row without the load, run
   in the same launch block.
 - A probe has one arm more than its hypothesis needs. "`asyncAfter`
   adds a slack of a tenth of the wait" needed two arms and failed (a
   timer with leeway 0 was as late); the third arm, a strict timer at
   0.1 ms, was what named the cause. And a relation read at one setting
   is not a law: "4 percent of the wait" was 8 to 9 percent at 10 ms, in
   the same table.
 - A margin far outside its history is repeated under a rule before
   anyone gives it a cause. The hand-back said "not this module's"; the
   main session suspected the module's new test, which ran beside it.
   Two repeats read inside the history with the same overlap, so both
   guesses were unbacked and the record says "1 run of 3, cause not
   established".
 - The loaded sanitizer gate spreads 230 s on one commit (2591, 2698,
   2821 s). A gate that took 164 s longer than the last module's is read
   against repeats or several earlier runs, never against one number;
   and a new test's "body of 1 s" is read from the gate's own line for
   it, which said 196 to 509 s.
 - `_ = x` is not a lifetime. The serve command wrote `_ = sources` after
   `target.run()`; in Linux's release build the two signal sources were
   released as soon as they were resumed, and a source nobody holds never
   fires, so the target ended on SIGKILL only. What must outlive a call is
   held by `withExtendedLifetime` around the call. A dispatch source, a
   timer and a monitor are objects that work only while someone holds
   them; read each one's owner.
 - A fault that goes away when a trace is added is a fault of the code the
   compiler emitted. The trace build of the unchanged serve command ended
   on every signal. Suspect a lifetime or an order before the mechanism
   the trace was to show, and probe the mechanism in a program of twenty
   lines: 32 of 32 signal sources fired where the brief said none would.
 - Two systems are compared in the same build mode. "The Mac's code
   generation kept the sources alive" set Linux's release build beside
   the Mac's debug test; the main session ran the Mac's release build of
   both commits under a rule written first (6 of 6 each) before the
   sentence was recorded. It held, and it is still an observation: the
   Mac's test cannot fail by this fault, and the record says so.
 - `kill -0` succeeds on a zombie. A count of processes alive reads the
   process's state (`/proc/<pid>/status` on Linux), or a loop killed and
   not yet reaped counts as alive.
 - A count says a load was there; a time does not. With 12 of 12 loops
   alive the loaded Linux piece took 305 s and the plain one 328 s. The
   run that "took no longer than the plain one" (decision 63) had its
   load.
 - A scheduler that runs one thread at a time gives sequentially consistent
   memory, so a fault that needs a store buffer is out of its reach at any
   grain of points. Decision 62 said `enterZero` was missed because "its
   window holds no scheduling point", and a module was briefed on that
   sentence; the relocation model run with sequentially consistent memory
   (a switch it already had, one minute) finds no violation without the 0.
   Before points are built for a variant, ask the model under sequential
   consistency whether any interleaving shows it.
 - More points make a random walk weaker. A fault that needs one thread to
   run through k points without a switch is met with a chance that halves
   per point: `countReleasedAsParked` went from seed 47 to seed 1571 when
   ten VM words became points, and the new points found no variant the old
   ones missed. After points are added, every found variant is searched
   again in the same budget, and "found" is said with its budget.
 - An inventory of what a type is used for is made by the compiler through
   a shadow of the type whose members are deprecated: every construction
   and every operation is a warning with its file, line and overload (143
   sites with their orderings; a grep had said about 121 lines).
 - A list the compiler cannot keep is kept by a table test. A taken word
   declared `Atomic` again compiles, and the seeded build silently loses
   half its word points; `CoreWordRuleTests` has a row for every `Atomic`
   and `VMWord` of the core and fails on the one that moved.
 - "It failed before" names the layout it failed in. The Linux test that
   failed the tier had failed in two single-process runs and had passed
   every run of the gate's own layout that kept a file (4 plain, 5
   loaded); the denominator is counted from the files before the sentence
   is recorded.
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
 - A probe of a race reads its counters after the system is quiet (the VM
   shut down: the collector thread joined with its queue empty and its
   last verifier call made), so no sleep and no bound decides what it
   counts; and it runs the suspected order and the proposed one in the
   same process, the same rounds, the same load.
 - A fault found on one system is counted on the other with the same
   probe before it is called that system's. The order came in 85 of 2000
   rounds on Linux and 1 of 2000 on the Mac: rare is not absent, and the
   Mac's one round is why the fix is in the shared test and not a Linux
   row.
 - A probe is a copy of a test's steps, not the test. After the probe
   showed the mechanism the test itself was counted, unchanged and
   changed, under an addendum to the rule written before either run: 3 of
   100 with the gate's own failure line, then 0 of 100.
 - A pattern that came in arms run one after another is run again with the
   arms' order rotated each run before it is given a cause. The A/B's
   second-side pattern came three times, each time in the arm that ran
   first after two builds; with four arms rotated over ten runs no arm
   showed it, the two arms of one binary included.
 - On a machine that is not silent the floor repeats and the median does
   not. One binary launched twice read 1.099 in a ratio of medians of ten
   at 8 workers while each kernel's fastest launch was the same to a
   millisecond or two in every arm and on another day. Print the fastest
   launch beside any median of launches that share the machine.
 - A measurement's record says what ran beside it, by name and CPU, at
   its start and its end. The interleaved A/B ran beside one to three
   cores of system work that the load average alone (3.6 to 4.9, as on
   the quieter evening) did not tell apart.
 - A parameter fixed on toy programs is measured again on the real
   scenarios. The seeded walk's `keep` of 0.5 won on toys of 10 to 30
   steps; on the VM's variants it found the one fault that needs a long
   run of one thread in 1 seed of 2000 where 0.9 found it in 366.
 - A first failing seed is one draw; hits of N seeds is the rate. "The
   seed moved from 47 to 1571" was a rate that fell from 80 in 2000 to 1,
   and a search that stops at its first failure cannot say so. Count
   every seed of the budget when a strategy or a set of points is judged.
 - A strategy from the literature is run on the real program before it
   is preferred. The priority strategy, as the scheduler had it, ran past
   the step bound (a thread that spins on a yield at the highest priority
   never gives way), and with a yield rule it found one variant 0 times
   in 2000.
 - A copy made to count is shown to count what the original counts: the
   probe's arm for the default gave decision 70's first failing seeds
   variant by variant before any other arm was read.
 - A row in which the arms cannot differ is the rule's control. Both
   source forms failed the Mac's idle-energy clause in a row where no
   form arms anything; the bound, the range of the base's six launches
   (349 mJ), was a third of what twenty launches showed (1006 mJ). A
   clause that fails on the control has measured its own bound. Read the
   control first, and take a base's spread from as many launches as the
   arms' rows have together.
 - A timer that is on time is paid for in wake-ups. The system joins
   `asyncAfter`'s timers: 200 Delays a second were 50 to 60 wake-ups a
   second and 4 ms late; on time they were 170 to 260 more. Lateness is
   priced in wake-ups, CPU and energy before it is called a fault.
 - A cost can be one machine's. A timer source for each Delay cost the
   Mac's and the iPhone's workers less CPU than `asyncAfter` and the
   iPad's a quarter more. "One form for all machines" in the rule and
   the oldest device in the rows are what decided.
 - A lateness read at one wait is not the timer's lateness. Decision 68
   read 4 ms at 100 ms; the same timer is 0.6 s late at 10 s in an app.
   Rows for a timer cover the waits a program uses, the long ones too.
 - A rule's clauses name every row that is run, or the record says which
   rows no clause read. The 10 ms rows' energy was higher under a source
   form on every machine, in the table and in no clause and no sentence.
 - A system library's type is not the same type on the other system:
   Linux's Dispatch does not mark `DispatchSourceTimer` `Sendable`. A
   line that hands a Dispatch or Foundation type to another thread is
   built with `just linux build` before the tier, as the agent did.
 - A strategy is judged on every column, not only the one it was changed
   for. The walk at 0.9 finds `countReleasedAsParked` in 366 to 388 seeds
   of 2000 where the walk at 0.5 found it in 1 to 4, and it finds three
   other variants 5 to 18 percent less often and a fourth in 95 seeds of
   100 where 0.5 found it in all. The record says both; the gate's budget is what makes the loss
   free.
 - A committed probe lets whoever verifies repeat a check on seeds the
   builder never ran. Part 1 checked seeds 2001 to 4000; the main session
   ran 4001 to 6000 with the same suite in three minutes, under a rule of
   its own written first, and "one more range" became two.
 - A rate says what a budget can lose. `hazardRule` fails in 24 to 33
   seeds of 2000, so 2 or 3 of the gate's 200: a change that moves every
   schedule leaves none there with a chance between 1 in 10 and 1 in 30. A
   variant held at known seeds is recorded with its rate, and the day its
   seeds move is expected.
 - A gate's seeds test the strategy as well as the switches. With the
   default set back to 0.5 and the new seeds kept the gate failed on three
   variants. After a change of strategy or of points the gate's seeds are
   found again in the same module, and the change's broken variant is the
   old setting under the new seeds.
 - A seeded run's cost is its hand-overs. The gate's random programs ran
   49 million steps in 158 s under the walk at 0.9 and 54 million in 363 s
   under 0.5: a hand-over is a real signal and a wait between two threads.
   A strategy's price is read in the gate's time as well as in its hits.
 - A tier's commit is the one its log names. The walk's tier ran on the
   doc commit that followed the final code commit; that the code was the
   same was read from the diff of the two commits (one doc file), not from
   the sentence that said so. The tier runs first, then its result goes
   into the doc.
 - A fixed amount of work is a clock at the build's speed. Six readers
   made 300 000 lookups each "while" another Process inserted; a debug
   build takes long over them and a release build 12 ms, of which the test
   slept 5. A racer that must still be running when something happens
   runs until that thing has happened (a flag), never for a count.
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
 - A rule has a clause for "near". The fragmentation probe read one
   fallback in ten runs of ten at the small size and five at the large
   one: neither "shown" (no run read 0) nor "not shown". The clause
   written first let the record say "near the edge, not crossed here"
   and stop, with no arm added after the counts.
 - A proposed fix is asked what it buys in claims tested, not in failures
   removed. A new sanitizer size for the fragmentation test would have
   removed a failure of about one loaded run in sixty and tested nothing
   the other gates do not test at 400 000 iterations; the owner's "what do
   we gain" took it out of the recommendation before it was built.
 - A fix is run in the gate that failed, whatever tier its files owe. Two
   test files owe the Swift tier, which has no `test-release`; the symbol
   test had failed there, among 513 tests in one process. The rule's
   addendum named that gate and the Linux VM tests by hand, after the tier
   and before the push.
 - Evidence is run again after any later edit of what it is evidence of.
   The first 65 runs were made before the readers' ceiling was sized per
   build; all were repeated on the final helper and the first pass kept
   apart, so no number in the record is of code that was not committed.
 - A guard that ends a hang is sized in time at the slowest build's speed
   and sits under the wait above it. Twenty million lookups at a debug
   build's 32 µs each would have outlasted the helper's 600 s wait, and
   the hang would have ended as the wait's failure with the ceiling's
   message never printed.
 - An instrument pays on its first run. Decision 76 could say "one
   fallback at the sanitizer's size" only from release builds; the first
   loaded sanitizer run with the print on a pass read `fallbacks=1`, and
   "near, not reproduced" became a number under the sanitizer.
 - A generator's shape belongs to the compiler it was written for. The C
   generator's code moved to Cranelift as it is (seven words, slow-path
   calls inline) took 3.8 times clang's time on a send-shaped step, because
   Cranelift's tail convention passes six words in registers, keeps the C
   convention's callee-saved registers and has no shrink-wrapping; with six
   words and no ordinary call in a hot function it took 1.2. A hundred
   lines of probe with the hot path's shape, and its twin from the old
   compiler, come before a port to a new one.
 - A seam is shown by a second implementation behind it. ADR 0015 said the
   convention between a module's own functions is the module's; a module
   from another compiler, in another language, with six-word functions
   bound and ran the kernel image with no change to the VM. Until then it
   was a sentence.
 - A clause that compares two arms through a third carries the third's
   spread. "Not a candidate if slower than the interpreter on any kernel"
   was decided by `floats` at 1.004 with the base against itself at 0.988
   to 1.011. This is "a rule's clause is no tighter than the measurement's
   own spread" again: write the margin into every clause, the ones that
   look like plain orderings too.
 - A library's default is run under the product's signing before it is
   counted on. cranelift-jit maps plain memory and protects it as
   executable; that ran every kernel in a plain process and is killed
   (exit 137, no message) under the hardened runtime, with or without the
   `allow-jit` entitlement. Memory mapped for JIT use with that entitlement
   runs. A brief that says "works as it is" names the signing it was tried
   under.
 - A faster engine is paid for by the time to make its code, and the whole
   run is what is read. The kernel's tests ran in 9.6 s on in-process code
   against 11.3 s interpreted, and the command took 15.2 s against 11.4,
   because the image's 3554 methods took 5.4 s to compile first. Read the
   wall clock of the whole command beside the engine's own number.
 - Generated code reaches its data by a relative address, so the data is
   mapped beside the code. A resume table from the ordinary heap, more
   than 2 GiB from a JIT-mapped region, failed inside the library's
   relocation with an overflow and no word of distance.
 - A decision about the devices' code is measured on the devices before
   it is built on. Cranelift for Release was chosen on the Mac's rows,
   where its code is 1.10 of clang's and level with the interpreter on the
   worst kernel; on the iPhone and the iPad `floats` is 8 to 9 percent
   slower than interpreted and the rule written first read "does not
   stand". The rows took an afternoon and came before any part of the
   module that would have leaned on them.
 - A cost can be one core's, and so can an explanation. A jump through a
   table at the cold function's entry cost `st:closures` 1.34 of clang's
   on the iPhone 13 Pro and 1.06 on the iPad Pro at the same instructions
   (1.45 against 1.16 in cycles on the phone). The fix tried for it had
   read as "no help" on the Mac and on the iPad and took the phone's row to
   1.12. An explanation rejected on one machine is tried on the machine
   that showed the cost before it is dropped.
 - Arms that are to be compared on a device ship in one bundle. Five
   modules a kernel behind one launch argument let 180 rows interleave
   with every arm in every thermal state; two installs would have put the
   arms ten minutes and one thermal state apart.
 - A library's default is in every number until someone turns it off.
   Cranelift's verifier was on, as its default, in all three experiments:
   39 percent of the lowering's time (5.42 s against 3.33 s for the kernel
   image). "Under a tenth" was the brief's starting position and nobody
   had measured it. Time a library with each of its checks off once
   before its cost is quoted.
 - Before the manifest gains a prerequisite, count who builds the package.
   A Rust library linked by `Package.swift` would have made 62 call sites
   of `swift build`, `swift test` and `swift run` in 19 scripts need cargo
   first, the iOS shell's image phase and the A/B's two copies among
   them. Loaded when asked, no build changes and a missing library is a
   refusal with a line.
 - "It is that machine's" is said only of a kernel the other machines
   ran. Decision 80 called `st:closures` an iPhone result; the Mac shows
   1.39 to 1.51 on it, and the first experiment's Mac rows had not held
   the Smalltalk kernels. Before a cost is given to one machine, check
   that the row exists on the others.
 - A second producer's cheapest oracle is the first one's counters. The
   lowering's module makes exactly the C producer's native sends, kernel
   by kernel, in each configuration; a checksum alone would pass a module
   that left half its sends to the interpreter.
 - A library cross-built for another system is built in the form the
   host can make. A Rust dynamic library for Linux needs a Linux linker
   the Mac lacks; the static library needs none, and the container links
   it into a shared one with the clang it has.
 - A name handed to a library can panic where a refusal was expected.
   Cranelift's lookup of an unknown target panics; the boundary checks
   what it can first, catches the panic and answers a failure, and the
   refusals' test has a row for it.
 - A session that builds a module and verifies it has had no second
   reader. Part 2 of the Release module was built by the main session at
   the owner's word; its gates passed first time and nobody but its
   author has read the 1733 lines. Say so first in the record and ask for
   the reader.
 - In zsh `$name:st-x` is the variable with a modifier, not the variable
   and a colon. A gate script's first run died on "bad substitution";
   brace every variable that a colon follows.
 - A check of one way to load a module says nothing of the other. Every
   gate loaded the lowering's module as a dynamic library, found by its
   exported symbol; an app finds a module linked into it through a
   section, and the lowering's object has none. The gates passed and a
   Release app would have run interpreted with no word. The second reader
   found it by reading what the C generator emits beside what the
   lowering emits. When a product has two paths to one thing, a gate
   names which it took.
 - A port inherits the original's test gaps without the original's other
   nets. The random programs store into objects only through `at:put:`,
   which the VM runs, so no stress configuration ever drove an inline
   store in either producer; the C generator's store had the sanitized
   compile over it and the lowering's has nothing. Before a port is
   called tested, list for its most delicate path which test reaches it,
   by a counter.
 - A rule names the arm that measures its spread. "Costs no other kernel
   more than the spread" had two spreads once the numbers were in: the
   base against itself by medians of five (0.026) and the bounds run's
   own control arm (0.036), and three of four changes passed under one
   and failed under the other. Whoever reads then chooses. The control
   arm is written into the rule, in the run it bounds.
 - Fewer instructions is not no cost. A comparison fused with its jump
   and a post-store check split into two branches each cost `closures`
   3 percent in cycles with 0.5 to 0.8 percent fewer instructions, in two
   runs. A cost seen twice in cycles is a cost, whatever the count says.
 - A clause that what ships fails cannot judge its replacement. "Slower
   than interpreted" was failed on the iPhone by the product's own module
   on `walk` since AOT 2, and decision 80 had written it down as found;
   the rule kept the clause and the lowering failed it for the same
   reason. Before a clause becomes a bar for a replacement, read it on
   the thing to be replaced.
 - An unexplained row is the next module's verdict. Part 1 saw `walk` on
   the iPad move from 0.99 to 1.15 in one arm and left it "one block, not
   explained"; in part 3 the same two launch modes decided the iPad's
   verdict by a median of three. A kernel known to spread gets its
   launches counted in the rule, and three is a draw between two modes.
 - On the iPhone a higher instruction rate buys a slower clock. Native
   code ran `walk` at an IPC of 2.7 to 2.9 against the interpreter's 2.4
   and the performance core 5 to 8 percent slower, in both producers, at
   "nominal" too. An engine comparison on a device is read in cycles
   beside milliseconds, with the clock of each launch.
 - A path that is rarely taken still costs the common path its registers,
   in Cranelift as in the dispatch loop. A SmallFloat path after every
   failed SmallInteger test cost `arith` 20 to 24 percent in three shapes
   (the frame pointer moved to a callee-saved register); taken only where
   the bytecode shows a float literal, it left every other arithmetic
   byte for byte as it was.
 - What must survive the linker is marked in the object and shown with a
   control. A used symbol in the section kept the lowering's descriptor
   and all its functions under `-dead_strip`; the same C without the
   attribute lost both. The control is what says which line did it.
 - A hand-back is read against the brief's list, item by item. "The whole
   VM suite on the lowering by hand" was in the brief's tests and in
   neither the hand-back nor the doc; nothing in the hand-back was wrong,
   it was shorter than the brief. Run by the main session it found a
   test that reads the interpreter's `smallFloatAnswers` and gets 0,
   because the lowering's float path answers inline.
 - A new inline path gets a counter of its own. The VM's counter of a
   path reads 0 once native code takes the path, so the one test that
   proved "the float path was taken" proves nothing under the lowering,
   and only a kernel's time says the native path ran. The review's F2 was
   this for the store; the float path was built without it a day later.
 - Cleanup removes what it names, never a directory. A result file sat in
   a build directory and went with it; rewritten from the session's
   record it is no longer raw. Results and builds live apart.
 - Changing a generated test program empties every cache keyed by it. The
   random programs' new steps made new native modules in each gate: the
   Linux gate went from 1086 to 2217 s of a 3600 s bound. Read a gate's
   time against its bound after a change to what the tests generate.
 - A shared helper's price is its prologue. Under a compiler with no
   shrink-wrapping (Cranelift) a helper that holds any ordinary call saves
   and restores its callee-saved registers on the fast path too: part 3's
   send helper cost `fib` 39 percent, the same helper with every slow
   case a tail call 19. Read a helper's first and last instructions
   before its price is believed.
 - Where a lever sits decides its price. The send helper in every
   function took half the text for 2.3 percent and `fib` 19; in the cold
   functions only it took 28 percent of the text for 0.5 percent, because
   those are entered at most 180 139 times a run against 330 million.
   Count how often each kind of code runs before choosing where a size
   lever goes.
 - A size profile comes from the compiler's own map. Each instruction the
   lowering builds was given a source location naming what it is for, and
   Cranelift's byte ranges per source location gave the table; the text
   of that build was the plain build's byte for byte, which is what says
   the profile is of the product. It showed two of the brief's eight
   starting positions wrong (slow paths are 22 percent of the text, not
   more than half).
 - A geometric mean over kernels is said with and without its outlier.
   "The lowering's product is 0.89 to 0.92 of the C product's time" was
   `floats` at 0.23 to 0.28; the other eleven kernels read 0.99 to 1.02.
   When one kernel differs fourfold for a reason of its own, both means
   are printed.
 - A clause failed by less than the control arm moved on the same kernel
   has not been decided by the run. The return helper failed on `fib` by
   0.003 with the control's own `fib` at 1.019, and read 1.054 in the
   next run. The strict reading was right to take; a rule says beforehand
   that such a clause gets a second run, as it has a clause for "near".
 - "The whole suite" in a brief is a command line. The agent's run on
   the lowering was `--filter KajoVMTests` (541 tests) where part 3's was
   both bundles (758); neither was wrong by the brief's words. Write the
   command and the count it should print.
 - A protocol's readers are read in the code before a model is written
   around it. The tier's draft had a frame's marker naming a resume index
   that must stay valid, and a claim for it; `returnSlow` uses the marker
   as a flag and finds the code through the line again. Ten minutes of
   reading removed a claim and named the premise the epoch really rests
   on (after a wrapper, native code reads the line before it goes on).
 - Two forms of a rule that reach the same states in the model are one
   rule. Comparing a method's hash at every publication and only when an
   epoch word moved explored the same 508 116 states; the epoch word was
   then not built. They differed only with another rule off (the root),
   which is where the cheaper-looking form was the unsafe one.
 - A library's spelling of a triple is not the build system's. Cranelift
   reads triples with target-lexicon, which takes `macosx15.0` and `-sim`
   and refuses clang's and Xcode's `macos15.0` and `-simulator`; and it
   writes the object's platform from the triple, where the main
   session's facts said the object named none. Before a script hands a
   build system's value to a library, make the object for each value the
   build system will give and read it (`vtool -show-build`).
 - A clause over "every mode" lists the modes when it is written. "In
   each of `dist.sh`'s signing modes" was read two ways: the identities
   the script picks itself (both load a library beside a hardened
   `kajo`) or also the ad hoc mode one environment variable reaches
   (dyld refuses it: different Team IDs). The stricter reading decided
   the product's shape. A probe under one signature says nothing of
   another.
 - Lines from a device's console end in a carriage return. A reader that
   takes the last field of a line reads `native=none\r` as no match, and
   the first medians of this part said so of every row. Strip it where
   the device's output is read, and a field that every row must have and
   no row has is a failed read, not a value.
 - A second implementation is retired in commits that each still stand:
   the numbers both agree on frozen as a fixture while both still run,
   the default flipped with the old one still in the tree (the commit a
   bisect can stand on), the shared code moved with no change, then the
   removal. Each test that goes has a row first that says what it
   asserted and what holds that now; three of nine had a twin on the
   lowering already, and two broken variants the facts called the C
   generator's own were the lowering's too.
 - A fixture in place of an oracle says that a number moved, never which
   side is right. Say so where the fixture is, and put its file where a
   change of it alone owes the gate that reads it (a row under
   `scripts/`), or the fixture can be edited with no gate run.
 - A channel borrowed from a library has the library's reserved values.
   Cranelift stores a source location relative to the function's first;
   purposes numbered 1 and 2 gave 1 - 2, its "no location", and six
   stores had no row. Probe a borrowed field with the values that will
   go into it and with their differences.
 - A bar item "no file names X" and a deliverable "a refusal that names
   X" cannot both hold. The grep read 9 where the brief said 0, every
   line the refusal or its test. A brief that asks for a count of 0
   lists what may still say the word.
 - A short fuzz run of a slow target is a replay of the corpus. With the
   lowering in the loop the fuzzer ran 557 inputs a second, the corpus
   of 45 738 files took 82 s of a 60 s run and no mutated input ran.
   Read the `INITED` line and the runs after it before a run is counted
   as fuzzing.
 - A path a stress run does not reach is reached by holding the state.
   19.2 million native stores under relocation at every cycle, every
   copy perturbed, gave 0 conflicts; the relocation tests' step
   functions, which hold one object in its relocating state, gave one
   at the first try.
 - A rule that must be shown is an item of the brief's Tests list. "When
   a configuration goes, each switch is checked to still change
   something" stood under the house rules, and the hand-back, read
   against Tests, Bar and Deliverables, did not mention it; the main
   session ran the check (each remaining option gives another object).
 - An epoch is a claim about what a worker holds where the word is
   stored. Module 6's says "no body pointer here" and is stored inside
   the wrappers native code calls, where a unit's code is on the C stack,
   and every pause frees; borrowed for code it would free a unit under a
   worker parked twice in one wrapper call. A new thing freed by epoch
   gets its own list of points where the worker holds none of it before
   an existing epoch is borrowed. The brief said "an epoch as module 6
   has them", and a reading of two lines found it.
 - What is on the stack for a whole run is found by reading the entry,
   not the leaves. The brief listed the shared functions a stop could
   find a worker in; `kajo_enter`, the trampoline under all of them, is
   unit code that no epoch covers.
 - A table's readers are found by its accessor's callers, not by the
   path the brief had in mind. "The generated return reads the resume
   table" was true of one of three callers of `resume_entry`; the other
   two index their own module's table with another method's index.
 - A stop that forwards rewrites every place that names an entry, and a
   new holder is a new place. `becomeForward` rewrote the root registry,
   the class table and the heap and never the pending roots, because no
   pending root had named a method before; a publication request's root
   would have named a freed entry after a redefinition. When a module
   keeps an entry across stops in a new kind of holder, list what each
   forwarding and freeing stop rewrites and add the holder to it.
 - A verifier compares with what was written, not only with what would
   be right. A line whose method hashes as its group passed, though
   another request's publication had written it; the bound list keeps the
   group each publication wrote and the verifier fails any other.
 - A settings struct the hot path reads through does not grow. New fields
   of `VMConfig` moved every later field of it and of `VMState`, and 82
   functions differed by an offset; a module's settings go behind one
   reference in a slot that exists. This is "a type that replaces another
   keeps its size" for a type that gains fields.
 - A check by hand is the check a last commit skips. The late-binding
   check on the twelve kernels ran on the commit before the final one,
   which changed the publisher; the tier ran no gate that calls it. What
   a tier does not run is run again on the final code commit, by the
   agent or by whoever verifies.
 - A number a rule read is of the script as it was then. The late check
   took 150 s when the rule compared it with the gate's 180 s and 95 s on
   the final commit; the verdict held at both (83 and 53 percent against
   a bound of 25). Say the commit of a rule's number, and read it again
   when the thing measured changed and the verdict is near.
 - A sanitizer gate that hangs may be a report. ThreadSanitizer's
   symbolizer deadlocked against a concurrent `dlopen` while it wrote a
   race report, in tests that load libraries side by side; the sample of
   the hung process named both. Sample a hung sanitizer run before
   looking for a hang in the product.
 - A fault whose window needs another thread's whole stop is not found
   by a walk that keeps the token: `publishOutsideParticipation`, 0 of
   2000 seeds. A hook that holds the publisher at the one point and lets
   the stop run is its test, 1 of 1.
 - `script` takes its standard input from whatever the caller has. A gate
   that runs `swift test` under `script`, started by hand from an agent's
   shell, failed at once on a socket; by hand it gets `</dev/null`.
 - What a check reads is read after the event that makes the check
   necessary, each time. `serviceRetired` read every worker's code epoch
   word once, at the first retired unit of its loop, and judged every
   later unit by that reading; a unit retired by a stop after the reading
   was judged by words from before its retirement. A reading taken
   outside a loop is stale for every iteration that waits. Found by the
   main session's reading; every gate, seed and sanitizer run had passed.
 - A verifier that checks the input a decision recorded checks the
   decision's arithmetic, not its input. The reuse check compared the
   publisher's own reading of the words with the retirement's epoch, so
   a stale reading passed it. Where a verifier cannot read the thing
   itself, say so beside it.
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
 - A transition that fires on an event never fires for a thing that
   starts past the event. A unit retires in the stop that empties its
   last line, so a unit with no live group never retires, and requests
   that waited for its retirement waited for good (found on Linux). List
   the states no event leads out of.
 - A lesson about a struct covers the structs inside it. A day after "a
   settings struct the hot path reads through does not grow", a field
   more in `VMTestSwitches`, which sits in `VMConfig`, moved 61 functions
   by an offset; the disassembly diff caught it, and the switches went
   behind the tier's one reference.
 - A second system is a schedule perturbation. The Linux gate, run by
   hand before the tier, found two of part 3's protocol faults (a range
   half given out outside participation, requests waiting on an empty
   holder) that the Mac's loaded and sanitized runs had passed. When a
   protocol changes, run the Linux VM pieces before the tier.
 - A by-hand output's time is compared with the final code commit's
   time. The prompt said to run every by-hand check again after the last
   code commit, and the disassembly diff was still from four commits
   before it; one `stat` beside `git log` said so, and the main session
   ran it again (ten functions differ, not nine).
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
 - When new code copies a path, the path's own safety argument is read
   before the copy's. The native wrappers hold a method's raw oop across
   the same three calls as the interpreter's send, with the same root at
   the same time, so "is the wrapper safe" was "is `primitiveSend` safe":
   it uses its method after a primitive that can stop, with nothing
   holding it, in the interpreter too. A hazard read in a copy is looked
   for in the original in the same reading.
 - A fallback's fault is shown through the stress flag that makes the
   fallback's own call, once the two call sites are read to be one. The
   install primitive's allocation inside its stop falls back to a
   collection with the call's three extra roots and no Process's stack;
   `collectAtEveryAllocation` makes that call at every allocation, and an
   Array held only by another Process's temp was freed and its entry
   given to the new MethodDictionary, with no verifier report.
 - A seam that skips a refusal of the product builds states the product
   cannot reach. `VM.forwardMethods` forwards a method whose frame is
   live, which the redefine primitive refuses; a test through it tripped
   an assertion in the object memory. A failure through a seam is read
   against the product's refusals before it is read as a fault.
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
 - A brief's sentence about what a test asserts is read in the test. The
   main session wrote that the native twin "has the same assertion"; it
   added to a tally nothing asserted, and one of its five runs read 0.
 - The same rows past their spread in two A/Bs are said as a pattern,
   whatever the rule reads. `arith`, `ivars` and `st-ivars` at 1 worker
   read 0.7 to 1.8 percent slower twice at equal instructions with
   `interpret` identical; the rule reads "near", and the record says
   twice, which rows, and what was the same.
 - Every column of a table is read before its row is given a cause. For
   three modules `walk` on the iPhone was "the core's clock"; decision
   82's own table had native code at 1.18 to 1.24 of the interpreter's
   instructions there, and nobody read that column. A row slower in time
   is read in instructions, cycles and clock, each against the other arm.
 - A lever's ceiling is read on the product's real code beside the
   kernel it is for. A shared primitive helper takes `walk` to 0.82 of
   its time and the kernel's tests to 0.996: the kasm kernels send
   `at:`, `//` and `\\` as plain sends, and Smalltalk code compiles the
   common ones to special sends that take another way.
 - A number is quoted with its configuration. "The kernel's tests run 15
   percent faster natively" was the full configuration's; the product's
   subset reads 4.7 percent, with more instructions than interpreted.
 - A debugger is a prompt on this machine. lldb waited at 0 percent CPU
   at launch, twice, on what was taken for a debugging authorization;
   an agent counts a path by reading the disassembly, by a kernel that
   does only the event with a base kernel taken away, and by a counting
   build, and a prompt it met is said in the hand-back's first lines.
 - A cost per event is the same everywhere and an excess only where
   nothing pays for it. A native send to a primitive costs 154 to 167
   instructions more on every kernel; `sends` and `alloc` hide it under
   what native code saves elsewhere, and `walk`, which saves little
   else, shows it.
 - A bound's control arm is the starting commit's build, not the
   prototype with its switch off. The prototype's token refresh sat in
   every arm, the control too, and cost `st-closures` a third of its
   cycles; the bound's rows for that kernel were read against an
   inflated control, and the real build's first run under the rule was
   what found it.
 - A check added to a function every slow return passes through is
   measured on the kernel that returns most, not only on the kernel it
   is for. One load and one compare in `nativeContinue` cost
   `st-closures` a quarter of its cycles at equal instructions (cause
   not established) and `walk` nothing.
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
 - A table measured on the working tree is tied to its commit by a count
   that does not vary. The rule's final table ended 17 s before the
   final code commit; the kernel's instructions, run again on the
   commit, were the table's to four digits.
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
 - The counters a run already prints are read before a module is
   briefed around a guess. `kajo test`'s native line had the product
   configuration's 16.7 million native entries a run, against 4045 with
   every method compiled, since AOT 1; decision 91 asked "where does the
   time go" with that line in its raw files.
 - An event count is priced before it is named the cause. The brief put
   the product configuration's loss in its 16.7 million crossings; a
   micro kernel that does one crossing an iteration gave 90 cycles more
   than an interpreted send, a tenth of the run. Multiply the count by
   the cost of one and set it against the whole before a starting
   position is written.
 - "Bound" is not "run natively". 30 million of the kernel tests'
   activations of methods that have native code ran interpreted, because
   a callee runs in its caller's engine. Count activations by engine,
   not methods bound.
 - A rule about sends lists the instruction forms that send. The
   subset's "implementors of the selectors a looping method sends" read
   `send` instructions; special sends, which carry `=`, `size` and `at:`
   in compiled Smalltalk, chose no callee, and four of their fallbacks
   made 89 percent of the crossings. The kasm kernels send those
   selectors plainly, so no kernel showed it.
 - A lever just over a limit is tried one notch narrower before it
   becomes a question. The agent put five special selectors at +2.3
   percent of text to the owner; three give the same gain at +1.55,
   found by the main session's rerun of the agent's own patch in three
   minutes.
 - A list from a profile that passes is evidence, not a rule. Thirteen
   named methods passed at +1.0 percent, judged on the other row; a
   product cannot carry names from a test run. What the list showed (the
   callees are few and small) is what the rule-based form is built from.
 - A cheat's ceiling is run on every row before it is recorded as a
   lever. Decision 92 kept the lean primitive helper as "0.885 on
   `walk`"; on the kernel's tests it traps in every launch. A ceiling
   read on one kernel is a ceiling of that kernel's paths.
 - A rule says what each kind of "near" does to the verdict. N1 ended
   "the lever does not pass on it", written with a near gain in mind; a
   near cost twice on `arith` was read by the agent through another
   clause and passed. What kept the default was outside the rule: the
   row's module was the control's byte for byte (`cmp`), so the arms
   could not differ. Before a near cost is argued, compare the row's
   inputs; and a rule says that a row with identical inputs is a control.
 - A cheat built to bound a gain does not measure its cost. The check
   that let the interpreter enter native code passed registers by memory
   and grew `interpret` by 138 instructions; "costs interpreted `sends`
   32 percent" is that form's price. A rule's cost clause names the form
   it is read on, or the clause fails on the cheat and says nothing of
   the lever.
 - When two rows stand in for the same thing, the rule says which
   decides and why, before the numbers. The kernel's tests and the
   development tests read the same lever at 2.3 and 16.9 percent; the
   threshold sat on the first for no written reason.
 - A lever that moves work to the other engine is read by the crossings
   in both directions. Entering native code at every bound activation
   removed 30 million interpreted activations and made 15.5 million
   crossings back out where there were 1.8, because what native code
   then sends to is mostly unbound.
 - A rule written after the numbers exist says so with both times, and
   says what its author had read. The entry rule's file is 05:51 and
   step 2's rows 03:16; the main session had opened neither the rows
   nor the hand-back.
 - A counter that reads 0 where it cannot be 0 is a failed read, in one
   row of fifty as in all of them. Two of 200 device launches found no
   worker thread and printed `w_cycles=0`; the table's reader took the
   zeros into its medians and the notes said "on every launch". A
   reader refuses a zero in a counter that counts work and prints how
   many rows each column used; "on every launch" is a count, made over
   the rows.
 - The same object linked twice is the control arm of a device block.
   With the arms rotated run by run it agreed with its twin to 0.1
   percent in every block while each arm's own launches spanned 5.6
   percent over two thermal states on the iPhone, so a block that
   drifted from "nominal" to "fair" still decided a 9 percent gain; the
   rule's floor for the spread (1.5 percent), not the control, was the
   bound.
 - A vehicle's rate is measured, not set. The late arms were to publish
   one group every 1.01 ms, the cost of lowering a method; the gap was a
   sleep after each publication and the sleep overshoots 1.75 times, so
   they published every 1.67 to 1.77 ms and "every method in the
   background" ended with 3053 of 3554 bound. At the compile thread's own
   rate the arm read 0.831 where the hand-back had 0.966. Divide the
   run's length by what was published before a bound is quoted.
 - A lever is read in the configuration that showed its gain. The
   interpreter's entry was read with every method bound (768 activations
   to enter) and under a slow background arm (the callees unbound) and
   reported as no gain; with the product's subset bound at start, where
   decision 94 had read it, the product form reads 0.934 and 0.854.
   (Decision 97: the 0.934 was over an arm that still made the check;
   forms that turn off whole read 0.970 and 0.872. The lesson stands,
   the number does not.)
 - A bound that arithmetic gives is written before the arms are run.
   Lowering every method costs 3.5 s of CPU and native code saves at most
   1.8 s of a 5 s row, so no arm that compiles everything could gain in
   CPU there; twelve arms were run to learn it.
 - Read the control as a candidate. The best row of the policy table was
   its control, every method bound at start with nothing compiled at run
   time (0.653, 798 crossings); what it says is that code kept across
   launches beats any choice of what to compile during one.
 - A sampler sees only what reaches its sample point. A sample at the
   budget check never has a method with no send and no back jump as its
   current method, and those are what the crossings are made of; and the
   set built from it did not follow special sends, the fault decision 93
   had found in the subset rule. A new rule about sends is read against
   the list of instruction forms that send.
 - An instruction ratio between two builds of different layout is checked
   on a kernel the change cannot touch. Two aligned builds that differ by
   a check at a send read 1.47 in instructions at 1.01 in cycles on a
   kernel that makes one send. Before a cost is given to a check, read
   the send path's disassembly in both builds.
 - An off arm is read in the patch before it is a control. The main
   session measured the interpreter's entry on over off in one binary
   (0.934) and recorded it as the gain; the patch's first lines said the
   off arm still made the decision, a call at every activation. With
   forms that turn off whole the same ratio read 0.970. "Check that an
   A/B switch switches" has a twin: check what the off side still does.
 - A gain is read two ways and the rule asks both. The entry read 0.948
   over the base binary and 0.970 over its own binary with the entry
   off: the form's binary ran 2 percent faster with nothing on, with the
   dispatch loop identical byte for byte, in a rebuild too. Either ratio
   alone would have been recorded as the entry's.
 - A feature can ride a branch the hot path already has. The cache's
   miss and the primitive slot's test each carried an entry into native
   code with `interpret` unchanged, shown by hashing the symbol's bytes
   and relocations in every build; a call added after the inline
   activation (form B) moved the whole loop's registers. Look for the
   branch that is already there before a check is added.
 - A form that pays where it cannot gain reads as no gain. The first
   miss-path form sent 27.5 million activations out of line and entered
   8.5; the other 19 million were sends made inside native code's own
   slow paths, where no entry happens. A counter of the declined, with
   where they came from, is read before a null result is believed.
 - A lesson is a clause of the next rule or it was not learned. Decision
   94 said a row whose inputs are identical is a control; the entry's
   rule, written a day later by the same hand, had no such clause, and a
   form failed its cost clause on a kernel where the entry fires 0 times.
 - More instructions in fewer cycles is one machine's trade. The entry
   on ran 13.6 percent more instructions in 3.3 percent fewer cycles on
   the Mac; the iPhone's clock fell when native code raised the
   instruction rate (decision 82). Such a gain is not carried to a
   device by argument.
 - A prompt one tool met blocks every tool that asks the same service.
   lldb waited on a prompt in decision 91; a day later `sample` waited
   too, the gate scripts' test failed two checks on any commit, and
   nothing had connected the two. After a prompt is met, list what else
   the gates run that asks for the same thing, and read the process list
   for since when (the authorization process had been alive 22 hours).
 - The order of a gate's own lines can show a cause that counts cannot.
   A test that read zeros 1 time in the tier and 0 of 4 times by hand had
   another test's start two lines above its zeros; the two shared three
   tallies under one key. Decision 58 had the same lesson; a test added
   by a later module reused the helper and its globals. A helper that is
   reused takes its tallies as an argument.
 - A limit suspected in a dependency is read in the dependency's source,
   at the pinned version, before a test is built for it. A 512 MiB code
   half against an arm64 branch's 128 MiB reach looked like a fault;
   cranelift-jit reserves a veneer for every branch and the worry took
   ten minutes of reading to end.
 - What a product links is read beside what its signing lets it do. The
   distributed `kajo` grew 3.1 percent by a front that its hardened
   signature refuses the memory for; the gates passed because the refusal
   is a line and a run that goes on interpreted.
 - A bar in instructions is a 1-worker bar. At 8 workers one binary's
   three launches spread 1.5 percent in instructions on `alloc` and
   `walk`; "within 0.1 percent" cannot be read there.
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
 - A before and after whose arms end at different points of a queue is
   not of equal work. The verifier's old place published 3599 groups a
   launch and the new one 3104 to 3126, because the faster run ended
   before its queue did. Read the work counters beside the thing
   measured before a ratio is taken.
 - A forcing test for "a fault here is caught" can find the fault. The
   test of the lowering's panic catch needed a line that does not parse
   and found that the refusal's own message cut the line inside a
   character and aborted the process. A message built from untrusted
   text cuts at a character's boundary.
 - What a verifier may want to run again is said before the cleanup. The
   verifier measurement's image and module were removed as large builds
   and the main session could not repeat it. A hand-back names the
   measurements that cannot be repeated from what is kept, or keeps the
   script's inputs until the record is written.
 - A design draft is written after its facts file. The first draft of
   the foreign-function interface said a worker leaves the VM for a
   call, a binding is a method with no body and a package names its
   library; the code has no such leave for a primitive, a method with no
   body already means a signature, and no package manifest exists.
 - A time in a note is read from a clock or left out. The main session
   wrote hours it had guessed over the owner's answers; a downloaded
   file's own time showed they were wrong by more than an hour.
 - How much is measured before building is the owner's to set, per kind
   of work. After five measuring parts on the native tier the owner said
   the usual JIT techniques need no experiment each; the checks that
   find faults stayed, the rules that may refuse to build went.
 - A row whose inputs are fixed at compile time is a floor, not a price.
   The own trampoline's 1.3 ns over a direct call had its arguments
   placed by hand; placed at run time from a signature, as libffi places
   them, it was 3 to 4 ns. Give the cheap arm the work the dear one does
   before the two are set side by side.
 - A threshold its author picked is said as picked when it decides by a
   hair. "More than one primitive send" refused libffi by 2 ns on one of
   two functions; the record gives the letter's verdict, then what the
   letter does not weigh, and asks.
 - A signing property is checked on a signed binary, with the same
   binary signed without it as the control. `new-check` signs the
   checkout's `kajo` with the entitlement and without: the first must
   compile into memory and the second must be refused. A test that reads
   the script's lines shows only that the lines are there.
 - A failed wait's history is one grep over the margins tables kept in
   `~/kajo-scratch/`. The session-open wait read 0.02 to 0.61 s in fifty
   tables and 6.6 s once, then no reply at all in 30 s: a wait with no
   middle is something that did not happen, not something slow, and a
   longer bound would not have met it.
 - A participation holds off a stop, not the relocator's epoch frees. A
   brief let the compile thread read a Symbol's body "inside a
   participation"; the thread keeps no epoch word, so a block the
   relocator evacuated can be freed under the read. A thread with no
   epoch word reads only what is pinned for good, and a brief's safety
   sentence names the protection it leans on.
 - A model with one of a thing cannot show what needs two. The native
   tier's model has one group a unit, so a unit that retires while its
   batch is still being published was outside it; the random programs
   with a replacing thread found it under `stopEveryPoll`. When code
   loops over N where the model has one, say which claims need two.
 - No native send is not no native code. "The Smalltalk kernels ran no
   native send and their time is the interpreter's" was read off
   `nativeSends=0`; `st-ivars` ran 26 percent faster through 22 433
   hand-overs at a poll. A sentence over three rows is read on each
   row, and an engine's share is counted at every way into it.
 - A new suite's sanitizer run by hand is read for its margins, not only
   its exit status. The compile thread's tests passed under the loaded
   sanitizer by hand, and one of them read 512 of 600 s in the tier.
 - An interruption of the main session's turn ends its background agent
   and whatever the agent runs. The owner's interrupted message stopped
   a build agent's tier in its `fuzz` gate, three hours in. After any
   interruption, read what was running (the process list, the last line
   of `gates.log`) before the next message, say what stopped, and
   restart the agent with what its files already show.
 - A test of "a thread acts while a program runs" is run in a release
   build before the tier. Three new tests passed every debug and
   sanitizer run by hand and failed 3 of 3 in `test-release` and `soak`,
   where the program ended before the compile thread's first batch. "A
   fixed amount of work is a clock at the build's speed" was a lesson
   already; the release build is where that clock is shortest.
 - A ceiling over independent tries is read as a rate, not as "0
   failed". A suite that takes seeds until one does the thing took 73
   to 285 of its 300 in six runs: a mean of 143, so about one run in
   eight passes the ceiling. Five passes of five said "fixed".
 - "Count it where X leaves for Y" needs the list of ways X reaches Y.
   Native code reaches a primitive method through a slow path that runs
   it and goes on, never leaving, so no primitive method was ever asked
   for and its sends took the slow way for the whole run. The counters
   on the run line said so before anyone read the code.
 - An entry into compiled code pays only when the code stays there.
   With every method compiled in the background the entry at a send made
   `st-sends` slower than interpreted: 13 million entries into a callee
   whose caller was still interpreted, each leaving at its return. Read
   the leaves beside the entries, in every mode the feature is on in.
 - A bar "inside the start's own spread" at equal instructions is a bar
   that where the code lies can fail, in either direction: the entry's
   code read 2 percent faster with the entry off in decision 97 and 1
   to 3.4 percent slower in part 3a, the dispatch loop byte for byte
   the same both times. Such a bar names the control that tells
   placement from code (two layouts of one commit) before the A/B runs.
 - An edit anchored on a heading the file has many of lands at the
   first. An agent's bullets for "What is not met, said first" went
   into a section two parts old. Read a doc commit's hunk headers for
   where each hunk landed, and check that the text before the new
   section is the start's.
 - A cost at equal instructions in identical code is tested both ways
   round: the new build with its loop moved back, and the old build
   with its loop moved to the new address. Part 3a's 1 to 3.4 percent
   stood a day as "cause not established"; a dead function that put
   the start's own `interpret` at the head's address made the start as
   slow as the head. The second arm is what tells placement from
   something in the new code nobody has found.
 - The A/B's alignment flags align a function's blocks from its start,
   not the start. `interpret` at 32 mod 64 against 0 cost `sends` 3
   percent in aligned builds, and the part after read 1 to 3.3 percent
   faster than its start for where its loop landed. Before an A/B is
   read, print the hot loop's address mod 64 on both sides; a gain can
   be placement as a loss can.
 - The build that is measured is not the build that ships. Every row
   of the placement finding is from `-enable-testing` builds with the
   alignment flags; the plain release `kajo` has its loop at 12 mod 64
   and no row says what that costs. A finding about layout names the
   build it was read in and is read again in the product's.
 - A test that asks once for something whose refusal says "try again"
   waits for nothing. The tools tag test asked for a class removal
   once, another Process held the class, and the wait ran out with the
   reason in its own failure line.
 - A margin that grows three tiers in a row is a failure with a date:
   `aSessionsProjectRebuildsTheImageItEdited` read 251, 262 and 290 of
   300 s. THIN is read against the earlier tiers' values, not only
   against the bound.
 - A finding about an address names the property it varied, and varies
   it twice. Decision 105 read `sends` 3 percent slower with the loop at
   32 mod 64 than at 0; the next tier's A/B had the same two offsets and
   read 1.000, and two more builds at 0 and 32 read 0.999. Two builds
   that differ by one layout show that the layout matters, never which
   property of the address does.
 - Arms meant as several places are checked for what they share. The
   four padded builds of the product each moved the code by 4 mod 16
   and put the loop at 0 mod 16; they agreed with each other within 0.2
   percent on five rows and differed from the unpadded build, so "five
   places" was two. Print each arm's address mod 16, 64 and 4096 and
   the shift of everything behind it before the arms are called apart.
 - A pin moves the luck, it does not remove it. Both pins tried made
   `alloc` and `closures` 1.6 to 2.9 percent faster and `arith` and
   `floats` 1.1 to 2.6 percent slower in the product's build, 0.997 and 0.996 by
   the geometric mean over twelve kernels. A rule of "no row slower" is
   the right one for a default and it rejected both.
 - An edit to the command-line tool moves the VM's code. `kajo`'s own
   objects link before `KajoVM`'s, so step 3, which touched no VM file,
   moved the main loop 7164 bytes, and the product's `sends` and
   `alloc` read 2 percent faster and `arith` and `floats` 1.3 percent
   slower at equal instructions. A change with no VM file in it can
   still change the interpreter's speed; read the loop's place on both
   sides first, and in the product's form, which no gate measures.
 - A default that may fall back has a gate that fails on the fallback.
   `kajo test` runs interpreted, with a line, when it cannot compile,
   so every test passes either way; `jit-default` asserts both
   summaries say `engine=jit-hot`. Without it a missing library would
   turn the default off and no gate would say so.
 - A binary that finds a library by its own place is tested from every
   place the gates build it. The engine tests passed from `.build` and
   five failed from a sanitizer scratch path outside it, where `kajo`
   found no lowering and fell back as designed.
 - A counter that is to show one Process met compiled code is that
   Process's own. Six protocol tests asserted that the VM's count of
   entries into compiled code rose after a loop was forked; with the
   tests' low thresholds 67 to 139 methods were bound by then and every
   evaluate of the session raised the count, so the tests would have
   passed with the forked loop interpreted. Whether a worker is inside
   native code is a word of the worker (its code epoch word); the main
   session's scratch patch read it and found the loops inside, 18 of 18.
   Before a counter is taken as evidence, list who else moves it.
 - An entry at a send does nothing for a frame that is already running.
   A loop that started interpreted in a method that was compiled
   meanwhile ran interpreted for 60 s beside twelve busy loops, in 2 runs
   of 3 (alone it left at its next poll); the tests then warmed the
   method and forked the loop after. A test that waits for a running loop
   to reach its compiled code tests the hand-over at a poll, which is
   another path with other conditions.
 - A margin that grows tier after tier is run alone, in the same build
   and beside the same load, before its cause is briefed. The long-chain
   test's 714 to 1016 s under the loaded sanitizer were 156 s alone with
   149 s of the workers' CPU: the rest was the four test processes beside
   it. And the round trip's 117 s quiet stretch, briefed as a String
   copied once a line, read 2.6 s alone before the change and 2.6 s
   after.
 - A reader's "nothing calls it" is checked against the attribute on the
   function. `randomProgramsResumeAcrossEngines` had no caller because it
   is itself a parameterized test; a step of the brief was built on the
   fact and came to nothing.
 - Moving checks into one shared function changes their order, and the
   order is behaviour. With the JIT's settings read first, a bad
   `KAJO_JIT_TICKS` makes `kajo test`'s default fall back with a line
   where it stopped `kajo` before. When refusals move, list each one's
   outcome before and after for every caller.
 - A request never sent at full size has never worked at full size.
   `test.run` of the kernel's 271 tests through the protocol passes every
   test and never replies, interpreted too; every test of the protocol
   ran a subset, and a memory measurement was the first to ask for all
   of them.
 - A bar of the form "adds no more than N" is read with the base's own
   number. The JIT added no wake-up to an idle serving target, and both
   arms woke 37 times a second on a 20 ms timed wait in the target's
   main loop that is older than the module.
 - A stress run is of the tests' final form. The agent's run under a
   preemption at every poll was of tests it then rewrote, and three of
   its four failures were the first form's waits; the final form, run by
   the main session, passed 10 of 11.
 - A rule of the form "the same place again is the same instruction
   again" is read against every kind of instruction that reaches the
   place. Step 0d's fix for a lost step remembered the pc of the poll that
   cleared the step's fresh state and took a later poll at that frame and
   pc for the same poll run again after a preemption. A send's poll is
   rewound and its pc is not met again without another poll; a backward
   jump's poll is not rewound and comes round to the same pc with no poll
   between, so a Process suspended in a loop with no send and then stepped
   never stopped (0 of 3; the start 3 of 3). The agent's forcing test
   stepped through sends only; the main session found it by reading and
   a scratch test. A fix for a stress flag's failure is run once on the
   plain cases beside it, one of each kind.
 - A hand-back's "nothing is running" is a `ps` of the session's
   children, not a list of names. The agent's check named thirteen
   commands and missed three `until grep ...; do sleep 10; done` loops of
   its own, five hours old, waiting for a line that never came (the
   bounded-wait lesson, again).
 - What a launch does before its window is priced before a default turns
   it on. The JIT's set-up read the image a second time and every
   method's facts before the first frame, 130 ms, and the default's rule
   failed first on that. A new step of a launch goes into the launch trace
   with its own name before it is measured.
 - A test that drives a registry keyed by the running Process runs in a
   Process of its own. A kernel test called the protocol's request runner
   in its own Process; run through `test.run` that Process was the
   request's, its pending entry was replaced, and the whole kernel's
   `test.run` never replied in a serving target.
 - A brief's broken variant is one somebody has seen fail, or it is said
   as a guess. Step 0a's brief named the entry off as the run in which a
   forked loop stays interpreted; the loops reached compiled code at a
   poll and the run showed the reverse. The agent found the run that does
   fail (a fork that runs no loop).
 - A control's spread from the halves of six launches is two medians of
   three. The interpreted session's six launches missed 57 to 76 frames
   and its halves differed by 1, so a clause with that bound failed on a
   difference of 2.5 frames. Print an arm's own range beside its control
   spread, and say which clauses a verdict rests on (here the first
   frame, 125 ms over a bound of 20).
 - A percentile that equals its launch's median is a constant of the
   launch, and medians of such constants compare launches, not arms.
   Typing beside the storm read a p99 of 6.3 ms against 2.9 and failed
   its clause; in 11 of 12 launches the p99 was within 0.4 ms of the
   p50, and the p50s spanned 1.3 to 7.1 ms in both arms (a typing timer
   of exactly six frames). Print p50 beside p99 for every launch before
   a tail is compared, and give a periodic load a period that is no
   multiple of the frame.
 - A count of launches hides their order. "Five of the ten launches
   under the JIT started late" were the 5th, 13th, 21st, 29th and 37th
   of the block, every eighth, and a round of four launches put each of
   them on one arm; forty launches in another order had every eighth
   late whichever engine was asked for. Print a row's values in launch
   order, with their positions, before a count of them is given to an
   arm.
 - A control with two modes has no median. Beside the storm the
   interpreted scripted session took 4.4 s in three launches and 12 s
   in three, and a clause compared the median of the six with an arm
   that always takes 4.0 s. Print the window's length beside anything
   counted in it, and say a control that falls in two groups before its
   median is read.
 - A rule run again takes what its first run taught as clauses. Decision
   108 recorded that a bound from the halves of six launches is two
   medians of three; the next brief said "the rule decides again, as
   written", and two clauses failed by 0.5 frames between arms whose
   own launches span 5 to 19. The main session wrote both. This is "a
   lesson is a clause of the next rule or it was not learned" for a
   rule that is run a second time.
 - One step made into two has a state between them. The engine's word
   is the JIT's while the set-up's second half is still to run, so a
   run whose image did not load, and never ran it, says `engine=jit-hot`
   on its summary. When a step is split, list what is printed between
   the halves and what is printed when the second never comes.
 - A deadline whose history reaches three quarters of its bound runs
   out one day, and a table that marks THIN at 0.8 never marked it. The
   shared-objects test's wait read 127 to 442 s of 600 in forty-nine
   loaded sanitizer tables and ran out in the fiftieth, with nothing in
   its line to tell late from never. Read a margin's largest kept value
   and its spread beside its mark; and a wait that gives up prints
   where each thing it waited for stood.
 - A failure counted alone is counted without what made it. The same
   test alone under the sanitizer beside twelve loops takes 112 s, a
   third of what it takes beside the other shards; 0 of 3 on each
   commit said the diff did not cause it and nothing about how often
   the gate will fail. ("A failure seen only in the full suite is
   reproduced with the suite's load", again.)
 - Shown, where decision 108 guessed: a typing timer of exactly six
   frames samples one phase of the frame for a whole launch (twenty
   launches read p50s from 1.2 to 8.3 ms, 18 of them within 1 ms of
   themselves), and at 6.156 frames every launch reads 4.4 to 4.5 ms.
 - A verifier's expectation is checked against the start too. The main
   session's rule expected an explicit `--jit hot` whose region is
   refused to stop; it goes on interpreted, since decision 98. Run the
   start's binary for what a rule expects before the head is judged by
   it.
 - A rule that takes a path is run with the spellings a person types
   before it is called built. The save path's tests gave every folder as
   a temporary directory's clean absolute path under a real home, and the
   tier passed; the main session's first rows by hand failed three ways
   (`HOME=/` stopped every run, `--saves ./x` was refused, a folder under
   a linked parent could not be made, as under `/tmp` on the Mac). A
   trailing slash, `.`, `..`, a repeated slash, a relative path, a home
   of `/` and a parent that is a link are rows of the first test, and a
   brief that takes a path says how the path is read.
 - A default nobody asked for never stops a run. The command line's
   default save folder was checked at start as an explicit `--saves` is,
   so a program that saves nothing did not start under `HOME=/`. What a
   person named may stop with its reason; what the host chose for them
   fails only the operation that needs it, as a value.
 - A protection is on the thing it protects, not on its path. "The save
   folder may not be a link" was built as "no missing component is made
   under a link", which refused every folder under `/tmp`. Say which
   object a rule is about and test one level above it.
 - A list of what a name may not hold is read against what the next
   reader of the name does with it. `/` and NUL were refused and a name
   with a newline was saved as a file; a name that is listed, logged or
   shown is refused its control characters. The rule was the brief's, and
   the brief was the main session's.
 - A check's scripts are kept and run again on the fix, the first run's
   outputs and binary put aside first. The same three scripts, unchanged,
   read the follow-up in two minutes, and the rule's addendum had said
   beforehand which rows had to change and which had to stay.
 - An arm that finishes its background work sooner is measured on another
   machine state from then on. Under the hot JIT the type checker's
   whole-image check ended two seconds sooner, the process went idle, and
   macOS ran the app's main thread on efficiency cores from the next key
   (colouring a key 0.5 ms on a performance core, 3 ms on an efficiency
   core, in both engines); "typing is 1 ms slower under the JIT" was 38
   more keys of 200 typed after the check. Read each event's core kind
   (the thread's P and E nanoseconds) beside any main-thread latency on
   Apple silicon, and compare arms at the same phase of the workload.
 - A control is an arm that differs from its twin in nothing the cause
   could be. The interpreted arm that typed after the check was taken as
   the plain interpreted arm's control, by the agent's rule and by the
   main session's; their difference was the cause itself and the rule
   written first read "not reproduced". Before an arm is named a control,
   say what it differs in and why that cannot matter.
 - A row called idle is read for what the image itself starts. The
   typing rows on an "idle Mac" ran the type checker over the whole image
   on a background worker for 4.6 to 6.6 s of an 11.5 s window; two
   modules compared engines on that row without saying so.
 - A rule AGENTS.md states is kept by a test or it is one path's habit.
   "Measurement modes hold an activity against App Nap" was true of
   `kajo-frames=` alone; the shells' modes held the display assertion
   only, found by a reader of the code weeks later. The modes hold it
   now and a test asks.
 - Every row of a rule is launched once, in one arm, before the rule's
   time is stamped. The default's rule made a typing row wait for the
   type checker beside the storm; nobody had run that row there, the
   checker's Process sits below the storm's and never answered, and 36
   launches each waited out 150 s: a third run that read NO with no
   clause reading no. And a rule says what a block does to the verdict
   when every launch of every arm fails alike before the thing measured:
   it measured the row, not an arm.
 - A driver stops a block whose warm-up fails the way a launch would,
   and says so. The warm-up of the block above ended at the same 150 s
   wait; the driver went on for 93 minutes of a 148-minute run.
 - A prompt that says "save `env`" saves the session's secrets. Twenty-two
   gate runs' `env.txt` files in the scratch directory held the desktop
   app's session token, because the main session's prompts asked for the
   whole environment where the lesson asked for `PATH`. A record of the
   environment names the variables it keeps (`PATH`, the tools' versions);
   and a rule about secrets is checked by a grep over the kept files, not
   by the sentence that states it.
 - A bound taken from an arm's own range cannot fail when the range holds
   an outlier. Beside the storm six launches of 36 had a p99 of 45 to
   104 ms where thirty read 4 to 5, so the p99 clauses' bound was 52 ms
   and they read YES whatever the engines did. Say such a reading as
   "could not have read NO", and next time write the clause on a
   quantity whose launches agree (the median over pooled keys did: range
   0.04 ms).
 - A default is flipped per platform where the platforms differ in what
   they carry. `hotByDefault` true on iOS would have made every launch
   there fall back with a line; the constant is true under `#if
   os(macOS)` and the test asserts it where it runs.
 - A rule that decides a JIT's default has a row in which the JIT
   compiles. Part B's two rows launched an idle Sample: the hot arm
   lowered 0 methods in twelve of twelve launches, so the YES priced the
   compiler at rest (8.3 ms of set-up) and said nothing of an app at
   work; the round trip, where 401 methods were lowered, was reported
   and decided nothing. Before a rule's time is stamped, read one
   launch of each row for the counter of the thing the rule is about.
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
 - A trial uses the path the product really has. The Kajo app keeps its
   checkout under `Application Support`, a path with a space; the agent
   built the generated project over such a path, where a quoted linker
   flag held, and found on the way that `dist.sh checkout` splits one.
 - Where a build system puts code decides who finds it. With Xcode's
   debug dylib on, a force-loaded static library lands in
   `Sample.debug.dylib` and a lookup in the main executable finds
   nothing: the app fell back with `fallback=no-lowering` and ran. Read
   which file of a Debug product holds a symbol before a lookup is
   written against it.
 - A rule built at one way back into compiled code is read at every
   other way back. The poll after a stop was given "leave when any group
   was unbound since"; `nativeContinue`, which every other wrapper
   answers through, still goes on inline whenever the line names a
   group, the old one or a new one. List the ways compiled code goes on
   after a VM call (the polls, `nativeContinue`'s three answers, the
   early answer, the native return) and say for each what it reads.
 - A model step that stands for several code paths names them. The
   model's wrapper is a poll and resumes through the group the line
   names; the code's other wrappers go on in the code they are in. Where
   "go on" means two things in the code, the model has two steps, or the
   doc says which one it has.
 - A scheduled run that finds nothing to measure says so first in its
   summary. The weekly run read the devices as "available (paired)",
   asked for "connected", measured none and wrote "devices: none
   attached" in a log; its summary showed a table of passes.
 - An archive is stripped in the link that uses it, not on a copy.
   `strip -S` kept the lowering's eight entries and took 17 MB off; the
   generated app's link then failed on duplicate Rust symbols.
 - After a protocol gains a way out, every held seeded variant is
   searched again. A poll that leaves after an unbinding stop took
   `nativeReuseOnStopEpoch` from 22 hits of 200 to 0, because the leave
   stores the word the variant needs stale.
 - A rule's rows are long enough for the clock that reads them. Three
   rows of the inlining default's rule ran 0.4 to 0.75 s and were read at
   10 ms, and a cost clause failed on 0.52 against 0.51 s and on 0.77
   against 0.74. A bound of 1.5 percent needs a row of some seconds or a
   finer clock; write the row's length into the rule.
 - A share of events is not a share of time. Inlined sends were 18
   percent of the sends compiled code made in the kernel's tests and
   bought 1 percent: one
   inlined send saves about 3.7 ns, because a native send to a leaf
   method was already at most about 8 ns. Price one event on the micro kernel
   and multiply by the row's count before the row is run.
 - A cost accepted as layout is read again one module later and both
   readings are kept. `st-closures` at 1 worker read 1.021 in part 1a and
   0.979 in part 1b at equal instructions, the loop at the same offset in
   a line both times.
 - A broken variant that does not fail names what already holds. The
   inlined send with no room check answered right 3000 calls deep: the
   stack's guard word and the frame's reserve absorbed it. Such a check
   is recorded as argued, and the variant stays by hand.
 - A tally under a key is a tally. The inlining suites took the hot
   suites' count through a shared key, and the test that reads the
   source for shared tallies does not see keys; the first tier's soak
   did.
 - Every new `unsafe` expression is typechecked by `just ios-check` and
   `just apps` before a tier, Darwin call or not: seven markers that
   PATH's toolchain accepts and Xcode's asks for cost the first tier two
   gates.
 - A line that says where a target stood turns "no reply" into a lead
   the first time it prints: the fourth no-reply of a serving target in
   four modules named a Process ready at a call for the main thread that
   no main turn ran.
 - A counter on a path the VM answers 60 million times a run is priced
   at that count, in the plain build. Step 0's tally of calls into the
   VM sat in the wrappers every such call passes: as a count it made the
   part's code with every switch off 3 percent slower than the start on
   the kernel's tests, and as a test of one pointer it cost
   `st-closures` 31 percent of its cycles at equal instructions. A
   count that is by hand lives in wrappers of its own that the table
   holds only when it is asked for.
 - A default's rule has an arm that is the new code with every switch
   off, read against the start's binary. That clause, and nothing else,
   found the tally's cost: every candidate was being compared with an
   off arm that was itself slow.
 - A candidate can cost a row on which it does nothing. With the
   special sends on, `st-sends` makes none and ran 8 percent slower: its
   compiled code grew from 16 to 40 KB. Read the code bytes beside the
   time on every control row.
 - Whether a cost on a short row is paid once a launch or every loop is
   read, not argued: the worker's own instruction count beside the
   compile thread's CPU. The main session suspected its rule's 0.38 s
   row of pricing a longer compile; three launches an arm said the
   worker ran 10 percent more instructions and the compile thread 6 ms
   more of a 40 ms difference. The check took a minute and came after
   a paragraph of doubt had been drafted.
 - Suites whose tests take the main thread sit under one serialized
   parent suite. Four no-replies of a serving target in four modules,
   each counted 0 of 3 alone, were a neighbouring test waiting on the
   main actor; a seam that holds the main thread for N seconds made the
   failure with its own line on the start, 1 of 1.
 - A test of a switch sets every switch it reads. The commit that turned
   the forms on by default failed the special sends' tests, whose counts
   had been written with the forms off by default.
 - A gate that got faster is explained from its own file before "why is
   not established" is written: the compile lines and the tests' own
   time said two of three were warm builds.
 - What is paid once a launch and what is paid every loop are told apart
   by a row ten times as long, not by the compile thread's CPU. Decision
   117's "at most a fifth is once a launch" counted 6 ms of compiling
   where the last publication came 11 ms later; the long row gave both
   answers in three minutes (the forms 0.997, the special sends 1.112
   with 17.7 instructions more an iteration).
 - A hunch about generated code is tried in a scratch build of the
   generator before it goes into a brief as the cause. "The slow block's
   blocks are not marked cold" took ten lines and ten minutes to refute:
   other bytes, the same instructions.
 - Code nobody runs can cost the code beside it. With the special sends
   on, `st-sends` made none and ran 17.7 instructions more an iteration:
   the whole send, emitted in every special site's slow block, gave the
   function's two parameters more uses, the register allocator split
   their ranges, the copies landed on the hot path and one split took a
   callee-saved register, which with no shrink-wrapping is a frame on
   every entry. A rare path in a hot function is one tail call of a
   shared function; and a count from the counters is matched by a walk
   of the disassembly along the path taken (17.67 against 17.7) before
   a cause is named.
 - The system's tools can change under a tier. Xcode updated itself at
   02:38 (27.2 to 27.3) between two gates of one run, and the device gate
   failed three hours later on components the new Xcode had not yet
   installed, while the gates that build for the Mac passed on it. A gate
   that calls `xcodebuild` or `devicectl` is read for the tool's version
   before its failure is read as the code's, and the kept record of a
   run's tools is written at its start and at its end.
 - A margin called growing is read in every kept run of its present
   form. "94, then 161, then 200 seeds since the default changed" was a
   suite that had read 200 twice a part earlier; six runs read 94 to 258
   of 300, which is a rate near the ceiling, not a trend.
 - A rule that decides a default cannot be run on the commit that flips
   it. "Run again on the final code commit" was not kept by the letter:
   the block ran on the commit before the flip, whose arms spell out
   every switch. The rule says which commit its block runs on, and
   whoever verifies launches the flipped default with nothing set.
 - A suspect a brief names is forced before a fix is built around it.
   The brief asked for two tests to be nested under the serialized
   main-thread suite; held for 70 s, the main thread did not make their
   `session.open` wait at all, and nesting them would have fixed nothing.
 - A block that decides a default is run on code every gate's compiler
   has seen. Part 3's rule ran, the defaults were flipped, and then `just
   ios-check` (Xcode's compiler) asked for two `unsafe` markers PATH's
   toolchain had passed: a code change after the block, so the block ran
   again and named another default. The typechecks of every toolchain
   (`just ios-check`, `just apps`) come before a rule's block, as they
   come before a tier.
 - A tie-break at the measurement's resolution gives a verdict that
   depends on the block. The blocks compiled with their method gain 1.3
   to 2.1 percent of the kernel tests' wall clock; "the fewest switches
   within the bound of the lowest" read them outside a bound of 0.015 in
   one block (1.021) and inside it in the next (1.013). Both blocks agree
   on every number that matters; the record says the gain and that the
   clause, not the gain, moved.
 - When a version moves every byte of an object, the comparison is of a
   scratch build with only the versions and the new constants put back.
   `kajo aot`'s objects differed from the start's in 3.7 to 12.6 million
   bytes (the interface version, the layout hash, and so every method
   hash and the groups' order); with the versions put back they were the
   start's byte for byte. A brief that asks for "byte for byte" beside a
   version change asks for this form, and says so.
 - Compiled code may read storage of the VM that only stops write, when
   no poll lies between its loads and the storage's address is loaded
   again at every use. The class table's seven writers each run before
   the VM, after it or in a stop, so `class_of` reads it with three loads
   and no new word of the worker; the list of writers, with file and
   line, is written and committed before the read is built.
 - A suspected hazard is closed by reading the accessor it would go
   through, before it is written down. The main session read the added
   blocks' code as a header read of an unpinned object from a thread with
   no epoch word, and as a publication that skips the republication
   wait; `headerWord` reads the entry table, which is never freed, and
   the publication makes that wait for every member. Two findings that
   were not findings, each a ten-line read.
 - An item of the brief's Tests list that was built narrower is said as
   narrower. "A class defined and removed between two reads" became a
   table grown by a thousand classes, and "the store table with this
   part's shapes in it" a table made with none of this part's flags;
   neither was wrong and neither was said. Whoever verifies reads each
   test's name against the list's words.
 - What a form leaves of a call is the next lever's ceiling. With the
   primitive forms a `byteAt:` still costs 142 instructions and 17
   cycles an iteration of its micro kernel, most of it the send around
   the form; times the forms' 13.9 million answers that is about 2
   percent of the kernel's tests, which is what the same forms at an
   inlined site could buy at most.
 - What compiled code has folded into it is in the method's hash, or it is
   read each time. Part 4's first closure form wrote the block method's
   oop into the code, and `nativeMethodHash` covers the literals of
   `push_lit` and `send` only; a method recompiled from the same source
   into a reused entry matched the old code, whose closures then ran a
   freed block method. When a form folds a new kind of value, the first
   question is which word of the hash changes when the value does. After
   the fix the main session listed every literal the lowering folds; the
   three left are covered.
 - The gate that found it asks for what no test asked for. The part's
   suites, fourteen random configurations, the verifiers at `all` and 810
   launches of the rule's block passed over the fault; the kernel's tests
   with every method compiled (`native-jit` under `--jit all`) hung on it,
   because only there is a method recompiled in a reused entry while its
   old code is bound. A part that changes what is compiled runs `kajo test
   --jit all --verify-level all` by hand before its rule's block.
 - A bound taken from a range widens as launches are added. The rule's
   bound was half the range of the twins' launches; pooled over two blocks
   it went from 0.0163 to 0.0326 because of one launch of 3383 ms, and a
   difference of 1.8 percent in each block (1.3 to 2.6 in the five blocks of
   parts 3 and 4) read as a tie. More evidence must not make a clause looser: a bound is a
   spread that does not grow with the count (the quartiles, or a fixed
   number), and the clause for "near" says which.
 - A gain over the twins is also said over the start. The twins are the new
   code with its switches off; here they read 0.8 percent more CPU than the
   start on the kernel's tests, so a default 1.0 percent under the twins is
   0.2 percent under what the part began from. Both ratios are in the
   record, the one over the start first.
 - A long gate run is started detached from the session that asked for it
   (a session of its own, its standard input `/dev/null`, its pid in a
   file). A build agent's login expired and the tier it had started as a
   child died with it, 59 minutes in; started detached, the next two ran
   to their ends.
 - Xcode's optimizing build of the frameworks is a compiler no other gate
   runs: `new-check` failed on a warning ("will never be executed") in a
   by-hand counter that PATH's toolchain, `just ios-check` and `just apps`
   all passed. A part that adds Swift to `KajoVM` runs `just new-check` by
   hand before its tier, as it runs the other two before its rule.
 - A first call is a path of its own. Every test of the C bindings called
   a plain binding twice or more; the first send of an overridden one ran
   the override twice and answered wrong. Where a call resolves something
   on its first use, each test shape (super, `perform:`, two workers at
   once, a removal) is run on the first use and on the second, and both
   answers and the count are asserted.
 - "Send it again" re-runs whatever the selector finds now, not what was
   running. A fallback that has to retry calls the method it is the
   fallback of, by the method.
 - A value replaced in a table may be in use by a reader that let the
   table's lock go. The winner of two makers is the one already there and
   the loser throws its own away, which nobody has read.
 - Release after marking, never before: free, close and unlock take the
   right to do it in one step first, and a termination between the two
   then leaks, which is the side to err on.
 - A new primitive that writes a slot asks what its neighbours ask
   (`instVarAt:put:`'s list: sealed, bytes, size, read-only). The
   stamp's take was written for one class and took any object; a Process
   passed to it brought the VM down, through a tier with no failure.
   `ExtremeIntegerTests` passes integers to a primitive and no test passes
   it the VM's own objects.
 - Two tiers with no failure held five faults a program can hit. What
   found them was a small program written from the author's page and a
   reading of the diff for who else can be there; both are part of every
   hand-back, whatever the gates read.
 - "Nothing is held across it" is checked by naming what is. The comment
   at the library's opening said so and the method's oop was held; it is
   safe because a stop waits, which is another sentence.
 - What is checked is what is used. A length cell was copied for C and then
   read again from the heap for the check; between the two another Process
   wrote it. When a value is made ready in one step and judged in another,
   the judge reads the made one, never the source a second time.
 - A state that says "running" does not say "will end". An exit block that
   leaves by a return has begun and never ends, and a termination that
   waited for it waited for nothing. When something waits for a block's
   end, list every way out of the block, the returns among them.
 - The one who leaves marks first and reads after; the one who waits reads
   the mark when it decides. Whichever comes second sees the other. An
   unwinder that read first and marked after had a window in which a
   termination was lost.
 - A method that can answer is not the end of its caller. `^ self
   terminateUnwinding` was written for a send that never returns; it
   returns when an exit further out must end first, and the caller's own
   return was dropped. When a "never returns" gains a case that returns,
   read every sender.
 - Code that a Process runs because it was interrupted takes no lock the
   Process may be giving back. The termination's own notes did, for a log
   line, and one termination in the wrong place ended every later one.
 - An argument moves the temps. A frame's second temp was the flag an
   unwinder reads; a second argument to the method made the argument the
   second temp. A layout other code reads by index is said where the method
   is.
 - Termination is tested with Processes that terminate each other. Every
   test had one victim and one killer; thirty-six killers of which half are
   killed found in a second what 800 single polls had not been asked.
 - A test of a limit names the shapes it has not measured. The stack test
   had thirteen constructs at the nesting limit and not the commonest one
   in the kernel (a block whose send is inlined), which cost twice as much
   as the worst of the thirteen.
 - A function with one branch per case pays for every branch at every level
   of its recursion in an unoptimized build. A recursive generator's
   branches are functions of their own.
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
 - "Nothing I can do" is a sleeping state, not work. With the spares used
   up the watcher still had "work waits beside a call" and looked every
   half millisecond: 1214 looks in a 2 s run. A helper's wait is timed only
   while a look can change what it does.
 - A broken variant is the old code whole. F1's wake, left on, woke the
   watcher whose missed wake-up F2's broken case was to show, and a loop
   that sat in C let the broken shutdown give up the way the fix does;
   both passed under load. When two fixes land together, each broken case
   turns off everything the other fix added to its path.
 - When a rule everything leaned on goes, list the tests whose broken
   variants leaned on it. Two variants that hand C a moving body were a
   failing check while the VM waited for a call; with a young collection
   running during the call they are a data race, a sanitizer report in the
   follow-up's first tier.
 - A counter of an episode is bumped by whoever evaluates the condition.
   Counted only in the watcher's own looks, "spares exhausted" read 0 when
   the last call went away after its last look.
 - A script a verifier hands to a builder writes every file under the
   run's tag. The main session's `run.sh` tagged its run outputs and not
   its images and build logs, and the agent's runs replaced the first
   pass's.
 - Four tiers for one follow-up is sixteen hours. Three failed on tests: a
   10 s wall clock on a marking cycle (10.01 s), new tests whose broken
   cases pass under load, a count with an order nobody forced. A
   follow-up's new suites, broken cases included, are counted five times
   beside twelve loops before its first tier, as its last ones were.
 - A lock on a path queues whatever lies beside it. With the mutex taken
   out of a C call's way out and back, eight workers calling at once took
   twice as long: something else on the call's path is contended, and the
   mutex had been letting the callers through one at a time. Before a lock
   leaves a hot path, time the path from 1, 2, 4 and 8 workers at once,
   with the lock and with a cheat that has none.
 - A price read on one worker is one worker's. A C call cost 111 ns in
   every row of four parts, and eight workers calling at once take three
   times what one worker needs for the same calls: no row had two callers.
   What a program can do from every worker at once has a row at 2, 4 and 8
   workers in the part that first prices it.
 - The third time a rule lacked a clause a lesson had asked for: the A/B
   clause of this part's rule had no placement control (decision 104's
   lesson), read no on rows that follow the layout, and the agent's
   controls, run after, could decide nothing. Before a rule's time is
   stamped, grep the lessons for each kind of clause it has (an A/B, a
   spread, a default) and write what they ask into the rule.
 - A part that leaves its feature off still changed what runs. The
   default way now passes through the new code (2 ns a call, a seq_cst bit
   and a read of every worker's word at each evaluation of a stop). The
   arm "the new code with its switch off" is read against the start, and
   the diff is read for what every caller runs now.
 - A clause "at most N times the other arm" has a third arm that does
   neither. A stop's time to safepoint beside eight callers read 78 µs the
   lock-free way against 41 the mutex way, and the rule removed the
   lock-free way on it; beside eight plain loops that call nothing a stop
   takes 87 µs. The mutex way was low because its callers stood in a
   queue. Before a comparison decides, run the row with neither arm's
   mechanism, and ask why the cheaper arm is cheap.
 - A suspect left out alone and seen to change nothing is not ruled out
   when several things each suffice. Four shared lines each serialized the
   callers; leaving out one moved little, all of them took 3319 ms to 48,
   and each put back alone showed its cost. Decision 124 recorded the
   shared counter as refuted by a build without it. Split by all out and
   one back.
 - A clause that takes a ratio of a difference is tried on the
   difference's sign before the rule is stamped. P, a time with calls less
   the same loop without, was negative at one caller, and "P(8) at most
   twice P(1)" could not be read.
 - In Swift a read of a class's property through an object every worker
   shares can be a retain, which is a write of that object's line by
   every worker: 40 ns of a 110 ns call on one worker, and a queue on
   eight. What every caller reads on a hot path is reached unretained,
   with its lifetime written where the pointer is declared, and a gate
   counts the retain sites with the number written in it.
 - A restore of an earlier commit loses what the removing commit added
   beside the removal. 6aa3361 took the lock-free way out and in the same
   commit made the watcher wait 5 ms in a stop; f0433ca restored whole
   would have dropped the 5 ms. Before a restore, read the removing
   commit's diff for every hunk that is not the removal, and list each
   hunk where the restored tree differs from the old one, with its reason.
 - A ratio between two commits is of everything that differs between
   them. A brief said the lock-free way's watcher looks seven to ten times
   as often beside stops; it set f0433ca, whose watcher looked every half
   millisecond in a stop, beside a head that looks every 5 ms there.
   Before a brief gives a count to one mechanism, read both arms in one
   binary.
 - A counter that is to show an event counts the event, not an answer
   that sometimes follows it. Two stress programs counted a `terminate`
   that answers false to show that a kill met a Process in C, and read 0:
   `terminate` waits for a short call and answers true. Reading where the
   Process stood before the kill (`primCallOf:`) gave 74 to 461 a launch.
 - A rule's verdict is reversed only by a second rule: written before a
   second build and after the numbers, saying so in its first lines,
   changing only the clause shown wrong with the reason at the clause, and
   ending the matter if it reads no. Decision 125's verdict was reversed
   so, and the record of each says it is a reversal.
 - A bar for "a plain call" names every kind of call that takes the
   changed path. Part 4c's rule priced `labs`, which passes no buffer; a
   call with two small buffers was timed by nobody until the verifier's
   own program, and buffer calls from eight workers had never been timed
   at all: they take what the eight would take one after another, since
   part 2, and span calls three times that (a lock taken twice a call).
   Decision 125's bar said "for calls with no buffer" and the next part
   was about buffers. This is "a price read on one worker is one
   worker's" again: the rule of a part has a row for each kind of call it
   changes, at 1 and 8 callers.
 - A cost under one engine, with the same code below it in both, is read
   in a second layout before it is called placement or code. A plain C
   call under the hot JIT read 1.040 and 1.041 in the plain release
   builds and 1.038 in the `-enable-testing` builds, with fewer
   instructions each time: it follows the code. The second layout was
   already built for the disassembly diff and took two minutes to run.
 - An arm's image is built in the arm's own tree. The head's kernel on
   the start's VM asks primitive 174 for an argument it does not have,
   every call fails, and the arm prints nothing; the agent and the main
   session each did it once. An arm that printed nothing is a failed
   read, and the launcher says so before a table is made.
 - errno after a call that succeeded is the C library's business:
   `usleep` leaves 60 on the Mac. The verifier's program expected 0 and
   was wrong 40 000 times; a test of an error number uses calls whose
   number was read in a run first, and the page that documents `Foreign
   errno` says it means something only after a failure.
 - A part that adds a kernel class or a test greps for what counts them:
   a test count asserted in a test, the size ceilings of `native-cc`. The
   first tier failed on the types package's count of 35, and `native-cc`
   by hand on the Sample image's ceiling. Stopping that tier left 24 of
   its load processes, each `gtimeout` in a process group of its own;
   after a stopped tier, list by tag and kill by pid.
 - A weekly run and a tier are two loads. The weekly's LaunchAgent is
   `ProcessType Interactive`, so its test threads run at priority 37,
   above the twelve loops; a session's run at 31, level with them (the
   stall lines' `curpri`, and the workers' CPU in ten seconds: 2.6 s
   against 0.8). A test can pass every tier and sit at its edge in every
   weekly run: the relocation kernels read the minimum of two cycles in
   every weekly run of seven, failed once in the first, and failed three
   times in the seventh. When a test fails only in the weekly
   run, compare the priorities and the program's length first; and from
   a session the order of priorities can only be copied by lowering the
   loops, which did not reach it here.
 - A line "N runs to see" is a margin nobody tabulates. Six weekly runs
   of seven printed one for the relocation kernels and the first reader
   was the run that failed three times. A test that repeats its round prints
   the count as a margin (runs of the allowed), or the repeat hides the
   edge it was a net under.
 - A failure line built from a global says what some test left there.
   "The Process: terminated, answer 4000" read as "the call was made";
   4000 is a C global the case before also set. A diagnostic reads what
   this case made: a count taken at the case's start and at its failure.
 - A rule ends with the lessons it was read against, by their first
   words; a rule with no such list has not been read against any. This
   part's clause on a stop's time beside span callers had no third arm, a
   day after decision 125's lesson asked for one, and read no on a row
   where the head is cheaper than eight plain loops: the fourth rule in
   a row to lack a clause a lesson had asked for.
 - `nice` stacks. zsh adds 5 to what it puts in the background, `nice -n
   5` adds 5 more, and a count beside "loops at nice 5" ran its loops at
   15 and then at 10 before it ran them at 5. A script that needs a
   priority prints what each process got (`ps -o pid,nice`) before its
   first run, and is started by the harness, not by `&` in a shell.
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
 - A repeat that starts from nothing asks each try for the whole thing.
   The relocation kernels were run again on a new runtime, up to three
   times, each run having to see two selecting cycles alone; where the
   collector is behind (the weekly run's layout, a marker slowed 64 times)
   every run read one and three tries read one three times. Rounds on the
   one runtime keep the collector's progress: two rounds were enough at a
   slowdown of 64 and of 256, each round's checksum compared with the
   oracle's. When a test repeats to reach an event, ask whether the
   repeat keeps what the earlier tries built.
 - A broken variant's "this must not happen" holds only where nothing but
   the fixed mechanism could make it happen, and the test's own machinery
   is on that list. An idle spare runner takes an outside signal with the
   watcher's wake left out, so the Delay test's broken case read "ran"
   once in a sanitizer gate; the test now puts every runner into C before
   the Delay falls due and voids a round in which it could not. Before a
   broken case is asserted, list who else can do the job (an idle runner,
   a timed wait, a poll) and close each or void the round.
 - A forcing switch's strength is found on a ladder under a rule that
   says which rung is taken. The marker slowed 16 times read three
   selecting cycles on the start, 32 times exactly two, 64 times one in
   each of three runs: "the smallest at which the start fails 2 of 2",
   written before the ladder, chose 64. A strength picked after the runs
   is a strength picked to fail.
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
 - A failure counted beside loops alone can be a rate the gates never
   showed. The watcher's window test failed 3 of 10 on the start and 2 of
   10 on the head beside twelve loops, and twice in all the kept gate
   runs: its hook holds the scheduler lock for up to 10 s while it waits
   for a call that needs the lock's holder to go on. The count named a
   thin test nobody had recorded; a count made to clear a module is read
   for what it says of the test as well.
 - A test hook that waits under a lock for another thread lists every way
   that thread can come to need the lock, the scheduler's own ways among
   them. The watcher's window test held the scheduler lock until its
   Process was in C; going into C takes no such lock, but a Process whose
   time slice ends on the way is put back in its queue under it, and the
   hook waited 10 s for a Process that waited for the hook (2 to 3 runs
   of 10 beside load). A test that needs one thread to reach a place
   while another holds a lock runs with no time slice, or opens the gate
   after it lets the lock go.
 - A span is not a cost, and the main session wrote one down as a cost a
   day after quoting "a test's reported duration is not its body's".
   Decision 129 gave `ForeignAwayEndTests` 45 to 49 minutes of the
   sanitizer gates from the suite's reported time; its six bodies add to
   96 to 200 s and the rest is its tests waiting for a thread of the
   pool. A table of where gate time went is made from body times
   (`BodyClock`, the margins `body.<name>`); a number from a "Suite ...
   passed after" line is said as a span.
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
 - A shape a lesson names is looked for in new tests at the hand-back.
   "A counter bumped after its lock is let go is read with a bounded
   wait, never once" was six weeks old when the target-wait test was
   written to read a turn count once, at the moment the work read as
   ended; the count is bumped after the turn returns.
 - A count that an end condition compares with a constant is read by
   everyone who adds a holder that stays. Calling C gave each resolved
   binding a pending root for its entry's life; a restarted `kajo run`
   ends when the pending roots are at most one, so since decision 121
   a restarted image that calls C never exited, and no test ended a
   restarted run that way. Found three modules later by a verifier's
   program of twenty lines. When a root, a queue entry or a thread is
   made to stay, grep for who compares that count.
 - A feature is run once through every host that ends differently. A
   fresh `kajo run`, a restarted `kajo run` and a `ShellVM` each end by
   a rule of their own; the resume list's tests used the third, and the
   fault sat in the second.
 - A saving is promised only after the second-longest chain is found.
   The main session told the owner that a smaller termination suite
   would take 20 to 40 minutes off a tier; it took 10, because the
   calling-C suites are a serialized chain nearly as long, and each
   chain's span grows when the other is freed. A shard is as long as
   its longest chain; a saving is the gap to the next one.
 - A run under a time clause reads a tree nobody edits. The agent
   edited kernel files while its hour-long trial ran, two tests that
   read the kernel's sources failed on the edits, and the trial was not
   clean. Work that changes what a running test reads goes in a clone,
   or waits.
 - "Whatever the members do" in a brief is read against the ways out of
   a block: an Error, a return, a termination. The resume was counted
   after an Error and not after a termination of the resuming Process.
   This is "list every way out of the block" again, for a brief's own
   words.
 - A verifier's program that does not end is split by a second program
   whose modes differ in one thing, and the same binary is run on the
   start's sources before the fault is given to the module. Six modes
   of twenty seconds named the shape, and one more run said "older".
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
 - A program written to show that a product does not end has its own
   Processes' ends listed first, mode by mode. The main session's had two
   modes that could not end on a fixed product (two Processes left waiting
   in the saving run; a Delay loop only the terminated Process would have
   stopped).
 - An object file older than the commit it stands for is built once more
   in a fresh place before a comparison that read it is believed. The main
   session's disassembly diff ended in two minutes, and the head's objects
   it had read were dated two days back (the build's cache hands out equal
   outputs with their first date); a fresh build of the head gave the same
   509 functions.
 - A question that may change a design is asked before the part that it
   changes, and the brief orders the work so that the shared half comes
   first. Part 4d's mark was briefed to move the call; the owner's "why
   the marker?" came while the agent was still testing the main worker in
   C, and the change to a mark that only checks cost nothing built. When
   a brief builds the main session's choice on an open question, say in
   the brief which step is the first that the answer could change.
 - A fix made for one kind of worker is asked of the other kinds in the
   same hand-back. The agent found that a turn of C calls overruns its
   deadline (the slice is checked every 1024 polls, and a poll costs a
   whole call) and fixed it for the main worker; a background worker had
   the same since calling C began, and a Delay beside one Process that
   loops over `usleep(100)` waits 0.15 s. Found by a load row whose own
   parts were then run one at a time.
 - A load row that is slow is split before it is read: all parts out and
   each put back. Eight helper Processes beside a ticker, an allocator
   and two callers took 26 ms a round; alone 15 µs; only the callers made
   the difference, and the same callers made a plain Delay as slow on the
   starting commit.
 - A new configuration of a model is run with each rule off before its
   "the claims hold" tests are counted. `mainAway` breaks with one rule
   off and is blind to five others (no stop and no second opener in it);
   its fast-way tests could not have failed.
 - An instruction count under a JIT has a spread: what the compile thread
   has published by a given call differs between launches (2 to 18
   instructions a call between two arms of one binary). A clause in
   instructions gets the control's spread for its hot rows as a clause in
   time does; "plus 6" was read past its letter on a row whose control
   moved 9.5.
 - An arm named after an engine is read for the engine's counters before
   its rows are counted for that engine. The verifier's `--jit hot` rows
   ended with `jitLowered=0`; they were rows of the interpreter.
 - A row that must cross a second product path is first run without the
   feature. The save from inside the helper's block could not be read
   after a restart; the same save by an ordinary Process, on the starting
   commit too, gave the same silence, so the failure was an older one of
   the path and not the feature's.
 - A fix that hands work to a spare thread is read at one more than the
   threads. W made twenty 10 ms Delays beside two looping callers take
   0.23 s where they took 6.3 s, and every row of the rule had at most
   eight loopers; beside ten, one more than the nine runner threads, the
   same Delays take 1.2 s and beside sixteen 3.1 s. When a rule's rows
   prove a fix that draws on a pool, one row is past the pool's size.
 - A count of observations in a row is tried under the slowest build
   before it is kept. W first counted looks in a row that found every
   runner in C; under the sanitizer and twelve loops a loop's own Kajo
   code took enough of each iteration to break the row, and two loopers
   made 712 and 1778 calls between two rounds. Counting since work began
   to wait held, at the price of acting for work that waited in pieces.
 - The cheapest candidate changed nothing on the path it fixes. A clock
   read after every call cost 34 to 36 instructions a call and 64 polls
   charged a call 22 to 27; the watcher, which already looked at that
   path every half millisecond, cost a call nothing and was the only
   candidate to pass. Before a check is added to a hot path, ask what
   already watches it.
 - Giving way and being given a thread are two outcomes. Ending the
   looper's slice at its way back (D) made two loopers share a worker at
   half their rate each and left the storm row at 7.5 s; a thread for the
   waiting work left the loopers alone. A brief that says "X gives up its
   worker" names one of them; the rule should price both.
 - A saved object that names something of the old host is found by
   asking, for each registration a class makes with its host, what
   answers "already done" after a restart. `DevProtocol start` answered
   true in a resumed image because its Process existed, with its
   Semaphore registered in a host that was gone. The resume list was
   three days old; the first class that needed it was the kernel's own.
 - A storm row sized for the fixed build does not end on the start. The
   main session's 40 000 rounds took 0.2 s on the head and gave no answer
   in 400 s on the start, and the rows after it ran beside it. When a
   program is run on both sides of a fix, its size is set from the slow
   side first.
 - A run that ends with a thread still in C prints no counters at its
   end. The `--jit all` launch that was to show compiled code ended on
   SIGTERM with its main worker asleep in C and read `jitLowered=-`. A
   launch whose end line is evidence ends in order.
 - A task notice that says "completed" is not a hand-back. The trials
   agent ended its turn with "I'm waiting for the gates to end", the
   harness said completed, and the main session began its check; the
   agent was continued when its gates ended and removed builds while the
   main session launched the agent's app beside it. Read the agent's last
   message before its files: a hand-back is the report, and a last
   message that says "waiting" means the agent comes back.
 - A prompt that says "run what the tier tool names" and "no Docker"
   names a tier its agent cannot run. The tier tool counts scripts and
   diff files under `experiments/` as Swift, and the Swift tier has the
   Linux gate. A prompt that forbids a tool says which gate that leaves
   out and who runs it.
 - A prebuilt Swift framework's interface names every module it imports,
   and its client needs each one. `KajoForeign` with `import CFFI` built
   with 0 warnings and every wanted symbol, and no client could import
   it; `internal import` keeps the C module out of the interface. A
   clause for a library is "a client compiles, links and runs", shown by
   a client, never by the library's own build.
 - A pragma with a form for each system has systems it does not name.
   `<library: 'z' macOS: ... linux: ...>` gave the iPhone the Linux name.
   When a table has a row for each platform, list the platforms the
   product runs on and say what each one gets; the device said so in one
   launch, before anything was built on the form.
 - A link request is not a check. The linker ignores a request for a
   library that does not exist when no symbol is missing, and binds a
   function from whichever linked library has it. A table can promise
   that a function exists, not that it comes from the library its
   binding names.
 - A trial asked for one of four verdict words under clauses written
   first costs minutes: six trials took 26 minutes and found two things
   (the import, the iPhone's library name) that a module built on the
   starting positions would have met in its tier.

 - A count of warnings strips the compiler's colour codes first. A build
   agent's grep for `file:line:col: warning:` read 0 on a debug build with
   tests that prints 14, under either toolchain, because an escape code
   sits between the position and the word. Count on the stripped text, and
   say which targets the count covers.
 - Two clones of one commit are one layout. A rule's control that was to
   be "two layouts of each side" held launch noise only: the binaries were
   equal byte for byte. A second layout is made on purpose (a pad that
   moves the loop) and its address is printed beside the first's.
## Verification

Since 2026-11-07 (the owner's decision when the VM core was declared done;
the interpreter-speed module, its last, landed the same evening) the gates
are tiered by what a diff touches: Smalltalk only (`kernel/`, `tools/`, `apps/Shared/smalltalk`)
runs the image build, the kernel tests, the compiler tests, `just golden`
and the Mac shell's tests mode; Swift outside the core runs a clean build,
`swift test`, ThreadSanitizer once alone, the kernel tests, `just apps`,
`just new-check` and the one relevant fuzzer for 120 s; a change under the
core directories (`Sources/KajoVM/{ObjectMemory,Interpreter,Loader,Workers,
Processes,Nursery,Marking,Relocation,YoungCollection,ObjectModel,Native}`
and, since AOT 1, `Sources/KajoAOT/`, and since the Release module's part 2 `lower/`) runs all 18 gates, the native
engine's three (`native-golden`, `native-kernel-test`, `native-cc`), the
aligned A/B, `just arc-check` and the device rows (24 lines in `gates.log`). Since gate speed (2026-11-13, `docs/modules/gate-speed.md`) the core tier is 21 gates: `check-tier-test`, the clean build, `swift-test-load`, `tsan`, `tsan-load`, `ios-check`, `arc-check`, `golden`, the native engine's three, `test-release`, `model-check`, `soak`, one `fuzz` gate running the four targets side by side for 600 s each, `apps`, `kernel-test`, `new-check`, the aligned A/B and the Mac and iPhone matrices; plain `swift test` is not in it (the owner's decision; the Swift tier and the weekly run keep it), the Swift tier's fuzzers run through the same `fuzz` gate for 120 s, `check-tier-test` is a gate whenever a gate script changes, and the weekly run is every gate of every tier plus the aligned A/B against the last finished weekly's commit. Since the verifier's two faults (2026-11-21) the heap verifiers run in the release build's kernel tests (`test-release`, which asserts `verify=on` and `verifies` above 0 per part) and the debug kernel gates (`kernel-test`, `tools-test`) say `--no-verify` (the owner's answer of 2026-11-20). Since part 2 of the small fixes (2026-11-22) a level has a name (`verify=off|stops|all`): `test-release` runs at `all`, the stop verifiers with the heap verifiers, and the debug kernel gates' `--no-verify` prints `verify=stops`, which is what they ran before. Since the weekly margins (2026-11-24) `just check` ends with the margins table of its test gates (`margins.md` in the output directory) and the weekly `summary.md` has a `## Margins` section against the last finished weekly run; neither changes an exit status or `failed=`, and a change to `scripts/margins.py` owes `check-tier-test`. Since check time (2026-11-27, `docs/modules/check-time.md`, decided under the owner's delegation) the four test gates run through `scripts/test-bundles.sh` (one build, four shards side by side, then the tests that talk to a target alone); a tier runs one sanitizer gate, `tsan-load`: the Swift tier is `clean-build swift-test tsan-load kernel-test apps new-check` and the core tier has no plain `tsan` (20 gates); a tier's `tsan-load` leaves the five tests of `sizedTests` to the weekly run, which exports `KAJO_TEST_SIZE=full`, keeps `tsan` and `tsan-load` both and runs `broken-variants`; a change to `scripts/test-bundles.sh` or `scripts/broken-variants.sh` owes `check-tier-test`. The Swift tier took 3656 s on 1a68580 (4449 before). Since gate reliability (2026-11-27, `docs/modules/gate-reliability.md`) every gate's end line in `gates.log` ends `leftover=<n>`: a process the gate started that outlives it is sampled into `leftover-<gate>-<pid>.txt`, killed by pid and fails the gate. Since the core's foundations (2026-11-29, `docs/modules/foundations.md`) `Sources/KajoVM/Platform/` is a core directory (`check-tier.sh`, `check-tier-test.sh`), and `just arc-check` also asserts the instructions of the heap words' atomics (the probes in `ObjectMemory/HeapAtomics.swift`) on the toolchain it runs on. Since 2026-11-30 (`docs/decisions/65-arc-check-names.md`) `just arc-check` prints `names: <found> of <wanted> found` and fails, exit 2 with a `NOT FOUND:` line for each, on a wanted name that no symbol matches; the planted run with `KAJO_ARC_PLANT` is by hand. Since 2026-12-02 (`docs/decisions/67-gate-scripts.md`) a change to a gate's own script owes that gate after its tier's own, each once, in the core tier's order (`script_owes` in `scripts/check-tier.sh`: `check-hot-path-arc.sh` owes `arc-check`, `golden.sh` `golden`, `native-check.sh` the three native gates, `seeded.sh` `seeded`, `ab.sh` and `ab-table.py` `ab`, `mac-shell.sh`, `shell-matrix.sh` and `shell-report.py` `matrix-mac`, `device-rows.sh` and `device.sh` `matrix-iphone`); every file under `scripts/` has a row there, `none` with its reason among them, and a file with no row is printed as `UNKNOWN script` and owes `check-tier-test`, which fails until the row is written. Since the Delay row (2026-12-03, `docs/decisions/68-delay-row.md`) a matrix has 159 rows: the part `delays` (the idle scenario and the storm, each with 20 tickers of 100 ms at priority 2 under `young=offload`, three runs) runs in every matrix, the Mac's, the devices' and the weekly run's; every row carries the VM's Delay counter and `shell-report.py --bar` has the columns Delays fired and Delays late; a late Delay changes no exit status. Since the Linux small faults (2026-12-03, `docs/decisions/69-linux-small-faults.md`) the `linux` gate has the piece `stop` after `kernel-test` in the Swift tier (`build golden kernel-test stop`), in the core tier and in the weekly run (six pieces): a serving `kajo` on a Unix socket and on `tcp:0` must end with exit status 0 within 30 s of SIGTERM and of SIGINT, the socket file gone; a loaded Linux piece prints `loops_alive=<n>/12` and fails under twelve (`LOST_LOOPS`); the caller's `KAJO_TEST_SIZE` reaches the container and the test pieces print `test_size=`; `KAJO_LINUX_DROP_LOOPS=<n>` is the lost-loop failure by hand. Since the seeded points (2026-12-03, `docs/decisions/70-seeded-points.md`) the gate `seeded` also runs `SeededWordTests`, its symbol check names `SeededVMWord`, and its found variants are seven (`secondHandshake` and `handshakeStackScan` added; `countReleasedAsParked` at seeds 1569 to 1571, from a search outside the 200-seed budget); `CoreWordRuleTests` (a row for every `Atomic` and `VMWord` declaration of the core) runs in every test gate; no tier's gate list changes. The module's tier ran twice: `failed=1` in 8467 s (the Linux gate's plain VM piece, one test not the module's), then `failed=0` in 7616 s on 66ef0e4 under a rule written first. Since the seeded scheduler (2026-11-29, `docs/modules/seeded-scheduler.md`) the core tier has 21 gates: `seeded` (`just seeded`, after `arc-check`) builds the package with `-DKAJO_SEEDED`, runs the seeded suites (the toys, the smallest VM, the random programs under seeds, the five variants it finds) and checks that the default `kajo` holds no symbol of the scheduler; the weekly run has it too, the Swift tier does not, and a change to `scripts/seeded.sh` owes `check-tier-test`. Since the headless VM on Linux (2026-11-29, `docs/modules/linux.md`, `docs/decisions/63-linux.md`) the `linux` gate (`scripts/linux.sh`, `just linux [pieces]`; the `swift:6.4.2` image in the mini's Docker, one container per piece with no network, nothing pulled) runs after `kernel-test` in the Swift tier (build, golden, kernel-test: 104 s warm), in the core tier, now 22 gates (those and the VM tests plain and beside twelve loops: 1012 s warm) and in the weekly run (the core tier's five pieces; the sanitizer pieces `tsan` and `tsan-load` run by hand, the main session's decision of ccca827); Docker not reachable or the image missing fails it with a line, a container of it left alive fails it, the tests of `linuxFindings` (three, two since the Delay queue of 2026-11-30, `docs/decisions/64-delay-queue.md`) are skipped there and counted in its line (`findings_skipped=`), the weekly run needs Docker reachable at its hour, and a change to `scripts/linux.sh` or `scripts/linux-inside.sh` owes `check-tier-test`. Since the strict Delay timer (2026-12-03, `docs/decisions/74-strict-delay-timer.md`) every scenario row carries the process's wake-ups over its window (`ru_idle_wkups`, `ru_int_wkups`) and its timer form (`gc_delayTimer`), the delays tables of `shell-report.py` end with the form, the wake-ups and the energy, `scripts/check-tier-test.sh` has 220 checks, the default form is `now`, and no tier's gate list changes. Since the seeded walk (2026-12-04, `docs/decisions/75-seeded-walk.md`) the seeded build's default walk keeps the token 0.9, the gate `seeded` holds its seven variants at seeds inside the 200-seed budget (`countReleasedAsParked` at seeds 2 to 4, `hazardRule` at 55 to 57, the rest at 1 to 3), its tests take about 30 s (61 s before), `SeededHitCount` is counted and skipped there (17 tests in 5 suites) and run by hand, and no tier's gate list changes; the core tier's 22 gates have `check-tier-test` among them, so a core tier with no gate script changed runs 21. Since the Release module's part 2 (2026-12-07, `docs/decisions/81-cranelift-release-part-2.md`) `lower/` is a core directory; the three native gates run each in four configurations (`product`, `full`, `lowered-subset`, `lowered`), `native-golden` with the oracle (the lowering's native sends equal to the C producer's in the same configuration, and 8 workers for `lowered`) and `native-cc` linking the lowering's object for the Mac and for iOS; the test gates, `just test`, `just test-release` and the soak build the lowering's library first through `scripts/lower-build.sh`, the one place cargo is called (it may fetch the lock file's crates and the pinned toolchain); the Linux gate cross-builds the library on the Mac and links it in the container, and its `golden` piece ends `kernels=22 lowered=10`; `new-check` asserts `lowering=0` in every app binary; `scripts/lower-build.sh` owes the three native gates; `scripts/check-tier-test.sh` has 226 checks; no tier's gate list changes. Since the Release module's part 3 (2026-12-08, `docs/decisions/82-cranelift-release-part-3.md`) the three native gates run each in five configurations (`lowered-plain` added: the lowering with every method and its four switches off); `native-cc` asserts for each lowered configuration the section `__kajo_native` in the object and in an executable linked with `-dead_strip` and that each `stlr` is followed by the post-store check's `ldar`, and prints each configuration's text bytes for the kernel image and the Sample's image; the random programs have store and float steps in every test gate; the Linux gate took 2217 s of its 3600 s bound; no tier's gate list changes. Since the Release module's size part (2026-12-08, `docs/decisions/83-cranelift-release-size.md`) `native-cc` fails when the text of the lowering's product module (`lowered-subset`, which has the cold functions' send helper on) passes a ceiling written in `scripts/native-check.sh`, 3 529 637 bytes on the kernel image or 3 529 812 on the Sample's (the measured text and 2 percent; `KAJO_SIZE_CEILING_KERNEL` and `KAJO_SIZE_CEILING_SAMPLE` set another for a run by hand), and a change that grows the module moves the ceiling in the same commit and says why; no tier's gate list changes. Since the Release module's part 4 (2026-12-08, `docs/decisions/84-cranelift-release-part-4.md`) `new-check` asserts for each Release product its platform by `vtool` (`platform=MACOS`, `IOS`, `IOSSIMULATOR`) and for `macos-release` that the phase wrote no C file and its script names no clang (`c_files=0 clang_or_c_in_script=0`), that the checkout's `kajo` exports the lowering's two entries (`kajo_lowering_entries=2`) and that a copy of the checkout lowers with nothing beside it (`copied_checkout_lowering=linked`); its stale row flips one bit of the library's layout hash; `scripts/dist.sh` (a dmg and `dist.sh checkout`, so `new-check` and the round trip) builds the lowering through the checkout's `scripts/lower-build.sh` and links it into `Prebuilt/bin/kajo`, and so does the shells' image phase under `KAJO_SHELL_AOT=1` call `scripts/lower-build.sh`, still the one place cargo is called; no tier's gate list changes. Since the Release module's part 5 (2026-12-08, `docs/decisions/85-cranelift-release-part-5.md`) the lowering is the one producer and the three native gates run each in three configurations (`lowered-subset`, the product's; `lowered`; `lowered-plain`); `native-golden` compares each kernel's native sends with the fixture `scripts/native-sends.txt` (36 lines, the counts both producers agreed on at 2f8d8dc; a count that differs or a kernel with no line fails; `KAJO_NATIVE_SENDS` names another fixture for a run by hand) where the oracle was, and the Linux gate's `golden` piece reads the same file; `native-cc` compiles no C and reads the store table (`kajo aot --store-table`, `scripts/store-check.awk`) for the Mac and for iOS in each configuration, failing on a store with no row and on a heap store that is not a `stlr`; no test gate compiles C and the tests' disk cache of native modules is gone; `scripts/native-sends.txt` owes `native-golden` and `scripts/store-check.awk` owes `native-cc`; `KAJO_FUZZ_AOT=1` stops the fuzzer when no lowering library is found; `scripts/check-tier-test.sh` has 230 checks; no tier's gate list changes. Since the native tier's core, part 2 (2026-12-09, `docs/decisions/87-native-tier-core-part-2.md`) the native interface version is 2 and the layout hash covers `W_RESUME` and `W_NCROSS`, so every older module is refused at bind; `verifyNativeAtStop` runs with the stop verifiers at every stop; the gate `seeded` holds two more variants (`publishWithoutRecheck` at seeds 1 to 3, `publishLineBeforeUnit` at 8 to 10; `publishOutsideParticipation` is not found in 2000 seeds and is held by a hook test in every test gate); the random programs run bound late (`randomProgramsAgreeWithTheirModelBoundLate`, 8 configurations) in every test gate and the soak; `scripts/native-check.sh late` (twelve kernels in three units bound late against bound at start at 1 and 8 workers, the kernel's and the tools' tests bound late; 95 s) is in no gate, by a rule written first (it adds more than 25 percent of `native-golden`), and is run by hand on a final code commit that touches `Sources/KajoVM/Native/` or `lower/` until part 3 puts it in the weekly run; no tier's gate list changes. Since the native tier's core, part 3 (2026-12-09, `docs/decisions/88-native-tier-core-part-3.md`) the late check is the gate `native-late` (`env NATIVE_CONFIGS=lowered scripts/native-check.sh late`: the twelve kernels bound late, st-replace's retirements and reuses at 1 and 8 workers, the kernel's and the tools' tests bound late; 150 s) in the weekly run and in no tier's own list; a change to `scripts/native-check.sh` owes it with the three native gates; `scripts/check-tier-test.sh` has 232 checks; the gate `seeded` holds four more variants at seeds 1 to 3 (`nativeDeathKeepsLine`, `nativeReuseWithoutCodeEpoch`, `nativeReuseOnStopEpoch`, `nativeDeathBeforeBound`) and `publishLineBeforeUnit` at 4 to 6; `verifyNativeAtStop` also checks retired units, counts, free ranges and reuses, and a death pass checks that no frame runs a method it unbound; the random programs run bound late with a method-replacing thread (`randomProgramsAgreeWithTheirModelReplacingMethods`, 8 configurations) in every test gate and the soak; the disassembly diff of the hot path's objects (`~/kajo-scratch/native-tier-core/part3/scripts/disasm-diff.sh <start tree> <head tree> <out>`) is by hand and is run on the final code commit; no tier's gate list changes. Since the native tier's core, part 3's follow-up (2026-12-09, `docs/decisions/89-native-tier-core-part-3-follow-up.md`) `verifyNativeAtStop` also fails a reuse whose workers' words, read again at the reuse itself, are at or below the retirement's epoch, and asks of a frame's native marker only that it lie in some unit's range, registered or not; the seeded variant `nativeReuseOneReading` has no gate seeds (0 hits in 200) and is held by a forcing test in every test gate; `InstallRootsTests` fails and runs only with `KAJO_INSTALL_ROOTS_BY_HAND=1` until the install primitive's roots are fixed; the VM shard has 560 tests; no tier's gate list changes. Since primitive stops (2026-12-09, `docs/decisions/90-primitive-stops.md`) `InstallRootsTests` runs in every test gate, for primitives 97 and 98; `PrimitiveMethodTests` runs in every test gate and its broken variant `primitiveMethodNotARoot` is by hand (`KAJO_PRIMITIVE_METHOD_BROKEN=1`: `freed=true`, then a trap at `KajoVM/ObjectMemory.swift:206`); `ServeSignalTests` has the hold's test (`KAJO_SERVE_HOLD_MS`, 3 s and 30 s under the sanitizer, the signal sent inside the hold); the random programs' two exhausted-reserve configurations run seeds past their count while no scavenge ran out of its reserve, up to 100 (`KAJO_EXHAUSTED_SEED_BOUND`), in the interpreter's test and the native twin's, which now asserts the tally too, and print `random-exhausted edge config= native= seeds= count= bound= tally=` with the margin `random.exhaustedEdge.<config>.<engine>` only where the bound is above the count; the VM shard has 563 tests and the compiler shard 183; no tier's gate list changes. Since the iPhone's speed on `walk`, parts 2 and 3 (2026-12-10, `docs/decisions/92-iphone-walk-parts-2-3.md`) the native interface version is 3 and the facts' version 2, so every older module is refused at bind; `PrimitiveHelperTests`, `DNUHandlerTests` and `ForwardSeamTests` run in every test gate and the random programs assert that the primitive helper was reached (the line `random-helper`); the broken variants are by hand (`KAJO_GO_ON_BROKEN=1`: `goOnIgnoresStops`, a trap at `KajoVM/NativeRetirement.swift:55`; `KAJO_PRIMITIVE_HELPER_NO_SAVE=1`: `primitiveHelperNoSave`, `answer=@1` where 42 is right; `KAJO_DNU_HANDLER_BROKEN=1`: `freed=true answer=@1`); the product module's text is 3 435 092 bytes on the kernel image under the unchanged ceiling and `scripts/native-sends.txt` is unchanged; the VM shard has 577 tests and the Linux gate's VM pieces 583; no tier's gate list changes. Since the product's configuration on real code, part 2 (2026-12-10, `docs/decisions/94-product-config-part-2.md`) `kajo aot`'s default subset is `callees,special==,special=at:,special=size` (the kernel image's product module 1207 methods and 3 488 300 bytes of text under the unchanged ceiling of 3 529 637, the Sample's 3 488 444 under 3 529 812; a generated app's module reads `generated=1207`); `scripts/native-sends.txt` is unchanged; `MarkedHandlerTests`, `StepTokenTests` and `SubsetSpecialsTests` run in every test gate and their broken variants are by hand (`KAJO_MARKED_HANDLER_BROKEN=1`: `freed=true`, then a trap; `KAJO_STEP_TOKEN_BROKEN=1`: `primAfterStop=0`; `KAJO_SUBSET_SPECIALS_BROKEN=1`: `toInterpreterUnbound` above 0); the VM shard has 586 tests and the Linux gate's VM pieces 592; no tier's gate list changes. Since the native tier compiling in the process, part 2a (2026-12-10, `docs/decisions/98-native-tier-compile-part-2a.md`) the gate `native-memory` (`env NATIVE_CONFIGS=memory scripts/native-check.sh golden`, then the same for `kernel-test`: the twelve kernels compiled into memory with `kajo run --compile all` at 1 and 8 workers, native sends at 1 worker against the fixture's `lowered` lines, every method bound, and the kernel's and the tools' tests with `kajo test --compile all`; 100 s) is in the weekly run and in no tier's own list, by a rule written first (71 s against `native-golden`'s 180 s, 30 s against `native-kernel-test`'s 96 s); a change to `scripts/native-check.sh` owes it with the three native gates and `native-late`; the Linux gate's `golden` piece runs its ten lowered kernels compiled into memory too and ends `kernels=22 lowered=10 memory=10`; `dist.sh` keeps and checks the memory front's six entries in the distributed `kajo` and `new-check` asserts `kajo_memory_entries=6` beside `lowering=0` in every app binary; `scripts/check-tier-test.sh` has 234 checks, and its two leftover checks fail on the mini on any commit while `sample` waits there (a dialog probably stands on its screen since 2026-12-09); `scripts/lower-build.sh test` (the lowering's 15 unit tests) is run by no gate yet; `CompiledInMemoryTests` (five tests) run in every test gate; the VM shard has 591 tests and the Linux gate's VM pieces 597; no tier's gate list changes. Since the native tier compiling in the process, part 2b (2026-12-10, `docs/decisions/99-native-tier-compile-part-2b.md`) the gate `lower-test` (`scripts/lower-build.sh test`: the lowering's unit tests, 17, the passed count against the tests the crate defines) is in the weekly run and in no tier's own list, by a rule written first (39 s from a cold test build against `native-cc`'s 138 s), and is owed by a change under `lower/` or to `scripts/lower-build.sh`; `scripts/check-tier-test.sh` has 237 checks and its two leftover checks pass again since the owner closed the dialog on the mini (2026-12-10 17:30); `verifyNativeAtStop` runs its checks only at a stop that follows an event they check (`NativeBinding.verifyEvents`; the test switch `nativeVerifyEveryStop` is every stop again); the gate `seeded` holds three more variants (`nativeDeathLeavesRequest` and `nativeForwardLeavesRequest` at seeds 1 to 3, `nativeRequestReadOutside` at 8 to 10); `TallyRuleTests`, `WeakRequestTests`, `VerifierPlaceTests` and `NativeRequestKernelTests` run in every test gate; `randomProgramsAgreeWithTheirModelBoundLate` no longer asserts a return across units under `perturbed`; the VM shard has 599 tests, the compiler shard 184 and the Linux gate's VM pieces 605; no tier's gate list changes. Since the distributed `kajo`'s allow-jit (2026-12-10, `docs/decisions/102-allow-jit.md`) `new-check`'s `macos-release` row signs a copy of the checkout's `kajo` ad hoc with the hardened runtime, once with `scripts/kajo.entitlements` and once without, and asserts `hardened_with_allow_jit=[compileRefused=- compileMethods=<n>]`, `hardened_without=[compileRefused=refused compileMethods=0]` and that the file holds the one key; `scripts/kajo.entitlements` has the row `none` in the tier tool; `scripts/dist.sh` stops when a signed copy of `kajo` lacks the key, when the app has it, or when the signed `kajo` is refused its code region (a dmg build, by hand; no gate runs its signing step); the compiler shard has 185 tests; no tier's gate list changes. Since the native tier compiling in the process, part 2c (2026-12-11, `docs/decisions/103-native-tier-compile-part-2c.md`) the gate `native-jit` (`env NATIVE_CONFIGS=jit scripts/native-check.sh golden`, then the same for `kernel-test`: the twelve kernels under `kajo run --jit all` at 1 and 8 workers, checksums and sends as interpreted and groups published while workers ran, and the kernel's and the tools' tests under `kajo test --jit all` and `--jit product`; 101 s) is in the weekly run and in no tier's own list, by a rule written first (95 s against `native-golden`'s 177 s, 103 s against `native-kernel-test`'s 96 s); a change to `scripts/native-check.sh` owes it with the three native gates, `native-late` and `native-memory`; `lower-test` reads 22 tests; `scripts/check-tier-test.sh` has 240 checks; `JitTests` (19) and the random programs under the compile thread, with and without a method-replacing thread (`randomProgramsAgreeWithTheirModelUnderTheCompileThread` and `...ReplacingMethods`, 8 configurations of 10 seeds), run in every test gate and the soak; the compile thread's broken variants are test switches in the suite (`jitFactsReadOutside`, skipped under the sanitizer, and `jitPublishIntoRetired`, with `publishWithoutRecheck`, `publishLineBeforeUnit` and `nativeReuseWithoutCodeEpoch` on its path); the gate `seeded` runs no compile thread; `just model-check` has 81 tests; the VM shard has 618 tests, the random shard 7 and the Linux gate's VM pieces 626; no tier's gate list changes. Since the native tier compiling in the process, part 3a (2026-12-11, `docs/decisions/104-native-tier-compile-part-3a.md`) the native interface version is 4 and the layout hash covers `W_CACHE`, so every older module is refused at bind; the gate `native-jit` also runs the twelve kernels and both images' tests under `--jit hot`, where it asks for native code entered and not for native sends (137 s; 101 before); `just model-check` has 87 tests; the gate `seeded` holds `jitRequestNoSlot` at seeds 1 to 3, and `jitPublishIntoRetired` is not found in 2000 seeds and is held by `JitTests`' hook test; `HotTests` (19) and the random programs under the hot compile thread, with and without a method-replacing thread (`randomProgramsAgreeWithTheirModelUnderTheHotJit` and `...ReplacingMethods`, 8 configurations of 10 seeds, and past them up to `KAJO_HOT_ENTRY_SEED_BOUND`, 300, while no entry at a send was counted; the margin `random.hotEntryEdge.<config>.<label>`), run in every test gate and the soak; under `stopEveryPoll` the hot suite took 73 to 285 seeds in six soak runs, so a soak failure on that line is thin until the next part drives it; the broken variants are test switches in the suite (`jitRequestNoSlot`, `jitNoFlushAfterPublication`, `jitEntryIgnoresStepping`, `jitEntryInsideNative`); `lower-test` reads 22 tests; the VM shard has 638 tests, the random shard 9 and the Linux gate's VM pieces 648; no tier's gate list changes. Since the native tier compiling in the process, part 3b (2026-12-11, `docs/decisions/105-native-tier-compile-part-3b.md`) the two hot random suites assert no entry at a send under `stopEveryPoll` (as under `preemptEveryPoll`) and take no seeds past their ten there, and `HotTests.anInterpretedSendEntersWithAStopAtEveryPoll` (200 sends with a stop at every poll, each entered; the margin `hot.entryStopEveryPoll.end`) holds that entry in every test gate; the relocation kernels' wait (`kernelEnds`, the three tests that share `runKernel`) fails on 120 s with no stop, no marking cycle begun and no young collection (600 s under the sanitizer) or past 1800 s (3600), with the margins `relocation.runKernel.<relocate>.<young>.quiet` and the old name against the ceiling, and `KAJO_RELOC_PERTURB_SLEEP_US` is its forced slow run by hand; `BlockEntryTests` (12 tests) run in every test gate; `HotTests` has 20 tests; no gate checks where `interpret` lies, and an aligned A/B is read with the loop's address mod 64 on both sides until one does; the VM shard has 651 tests and the Linux gate's VM pieces 661; no tier's gate list changes. Since the main loop's place and the hot JIT as the default (2026-12-12, `docs/decisions/106-loop-pin-hot-default.md`) `kajo test` runs under the hot JIT by default on macOS (a development image and the lowering found with its memory front; otherwise the interpreter, with one line that says why but for a release image), `--jit off` names the interpreter, and every `kajo test` summary (`kajo test: engine=<e>[ fallback=<word>] verify=...`) and every `kajo run` line (its last field) names its engine; the gates `kernel-test` and `tools-test` say `--jit off`, which is what they ran before; the new gate `jit-default` (`scripts/lower-build.sh`, a development image with tools and types, then the debug `kajo test --no-verify` with no engine named on the kernel and on that image; it fails unless both summaries read `engine=jit-hot` and no fallback line is printed; 226 s) is in the Smalltalk tier (after `tools-test`, so that tier now builds the lowering's library), the Swift tier and the core tier (after `kernel-test`) and the weekly run; `native-jit` joins the core tier's own list after `native-cc` (137 s), by a rule written first; the Smalltalk tier is `build-image dev-image kernel-test tools-test jit-default compiler-tests golden mac-shell-tests`, the Swift tier `clean-build swift-test tsan-load kernel-test jit-default linux apps new-check`, and the core tier 23 gates when no gate script changed (24 with `check-tier-test`); the Linux gate's `kernel-test` piece names no engine and asserts `engine=interpreter`, Linux's default; the `just kernel-test` recipe names no engine, so by hand it runs the default; `just arc-check` also builds the product's form (`swift build -c release --product kajo`, 48 s more) and prints `loop: <binary> interpret=0x... mod64=<n>` for both builds, failing nothing (nothing pins the loop), and `KAJO_ARC_LOOP_MOD=<n>` makes another offset fail it by hand (exit 3); `scripts/ab.sh` prints both sides' loop places and `scripts/ab-table.py` marks the table when they differ; `just new-check` ends each product's row with its loop place; `TestEngineTests` (8 tests, each running the `kajo` beside the test bundle) run in every test gate on the Mac and need the lowering's library, which the test gates build first; the compiler shard has 232 tests; `scripts/check-tier-test.sh` has 247 checks. Since serving under the JIT (2026-12-12, `docs/decisions/107-jit-serving.md`) a serving `kajo run <image> --protocol <socket>` with none of `--jit`, `--compile`, `--native` and `--bind-late` runs under the hot JIT on macOS (otherwise interpreted, with `fallback=<word>` on its start line and one line on stderr; `--jit off` names the interpreter; Linux's default is the interpreter), prints `kajo: engine=<e>` before its address line and `kajo: end engine=<e>` with the compile thread's counters last, and `session.open`'s answer carries `engine` (primitive 172); `--snapshot-at` beside `--protocol` is refused, exit 2; the gate `jit-default` also starts a serving `kajo` on the development image with no engine named (`scripts/serve-default.sh`) and fails unless its start line, `session.open`'s answer and its end line say `jit-hot` with code compiled and entered (232 s; 226 before); `scripts/serve-default.sh` owes `jit-default`; `scripts/check-tier-test.sh` has 253 checks, among them `scripts/ab-table.py`'s output over a fixture (`Tests/KajoCompilerTests/Fixtures/ab-table/`); `JitProtocolTests` (11: each protocol operation against compiled code in a real target), `ServeJitTests` (3), `ServeDefaultTests` (3, one with five fallbacks) and `ServeEngineTests` (the refusal) run in every test gate on the Mac and need the lowering's library; by hand: `KAJO_JIT_SERVE_ENGINE=off` (every test of `JitProtocolTests` must fail), `KAJO_JIT_SERVE_STRESS=stop|preempt` (under `preempt` the stepping test fails, interpreted too), `KAJO_JIT_SERVE_BROKEN=jitEntryIgnoresStepping`, `KAJO_LONG_CHAIN_SENDS` with `KAJO_LONG_CHAIN_BOUND` (the long-chain test's forced slow reply), and `KAJO_LINUX_JIT=hot` (the Linux gate's lowered kernels and its serving `kajo` under the JIT); the compiler shard has 211 tests and the tools phase 39 (193 and 39 before: decision 106's 232 was the two together); no tier's gate list changes. Since the Mac apps under the hot JIT, part A (2026-12-12, `docs/decisions/108-mac-apps-jit-part-a.md`) the gate `apps` reads the Mac shell's and the iOS shell's binaries for the compiler (the lines `compiler macos:` and `compiler ios:`; it fails unless the Mac shell holds `KajoAOT` and `KajoAppJit` symbols and the lowering's eight exported entries, and on any `KajoAOT` or `KajoAppJit` symbol, lowering entry name or exported `_kajo_lower_` entry in the iOS shell) and launches the built Kajo app as `mode=dev jit=hot quit=1`, failing unless its line says `session_engine=jit-hot` and `engine=jit-hot` with no `fallback=` (the check asks for the word and not for a method compiled; `KAJO_APPS_ENGINE_CHECK=0` leaves the launch out by hand); `mac-shell-tests` makes the same launch after `mode=tests` and `gl_check_mactests` fails on it; `just apps` builds the lowering's library in the Mac shell's build phase through `scripts/lower-build.sh`, so it needs the pinned Rust toolchain; the Kajo app and `mode=dev` run interpreted unless `jit=hot|all|product` is given (`DevMode.hotByDefault` is false by step 2's rule), and every shell result line and the launch report end `engine=<e>[ fallback=<word>]`; `scripts/dist.sh` signs the app with `scripts/kajo.entitlements` and stops when the app lacks the key or xcodegen has it (a dmg build, by hand); `WholeKernelTestRunTests` runs in the plain gates only (a row of `sizedTests`, the trait `plainGatesOnly`); `scripts/check-tier-test.sh` has 257 checks; `TargetWaitTests`, `ShellEngineTests` and `DebuggerProtocolTests`' two new tests (`aStoppedProcessStepsUnderAPreemptionAtEveryPoll`, `aProcessSuspendedInALoopSteps`) run in every test gate on the Mac; by hand: `KAJO_JIT_SERVE_FORK=idle` (the six forked-loop tests of `JitProtocolTests` must fail), `KAJO_BROKEN_TARGET_WAIT=timed|nowake` (the idle test, the work test of `TargetWaitTests` must fail) and `KAJO_SHELL_ENGINE_TEST=off` (three tests of `ShellEngineTests` must fail); the compiler shard has 220 tests, the tools phase 41, the VM shard 651 and the Linux gate's VM pieces 661; no tier's gate list changes. Since the hot JIT's set-up (2026-12-12, `docs/decisions/109-jit-setup.md`) the gates `apps` and `mac-shell-tests` also launch the Mac shell as `mode=tests jit=hot` and fail unless its line says `engine=jit-hot` with no fallback, every test passed and `jit_lowered` and `jit_entered` above 0 (`gl_check_hottests` in `scripts/gates-lib.sh`; the failing run is `KAJO_COMPILE_REFUSE=1`; by a rule written first, 56 s against 47 for `mac-shell-tests` and 156 against 157 for `apps`); `gl_check_mactests` reads the interpreted tests line as the last `mode=tests` line that is not a JIT's; `scripts/check-tier-test.sh` has 262 checks; `JitSetupTests` (5 tests, 6 cases) run in every test gate on the Mac and need the lowering's library; by hand: `KAJO_JIT_BROKEN=nosecondhalf` (`kajo test: --jit: needs its trampoline unit, and binds no module late`, exit 2) and `KAJO_JIT_UNIT0_FAIL=1` (a default falls back with `fallback=lowering`, an explicit `--jit` stops with exit 1); `GenerationalTests.sharedYoungObjectsAreClaimedOnceByParallelScavengers(.offload)` can run its 600 s out in `tsan-load` (once in fifty kept tables) until its wait is moved to the collector's progress; the compiler shard has 230 tests in 45 suites, the tools phase 41, the VM shard 651 and the Linux gate's VM pieces 661; no tier's gate list changes. Since where an image may be saved (2026-12-13, `docs/decisions/110-image-save-path.md`) `SavePathTests`, `ImageFolderTests` (with the confined write's two broken variants, `pathNotDescriptor` and `inPlace`, in the suite) and `SaveFolderTests` run in every test gate and in the Linux gate's VM pieces, and `SavePathHostTests`, `SavePathCommandLineTests` (each running the `kajo` beside the test bundle with `HOME` set to a directory of the test) and `TestEngineTests.anImageThatDoesNotLoadNamesNoEngineAsRun` in every test gate on the Mac; the waits of five tests are on the VM's progress (`Runtime.waitAllTerminatedOnProgress`: a quiet stretch of 120 s, 600 under the sanitizer, and a ceiling of 1800 s, 3600; the margins `<name>.quiet` and `<name>`), `GenerationalTests.sharedYoungObjectsAreClaimedOnceByParallelScavengers` among them, and `longBytes.runLongWork` keeps its 120 s deadline (THIN in the follow-up's tier, 97.8 s in `swift-test-load`); by hand: `KAJO_WAIT_HOLD_MS` with `KAJO_WAIT_GAP_MS` and `KAJO_WAIT_QUIET_S` (a forced quiet stretch); `kajo test` on an image that does not load prints `engine=none jit=<mode> jitState=never-ran`; the run line has `savesWritten`, `savesRefused` and `savesDropped` beside `snapshots`; the VM shard has 665 tests, the compiler shard 239, the tools phase 41 and the Linux gate's VM pieces 675; no tier's gate list changes. Since typing on an idle Mac, part 1 (2026-12-13, `docs/decisions/111-typing-idle-part-1.md`) `TypingIdleTests` (four tests: the App Nap activity, the per-key record over eight keys in the shell fixture, gap lines from planted times, the typing call) run in every test gate on the Mac, and `mainWorkerSample` has its row in `ClosedShellCallsTests`' table; a typing launch of `mode=devsession` writes `keys-<tag>-<run>.txt` unless `keyrecords=0` and its line ends `keys_file= keys_n= keys_gaps=`; the compiler shard has 243 tests, the tools phase 41, the VM shard 665; no tier's gate list changes. Since the developer UI's default on the Mac (2026-12-13, `docs/decisions/113-hot-default-on.md`) the Kajo app and the Mac shell's `mode=dev` run the hot JIT with no `jit=` (`DevMode.hotByDefault`, true on macOS only; `jit=off` names the interpreter; the measuring modes and the demo stay interpreted with no `jit=`); the gates `apps` and `mac-shell-tests` launch the built app as `mode=dev quit=1` with no `jit=`, failing unless its line says `session_engine=jit-hot` and `engine=jit-hot` with no `fallback=`, and as `mode=dev jit=off quit=1`, failing unless it says the interpreter in both words; `gl_check_mactests` asks for a hot `mode=dev` line and an interpreted one and fails on a fallback in any; the falling-back default is by hand (`KAJO_COMPILE_REFUSE=1 mode=dev quit=1`: `engine=interpreter fallback=refused`, exit status 0); `scripts/check-tier-test.sh` has 265 checks; the compiler shard has 244 tests, the tools phase 41, the VM shard 665; no tier's gate list changes. Since the Mac apps under the hot JIT, part B (2026-12-13, `docs/decisions/114-mac-apps-jit-part-b.md`) a generated app's Debug build on the Mac carries the compiler and runs the hot JIT with no `kajo-jit=` (`KajoApplication.hotByDefault`, true on macOS only; `kajo-jit=off` names the interpreter; a Release, iOS or simulator build carries no compiler and answers any `kajo-jit=` but `off` with one line and runs as it did); `new-check` asserts for `macos-debug` no debug dylib, `KajoAOT` and `KajoAppJit` symbols and `lower_entries=8`, and launches it with no `kajo-jit=`, failing unless it says `engine=jit-hot` with no fallback and `jit_lowered` and `jit_entered` above 0 after a loop evaluated over the protocol on loopback, and asserts for every Release row, `ios-debug` and `ios-simulator-debug` (the two iOS Debug rows are built again) `KajoAOT=0 KajoAppJit=0 lowering=0 lower_entries=0` (the gate took 379 s; 305 before); `scripts/app-roundtrip.sh mac` fails a Debug launch that does not say the engine `KAJO_ROUNDTRIP_JIT` names (empty: the app's default, the hot JIT; `kajo-jit=off`: the interpreter) and a Release launch that does not say `engine=module`; `scripts/dist.sh` builds `KajoAOT.xcframework` and `KajoAppJit.xcframework` for macOS alone and `Prebuilt/lib/libkajo_lower.a`, and stops when the library does not define the lowering's eight entries; `AppJitTests` (5 tests) and `AppProjectTests.theMacDebugBuildAloneCarriesTheCompiler` run in every test gate on the Mac and need the lowering's library; by hand: `KAJO_APP_JIT_TEST=nocompiler` (three of `AppJitTests`' tests must fail) and a generated project built with `ENABLE_DEBUG_DYLIB=YES` (`new-check` must fail; the app says `fallback=no-lowering` and runs); `DevelopmentAnswersTests`' `session.open` on a target with a stop standing can get no reply in `tsan-load` (once in decision 102's tier, once in this one's) until its cause is found; the compiler shard has 250 tests in 49 suites, the tools phase 41, the VM shard 665; `scripts/check-tier-test.sh` has 265 checks; no tier's gate list changes. Since inlined sends, part 1a (2026-12-14, `docs/decisions/115-inlined-sends-part-1a.md`) `DependencyTests` (6 tests, 12 cases, with the broken variants `depDeathKeepsGroup`, `depForwardKeepsGroup`, `publishIgnoresDeps` and `pollIgnoresUnbinding` as switches in the suite), `ColdNoGroupTests`, `LoopHandOverTests`, `NativeLayoutTests.theRecordOffsetsAreTheFixtures` and the random programs with dependencies (`randomProgramsAgreeWithTheirModelWithDependencies`, four configurations of ten seeds, not `perturbed`) run in every test gate, and `SavePathHostTests.theHostsOwnSaveWritesItsOwnImage` in every test gate on the Mac; the gate `seeded` holds four more variants at seeds 1 to 3 (`depDeathKeepsGroup`, `depForwardKeepsGroup`, `publishIgnoresDeps`, `pollIgnoresUnbinding`), `nativeRequestReadOutside` at seeds 14 to 16 and `nativeReuseOnStopEpoch` with the new leave off in its scenario; `just model-check` has 93 tests; `lower-test` reads 23 tests and a change to `lower/record-offsets.txt` is a change under `lower/`; `longBytes.runLongWork` waits on the VM's progress (the margins `longBytes.runLongWork.<x>.quiet` and the ceiling), with no clock; by hand: `KAJO_OPEN_NO_REPLY=1` (`DevelopmentAnswersTests.aSessionOpenWithNoAnswerSaysWhereTheTargetStoodByHand` prints the line a `session.open` with no answer leaves); the weekly run measures a device only when `devicectl` lists it as "connected" (on 2026-12-14 it measured none); the VM shard has 674 tests, the random shard 10, the compiler shard 251, the tools phase 42 and the Linux gate's VM pieces 685; `scripts/check-tier-test.sh` has 265 checks; no tier's gate list changes. Since inlined sends, part 1b (2026-12-14, `docs/decisions/116-inlined-sends-part-1b.md`) the native interface version is 5 and the facts' version 3, so every older module is refused at the bind; inlined sends are off by default (`NativeJitConfig.inlineByDefault`; `KAJO_JIT_INLINE=1` turns them on under `--jit`, `=0` off); `InlineTests` (16 tests, the broken variants `LOWER_BROKEN_INLINE_NO_COMPARE` and `LOWER_BROKEN_INLINE_WRONG_PC` in the suite), `RepublishTests` (with the broken variant `republishBeforeCodeEpoch` as a switch) and the random programs under the hot JIT with inlining, with and without a method-replacing thread (`randomProgramsAgreeWithTheirModelUnderTheHotJitInlining` and `...ReplacingMethods`, 8 configurations, past their ten seeds up to `KAJO_HOT_ENTRY_SEED_BOUND` until an inlined send ran, not under `preemptEveryPoll` and `stopEveryPoll`; the margin `random.inlineEdge.<config>.<label>`), run in every test gate and the soak; the gate `seeded` holds `republishBeforeCodeEpoch` at seeds 1 to 3; `just model-check` has 96 tests; `lower-test` reads 29 tests; `scripts/check-tier-test.sh` has 268 checks; the weekly run takes a physical device that `devicectl` lists as "connected" or "available (paired)", and a run that was to measure devices and measured none fails the step `devices` (`failed=1 (devices)`) and puts "NO DEVICE MEASURED" in its summary's first lines (`KAJO_WEEKLY_DEVICE_LIST` names a stand-in list, `weekly.sh --devices <list>` prints what it would measure); a request of the tests' clients whose wait runs out says where its target stood; by hand: `KAJO_INLINE_BROKEN=noframe|noroom` (no frame written traps with signal 5; no room check does not fail), `KAJO_DEP_INDEX_MEASURE=1`, `KAJO_DELAY_END_HOLD_MS`, `KAJO_REQUEST_NO_REPLY=1`; `AppServingTests.aDevelopmentBuildServesAtLaunchWithItsStoresToken` can get no reply to `evaluate` in `tsan-load` (the weekly run of 2026-12-14 and this part's tier) until what holds the main thread is found; the VM shard has 693 tests, the random shard 12, the compiler shard 251, the tools phase 43 and the Linux gate's VM pieces 706 (750 to 764 s a piece); no tier's gate list changes. Since inlined sends, part 2 (2026-12-15, `docs/decisions/117-inlined-sends-part-2.md`) the native interface version is 6 and the facts' version 4, so every older module is refused at the bind; under `--jit` the special forms are on by default (`NativeJitConfig.specialFormsByDefault`; `KAJO_JIT_SPECIAL_FORMS=0` turns them off), special sends made in compiled code are off (`specialSendsByDefault`; `KAJO_JIT_SPECIAL_SENDS=1`) and inlining stays off; the gate `jit-default` also fails unless both summaries' native events say the forms were on and answered (its line ends `special forms on <n> of 2, forms answered <n> of 2`, and reads 4 of 2 because each summary's native event is printed twice, so one summary of the two with the forms on would pass it: found, not fixed); `SpecialFormsTests` (13 tests, the broken variants `LOWER_BROKEN_FORM_NO_READONLY` and `_TRUNC_DIV` in the suite; `_NO_CHECK` is driven by no VM test), `SpecialSendsTests` (6, with `LOWER_BROKEN_SEND_WRONG_SELECTOR` and `_NUMBER`) and the random programs under the hot JIT with the special sends (`randomProgramsAgreeWithTheirModelUnderTheHotJitSpecialSends`, 8 configurations, steps from a stream of their own, `KAJO_RANDOM_SPECIALS`) run in every test gate and the soak; `AppServingTests`, `AppJitTests`, `JitSetupTests`, `ShellEngineTests` and `TypingIdleTests` are nested in the serialized parent suite `MainThreadSuites` and run one at a time; `lower-test` reads 32 tests; by hand: `KAJO_SPECIAL_FORMS_BROKEN=nobounds` (a store past the end, the heap verifier reports), `KAJO_SPECIAL_SENDS_BROKEN=argc` (answers wrong), `KAJO_MAIN_HOLD_S=<s>` (`MainThreadHoldTests`: the serving test's no-reply forced), `KAJO_JIT_TALLY=1` (the run line's `jitSlowSpecial`, `jitSlowExec` and `jitSlowPrim`: calls into the VM by special selector, instruction and primitive) and `KAJO_MEMORY_LINE=1` (where a launch's memory is); not reached by a test: the post-store check's half of the `at:put:` form, a stepped Process at a special send, a callee replaced while a worker is held inside a special site; the VM shard has 712 tests, the random shard 13, the compiler shard 252, the tools phase 43 and the Linux gate's VM pieces 726; `scripts/check-tier-test.sh` has 268 checks and `just model-check` 96 tests; no tier's gate list changes. Since inlined sends, part 2b (2026-12-15, `docs/decisions/118-inlined-sends-part-2b.md`) under `--jit` the special forms, the special sends made in compiled code and inlining are all on by default (`NativeJitConfig.specialSendsByDefault` and `inlineByDefault` are true; `KAJO_JIT_SPECIAL_SENDS=0` and `KAJO_JIT_INLINE=0` turn them off), which replaces the sentence before this one where it says off; the gate `jit-default` counts each summary once, by its `native: ` line, and fails unless both say the forms, the special sends and inlining on and working (its line ends `native events 2 of 2, special forms on 2 of 2, forms answered 2 of 2, special sends on 2 of 2, made 2 of 2, inlining on 2 of 2, inlined 2 of 2`); `scripts/shell-report.py` counts no row from an empty piece of a line; `SpecialPathsTests` (6 tests, each path's broken variant in the suite: `LOWER_BROKEN_FORM_NO_CHECK`, `goOnIgnoresStops`, `depDeathKeepsGroup`) and `SpecialSendHelperTests` (2) run in every test gate, and tests that count the VM's calls of special sends name their switches (`formsRuntime`, `sendsRuntime`); `lower-test` reads 33 tests; by hand: `KAJO_MAIN_HOLD_S=<s>` also marks two tests of `DevelopmentAnswersTests` (a held main thread does not force their `session.open`'s no-reply); `randomProgramsAgreeWithTheirModelUnderTheHotJitInliningReplacingMethods(collectEveryAllocation)` took 94 to 258 of its 300 seeds in six kept runs (the margin `random.inlineEdge.collectEveryAllocation.inline-replacing`) and fails at 300, so a failure on that line in `tsan-load`, `swift-test-load` or the soak is thin until the next part drives it; Xcode updated itself to 27.3 (27C47) on 2026-12-15 at 02:38, `apps`, `new-check` and `ios-check` run on it since, and `matrix-iphone` and every device run fail at their build until the owner installs its device components; the VM shard has 720 tests, the random shard 13, the compiler shard 252, the tools phase 43 and the Linux gate's VM pieces 734; `scripts/check-tier-test.sh` has 277 checks and `just model-check` 96 tests; no tier's gate list changes. Since inlined sends, part 3 (2026-12-15, `docs/decisions/119-inlined-sends-part-3.md`) the native interface version is 8 and the facts' version 6, so every older module is refused at the bind; under `--jit` the primitive forms and the exec forms are on by default (`NativeJitConfig.primFormsByDefault` and `execFormsByDefault`; `KAJO_JIT_PRIM_FORMS=0` and `KAJO_JIT_EXEC_FORMS=0` turn them off) and a method's blocks compiled with it are off (`blocksWithMethodByDefault`; `KAJO_JIT_BLOCKS=1`); the gate `jit-default` also fails unless both summaries say the primitive forms on and answering and the exec forms on with `class_of` answered (its line ends `primitive forms on 2 of 2, answered 2 of 2, exec forms on 2 of 2, class_of answered 2 of 2`); `gates.log`'s first line of a tier and the start line of each gate that calls Xcode (`apps`, `new-check`, `mac-shell-tests`, every `matrix-*`) name `xcode=<version>/<build>`, a run's last line ends `xcode-changed=<start>-><end>` when Xcode changed under it, and the weekly run logs the same (`gl_xcode`, `GL_XCODEBUILD` a stand-in for the test); `PrimFormsTests` (9 tests, the broken variants `LOWER_BROKEN_PRIM_NO_BOUNDS`, `_NO_LONG` and `_NO_BARRIER` in the suite), `ExecFormsTests` (6), `BlocksWithMethodTests` (4, the broken variant `jitBlocksAddedRaw` in the suite), `DependencyTests.aDependencyThatDiesInAnAllocationsCollectionUnbindsTheGroup` (with its broken case), `LoweringTests.theStoreTableOfTheCompileThreadsShapesNamesEveryStore` (a row of `linuxRows`; its broken variant `LOWER_BROKEN_FORM_PLAIN_STORE`) and the random programs under the hot JIT with the part's three switches on (`randomProgramsAgreeWithTheirModelUnderTheHotJitPart3`, 8 configurations of 10 seeds, tallies of its own) run in every test gate and the soak; the inlining random suite with a replacing thread chases no seeds under `collectEveryAllocation` any more (the forcing test holds its event), which replaces decision 118's thin line; `lower-test` reads 34 tests and `just model-check` has 98; by hand: `KAJO_PRIM_FORMS_BROKEN=slotat` (`slotAt:` with no upper bound traps at `KajoVM/ObjectMemory.swift:241`); not reached by a test: a primitive form or `class_of` in the random programs, a byte object held relocating under a form, a class removed between two `class_of` reads, a store table made with this part's flags; `matrix-iphone` and every device run still fail at their build until Xcode 27.3's device components are installed; the VM shard has 741 tests in 35 suites, the random shard 14, the compiler shard 252, the tools phase 43 and the Linux gate's VM pieces 756; `scripts/check-tier-test.sh` has 280 checks; no tier's gate list changes. Since inlined sends, part 4 (2026-12-16, `docs/decisions/120-inlined-sends-part-4.md`) the native interface version is 9 and the facts' version 7, so every older module is refused at the bind; under `--jit` the allocation forms and the allocation primitives are on by default (`NativeJitConfig.allocFormsByDefault` and `allocPrimsByDefault`; `KAJO_JIT_ALLOC_FORMS=0` and `KAJO_JIT_ALLOC_PRIMS=0` turn them off) and a method's blocks compiled with it are still off; the gate `jit-default` also fails unless both summaries say both on and answering; `scripts/store-check.awk` fails an allocation whose state word is not stored last; `AllocSplitTests`, `AllocFormsTests`, `AllocClosureTests`, `AllocLiteralTests` (the test of the folded block literal), the broken variants' suite, `AllocVersionTests`, `Part4LeftoverTests` (`class_of` across an index taken again by another class, a ByteArray held RELOCATING under the forms) and the random programs under the hot JIT with the part's switches on (`randomProgramsAgreeWithTheirModelUnderTheHotJitPart4`, 14 configurations of 10 seeds, tallies of its own) run in every test gate and the soak; `lower-test` reads 35 tests; `matrix-iphone` builds and passes again since the owner installed Xcode 27.3's device components (2026-12-15, 17:12); by hand: `KAJO_ALLOC_DISASM=<dir>` (the new shapes' disassembly) and `kajo test --jit all --verify-level all` on the kernel image, which a part that changes what is compiled runs before its rule; not reached by a test: `primBasicNew`'s refusals through the form one by one, a `basicNew` made in compiled code asserted in the random programs, the form under `collectAtEveryAllocation` itself; the VM shard has 760 tests in 42 suites, the random shard 15, the compiler shard 252, the tools phase 43 and the Linux gate's VM pieces 776; `scripts/check-tier-test.sh` has 281 checks and `just model-check` 98 tests; no tier's gate list changes. Since calling C, part 1 (2026-12-16, `docs/decisions/121-calling-c-part-1.md`) the package builds C and assembly sources (`Sources/CFFI`, libffi 3.8.3) in every build that makes `kajo` or the tests; the gate `jit-default` also fails unless both summaries say a method's blocks were compiled with it (`jitBlocks` 1 and a block added); `apps` and `new-check` print and require `ffi=0 KajoForeign=0` for every product; `native-cc`'s size ceilings are 3 663 440 bytes on the kernel image and 3 663 387 on the Sample's; `ForeignEngineTests` (the engine from Swift, on the Mac and on Linux), `ForeignCallTests`, `ForeignFollowupTests` (the faults' tests: super, the resolution race, `free` terminated at every poll and by two senders, the finalizer counted in C, a saved image, a run with an Ephemeron), `AllocRefusalsTests` and the kernel's `ForeignTest` (crc32 and compress through libz) run in every test gate, the kernel's tests in the Linux gate's `kernel-test` piece too; by hand: `KAJO_FOREIGN_BROKEN=heapPointerPassed` (fails nothing yet); not reached by a test: an object moved by the relocator during a call; the kernel has 280 tests, the compiler bundle 277, the VM bundle 764 and the Linux gate's VM pieces 780; `scripts/check-tier-test.sh` has 283 checks; no tier's gate list changes. Since calling C, part 2 (2026-12-17, `docs/decisions/122-calling-c-part-2.md`) `ExitTerminationTests` (a Process terminated at every poll of each exit the kernel has, of exits left by a return inside another, and a second termination after it), `ForeignCopyNeededTests`, `ForeignCopyTests`, `ForeignDirectTests`, `ForeignLengthTests`, `ForeignCheckTests`, `ForeignMemoryTests` and `ForeignCacheTests` run in every test gate on the Mac, `StackDepthTests` measures blocks whose send is inlined, `native-cc`'s size ceilings moved with the kernel's growth (3 758 198 bytes on the kernel image and 3 757 806 on the Sample's), and `kajo test` prints a `foreign=` line with the calls, the refusals, the buffers passed where they lie and copied, and the checking mode's findings; by hand: `kajo run|test --foreign check`; narrower than it sounds: the held direct buffer runs with no concurrent marker, because a stop waits for a call until the next part; the VM shard has 764 tests in 44 suites, the random shard 15, the resume shard 2, the compiler shard 302 in 66 suites, the tools phase 43, the kernel 285 and the Linux gate's VM pieces 780; no tier's gate list changes. Since calling C, part 3 (2026-12-19, `docs/decisions/123-calling-c-part-3.md`) `ForeignAwayTests`, `ForeignAwayHoldTests`, `ForeignAwayEndTests` and `ForeignAwayFollowupTests` (each serialized, under `ForeignCSuites`) run in every test gate on the Mac, the random programs call C in every test gate (`Tests/KajoVMTests/Workers/RandomForeignPrograms.swift`, a Swift engine standing for C, every configuration interpreted and hot), the gate `seeded` holds `awayNoDoor` at seeds 4 to 6 (`awayNotScanned` is not found in 40 seeds and has no row), `just model-check` has 111 tests, the two broken variants of `ForeignCopyNeededTests` that give C a moving body run in the plain gates only (a row of `sizedTests`), and the run line has `foreignDoorWaits`, `foreignHeldRefused`, `sparesStarted`, `sparesExhausted`, `watcherWakes`, `watcherLooks` and `overCapLeaves`; by hand: `KAJO_AWAY_BROKEN=notScanned` (a trap at `KajoVM/ObjectMemory.swift:206`) and `KAJO_AWAY_DOOR_VERIFY=1` (a trap, `a worker came back from C while the stop's work ran`); failed once each on the way and not explained: `MarkerThreadTests.markingCompletesPromptlyAfterIdling` (a 3 s clock), `ForeignAwayTests`' held install under the start's rule, and on Linux `randomProgramsAgreeWithTheirModelWithDependencies(preemptEveryPoll)` (its helper tally's key is the configuration's name alone, which another suite shares); the VM shard has 766 tests in 44 suites, the random shard 17, the resume shard 2, the compiler shard 320 in 70 suites, the tools phase 43, the kernel 285 and the Linux gate's VM pieces 784; no tier's gate list changes. Since calling C, part 4a (2026-12-19, `docs/decisions/124-calling-c-part-4a.md`) a call goes away and comes back the mutex way by default (`ForeignTestSwitches.fastWayByDefault` false), and `KAJO_AWAY_MUTEX=0` in the environment is the fast way by hand (`=1` the mutex way); `ForeignFastWayTests` (serialized, under `ForeignCSuites`: a stop and a round with a thread held between its store and its load in each of four places, the door, the record's readings, each broken variant) run in every test gate on the Mac, and `TallyRuleTests.everySuiteThatCallsTheHelperHasAKeyOfItsOwn` in every test gate; the gate `seeded` holds three more variants (`fastNoLoadAfterBack` at seeds 3 to 5, `fastStopperLoadsFirst` at 15 to 17, `fastBackReadAsAway` at 9 to 11; `fastNoLoadAfterAway` is not found in 2000 seeds and is held by a forcing test) and `publishLineBeforeUnit` at seeds 14 to 16; `just model-check` has 124 tests; the run line has `foreignAwaySlow` and `foreignDoorSlow`; not reached by a test: a round's stack scanned by both, the relaxed-ordering variants (the model's only); no gate times calls from several workers at once; the VM shard has 767 tests in 44 suites, the random shard 17, the resume shard 2, the compiler shard 328 in 71 suites, the tools phase 43, the kernel 285 and the Linux gate's VM pieces 785; no tier's gate list changes. Since calling C, part 4b (2026-12-19, `docs/decisions/125-calling-c-part-4b.md`) `just arc-check` has check 6: the retain and release sites of a binding's call, counted per family of functions in `ForeignCall.o` and failing above the number written in `scripts/check-hot-path-arc.sh` (`foreignPrimitive`, `foreignCall` and `foreignCallMade` 0, `foreignCallLookingUp` 2, `foreignArgument` 7, `foreignAnswer` 3; a change that moves a number writes it in the same commit and says why; the gate reads 162 of 162 names); part 4a's fast way is out of the tree, so `KAJO_AWAY_MUTEX`, `ForeignFastWayTests`, the counters `foreignAwaySlow` and `foreignDoorSlow` and the seeded variants `fastNoLoadAfterBack`, `fastStopperLoadsFirst` and `fastBackReadAsAway` are gone and `publishLineBeforeUnit` is held at seeds 4 to 6 again (the sentence before this one is of code no longer there); `ForeignParallelTests` (serialized, under `ForeignCSuites`: eight callers at once on one binding and on eight, a binding compiled again while eight workers call it, the watcher's looks in a stop with the broken variant `watcherActsInStop`) run in every test gate on the Mac, the stop test in the plain gates only in a tier (a row of `sizedTests`; about 75 s there) and under the sanitizer in the weekly run; `just model-check` has 130 tests (the run slots' model, whose word configurations are not in the product); the run line has `watcherTwice`, `watcherTwiceInStop`, `watcherActs` and `watcherLooksInStop`, and `foreignCalls` is the sum of the workers' own counts; not reached by a test: a broken variant of the rebind test or of the per-worker count; no gate times calls from several workers at once; the VM shard has 767 tests in 44 suites, the random shard 17, the resume shard 2, the compiler shard 323 in 71 suites, the tools phase 43, the kernel 285 and the Linux gate's VM pieces 785; no tier's gate list changes. Since calling C, part 4b's follow-up (2026-12-20, `docs/decisions/126-calling-c-part-4b-follow-up.md`) a call goes away and comes back the lock-free way by default (`ForeignTestSwitches.fastWayByDefault` true), and `KAJO_AWAY_MUTEX=1` in the environment is the mutex way by hand (`=0` the lock-free way), which replaces the two sentences before this one where they say the mutex way is the default and the fast way is out of the tree; `ForeignFastWayTests` runs in every test gate on the Mac again, `ForeignParallelTests`' eight-callers and rebind tests run both ways, and the run line has `foreignAwaySlow` and `foreignDoorSlow` again; the gate `seeded` holds `fastNoLoadAfterBack` at seeds 3 to 5, `fastStopperLoadsFirst` at 15 to 17 and `fastBackReadAsAway` at 9 to 11 again and `publishLineBeforeUnit` at 14 to 16 (`fastNoLoadAfterAway` is not found and is held by a forcing test); `just arc-check`'s check 6 is unchanged (`foreignCallLookingUp` 2); `just model-check` has 130 tests; thin until part 4c's step 0 gives them their order: `ForeignAwayFollowupTests.aDelayFiresWhileEveryRunnerIsInC(2, broken)` in `tsan-load` and `SafepointTests.operationsWhileOtherWorkersRun` in `test-release` (each failed the follow-up's tier once, 0 of 10 and 0 of 53 counted runs after); the VM shard has 767 tests in 44 suites, the random shard 17, the resume shard 2, the compiler shard 332 in 72 suites, the tools phase 43, the kernel 285 and the Linux gate's VM pieces 785; no tier's gate list changes. Since calling C, part 4c (2026-12-20, `docs/decisions/127-calling-c-part-4c.md`) `ForeignSpanTests` and `ForeignErrnoTests` (each serialized, under `ForeignCSuites`, interpreted and under the hot JIT, with the broken variants `spanWholeWords`, `spanLengthOfObject` and `errnoAfterDoor` in the suites) run in every test gate on the Mac, the kernel's `ForeignTest` has `testCrc32OfASpan` and `testErrnoOfClose` (287 kernel tests, on the Mac and in the Linux gate's `kernel-test` piece), the compilers' corpus has eight `<errno>` rows and the syntax fuzzer one more seed, the types package's asserted test count is 36, `just arc-check`'s check 6 has four more families (`foreignSpanArgument` at most 15, its refusal messages; `foreignSpanRoots`, `foreignSpanRootsRelease` and `foreignKeepErrno` 0; `foreignArgument` reads 6 under a limit of 7; 162 of 162 names), `native-cc`'s size ceilings are 3 832 764 bytes on the kernel image and 3 833 131 on the Sample's, the run line and `kajo test`'s `foreign=` line have `foreignSpans` and `foreignErrnoCalls`, `ForeignAwayFollowupTests.aDelayFiresWhileEveryRunnerIsInC` and `SafepointTests.operationsWhileOtherWorkersRun` make their order (which ends decision 126's thin line); by hand: `KAJO_SPAN_NOT_ROOTED=1` (a trap at `KajoVM/ObjectMemory.swift:197`); not reached by a test: a span in the random programs, `Foreign errno` after a resume, a `free` sent during a span's call; no gate times a call with a buffer, from one worker or from several; the VM shard has 767 tests in 44 suites, the random shard 17, the resume shard 2, the compiler shard 350 in 74 suites, the tools phase 43, the kernel 287 and the Linux gate's VM pieces 785; no tier's gate list changes. Since calling C, part 4c's follow-up (2026-12-21, `docs/decisions/128-calling-c-part-4c-follow-up.md`) `ForeignSpanSlotTests` and `ForeignCountsTests` (each serialized, under `ForeignCSuites`; the counts test interpreted and under the hot JIT, with the broken variant `countersOneWorker` in the suite) run in every test gate on the Mac, `ForeignArgument`'s size has a test (72 bytes), `just arc-check`'s check 6 reads `foreignArgument` at most 6 (162 of 162 names), the stop verifier fails a worker's span slot that holds an object outside a call, and the run line's `foreignDirect`, `foreignCopied`, `foreignSpans` and `foreignErrnoCalls` are sums of the workers' own counts; by hand: `KAJO_SPAN_SLOT_KEPT=1` (a trap, `worker 1's span slot 0 holds an object outside a call`); not reached by a test: a forward during a span's call; thin until the next Swift-tier module's step 0 fixes them as tests: the relocation kernel tests (`oldheap...` and `fragment...UnderAggressiveRelocationMatchesStopTheWorld`) in a weekly run's `swift-test-load` and `tsan-load`, where the kernel ends before the collector's second selecting cycle (three failures in the weekly run of 2026-12-21, one in that of 2026-11-08, none in any tier), `ForeignAwayTests.aStopDuringAHeldCallReturnsAtOnce` in `swift-test-load` (the hold never seen in 120 s; three times in three modules) and `ForeignAwayFollowupTests.aDelayFiresWhileEveryRunnerIsInC`'s broken cases under the sanitizer; the weekly run took 6 h 21 min (4 h 14 the week before), its sanitizer gates 97 and 113 minutes; the VM shard has 767 tests in 44 suites, the random shard 17, the resume shard 2, the compiler shard 358 in 76 suites, the tools phase 43, the kernel 287 and the Linux gate's VM pieces 785; no tier's gate list changes. Since the thin tests of 2026-12-21 (2026-12-21, `docs/decisions/129-thin-tests-1221.md`; test code only) the relocation kernel tests (`oldheap...` and `fragment...UnderAggressiveRelocationMatchesStopTheWorld`) run the kernel in whole rounds on one runtime until two cycles selected blocks (at most eight rounds, each round's checksum the oracle's, a round that begins no marking cycle fails; the margins `relocation.oldheap.rounds` and `relocation.fragment.rounds`, kind ceiling), which ends decision 128's thin line for them by a forcing run and not yet by a weekly run (the first in that layout is 2026-12-28's); `aDelayFiresWhileEveryRunnerIsInC` puts every runner into C before its Delay falls due and voids a round in which it could not (at most four rounds; the margins `foreign.followup.delay.rounds.<workers>.<broken>` and `foreign.followup.delay.settle`); a wait for a held call that runs out prints the holds since the case's start and before its reset (`HoldCounts`: entered, left by a release, left by the bound, releases asked, inside); by hand: `KAJO_RELOC_MARKER_SLOWDOWN=<n>` (at 64 the old form read one selecting cycle in each of its three runs and the new one passes in two rounds), `KAJO_HOLD_RELEASE_EARLY=1` and `KAJO_FOLLOWUP_IDLE_SPARE=1`; thin and named until this module's follow-up gives them their order: `ForeignAwayFollowupTests.aCallThatGoesAwayWhileTheWatcherDecidesToSleepIsSeen` (it failed this module's `swift-test`; 3 of 10 on the start and 2 of 10 on the head beside twelve loops) and `TargetWaitTests.workAfterIdlingGetsItsTurns` (once; 0 of 20 counted); still thin, cause not known: `ForeignAwayTests.aStopDuringAHeldCallReturnsAtOnce` in `swift-test-load`; `ForeignCSuites`, serialized, is 5100 s of a weekly run's `tsan` and 5279 s of its `tsan-load` (`ForeignAwayEndTests` 2683 and 2937 s of it), and nothing was cut; the test counts are unchanged (the VM shard 767 tests in 44 suites, the compiler shard 358 in 76, the random shard 17, the resume shard 2, the tools phase 43); no tier's gate list changes. Since the thin tests' follow-up (2026-12-21, `docs/decisions/130-thin-tests-1221-follow-up.md`; test code only) `ForeignAwayFollowupTests.aCallThatGoesAwayWhileTheWatcherDecidesToSleepIsSeen` runs its VM with no time slice (`foreignShell(... sliceMs: 0)`) and `TargetWaitTests.workAfterIdlingGetsItsTurns` reads its turn count with a bounded wait (the margin `targetWait.work.<selector>.counted`), which ends the sentence before this one's "thin and named" line for both, by forcing runs and not by a natural failure reproduced (by hand: `KAJO_WINDOW_SPIN=1` and `KAJO_TARGET_WAIT_SPIN=1`; the second fails the old test about one run in two); `BodyClock` prints a test's own body time (`kajo-margin name=body.<name> kind=time`, and `body.<name>.<phase>`) for every test of `ForeignAwayEndTests`, the long tests under `ForeignCSuites`, the seven random suites of decision 129 and `ExitTerminationTests`; the sentence before this one's 2683 and 2937 s of `ForeignAwayEndTests` are the suite's span and not its cost (its six bodies add to 96 to 200 s under the sanitizer), and the length of the compiler shard under the sanitizer is `ExitTerminationTests`, serialized, whose 23 bodies add to 3405 s of a shard of 3896 s by hand and 3862 of 5770 s in a tier's `tsan-load` (212 s in the plain gate), with `ForeignCSuites`' bodies about half its span; nothing was cut and the suite unserialized is tried as step 0 of the resume list; still thin, cause not known: `ForeignAwayTests.aStopDuringAHeldCallReturnsAtOnce` in `swift-test-load`; the test counts are unchanged; no tier's gate list changes. Since the resume list (2026-12-22, `docs/decisions/131-resume-list.md`; kernel and test code only) the kernel has 298 tests (`ResumeListTest`, 11; on the Mac and in the Linux gate's `kernel-test` piece), `ResumeListRoundTripTests` (six round trips over the snapshot fixture: order, a raising member, a removed class, a class joined in a resumed image, a waiter, a save at a poll) runs in every test gate on the Mac and `ResumeListForeignTests` under `ForeignCSuites`, and under a tier's sanitizer gate `ExitTerminationTests` runs smaller (the two every-poll tests at every second poll, the nested-exit test with no second termination; rows `ExitTerminationTests.everyPoll` and `ExitTerminationTests.nestedSecond` of `sizedTests`; each case prints `exit-size test= size= sanitizer= pollStep= seconds=`), whole in the plain gates of every tier and in the weekly run (the owner, 2026-12-21: "yes to smaller suite"), which took the compiler shard under the tier's sanitizer from 5770 to 5156 s, now as long as `ForeignCSuites`; by hand: the resume list's broken variants (edits of the kernel written in `docs/modules/resume-list.md`); found there and open until the follow-up: a restarted image run by `kajo run` that calls C does not exit (older, since decision 121; no gate ends a restarted run that called C), and a resume whose Process is terminated in a hook is not counted; the VM shard has 767 tests in 44 suites, the random shard 17, the resume shard 2, the compiler shard 365 in 78 suites, the tools phase 43; no tier's gate list changes. Since the resume list's follow-up (2026-12-22, `docs/decisions/132-resume-list-follow-up.md`) `ResumeRunTests` (serialized; two tests, each interpreted and under the hot JIT, each running the `kajo` beside the test bundle with a home and a save folder of its own; the margins `resumeRun.first.<w>.<jit>` and `resumeRun.again.<w>.<jit>` against 60 s, 300 under the sanitizer) and `ResumeListRoundTripTests.aMemberThatTerminatesTheResumeStillLetsTheWaitersGoOn` run in every test gate on the Mac, and the hot cases need the lowering's library; `CoreWordRuleTests` has a row for `ForeignState.tableRoots`; the calling-C suites in a test shard of their own were tried under a clause and taken back (`tsan-load` 5405 s against 5900 s, where 600 s less were asked), so `scripts/test-bundles.sh` and `scripts/check-tier-test.sh` are as they were (283 checks); `check-tier-test` fails two of its weekly checks when a process of Kajo runs beside it, so it is run alone; thin, named in three records now (56, 83, 132) and not explained: `ProjectDirectoryTests.eachTargetWritesOnlyIntoItsOwnDirectory` in a test gate's tools phase (it failed this module's `swift-test-load`; the test makes no VM); the VM shard has 767 tests in 44 suites, the random shard 17, the resume shard 2, the compiler shard 368 in 79 suites, the tools phase 43, the kernel 298; no tier's gate list changes. Since calling C, part 4d (2026-12-22, `docs/decisions/133-calling-c-part-4d.md`) `ForeignMainWorkerTests` and `ForeignMainThreadTests` (each serialized, under `ForeignCSuites`; interpreted and hot; the broken variants `shutdownIgnoresMain`, `noDeadlineAfterCall`, `mainThreadNotChecked` and `mainThreadThreadNotChecked` as switches with their rows in `SwitchTableTests`), `ForeignMainServeTests` (a serving `kajo` beside the test bundle), `ForeignMainRuntimeTests` (under `MainThreadSuites`: it takes the test process's main thread) and `ProjectDirectoryTests.aStoppedFakeTargetNeverTakesTheNextTargetsConnection` run in every test gate on the Mac, the kernel's `ForeignTest` has `testAMarkedBindingSentOffTheMainWorkerIsRefused` and `testOnMainDoRunsItsBlockOrSaysWhyNot` (300 kernel tests, on the Mac and in the Linux gate's `kernel-test` piece), the compilers' corpus has nine `<mainThread>` rows and the syntax fuzzer one more seed, `just model-check` has 134 tests, `just arc-check`'s check 6 is unchanged (162 of 162 names), no size ceiling of `native-cc` moved; by hand: `KAJO_MAIN_CLOSE_BROKEN=1` (signal 11: the VM freed under a main worker in C) and `KAJO_SERVE_BROKEN=waitsForC` (a serving `kajo` that does not end in 60 s); thin until the next core module's step 0 drives it: `ForeignFastWayTests.readingsOfCallsBackToBackAreWhole` in `swift-test-load` (a count over two seconds of wall clock; 1 of 10 on each commit beside twelve loops), and `TypeCheckerTests.aTargetWithoutTheCheckerRefusesTheRequest` got no reply to `protocol.describe` once in `tsan-load` (decision 122's shape, 0 of 3 alone); not reached by a test: a save inside the helper's block read after a restart, a termination at every poll of the helper, the part's Swift tests on Linux; no gate times a Delay or other ready work beside a Process that loops over short C calls (0.15 s a step on one background worker, older than the part); the VM shard has 767 tests in 44 suites, the random shard 17, the resume shard 2, the compiler shard 385 in 83 suites, the tools phase 44, the kernel 300 and the Linux gate's VM pieces 785; `tsan-load` took 6548 s; no tier's gate list changes. Since calling C, part 4e (2026-12-23, `docs/decisions/134-calling-c-part-4e.md`) `ForeignSliceTests` (two forcing tests, each interpreted and hot: one looper beside Delays, two loopers beside helper rounds, at most a quarter of the wake-ups slow, the margins `foreign.slice.delay.slow.<hot>` and `foreign.slice.helper.slow.<hot>`; eight loopers beside stops, collections, a terminate and a save) and `ServedSaveTests` (under `MainThreadSuites`: an image saved inside a serving target serves again; a save inside the helper's block) run in every test gate on the Mac, `ForeignMainWorkerTests` has the close of a main worker held in a turn with its broken variant `mainTurnUnbounded` in the suite, `ExitTerminationTests` terminates at every poll of `ProcessorScheduler onMainDo:` (sized as its neighbours under a tier's sanitizer gate; 260 to 290 s more there), `ForeignFastWayTests.readingsOfCallsBackToBackAreWhole` waits for 400 readings on the call's progress (which ends decision 133's thin line for it), `just model-check` has 137 tests, both new switches have their rows in `SwitchTableTests`, the run line has `watcherWaited` and a serving `kajo` that called C prints a `kajo: foreign` line before its end line; by hand: `KAJO_SLICE_BROKEN=1` (the start's watcher: every wake-up 1024 or 2048 calls; beside load every round is void); not reached by a test: more loopers than runner threads, the request Processes a resumed image was saved with, a background worker held in a host callback at a close; no gate times a Delay beside looping callers; the VM shard has 767 tests in 44 suites, the random shard 17, the resume shard 2, the compiler shard 393 in 85 suites, the tools phase 44, the kernel 300 and the Linux gate's VM pieces 785; `tsan-load` took 6462 s; no tier's gate list changes. Since calling C, part 5, part 1 (2026-12-23, `docs/decisions/135-calling-c-part-5-part-1.md`; trials only, no product code, test or gate script changed) the tier tool names the Swift tier for a script or a diff file under `experiments/` (19 of that commit's 22 files chose it), which a trials part owes like any other; the Swift tier on a5d297ae read `failed=0` in 8755 s with seven of its eight gates run through `scripts/gates-lib.sh` by the agent and the four Linux pieces (`build golden kernel-test stop`) by the main session on 9eeff164, the first gates on macOS 27.3.1 (`tsan-load` 7071 s, 6462 in part 4e's tier; one run, not explained); the test counts are unchanged; no tier's gate list changes.
`just check [base]` (`scripts/check-tier.sh`, built 2026-11-07 in the
gate-tiers module, `docs/modules/gate-tiers.md`) decides the tier from
`git diff --name-only <base>...HEAD` plus the working tree (`origin/master`
by default), prints the files that chose it and runs the tier's gates one
after another into `.build/check/<date>/` with a `gates.log` naming the
commit and the toolchain per gate (`--dry-run` lists them, `--tier`
overrides, `KAJO_CHECK_OUT` moves the output); a docs-only diff exits 0
in 0.1 s saying so, and two tiers owe the higher. As built the Smalltalk
tier also builds the development image and runs the tools' tests, the
Swift tier runs `just model-check` when `models/` changed and every
fuzzer whose reader the diff touches (`Sources/KajoDev`: protocol;
`Sources/KajoCompiler`: syntax; a fuzz target or its seeds: that one;
the kasm parser and the snapshot loader live in `Loader/`, which is the
core). A module's hand-back runs the tier on its final code commit
through `just check` and quotes that `gates.log`. The
full set with the device matrix runs weekly on the mini (Monday 02:00 since the owner's
decision of 2026-11-14, Sunday before;
the LaunchAgent `dev.katajamaki.kajo.weekly` running `scripts/weekly.sh`,
loaded by the main session on 2026-11-08, writing `~/kajo-weekly/<date>/`
with a `summary.md` that tabulates every matrix's raw rows, `just
weekly-status`; it refuses, exit 0 and one line in
`~/kajo-weekly/weekly.log`, when a `kajo`, `swift-build`, `swift-test`,
`xcodebuild`, `KajoShell`, `Sample` or `yes` process of the user runs
outside its own process group, so no agent starts a gate or a device run
on a Monday morning without reading that log first, and nothing of Kajo
is started while a weekly run is in progress). No paid CI: the repository is public but fuzzing,
ThreadSanitizer and macOS runners do not run on GitHub; releases are
built on the mini and uploaded.

Experiments are evidence, not production code; `docs/VERIFICATION.md` says
how the production core is built from them and lists the verification
layers it needs: a checked build with every verifier on, the stop-the-world
collector kept as an oracle, stress modes, randomized programs, schedule
perturbation, a model of the concurrent protocols, loader fuzzing, counters
as telemetry, and device runs. Read it before starting `Sources/KajoVM`.

## Decisions

Architecture decisions live in `docs/adr/`, one per file (0001 to 0017;
0016, inlined sends, accepted by the owner on 2026-12-11 and built in
decisions 115 to 120; 0017, calling C, 2026-12-16, being built),
each pointing at the experiment that produced its evidence and carrying
"Built" notes from the modules that built it. ADRs 0003, 0006 and 0008 carry
device measurements from an iPhone 17 Pro (experiments/device-measurement
and entry-locality) and energy measurements (experiments/power: marker at
utility, young collector at user-initiated on device; the marker's timed
wait is the VM's whole idle cost). Read them before touching the areas they
cover.

What each module measured, decided and left undone, with the owner's
answers, is one record per module in `docs/decisions/` (its README has the
rules). Read the record of an area before changing the area. Until
2026-11-15 the records were one paragraph here.

 - `docs/decisions/00-adrs-0001-to-0008.md`: ADRs 0001 to 0008
 - `docs/decisions/01-module-08a-object-model.md`: Module 8a: object model and bytecode set (ADR 0009)
 - `docs/decisions/02-module-08b-kernel-image.md`: Module 8b: the kernel image
 - `docs/decisions/03-module-08c-image-processes.md`: Module 8c: Processes saved in the image
 - `docs/decisions/04-module-08d-kernel-live.md`: Module 8d: live methods, class variables, the release flag
 - `docs/decisions/05-module-09a-shells.md`: Module 9a: the native shells
 - `docs/decisions/06-module-09b-development-protocol.md`: Module 9b: the development protocol and the debugger
 - `docs/decisions/07-module-09c-developer-ui.md`: Module 9c: the developer UI
 - `docs/decisions/08-module-09d-phone-transport.md`: Module 9d: the phone transport, the device rows and the devices investigation
 - `docs/decisions/09-distribution-shape.md`: The owner's distribution shape (2026-11-05)
 - `docs/decisions/10-module-10-large-objects.md`: Module 10: large objects
 - `docs/decisions/11-large-bytes.md`: The large-bytes follow-up
 - `docs/decisions/12-development-answers.md`: The development answers
 - `docs/decisions/13-final-mark.md`: The final mark on the devices; the VM core declared done
 - `docs/decisions/14-reserve-and-depth.md`: The reserve-and-depth follow-up
 - `docs/decisions/15-module-08e-live-classes.md`: Module 8e: live classes
 - `docs/decisions/16-vm-teardown.md`: The vm-teardown follow-up
 - `docs/decisions/17-collectors-review.md`: The collectors review
 - `docs/decisions/18-module-11a-app-project.md`: Module 11a: the app project
 - `docs/decisions/19-runtime-comparison.md`: The runtime comparison and the performance report
 - `docs/decisions/20-interpreter-speed.md`: The interpreter-speed module
 - `docs/decisions/21-gate-tiers.md`: The gate tiers and the weekly run
 - `docs/decisions/22-sweep-stop.md`: The sweep stop
 - `docs/decisions/23-collections-speed.md`: Collections speed
 - `docs/decisions/24-first-launch.md`: The first launch's gap
 - `docs/decisions/25-module-11b-distribution.md`: Module 11b: Distribution and the first release
 - `docs/decisions/26-simulator-slices.md`: The simulator slices
 - `docs/decisions/27-discoverability.md`: The discoverability follow-up
 - `docs/decisions/28-pointers-to.md`: The pointersTo: follow-up
 - `docs/decisions/29-tags-as-subdirectories.md`: Tags as subdirectories
 - `docs/decisions/30-review-fixes.md`: The second review and its fixes, parts 1 and 2
 - `docs/decisions/31-project-directory.md`: The project directory decided by the host
 - `docs/decisions/32-aot-1.md`: AOT 1: the native engine
 - `docs/decisions/33-allocation-stalls.md`: Allocation stalls and the stop rows' last parker
 - `docs/decisions/34-gate-speed.md`: Gate speed and the stall tests' follow-up
 - `docs/decisions/35-symbol-interning.md`: Symbol interning without a stop
 - `docs/decisions/36-gate-speed-follow-ups.md`: Gate speed's follow-ups
 - `docs/decisions/37-aot-2.md`: AOT 2: the product
 - `docs/decisions/38-native-by-default.md`: Native code on by default in a Release build
 - `docs/decisions/39-interning-tests.md`: The interning tests drive their race
 - `docs/decisions/40-main-offload.md`: The main worker always offloads its young collections
 - `docs/decisions/41-main-flips.md`: The main worker's flips under load, a matrix row
 - `docs/decisions/42-fused-sends.md`: Fused sends, measured first (stopped at the bound)
 - `docs/decisions/43-optional-types.md`: Optional types: the direction
 - `docs/decisions/44-types-1.md`: Types 1: the syntax
 - `docs/decisions/45-types-2.md`: Types 2: the checker in the development image
 - `docs/decisions/46-delay-outlives-vm.md`: A Delay does not outlive its VM
 - `docs/decisions/47-shell-close.md`: A closed shell frees its VM
 - `docs/decisions/48-closed-shell-calls.md`: A closed shell refuses its host's calls
 - `docs/decisions/49-types-3.md`: Types 3: diagnostics in the tools
 - `docs/decisions/50-review-3-small-fixes.md`: The third review's small fixes, part 1
 - `docs/decisions/51-verifier-faults.md`: The verifier's two faults
 - `docs/decisions/52-review-3-small-fixes-part-2.md`: The third review's small fixes, part 2
 - `docs/decisions/53-tools-test-fault.md`: The tools test's fault: a method seen before its source
 - `docs/decisions/54-weekly-1123-failures.md`: The weekly run's two failures (2026-11-23): two test waits on a clock
 - `docs/decisions/55-weekly-margins.md`: The weekly margins: a test's wait prints its value and bound, and a table reads them
 - `docs/decisions/56-check-time.md`: Check time and the thin waits: test shards, one sanitizer gate a tier, sizes by tier
 - `docs/decisions/57-known-faults.md`: The VM's known faults: the Delay counter and no queue, Symbols past the table's room, held sources, the frames reply
 - `docs/decisions/58-gate-reliability.md`: Gate reliability: the close terminates in rounds and gives up after a quiet bound, a gate's leftovers, the random programs' tally
 - `docs/decisions/59-rust-review.md`: The Rust review: the runtime stays in Swift, and the report's six proposals are modules
 - `docs/decisions/60-descriptor.md`: A descriptor that closes once: one type owns a number in the protocol code, and a stopped server's accept loop no longer takes a new server's connection
 - `docs/decisions/61-foundations.md`: The core's foundations in one place: the platform module, one rule and a gate for atomics on heap words, a lock that hands out its state tried on one lock
 - `docs/decisions/62-seeded-scheduler.md`: A seeded scheduler for protocol tests: a build of its own in which a VM's threads run one at a time and a seed chooses the next, five of six broken variants found by seed, the gate `seeded`
 - `docs/decisions/63-linux.md`: The headless VM on Linux: the platform module's Linux forms, `kajo` and the VM's tests in the mini's Docker, the gate `linux`, the Mac's code unchanged byte for byte, three tests that fail there in shared code
 - `docs/decisions/64-delay-queue.md`: The Delay queue: a Delay's timer on one serial queue of the process, the test that fills every global queue, the Mac had the fault too (decision 57 corrected), two Linux findings left
 - `docs/decisions/65-arc-check-names.md`: `just arc-check` names each function it does not find: five stale names corrected, a set of names in place of a count of symbols, a planted name fails the gate
 - `docs/decisions/66-ab-second-side.md`: The aligned A/B's second side at 8 workers: the pattern reproduced on two builds of one commit with the script's own loop, a median of five moves 6.5 percent there, cause not decided, the script not changed
 - `docs/decisions/67-gate-scripts.md`: A gate's own script owes that gate: a row for every file under `scripts/` in the tier tool, an unknown script fails the tier tool's test
 - `docs/decisions/68-delay-row.md`: Delays in the matrices: tickers and the part `delays` in every matrix, the timer's and the Process's lateness in every row and in `--bar`, no Delay 100 ms late on the Mac or the devices, a 100 ms Delay's timer 4 ms late idle or loaded (the system holds back a timer that is not strict)
 - `docs/decisions/69-linux-small-faults.md`: Small faults the Linux module found: a serving `kajo` ends in order on SIGTERM and SIGINT (its signal sources were released before `run` in Linux's release build; one line, the same on both systems), the Linux gate's piece `stop` in every tier, a loaded Linux piece counts its loops and fails under twelve, `KAJO_TEST_SIZE` reaches the container; the Mac never showed the fault, debug or release
 - `docs/decisions/70-seeded-points.md`: Points on the VM's own words in the seeded build: ten words declared `VMWord` (an `Atomic` in the default build, the code equal byte for byte) are scheduling points, `enterZero` is still not found and cannot be (its fault is store buffering, which no schedule of one thread at a time shows; decision 62's reason corrected), `countReleasedAsParked` moved from seed 47 to 1571, the new points found nothing the old ones missed, two more variants in the gate, a table test for every `Atomic` of the core
 - `docs/decisions/71-offload-test-order.md`: The Linux gate's thin test given its order: the young verifier runs once after each drain of the collector's queue, not once per collection, so two collections opened one after the other can share one run and a wait for two never holds (85 of 2000 probe rounds on Linux, 1 of 2000 on the Mac; the test itself 3 of 100 on Linux before, 0 of 100 after); the test opens its second collection after the first one's verifier run
 - `docs/decisions/72-ab-interleaved.md`: The aligned A/B's second side, interleaved: four arms over two builds of one commit with the arms' order rotated each run; no arm shows the pattern and none inverts it, so it follows neither the build nor the position and is recorded as following the time; one binary twice read 1.099 in a ratio of medians of ten while the fastest launches were within 3.2 percent; the script not changed
 - `docs/decisions/73-seeded-strategy.md`: The seeded scheduler's strategy, measured: nine arms counted over 2000 seeds for the eight variants with the VM words' points on and off; the default walk (keep 0.5) finds `countReleasedAsParked` once with the points on and 80 times with them off, a walk that keeps the token 0.9 finds it 366 times and does not weaken; the priority strategy runs past the step bound as it is and misses two variants with a yield rule; the change is briefed, not built
 - `docs/decisions/74-strict-delay-timer.md`: A strict timer for a Delay, measured: three forms of the timer behind one configuration value (`now`, `strict`, `percent`), run on the Mac, the iPhone and the iPad under a rule written first; a strict timer is 0.03 to 0.19 ms late where the present one is 4.1 to 4.3 ms late at 100 ms and 0.6 s late at 10 s, but a timer source for each Delay cost the iPad's workers a quarter more CPU and the rule kept the present form; the process's wake-ups in every row; the default unchanged
 - `docs/decisions/75-seeded-walk.md`: The seeded scheduler's walk keeps the token nine times in ten: the seeded build's default is `randomWalk(keep: 0.9)` after a check on seeds 2001 to 4000 under a rule written first (`countReleasedAsParked` found in 373 seeds of 2000 against 2 under the walk at 0.5; 388 against 4 on the main session's seeds 4001 to 6000); the gate's seeds found again, all seven variants inside the 200-seed budget; the search counts hits and the hit count is a test by hand; `hazardRule` still in 24 to 33 seeds of 2000; the default `kajo` equal byte for byte
 - `docs/decisions/76-weekly-1207-failures.md`: The weekly run's two failures (2026-12-07), read for their cause: the symbol test's broken variant shows its fault only while a reader still looks, and in a release build the six readers end in 12 ms of which the test sleeps 5 (a probe: found in 10 rounds of 10 at 0 and 5 ms, in 0 of 10 from 20 ms on); the fragmentation test under the sanitizer runs 150 000 iterations, where the ring falls back exactly once in ten quiet runs of ten (five times at 400 000), so its assertion rests on one event (near, not reproduced); two test fixes proposed, nothing built
 - `docs/decisions/77-thin-tests-1207.md`: The weekly run's two thin tests, fixed as far as the owner's word went: the symbol test's readers mark their arrival and look up until the inserter says its insert is over, so the broken variant is seen in 40 rounds of 40 at delays of 0 to 200 ms where 20 of 20 read 0 from 20 ms on before; the fragmentation test prints its fallbacks, stalls and cycles on every run and keeps its size (one fallback at the sanitizer's 150 000 iterations in the tier's own run, so it can still fail there); the Swift tier `failed=0`, `test-release` and the Linux VM tests by hand
 - `docs/decisions/78-cranelift-backend.md`: Cranelift as a backend for the native engine, measured, and the owner's word to proceed: a Rust lowering over Cranelift 0.138.1 writes one object file that the existing descriptor binds with no change to the VM; the nine kernels right at 1 and 8 workers and the kernel image's 3554 methods passing the kernel's 271 tests; 1.10 times clang `-O2`'s time (0.99 to 1.21), a twentieth of its compile CPU, no larger; the C generator's shape as it is 3.8 times slower, so six-word functions and no ordinary call in a hot function; by the letter of the rule "not a candidate" on one kernel inside the spread; no dynamic tier built; the owner: "we can proceed with Cranelift"
 - `docs/decisions/79-cranelift-in-process.md`: Cranelift in the process: the lowering as a Rust static library inside `kajo` (a linker setting on the target, debug and release; `LIBRARY_PATH` is not read; the Mac shell still builds and holds none of it), its code in memory the process maps and bound through the same descriptor; the nine kernels and the kernel's 271 tests right at 1 and 8 workers, the speed the object file's (0.998); the kernel image compiled in 5.4 s, so a whole image at start loses on a ten-second run; under the hardened runtime cranelift-jit's own memory is killed and memory mapped for JIT use with `allow-jit` runs; `kajo` 7.33 MB against 3.80; nothing binds while workers run
 - `docs/decisions/80-cranelift-device-rows.md`: Cranelift's code on the devices (the Release module's part 1): correct on the iPhone 13 Pro and the iPad Pro, twelve kernels at 1.11 and 1.04 of clang's time and 1.07 and 1.02 of the product's module, but by the rule written first the speed does not stand on either: `floats` 8 to 9 percent slower than the interpreter on both, `walk` 5 percent on the iPhone, `st:closures` 1.34 of clang's on the iPhone (1.12 with a hot function after VM-run instructions, an arm added after the rows); a kernel image's module 11.8 MB against the product's 2.3; the Rust library cross-built on the Mac links and runs in the Linux gate's container; whether Cranelift for Release stands is asked of the owner
 - `docs/decisions/81-cranelift-release-part-2.md`: Release with Cranelift, part 2: the lowering in the repository as a second producer beside the C generator (`lower/`, `kajo aot --producer c|cranelift`), built by the main session at the owner's word; a dynamic library loaded when asked, not linked by the package (62 build call sites would have needed cargo); the oracle (the C producer's native sends, kernel by kernel) on twelve kernels in two configurations, the kernel's 271 and the tools' 332 tests, the whole VM suite by hand, four broken variants; the native gates in four configurations and the Linux gate with the library cross-built; Cranelift's verifier is 39 percent of the lowering's time and was on in every earlier number; `st-closures` is slow on the Mac too (decision 80 corrected); nothing ships, the speed is part 1's, and nobody but the builder has read the lowering; the core tier `failed=0` in 8939 s on 072d016
 - `docs/decisions/82-cranelift-release-part-3.md`: Release with Cranelift, part 3: the review's eight findings fixed (the object's `__kajo_native` section kept under `-dead_strip`, store steps in the random programs, refusals), then four code shapes chosen by a rule on step 1's bounds (a SmallFloat path beside a float literal, a hot function after the five special sends with no inline path, a comparison fused with its jump, the post-store check as two branches); on the Mac `floats` 0.233 of the interpreter and `st-closures` 1.083 of the C product, every bar item met; on the devices the rule reads "does not stand" on `walk` alone (the iPhone: what ships fails it too, the core's clock; the iPad: two launch modes and a median of three) and on size (2.09 of the C product's text, no lever passed); the cost clause was read against a wider spread than its text names, and `closures` pays about 3 percent; the core tier `failed=0` in 10 688 s on 5a4749b
 - `docs/decisions/83-cranelift-release-size.md`: Release with Cranelift, the size part: what the product module's text is made of (sends 36 percent, polls 14, returns 10; cold functions 54 percent and entered at most 180 139 times a run), eight levers bounded under a rule written first, one built (`--cold-send-helper`: a send in a cold function is one tail call of a shared helper that holds no ordinary call), the module from 2.09 to 1.51 of the C product's text at 1.002 of its speed on the Mac and 1.000 and 1.001 on the devices; by the rule's text "does not stand" (1.35 is reached with a return helper that failed its clause by 0.003, 1.15 by a send helper everywhere at `fib` 16 to 19 percent); the native float path counts its answers; `native-cc` holds a size ceiling; the core tier `failed=1` in 10 105 s on e83c093, one tools test not this part's (2 of 40 on the head, 1 of 40 on the start); the owner: "Remove anyway", size does not hold part 5
 - `docs/decisions/84-cranelift-release-part-4.md`: Release with Cranelift, part 4: a generated Release app's native module is the lowering's (`kajo aot --producer cranelift` per architecture for Xcode's triple, `libtool`, no clang and no C in the phase), and so are the shells' `native=1` modules and what the dmg's `kajo` writes; the lowering is linked into the distributed `kajo` (7 697 616 bytes against 3 883 608) because a hardened `kajo` signed ad hoc cannot load a library beside it (both real identities can; the rule's stricter reading); Cranelift writes the object's platform from the triple and `kajo aot --target` maps clang's spellings; the rule's three clauses met (first frame +12.4 ms on the Mac at thermal state 1, +5.4 on the iPhone, +8.5 on the iPad against a bound of 20; the phase 2.1 s against the C producer's 3.9); the scratch dmg signed with the Apple Development identity only; the core tier `failed=0` in 10 095 s on a449b31; the owner's "not now" to decision 83's return helper recorded with it
 - `docs/decisions/85-cranelift-release-part-5.md`: Release with Cranelift, part 5: the default flips and the C generator is removed (the owner's decision of 2026-12-08); the lowering is the one producer, `kajo aot` refuses `--producer` and the C generator's ten options with a line that names the fix, and no C compiler runs over generated code anywhere; a fixture of the native-send counts both producers agreed on stands where the oracle was (it says a count moved, never which side is right) and a table of every store instruction, read by `native-cc`, with one test that reaches the conflict half of the inline store, where the tests' sanitized compile was; lost and not replaced: the sanitizer's view of generated code, a second implementation, the C compiler's warnings; `W_NFLOATS` in the layout constants, so every older module is refused at bind; the bar's grep reads 9 and not 0 (the refusal's own lines); the package's `kajo` 3 762 216 bytes against 3 890 312; the core tier `failed=0` in 8745 s on 52760e5 (10 095 s before); the owner's "go with recommended" to decision 84's question 1 recorded with it
 - `docs/decisions/86-native-tier-core-part-1.md`: The native tier's core, part 1: the model's steps read against the code and the brief's nine starting positions measured, nothing built; the code epoch cannot be module 6's (stored inside wrappers, every pause frees; the model's new switch `codeEpochOutsideWrappers`), the driver's trampoline `kajo_enter` is unit code under every native frame, the resume table has four readers and its address goes in the worker's state (both forms cost nothing at 1 worker, by a rule written first), three places run a unit's code with no frame of its methods; bound methods as a weak list cost a final mark 3.4 µs for 3560 methods, a method's hash 1.37 µs, 213 methods replaced in a test session (about 155 KiB of code); leaving participation needs no fence; the brief revised, four questions open
 - `docs/decisions/87-native-tier-core-part-2.md`: The native tier's core, part 2: units and publication while workers run; one resume table reserved once, its address one load from the worker's state for its four readers, one trampoline in unit 0, a group published by a participant thread with the hash compared again and two releasing line stores, no stop and no lock; interface version 2 and a new layout hash, so every older module is refused; the vehicle `kajo aot --units N` and `kajo run|test --native <unit>... --bind-late`, 691 million returns crossed units over the twelve kernels; a verifier at every stop; three broken variants, one of them not found under seeds (0 of 2000) and held by a hook test; a forwarding stop now rewrites the pending roots; `interpret` identical instruction for instruction and no A/B row costs; the late check on the twelve kernels is in no gate (the rule) and the main session ran it on the final commit; the core tier `failed=0` in 9103 s on a8da029; the owner's "accept all" to decisions 85 and 86 recorded with it
 - `docs/decisions/88-native-tier-core-part-3.md`: The native tier's core, part 3: unbinding, retirement and the code epoch; a method bound late is weak and dies in the final mark's stop, a forward unbinds, a unit with no live group retires in that stop and its range of the resume table holds a trap until the code epoch passed, then goes to the unit's next generation; the code epoch's word is stored only around the driver's native entry (the brief had five points); four broken variants, all found under seeds; `kajo aot --generations` and `--unit-class` for the vehicle, the gate `native-late` in the weekly run; `interpret` identical on the final code commit by the main session's diff (the agent's was four commits old); found by the main session's reading and not fixed here: a retired range given out on a stale reading of the workers' words; read and not shown: two wrappers hold a weak method's raw oop across a stop; the final mark measured with 1593 bound methods, not 3554; the core tier `failed=0` in 9158 s on cbbd00b (code 840cf55)
 - `docs/decisions/89-native-tier-core-part-3-follow-up.md`: The native tier's core, part 3's follow-up: the workers' code epoch words are read for each retired unit after that unit's state, with a forcing test that fails on 0110a25 (the second unit's range given out under a worker inside it, the verifier silent) and a second verifier check that reads the words again at the reuse; the verifier's marker check was a false alarm under retirement (6 unbroken seeds of 200) and is corrected; of the three wrappers VT_OVERFLOW and VT_SPECIAL are refuted and VT_INVOKE is neither shown nor refuted (`primitiveSend` uses its method after a primitive that can stop, the interpreter's exposure too); the install primitive's allocation inside its stop loses an object held only by a stack (shown with a stress flag, not fixed; the make primitive refuted); the native-loop test asserts an order; the final mark with 3560 bound methods within part 3's rule (the walk 9.3 µs); the hot path's 404 functions the same; the core tier `failed=2` in 8865 s on addcc4e (code 2348ce6), both failures on tests the follow-up did not touch (a serving `kajo` that died of SIGTERM, a random-programs configuration in which no scavenge ran out of its promotion reserve), counted and not run again
 - `docs/decisions/90-primitive-stops.md`: What a stop inside a primitive does not see, and two thin tests: the install and remove primitives give their allocation the stop's roots (on the start an Array held only by a stack was freed and its entry given to the new MethodDictionary, for 97 and for 98); a worker's word holds its primitive's method for the primitive's length, a root of every stop and rewritten by a forward (shown at a hook after a failed primitive: `freed=true` and a trap on the start, 3 of 3; VT_INVOKE reached and never failed, a module bound at start roots its methods; the broken variant by hand); a serving `kajo` sets its signals before its address and token lines (with a hold, killed 3 of 3 on the start and ended in order 3 of 3 on the head); the two exhausted-reserve configurations run seeds until a reserve ran out, bounded at 100 (the interpreter's test failed 3 of 10 loaded sanitizer runs before and 0 of 20 after; the native twin's 0 of 20); `interpret` identical and no A/B row costs, with `arith`, `ivars` and `st-ivars` at 1 worker 0.7 to 1.8 percent slower in both A/Bs at equal instructions (near by the rule, cause not established); the core tier `failed=0` in 8958 s on 9dbd6f3, one test-only commit before the final code commit 49da671; found and not fixed: `doesNotUnderstand` holds its handler the same way
 - `docs/decisions/91-iphone-walk-part-1.md`: The iPhone's speed on `walk`, part 1 (measurements only): `walk` is the only kernel where native code executes more instructions than the interpreter (1.260 in the product's configuration on the Mac, 1.259 on the iPhone, 1.260 on the iPad), because a native send to a primitive method costs 154 to 167 instructions more than the interpreter's (the method's activation, `nativeInvoke`, `nativeContinue`) and 62.9 million of the kernel's sends are such sends; on the iPhone native `walk` reads 1.090 of interpreted in time, 1.035 in cycles, and the clock is 3 to 7 percent lower under native code for every kernel; the iPad's clock does not move and its slow mode did not come; a shared primitive helper's ceiling is 0.824 on `walk` for 4.9 percent of text, inline `at:` 0.860 for 3.8, against a rule that allows 2; no lever moves the kernel's tests, where the product's configuration is 4.7 percent faster than interpreted; the rule for parts 2 and 3 written before the first lever number; lldb waited on a prompt and was killed; nothing of the product changed
 - `docs/decisions/92-iphone-walk-parts-2-3.md`: The iPhone's speed on `walk`, parts 2 and 3: a primitive method's native activation is one tail call of a shared helper (`k_prim`, the interface's slot 14 VT_PRIM) that runs the VM's own `primitiveSend` and goes on at the caller's resume point with no `nativeContinue` while a word of the worker says no stop and no step came since the frame was checked; no code at any send site, the module 0.4 percent smaller, the interface version 3; `walk` 0.950 of the start in time and 0.898 in instructions on the Mac, no kernel costs, the kernel's tests 0.999; on the iPhone native `walk` reads 1.015 and 1.027 of interpreted where it read 1.087 and 1.094 (no slower by the rule's spread, cycles 0.98 at 0.96 of the clock; no block stayed at nominal), on the iPad 0.892 where it read 0.951; decision 90's step 0 built (`doesNotUnderstand` holds its handler, the seam `VM.forwardMethods` gives the stop's roots and refuses a running method); step 3 not built by the rule, the bound's control carried a cost of its own, the early answer is off from a stop to the next native entry (3.4 percent of `walk`'s calls under 32 stops); the core tier `failed=0` in 8934 s on edb56fd (code 36da6c1); found by the main session and not fixed: `markedSend` holds its handler the same way; the owner's answers to decision 91 recorded with it ("Just continue", "yeah, measure and fix")
 - `docs/decisions/93-product-config-part-1.md`: The product's configuration on real code, part 1 (measurements only): on the kernel's 268 tests that do not sleep the shipped configuration reads 0.899 of interpreted and every method compiled 0.648; its 16.66 million crossings cost about 90 cycles each over an interpreted send, a tenth of the run and a third of the distance to every method compiled, and nine tenths of them are four fallbacks of special sends (`Symbol>>=` 73 percent) that the subset never compiles because it takes callees from `send` instructions only; the rest of the distance is the interpreter running code, 30.0 million activations of bound methods among it; every method compiled calls the VM once every 740 instructions, 53 percent of the calls special sends with no inline path; the subset that also follows five special selectors reads 0.906 at +2.3 percent of text, the closure 0.749 at +59; E, R, SS and a second form of Hl do not pass and the lean helper of decision 92 traps in the kernel's tests; the main session's rerun: the texts to the byte, 0.904, and three selectors (`=`, `size`, `at:`) give the same at +1.55 percent; decided: part 2 builds that subset as the default if it passes the rule, the closure as an option, and measures the ceiling of the interpreter entering native code at a bound method, which to build is the owner's (ADR 0015)
 - `docs/decisions/94-product-config-part-2.md`: The product's configuration on real code, part 2: the default subset also counts a special send of `=`, `size` or `at:` as a send (`kajo aot --subset callees,special==,special=at:,special=size`; 1207 methods of the kernel image, text +1.55 percent), 0.906 of the start on the kernel's tests and 0.938 to 0.941 on the development tests in two runs, no kernel costs, `arith` near a cost twice with its module the control's byte for byte; the main session's own run 0.907 and 0.934; crossings 16.7 to 1.77 million; the closure (0.749 and 0.665, +59 percent of text) an option no default chooses; `markedSend` holds its handler (the forcing test failed on the seam alone, 3 of 3) and a step test through primitive 158 whose broken variant fails only on a counter; measured and not built: the interpreter entering native code at a bound activation reads 0.977 of the new default on the kernel's tests and 0.831 on the development tests with the crossings ninefold, in a form that costs interpreted code (`interpret` 1403 to 1541 instructions); the owner on that question: "Whatever makes sense for a production grade implementation", read by a rule as not now and as a part-1 item of the module that compiles in the process; the core tier `failed=0` in 9085 s on e42e60d
 - `docs/decisions/95-product-config-part-3.md`: The product's configuration on real code, part 3 (the devices, measurements only): one bundle a device with the start's module, the same object linked again as the control, the default's and the closure's, the kernel's 268 tests at one worker, two blocks a device of ten launches an arm rotated, under a rule written first; the default's module reads 0.906 and 0.901 of the start's on the iPhone 13 Pro and 0.910 and 0.910 on the iPad Pro (cycles 0.902 to 0.910), the control 0.999 to 1.001, so "the default stands" on both; against interpreted 0.825 to 0.827 and 0.842 to 0.843 where the start's module read 0.913 to 0.926; the closure 0.84 and 0.86 of the default; the development tests not run there, no iPhone block wholly at "nominal", two launches of 200 with no worker thread read and their zeros in the agent's medians (no ratio moves without them; found by the main session's reading), native `walk` on the iPhone still 1.016 of interpreted; nothing of the product changed, no tier; the module is done
 - `docs/decisions/96-native-tier-compile-part-1.md`: The native tier, compiling in the process, part 1 (measurements only): the machinery holds (the lowering with cranelift-jit writes into one region mapped for JIT use, twelve kernels and both images' tests right, instructions the object file's to four digits; a batch's fixed part 1.1 to 1.4 ms and a method 0.97 ms in a batch of 100; the facts read from a running heap equal the file's in 8 passes of 8; the verifier after events costs 83 percent less; eighteen sites assume units known at the bind; three kernels right on Linux); no compiling policy pays back on a 5 s or a 0.5 s row (lowering every method is 3.5 s of CPU, native code saves at most 1.8 s; every method bound at start, the control, reads 0.653 and 0.686); the main session's check: the late arms published every 1.67 ms and not every 1.01, at the compile thread's rate the background arm reads 0.831 in wall clock where the agent's read 0.966 and 1.54 in cycles with its compile, the sample arm cannot see methods with no send and does not follow special sends, and the interpreter's entry in its product form reads 0.934 and 0.854 with the product's subset bound at start where the agent, reading it elsewhere, reported no gain; its cost rows compare two layouts; decided: the entry is measured next in forms that leave the dispatch loop as it is, the machinery follows, the compiling part measures kept code first, the tier stays off; three questions for the owner (decision 97 corrects the 0.934: its off arm still made the check)
 - `docs/decisions/97-native-tier-compile-entry.md`: The native tier, compiling in the process, the interpreter's entry measured (nothing built): three forms that leave `interpret` byte for byte as it is (the cache's miss path, M and M2; a hint in the method's primitive slot, P), read in the configuration that ships under the rule written for decision 94; M and P gain nothing on the kernel's tests (1.007, 1.009 entry on over off), M2, written after the first run, reads 0.970 there where the rule asks 0.95 and 0.872 on the development tests, so every form reads "no" and the entry is not built; decision 96's 0.934 was the main session's error (its off arm still made the decision; against the base form B reads 0.951); the form's binary runs 2 percent faster than the base with the entry off, in a rebuild too, cause not established; M2 on runs 13.6 percent more instructions in 3.3 percent fewer cycles, no device has run it; with methods bound late M2 costs 1.8 percent; form B moved `sends` through the loop's register allocation, not its check; the main session's rebuild and rows agree to the third digit; decided: not built now, read again where what is bound is decided, the machinery next in parts (2a compiles before start into memory and changes no protocol); one question for the owner
 - `docs/decisions/98-native-tier-compile-part-2a.md`: The native tier, compiling in the process, part 2a: `kajo run|test --compile all|product` lowers the image's methods into memory of the process before the program starts (the lowering's second front over cranelift-jit with a memory provider of its own: one region reserved at the first compile, code in its first half and data in its second, mapped for JIT use on macOS with write access on the compiling thread only) and the VM binds it at start through the descriptor a module file binds through; the VM ends the code's owner at its end and the blocks are used again; a release image, `--native` and `--protocol` beside it are refused, a refused or full region is a line and the run goes on interpreted; twelve kernels at 1 and 8 workers and both images' tests right, instructions within 0.062 percent of the object file's at 1 worker; `interpret` and all 411 checked functions the same; the gate `native-memory` in the weekly run by a rule written first; the core tier `failed=2` in 9411 s on fa33192, neither failure the part's (`sample` waits on the mini, where a dialog probably stands on the screen since 2026-12-09; one late-binding random test read zeros because it shares its tallies with a test of part 3) and the tier not run again; the main session's reader and launches agree; a hardened `kajo` is refused its region and the distributed `kajo` carries the front; two things for the owner
 - `docs/decisions/99-native-tier-compile-part-2b.md`: The native tier, compiling in the process, part 2b: a request for native code names its method through a slot of a weak list under `requestLock` (the death pass clears a dead method's slot, a forwarding stop rewrites a forwarded method's, the publisher reads it only inside its participation), so a method that dies before its turn is never bound; the model first, with three rules each finding claim 4; the native verifier runs at a stop only when an event it checks happened (7587 runs to 1090 to 1105 on the kernel's tests bound late, not of equal work); step 0: the replacing random test's own tallies and a rule over every tally, the lowering's unit tests as the weekly gate `lower-test`, a panic anywhere in `kajo_lower_memory` caught (its test found one); one assertion narrowed (`perturbed` rarely crosses units alone), the kernel's forcing test runs one test, `st-closures` at 1 worker 1.010 just past the control's spread; `interpret` identical, two checked functions differ by a named reason; the core tier `failed=0` in 9127 s on d52ebca; the owner's answers to decision 98 recorded with it (the dialog closed, allow-jit yes, the memory to the later part)
 - `docs/decisions/100-direction-2026-12-10.md`: The owner's direction of 2026-12-10: the native tier is built as a usual JIT (hot counters, a compile thread, the interpreter entering compiled code at a send, call-site type records, inlining with a way back to interpreter frames) and its standard techniques are built and then measured, with no measuring part first and the checks unchanged, which reverses decision 97's "the entry is not built now" and decision 96's "kept code first"; inlining's ADR goes to the owner first; an idea for later, a profile from a development run that optimizes the Release build; a weekly scheduled trial of a newer Cranelift in a scratch clone that never pushes and may install one exact newer Rust; the code memory's error handling becomes part 2c's first step; the foreign-function interface's design draft (`docs/modules/ffi.md`: one Kajo method per C function, three kinds of call, an app calls only its build's table, packages deferred, libffi from source unless an experiment under a rule written first says otherwise); nothing of it built, the task never run, the experiment not run
 - `docs/decisions/101-ffi-experiment.md`: The foreign-function interface's experiment: ten C functions through libffi 3.8.3 from source (10 of 10 right, 11.4 and 12.7 ns a call, about 33 000 bytes, its sources compiling for macOS, the iPhone and the simulator with headers made once), the system's libffi (14.2 and 13.9), an own arm64 trampoline (10 of 10; 2.2 ns with arguments placed by hand, 4.0 to 5.0 placed at run time) and a cast in Swift (6 of 10, 1.3) beside a direct call (1.0) and an interpreted Kajo primitive send (9.9 ns); by the letter of the rule written first libffi is not chosen, its overhead on one of the two timed functions being 2 ns more than a primitive send; the main session recommends libffi all the same (structures, variadics, callbacks later, other CPUs) and asks the owner; the link-time table probed with clang: kept under dead stripping, a missing function a link error, the link request inside the object on the Mac and the iPhone; not run: the iPhone, SwiftPM, Linux, a stub from Cranelift
 - `docs/decisions/102-allow-jit.md`: The distributed `kajo` is signed with allow-jit (the owner's answer to decision 98): one entitlements file with the one key, on both signed copies of `kajo` and not on the app; `new-check` signs the checkout's `kajo` with it and without and asserts that the first compiles into memory and the second is refused and goes on interpreted; the dmg script stops on a copy without the key and on a signed `kajo` that is refused; a scratch dmg signed ad hoc built and its `kajo` compiled the kernel image's 1207 methods; no Developer ID signature and no notarization tried; the Swift tier `failed=1` in 4173 s on e0c3906, the one failure a protocol test the change does not touch (no reply to `session.open` in 30 s, where fifty kept tables read at most 0.61 s; 0 of 3 counted runs of its phase failed after), not run again
 - `docs/decisions/103-native-tier-compile-part-2c.md`: The native tier, compiling in the process, part 2c: the compile thread; `kajo run|test --jit all|product` starts a program interpreted and one thread a VM lowers its methods in batches of 32 into memory while it runs and publishes each group through the core's protocol with no stop and no lock (the facts read from the running heap inside a participation, the lowering outside the VM, a unit made at run time in one of 4096 slots with a span of the resume table from a first-fit allocator, a retired unit's span back after the code epoch); step 0 the lowering answers its errors (a result throughout, a full region an error, a failing method declined with its batch standing, `kajo aot`'s objects byte for byte the same); the model first (three configurations, one new rule, 81 tests); found by the random programs and fixed: a unit that retires while its batch is published, which the model's one group a unit cannot show; the brief's "read a Symbol inside a participation" was wrong (the thread keeps no epoch word); compiled code is reached late with nothing deciding what is hot: the kernel's tests 13 percent less wall clock for 61 percent more CPU, the development tests no faster, `st-ivars` 26 percent faster through hand-overs at a poll (the agent's sentence missed it); the QoS raise for a participation built and not settled; the weekly gate `native-jit`; `interpret` identical; two thin margins and `st-sends` 1.081 at 8 workers, cause not established; the core tier `failed=0` in 9818 s on d66403f (code b46b13d); the main session's reading found no fault
 - `docs/decisions/104-native-tier-compile-part-3a.md`: The native tier, compiling in the process, part 3a: what is hot, and the interpreter's entry; `kajo run|test --jit hot` ticks an interpreted frame's method at a budget check and counts a call where native code leaves for a method with no code, asks for a method once at 64 ticks or 256 calls with no allocation under a leaf lock, the compile thread gathers requests for 2 ms and lowers a method once, and an interpreted send to a compiled method misses the interpreter's cache and is entered through the VM's own activation (decision 97's form M2, under every `--jit` mode; native code has a lookup cache of its own; interface version 4); a publication bumps a word and a worker behind it clears its caches at its next budget check; the model first (87 tests); on the kernel's 268 tests 4.1 s of wall clock and 4.9 s of CPU against the interpreter's 5.3 and 5.2, the development tests 11.1 and 6.0 against 12.4 and 6.4, the three Smalltalk kernels within 12 percent of every method compiled before start; not met: interpreted code with no `--jit` 1 to 3.4 percent slower at 1 worker at equal instructions with `interpret` identical, cause not established; the first tier stopped from outside with three gates failed, three of the part's tests then driven to what they assert, one of them still thin by its rate; `--jit all` with the entry slower than interpreted on `st-sends`; found by the main session in the agent's counters and built as an addition: a primitive method native code calls is asked for (`sends` 0.929 of before); the relocation test ran out of its 900 s once, thin before; the second core tier `failed=0` in 10 328 s on b2e9ab4 (code bb11344); the main session's rows agree within 2.4 percent and its reading found no fault; recorded with it, the owner's answers of 2026-12-11: ADR 0016 (inlined sends) as recommended, and libffi for calls into C
 - `docs/decisions/105-native-tier-compile-part-3b.md`: The native tier, compiling in the process, part 3b: where the main loop lies, and the entry at a block's `value`; part 3a's interpreted cost is placement (`interpret` did not change and moved 2464 bytes, from 0 to 32 mod 64, because code was added to the object linked before it; under a rule written first, 420 launches: three layouts of the head with the loop back on a 64-byte boundary read as the start, and the start's own code at the head's address is as slow as the head, 1.030 on `sends`; the main session's own two-arm run 1.030 and 1.027 at equal instructions), the mechanism below the address not named, the proposed 64-byte function alignment costing `floats` 2 percent, and the product's plain build, with its loop at 12 mod 64, not measured; nothing pins the place and the part's own code moved the loop back by accident, so the tier's A/B reads the head 1 to 3.3 percent faster; the hot random suites under `stopEveryPoll` excepted with a forcing test in their place; the relocation kernels wait on their own progress; the interpreter enters compiled code at a block's `value` (two loads after each interpreted closure activation, the send's own decision; `interpret`, the lowering, the interface and the model unchanged; 603 000 blocks entered a run of the kernel's tests for about 1 percent, crossings out 6.51 million against 5.88; interpreted `closures` 1.1 percent slower); the core tier `failed=1` in 9846 s on f1bc09d (code b29d05d), the one failure a tools test that asks once for a class removal, 0 of 3 on each commit, not run again; one protocol margin THIN for the third tier in a row (290 of 300 s); the main session's rows agree and its reading found no fault; recorded with it, the owner's answer of 2026-12-11: the hot JIT becomes the default for development on the Mac, and an explanation of the slowdown was wanted
 - `docs/decisions/106-loop-pin-hot-default.md`: The main loop's place, and the hot JIT as the default of `kajo test`: `kajo test` with no engine named runs under the hot JIT on macOS (a development image, the lowering found), falls back to the interpreter with one line that says why and never fails for it, `--jit off` names the interpreter, and every `kajo test` summary and `kajo run` line says `engine=`; the kernel's 268 tests take 0.77 of the interpreter's wall clock and 0.95 of its CPU in a release build, the development image's 366 tests 0.87 and 0.91; the gates `kernel-test` and `tools-test` name the interpreter, the new gate `jit-default` runs the default in the Smalltalk, Swift and core tiers and the weekly run, `native-jit` joins the core tier; nothing pins the main loop: under a rule written first the product's own build moves 1 to 2 percent with where its code lies, and both pins tried (every function aligned to 64 bytes; the loop in a section of its own) cost it 1.1 to 2.6 percent on `arith` and `floats` while gaining as much on `alloc` and `closures`, so the loop's place is printed by `just arc-check`, `scripts/ab.sh` and `just new-check` and fails nothing; decision 105's "32 against 0 mod 64 costs `sends` 3 percent" did not repeat in two more pairs of builds, so the cost follows the layout and not the offset in a line, and what in the CPU prefers a layout is still not shown; the tools tag test asks again and the round trip waits on the target's lines; one protocol margin THIN and growing five tiers in a row (1016 of 1200 s); the core tier `failed=0` in 9884 s on c72a455; the main session's rows agree, and its reading and one more build found that the agent's five places of the loop shared one phase mod 16 (`arith` and `floats` follow that phase, `alloc` and `sends` do not) and that the module's own code in the command-line tool moved the product's loop and its rows by 1 to 2 percent, two up and two down; recorded with it, the owner's answer of 2026-12-11: the Mac apps carry the compiler and run the hot JIT in development ("they should")
 - `docs/decisions/107-jit-serving.md`: Serving under the JIT: `kajo run <image> --protocol <socket>` serves a development session under the compile thread (`--jit hot|all|product`) and, with no engine named, under the hot JIT on macOS, falling back to the interpreter with a line and never failing for it; the engine is said at start, in `session.open`'s answer (primitive 172, the host's word) and in a last line with the compile thread's counters; the JIT's set-up is one library function (`JitSetups.make`) that the command line and the tests call; eleven tests run each protocol operation against compiled code in a real target (an error stop with its frames and variables, stepping, restart and retry, suspend, terminate, a method replaced and removed under a compiled loop, a class kept from reshaping under one, evaluate, `test.run`, a save while the compile thread works), with no fault found in the engine's rules; the gate `jit-default` starts a serving `kajo` and fails on a silent fallback; five leftovers cleared (the long-chain test's 1016 s were the shards beside it: 156 s alone); the main session's reading: six of the eleven tests assert a VM-wide counter that the session's own evaluate raises, so they do not show the forked loop was compiled, and a scratch patch that reads each worker's code epoch word found it inside native code 18 of 18 times; found and not fixed: a loop that started interpreted stayed interpreted for 60 s under load, `test.run` of the whole kernel never replies in a serving target (interpreted too), stepping fails under a preemption at every poll (interpreted too), an idle headless target wakes 37 times a second on a 20 ms wait older than the module, a short session costs 40 percent more CPU under the JIT for 22 percent less time on its one heavy call; the agent's doc says 252 checks where its files say 253; the core tier `failed=0` in 10 176 s on 66c27dd
 - `docs/decisions/108-mac-apps-jit-part-a.md`: The Mac apps under the hot JIT, part A: the Mac shell, which is the Kajo app, links the lowering as a static library and runs under the compile thread when asked (`jit=hot|all|product|off`; the compiler handed in by the host through the new library `KajoAppJit`, so `KajoApp` and `KajoShellCore` do not depend on it and the iOS shell and every generated app carry none of it, read on the binaries by `apps` and `new-check`), every result line and the launch report say the engine, a choice that cannot be had falls back with one line and the app runs, the dmg script signs the app with `allow-jit` (a scratch dmg ad hoc only), 20 quits of 20 while compiling end with status 0; by a rule written first the default stays interpreted (the JIT's set-up holds the first frame 125 ms over a bound of 20, typing beside the storm reads a p99 of 6.3 ms against 2.9 on a quantity that is constant within a launch and spans 1.3 to 7.1 ms between launches of either arm, the scripted session idle misses 64.0 frames against 59.5 with one arm's own launches spanning 19); decision 107's four leftovers cleared (six tests assert their own Process is inside compiled code, the whole kernel's `test.run` replies, an idle serving `kajo` wakes 0.03 times a second where it woke 37, a step is not lost under a preemption); found by the main session's reading and fixed by it with a test: the agent's step fix made a step in a loop with no send never stop (0 of 3; one expression, nobody else has read it); three wait loops of the agent's alive at the hand-back; the set-up not moved after the first frame; not shown: the lowering found from a debug dylib; recorded with it, the owner's answer of 2026-12-12 on where an image may be saved ("The image file path should be limited and follow standard OS conventions"); the core tier `failed=0` in 10 290 s on 508a778 (the agent's, before the correction, `failed=0` in 10 185 s on 4b8a5f2)
 - `docs/decisions/109-jit-setup.md`: The hot JIT's set-up, and the developer UI's default again: a JIT's set-up is made in two halves and the host's own load of the image is the only load (the second half, unit 0 and for `product` the facts, rides in the options and runs in `ShellVM.init`, `Headless.run` and `Headless.test` after the load and before the VM is made; no core file changed but `Sources/KajoAOT/Jit.swift`), so in the Mac shell `engine-chosen` to `runtime-made` takes 67 to 71 ms where it took 176 to 187 (57 to 59 interpreted) and `mode=dev`'s first frame reads +15.8 ms where part A read +125; the gates `apps` and `mac-shell-tests` ask the shell's tests mode under `jit=hot` for code compiled and entered; a launch's typing latency is shown to be a phase of its timer against the frame (a new launch argument sets an interval that walks through it); a session row says its stops, the compile thread's and the main worker's counters and each step's longest turn; part A's rule run again reads no on four clauses of nine and the default stays interpreted: typing on an idle Mac misses 71.0 frames of 1384 against 56.5 with the main thread 2 percent busy, cause not known, and that clause alone is a cost; the scripted session's two clauses fail by 0.5 frames inside their arms' ranges (the interpreted arm beside the storm has two modes, 4.4 s and 12 s), and the Kajo app's first frame failed on five late launches that the main session's probe found to be every eighth launch whichever engine is asked for (+9.7 and +18.5 ms without them); three refusals changed, one of them naming `jit-hot` for a run that loaded nothing; `st-closures` at 1 worker 1.014 past the control's spread with every checked function the same; the main session's builds, launches and reading agree and found no fault in the seam; the core tier `failed=1` in 10 764 s on 3b6de6d, the one failure a VM test the module does not reach (a 600 s wait run out under the loaded sanitizer; 0 of 3 alone on each commit), not run again
 - `docs/decisions/110-image-save-path.md`: Where an image may be saved (the owner: "The image file path should be limited and follow standard OS conventions"): `Smalltalk snapshot:` takes a file name or nil and never a path (one name rule, a refusal is an Error with its reason and nothing is written), the host owns the folder and the write (made on the first save, held by descriptor, a temporary file renamed into place, mode 0600, the folder itself never a link), each host's folder by the system's convention (`~/Library/Application Support/kajo-cli/Images` or `--saves <dir>` for the command line, the XDG data directory on Linux, `Application Support/Kajo/Images` for the Kajo app, the bundle identifier's folder for a generated app, the container's for iOS, none for the measuring modes), `Smalltalk saveDirectory` answers it; step 0: five tests wait on the VM's progress and not on a clock, a `kajo test` that loaded nothing names no engine as run; the first tier `failed=0` and the main session's own runs then found three faults that no test had (a `HOME` of `/` stopped every run, a folder under a linked parent could not be made, a name with a newline was saved), fixed in a follow-up with tests that fail before it; not met: no app was launched to save and no device read, the host's own save takes the next nil image, a save the host refuses is counted as made, one test wait still on a clock and THIN; the core tier `failed=0` in 10 591 s on 317978d and in 10 647 s on ef7cc7d (code 59cda60)
 - `docs/decisions/111-typing-idle-part-1.md`: Typing on an idle Mac under the hot JIT, part 1 (measurements; no fix built and none needed in the VM): a record for each key (its times, the main thread's cycles and instructions on performance and efficiency cores, worker 0's counters read with no stop, the frames missed before the next key) and a line for each frame gap, in `mode=devsession`; the measuring modes hold an activity against App Nap, which they had not; five arms of twelve launches rotated: colouring a key takes 0.5 ms on a performance core and 3 ms on an efficiency core in both engines, the main thread moves to efficiency cores 0.1 to 0.2 s after the type checker's whole-image check ends, and the hot JIT ends that check two seconds sooner (4.6 against 6.6 s), so 57 percent of its keys against 38 are typed on efficiency cores and the median reads 2.17 ms against 0.93; with the check finished before the typing the engines type alike (2.84 against 2.74 ms, 77 against 75 frames missed); the JIT's own cost a key is 0.0 to 0.1 ms and all five candidates of the brief read not shown or ruled out inside one core kind; decision 109's "one clause that is a cost" was the row, not the JIT; the agent's rule written first read "not reproduced" because its control was the cause (the cause is an addendum's reading, written after the numbers, and the main session's rule had named the same control); the turn to efficiency cores is inferred from the arms, the typing is a timer's and not a person's, and on an idle app 4 keys in 10 miss a display-link frame in either engine; the main session's reader gives the same medians and its six launches fall in the agent's ranges; the default's rule amended before its run (typing rows type after the check in both arms); the Swift tier `failed=0` in 5101 s on 8eff251
 - `docs/decisions/112-hot-default-third-run.md`: The developer UI's default, the rule's third run: NO by the letter and the Kajo app stays interpreted by default, with no clause reading no (twelve readings YES, seven NOT DECIDED); the one block undecided as a whole is typing after the type checker's check beside the storm, where all 36 launches and the warm-up ended at the bench's 150 s wait before any key, in every arm alike (read, not forced: the checker's Process runs below the storm's and never finishes), a row the main session wrote into the rule and never launched; idle, with typing after the check, colouring a key reads 2.615 against 2.581 ms and the draw 5.336 against 5.317; the first frame +5.3 ms in `mode=dev` and +5.6 in the Kajo app, the JIT's set-up 8.6 and 9.4 ms on every hot launch under a floor of 20; idle wake-ups alike; the scripted session beside the storm read in its short group only (the interpreted arm has two lengths again); the main session's own reader gives every clause the same reading; no code changed and no tier owed; decided: an addendum written after the numbers replaces the row that cannot run by the same typing row without the wait, guarded by each key's core kind, and a build agent runs that one block (the fourth reading)
 - `docs/decisions/113-hot-default-on.md`: The developer UI's default on the Mac is the hot JIT (the rule's fourth reading): the one row run 3 could not run, replaced under an addendum written after the numbers by typing beside the storm without the wait (36 launches, three arms rotated, no launch failed, no key on an efficiency core), reads YES on its five readings, each above the twins (colouring a key 0.806 against 0.793 ms, the draw 4.455 against 4.435, frames missed outside typing 19 against 17 a launch); the two p99 readings could not have read NO (a bound of 52 ms from six launches with a p99 of 45 to 104 ms); `DevMode.hotByDefault` is true on macOS and false on iOS, `jit=off` names the interpreter and a default that cannot compile falls back with its line; the gates `apps` and `mac-shell-tests` launch the default and `jit=off`; the hot arm's footprint beside the storm is 905 MB against 797 to 812, in no clause, cause not established; the main session's reader gives the same verdict and its three launches of the built shell the same engines; found and cleaned: a session token's value in 22 kept `env.txt` files of the scratch directory (the main session's prompts said "save `env`"); the Swift tier `failed=0` in 5052 s on 9aace07
 - `docs/decisions/114-mac-apps-jit-part-b.md`: The Mac apps under the hot JIT, part B: a generated app's Debug build on the Mac links the compiler (two more prebuilt frameworks, `KajoAOT` and `KajoAppJit`, for macOS alone, and the lowering's static library in `Prebuilt/lib/`, force-loaded with its eight entries kept; no debug dylib there, since with one the lowering lands where the compiler does not look and the app falls back) and runs the hot JIT with no `kajo-jit=`, by a rule written first that read YES on its three clauses (first frame +6.5 ms inside the twins, the set-up +8.3 ms in every hot launch under a floor of 20, idle wake-ups alike); `kajo-jit=off` names the interpreter, and every Release, iOS and simulator binary holds none of the compiler, read on the binaries by `new-check`, by the agent and by the main session's own build; the rule's rows launched an idle app in which the JIT lowered nothing, so it priced the compiler at rest and not an app at work (the main session's rule); the checkout grows from 39.8 to 68.0 MiB and the dmg from 30.0 to 40.6 MB; the first tier failed on the module's own test (a wait on the main actor) and the second reads `failed=1` in 4954 s on c56151c on a tools test the diff does not reach, the second of its suite to get no reply to `session.open` on a target with a stop standing (0 of 3 alone on each commit), not run again; found and not fixed: `dist.sh checkout` under a path with a space
 - `docs/decisions/115-inlined-sends-part-1a.md`: Inlined sends, part 1a (the protocol; no inlined code): a bound group may name other methods (its dependencies, with their hashes, written with the line), the stop that finds one dead or forwards one unbinds the group, a publication reads each dependency's weak slot again and drops the request when it changed, and a native poll after a stop leaves for the driver when its line is empty or any group was unbound since the worker last looked; the model first (four configurations, four rules, 93 tests), four broken variants as switches and under seeds; step 0: `continue_cold` tests the group for 0, the records' offsets in one fixture, the host's own save by a token, the long byte primitives' progress word, a `session.open` with no answer says where the target stood, `dist.sh checkout` under a path with a space; not met: `st-closures` at 1 worker 2 percent slower in three A/Bs at equal instructions with `interpret` identical (bisected to a commit that moved three counters; layout, mechanism not shown), the loop that started interpreted not reproduced, `strip -S` dropped (the stripped archive does not link), a dead dependency's entry never seen reused; found by the main session's reading and not fixed: the rule holds at polls only, every other wrapper goes on inline through `nativeContinue` when the line names any group, so a method unbound and published again under a parked worker runs its old code (no product path declares a dependency yet); the weekly run of 2026-12-14 read `failed=1 (tsan)` on two tests the diff does not reach and measured no device without saying so; the core tier `failed=0` in 10 121 s on b95b63a (code ca9d9ec)
 - `docs/decisions/116-inlined-sends-part-1b.md`: Inlined sends, part 1b (the candidates and the code): compiled code runs a small callee's body inside its caller with no frame, behind the send's own lookup and a compare with the callee compiled in (a worker guesses up to four callees from its lookup caches, the guesses travel in weak slots, the lowering decides eligibility: no primitive, no temps, at most two arguments and 16 bytes, pushes, slot reads and stores, SmallInteger arithmetic and comparisons, forward jumps, returns; anything else writes the callee's frame and leaves through the interface's new slot 15; the callees are the group's dependencies; interface version 5); off by default, by a rule written first that reads NO: the kernel's tests 0.990 of the wall clock and 1.009 of the CPU of inlining off, the development tests 1.000 and 1.027, a micro kernel of getter, setter and constant sends 0.583; inlined sends are 18 percent of the sends compiled code made in the kernel's tests (13.9 million beside 61.7 million native sends; recorded as 22 percent first and corrected there) and one saves about 3.7 ns (the main session's arithmetic); the rule's short rows were read at 10 ms and one clause failed on one and three clock steps (the main session's rule); step 0: a method unbound for a dependency is published again only after the code epoch passed that stop (decision 115's finding; the model first, a forcing test that fails on the start, no check added to `nativeContinue`), an index from a dependency to its groups, the weekly run takes a device listed "available (paired)" and fails a step when it measured none, the Delay's end test voids a round whose Delay fell due first, a request with no reply says where its target stood, the tools' quiet margin prints what its bound was compared with; the first tier stopped with three failures of the part's own, fixed; the rule ran twice (the first on code that refused every callee the Smalltalk compiler makes); 8 to 10 MB more memory a launch with inlining on, cause not established; `interpret` identical by the agent's diff and the main session's; the core tier `failed=1` in 11 289 s on f979e58 (code 575d635), the one failure the serving test the weekly run failed the same morning (no reply to `evaluate`, 0 of 3 alone on each commit; its line now names a Process ready at a call for the main thread that no main turn ran), not run again; the main session's reader, launches and reading agree and found no fault; recorded with it, the owner's answer of 2026-12-14 to decision 115's question: "its fine"
 - `docs/decisions/117-inlined-sends-part-2.md`: Inlined sends, part 2 (special sends): compiled code answers `size` and `at:put:` on an Array and `//` and `\\` on two SmallIntegers itself, each form taking the cases the VM's fast path takes and no others (on by default under the JIT, by a rule written first: the kernel's tests 0.961 of the wall clock and 0.981 of the CPU of everything off, the development tests 0.975 and 0.971), and can make a special send as a native send where the VM would send, with part 1b's inlining behind it (built, off by default: the kernel's tests 0.897 of the wall clock, 0.873 with inlining, the development tests 0.947 and 0.930, but `st-sends`, where no special send is made, 1.083 and 1.088 of the start's CPU in every launch against a bound of 1.021, its compiled code 40 KB against 16; the main session's look: the worker runs 10 percent more instructions there, so the cost is paid every loop and not in the compile, and which instructions is not read); calls into the VM for special sends on the kernel's tests 39.4 million, 21.7 with the forms, 2.1 with the sends; interface version 6; step 0: a count of the calls into the VM by special selector, instruction and primitive (by hand; in the wrappers it made every arm slower than the start and the rule ran three times), the serving test's no-reply forced and fixed (the tests that take the main thread run one at a time under one serialized suite), the 8 to 10 MB half explained (the allocator's zones); not reached by a test: the post-store half of the `at:put:` form, a stepped Process at a special send; `interpret` identical by the agent's diff and the main session's; the main session's reader, launches, count and reading agree and found no fault; the core tier `failed=0` in 11 146 s on c355131 (code 63a7ef5); recorded with it, the owner on 2026-12-14: "I think we should change the Release image term to Native image or something. I think the JIT would in most cards be the better default on the desktop" ("most cases*"), and after the main session's answer: "I'll think on this a bit more, carry on with the other stuff"
 - `docs/decisions/118-inlined-sends-part-2b.md`: Inlined sends, part 2b (the special send's block): `st-sends`' cost with the special sends on is named in the disassembly (17.67 instructions more an iteration by a walk of the loop's path, the counters' 17.7: register copies of the function's two parameters and a frame for one callee-saved register, because the whole send emitted in every special site's slow block gave the parameters more uses; no slow instruction runs); a special site with no inlined callee is now one tail call of a shared function, `k_special_send`, which makes the VM's test and goes to `k_special` or makes the send, and on `st-sends` at ten times its length the special sends read 1.0015 of the forms alone in instructions (1.089 before); by a rule written first both candidates pass and the special sends and inlining are on by default under the JIT (the kernel's tests 0.897 of the wall clock and 0.947 of the CPU of the forms alone, the development tests 0.945 and 0.929; the main session's launches of the head's default 0.892 and 0.949); step 0: `jit-default` counts a summary once, `shell-report.py` makes no row of an empty piece, six tests reach the three paths part 2 left by holding the state, a main thread held 70 s does not force `session.open`'s no-reply (cause not established); not met: the core tier `failed=1` in 10 957 s on f38f265 (code 4ee44f0) and not run again, the one failure `matrix-iphone` at its build because Xcode updated itself to 27.3 at 02:38 and its device components are not installed (the owner's), the rule's block ran on the commit before the flip, no app row, one random suite thin by its rate (94 to 258 of 300 seeds in six runs), `k_special_send` pays a frame on every call, four rows of the agent's own A/B past its control by the letter; `interpret` and all 433 checked functions the same by the agent's diff and the main session's; the main session's reader, build, launches and reading agree and found no fault
 - `docs/decisions/119-inlined-sends-part-3.md`: Inlined sends, part 3 (the VM's calls from compiled code): one call priced first (a `byteAt:` 68 cycles under the hot JIT, each primitive call dearer there than interpreted); a primitive method's activation answers `byteAt:`, `slotAt:`, `byteSize`, `bitAnd:`, `identityHash`, `scalarAt:` and `scalarSizeAt:` itself, each the cases the VM's primitive answers with no allocation, stop or failure and everything else `k_prim` as before (`slotAt:` leaves while the barrier word is not 0); `class_of` reads the class table in compiled code (its seven writers each run before the VM, after it or in a stop) and the pc after `push_closure` and `push_new_array` is a hot pc; a method's blocks are compiled with it (the model first), built and off; by a rule written first, run twice because `ios-check` asked for two `unsafe` markers after the first block, the primitive and the exec forms are on by default under the JIT (the kernel's tests 0.928 of the wall clock and 0.947 of the CPU of the switches off, the development tests 0.961 and 0.931; the main session's launches of the head's default 0.915 and 0.939 on the kernel's tests) and the blocks, which gain 1.3 to 2.1 percent more of the kernel tests' wall clock, stay off by the rule's fewest-switches clause (the first block named them, the second not); calls from compiled code into the VM on the kernel's tests 33.7 million to 16.4; interface version 8, facts version 6; step 0: the thin random suite's event held by a forcing test, `gates.log` names its Xcode, a store table of the compile thread's shapes; not met: the core tier `failed=1` in 10 125 s on 2022328 (code 6885bbd) and not run again, the one failure `matrix-iphone` at its build (Xcode 27.3's device components, the owner's), two tests narrower than the brief's list and not said (no class removed between two `class_of` reads, the store table with none of this part's flags), the random programs reach no form, `k_special_send`'s frame and the forms at an inlined site not built by the brief's clauses, the hot pc gains nothing measurable for 2 percent more code, `kajo aot`'s objects the start's only with the versions put back, no app row; `interpret` and 429 of 430 checked functions the same by the agent's diff and the main session's (the worker's initializer differs for its new last field); the main session's reading of each form beside its primitive, its reader, build, launches and runs agree and found no fault
 - `docs/decisions/120-inlined-sends-part-4.md`: Inlined sends, part 4 (allocation in compiled code): compiled code takes a small young object from the worker's own nursery itself, test for test and store for store as the VM's fast path, for a closure whose block needs no home (3.5 of 6.4 million a run of the kernel's tests; each value tested with the barrier's own test first) and for `basicNew` and `basicNew:` of pointer classes, both on by default under the JIT by a rule written first; over the part's start 0.983 of the wall clock and 0.998 of the CPU on the kernel's tests and 0.990 and 0.989 on the development tests (over the new code with its switches off 0.977 and 0.990; the main session's three launches of the head's default 0.977 and 0.989 of the start), calls from compiled code into the VM 16.5 million to 11.1, a closure 57 cycles to 15, the `alloc` benchmark 0.71; a method's blocks compiled with it stay off by the letter of the rule, whose bound grew with the launches pooled (the main session's fault), though they are ahead by about 2 percent in all five blocks of two parts; the first closure form folded the block method into the code, which the method hash does not cover, and ran a freed block method, found by `native-jit` in the first tier run after every test and the rule's block had passed, fixed with a test that fails on the old form (the main session ran it on both); interface version 9, facts version 7; not met: four tier runs (the fault; the agent's expired login; a warning only Xcode's optimizing build gives, in `new-check`; then `failed=0` in 11 290 s on 9b52647, the iPhone matrix passing again), `push_new_array`, byte classes and closures with a home not built by the brief's clauses, `basicNew:` of a String 6 to 7 percent slower in its micro kernel, several tests narrower than the list and said, one number of the hand-back wrong by its own tally; `interpret` and 426 of 430 checked functions the same by both diffs; the main session's reading of the allocation beside the VM's, its greps, suites, reader and launches agree and found no other fault
 - `docs/decisions/121-calling-c-part-1.md`: Calling C, part 1 (the call): a Kajo program on the Mac or Linux calls a C function by a message to a method whose whole body is `<cfunction: 'name'>` and whose typed pattern declares C types, through libffi 3.8.3 built from source in the package (`CFFI`, `KajoForeign`; the VM's core holds no C); integers, floats, booleans, C strings, copied byte buffers, C memory (`ExternalBytes`) and pointers stamped with their launch, every value checked before the call and the function called once a send; `kajo run` and `kajo test` of a development image call C, a serving `kajo` only with `--foreign on`, an app and a release image not at all; step 0 turned on the blocks compiled with their method under one confirming block (the kernel's tests 0.984 of the wall clock); not met: five faults passed every gate and were found by the main session (an override run twice on a binding's first call through super, a signature freed under a worker calling with it, a buffer freed twice, a run that never ended once an Ephemeron existed, and in the fix of the third a primitive that wrote a Process's state and brought the VM down), each fixed with a test that fails before it, the last by the main session itself; a call costs about 100 ns and a byte argument is copied byte by byte (1 MiB of `crc32` 448 µs against zlib's 33 to 45), no length is checked against its buffer, `ExternalBytes` can be freed by one Process under another's use, the copies' need is held by no test, and a termination inside `Mutex>>critical:`'s exit can leave the Mutex taken for good (older, the next part's first step); `interpret` and 401 of 432 checked functions the same by the agent's diff and the main session's; the core tier `failed=0` in 12 140 s on cbb94b0
 - `docs/decisions/122-calling-c-part-2.md`: Calling C, part 2 (buffers): a byte object of 32 KB or more goes to C where it lies with no copy (`crc32` of 1 MiB 30 µs, as from Swift; 440 before), a smaller one is copied once by words, a binding declares which argument is the length of which buffer (`<length: #n of: #buf>`) and a wrong length is refused before C is called, `--foreign check` copies every buffer between guards and names each stray write, an address knows its `ExternalBytes` and `free` waits for the calls that use it, a call costs 83 ns (100 before); step 0: a terminated Process finishes an exit block it has begun, so no lock is left taken; not met: five faults in the hand-back, found by the main session's own programs and fixed by it with tests that fail before (the length checked was not the one C read; a return out of an exit inside an exit dropped; an exit that brought a terminated Process back, older; a termination lost while an exit was left; a termination that locked the unwinding's own notes for good), the agent's last tier `failed=2` (a stack overflow of the bootstrap compiler in debug builds, older, fixed; a glibc heap abort on Linux, not explained), a C call still holds up the whole VM (the next part); the owner's word that day: "The Go approach does sound good. Also I do like the structured concurrency approach."; the core tier read `failed=2` on 4282f01, both in tests the main session had added, and the two failed gates and `test-release` `failed=0` again on fa3645a, which changes those two tests only
 - `docs/decisions/123-calling-c-part-3.md`: Calling C, part 3 (the VM does not wait for a C call): a worker in C is away (not counted by a stop, its stack scanned for a young round, its epoch word quiescent, back through a door that waits while a stop runs), a watcher thread gives a call that has lasted half a millisecond a runner in its place from up to 8 spare workers, a buffer C holds is refused to `become:`, a Process in C is not cut off (`terminate` answers false and names the function), a save waits and a close gives up by name; the models first; not met: a call costs 111 ns against a bar of 86 (two takes of the safepoint mutex; the next part's first step), the first hand-back delivered no outside signal while every runner was in C (a Delay of 30 ms took 2 s; found by the main session's own program after every gate had passed), the watcher could sleep through a wake-up and looked every half millisecond with the spares used up, `shutdown` could join for ever, all four fixed in a follow-up with tests that fail before; the core tier `failed=0` in 14 070 s on 76028e8 on the follow-up's fourth run, the three before failing on tests; three failures on the way not explained
 - `docs/decisions/124-calling-c-part-4a.md`: Calling C, part 4a (a call's price): a C call can leave the VM and come back with no mutex while no stop is requested and no round is open (a word a worker and the flag word, two store-then-load pairs seq_cst on both sides, the model first with twelve switches; 87 to 88 ns a call on one worker against 110 to 111), built and off by default; the rule's A/B clause read no on two readings at equal instructions with `interpret` identical (placement, and the rule had no placement control: the main session's fault), and on its merits the fast way loses where several workers call at once (4 million calls of 0 ns from eight workers in 3.4 s against 1.6 s with the mutex) and beside frequent stops; found: calls from several workers at once do not scale in either way (eight workers take three times what one needs for the same calls; every row of parts 1 to 4a was one worker), cause not shown, the shared call counter refuted by the main session's scratch build; the default way costs 2 ns more (113.3); the price split by cheating builds (going away and back 35.8 ns of 111, the round check the largest piece at 10.2, the two mutex pairs about 7: decision 123's "mostly the mutex" was wrong); the core tier `failed=0` in 14 371 s on c7f44fc (code a4aae04); the main session's model runs, programs both ways, new program, disassembly diff and price rows agree and found no fault
 - `docs/decisions/125-calling-c-part-4b.md`: Calling C, part 4b (calls from several workers at once): what parallel callers fought over is found by leaving suspects out and putting them back one at a time (the reference counts of the VM's calling-C state and of the binding's entry, the run slots' count, the VM's shared count of calls; decision 124's "counter refuted" corrected) and fixed: a call with no buffer takes no reference count and writes no shared line, held by a new check of `just arc-check`; one call costs 70 ns against 114, eight callers' four million calls 758 ms against 1614; the watcher gives no runner in a stop; not met: the lock-free way, which with the fix made eight callers as fast as one (37 ms), was taken out by the rule's clause on a stop's time to safepoint (1.91 times the mutex way's against 1.5), and the main session's control afterwards shows that clause compared with the wrong arm (eight plain loops cost a stop more than the lock-free way did), so the kept code still serializes parallel callers at the mutex; clause Q3 unreadable (a negative difference), two rows worse than the start, `st-closures` 1.021 to 1.025 following the head's code, the stop test 75 s a plain gate; the core tier `failed=0` in 14 549 s on ba556bf (code 6aa3361); the main session's rows, price, programs, a new program and its disassembly diff agree and found no fault; decided: the lock-free way comes back as the default in a follow-up, said as a reversal of the rule's verdict
 - `docs/decisions/126-calling-c-part-4b-follow-up.md`: Calling C, part 4b's follow-up (the lock-free way back, as the default): part 4a's lock-free way out of the VM and back and part 4b's run slots count by each runner's own word are restored as at f0433ca (three hunks differ: the default, the watcher's 5 ms in a stop, one comment) and are the default, by a rule written before the build and after part 4b's numbers that reverses decision 125's verdict and says so; every clause read yes: eight workers' four million calls 37 ms against the mutex way's 800, one call 55 ns against 73, a stop's time to safepoint beside eight lock-free callers 6.14 ms for 80 stops against 6.96 to 7.07 beside eight plain loops, `interpret` identical; not met: the core tier `failed=2` in 14 458 s on 19b7b04 (code 60bf5a5) and not run again, both failures on tests that are not the follow-up's (0 of 10 and 0 of 53 counted runs on each commit, each shape forced on both), beside frequent stops a Process that shares the workers with busy callers runs slower (`rebind8` 1261 ms against 1137, 7320 against 4562 with every verifier), a stop with one call held 0.13 µs dearer in both ways, the watcher looks more often outside stops, the brief's "seven to ten times" a wrong comparison of the main session's, `st-closures` 2 percent faster following the head's code with the cause not established; the main session's rows, price, pause control, 48 launches of its programs both ways, a new program that kills Processes inside C (74 to 461 a launch, every one ended, wrong 0), three model configurations of its own and its disassembly diffs (f0433ca against the head 509 of 509 functions the same) agree and found no fault
 - `docs/decisions/127-calling-c-part-4c.md`: Calling C, part 4c (a view of a part of a buffer, and errno): `ByteSpan on:from:size:` names a part of a ByteArray, a String, a Symbol or an `ExternalBytes` and a binding takes it where it takes the object (the buffer code gained an offset; the VM reads the span's three slots once, holds its object by a pending root for the call and writes back only the part), and a binding marked `<errno>` keeps the C library's error number of its own call, read in C right after the function, for `Foreign errno`; not met: a plain C call under the hot JIT is about 4 percent dearer (2 ns of 48; the agent's rows and the main session's, in two build layouts, cause not established), buffer calls from eight workers at once take what they would one after another (older, since part 2) and span calls three times that (a lock taken twice a call and shared counters; found by the main session's program), a call with two small buffers 2 to 3 ns dearer, the random programs call C with no span, three tests narrower than the brief; the main session's code read, four programs of its own (61 launches, both ways, both engines, every verifier), both compilers, its rows, its older programs (56 launches) and its disassembly diff (505 of 509 functions the same, `interpret` among them) found no fault; the core tier `failed=0` in 14 762 s on bfa54c8; decided: a follow-up that takes the shared writes and the lock off a buffer call's path and finds the hot JIT's 2 ns comes before part 4d; recorded with it, the owner's answer of 2026-12-20: `KAJO_AWAY_MUTEX` stays ("Nah, keep it"), read as the lock-free way staying the default
 - `docs/decisions/128-calling-c-part-4c-follow-up.md`: Calling C, part 4c's follow-up (buffer calls from several workers, and the hot JIT's 2 ns): the counters of buffers, spans and errno calls are on each worker's own line and a span's object is held for its call in four pending-root slots the worker owns, with no lock (a fifth span takes an ordinary root), so eight workers' buffer calls take 25 ms where they took 242 and span calls 30 ms where they took 1011, and one span call costs a fifth less; `ForeignArgument` is 72 bytes again; not met: the core tier `failed=1` in 14 204 s on c09d95f (code cf01729) and not run again, the one failure a held-call test that never saw its call held (the third time in three modules, older than the follow-up, cause not known); the weekly run of 2026-12-21 on the same commit `failed=3`, the two relocation kernel tests reading one selecting cycle where two are asserted (old in the weekly's layout, where the test threads outrank the load loops: the minimum of two in every weekly run of seven and the same failure once on 2026-11-08; 0 of 10 on each commit in two counts that did not reach that layout, so the follow-up is not shown to have caused it and is not excluded) and one broken case of the Delay test under the sanitizer; the rule's clause on a stop's time beside span callers read no for want of a third arm (the main session's fault, decision 125's again), one clause no by 0.02 ns; under the hot JIT 0.9 of the 1.5 ns came back and 0.6 ns stays inside the rule's floor; a forward during a span's call is read, not tested; the weekly run's test gates take half again as long as a week before; the main session's code read, a program of its own (40 launches, both ways, both engines, every verifier), its older programs (100 launches), its rows, its pause control with a third arm and its disassembly diff (478 of 509 functions the same, `interpret` among them) found no fault; recorded with it, the owner's answer of 2026-12-21 on native memory across an image restart: "Approach 1. sounds good, no 2." (a resume list that classes can join; no saved C memory)
 - `docs/decisions/129-thin-tests-1221.md`: Three thin tests of 2026-12-21, and where the week's test time went (test code only): the relocation kernel tests run whole rounds on one runtime until two cycles selected blocks, where they repeated a fixed kernel on a new runtime three times (with the marker slowed 64 times the old form read one selecting cycle in each of three runs, 2 of 2 and again 1 of 1 in the main session's run; the new form passes in two rounds, 2 of 2 and 3 of 3); a wait for a held call that runs out says how many holds were entered since the case's start and what ended them; the Delay test puts every runner into C before its Delay falls due and voids a round in which it could not (an idle spare took the signal in the broken variant too: forced, both broken cases failed 2 of 2 on the start); a table from the kept weekly files: the compiler shard under the sanitizer went from 3386 to 6116 s because `ForeignCSuites` is serialized (5100 to 5279 s, `ForeignAwayEndTests` 2683 to 2937 s of it) and the random shard gained seven suites; not met: the Swift tier `failed=1` in 8131 s on 99f9cc86 (code aa9bb56a) and not run again, on two tests the module did not change (the watcher's window test, 3 of 10 on the start and 2 of 10 on the head beside twelve loops, a thin test no record had named; the target-wait test, 0 of 10 on each); the held call's cause still not known; the weekly run's layout not reached from a session; nothing cut from the sanitizer gates; decided: the two tests and a reading of the serialized suite's time are a follow-up of the module
 - `docs/decisions/130-thin-tests-1221-follow-up.md`: The thin tests' follow-up (test code only): the watcher's window test runs its VM with no time slice (its hook held the scheduler lock while it waited for a Process that a slice's end puts back in its queue under that lock; forced, the old test failed 2 of 2 and 1 of 1 and the new one passed 2 of 2 and 3 of 3) and the target-wait test reads its turn count with a bounded wait (the count is bumped after the turn returns; forced, 3 of 5 before and 0 of 5 after), neither natural failure reproduced; every long test of the calling-C suites, the seven random suites and `ExitTerminationTests` prints its own body time, and one sanitizer run of the compiler shard by hand shows decision 129 read a span as a cost: `ForeignAwayEndTests`' 45 minutes are 96 to 200 s of bodies and the shard is as long as `ExitTerminationTests`, serialized for no written reason, 3405 to 3862 s of bodies; nothing cut; the Swift tier `failed=0` in 8385 s on 20fd9698 (the commit after it is the doc); the main session's own run agrees; decided: the suite unserialized is tried as step 0 of the resume list, and a smaller size under a tier's sanitizer is asked of the owner only if that does not help
 - `docs/decisions/131-resume-list.md`: The resume list: a class joins a list (`Smalltalk joinResumeList:`) and is told `resumeAfterSnapshot` after each restart of its image, in the order of joining after the kernel's four, each send guarded (an Error is one Transcript line, counted, and the next member is told), a removed class leaves the list, and a Process waits for the list with `Smalltalk waitUntilResumed:`; a class that owns C memory allocates again in its hook and nothing of C memory is saved (the owner's "Approach 1"); kernel and test code only; step 0: `ExitTerminationTests` unserialized was taken back by its clause (the calling-C suites became the long chain: 3838 s against 3896) and, by the owner's "yes to smaller suite", the suite runs smaller under a tier's sanitizer gate (about 10 minutes off a tier, not the 20 to 40 the main session had estimated); not met: found by the main session's own program after both tiers passed, a restarted image run by `kajo run` that calls C does not exit (older, since decision 121: each resolved binding holds a pending root and the restarted run ends on a count of them; cause read, not forced), the resume is not counted when its Process is terminated in a hook, the trial's run was not clean (kernel files edited under it), other saved Processes are not held back (as briefed, the owner has not answered), an image saved at a poll tells nobody; the Swift tier `failed=0` in 7754 s and the Smalltalk tier `failed=0` in 999 s on a644ecc6; decided: a follow-up before part 4d (the restarted run ends, the count in an `ensure:`, and under a clause the calling-C suites in a shard of their own)
 - `docs/decisions/132-resume-list-follow-up.md`: The resume list's follow-up: a saved image started again with `kajo run` that calls C ends (the run's end rule no longer counts the pending roots the calling-C table keeps for its resolved bindings: `ForeignState.tableRoots`, added after a root's registration and taken down before it is given back, read by `VM.isQuiescent` under the pending lock; a forcing test with the `kajo` beside the test bundle ran into its 60 s on the start, interpreted and hot, and ends in 0.4 s on the head), and a resume is counted and its waiters go on when a hook terminates the resuming Process (an `ensure:`); the main session's own programs, which found the fault, now end with rc 0 in every mode; not met: the core tier `failed=1` in 14 282 s on 3fb2be76 and not run again, the one failure a tools test that makes no VM and that the diff cannot reach (thin since decisions 56 and 83, cause not established); the calling-C suites in a test shard of their own failed their clause (495 s less where 600 were asked; the suite is long by itself, and the main session's premise that half its span was waiting was wrong) and were taken back; the clause's run failed one test on a table row the agent had not written; `pendingRootCount` still counts the table's roots in a shell's close report; `interpret` and all 509 checked functions the same by the agent's diff and the main session's
 - `docs/decisions/133-calling-c-part-4d.md`: Calling C, part 4d (calls on the main thread): by the owner's answer ("Yes, go with the check-only marker and the helper") a binding marked `<mainThread>` only checks (sent off the main worker, or on a main worker turned off the process's main thread, it is a `ForeignError` before C is called, and in `kajo run` and `kajo test`, which turn no main worker, at its resolution) and `ProcessorScheduler onMainDo:` runs a block on the main worker and leaves the Process "any" again by every way out; first the main worker in C was tested and three faults fixed (a close from another thread freed the VM under it, a turn of 200 µs calls ran 84 ms where 1 ms was its budget, a serving `kajo` ended on SIGTERM only when C returned), and the thin tools test of decisions 56, 83 and 132 is read to its cause (the test's own fake target took the next target's connection: 20 of 20 forced, 0 after); a plain call costs about one instruction more; not met: the core tier `failed=2` in 14 681 s on 2b1d27c3 and not run again, both on tests the part did not write (a two-second count that is thin on both commits, 1 of 10 each; one no-reply to `protocol.describe` under the loaded sanitizer, 0 of 3 alone), the cost rule's deciding clause past its letter on one hot row inside its control's spread (the rule had no spread for hot instruction counts: the main session's fault), a save inside the helper's block not tested, the model's new configuration blind to five rules of six tried, several tests narrower than the brief; found by the main session's program and older than the part: beside a Process that loops over short C calls other ready work waits 0.15 s a step on the same worker, and an image saved inside a serving `kajo` answers no `session.open` when served again; the main session's program (every row right, interpreted and with compiled code, 504 000 helper rounds, 2100 terminations), its instruction count, a second layout for the A/B's `storeheavy` (1.071 there, 1.005 in the product's builds) and its disassembly diff (508 of 509 functions the same, `interpret` among them) agree
 - `docs/decisions/134-calling-c-part-4e.md`: Calling C, part 4e (a loop of short C calls gives way): the watcher gives work that has waited a slice's worth of looks, each finding every runner in C, an idle runner or a spare (W: no word, ordering, wait or wake changed; the only one of four candidates to pass the rule written first), so twenty 10 ms Delays beside one and two looping callers take 0.22 to 0.25 s where they took 3.2 and 6.3 s, the loopers keep their call rate and a call costs what it cost; step 0: the readings test waits for its readings, an image saved inside a serving `kajo` serves again (`DevProtocol` joins the resume list), a save inside the helper's block and a termination at every poll of the helper are tested, a close gives up by name on a main worker held inside a turn; not met: the core tier `failed=1` in 14 822 s on 53f8c7fd on the part's own broken-variant test, by hand since (the gate alone rc 0 on 60391fb1), the fix lasts while the 8 spare threads last (beside ten loopers 1.2 s, beside sixteen 3.1 s; the main session's row), W built twice and its kept form can start a spare for work that waited in pieces, the slice tests allow a quarter of the wake-ups to be slow, two test switches moved `ForeignState`'s fields by 8 bytes (40 functions), a resumed image's old request Processes not ended, the brief's numbers and its "gives up its worker" wrong; the main session's ticker rows, its part 4d program in three modes, its model configurations, a `labs` call's instructions (-0.03 interpreted, -2.3 hot) and its disassembly diff (3444 of 3493 functions the same, `interpret` among them) agree
 - `docs/decisions/135-calling-c-part-5-part-1.md`: Calling C, part 5, part 1 (an app calls C, the six trials; nothing of the product changed): under a rule of four verdict words written first, the prebuilt frameworks with libffi and the engine read NO at first (no client could import `KajoForeign`, whose interface names the C module) and WORKS-WITH `internal import CFFI`; a generated Mac Debug app called `getpid` and zlib's `crc32` by name with no change to the VM, behind a project setting that is off by default and leaves no symbol of the engine when off (53 712 bytes more in Mac Debug with it, 70 176 in Release, no difference in the first frame over three launches an arm); a table of C function references written with no C compiler survives `-dead_strip` on the Mac and iOS with a control that loses it, and its link request works only with a load command put into the written bytes (the object writer cannot write one); a link does not check the library a binding names; an image holds 13 bindings, 9 of them the kernel's tests', 2 that cannot link on purpose; the iPhone 13 Pro made a C call with no prompt, and the zlib binding as documented asks for the Linux library name there; the Swift tier `failed=0` in 8755 s on a5d297ae, the first gates on macOS 27.3.1, with the Linux pieces by the main session because its prompt forbade the agent Docker; the main session began its check on a "completed" notice before the agent's hand-back; its own link of the table and two launches of the app with bindings of its own agree; recorded with it, the owner's answer of 2026-12-23: "Yeah, update Swift after" (Swift 6.4.4)
 - `docs/decisions/136-swift-644.md`: The repository moves to Swift 6.4.4: under a rule written first, four arms of one commit (two with each compiler) build with no error and no new warning in the product, eight kernels are level within 0.4 percent and `st-closures` is 1.6 percent faster from where its code lies, the kernel's 300 tests pass in both engines and `just arc-check` reads the same; `.swift-version`, the Linux gate's image and the version's words changed and no source file; 6.4.2 stays installed for the A/B's base side; the core tier `failed=1` in 15 556 s on d3cceb52 on a tools test that failed the same way under 6.4.2 (0 of 23 counted on each compiler), with a new lead (the first `critical:` on a new Mutex waited); the main session's reader, build, tests and arc-check agree; found beside it: the debug build's 14 warnings in test files, which the agent's count missed, and a kernel image that differs from build to build on the Mac

Awaiting the owner: nothing blocks (the owner installed Xcode 27.3's device components on 2026-12-15 at 17:12, and the iPhone's matrix builds and passes again; decisions 118 and 119 were written before). The Release module's part 5
(`85-cranelift-release-part-5.md`, built 2026-12-08 by a build agent,
verified by the main session; the core tier `failed=0` on 52760e5)
removed the C generator and had its three questions answered as
recommended on 2026-12-08 ("accept all", appended there): the fixture of
native sends is enough in place of the oracle (it says a count moved,
never which side is right); the refusal's own lines may name the C
generator and `--producer`, so the bar's grep reads 9 and not 0; an ELF
form of the store check for the Linux gate is not built now. Its brief's
six questions were built as
recommended and the owner may reverse each: the fixture in place of the
oracle; the store table in its full form; a refusal that names the fix
for a project generated between AOT 2 and part 4; `--producer` gone
entirely; the gates and their configurations keep their names; the
tests' disk cache of native modules gone. Lost there and not replaced:
the sanitizer's view of generated code (it reported nothing in any
recorded run), a second implementation, the C compiler's warnings over
generated code. Not met there: the grep's 9; the distributed `kajo`'s
size before is part 4's (no dmg was built); the fuzz run with
`KAJO_FUZZ_AOT=1` replayed the corpus through the lowering and mutated
nothing; the conflict half of the inline store is reached by one test
that holds the state, by no stress run; the Linux object's stores are not
checked. Not verified: why the Linux gate's plain VM piece's log holds no
line of its one finding (`findings_skipped=0`; decision 82's open item
again). Seen again: the iPhone's oracle ring rows missed 1, 5 and 36
frames of 1200 at "serious" (1 to 6 in part 4's, 32 once in part 2's) and
the Mac's 7, 7 and 10 (4 to 5 before), with no VM code changed but one
layout constant; one iPhone `mainload` row under `young=stw` missed 1
frame, the third matrix in a row. The Release module's part 4
(`84-cranelift-release-part-4.md`, built 2026-12-08 by a build agent,
verified by the main session; the core tier `failed=0` on a449b31, code
9fb4862) had its first question answered on 2026-12-08 (appended there):
the distributed `kajo` keeps the lowering linked in ("go with
recommended"). Its second was not put to the owner and stays open: does
a Swift test run the `kajo` that `dist.sh` builds (recommended no:
`new-check` runs it). Its brief's four questions were built as
recommended and the owner may reverse each: linked in and no
entitlement; no way back to the C producer in a generated project but
`KAJO_NATIVE=NO`; nothing was slower (the shells' `native=c` went with
part 5).
Not met there: the scratch dmg was signed with the Apple Development
identity only (the Developer ID signature needs the network); no Swift
test runs the linked `kajo`, and `dist.sh`'s own checks of it are log
lines that fail nothing; the Mac's first-frame block ran at thermal
state 1, where the lowering's arm was the slowest in both of its blocks
(+12.4 ms against a bound of 20). Not verified: why two `kajo` builds
gave Sample images of different hashes; a whole dmg under the Developer
ID identity; the devices' state is the agent's word (both hold the
repository's plain shell and the Sample). The Release module's size part
(`83-cranelift-release-size.md`, built 2026-12-08 by a build agent,
verified by the main session; the core tier `failed=1` on e83c093, code
f61c73d, the one failure a tools test that is not the part's) had its
first question answered on 2026-12-08 (appended there): is a return
helper built, which takes the module from 1.51 to 1.32 of the C
product's text for 1.5 percent by the geometric mean and 5 to 7 percent
on `fib`? "not now"; it is decided again with the later iPhone work. Its
other three were not put to the owner and stay open with their
recommendations, none of which holds part 5 back: is the send helper
everywhere built (1.04 of the C product's text, `fib` 16 to 19 percent;
recommended no); does `native-cc`'s size ceiling stay (recommended yes,
built so); does `W_NFLOATS` move into the layout constants in part 5
(recommended yes; built so in part 5).
Not met there: by the rule's text the size "does not stand" (1.51 of the
C product's text on both images, 2.09 before); the tier was not run
again after its one failure
(`ProjectDirectoryTests.eachTargetWritesOnlyIntoItsOwnDirectory`, 2 of
40 on the head and 1 of 40 on the starting commit under twelve loops; a
build agent's prompt names it); "faster than the C product" (0.89 to
0.92) is `floats`, and the other eleven kernels read 0.99 to 1.02; the
cold function's jump table and entry blocks (9 percent of the text) and
the per-pc data tables were not bounded. Not verified: why the first
`device.sh build` for the iPhone answered rc 1 with no error line (it
answered rc 0 the first time in part 4); the helper's speed on Linux.
Next, in the owner's order: the native tier's core module, then the
iPhone's speed on `walk`. The tier's core module is briefed
(`docs/modules/native-tier-core.md`, binding and unbinding while
workers run, with an ahead-of-time module bound group by group as its
test vehicle); its part 1 (the model against the code, and measurements;
nothing built) is done (`86-native-tier-core-part-1.md`, a build agent,
verified by the main session; no tier, `just model-check` by hand) and
changed four things in the protocol, which the brief now has: the code
epoch is a word of its own, not module 6's; one trampoline that no
retirement frees; four readers of the one resume table, its address in
the worker's state; three places that run a unit's code with no frame of
its methods. Not met there: the machine was not quiet (system indexing
at about one core); the leak's bytes are an estimate; the scripted
`devsession` and the Swift `ToolsTests` were not run. Part 2 (units and
publication) is built (`87-native-tier-core-part-2.md`, 2026-12-09, a
build agent, verified by the main session while the owner was away; the
core tier `failed=0` on a8da029): a group is published while workers run,
with no stop and no lock. It asks two things, and the main session
decided both as recommended, which the owner may reverse: the late check
on the twelve kernels joins the weekly run in part 3 (it is in no gate
now, by the rule: it adds more than 25 percent of `native-golden`); no
scenario is built now for seeds to find `publishOutsideParticipation`
(0 of 2000 seeds; a hook test holds it). Not met there: that variant
under seeds; no method-replacing step in the random programs (it waits
for part 3 and for a compiler in the process); the stop verifier's cost
under load not measured; `alloc` at 8 workers near in the A/B (median
1.013, instructions 1.005), cause not established; the agent's last run
of the late check was before its last code commit (the main session ran
it on the final one, rc 0). Not verified: a false alarm of the new
verifier, read and not shown (a forwarded method's stale entry in the
bound list whose table entry is reused; part 3 removes it);
`FACTS_VERSION` unchanged though the facts gained four constants. Found
and not briefed: ThreadSanitizer's symbolizer deadlocks against a
concurrent `dlopen` while it writes a report, so a race in tests that
load libraries side by side can hang a sanitizer gate. Part 3
(unbinding, the code epoch, retirement) is built
(`88-native-tier-core-part-3.md`, 2026-12-09, a build agent, verified by
the main session while the owner was away; the core tier `failed=0` on
cbbd00b, code 840cf55): a method bound late is weak, a unit with no live
group retires in the stop that emptied it, and its range is reused after
a code epoch stored only around the driver's native entry. Its three
questions were decided by the main session as recommended, and the owner
may reverse each: the native verifier moves from every stop to the
pauses that follow its work, in the module that compiles in the process;
a request made at run time waits for the range's next generation while
the holder has live groups; methods bound at start stay roots. Not met
there: a retired range can be given out on a stale reading of the
workers' words (`serviceRetired` reads them once for every unit of a
call; found by the main session's reading, shown by no test, late binding
only); the agent's disassembly diff was four code commits old (the main
session's, on the final one: 391 of 401 the same, `interpret` among
them); the final mark was measured with 1593 bound methods, not 3554;
the stop verifiers cost five to six times a stop's own work; the
kernel's and the tools' tests retire no unit; the trap was never
entered. Not verified: two wrappers hold a weak method's raw oop across
a stop (read, not shown); the install and the make primitives allocate
inside their stop with only the call's extra roots (read, not shown,
older than the module); one part 2 test failed 1 of 5 Linux runs by hand
(`groupsArePublishedWhileAProcessRunsThem`, 55 of 56, the start not
counted; a build agent's prompt names it); the native-loop test's bound
is a clock (0.23 of 1 s beside twelve loops). The follow-up is built
(`89-native-tier-core-part-3-follow-up.md`, 2026-12-09, a build agent,
verified by the main session while the owner was away): the stale
reading is fixed with a test that fails on 0110a25, and the verifier has
a check that sees it. Not met there: its core tier read `failed=2` on
addcc4e (code 2348ce6), on two tests it did not touch, counted on both
commits and not run again
(`ServeSignalTests.aServingTargetEndsInOrderOnASignal`, 0 of 10 on each
commit by hand: a serving `kajo` sets its signals after it prints its
token; `randomProgramsAgreeWithTheirModel(exhaustedReserveOffload)`, 0 of
2 on the head and 2 of 2 on the start: no scavenge ran out of its
promotion reserve, the counter `exhaustedScavenges`); VT_INVOKE is
neither shown nor refuted (`primitiveSend` uses its method after a
primitive that can stop, with nothing holding it, in the interpreter
too); the broken variant of the stale reading is not found under seeds
(0 of 200); the Linux test's cause is a reading (0 of 10 counted runs
failed); the model's code is unchanged. Shown there and not fixed: the
install primitive's allocation inside its stop loses an object that only
a Process's stack holds (with the stress flag that makes the fallback's
call; older than the native tier). Its two questions were decided by the
main session as recommended, and the owner may reverse each: a small
module holds a primitive's method for the primitive's length and gives
the install primitive the stop's roots, forcing tests first, the cost on
the send path measured under a rule; `kajo serve` ignores SIGTERM and
SIGINT before it prints its address. Both and the random programs' thin
assertion were one follow-up module, built the same day
(`90-primitive-stops.md`, a build agent, verified by the main session
while the owner was away; the core tier `failed=0` on 9dbd6f3): the
install and remove primitives give their allocation the stop's roots, a
worker's word holds its primitive's method for the primitive's length, a
serving `kajo` sets its signals before its address line, and the two
exhausted-reserve configurations run seeds until a reserve ran out. Not
met there: the tier ran one test-only commit before the final code
commit (49da671; `swift-test-load` and `soak` were run again on it);
item 2 was shown at a hook after a failed primitive, by a freed method
and a trap, not by a wrong answer; VT_INVOKE was reached and never
failed; the broken variant traps and is by hand; `arith`, `ivars` and
`st-ivars` at 1 worker read 0.7 to 1.8 percent slower in both A/Bs at
equal instructions with `interpret` identical (near by the rule; the
main session reads a pattern of placement, not established). Decided
there by the main session, and the owner may reverse each: the brief's
three questions as built; `doesNotUnderstand`'s handler, held by nothing
across its two allocations, gets the same hold with a forcing test
first, and the seam `VM.forwardMethods` its roots and its refusal, both
as step 0 of the next core module; the three near rows are read again in
that module's A/B. Next is the iPhone's speed on `walk`, briefed
(`docs/modules/iphone-walk.md`, 2026-12-09, by the main session while
the owner was away). Its part 1 is done
(`91-iphone-walk-part-1.md`, a build agent, verified by the main
session; measurements only): on `walk` native code executes 1.26 of the
interpreter's instructions on every machine, because a native send to a
primitive method costs 154 to 167 instructions more than the
interpreter's, and on the iPhone the clock is also 3 to 7 percent lower
under native code for every kernel. Not met there: the levers that fix
`walk` (a shared primitive helper, inline `at:`) do not move the
kernel's tests and are over the rule's 2 percent of text as cheated;
lldb waited on what was taken for a debugging authorization prompt and
was killed, so a prompt may stand on the mini's screen; the iPad's slow
mode did not come. Decided there by the main session, and the owner may
reverse each: part 2 bounds and builds the helper only in a form with no
code at the send sites and within 2 percent of text, then a sound form
of `nativeContinue`'s early answer, with decision 90's step 0; inline
`at:` is not built. Its two questions for the owner, none blocking: is
`walk` still the row to fix first, when the fix leaves the kernel's
tests where they are (built so); and a measurement of where the
product's configuration spends the kernel's tests, where it is 4.7
percent faster than interpreted (recommended, after this module). Both
were answered on 2026-12-09 (appended there): "Just continue", and
"yeah, measure and fix". Parts 2 and 3 are built and measured
(`92-iphone-walk-parts-2-3.md`, 2026-12-09 and 10, a build agent,
verified by the main session while the owner was away; the core tier
`failed=0` on edb56fd, code 36da6c1): a primitive method's native
activation is one tail call of a shared helper that runs the VM's own
`primitiveSend` and goes on at the caller's resume point with no
`nativeContinue` while no stop and no step came since the frame was
checked. `walk` reads 0.950 of the start's time on the Mac; on the
iPhone 1.015 and 1.027 of interpreted where it read 1.087 and 1.094,
"no slower" by the rule's spread; on the iPad 0.892 where it read 0.951.
Not met there: on the iPhone `walk` is still not faster than
interpreted (cycles 0.98 of the interpreter's at 0.96 of its clock) and
no block stayed at "nominal"; native `walk` still runs 1.13 of the
interpreter's instructions; step 3 (the early answer in
`nativeContinue`) is not built, by the rule; the bound's control carried
a cost of its own; two ways out of the helper are shown at a hook; no
test steps through primitive 158 against the helper's token; after a
stop the early answer is off until the worker's next native entry (3.4
percent of `walk`'s helper calls under 32 stops, the main session's
run). Decided there by the main session, and the owner may reverse
each: the lean helper (a split of `primitiveSend`; `walk` 0.885 of the
start in the bound) and the early answer in `nativeContinue` are not
built now and are levers of the next module's part 1, read on real code
first; `markedSend`'s handler, held by nothing across its two
allocations as `doesNotUnderstand`'s was (the main session's reading,
not shown by a test), and a test that steps through primitive 158
against the token are step 0 of the next core module. One question for
the owner, not blocking: the return helper (decision 83's question 1,
to be decided again with the iPhone work: the module from 1.51 to 1.32
of the old C product's text for 5 to 7 percent on `fib`); recommended
no. Next, by the owner's answer: a module that measures where the
product's configuration spends the kernel's tests and fixes what the
measurement names, before compiling in the process. It is briefed
(`docs/modules/product-config.md`, 2026-12-10, by the main session) and
its part 1, which measures and builds nothing of the product, is done
(`93-product-config-part-1.md`, 2026-12-10, a build agent, verified by
the main session with a run of its own while the owner was away). Not
met there: the crossings are a tenth of the run and a third of the
shipped configuration's distance to every method compiled, and the rest
is the interpreter running code, bound methods among it (30.0 million
interpreted activations of methods that have native code), for which no
lever was bounded; no rule-based lever the agent measured passes within
2 percent of text (the subset that also follows five special selectors
gains 9 percent on the kernel's tests at +2.3 percent); the lean
primitive helper that decision 92 kept as a lever traps in the kernel's
tests; the main session's own run covered the kernel's tests only.
Found by that run: three selectors (`=`, `size`, `at:`) give the five's
gain at +1.55 percent of text. Decided there by the main session, and
the owner may reverse each: part 2 builds that subset as the default if
it passes the rule on its real build (a gain on both test rows, no
kernel costs, at most 2 percent of text) and as an option if not; the
closure with the special selectors as an option no default chooses; no
list of method names from a profile; E, Hl and R not built; part 2 also
measures, with nothing committed, the ceiling of letting the interpreter
enter native code when it activates a bound method; the devices are
part 3, an agent of its own. One question for the owner, not blocking
and asked again with that ceiling: should the interpreter enter native
code at a send to a bound method, which changes ADR 0015? The owner
answered on 2026-12-10 (appended there): "Whatever makes sense for a
production grade implementation". Part 2 is built
(`94-product-config-part-2.md`, 2026-12-10, a build agent, verified by
the main session with a run of its own while the owner was away; the
core tier `failed=0` on e42e60d): the default subset also follows
special sends of `=`, `size` and `at:`, 0.906 of the start on the
kernel's tests and 0.94 on the development tests for 1.55 percent more
text, and `markedSend` holds its handler. Not met there: the default
changed with `arith` near a cost in both runs, kept because its module
is the control's byte for byte (the rule's letter can be read to
refuse); the interpreter entering native code at a bound activation is
measured and not built (0.977 of the new default on the kernel's tests,
0.831 on the development tests, the crossings ninefold, in a form that
costs the interpreter), and by the rule the main session wrote for the
owner's answer it reads "no" now; the step test's broken variant fails
only on a counter; `arith` spreads 3 percent between arms that run the
same bytes, cause not found; `native-cc`'s ceiling has 1.2 percent of
room left. Decided there by the main session, and the owner may reverse
each: the three-selector default stays; the closure stays an option;
the interpreter's entry at a bound method is a part-1 item of the
module that compiles in the process, with a product form of the check
measured first and a threshold for each test row; part 3 (the devices)
is next, a build agent of its own. Part 3 is measured
(`95-product-config-part-3.md`, 2026-12-10, a build agent, verified by
the main session from the raw rows while the owner was away; no tier,
nothing of the product changed): on the kernel's tests the default's
module reads 0.90 to 0.91 of the start's on the iPhone and the iPad in
every block, and by the rule written first the default stands on both.
The module is done. Not met there: the development tests did not run
on the devices; no iPhone block was wholly at "nominal" (the rule's two
readings agree); two launches of 200 read no worker thread and the
agent's table took their zeros as values (no ratio moves without them;
why the thread list was empty is not established); native `walk` on
the iPhone still reads 1.016 of interpreted, a control; the counters
the rows needed are a scratch patch. Decided there by the main session,
and the owner may reverse each: the default is not reopened; the tests
mode's counters and the development tests on a device are items of the
brief of the module that compiles in the process, which is next: it is
briefed (`docs/modules/native-tier-compile.md`, 2026-12-10, by the main
session while the owner was away) and its part 1, which measures and
builds nothing of the product, is done
(`96-native-tier-compile-part-1.md`, 2026-12-10, a build agent, verified
by the main session with runs of its own while the owner was away; no
tier). The machinery holds: code into memory, a batch's cost, facts from
a running heap, the verifier's place, Linux. Not met there: no compiling
policy pays back on the two test rows (lowering every method is 3.5 s of
CPU where native code saves at most 1.8 s of a 5 s run); the agent's
late arms published 1.6 times slower than the compile they stood for
(found by the main session: at the compile thread's rate the background
arm reads 0.831 of the wait and 1.54 of the CPU); no well-formed hot
policy was measured; the entry was read where it cannot gain (the main
session's own 0.934 for it was wrong, decision 97), with its cost on the
interpreter not established (two layouts compared); the late arms fail
one kernel test (a request holds a replaced method alive; read, not
forced). Decided there by the main session, and the owner may reverse
each: the entry is measured next, in forms that leave the dispatch loop
as it is; the machinery part follows, with a module bound at start and
units made at run time in one process; the compiling part measures kept
code first (the image's code made once, kept across launches, bound at
start); the tier stays off. The entry is measured
(`97-native-tier-compile-entry.md`, 2026-12-10, a measuring agent,
verified by the main session with a rebuild and rows of its own while
the owner was away; no tier, nothing built): three forms leave
`interpret` byte for byte as it is, and by the rule written for the
owner's answer to decision 94 none builds. Not met there: the best form
(M2) gains 3 percent on the kernel's tests where the rule asks 5, and 13
percent on the development tests; it was written after the first run's
numbers; it runs 13.6 percent more instructions in 3.3 percent fewer
cycles and no device has run it; with methods bound late it costs 1.8
percent; the form's binary is 2 percent faster than the base with the
entry off, cause not established; the main session's 0.934 of decision
96 was over an off arm that still made the check (corrected in both
records). Decided there by the main session, and the owner may reverse
each: the entry is not built now and is read again where what is bound
is decided; a row on which a lever cannot fire is a control in the next
rule; the machinery is built in parts. One
question for the owner there, not blocking: should M2 be built though it
is under the rule's threshold (recommended: not now; decide with the row
that stands for real code). Part 2a is built
(`98-native-tier-compile-part-2a.md`, 2026-12-10, a build agent, verified
by the main session with a reader and launches of its own while the owner
was away): `kajo run|test --compile all|product` compiles an image's
methods into memory before the program starts, and no protocol changed.
Not met there: the core tier read `failed=2` on fa33192 and was not run
again, neither failure the part's (`check-tier-test`'s two leftover
checks, because `sample` waits on the mini, and one late-binding random
test under the loaded sanitizer that shares its tallies with a test of
part 3: 0 of 4 counted runs failed, the cause read in the gate's own
lines and not forced); the gate over code in memory is weekly, by its
rule; the instruction bar is a 1-worker reading; resident code memory is
not given back to the system at a VM's end; a hardened `kajo` is refused
its region and the distributed `kajo` carries the front (3.1 percent
larger) without being able to use it; ThreadSanitizer sees the Swift side
only; the lowering's unit tests had failed unseen since decision 92 and
still run in no gate. Decided there by the main session, and the owner may
reverse each: recorded with the tier as it read; the next part's step 0
gives the two random tests tallies of their own and puts the lowering's
unit tests in a gate; `native-memory` stays weekly; no `madvise` before
the allocator that frees spans; the agent's two additions stay
(`--compile` refused beside `--protocol`; a fault that is not the
system's stops `kajo`). Its two things for the owner were answered on
2026-12-10 (appended there): the dialog on the mini's screen is closed
("It's closed"; `sample` answers again, what the dialog was is not
known), and the distributed `kajo` gets the `allow-jit` entitlement
("Yeah, add allow-jit."; built the same day, `102-allow-jit.md`: both
signed copies of `kajo` carry the one entitlement, `new-check` holds it
with a refused control arm, and a scratch dmg signed ad hoc compiled
into memory; not met there: no Developer ID signature and no
notarization was tried, no gate runs the dmg script's signing step, and
its Swift tier read `failed=1` on a protocol test the change does not
touch, `anErrorWithNoClientStopsAndALaterClientFindsIt`, 0 of 3 counted runs of its phase failed after, the cause not established and a build
agent's prompt naming it; the Developer
ID signature and notarization stay the owner's); and "Leave the memory
to the later part." Not verified there: why `sample`
waited; one THIN margin in the tier (`relocation.runKernel.true.stw`, 770
of 900 s, 524 to 653 before; seen once); why `arith` runs 0.06 percent
more instructions from memory. What follows is split in three by the
main session, which the owner may reverse ("The machinery after part 2a"
in the brief): part 2b, a request that holds its method weakly and the
native verifier at the stops that follow its events, built with the
vehicle that exists and with the model first; part 2c, the compile
thread (units made at run time, a retired unit's code mapped until the
VM's end); part 2d, code memory given out again. Part 2b is built
(`99-native-tier-compile-part-2b.md`, 2026-12-10, a build agent, verified
by the main session with runs of its own while the owner was away; the
core tier `failed=0` on d52ebca): a request holds its method weakly and
the native verifier runs after the events it checks. Not met there: one
assertion was narrowed (the bound-late random test under `perturbed`
rarely sees a return cross units when run alone; the shared tallies had
been passing it); the kernel's forcing test runs one kernel test; the
verifier's before and after is not of equal work and could not be
repeated by the main session; `st-closures` at 1 worker reads 1.010,
just past the control's spread, cause not established; dead requests
still queued at a VM's end are counted nowhere. Decided there by the main
session, and the owner may reverse each: the brief's three questions as
built (a forwarded method's queued request follows the forward; the
bind's own requests are weak too; the verifier has a test switch back to
every stop and no option); `perturbed` is driven to cross units in the
part that makes units at run time; `kajo_lower_object` gets its
whole-entry catch with part 2c's error handling. The owner's direction
of 2026-12-10 (`100-direction-2026-12-10.md`, said in the session and
recorded by the main session) changes what follows: the tier is built as
a usual JIT (hot counters, a compile thread, the interpreter's entry
into compiled code, call-site type records, inlining with a way back),
and its standard techniques are built and then measured, with no
measuring part first ("I don't think we need to experiment every single
step here"); the checks stay. So decision 97's question (should the
entry be built) is answered yes, decision 96's question 2 (is the tier
worth its later parts) yes, and its questions 1 and 3 are what each
part's measurement reports, no longer gates. The order: the `allow-jit`
entitlement (built, decision 102); part 2c (the lowering's error
handling first, then the compile thread with units made at run time;
built 2026-12-11, decision 103; `kajo run|test --jit all|product`); hot
counters and the interpreter's entry, split off part 2c by the main
session so that it stayed one part, which the owner may reverse
(built 2026-12-11 as part 3a, decision 104: `kajo run|test --jit hot`;
its brief built four choices of the main session that the owner may
reverse: hot is told by ticks at the budget check and not by a counter
at every send, a method compiled code calls is asked for where the call
leaves native code, the entry is decision 97's cache-miss form under
`--jit` only, a block's `value` from interpreted code is left for the
part after); then part 3b (what part 3a left, first the interpreted
cost, and the entry at a block's `value`; built 2026-12-11, decision
105; its brief built
three choices of the main session that the owner may reverse: the
`stopEveryPoll` configuration excepted from the hot suite's entries
assertion with a forcing test in its place, an order file for the hot
path proposed and not built if the cost is placement, the hunt for the
cost bounded at a day); then a small core module that pins where the
main loop lies and makes `--jit hot` the default for development on the
Mac (decision 105 and the owner's answer there; built 2026-12-11,
decision 106, `docs/modules/loop-pin-hot-default.md`: two
tests of the last tier first, then the product's own build measured
under a rule written first, no pin (both tried cost the product's
build), the loop's place printed by `just arc-check`,
and `--jit hot` as the default of `kajo test`; serving under the JIT
and the Mac apps are later parts; it built five choices of the main
session that the owner may reverse: `kajo run` without `--protocol`
stays interpreted by default, a default that cannot compile runs
interpreted with a line, the pin is chosen by the rule and a candidate
that costs any kernel is not chosen, the gates name their engines and
the default is run by a gate in every tier that runs the kernel's
tests, no device is measured);
inlining, whose ADR went to the owner before anything is
built (ADR 0015 changes; `docs/adr/0016-inlined-sends.md`: an inlined
activation has no frame between polls and VM calls and its frame is
written on the way out). The owner on 2026-12-11: "Yes, as recommended",
to the question whether inlining is built as the draft recommends; the
main session reads its five questions as answered so, which the owner
may correct (the changed frame rule; the send's own lookup as the check
for now; inlining before type records, which follow if the numbers ask;
the first part inlines leaf methods one level deep with no blocks;
Release inlining from a profile later), and the owner did not say the
draft had been read; nothing is built or measured for it. Then type
records if the numbers ask, and code
memory given out again and kept code as follow-ups. Part 2c's brief
builds the recommended answer to three questions the owner may reverse
(the option's name `--jit all|product`; a module file bound at start
allowed beside it; the compile thread at utility QoS, raised only if
the measurement asks). Part 2c is built
(`103-native-tier-compile-part-2c.md`, 2026-12-10 and 11, a build agent,
verified by the main session with a reading and runs of its own while
the owner was away; the core tier `failed=0` on d66403f, code b46b13d):
one thread a VM compiles an image's methods in batches while the program
runs, and nothing turns it on by default. Not met there: compiled code
is reached late (the kernel's tests take 13 percent less wall clock for
61 percent more CPU and the development tests are no faster), which the
next part is for; no seeded scenario; the random programs alone publish
little while they run; the QoS raise for a participation is built on six
runs that do not settle it; two thin margins in the loaded sanitizer
gate, one a new test of the part's (`jit.running.end`, 512 of 600 s);
`st-sends` at 8 workers read 1.081 in the A/B, cause not established;
the model cannot show the mid-batch retirement the random programs
found; two tests print the count that proves them and do not assert it
(the main session's reading); Cranelift's verifier is off in the
thread. Decided there by the
main session, and the owner may reverse each: the agent's three
questions as it recommended (the raise stays and is measured on a device
with the next part; the hot counters decide the order of the compile
work; a seeded scenario comes with the interpreter's entry); the next
part's step 0 sizes the thin test for the sanitizer, makes two tests
assert the count they print, gives the model's unit two groups if its
state count allows and adds a counter of spans taken again. Not verified: that a later unit took a retired unit's span
in any run; the thread on a device or in an app. Not built there:
everything after part 2c. Part 3a is built
(`104-native-tier-compile-part-3a.md`, 2026-12-11, a build agent,
verified by the main session with a reading and runs of its own while
the owner was away; the second core tier `failed=0` on b2e9ab4, code
bb11344): `kajo run|test --jit hot` compiles what a program spends its
time in and the interpreter enters compiled code at a send, and nothing
turns it on by default. On the kernel's and the development tests it is
faster than interpreted in wall clock and in CPU. Not met there: a bar
item, interpreted code with no `--jit` reads 1 to 3.4 percent slower at
1 worker in the A/B at equal instructions with `interpret` identical,
cause not established; the first tier was stopped from outside (the
owner's interrupted message ended the agent and its gate run) with
`test-release`, `soak` and `tsan-load` failed, three of the part's own
tests among the causes, fixed; the hot random suite under
`stopEveryPoll` is still thin by its rate (about one soak run in eight,
the main session's estimate from six runs); the relocation test
(`theRelocatorNeverParksWhileRelocating`) ran out of its 900 s once and
read 751 in the second tier, thin before the part and not fixed;
`--jit all` with the entry is slower than interpreted on `st-sends`; a
worker asks for a method once for good; the host's-frame condition of
the entry is reached by no test; two broken variants show only as a
count; `jitPublishIntoRetired` is not found under seeds; blocks are not
entered; one more thin margin
(`protocol.evaluate.aSessionsProjectRebuildsTheImageItEdited`, 262 of
300 s under the sanitizer; a build agent's prompt names it); two of the
agent's doc hunks landed in earlier sections and the main session moved
them. Found by the main session in the agent's counters and then built
by the agent under a rule: a primitive method native code calls was
never asked for. Decided there by the main session, and the owner may
reverse each: recorded with the bar item not met; the next part, 3b,
first finds the interpreted cost under a rule written first, drives the
hot suite under `stopEveryPoll`, moves the relocation test's wait to
the kernel's progress, then builds the entry at a block's `value`;
inlining is the part after it; nothing is built for `--jit all`; a
worker's line is not re-armed now; the compile thread's QoS raise is not
measured on a device (decision 103's "with the next part" withdrawn:
iOS runs no code made at run time). Its one question (should `--jit
hot` become the default for `kajo test` and the development hosts on
the Mac; recommended: not yet) was answered on 2026-12-11, against the
recommendation (appended to decision 105): "yes it should, but I do
want an explanation for the slowdown". Not verified there: the thin
suite's rate; `--jit hot` in an app or on a long session. Part 3b is
built (`105-native-tier-compile-part-3b.md`, 2026-12-11, a build agent,
verified by the main session with a reading and runs of its own while
the owner was away; the core tier `failed=1` on f1bc09d, code b29d05d):
the interpreted cost of part 3a is explained, two thin tests drive what
they assert, and the interpreter enters compiled code at a block's
`value`. The explanation: the main loop did not change and moved 2464
bytes, from the start of a 64-byte line to the middle of one, because
part 3a added code to the object linked before it; the start's own code
moved to that address is as slow, and the head with its loop moved back
is as fast as the start. Not met there: the tier's one failure, a tools
test that is not the part's
(`ToolsTests.aClassDefinedIntoATagFromTheBrowserMovesWithItsTag` asks
once for a class removal that was refused; 0 of 3 counted runs failed
on each commit; a build agent's prompt names it), and the tier was not
run again; the cost is explained and not removed, nothing pins the
loop's place, and the part's own code moved it back by accident; what
the product's plain build pays is not measured (its loop is at 12 mod
64, the main session's reading); what in the CPU dislikes the address
is not shown; the 64-byte function alignment the agent proposes costs
`floats` 2 percent; part 3a's commits were not measured one by one; entering blocks bought about 1
percent on the test rows and costs interpreted `closures` 1.1 percent;
the random programs enter no block; one protocol margin is THIN for the
third tier in a row
(`protocol.evaluate.aSessionsProjectRebuildsTheImageItEdited`, 251, 262
and now 290 of 300 s under the loaded sanitizer). Decided there by the
main session, and the owner may reverse each: recorded with the tier as
it read; the block entry stays; the next module, a small core one,
measures the product's own build, pins the main loop's place with a
gate that fails when it moves, and makes `--jit hot` the default for
`kajo test` and the command-line development target on the Mac; its
step 0 makes the tools tag test ask again and reads the thin protocol
margin; inlining follows it. Its one question (should the Mac apps,
the Kajo app and a generated app's Debug build, carry the compiler and
run the hot JIT too; recommended: yes, after serving under the JIT
works from the command line) was answered on 2026-12-11 (recorded in
decision 106): "they should". Not verified there: the
mechanism below the address; which request's Process held the class in
the tools failure; `--jit hot` in an app, on a device or on a long
session. That module is built (`106-loop-pin-hot-default.md`, 2026-12-11, a
build agent, verified by the main session with a reading and runs of its
own while the owner was away; the core tier `failed=0` on c72a455):
`kajo test` runs under the hot JIT by default on the Mac and every run
names its engine. Not met there: nothing pins the main loop's place
(both pins tried cost the product's own build 1.1 to 2.6 percent on
`arith` and `floats` and gain as much on other rows; the place is
printed and fails nothing); decision 105's explanation is narrower than
it was written (the loop at 32 mod 64 against 0 read no difference in
two more pairs of builds, so the cost follows where the code lies and
not the offset in a 64-byte line, and what in the CPU prefers a layout
is not shown); the agent's five places of the loop shared one phase
mod 16 (the main session's reading and run: `arith` and `floats`
follow that phase, `alloc` and `sends` do not); the module's own code
in the command-line tool moved the product's loop, and the product's
`sends` and `alloc` read 2 percent faster and `arith` and `floats` 1.3
percent slower than the start's at equal instructions, which no gate
measures; a public method was added
to the protocol client for one test's wait; one protocol margin is
THIN and has grown five tiers in a row
(`protocol.method.compile.aLongChainOverTheProtocolIsAReply`, 714, 870,
889, 875 and 1016 of 1200 s under the loaded sanitizer; a build agent's
prompt names it); the round trip still has one quiet stretch of 117 of
300 s; the Smalltalk tier now builds the lowering's library and is
226 s longer; `scripts/ab-table.py`'s mark says more than is known.
Decided there by the main session, and the owner may reverse each:
recorded with nothing pinned; the agent's two questions (pin the A/B's
own builds; an order file) not now and no, the first an idea row
measured first; `native-jit` in the core tier and `jit-default` in
three tiers as built; next is serving under the JIT from the command
line, whose step 0 makes the long-chain test wait on progress, makes
`Smalltalk methodListsOf:` write to a stream and corrects the A/B
table's mark; then the Mac apps (the owner's "they should", read as:
after serving works, a Release app never, the Developer ID signature
and notarization the owner's); then inlining. Not verified there: the
default on a `kajo` built by Xcode's toolchain, in an app or on a long
session; `--jit` on Linux; the changed line of `scripts/dist.sh`.
Serving under the JIT is built (`107-jit-serving.md`, 2026-12-12, a
build agent, verified by the main session with a reading and runs of its
own while the owner was away; the core tier `failed=0` on 66c27dd): a
serving `kajo` runs a development session under the hot JIT by default
on the Mac, says its engine at start, in `session.open`'s answer and at
the end, and each protocol operation is tested against compiled code in
a real target, with no fault found in the engine's rules. Not met
there: six of the eleven tests assert a VM-wide counter that the
session's own evaluate raises, so they do not show that the forked loop
was compiled (the main session's scratch patch read each worker's code
epoch word and found it inside native code 18 of 18 times; the
committed tests do not assert it); a loop that started interpreted
stayed interpreted for 60 s beside twelve busy loops in 2 runs of 3,
cause not established, and the tests were changed to avoid it;
`test.run` of the whole kernel never replies in a serving target,
interpreted too, so the table's row and the memory row ran subsets;
stepping fails under a preemption at every poll, interpreted too; an
idle headless target wakes 37 times a second, interpreted as under the
JIT, on a 20 ms wait older than the module; a short session costs 40
percent more of the target's CPU under the default for 22 percent less
time on its one heavy call; memory grows 90 MB a round of 44 tests in
both arms; a bad `KAJO_JIT_*` setting now makes `kajo test`'s default
fall back where it stopped; two steps of the brief came to nothing
(the stream changed nothing measurable, the helper had a caller); the
agent's doc says 252 checks where its files say 253. Decided there by
the main session, and the owner may reverse each: recorded as it read
and the default stays; a forcing test for the loop that does not reach
its code is step 0 of the next native-tier part (inlining); the whole
kernel's `test.run`, the 20 ms wait, stepping under a preemption at
every poll and the six tests' stronger assertion are step 0 of the Mac
apps' module; Linux under `--jit` stays by hand. Not verified there:
the default on a `kajo` built by Xcode's toolchain, in an app, on a
device or over hours; the CPU a short session costs beyond the compile
thread. The Mac apps carrying the compiler (the owner: "they
should") is in two parts, and part A is built
(`108-mac-apps-jit-part-a.md`, 2026-12-12, a build agent, verified by
the main session with a reading, launches and runs of its own while the
owner was away; the core tier `failed=0` on 508a778): the Mac shell, which is the Kajo app,
links the lowering and runs under the compile thread when `jit=hot` is
given, says its engine on every line, falls back with a line when it
cannot compile, and is signed with `allow-jit` by the dmg script;
decision 107's four leftovers are cleared. Not met there: the app does
not run the hot JIT by default (by a rule written first: the JIT's
set-up holds the first frame 125 ms where the rule allows 20, which is
the clear one; typing beside the storm reads a p99 of 6.3 ms against
2.9, where each launch's p99 is its own median and the medians span 1.3
to 7.1 ms in both arms, so the clause probably measured the launch; and
the scripted session idle misses 64.0 frames against 59.5, by the
letter with one arm's own launches spanning 19); the agent's fix of a lost
step made a step in a loop with no send never stop (found by the main
session's reading, 0 of 3 on the agent's head; the main session changed
one expression and added a test, and nobody else has read that line);
the set-up was not moved after the first frame (a core change); step
0a's failing run is not the brief's; the whole kernel's `test.run` test
runs in the plain gates only; three wait loops of the agent's were
alive at the hand-back; the gates' check of the app's engine asks for
the word and not for a method compiled; no Developer ID signature, no
notarization, no device. Decided there by the main session, and the
owner may reverse each: recorded with the default interpreted; next is
a small module that makes the hot JIT's set-up cheap or moves it after
the first frame, reads typing beside the storm, and runs the same rule
again (the default turns on there if it reads yes); dead stripping in
the Mac shell not now; golden's call of the set-up kept; the
whole-kernel test in the plain gates only accepted. Not verified there:
why typing beside the storm is slower under the JIT; where the lowering
is found when an app's code is in a debug dylib (part B's first risk);
`jit=` refused beside a bound native module in the built app. Found
and not fixed: `DevProtocol run:in:with:replyTo:` replaces a pending
entry of the running Process without a word (the kernel test that did
so forks now); `TonelTest>>testTheReaderReadsWhatTheWriterWrote` fails
in a serving target over the project image. The order after it, the
main session's and the owner's to change: the set-up and the default;
where an image may be saved; part B (a generated app's Debug build);
inlining (ADR 0016). Found by the
facts reader of the serving module and not in it: `Smalltalk
snapshot:` writes to any path a String names, in a serving target too.
The question whether the host should decide where a save may write was
answered on 2026-12-12 (recorded in decision 108): "The image file path
should be limited and follow standard OS conventions". The main
session's reading, which the owner may correct: the image gives at most
a file name and never a folder; the host decides the folder, the
system's place for an app's data (Application Support on the Mac and in
an iOS app's container; for the command-line `kajo` a path given on its
command line, else the user's data folder, the XDG data directory on
Linux); a name that leaves the folder is refused as a value. It is
built (decision 110, below). Both modules were briefed by the main session while the
owner was away, each from a reader's facts (2026-12-12). The set-up
(`docs/modules/jit-setup.md`) is built (`109-jit-setup.md`, 2026-12-12,
a build agent, verified by the main session with builds, launches, a
reading and a probe of its own while the owner was away): a launch
under the hot JIT loads its image once, in the apps and in `kajo`, and
the set-up costs the Mac shell about 9 to 10 ms where it cost 120. Not
met there: the Kajo app still does not run the hot JIT by default (part
A's rule, run again, reads no on four clauses of nine; one is a cost:
typing on an otherwise idle Mac misses 71.0 frames of 1384 against 56.5
with the main thread 2 percent busy, cause not known; two fail by 0.5
frames inside their arms' own ranges; the fourth, the Kajo app's first
frame, failed on launches that are late every eighth time whichever
engine is asked for, the main session's probe); the rule was run with a
weakness decision 108 had named (the main session's brief); the core
tier read `failed=1` on 3b6de6d and was not run again, the one failure
a VM test the module does not reach
(`GenerationalTests.sharedYoungObjectsAreClaimedOnceByParallelScavengers(.offload)`,
a 600 s wait run out under the loaded sanitizer, 0 of 3 alone on each
commit, 127 to 442 s in forty-nine kept tables; late or stuck is not
shown, and the next build agent's step 0 moves the wait); three
refusals changed and `kajo test` names `engine=jit-hot` for an image
that did not load; `st-closures` at 1 worker reads 1.014 past the
control's spread with every checked function the same; step 2c named
no cause; step 3 ran on a shell two commits before the final one.
Decided there by the main session, and the owner may reverse each:
recorded with the tier as it read; the default stays interpreted; the
first-frame clause is read as an artifact of launch order; the two
seams read from the environment stay; next is the save path, then a
small measuring module on typing idle under the JIT with the rule
written again from what its two runs taught, then the rule, then part
B, then inlining. One question for the owner there, not blocking:
should the Kajo app run the hot JIT by default now, with that one
measured cost (recommended: not yet; one measuring module first, and
`jit=hot` turns it on today). Not verified there: why typing idle
misses more frames under the JIT; why the interpreted session beside
the storm takes 4.4 s or 12 s; whether every eighth launch is launches
or about 30 s of wall clock. The save path is built (`110-image-save-path.md`, 2026-12-12 and 13, a
build agent, verified by the main session with a release build and runs
of its own while the owner was away; the core tier `failed=0` on 317978d
and, after the follow-up, on ef7cc7d): `Smalltalk snapshot:` takes a
file name or nil and never a path, the host owns the folder and the
write, and each host's folder follows the system's convention. Not met
there: the first hand-back passed every gate and the main session's own
runs then found three faults (a `HOME` of `/` or one ending in `/`
stopped every `kajo run`, a folder to be made under a linked parent such
as `/tmp` was refused, a name with a newline was saved), fixed in a
follow-up with tests that fail before it; no app was launched to save
and nothing reads the iOS folder on a device; the host's own save
(`ShellVM.snapshot(to:)`) takes the next `snapshot: nil` image, which
another Process's nil save can be; a named save the host refuses to
write, an unavailable default among them, is counted in `snapshots` as
made; `longBytes.runLongWork` keeps its deadline and read 97.8 of 120 s
in the follow-up's tier; `..` in a folder's path is folded by text; a
crash during a save can leave a `.kajo-save-*` file that nothing
removes; a script that saved with a path must now give a name and
`--saves`. Decided there by the main session, and the owner may reverse
each: the brief's five choices as built; a name's control characters
are refused; a default folder that cannot be had never stops a run and
an explicit `--saves` that cannot be a folder does; a token for the
host's own save and a progress word for the long byte primitives are
step 0 items of the next core module; leftover temporary files are not
swept. Not verified there: a save in an app or on a device; a named
save with `HOME=/`; the command line's folders on Linux beyond the
function's test. Typing on an idle Mac was briefed
by the main session while the owner was away
(`docs/modules/typing-idle.md`, 2026-12-13, from a reader's 159 facts
in `~/kajo-scratch/typing-idle/`) and its part 1 is built and measured
(`111-typing-idle-part-1.md`, 2026-12-13, a build agent, verified by
the main session with a reader and six launches of its own while the
owner was away; the Swift tier `failed=0` on 8eff251): every key is
recorded, and the cost decision 109 left was the row, not the JIT.
Colouring a key takes 0.5 ms on a performance core and 3 ms on an
efficiency core in both engines; the main thread moves to efficiency
cores when the type checker's whole-image check ends, and the hot JIT
ends it two seconds sooner, so more of its keys are typed there. With
the check finished first the engines type alike. Not met there: the
agent's rule written first read "not reproduced" (its control was the
cause; the main session's rule named the same control) and the cause is
an addendum's reading, written after the numbers; the turn to
efficiency cores is inferred from the arms, not recorded; the typing is
a timer's, not a person's; in an idle Kajo app a key takes about 3 ms
and 4 keys in 10 miss a display-link frame in either engine, which
nobody has looked at as a person would see it; the bar on the records'
own cost is not met by its letter (0.01 to 0.14 ms, both directions).
Decided there by the main session, and the owner may reverse each: no
fix is built in the VM (nothing there is the cause); the default's rule
is amended before its run, so that typing rows type after the check in
both arms; a build agent runs that rule next and the developer UI's
default turns on if it reads yes; keeping the main thread on
performance cores while a person types is not built now. One question
for the owner there, not blocking: is typing on efficiency cores in an
idle app worth a module of its own (recommended: not now). Not
verified there: a person's typing; the main thread's QoS; the four new
tests line by line. The typing-idle brief built three choices of the
main session that the owner may reverse: part 1 changes no core file;
the default's rule is written again there, before any number of its
next run exists (arms interleaved, twelve launches an arm, no bound
tighter than the control arm's own range, typing judged on a key's
latency); the default turns on without asking
again if that rule reads yes. The rule's third run is done
(`112-hot-default-third-run.md`, 2026-12-13, a build agent, verified by
the main session with a reader of its own while the owner was away; no
code changed, no tier owed): it reads NO by the letter and the Kajo app
still does not run the hot JIT by default. Not met there: no clause
read no; the NO is one block undecided as a whole, typing after the
type checker's check beside the storm, where every launch of every arm
ended at the bench's 150 s wait before any key (read, not forced: the
checker's Process runs below the storm's Processes and never finishes);
the main session wrote that row into the rule and never launched it;
the block took 93 minutes of the run for nothing; the scripted session
beside the storm is read in one group of three; every eighth launch of
the Kajo app is late again. Decided there by the main session, and the
owner may reverse each: run 3 is recorded as NO; an addendum written
after the numbers, which says so, replaces the row that cannot run by
the same typing row without the wait, with a guard on each key's core
kind, and a build agent runs that one block (the fourth reading), the
default turning on if it reads yes; the type checker beside a busy
image is not a module now. One question for the owner there, not
blocking: should the type checker keep making progress while a program
uses every worker (recommended: not now). Not verified there: why the
checker does not answer beside the storm; the agent's reader line by
line. The fourth reading is done and the default is on
(`113-hot-default-on.md`, 2026-12-13, a build agent, verified by the
main session with a reader and launches of its own while the owner was
away; the Swift tier `failed=0` on 9aace07): the Kajo app and the Mac
shell's `mode=dev` run the hot JIT when no `jit=` is given, `jit=off`
names the interpreter, and a default that cannot compile runs
interpreted with a line. Not met there: the rule was changed after a
run (the addendum), and the YES is one block of 36 launches; every
reading of that block is YES above the twins (the hot JIT colours a key
0.013 ms slower beside the storm and misses 2 more frames a launch
outside typing, both under their bounds); the two p99 readings could
not have read NO; the hot arm's footprint beside the storm is about 100
MB larger, in no clause, cause not established; the default is on for
macOS only (false on iOS, which carries no compiler); the gates'
launch of the default asks for the word, not for a method compiled;
`mac-shell-tests` ran by hand; a session token's value was in 22 kept
`env.txt` files of the scratch directory, none in the repository,
because the main session's prompts said "save `env`" (redacted, and
`docs/PROCESS.md` now says what such a file holds). Decided there by
the main session, and the owner may reverse each: the default is on;
iOS stays false; next is part B, then inlining. Not verified there: the
product mode launched by the main session itself; the footprint's
cause; the six launches' long keys; a person typing; a session of
hours under the default. Part B is briefed
(`docs/modules/mac-apps-jit-part-b.md`, 2026-12-13, by the main session
while the owner was away, from a reader's 128 facts in
`~/kajo-scratch/part-b/`): a generated app's
Debug build on macOS links the compiler and runs under the hot JIT, and
no Release, iOS or simulator binary holds any of it. It builds five
choices of the main session that the owner may reverse: the compiler
travels as two more prebuilt frameworks and the lowering's static
library in `Prebuilt/`; a generated Mac target's Debug configuration
turns Xcode's debug dylib off; the app's argument is `kajo-jit=`; the
default is decided by a rule over the generated app's own rows
(`~/kajo-scratch/part-b/rule.txt`, written before the agent started);
the checkout's growth is said, not capped. Part B is built (`114-mac-apps-jit-part-b.md`, 2026-12-13, a build agent, verified by the main session with a reader, a build and launches of its own while the owner was away): an app made with `kajo new` carries the compiler in its Mac Debug build and runs the hot JIT there, `kajo-jit=off` names the interpreter, and no Release, iOS or simulator binary holds any of it. Not met there: the Swift tier read `failed=1` on c56151c and was not run again, the one failure a tools test the diff does not reach (`DevelopmentAnswersTests.aSavedImageKeepsItsStops`, no reply to `session.open` in 60 s, 0 of 3 alone on each commit; the second such failure of that suite after decision 102's, cause not known, and a build agent's prompt names it); the first tier failed on the module's own test (a wait on the main actor) and was fixed; the rule's rows launched an idle app in which the JIT lowered nothing, so its YES prices the compiler at rest and not an app at work (the main session's rule); the rule's app was two code commits before the final one; the checkout grows by 28 MiB and the dmg by 10.5 MB; a generated Mac Debug build has no debug dylib; `dist.sh checkout` fails under a path with a space. Decided there by the main session, and the owner may reverse each: recorded with the tier as it read; the default stays on; the larger checkout is accepted for now (stripping the lowering's library's debug symbols would give 17 MB back; not tried in a link); the failed test's failure line, the path with a space and the strip are step 0 items of the next core module. Not verified there: the agent's by-hand runs were read, not repeated; what Xcode's tools lose without a debug dylib; a project made and built from the Kajo app end to end; an app at work under the default beyond one evaluated loop and the round trip. Next is inlining (ADR 0016), part 1, briefed by the main session while the owner was away (`docs/modules/inlined-sends.md`, 2026-12-13, from a reader's 133 facts in `~/kajo-scratch/inlining/v1/`) in two parts: 1a the protocol (a bound group may depend on other methods, is unbound in the stop in which one of them dies or is forwarded, and no worker runs unbound code past a stop; the model first, a test seam and no inlined code) and 1b the candidates and the code. The brief builds six choices of the main session that the owner may reverse: two parts, the protocol before the code; a poll's look at its frame's line after a stop always on; the callees guessed by the asking worker from its lookup caches, at most four a method; an inlined group's hash stays its method's own while such groups never leave the process; plain sends only in part 1 (special sends, and with them class-variable reads, are the next part's first candidate); step 0 carries five leftovers of earlier modules. Part 1a is built (`115-inlined-sends-part-1a.md`, 2026-12-13 and 14, a build agent, verified by the main session with a reading and runs of its own while the owner was away; the core tier `failed=0` on b95b63a, code ca9d9ec): a bound group can name other methods, is unbound in the stop in which one of them dies or is forwarded, and a compiled loop leaves at its next poll after such a stop; no inlined code exists yet. Not met there: `st-closures` at 1 worker reads 2 percent slower in three A/Bs at equal instructions with `interpret` identical (the agent's bisect names a commit that moved three counters and touches nothing on the path; taken as the layout's, mechanism not shown, the product's plain build not measured); found by the main session's reading, shown by no test and not fixed: the rule "no worker runs unbound code past a stop" holds at polls only, since every other wrapper goes on inline through `nativeContinue` whenever the line names a group, so a method unbound for a dependency and published again while a worker is parked inside a primitive or a special send runs its old code (nothing in the product declares a dependency yet; the model's wrapper is a poll and does not have the path); the loop that started interpreted (decision 107) is not reproduced, the hold shows the hand-over working; `strip -S` of the lowering's archive is dropped (the stripped archive does not link in a generated app), so the checkout stays 68 MiB; a dead dependency's entry was never seen taken again; the weekly run of 2026-12-14 read `failed=1 (tsan)` on two tests the diff does not reach (`DelayEndTests.aDelayPendingWhenTheVMEndsDoesNotTouchIt`, a 2 s Delay that fired before a slow test thread ended the VM; `AppServingTests.aDevelopmentBuildServesAtLaunchWithItsStoresToken`, no reply to an `evaluate` in 60 s, the third no-reply of a serving target in three modules; a build agent's prompt names both) and measured no device, its log saying "devices: none attached" where the devices read "available (paired)" and its summary saying nothing. Decided there by the main session, and the owner may reverse each: recorded with the bar item not met; the gap at the other wrappers is part 1b's first step, the model first, then a forcing test, then the fix (recommended: a method unbound for a dependency is not published again before the code epoch has passed; no new check in `nativeContinue`); 1b's step 0 also carries the weekly run's device line, the Delay test's order, the no-reply line for every request, an index from a dependency to its groups and the final mark's walk measured with dependencies; the loop hand-over is closed as not reproduced. One question for the owner there, not blocking: is 2 percent on one closure kernel from where the code lies acceptable to record and move on (recommended: yes). The owner on 2026-12-14: "its fine" (appended there; read as yes). Not verified there: the gap by a test; why the devices read "available (paired)"; the agent's sanitizer, release, Linux and seeded runs by hand (read, not repeated). Next is part 1b, the candidates and the code. It is briefed in the same file ("Part 1b as revised after part 1a", 2026-12-14, by the main session while the owner was away), its default decided by a rule written before the agent started (`~/kajo-scratch/inlining/v1/rule.txt`, with its time and hash), and it is built (decision 116, below). The revision builds four choices of the main session that the owner may reverse: one part with its step 0, built by one agent; the gap at the other wrappers closed by a rule at the publication, not by a check in `nativeContinue`; a weekly run that was to measure devices and measured none counts as a failed step; step 0 carries four leftovers that are not inlining's (the weekly run's devices, the Delay's end test, the no-reply line for every request, the tag test's margin). Part 1b is built (`116-inlined-sends-part-1b.md`, 2026-12-14, a build agent, verified by the main session with a reader, launches, a disassembly diff and a reading of its own while the owner was away): compiled code can run a small callee's body inside its caller with no frame, and decision 115's gap at the other wrappers is closed by a rule at the publication. Not met there: inlined sends are off by default, by the rule written first (no gain: the kernel's tests 0.990 of the wall clock and 1.009 of the CPU, the development tests 1.000 and 1.027; a micro kernel of nothing but such sends 0.583); inlined sends are 18 percent of the sends compiled code made in the kernel's tests and one saves about 3.7 ns, so removing a call that was already cheap buys 1 percent (the main session's arithmetic); the rule's three short rows were read at 10 ms and its cost clause failed on one and three clock steps (the main session's rule; the verdict does not rest on it); the core tier read `failed=1` on f979e58 and was not run again, the one failure `AppServingTests.aDevelopmentBuildServesAtLaunchWithItsStoresToken` (no reply to `evaluate` in 60 s; the weekly run of the same morning failed it on the starting code; 0 of 3 alone on each commit; a build agent's prompt names it), whose line now says the request's Process stood ready at a call for the main thread that no main turn ran; the first tier was stopped with three failures of the part's own, fixed; the rule ran twice; a launch with inlining on holds 8 to 10 MB more memory, cause not established; `kajo aot`'s objects differ from the start's in the version byte and the layout hash, and so in every method hash; the no-room broken variant shows nothing; no inlined body runs where every poll is due; no device. Decided there by the main session, and the owner may reverse each: recorded with the tier as it read and the default off; the next part is inlined paths for special sends behind the same probe, not a wider leaf inliner, with dynamic counts by refusal reason and by special selector read first; the next default's rule has no row under two seconds; the no-reply failure and the 8 to 10 MB are step 0 of the next part. One question for the owner there, not blocking: is one more JIT part still wanted before the foreign-function interface (recommended: one more, then the FFI). Not verified there: the agent's Linux, sanitizer and seeded runs by hand (read, not repeated); the weekly script's new device path on a real run (first on 2026-12-21); what the main thread was doing in the failed test; the inlined sites' code from a running VM. Next is part 2, special sends: briefed in the same file ("Part 2: special sends", 2026-12-14, by the main session while the owner was away, from a reader's 275 facts in `~/kajo-scratch/inlining/v2/`), its defaults decided by a rule written before the agent started (`~/kajo-scratch/inlining/v2/rule.txt`, with its time and hash), and it is built (decision 117, below). It gives compiled code more inline forms (`size` and `at:put:` on an Array, `//` and `\\` on SmallIntegers) and makes a special send a real native send where the VM would send, with part 1b's inlining behind it; its step 0 counts the calls into the VM by special selector first, fixes the serving test's no-reply (the tests that hold the main thread run one at a time) and reads where the 8 to 10 MB go. The brief builds four choices of the main session that the owner may reverse: special sends before a wider leaf inliner; compile thread only, the Release module unchanged; the VM's fast path keeps every case it takes today; one part, one agent. Part 2 is built (`117-inlined-sends-part-2.md`, 2026-12-14 and 15, a build agent, verified by the main session with a reader, launches, a count, test runs, a disassembly diff and a reading of its own while the owner was away; the core tier `failed=0` on c355131, code 63a7ef5): compiled code answers `size` and `at:put:` on an Array and `//` and `\\` on small integers itself, on by default under the JIT (the kernel's tests take 4 percent less wall clock and 2 percent less CPU), and can make a special send as a native send, off by default. Not met there: the special sends stay off though they gain 10 to 13 percent of the kernel tests' wall clock, because `st-sends`, where none is made, ran 8 percent slower in every launch and the rule allows no cost; which instructions make it slower is not read (the main session's look: the worker itself runs 10 percent more instructions there with the special sends on and the compile thread only 6 ms more, so the cost is paid every loop, in the code's shape, and the row's shortness is not the reason); the rule ran three times (step 0's counter sat on a path the VM answers 60 million times a run and made every arm slower than the start; it is by hand now); everything off reads 1.0141 of the start on the development tests' CPU against a bound of 1.0150; one commit had failing tests; no test reaches the post-store half of the `at:put:` form, a stepped Process at a special send or a callee replaced while a worker is held inside a special site; half of the 8 to 10 MB with inlining on is not split; the default is on in the apps too and no app row was measured. Decided there by the main session, and the owner may reverse each: recorded as it read; next is a small step about `st-sends` alone (its hot function's disassembly with and without the special sends, then the special send's block made small, the shared send helper the first candidate), after which the same rule decides the special sends again; then the primitive helper's calls and closures made in the VM; then the foreign-function interface; a cost on a short row is read as once a launch or every loop before its cause is argued. Found and not fixed: `shell-report.py` counts an empty piece of a line as a row (7 `hog` rows for 6); `jit-default`'s new check counts each summary twice and asks for 2, so one summary of the two would pass it; `DevelopmentAnswersTests`' two main-thread tests are under no serialized parent. Not verified there: the agent's Linux, sanitizer, seeded and release runs by hand (read, not repeated); the forms in an app or over a long session. With the owner, not blocking and nothing built for it: the owner on 2026-12-14, "I think we should change the Release image term to Native image or something. I think the JIT would in most cards be the better default on the desktop" ("most cases*"); the main session answered that the two words name two things today (the image's lock, and code made ahead of time, which is already "native module") and recommended "sealed image" for the lock, "native" kept for ahead-of-time code and a shipped Mac app that chooses its engine (the JIT by default there would put the compiler and `allow-jit` into a shipped app, which `new-check` forbids today); the owner: "I'll think on this a bit more, carry on with the other stuff". That step is briefed in the same file ("Part 2b: the special send's block", 2026-12-15, by the main session while the owner was away), from launches of the main session's own after the record (`~/kajo-scratch/inlining/v2/part2b/look/`): `st-sends` at ten times its length reads 1.112 of the time and 1.089 of the worker's instructions with the special sends on, 17.7 instructions more an iteration with no special send made, and 0.997 and 1.000 with the forms alone, so the cost is paid every loop (decision 117's "at most a fifth is once a launch" is corrected there: about a third on the short row); a scratch lowering that marks the special send's blocks cold runs the same instructions, so it is not where the blocks lie; the suspect left is callee-saved registers saved in every hot function. Its defaults are decided by a rule written before the agent started (`~/kajo-scratch/inlining/v2/part2b/rule.txt`, with its time and hash), and it is built (decision 118, below). The brief builds three choices of the main session that the owner may reverse: the rule's gain clause takes a gain in the wall clock or in the CPU with no cost in the other (part 2's asked for the CPU; the main session had read part 2's run 3 when it wrote this, in which the special sends gain 6 percent of the wall clock and 1 of the CPU over the forms on the kernel's tests); inlining is turned on with the special sends if the rule names it; the primitive helper's calls and closures made in the VM wait for the part after. Part 2b is built (`118-inlined-sends-part-2b.md`, 2026-12-15, a build agent, verified by the main session with a reader, a build, launches, test runs, a disassembly diff and a reading of its own while the owner was away): the slowdown of `st-sends` is named in the generated code (register copies and a frame on the hot path, caused by the size of slow blocks nobody runs), a special send's slow block is one call of shared code, and by the rule written first the special sends and inlining are on by default under the JIT (the kernel's tests take 10 percent less wall clock and 5 percent less CPU than with the forms alone). Not met there: the core tier read `failed=1` on f38f265 (code 4ee44f0) and was not run again, the one failure `matrix-iphone` at its build, because Xcode updated itself from 27.2 to 27.3 at 02:38 that night and the new Xcode's device components are not installed (nothing was answered or installed; the iPhone matrix is not measured, and the part changes nothing an iPhone runs); the tier's `apps` and `new-check` ran on the new Xcode and passed, with nothing read for what it changes; the rule's block ran on the commit before the one that flips the defaults, where the rule asks for the final code commit (the main session's launches of the head's default agree); the default is on in the apps too and no app row was measured; one random suite is thin by its rate (the inlining suite with a replacing thread under `collectEveryAllocation`: 94 to 258 of its 300 seeds in six kept runs, not new with this part; a build agent's prompt names it); `k_special_send` pays a frame on every call; a site with an inlined callee keeps the whole send in the method (69 of 937 sites on the kernel's tests), not measured apart; four rows of the agent's own A/B are past its control by the letter, two of them rows of 44 and 127 ms (the tier's A/B is inside); step 0 found no cause for the two `session.open` no-replies of `DevelopmentAnswersTests` (a main thread held 70 s does not force them). Decided there by the main session, and the owner may reverse each: recorded with the tier as it read and the iPhone matrix not run alone afterwards; the default stays as the rule names it; next is the primitive helper's calls and the closures made in the VM, whose step 0 drives the thin suite, removes `k_special_send`'s frame if a bar says so and makes a gate run record Xcode's version at its start and its end; then the foreign-function interface. Not verified there: the agent's sanitizer, release, Linux and seeded runs by hand (read, not repeated); what Xcode 27.3 changes for the apps; the new default in an app or over a long session. Next is part 3, the VM's calls from compiled code: briefed in the same file ("Part 3: the VM's calls from compiled code", 2026-12-15, by the main session while the owner was away, from a reader's facts in `~/kajo-scratch/inlining/v3/facts.md` and a count of the main session's own on the head, `~/kajo-scratch/inlining/v3/look/`), its defaults decided by a rule written before the agent started (`~/kajo-scratch/inlining/v3/rule.txt`, with its time and hash), and it is built (decision 119, below). With everything on, compiled code still calls the VM 33.3 million times a run of the kernel's tests: 19.3 million through the primitive helper (`byteAt:` 5.7, `slotAt:` 4.6), 12.0 through VT_EXEC (`push_closure` 7.1, `class_of` 2.9, `push_new_array` 1.2), 1.9 through VT_SPECIAL. The part prices one call of each kind first, then gives a primitive method's activation its own code for the primitives that neither allocate nor store, reads a class in compiled code if the class table can be read safely, goes on in straight code after an instruction the VM ran, and compiles a method's blocks with it; its step 0 drives the thin random suite, makes a gate run say which Xcode it ran on, reads a store table of code made under the JIT's flags and looks at `k_special_send`'s frame. The brief builds four choices of the main session that the owner may reverse: primitives answered in the activation first and at an inlined site only if the price says so; allocation in compiled code (closures, 7.1 million) waits for the part after; blocks are compiled with their method by default if the rule passes it; the foreign-function interface is decided again after this part's numbers. Part 3 is built (`119-inlined-sends-part-3.md`, 2026-12-15, a build agent, verified by the main session with a reading of each form beside its primitive, a reader, a build, launches, test runs and a disassembly diff of its own while the owner was away): compiled code answers the seven commonest small primitives itself and reads an object's class itself, both on by default under the JIT by the rule written first (the kernel's tests take 7 percent less wall clock and 5 percent less CPU than with the switches off, the development tests 4 and 7), and the calls compiled code makes into the VM on the kernel's tests fall from 33.7 million to 16.4. Not met there: the core tier read `failed=1` on 2022328 (code 6885bbd) and was not run again, the one failure `matrix-iphone` at its build (Xcode 27.3's device components are still not installed); the rule ran twice and the defaults changed twice, because `just ios-check` asked for two `unsafe` markers after the first block; a method's blocks compiled with it are built and off, though they gain 1.3 to 2.1 percent more of the kernel tests' wall clock in both blocks (the rule prefers the fewest switches within its bound; the first block named them, the second did not); two tests are narrower than the brief's list and the agent did not say so (no class is removed between two `class_of` reads; the store table is made with none of this part's flags; the main session's reading); the random programs reach no primitive form and no `class_of`; no byte object is held relocating under a form; `k_special_send`'s frame, the forms at an inlined site and primitive 118 are not built, each by the brief's clause; the hot pc after a closure is made gains nothing measurable for 2 percent more compiled code; `kajo aot`'s objects are the start's only with the versions put back (the brief's bar was the main session's and asked for more beside a version change); one ceiling of step 1 does not reproduce; no app row and no device. Decided there by the main session, and the owner may reverse each: recorded with the tier as it read; the default is the second block's (the blocks off, read again after the next part); the hot pcs stay; next is allocation in compiled code (a closure, an Array, `basicNew`: 10.2 million of the 16.4 million calls left, about 5 to 6 percent of the kernel's tests at most by step 1's prices), whose step 0 makes the store table with every flag of the compile thread, tests `class_of` across a removed class, holds a byte object relocating under a form and prices the forms at an inlined site; the foreign-function interface follows that part, whatever it leaves. Two questions for the owner there, not blocking: should the blocks be on by default now (recommended: not yet), and should the foreign-function interface come before the allocation part (recommended: after it). Not verified there: the agent's sanitizer, release, Linux and seeded runs by hand (read, not repeated); the development tests by the main session's own launches; the new default in an app or over a long session. Next is part 4, allocation in compiled code: briefed in the same file ("Part 4: allocation in compiled code", 2026-12-15, by the main session while the owner was away, from a reader's facts in `~/kajo-scratch/inlining/v4/facts.md`), its defaults decided by a rule written before the agent started (`~/kajo-scratch/inlining/v4/rule.txt`, with its time and hash), and it is built (decision 120, below). Of the 16.4 million calls compiled code still makes into the VM a run of the kernel's tests, 10.5 million allocate: a closure 6.97 million, an Array 1.20, `basicNew:` 1.13, `basicNew` 0.88, `copyFrom:to:` 0.31. The part counts first (closures by home and copied values, Arrays by size, `basicNew` by the class's kind), then gives compiled code the VM's own bump (three tests on the worker's nursery words, the body, the entry's header and last its state word, with no call and no poll between), for an Array of nils, for a closure whose home needs no allocation and whose values need no barrier work, and for `basicNew` and `basicNew:` of the common class kinds; every other case stays the VM's call. Its step 0 carries part 3's leftovers (the store table with every flag and purposes for an allocation's stores, `class_of` across a removed class, a byte object relocating under a form, the forms at an inlined site priced). The brief builds four choices of the main session that the owner may reverse: a closure's fills are plain stores after a test of each value, where the VM makes a barrier store each; `basicNew` is in this part if its ceiling passes half a percent; part 3's blocks compiled with their method are an arm of this part's rule again, and a tie within 0.005 of the bound is decided by a second block pooled with the first; the foreign-function interface follows this part, whatever it leaves. Part 4 is built (`120-inlined-sends-part-4.md`, 2026-12-15 and 16, a build agent, verified by the main session with a reading, a build, suites, a disassembly diff and launches of its own while the owner was away; the core tier `failed=0` on 9b52647): compiled code makes most closures and new objects itself, on by default under the JIT. Not met there: the gain over what the part began from is small (the kernel's tests 1.7 percent less wall clock and 0.2 percent less CPU in the rule's blocks, 2.3 and 1.1 in the main session's three launches; the development tests 1.0 and 1.1); the first closure form ran a freed block method, found by the first tier run and fixed; the tier ran four times (that fault, the agent's expired login, a warning that only Xcode's optimizing build gives, then all gates passed); the default was named twice, and the clause that decided the second time had become looser by pooling launches (the main session's rule), so a method's blocks compiled with it are off though they are ahead by about 2 percent in every block of two parts; Array literals, byte classes and closures with a home still go to the VM, by the brief's clauses; `basicNew:` of a String is 6 to 7 percent slower in its micro kernel; several tests are narrower than the brief's list, each said. Decided there by the main session, and the owner may reverse each: the default is what the rule names; the blocks are turned on with the next change to the core, after one confirming block with a fixed bound, as a decision and not the rule's verdict; the JIT's series stops here and its next lever is read on a longer real program first; `basicNew`'s refusals through the form get their own test in the next core change; calling C functions through libffi is next. One question for the owner there, not blocking: should the JIT's series go on before the C calls (recommended: no). Not verified there: the agent's sanitizer, Linux and seeded runs by hand (read, not repeated); the development tests by the main session's own launches; the new default in an app or over a long session. Next is calling C, part 1, the call: briefed (`docs/modules/ffi-call.md`, `docs/adr/0017-calling-c.md`, 2026-12-16, by the main session while the owner was away, from a reader's facts in `~/kajo-scratch/ffi/part2/facts.md`) and it is built (decision 121, below). A Kajo program on the Mac or Linux calls a C function by a message to a method that holds the function's C name and a typed pattern; libffi is built from its source inside the package. The brief builds choices of the main session that the owner may reverse: the C code stays outside the VM's core and the host hands it over; a `kajo` that serves a development session calls no C unless it was started with `--foreign on`, because ADR 0011 promises that a client reaches no file outside the project directory; a C string that is not UTF-8 is repaired and not refused. Its step 0 turns on the blocks compiled with their method if one confirming block under fixed bounds reads yes (`~/kajo-scratch/ffi/call/rule-blocks.txt`) and gives `basicNew`'s refusals through the compiled form their test. Calling C, part 1 is built (`121-calling-c-part-1.md`, 2026-12-16, a build agent, sent back once by the main session with four faults and corrected by it in one more place, verified by the main session while the owner was away; the core tier `failed=0` in 12 140 s on cbb94b0): a Kajo program on the Mac or Linux calls C functions through methods written in Kajo only. Not met there: five faults passed two tiers that read no failure and were found by the main session's own programs and reading, each fixed with a test that fails before it; a call costs about 100 ns and byte arguments are copied one byte at a time; Kajo does not know which argument is a buffer's length, so a wrong length makes C read past the copy; one Process can free an `ExternalBytes` while another uses it, and an address derived from one outlives it; no test holds the state that makes the copy necessary; a termination inside the exit of `Mutex>>critical:` can leave the Mutex taken for good (older than the module); interpreted `st-closures` and `arith` read 1.026 and 1.015 in the follow-up's A/B and 1.001 and 1.000 in the final commit's, cause not established. Decided there by the main session, and the owner may reverse each: the fifth fault's fix is the main session's own (one guard and a kernel test; nobody else has read it); the blocks compiled with their method are on by default, by the confirming block; the next part is buffers, with the Mutex's exit as its first step, then big buffers passed with no copy, a declared and checked length, a mode that always copies and checks, and the call's price; errno and calls on other threads follow, then apps, then structures. The four questions for the owner of `docs/modules/ffi-call.md` stand, none blocking, each built as recommended (C code outside the core; `--foreign on` for a serving `kajo`; a C string that is not UTF-8 repaired; Homebrew's libraries not loadable from a hardened `kajo`). Not verified there: the agent's sanitizer, release and Linux runs by hand (read, not repeated); part 7's measurement; a binding in an app or over a long session. Next is calling C, part 2, buffers: briefed (`docs/modules/ffi-buffers.md`, 2026-12-16, by the main session while the owner was away, from a reader's facts in `~/kajo-scratch/ffi/buffers/facts.md`) and it is built (decision 122, below). Its first step is the exit of `Mutex>>critical:` and its like under a termination. Then a buffer of 32 KB or more goes to C with no copy, where the VM never moves it, and a smaller one with one fast copy; a binding can declare which argument is the length of which buffer, and a wrong length is refused before C is called; a checking mode always copies and looks for writes outside the buffer; `ExternalBytes` cannot be freed under a use; a call gets cheaper. The brief builds choices of the main session that the owner may reverse: nothing is pinned by the program (the owner asked whether C#'s pin would be better); a declared length is optional; a program that keeps part of a buffer by itself (the owner's question on C#'s Spans) waits for the part after. Calling C, part 2 is built (`122-calling-c-part-2.md`, 2026-12-17, a build agent, corrected by the main session in three commits and verified by it while the owner was away; the core tier read `failed=2` on 4282f01, both in tests the main session had added, and the two failed gates and `test-release` `failed=0` again on fa3645a, which changes those two tests only): big buffers reach C with no copy, a wrong length is refused before C is called, and a stopped Process finishes its cleanup. Not met there: five faults were in the hand-back, four of them in the new cleanup code, found by the main session's own programs and fixed by it (nobody else has read those fixes); the agent's last tier read `failed=2`, one an older stack overflow of the bootstrap compiler in debug builds (fixed), the other a heap abort of the Linux random shard that is not explained; two serving targets gave no reply to `protocol.describe` under the loaded sanitizer, cause not shown; a C call still holds up every other Process. Decided there by the main session, and the owner may reverse each: the brief's four questions as built (a termination waits for a begun exit within its bound; a large read-only buffer is copied; no warning for a missing length; the checking mode does not stop the program); the order of what follows, by the owner's word of 2026-12-17 ("The Go approach does sound good. Also I do like the structured concurrency approach."). Next is calling C, part 3, the VM does not wait for a C call: briefed (`docs/modules/ffi-leave-vm.md`, 2026-12-17, by the main session, from a reader's facts in `~/kajo-scratch/ffi/leave-vm/facts.md`) and it is built (decision 123, below). While a Process is in C its worker counts as stopped, so collections and stops go on without it, and a spare thread runs the ready Processes when no worker is left; the model comes before the code. It replaces the helper thread of `docs/modules/ffi.md`. The brief builds choices of the main session that the owner may reverse: `terminate` does not wait for C but answers false and the Process ends properly when C returns; a save waits for C; at most 8 spare threads; a buffer C holds cannot be exchanged with `become:`. Calling C, part 3 is built (`123-calling-c-part-3.md`, 2026-12-18 and 19, a build agent, sent back once by the main session with seven findings and verified by it again while the owner was away; the core tier `failed=0` on 76028e8, on the follow-up's fourth run): while a Process waits in C the rest of the VM runs on, collections and stops included, and a spare thread takes the ready work when no worker is left. Not met there: a C call costs about 28 ns more than before (111 against 84 ns by the agent's table, the bar 86), which the next part's first step is for; the first hand-back delivered no timer and no other outside signal while every worker was in C (found by the main session's own program after every gate had passed; fixed, with two smaller faults of the new watcher thread and a join at shutdown that had no bound); the follow-up's tier failed three times on tests before it passed; three test failures on the way are not explained (0 of 8 to 10 counted runs on each commit, one not counted); with all 8 spares in C, ready work waits for a call to return; one half of the watcher's fix (the orderings) is shown by no test. Decided there by the main session, and the owner may reverse each: the brief's four choices as built; a way out and back that takes no mutex is the next part's step 0, the model first, built only if it brings the call inside the bar; that step 0 also gives each random suite's helper tally a key of its own; a typed address as a binding's result waits for structures. One question for the owner there, not blocking: is 28 ns a call worth a change to how a stop counts its workers (recommended: try it with the model first and drop it if the model or the numbers say no). Not verified there: the agent's sanitizer, release, seeded and Linux runs by hand (read, not repeated); a spare in an app or on a device; a session of hours with calls. Next is calling C, part 4a, a call's price: briefed (`docs/modules/ffi-call-price.md`, 2026-12-19, by the main session while the owner was away) and it is built (decision 124, below). A call leaves the VM and comes back with no mutex when no stop is requested and no round is owed; the model comes before the code, and a rule written before the agent started (`~/kajo-scratch/ffi/price/rule.txt`, with its time and hash) may end the part at its bound with nothing built. The brief builds choices of the main session that the owner may reverse: the price is tried at all (decision 123's open question); the mutex way stays as a test switch only; no binding may mark itself short and skip going away. Calling C, part 4a is built (`124-calling-c-part-4a.md`, 2026-12-19, a build agent, verified by the main session with model runs, programs, a scratch build, a disassembly diff and price rows of its own while the owner was away; the core tier `failed=0` on c7f44fc, code a4aae04): a C call can leave the VM and come back with no lock, about 24 ns cheaper on one worker, and it is off by default. Not met there: a call is no cheaper by default (113 ns, 2 more than before); the rule's A/B clause read no on rows that follow where the code lies, and the rule had no placement control (the main session's fault); on its merits the lock-free way is slower when several workers call C at once (twice as slow on eight) and beside frequent stops; found there: C calls made from several workers at once do not scale in either way and did not in part 3 (eight workers take three times what one worker needs for the same number of calls), cause not shown, the main session's guess (a shared counter) refuted by a scratch build; on the lock-free way the watcher looks 6 to 19 times more often beside stops, cause read and not shown; several tests stop short, each said. Decided there by the main session, and the owner may reverse each: recorded as it read and the lock-free way stays in the tree, off; the next part's step 0 finds what parallel callers contend on and fixes it, and the lock-free way is decided again after that under a rule with a placement control and parallel rows, and taken out if it still does not win; the test knob `KAJO_AWAY_MUTEX` stays in product code until then. Decision 123's question is answered by that measurement (not worth turning on today). Not verified there: the agent's sanitizer, release, seeded and Linux runs by hand (read, not repeated); the new tests line by line; what parallel callers contend on. Next is calling C, part 4b, calls from several workers at once: briefed (`docs/modules/ffi-parallel-calls.md`, 2026-12-19, by the main session while the owner was away) and it is built (decision 125, below). It finds what parallel callers contend on and removes it, and then a rule written before the agent started (`~/kajo-scratch/ffi/parallel/rule.txt`, with its time and hash) decides whether part 4a's lock-free way becomes the default or is taken out of the tree. The brief builds choices of the main session that the owner may reverse: a lock-free way that does not win is taken out; the bar is for calls with no buffer; no time bound on parallel calls goes into a gate. Calling C, part 4b is built (`125-calling-c-part-4b.md`, 2026-12-19, a build agent, verified by the main session with rows, a control, programs, a new program and a disassembly diff of its own while the owner was away; the core tier `failed=0` on ba556bf, code 6aa3361): what parallel callers fought over is found and fixed, and one C call costs 70 ns where it cost 114. Not met there: the lock-free way of part 4a is out of the tree, removed by the rule's clause on a stop's time to safepoint, and the main session's control afterwards shows the clause compared with the wrong arm (eight plain loops that call nothing cost a stop more than the lock-free way did; the mutex way looked cheap because its callers stand in a queue), the main session's fault; so the kept code still lets one caller through at a time (eight callers' four million calls take about 800 ms, where the lock-free way with the fix took 37); a second clause of the rule could not be read (a negative difference); two rows read worse than the start (zero8 with the verifiers off, the watcher's looks beside stops); `st-closures` reads 1.021 to 1.025 at one worker following the head's code, cause not established; the new stop test costs 75 s in each plain test gate. Decided there by the main session, and the owner may reverse each: the fix is recorded as it read; the lock-free way comes back as the default in a follow-up of this part, with the run slots' count kept by each runner's own word, under a rule written before its agent starts and after these numbers, which is said there as a reversal of the first rule's verdict; part 4c (a view of a part of a buffer, errno, calls on the main thread) follows it, then apps, then structures. One question for the owner there, not blocking: should the lock-free way come back (decided yes; it costs a second protocol to keep proved, and beside frequent stops a Process that shares the workers with busy callers runs slower). Not verified there: the agent's sanitizer, release, seeded and Linux runs by hand (read, not repeated); the new tests line by line; the lock-free way under the hot JIT in the main session's clone; a device or an app. The follow-up is briefed in the same file ("The follow-up: the lock-free way back, as the default", 2026-12-19, by the main session while the owner was away) and it is built (decision 126, below): the lock-free way and the run slots' count by each runner's own word are restored as at f0433ca and made the default, and a rule written before the agent started and after part 4b's numbers were read (`~/kajo-scratch/ffi/parallel/followup/rule.txt`, with its time and hash) decides; its clause on a stop's time to safepoint compares with eight plain loops that make no call, and if it reads no the tree goes back with no third decision. The brief builds choices of the main session that the owner may reverse: `KAJO_AWAY_MUTEX` stays in product code as a measurement knob; a rule that reads no by a small margin still takes the restore out. The follow-up is built (`126-calling-c-part-4b-follow-up.md`, 2026-12-20, a build agent, verified by the main session with rows, a pause control, programs, a new program, model runs and disassembly diffs of its own while the owner was away): the lock-free way is back and is the default, by the corrected rule, every clause of which read yes; eight workers' four million C calls take 37 ms where they took 800, and one call 55 ns where it took 73. Not met there: the core tier read `failed=2` on 19b7b04 (code 60bf5a5) and was not run again, both failures on tests that are not the follow-up's (`ForeignAwayFollowupTests.aDelayFiresWhileEveryRunnerIsInC(2, broken)` under the loaded sanitizer and `SafepointTests.operationsWhileOtherWorkersRun` in the release build; 0 of 10 and 0 of 53 counted runs on each commit, each one's shape forced on the start as on the head; a build agent's prompt names both); beside frequent stops a Process that shares the workers with busy callers runs slower the lock-free way (`rebind8`'s rounds 1261 ms against 1137, and 7320 against 4562 with every verifier); a stop with one call held costs 0.13 µs more in both ways; the watcher looks more often outside stops; the brief's "seven to ten times as often" was a wrong comparison of the main session's; `st-closures` reads 2 percent faster following the head's code, cause not established. Decided there by the main session, and the owner may reverse each: recorded with the tier as it read; the lock-free way is the default and the mutex way stays as a switch and as `KAJO_AWAY_MUTEX=1`; the two failed tests get their order as step 0 of part 4c; the watcher outside stops is left as it is; part 4c (a view of a part of a buffer, errno, calls on the main thread) is next, then apps, then structures. One question for the owner there, not blocking: should the lock-free way be the default (decided yes; it costs a second protocol to keep proved, and the `rebind8` rows). The owner on 2026-12-20, told that the locked way is the lock-free way's fallback: "Nah, keep it" (appended there; read as yes, and `KAJO_AWAY_MUTEX` stays). Not verified there: the agent's sanitizer, release, seeded and Linux runs by hand (read, not repeated); the later form of `ForeignParallelTests` line by line; the agent's padded A/B; a device or an app. Next is calling C, part 4c, a view of a part of a buffer and errno: briefed (`docs/modules/ffi-views-errno.md`, 2026-12-20, by the main session while the owner was away, from a reader's 160 facts in `~/kajo-scratch/ffi/part4c/facts.md`) and it is built (decision 127, below). It first gives the two thin tests their order; then the buffer code gets an offset (it has none, whatever `docs/modules/ffi-buffers.md` said), a `ByteSpan` names a part of a ByteArray, a String or an `ExternalBytes` and is accepted where the buffer is, and a binding marked `<errno>` keeps the C library's error number of its own call for `Foreign errno`, read in C right after the function returns. A rule written before the agent started says what the part may cost (`~/kajo-scratch/ffi/part4c/rule.txt`, with its time and hash): a plain call costs what it cost. The brief builds choices of the main session that the owner may reverse: calls on the main thread are a part of their own after it (part 4d), because the hop the view wrappers use moves the Process itself to the main worker and no host has both C and a main run loop; the names `ByteSpan`, `<errno>` and `Foreign errno`; errno is set to 0 before the function; the number is kept for the Process and is not saved with an image. Part 4c is built (`127-calling-c-part-4c.md`, 2026-12-20, a build agent, verified by the main session with a code read, four programs of its own, both compilers, rows, its older programs and a disassembly diff while the owner was away; the core tier `failed=0` on bfa54c8): a C function can be given a part of a buffer (`ByteSpan`) and can write only that part, and a binding marked `<errno>` keeps the C library's error number of its own call for `Foreign errno`. Not met there: a plain C call under the hot JIT is about 4 percent dearer (2 ns of 48), in the agent's rows and in the main session's in two build layouts, cause not established; calls that pass a buffer do not speed up with more workers (eight callers take what they would one after another; older, since part 2, and never timed before) and calls that pass a span get three times slower than that (a lock taken twice a call), found by the main session's program; a call with two small buffers reads 2 to 3 ns dearer; the random programs call C with no span; three tests are narrower than the brief's words; the agent's first tier failed on its own test count. Decided there by the main session, and the owner may reverse each: recorded with the hot row not met and both features kept; a follow-up of this part, which takes the shared writes and the lock off a buffer call's path and finds the hot JIT's 2 ns by leaving suspects out, comes before part 4d (calls on the main thread); the brief's open questions as built (the names `ByteSpan`, `<errno>` and `Foreign errno`; errno set to 0 before the function; the number kept for the Process and not saved with an image). The follow-up is briefed in the same file ("The follow-up: buffer calls from several workers, and the hot JIT's 2 ns", 2026-12-20, by the main session while the owner was away) and it is built (decision 128, below): part 1 measures only (arms that leave one suspect out, then all out and each put back), then the buffer counters move to each worker's own line and a span's root is kept in pending slots the worker owns, with no lock; a rule written before the agent started decides what it may cost (`~/kajo-scratch/ffi/part4c/followup/rule.txt`, with its time and hash). The follow-up is built (`128-calling-c-part-4c-follow-up.md`, 2026-12-20 and 21, a build agent, verified by the main session with a code read, a program of its own, rows, a pause control and a disassembly diff while the owner was away): calls that pass a buffer or a span now run side by side on several workers (eight workers' buffer calls take 25 ms where they took 242, span calls 30 ms where they took 1011). Not met there: the core tier read `failed=1` on c09d95f (code cf01729) and was not run again, the one failure a held-call test that is older than the follow-up (`ForeignAwayTests.aStopDuringAHeldCallReturnsAtOnce`: the hold never seen in 120 s, three times in three modules, cause not known); the weekly run of 2026-12-21 on the same commit read `failed=3`, on the two relocation kernel tests (one selecting cycle where two are asserted; in the weekly's layout, where the test's threads outrank the load loops, every weekly run of seven read the minimum of two and the first, on 2026-11-08, failed the same way; two counts on both commits failed 0 of 10 each and did not reach that layout, so the follow-up is not shown to have caused it and is not excluded) and on one broken case of the Delay test under the sanitizer; one clause of the rule read no for want of a third arm (the main session's fault) and one by 0.02 ns; under the hot JIT 0.6 ns of the 2 are still there, inside the rule's floor; a forward during a span's call is read, not tested; the weekly run now takes 6 h 21 min, its test gates half again as long as a week before. Decided there by the main session, and the owner may reverse each: recorded and pushed with the tier as it read; the relocation kernel tests (the kernel runs until two selecting cycles were counted) and the held-call test's failure line (a count of the hold's entries and of the releases) are step 0 of the next module that owes a Swift tier, and a weekly failure on them is thin until then; the weekly gates' growth is read by part in that step 0; nothing more is done about the 0.6 ns. The owner on 2026-12-21, asked how a restarted image can handle native memory and given two ways on: "Approach 1. sounds good, no 2." (recorded there): a class can register to be told after a restart, so that it reopens or allocates again what it needs; nothing of C memory is saved and a stale address stays a `ForeignError`; nothing is built or briefed for it yet, and it comes as a small kernel module (the resume list) before part 4d (calls on the main thread), then apps, then structures. Not verified there: the agent's sanitizer, seeded, release and Linux runs by hand (read, not repeated); the new Swift tests line by line; why the relocation tests read one cycle in the weekly run; why the held call was not held. The three thin tests were made a module of their own the same day and it is built (`129-thin-tests-1221.md`, 2026-12-21, a build agent, verified by the main session with a run of its own while the owner was away; test code only): the relocation kernel tests run the kernel in rounds until two cycles selected blocks, the Delay test puts every runner into C before its Delay falls due, and a held call that is not held says how many holds were entered and what ended them. Not met there: the Swift tier read `failed=1` on 99f9cc86 (code aa9bb56a) and was not run again, on two tests the module did not change (`ForeignAwayFollowupTests.aCallThatGoesAwayWhileTheWatcherDecidesToSleepIsSeen`, which fails 2 to 3 runs of 10 beside twelve loops on either commit and which no record had named, and `TargetWaitTests.workAfterIdlingGetsItsTurns`, 0 of 20 counted); why the held call was not held is still not known; the relocation tests' fix is shown under a slowed marker and not in the weekly run's layout, which a session cannot make (the weekly run of 2026-12-28 is its first reading); the weekly run's sanitizer gates are as long as they were (the suites that share the tests' C globals run one at a time and take 85 to 88 minutes there, `ForeignAwayEndTests` alone 45 to 49). Decided there by the main session, and the owner may reverse each: recorded and pushed with the tier as it read; the two tests the tier failed and a reading of what the serialized suite's sanitizer time is made of are a follow-up of the module, briefed the same day in `docs/modules/thin-tests-1221.md` and with the same build agent; nothing is cut from a gate without the owner. One question for the owner there, not blocking: should a tier's sanitizer gate run the seven new random suites and `ExitTerminationTests` at a smaller size, whole in the weekly run (recommended: not yet; their own body times are printed first). Not verified there: the agent's sanitizer and Linux runs by hand (read, not repeated); the relocation tests in the weekly run's layout. The follow-up is built (`130-thin-tests-1221-follow-up.md`, 2026-12-21, the same build agent, verified by the main session with a run of its own while the owner was away; test code only; the Swift tier `failed=0` on 20fd9698, the commit after it the doc): the watcher's window test and the target-wait test make the order they assert, and every long test of the suites in question prints its own time. Not met there: neither failure was reproduced as itself, each fix is shown by a switch by hand that gives the tier's own failure line (the target-wait test's switch fails the old test about one run in two); the watcher's test is fixed for a time slice that ends and for no other way its Process can need the scheduler lock; decision 129 and the two sentences above were wrong about the time: `ForeignAwayEndTests`' 45 to 49 minutes are the suite's reported span, its bodies add to 96 to 200 s, and what makes the compiler shard under the sanitizer as long as it is, is `ExitTerminationTests`, whose 23 cases run one at a time for no written reason and take 57 to 64 minutes there; nothing is shorter yet. Decided there by the main session, and the owner may reverse each: nothing is cut; that suite is tried unserialized, which loses no test, as step 0 of the resume list under a clause written in its brief; the resume list is next, briefed (`docs/modules/resume-list.md`, 2026-12-21, from a reader's 93 facts) and with a build agent, building the recommended answer to a question the owner had not yet answered (other Processes are not held back until the restart hooks have run; a Process that must wait for them waits on a named wait). One question for the owner there, not blocking, which replaces the one above: if that suite cannot run its cases side by side, should a tier's sanitizer gate run it smaller, whole in the plain gates and in the weekly run (recommended: yes then, about 20 to 40 minutes off each tier). Not verified there: that the tier's two failures had these causes; why the suite was made serialized; the agent's sanitizer run and its 20 loaded runs (read, not repeated). The owner on 2026-12-21, to that question: "yes to smaller suite" (appended to decision 130; read as yes under the question's condition). The resume list is built (`131-resume-list.md`, 2026-12-22, a build agent, verified by the main session with a reading, both tiers' logs and programs of its own while the owner was away; kernel and test code only; the Swift tier `failed=0` and the Smalltalk tier `failed=0` on a644ecc6): a class joins a list and is told after each restart of its image, each hook guarded, and a class that owns C memory allocates again there. Not met there: a restarted image run by `kajo run` that calls C does not exit, found by the main session's own program after both tiers had passed and older than the module (since decision 121; the work inside the image is right; an app or a serving target does not end that way and is not touched); a resume is not counted when its Process is terminated inside a hook, and waiters then wait for good; the side-by-side trial of the termination suite was taken back by its clause (the calling-C suites, which must run one at a time, became the long chain), so the smaller suite was built by the owner's answer, and it takes about 10 minutes off a tier, not the 20 to 40 the main session had told the owner; the trial's run was not clean (the agent edited kernel files under it); an image saved at a poll tells nobody; the kernel's four may be taken off the list. Decided there by the main session, and the owner may reverse each: recorded as it reads; the names as built; a follow-up of the module comes before part 4d, briefed at the end of `docs/modules/resume-list.md` and with a build agent (a restarted `kajo run` that called C ends, a forcing test first; the count and the wake in an `ensure:`; under a clause the calling-C suites in a test shard of their own, which loses no test). One question for the owner there, not blocking, still open from the brief: should other saved Processes be held back until the restart hooks have run (built and recommended: no; a Process that must wait says so with `Smalltalk waitUntilResumed:`). Not verified there: the list in an app or on a device; the full size of the termination suite under the sanitizer after the change (the weekly run of 2026-12-28 is its first run); the agent's sanitizer runs by hand and its broken variants but one (read, not repeated); the cause of the run that does not exit, by a variant. The resume list's follow-up is built (`132-resume-list-follow-up.md`, 2026-12-22, a build agent, verified by the main session with a reading, programs of its own and a disassembly diff of its own while the owner was away): a saved image started again from the command line that calls C now exits when its work is done, and a restart is counted even when a hook terminates the Process that runs the hooks. Not met there: the core tier read `failed=1` on 3fb2be76 and was not run again, the one failure a tools test that makes no VM and that the change cannot reach (`ProjectDirectoryTests.eachTargetWritesOnlyIntoItsOwnDirectory`, named thin in decisions 56 and 83, cause not established; a build agent's prompt names it); the trial that gave the calling-C tests a test group of their own saved 495 s where its clause asked 600 and was taken back, so a module check is as long as it was (the main session's premise, that half of that suite's time was waiting, was wrong); the trial's run failed one test on a table row the agent had not written (fixed before the tier); a closed shell's report still counts one pending root for each C binding it resolved, a number nothing decides on. Decided there by the main session, and the owner may reverse each: recorded with the tier as it read; the calling-C suites stay where they are and no other lever on check time is tried now; the tools test gets a forcing reading as step 0 of the next module that owes a Swift tier; next is part 4d, calls on the main thread, which needs a facts reader and a brief first. Not verified there: why the tools test lost its event; the trial's run with the row fixed; a restarted run that called C on Linux; the agent's by-hand gates (read, not repeated). Part 4d, calls on the main thread, is briefed (`docs/modules/ffi-main-thread.md`, 2026-12-22, by the main session while the owner was away, from a reader's 158 facts in `~/kajo-scratch/ffi/part4d/facts.md`) and with a build agent. A binding marked `<mainThread>` is called on the thread that runs the main worker, wherever its sender ran, and the sender goes back to where it was afterwards (the brief as first written; the owner's answer during the build changed this, below). The facts showed that a C call made on the main worker is untested and unbounded today (nothing replaces the main worker, nothing ends its turn after a long call, a close does not handle it), so the part first tests the main worker in C and fixes what the tests find. They also showed that the sentence "no host has both C and a main run loop" was wrong for the tests. The brief builds choices of the main session that the owner may reverse: the Process goes back after such a call (a view call leaves it on the main worker; reversed by the owner, below); the name `<mainThread>`; `kajo run` and `kajo test` turn no main worker and refuse such a binding; no third kind of call that is never made on the main worker (the program forks what may take long); a call that would run on a thread that is not the process's main thread is refused. A rule written before the agent started says what the part may cost (`~/kajo-scratch/ffi/part4d/rule.txt`, with its time and hash). Part 4d is built (`133-calling-c-part-4d.md`, 2026-12-22, a build agent, verified by the main session with a reading, a program of its own against a serving `kajo`, the model, instruction counts and a disassembly diff of its own while the owner was away), and by the owner's answer during the build it is not what the sentences above describe: asked "why the marker, is it a common pattern? Can't the app just do the call in code meant for the main thread?" and shown three strengths of the pattern, the owner chose "Yes, go with the check-only marker and the helper" (recorded there). So a binding marked `<mainThread>` only checks: called off the main thread it is a clear error before C is touched, which names the helper; `ProcessorScheduler onMainDo: [...]` runs a block on the main thread and puts the Process back afterwards, whichever way the block ends; on the command line (`kajo run`, `kajo test`), where nobody runs a main thread, both are an error at once. Before that the part tested C calls made on the main thread and fixed three faults there (a close from another thread crashed, a run of short calls held the main thread 84 ms where 1 ms was its budget, a serving `kajo` could not be stopped while its main thread sat in C), and it found the cause of the tools test that had failed three modules (the test's own fake server). Not met there: the core tier read `failed=2` on 2b1d27c3 and was not run again, both failures on tests the part did not write (`ForeignFastWayTests.readingsOfCallsBackToBackAreWhole`, a count over two seconds that fails 1 run in 10 beside load on either commit; `TypeCheckerTests.aTargetWithoutTheCheckerRefusesTheRequest`, no reply to `protocol.describe` under the loaded sanitizer, 0 of 3 alone; a build agent's prompt names both); the cost rule's deciding clause is past its letter on one row under the hot JIT, inside its control's spread, because the rule gave hot instruction counts no spread (the main session's fault), accepted; a save made inside the helper's block is not tested; the model's new configuration shows one rule and is blind to five others the main session turned off; several tests are narrower than the brief's list, each said. Found by the main session's program, older than the part and not fixed: beside a Process that loops over short C calls, everything else that needs the same worker waits about 0.15 s a step (twenty 10 ms Delays take 6.3 s beside two such Processes in a serving `kajo`, 0.22 s with eight workers), because a time slice is checked every 1024 polls and each poll there costs a whole C call (read by arithmetic, not forced); and an image saved from inside a serving `kajo` answers no `session.open` when it is served again (cause not established). Decided there by the main session, and the owner may reverse each: recorded with the tier as it read; the helper's name stays and an Error in its block is handled after the Process is back off the main thread; step 0 of the next core module checks the slice after a C call on every worker under a cost rule, makes the readings test wait for its readings, and reads the served saved image to its cause; next is apps (an app calls C), which needs a facts reader and a brief. Questions for the owner there, none blocking: the names `<mainThread>` and `onMainDo:`; whether the command line should run a main thread one day; whether an Error inside the helper's block should be handled on the main thread. Not verified there: the two older findings' causes; a termination at every poll of the helper; the part's Swift tests on Linux; an app or a device; the agent's by-hand gates and cost rows (read, not repeated). Part 4e, a loop of short C calls gives way, is briefed (`docs/modules/ffi-call-slices.md`, 2026-12-22, by the main session while the owner was away) and it is built (decision 134, below): it first clears five small things part 4d left (the readings test, the served saved image read to its cause, a save inside the helper's block as a test, a termination at every poll of the helper, a bound for the shutdown's wait for the main worker), then forces the reading of the slice fault, bounds three candidates with cheating builds (the watcher gives a runner for work that has waited a slice; the watcher ends the slice at the worker's way back; each call charges the poll countdown) and builds the one a rule written first names (`~/kajo-scratch/ffi/part4e/rule.txt`). The brief builds choices of the main session that the owner may reverse: this part comes before apps call C; a looping caller gives up its worker to waiting work at its slice's end, where today it keeps it; if two candidates pass, the one that changes no protocol is built unless it gains less than half. Part 4e is built (`134-calling-c-part-4e.md`, 2026-12-22 and 23, a build agent, verified by the main session with a reading, rows of its own on fresh builds, the model, an instruction count and a disassembly diff while the owner was away): work that is ready no longer waits behind a Process that loops over short C calls. A helper thread that already watched such calls now gives the waiting work a thread of its own after about one time slice; twenty 10 ms Delays beside one and two looping callers take 0.22 to 0.25 s where they took 3.2 and 6.3 s, and the loopers keep their call rate. An image saved inside a serving `kajo` serves again. Not met there: the core tier read `failed=1` on 53f8c7fd and was not run again whole, the one failure the part's own test of the old behaviour, which cannot show it beside load and is run by hand now (the failed gate passed alone on 60391fb1); the fix lasts while spare threads last, and there are 8: beside ten looping callers the same Delays take 1.2 s and beside sixteen 3.1 s (the main session's row; the agent's rows stopped at eight); the rule was built twice, and the form kept can start a spare thread for work that waited in pieces; the new tests allow a quarter of the wake-ups to be slow; two new test switches moved fields of the calling-C state by 8 bytes (40 functions differ by an offset, a call's instructions do not); a resumed image does not end the request Processes it was saved with (read, not tested); the brief's numbers were wrong (a budget check comes every 54 ms, not 0.15 s) and so was its choice: the looper does not give up its worker, the waiting work gets another thread. Decided there by the main session, and the owner may reverse each: recorded with the tier as it read; the rule stays as built; the cap of 8 spare threads stays, and ending a looper's slice at its way back from C when the spares are used up is the next lever, not built now; step 0 of the next core module puts the calling-C test switches where a new one moves nothing and ends a resumed image's old request Processes; next is apps calling C, whose brief waits for the owner's three answers below. Not verified there: a device or an app; Linux under the sanitizer; the new save and termination tests line by line; the agent's by-hand gates and rule rows (read, not repeated). By the owner's word of 2026-12-22 ("Opus 5.6 came out, use it for the next build subagents"; "If the app needs a restart when you try a new subagent, stop and wait so I can run the update") the next build agent's model is read from its log at its start, and one that is not Opus 5.6 is stopped at once and the owner told. The facts for apps calling C are read (`~/kajo-scratch/ffi/apps/facts.md`, 166 facts at 8b251f72) and its brief is not written, because the facts show three questions that are the owner's, asked on 2026-12-22 and not answered yet: may an app's Debug build look any C function up by name, as the command line does, with only the Release build held to a list fixed when it is built (recommended: yes); a Debug app serves a development session from its launch and ADR 0017 lets a serving target call C only when it was asked to, so is a setting in the app's project the way an app asks (recommended: yes, off by default); and Mac apps first with the iPhone as a part of its own, since no C of the package has ever been built for iOS and no C call has been made on a device (recommended: yes). The facts also show that the kernel's own tests hold bindings that cannot resolve on purpose, which a list fixed at build time would have to leave out, and that the library lookup has no iOS form. The brief is written since (`docs/modules/ffi-apps.md`, 2026-12-23, by the main session while the owner was away), in four parts of which only the first is briefed to be built: part 1 is six trials in scratch copies that change nothing of the product (C and assembly in the prebuilt frameworks, a generated Mac app that calls C, what it weighs, a table of C symbols written with no C compiler, what such a table would hold, the iPhone), under a rule written first (`~/kajo-scratch/ffi/apps/rule.txt`), and is with a build agent; parts 2 to 4 (a Mac app's Debug build, a Release app's table, the iPhone) wait for the three answers and are not built, because the first question would change a decision the owner agreed to on 2026-12-10 (an app calls only its build's table, "for Debug and Release apps alike") and the second is about what a client of a development session can reach. The owner on 2026-12-23: "I updated the app and all the devices as well. Agree to your recommendations" (appended to `docs/modules/ffi-apps.md`): a Debug app may look any C function up by name and only the Release build is held to its build's table, which changes decision 4 of the design the owner agreed to on 2026-12-10; a Debug app says it may call C by a setting in its project, off by default, and with it off the app links no libffi; Mac apps first, the iPhone a part of its own. Parts 2 to 4 are each briefed after part 1's results. The first launch of part 1's agent, on 2026-12-23, got Opus 5.5 and was stopped in its first minute with nothing committed; it is started again after the owner's update of the app. The mini runs macOS 27.3.1 since that update (27.2 before), with Xcode 27.3 and Swift 6.4.2 as before, and the devices were updated too: the first gate and device runs after it are read with that in mind. Part 1, the six trials, is done (`135-calling-c-part-5-part-1.md`, 2026-12-23, a build agent, verified by the main session with a link and two launches of its own while the owner was at work; nothing of the product changed): an app can carry the C engine and call C. Not met there: the first attempt at the prebuilt frameworks read NO, because no client could import the engine's framework, and one changed line (`internal import CFFI`) fixed it; the tool that writes object files cannot write a request to link a library, so the trial edits the written bytes; a link does not check which library a function comes from; on the iPhone the zlib binding as documented asks for the Linux library name and fails, and the same function by its path works; a Release app still calls no C (part 3); the agent could not run the Linux gate (the main session's prompt forbade Docker; the main session ran its pieces); the main session began its check on a "completed" notice before the agent had handed back; the first-frame numbers are three launches an arm beside a busy system. What worked: a generated Mac Debug app called `getpid` and zlib's `crc32` by name with no change to the VM; the engine adds 53 712 bytes to a Mac Debug app and 70 176 to Release and nothing when the project setting is off; a table of C functions written with no C compiler survives the linker's dead stripping on the Mac and iOS; the iPhone 13 Pro made a C call with no prompt. Decided there by the main session, and the owner may reverse each: part 2 (a generated app's Mac Debug build calls C) is briefed from these results, with the project setting also the way a Debug app says it may call C while it serves; an iOS form of the library pragma belongs to part 4; how a Release link gets its libraries and what becomes of the two test bindings that cannot link are decided in part 3's brief. Not verified there: anything on the phone by the main session; the agent's builds (read, not repeated); a Release app with a table; a hardened signature; whether the App Store takes an app with libffi in it. The owner on 2026-12-23, asked "Are there updates to Swift?" and told that 6.4.4 is out while the repository builds with 6.4.2 and Xcode 27.3 ships 6.4.4: "Yeah, update Swift after" (recorded in decision 135); that module is built (`136-swift-644.md`, 2026-12-23, a build agent, verified by the main session): the repository builds with Swift 6.4.4, no source file changed and no kernel is slower. Not met there: the core tier read `failed=1` on d3cceb52 and was not run again, the one failure `DevelopmentAnswersTests.aSavedImageKeepsItsStops` (no reply to `session.open`; the same under 6.4.2, 0 of 23 counted on each compiler; a build agent's prompt names it), whose line now shows the protocol Process waiting at the first `critical:` of a new Mutex; the debug build with tests prints 14 warnings in test files under either compiler. Next, by the owner's words of 2026-12-23 ("Yes to all four", "Cool, proceed when the agent is done"): the process change (`docs/modules/process-2.md`: a short AGENTS.md, what a change needs by its kind, a fast gate with a nightly run, expected results flagged), then part 2 of apps calling C. The brief builds choices of the main session that the owner may reverse: four slots a worker; the root in pending slots and not in a new word of the worker (no reader of roots is added); the hunt for the hot JIT's 2 ns ends after six arms. Recorded with it, the owner's answer of 2026-12-20 to decision 126 (appended there): asked whether both ways out of the VM are needed, and told that the locked way is the lock-free way's fallback, "Nah, keep it. I was just wondering if there's two different solutions hanging around for no reason . but since they work together the env can stay"; read as: `KAJO_AWAY_MUTEX` stays and the lock-free way stays the default. Not verified there: the agent's sanitizer, release, seeded and Linux runs by hand (read, not repeated); the new Swift tests line by line; a device or an app. With the owner, none blocking: the proposal for task groups (`docs/modules/task-groups.md`, structured concurrency; nothing is built before the owner has read it), with three questions: what becomes of plain `fork` (recommended: it stays), what a released app does when a task hits a bug (recommended: that task ends, the error is logged, the rest lives), and the names; and whether the AppKit and UIKit wrappers move onto C bindings later (recommended: keep the Swift host, add an Objective-C layer for what it does not wrap, after apps can call C). Not verified there: the agent's sanitizer, release and Linux runs by hand (read, not repeated); a binding in a long session. The set-up brief built
three choices of the main session that the owner may reverse: the
set-up is made cheap and stays before the first frame; part A's rule
decides again, changed only in its typing instrument; the default
turns on without asking again if the rule reads yes (it read no). The
save-path brief built
five: the image gives a name only, no sub-folders; the command-line
`kajo` has a default folder (`~/Library/Application Support/kajo-cli/Images`
on the Mac, a name of its own since the Mac's file system ignores case and
`kajo` would be the Kajo app's folder, the XDG data directory on Linux) and `--saves <dir>` names
another; a release image may save a name into its app's folder; the
Kajo app saves under `Application Support/Kajo` and a generated app
under its bundle identifier; saved images are not listed, pruned or
limited by the host. With it: a weekly scheduled
trial of a newer Cranelift in a scratch clone (its first run, on
2026-12-11 at 03:13, has waited since its fifth second for the owner to
answer a request of the app in its own session; the main session
answered nothing and no trial was made), and the foreign-function
interface's
design draft (`docs/modules/ffi.md`; the owner agreed to its decisions 1
to 5, deferred packages whole and prefers libffi unless the experiment's
data argues otherwise; the experiment is written and not run). For the
owner there, none blocking: the draft itself, to read when there is
time. Its experiment's Mac part is run (`101-ffi-experiment.md`,
2026-12-10, the main session): libffi from source gets all ten test
functions right at about 11 to 13 ns a call and 33 000 bytes; by the
letter of the rule written first it is not chosen, because its overhead
on one of the two timed functions is 2 ns more than a Kajo primitive
send (9.9 ns); an own arm64 trampoline costs 3 to 4 ns with arguments
placed at run time and has none of libffi's structure, variadic or
other-CPU code. Its one question, which way a call is made, was
answered on 2026-12-11 (appended there and in decision 104): "libffi",
after "Is that 2 ns really significant?"; a call into C goes through
libffi built from source, and nothing is built yet. Not run there: the iPhone, libffi through the
package's own build, Linux, the stub from Cranelift. Decision 96's three
questions for the owner, none blocking: which row stands for real code
for a tier that pays back only on long runs (recommended: a replayed
development session of a minute or more); is the tier worth the parts
after the machinery (recommended: decide on that row, kept code first);
does less waiting count as a gain when it costs more CPU (recommended:
both for a default, wall clock alone for an option). The brief's five
questions build the recommended option and the owner may reverse each:
cranelift-jit as a dependency of the lowering; one lowering library;
the tier off by default until its part 4's rule reads the test rows;
the hardened `kajo`'s entitlement not in the module (signing is the
owner's); the compile thread at utility QoS. The main session's look before the brief:
three of the kernel's tests sleep 2 s each, so on the work itself the
product's configuration is 10 percent faster than interpreted and every
method compiled 35 percent (decision 91's 4.7 and 15.8 were over the
whole run; corrected there); the product's configuration enters native
code 16.7 million times a run, where every method compiled enters 4045
times. The brief's three questions are built as recommended and the
owner may reverse each: 2 percent of text is the most a lever may add
and still become the default without asking; a wider subset may ship as
an option no default chooses until the owner decides; the kernel's
tests (mostly the Smalltalk compiler at work) with the tools' tests are
the stand-in for real code. Not verified: why a load and a compare in
`nativeContinue` cost `st-closures` a quarter of its cycles; whether a
prompt stands on the mini's screen from part 1's lldb launches; why the two tests failed in decision 89's tier run
(both are fixed by a reading that a forcing test then showed); the
broken native-loop test waits 2 s under a 60 s slice.
Its model is written and run by the
main session (`docs/models/native-tier.md`,
`models/Sources/NativeTierModel/`, 12 tests in 6 s since part 1, in `just
model-check`): six claims hold in three configurations under the
store-buffer model and under sequential consistency, and eleven rules off
each find their claim. It found that the order of the two line stores
is not a safety rule, that leaving participation must empty the
publisher's store buffer, that release stores are enough and that the
method epoch adds nothing while a request holds its root. Not verified
there: the model is of the proposal, no production code exists; its
epoch rests on a reading of the shared functions that the module's part
1 owes. Not run on the model's commit: the Swift tier that the
tier tool names for a change under `models/`; `just model-check` alone
by hand (69 tests in five runs, rc 0,
`~/kajo-scratch/cranelift-tier/runs/model-check.txt`), because the
models package shares no file with the root package (the main
session's decision, which the owner may reverse). The brief's four questions were answered as recommended on 2026-12-08
("accept all", appended to `86-native-tier-core-part-1.md`): unbinding
and freeing ship in that module (about 155 KiB of code leaks a test
session without it, and the weak walk costs 3.4 µs a final mark); a
module bound at start and later units do not share a process yet; the
thread that compiled publishes, as a participant; the driver's
trampoline lives in one unit made at start and never retired. Part 2
built the last three so. The Release
module's part 3
(`82-cranelift-release-part-3.md`, built 2026-12-07 and 08 by a build
agent, verified by the main session; the core tier `failed=0` on 5a4749b,
code c49a765) had its four questions answered on 2026-12-08 (appended
there), the first against both options: "I'm making a decision here, just
remove the old code generator, and we can work on the iPhone speed when
the other work is done. Agree on the others." So the C generator is
removed and the device rule is no longer the bar for it (decision 81's
answer 1 and decision 80's answer to its question 2 are replaced); the
iPhone's speed on `walk` is later work; a size part went first (decision
83), then the module's parts 4 and 5; the three changes the rule's text
would reject are kept; the tier's core module's brief and model are
written by the main session beside the size part. The size part's result
does not hold part 5 back (the owner the same day: "Remove anyway"). The
main session's reading of the answer, which the owner may correct: the
ten-launch `walk` rows move to the later iPhone work. Not met there:
the device rule reads "does not stand" on both devices, on `walk` alone
and on size; the conflict half of the inline store is reached by no
test; the float path is taken only beside a float literal; the whole VM
suite on the lowering was run by the main session, not the agent, and
one test of 758 failed there (`theSmallFloatPathAllocatesNothing` read
the interpreter's counter, which the inline float path never bumps;
fixed in the size part's step 0, where the native float path got a
counter). Not
verified: the interpreted random programs' `exhaustedReserve` failed 1
of 3 loaded sanitizer runs of the new suites (the starting commit not
counted; a build agent's prompt names it); why the Linux gate's plain
VM piece's log lacks lines (the iPad's patched shell was replaced by
the repository's own in the size part). The Release module's part 2
(`81-cranelift-release-part-2.md`, built 2026-12-07 by the main session at
the owner's "you"; the core tier `failed=0` on 072d016) had its four
questions answered as recommended on 2026-12-07 (appended there): part
1's device rule is the bar for removing the C generator, read again
after part 3 with "stands" required; part 3 (the slow paths and the size
levers in the lowering) is briefed next, before the tier's core module; a
read-only reviewer reads `lower/src/lib.rs` first; a build agent builds
part 3.
The review is done (`docs/reviews/2026-12-07/lowering.md`, eight
findings, none in the code generation itself) and part 3 is briefed
(`docs/modules/cranelift-release-part-3.md`) and with a build agent since
2026-12-07. The brief asks three things and builds the recommended option
of each: does the device rule judge the pair that ships, the lowering's
product configuration against the C generator's (recommended yes, the
full pair shown beside it); does the clause "slower than interpreted"
still bind on `walk` on the iPhone, where what ships today fails it too
(recommended yes, the cause found first); are the new size thresholds
right (1.15 of the C product's text "stands", 1.35 "near").
Decided there by the main session, reversible: the lowering as a dynamic
library loaded when asked (the brief said linked), the facts as text, the
toolchain pinned to Rust 1.100.1, Cranelift's verifier on by default, the
random programs under the lowering in every test gate. Not met there:
nothing ships; the builder verified its own work and no second reader has
read the lowering; the speed is part 1's (the device rule still reads
"does not stand"); ThreadSanitizer cannot see the code; x86-64 is
refused; the lowering's tests ran once under the loaded sanitizer. Not
verified: the iPhone's matrix ran at "serious" and one oracle ring row
missed 32 frames of 1200 (1 to 6 before; seen once, the VM's code
unchanged); why the new tests cost each Linux VM piece three minutes.
Cranelift's code on the devices
(`80-cranelift-device-rows.md`, the Release module's part 1, built and
measured 2026-12-07 by the main session on decision 79's answer 3) had its
first question answered on 2026-12-07, against the recommendation (appended
there): "go with cranelift for release", with the device rows known (by
the rule written first the speed does not stand on the iPhone or the iPad).
Its other two were answered with decision 81's (appended there): that
rule is the bar for retiring the C generator; the tier's core module waits
for the Release module's part 3. The Release module's part 2 is briefed since (`docs/modules/cranelift-release.md`:
the lowering in the repository as a second producer, both gated); the owner
on who builds it, against the recommendation of a build agent: "you" (the
main session). It asked whether the Rust toolchain is pinned in the
repository; built pinned, as recommended (decision 81).
Not met there: no 8-worker row, no scenario matrix; the iPhone at
"serious" for a third to two thirds of its rows, every arm alike; the
lowering has none of the product's size levers; the devices are left with
the experiment's shell installed. Found and not briefed: an inline
SmallFloat path in generated code; the product's own module is slower than
the interpreter on `walk` on the iPhone (1.077). Cranelift in the process
(`79-cranelift-in-process.md`, built and measured 2026-12-07 by the main
session on decision 78's answer 4; by its rule "fits") had its three
questions answered as recommended on 2026-12-07 (appended there): the tier
that compiles while an image runs serves development images only, macOS
first; the Linux gate gets the Rust library cross-built on the Mac and
mounted; the Release module's part 1, the device rows alone, is next, with
the core module's brief and model beside it. Decided there by the main
session, reversible: memory mapped for JIT use and the `allow-jit`
entitlement. Not met there: nothing binds while workers run; cranelift-jit
as it is does not run under the hardened runtime; arm64 macOS only; no gate
over the code; `kajo`'s size without the library is another build's; the
iOS shell was not built from the patched tree. The Cranelift experiment
(`78-cranelift-backend.md`, built and measured 2026-12-07 by the main
session at the owner's word, who then said "The results sound good, we
can proceed with Cranelift") had three of its four questions answered on
2026-12-07 (appended there), two against the recommendation: Release code
is to be emitted with Cranelift too and the C generator retired (a module
of its own, the device rows its part 1); the gates run cargo and may fetch
crates from the lock file; the next step is a second experiment with no
core change (the lowering in the `kajo` process, its code in executable
memory; built as decision 79, where the last question was answered:
development images only, macOS first). Not met there: by the
letter of the rule the speed clause reads "not a candidate" on `floats` at
1.004 of the interpreter, inside the spread; no dynamic tier was built;
arm64 macOS only; ThreadSanitizer cannot see the code and no gate ran over
it. Found and not decided: with Cranelift for Release the `kajo` tool links
the lowering, and the Linux gate's container holds no Rust and has no
network; a foreign-function interface written as Kajo only and a
speculative optimizer above the bytecode were discussed and not decided.
The weekly run's two thin tests
(`77-thin-tests-1207.md`, built 2026-12-07 by the main session on the
owner's "Ok, do the fixes you think are necessary", after the weekly run
of 2026-12-07 failed two gates on one test each and decision 76 read both
for their cause) ask nothing. Built there: the symbol test
(`aLookupNeverReadsASymbolBeforeItIsWhole`) makes its own order, and the
fragmentation test (`fragmentationIsToldFromAFullHeap`) prints its counts
on every run. Chosen by the main session, and the owner may reverse it:
the fragmentation test keeps its sanitizer size. Not met there: that test
can still fail a loaded sanitizer run (the tier's own run read exactly one
fallback at 150 000 iterations; it failed once in the kept runs), and a
build agent's prompt names it; the symbol test's fix was met by one
full-suite release run, not a rate; its whole half read as few as 65
lookups across the insert in a debug build, asserted above 0. Not
verified: `tsan-load` took 3008 s against 2646 to 2874 s, its length the
compiler shard's, cause not established. Found and not briefed: the
margins table has no kind for a count that must be above a floor; a tier
chosen by the files changed can lack the gate a fix is for.
The seeded walk
(`75-seeded-walk.md`, built 2026-12-03 under the owner's answer of the same
day to decision 70's question 2 and verified 2026-12-04) had its two
questions answered as recommended on 2026-12-07 (appended there): the walk
at 0.9 stays the seeded build's default; `hazardRule` gets no new scenario
now. Built as recommended there: the gate's budget
stays 200 seeds; the hit count is a test behind `KAJO_SEEDED_HITS`. Not met
there: nothing of the bar; the walk at 0.9 finds three variants 5 to 18
percent less often and `internNoSecondLookup` in 95 seeds of 100, all far
inside the budget. Not verified: why the seeded tests run twice as many
steps a second; the seeded build for iOS and Linux; `swift-test-load` took
433 s against 368 with the default code equal, cause not established. Found
and not briefed: `youngDeletionBarrier` and `secondHandshake` give equal
counts in a 200-seed search. The strict Delay timer
(`74-strict-delay-timer.md`, built and measured 2026-12-03 on the owner's
answer of the same day; the rule kept the present form) had its three
questions answered as recommended on 2026-12-07 (appended there): the
present form stays the default; the two source forms stay in the product
as a configuration value that no program chooses; one strict timer for the
process is not the next module (an idea row of `docs/PLAN.md`). Not met
there: a Delay is as late as before; two of
the six failed clauses (the Mac's idle energy) measure nothing a form can
change; the iPad's cost is not explained and its energy's size is not
established. Not verified: the source forms on Linux; whether `VMConfig`'s
new byte moved an offset of `VMState`; the long Delays beyond one launch
each. Found and not briefed: what a Delay's worker CPU is made of (56 to
250 µs by machine and form). The A/B's second side, interleaved
(`72-ab-interleaved.md`, measured 2026-12-03 on the owner's answer of the
same day) asks one thing: does the A/B's table print the ratio of the
fastest launches beside the ratio of the medians at 8 workers (a column in
`scripts/ab-table.py`, no exit status changed; recommended yes, as a column
to read)? Not verified there: the machine was not silent (system processes
on one to three cores, launches up to twice their floor), and a run on a
quiet machine was not made; what made the pattern on the two earlier
evenings is not named. The six questions of the night of
2026-12-02 (decisions 66, 68, 69 and 70) were answered on 2026-12-03 ("Yes,
as recommended", appended to each record). What they left to build: the
A/B's interleaved measurement (made, decision 72), a strict timer for a
Delay (built and measured, decision 74: the present form stays) and the seeded
strategy's measurement (made, decision 73; the change it proposed, the
walk's `keep` 0.9, is built, decision 75). Open from that night:
decision 69's question 2 (the kernel image's stale bytes and the 36
warnings as a small core module), which was not among the six. The offloaded-collection test's
order (`71-offload-test-order.md`, built 2026-12-03 by the main session
while the owner was away, outside the list it had named) asks nothing; the
owner may reverse it (one test's order, no product code). Not met there:
that decision 70's tier failure had this cause is an inference (the same
single issue at the same wait; that run was not seen with its counters);
why Linux shows the order 85 times as often as the Mac is not established.
Not run on the change: the core tier (the Swift tier `failed=0` in 3669 s on 98b4a27; the Linux plain VM piece three times by hand, 0 failed). Found and not briefed: `GenerationalTests`' shared-objects
test reads `verifierRuns >= 2` once with no wait. The seeded points
(`70-seeded-points.md`, built 2026-12-03 while the owner was away) had their
four questions answered as recommended on 2026-12-03 (appended there): the
VM words' points stay on by default in the seeded build; a strategy that
does not weaken with the number of points is measured before any module
adds points; the scheduler models no store buffer; the thin test's order
was built as decision 71. Not met there:
`enterZero` is not found and cannot be by a point; `countReleasedAsParked`
is found only outside the 200-seed budget (the gate holds it at seeds 1569
to 1571); the module's first tier run failed the `linux` gate on one test that is not the module's (1 of 12 kept runs of the piece; the second run, under a rule written first, `failed=0`); the first run's `swift-test-load` took 576 s against 361 and 367 s, cause not established. Not verified: why that seed moved;
the seeded build for iOS and Linux; the store-buffering claim outside the
models' configurations. Found and not briefed: seven lock-free words with
no model step and no test switch. The Linux small faults
(`69-linux-small-faults.md`, built 2026-12-03 while the owner was away) had
their question 1 answered as recommended on 2026-12-03 (appended there): no
test sends a signal to a `kajo` that serves TCP on the Mac for now; the
Linux piece runs TCP in every tier. Built as
recommended there, and the owner may reverse each: one line for both
systems; a loaded Linux piece with fewer than twelve loops alive fails;
`stop` in every tier's Linux gate; the switch `KAJO_LINUX_DROP_LOOPS` kept
in the gate script. Not met there: the Mac's test covers the Unix socket
only and is no evidence of the fix (the Mac's `kajo` ended on both signals
before it, debug and release). Not verified: why the Mac's compiler kept
the sources alive; a `kajo` built by Xcode's toolchain; the weekly run's
Linux gate with `stop` (first on 2026-12-07). Left of decision 63's five
and not briefed: the kernel image's stale bytes; the 36 warnings. The Delay row (`68-delay-row.md`,
built 2026-12-03 while the owner was away, on the answer of 2026-12-02)
had its question answered as recommended on 2026-12-03 (appended there): a
Delay's timer is made strict as a module of its own, measured before and
after by the new row under a rule written first that weighs the lateness
removed against the wake-ups added. Built as recommended there,
and the owner may reverse each: the part `delays` in every matrix, two
`--bar` columns. Not met there: one wait of the project test was THIN in
the tier's loaded sanitizer gate (251 s of 300 against 116 to 156 s in 27
runs before; two repeats read 133 and 144 s; seen once, cause not
established). Not verified: the timer's lateness is explained by a probe in
a command-line process on the Mac only; the iPhone's after matrix ran at
"serious" throughout. Found and not briefed: a Delay's 80 to 200 µs of
worker CPU; the new test builds an image of its own. The five questions of the Delay
queue (`64-delay-queue.md`) and of `just arc-check`'s names
(`65-arc-check-names.md`) were answered on 2026-12-02 ("Choose the best
possible options for the future"; the main session chose for each,
appended to both records, and the owner may reverse each): one Delay queue
for the process and user-initiated, both kept; Delays measured by a row in
every matrix and not once (a change from the recommendation, whose reason
did not hold: no matrix row fired a Delay or carried the lateness counter;
built 2026-12-03, `68-delay-row.md`); the
A/B's second side measured (`66-ab-second-side.md`); a gate's own script
owes that gate, for every script (`67-gate-scripts.md`). The A/B's second
side had its question answered as recommended on 2026-12-03 (appended to
`66-ab-second-side.md`): the arms are measured interleaved run by run, each
build in both positions, before any change to `scripts/ab.sh`. Not decided
there: the cause. Not verified in decision 67: a recipe changed in the
`justfile` owes nothing of its own (the first gate the rule added to a
Swift tier, `matrix-mac`, ran and passed in the Delay row's).
Not verified in decision 65: that the five functions the gate did not find
were clean on every commit while it did not find them. Not met in decision
64: two 8-worker rows of the A/B outside the start's own spread (Delays on
the devices, not measured there, are decision 68's). The headless VM on Linux
(`63-linux.md`, built 2026-11-29, the last of the Rust review's four modules)
asked two things. The first was answered on 2026-11-30 ("Ok, do delay queue
first, then the other one", appended there): the Delay queue was built
the same day (decision 64), and after it `just arc-check` names each
function it does not find (decision 65, the same day; its answer of
2026-12-02 is above). Open: do the core's four
`Synchronization.Mutex`es move under `LockedState`, since ThreadSanitizer on
Linux does not see them (decision 61's open question with a second reason;
recommended yes)? Built as recommended there, and the owner may reverse each:
`shm_open` for the double mapping; `Sources/KajoDev` on Linux without
Bonjour; Foundation kept in the core; `linux` in the Swift tier too; thread
priority a label; Linux a check, not a supported system. Decided there
without an answer, reversible: three tests that fail on Linux in shared code
are skipped there and counted (the build agent; two since the Delay queue); the weekly run's Linux gate
leaves the sanitizer pieces to by hand (the main session, ccca827). Not met
there: no sanitizer run of the VM tests ended on Linux (the sanitizer
runtime's own check fails); `KajoVM` has 36 warnings of one kind on Linux;
the kernel image differs from build to build there in five bytes of a dead
object. Found and not briefed: `kajo run --protocol` ignores SIGTERM on
Linux; a main turn's overrun and the native cache test under load on Linux;
the loaded Linux pieces do not print their loops (the signals and the loops
were built on 2026-12-03, `69-linux-small-faults.md`). A seeded scheduler for protocol
tests (`62-seeded-scheduler.md`, built 2026-11-29, the third of the Rust
review's four modules) asks one thing: does a change to a concurrent protocol
now owe a seeded test (the main session recommends yes for the five protocols
the scheduler reaches)? Built as recommended there, and the owner may reverse
each: a build of its own under `-DKAJO_SEEDED`, not a branch chosen at a VM's
start; the non-relaxed atomics on heap words as scheduling points; a Delay
refused; the random walk; the gate in the core tier and the weekly run only.
Not met there: one of the six variants (`enterZero`) is not found, as its
rule expected. Not verified: the Delay refusal's trap, the seeded build for
iOS, the native engine under seeds. Found and not briefed: points on the VM's
own atomics (the epoch words) for `enterZero` (built 2026-12-03 as decision
70: `enterZero` is still not found, its fault is store buffering; `just
arc-check`'s names were built as decision 65). The core's foundations
(`61-foundations.md`, built 2026-11-29, the second of the Rust review's four
modules) asks one thing: is the lock type that hands out its state spread to
the core's other locks (its rule, written first, says yes; a later module)?
Built as recommended there, and the owner may reverse each: Swift's `Atomic`
with a written rule and a gate, not a C header; the error log's lock as the
trial; the file calls in the platform module. Not decided: Foundation in the
core before a port (the Linux module will show its cost). Not met there: one
row of the module's A/B outside its bound on the fast side, read as
placement; `markerPoll` differs. Found and not briefed: the iOS target
compiles atomic read-modify-writes to load-exclusive loops (no LSE); the gate
checks the atomics' instructions on the PATH toolchain and the Mac only. A descriptor that closes once
(`60-descriptor.md`, built 2026-11-28, the first of the Rust review's four
modules) built the recommended option of its four questions, and the owner
may reverse each: the type is a class that counts its operations in flight;
the listening sockets moved over it; `openStream` answers a `Descriptor`; a
descriptor dropped without a close is closed and counted. Its tier run failed
on a close-wait test of decision 58 that the main session then fixed, and
only the `swift-test` gate ran on the fix. Found there and not briefed: `just
ios-check` typechecks `KajoVM` only; the round trip leans 1 percent with no
disassembly read. The Rust review (`59-rust-review.md`, 2026-11-28; the owner
the same day: "let's stick with Swift", and its six proposals are built as
modules) had question 1 answered on 2026-11-28 ("Yes, pull it": the main
session may pull the official Swift image for the Docker on the mini); open
there: is the host interface as C functions an idea row until a second
platform is a goal; are the two later answers (Xcode and signing, other
platforms) added to the report. Gate reliability
(`58-gate-reliability.md`, built 2026-11-27 on the owner's "Fix both
first") closed two of the three items the next paragraph calls open:
`ShellVM.closeOnce` has a quiet bound and names what it gave up on, a
gate's leftover is sampled, killed and fails the gate, and the thin random
programs test shared a tally with its twin. Open there, none briefed:
which Process the hung run waited for is not known; `VM.shutdown`'s join
has no bound. The VM's known faults
(`57-known-faults.md`, built 2026-11-27, the delegation's second module)
decided, reversibly: the Delay queue the owner approved on 2026-11-23 is
not built (measured: it changed nothing; the lateness counter stays), the
Symbols fault is fixed by a stall and a counted fallback, and the module
is recorded though one of its three loaded sanitizer runs failed a test
that was thin before it. Open there, none briefed: `ShellVM.closeOnce`
waits with no bound (one loaded sanitizer run hung two hours and its test
process outlived the gate's kill); `randomProgramsAgreeWithTheirModelNatively`
(`slowedMarker`) fails about one loaded sanitizer run in four; a turn
profile by phase for the main turn's overrun. Before it: check time (`56-check-time.md`,
built 2026-11-27) was decided by the main session under the owner's
delegation of 2026-11-25, and the owner may reverse each decision: a tier
runs one sanitizer gate, the loaded one; a tier's sanitizer gate leaves
three every-method kernel tests, the diagnostics test and the types
package's tests to the weekly run (the plain gates run them in every
tier; this goes against the owner's word of 2026-11-13); the Swift tier's
plain gate stays unloaded; THIN fails no gate; the VM tests keep their
full size under the sanitizer, so the targets (Swift tier 30 minutes, the
core tier's Mac gates 75) are not met (61 and about 97). Found there and
not briefed: a frames reply compiles every frame's method again; a main
turn that acknowledges a young round can overrun its budget (0.219 ms
against 0.2); a class removal refused while another Process holds the
class names no Process;
`ProjectDirectoryTests.eachTargetWritesOnlyIntoItsOwnDirectory` failed
once. Earlier: the six questions of the weekly margins
(`55-weekly-margins.md`, built 2026-11-24 on the owner's "Weekly margins
table") were answered as recommended on 2026-11-25 (appended there): THIN
at 0.8 of a bound stays a mark only, a thin margin fails no gate and no
weekly run, `just check` prints the table at a tier's end, and the old
`stall-diag body` and `tools-tags` lines stay beside the new one. Two
answers left work, both built in check time: a small module on the `class.hierarchy` round trip of 36.9 and
41.5 s against the client's 30 s request timeout in passing loaded
sanitizer runs, which first says what the number measures and how the
request passed, and a small follow-up on the host-timer test's 120 s wait
that runs out in every sanitizer run while the test passes. Found there
and not briefed: `ReserveTests` uses 0.59 to 0.72
of its 120 s bound in plain builds. Earlier: the four questions of the weekly run's two
failures were answered as recommended on 2026-11-24 (appended to
`54-weekly-1123-failures.md`: the tools tests' wait and the stall test's
wait stay as built; the client's 30 s request timeout against a
`class.hierarchy` of 23.5 s under the loaded sanitizer is not changed
before the round trips the tag test prints are read in the weekly run of
2026-11-30; the weekly summary tabulating each printed body time and round
trip against its bound is a later module, a row of `docs/PLAN.md`, not
briefed). Found there and not briefed: the weekly run's failure of the tag
test was not reproduced (0 of 6) and its 250 to 300 s are not explained;
`ProjectDirectoryTests.theToolsChooseThroughTheHostAndTheirChangesLandThere`
failed once in six loaded sanitizer runs on a `class.hierarchy` that got
no reply in 30 s; `MainThreadTests.aTurnOverrunsItsBudgetByAtMostAFifthOfAMillisecond`
failed once in fifteen loaded runs. Earlier: the ten questions of the third review's
small fixes, parts 1 and 2, the verifier's two faults and the tools test's
fault were answered as recommended on 2026-11-23 (appended to
`50-review-3-small-fixes.md`, `51-verifier-faults.md`,
`52-review-3-small-fixes-part-2.md` and `53-tools-test-fault.md`). Three
answers leave work and are rows or notes of `docs/PLAN.md`: the VM's Delay
timers on a queue of their own after a counter of how late a Delay fires
(core, not briefed), a runner for the by-hand broken variants in the weekly
run (not briefed), and one line about fault 2 of the verifier's faults in
the next release's notes. Found and not briefed: eight workers that each
intern a million Symbols fail every `asSymbol` after 390 s;
`removeSelector:` and a replaced method leave a reader that already holds
the old method with a nil source; an error in the type service's recheck
ends its Process in a batch host and later changes queue with nothing to
drain them.
Types 3's five questions were answered as recommended on 2026-11-19
(appended to `49-types-3.md`: the mark stays a pale background; the
selectors table's mark stays; the checker starts at a session's first
class selection; the first request is measured on the iPhone in the next
device run before it gets a timeout of its own; the typed overrides'
contradictions are counted before the narrowing rule is built).
Closed-shell-calls' two questions were
answered as recommended on 2026-11-19 (appended to
`48-closed-shell-calls.md`: the closing thread's rule is not enforced;
`RunningTarget.close()` was fixed on the owner's word the same day,
ec0a6ef, with the shell-close reproduction's wait). Types 2's five questions were answered as recommended on
2026-11-18 (appended to `45-types-2.md`; one changes what is built and is
a row of `docs/PLAN.md`: a VM's pending timers cancelled at its end). Types 1's questions were answered on
2026-11-17 (appended to `44-types-1.md`): for the 45 signatures "`Self`
where possible", then a signature without a method, a method entry with
no body (approved, not built); `kajo seal` stays as it is; types in the
browser's class definition wait for a later module; `:X` and `;` stay. Optional types' five questions were answered
as recommended on 2026-11-17 (appended to `43-optional-types.md`: explicit
`Nil`, overloads, narrowing by class tests, class-level types as Tonel
keys, protocol types made by code only). Fused sends was closed as measured on
2026-11-17 (appended to `42-fused-sends.md`). Main flips' two questions were answered as
recommended on 2026-11-17 (appended to `41-main-flips.md`). Main
offload's question 5 was answered on
2026-11-17 ("Yes, build it", appended to `40-main-offload.md`; built as
`docs/modules/main-flips.md`). Native by default's four questions were
answered as recommended on 2026-11-16 (appended to
`38-native-by-default.md`). The final mark's four, interpreter speed's three and AOT 2's five were
answered on 2026-11-15 (appended to `13-final-mark.md`,
`20-interpreter-speed.md` and `37-aot-2.md`). Three answers change what is
built and are rows of `docs/PLAN.md`: native code on by default in a Release
build (built 2026-11-16), the main worker always offloading its young
collections (built 2026-11-17), and fused sends measured first (measured
2026-11-17: under the rule, not built).

## Project structure

 * `Package.swift` is the root SwiftPM package: `KajoVM` library, `kajo`
   headless CLI, `KajoCompiler` library, `KajoApp`, `KajoAppDevelopment`
   and `KajoGenerator` libraries (module 11a: what a generated app links,
   its Debug-only serving half, and `kajo new`), `KajoShellCore` library
   (the shells' modes, module 9a), `KajoVMTests` and `KajoCompilerTests` (Swift
   Testing; `ShellTests` live in the latter).
 * `Sources/KajoVM/` the VM core, one directory per module:
   `ObjectMemory/` (module 1, built; `docs/modules/object-memory.md`;
   since module 10 large objects as runs of contiguous blocks with a
   one-byte block-kind side table, `docs/modules/large-objects.md`),
   `Interpreter/` and `Loader/` (module 2, built; `docs/modules/interpreter.md`),
   `Workers/` and `Processes/` (module 3, built; `docs/modules/workers.md`:
   workers, safepoints, Process-owned stacks, scheduler, budgeted
   preemption, external signals, the seeded random-program generator and
   `just soak`; since the collectors review `RecordRing.swift`, the ring
   every collector log is, `docs/modules/collectors-review.md`), `Nursery/` with `ObjectMemory/Generations.swift` (module 4,
   built; `docs/modules/nursery.md`: per-worker eden and survivors, age and
   claim tags, barrier and remembered set, parallel stop-the-world scavenge,
   entry stashes, weak slots, ephemerons in the oracle, the finalization
   queue, snapshot v2), `Marking/` with `ObjectMemory/OldMap.swift` (module
   5, built; `docs/modules/concurrent-marking.md`: old map and snapshot map,
   SATB barrier behind the flag word, the marker thread as a VM participant,
   initial mark at the end of a scavenge, final mark with the remembered
   filter, ephemerons and weak slots, lazy sweep into pending runs applied
   at the next pause, triggers and counted fallbacks, the QoS policy, the
   final-mark verifier; since the final-mark follow-up
   `Marking/RootScans.swift`, the deferred young-root scans the initial
   mark leaves owed, the work-bounded final mark and the per-final-mark
   record, `docs/modules/final-mark.md`; `kajo run --gc cm|stw`),
   `Relocation/` (module 6,
   built; `docs/modules/relocation.md`: the post-store check in every heap
   store, pins for good and frame pins, hazard slots and the array-copy
   primitive, epoch words and pending blocks, selection by live bytes,
   the relocation pass on the marker thread between final mark and sweep,
   the relocation verifier, the model-step table; `kajo run --reloc
   on|off`), `YoungCollection/` (module 7, built;
   `docs/modules/young-collection.md`: rounds on the attention word,
   proxies and blocking regions, local and offloaded collections through
   module 6's copy protocol, per-nursery remembered sets with carried
   lists, deferred entry frees owned by their nursery, the epoch rule with
   the quiescent wake's zero, the young collector thread, the initial
   mark's young-root scan, the young verifier, the model-step table;
   `kajo run --young stw|local|offload --main-ms`),
   since the interpreter-speed module `Interpreter/Opcodes.swift` holds
   the 17 fused opcodes (50 to 66) and `Opcode.fused`, `Dispatch.swift`
   their cases, `Loader/MethodBuilding.swift` the `fuseBytecodes` peephole,
   `Interpreter/OpcodeCounts.swift` the counting build (`-DKAJO_COUNT_OPCODES`,
   `KAJO_OPCODE_COUNTS`), primitive 166 `CompiledMethod>>plainBytecodes`,
   and `kajo run` reports `workerCycles` and `workerInstructions`
   (`docs/modules/interpreter-speed.md`), `ObjectModel/` with
   the v1 parts of `Interpreter/` and `Loader/` (module 8a, built;
   `docs/modules/object-model.md`: SmallFloat and Character immediates,
   the class format word and classic metaclasses, bytecode set v1 with
   the `ext` prefix and one bytecode verifier, closures, temp vectors,
   Contexts materialized on demand and detached on return, non-local
   return and the unwind and handler walks, super and the `perform:`
   family, method installation in a stop, LargeIntegers and boxed Float,
   the UTF-8 String and interned Symbol primitives, read-only bit 50 in
   every store path, stack growth by copying, pragma literals, the image
   format and its loader; module 8b added `ObjectModel/Symbols.swift`'s
   weak table and `ObjectModel/KernelPrimitives.swift`),
   `Processes/SavedProcesses.swift` with `Loader/SavedProcessRules.swift`
   (module 8c, built; `docs/modules/image-processes.md`: the saved form,
   the save's hold and stop, the load and resume, the loader's rules for
   saved frames, queues and waiters, `kajo run --snapshot-at`), `Headless.swift`
   the public entry `kajo run` uses. `Sources/KajoCompiler/` the bootstrap
   compiler (module 8b, built; `docs/modules/kernel-image.md`: Smalltalk
   method syntax and Tonel files to the assembler's encoder and the one
   bytecode verifier, the variable-layout and inlining rules at the top of
   `Compiler.swift`, the image build, the test harness and its event
   stream). `Sources/KajoVM/Shell/` the public host surface (module 9a,
   built; `docs/modules/shells.md`: `ShellVM`, `ShellValue`, `ShellEvent`,
   `ShellCallbacks`, primitives 150 to 154: the view hop, `hasShell`,
   release, the event Semaphore, `nextEvent`; no oop crosses it).
   `Sources/KajoApp/` (module 11a, `docs/modules/app-project.md`) the
   runtime (`ShellRuntime` on the main run loop with the frame account),
   `AppKitHost` and `UIKitHost` with the views, `KajoApplication.main`,
   and since the devices' follow-up `AfterFrames` (a step at the N-th
   frame or after a bound), `KajoAppRunner.startDevelopment` and the
   launch trace (`kajo-launch-report`);
   `Sources/KajoAppDevelopment/` serving, the token store, the pairing
   screens and `Development`, linked by Debug apps and the shells only;
   `Sources/KajoGenerator/` the app project generator and its templates
   (fixture under `Tests/KajoCompilerTests/Fixtures/app-project`; since
   11b the project names the checkout's `Prebuilt/` package, `--platforms`).
   Since module 11b (`docs/modules/distribution.md`)
   `Sources/KajoShellCore/Product.swift` is the Kajo app's product mode
   (the checkout copy to Application Support, the tools, New App…,
   Install Command Line Tool…), `scripts/dist.sh <version>` builds the
   dmg (`just dist`; `dist.sh checkout <dir>` the working tree's checkout
   with `Prebuilt/`, used by `new-check.sh` and `app-roundtrip.sh`, which
   take `APP_PROJECT`, `KAJO_CHECKOUT`, `KAJO_NEW` and `KAJO`),
   `scripts/dist-frameworks.yml` is the xcodegen spec the four static
   xcframeworks are built from, `kajo-bench=<kernel.kasm>` is `KajoApp`'s
   launch argument for the Debug-against-Release measurement, and
   `DistributionTests` cover the product mode.
   `Sources/KajoShellCore/` the shells' modes (tests, golden, scenario,
   demo, dev, devsession, serve) and telemetry. `Sources/kajo/` the CLI (`kajo run`, `kajo build-image`,
   `kajo test [image] [--filter] [--tag] [--junit]`); `Sources/fuzz-kasm/`,
   `Sources/fuzz-snapshot/`, `Sources/fuzz-syntax/` and
   `Sources/fuzz-protocol/` the libFuzzer targets (`just fuzz
   kasm|snapshot|syntax|protocol <seconds>`, needs a swift.org toolchain;
   Xcode's ships no libFuzzer runtime). `Sources/KajoDev/` (module 9b,
   `docs/modules/development-protocol.md`) the development protocol's host
   side: bounded JSON, the Unix-socket server and token, the headless
   `DevTarget`, the client, the MCP server and the CLI's development
   commands, and since 9c `ClientHost`, the image's client transport
   (primitive 164: targets, connect, send, close, timer, and since 9d
   pairing; the token stays in the host); since 9d (module 9d,
   `docs/modules/phone-transport.md`) the server and the clients speak TCP
   as well (`TargetAddress`, Bonjour through dns_sd and `NWBrowser`, `kajo
   run --protocol tcp[:port] --name`); `Sources/KajoVM/Processes/Debugging.swift` the stop, step and
   interrupt machinery; primitives 159 to 161 carry requests and replies.
   The kernel's `DevSession` holds the requests as `<devProtocol>` methods. `scripts/`:
   `check-hot-path-arc.sh` (`just arc-check`) greps the release disassembly
   of the dispatch loop, send, primitive and allocation paths for retain and
   release and asserts the loop is one jump table; `golden.sh` (`just
   golden`) runs the fixture kernels through `kajo run` against their
   published checksums; `just test-release` runs the suite in a release
   build with the full-size kernels; `apps-check.sh` (`just apps`) builds
   both shells with xcodebuild from clean, 0 warnings or fail; `device.sh`
   (`just device`) builds, signs, installs and runs the iOS shell on the
   attached iPhone through `devicectl`; `mac-shell.sh`, `shell-matrix.sh`
   and `shell-report.py` run the scenario matrix and make its tables
   (since the first-launch follow-up the matrix's warm-up launch in
   `warmup.txt`, `WARMUP=0`, printed as a line and never a row; the
   scenario mode's launch trace and gap records in
   `Sources/KajoShellCore/FrameGaps.swift`, `gaps100` and
   `gap_max_at_ms` on the result line; `docs/modules/first-launch.md`);
   `canonical-tonel.sh` rewrites a package in the image's canonical form;
   `remote-session.sh` and `remote-report.py` (module 9d) run the scripted
   session against a serving target (the phone through `device.sh serve`
   and `device.sh token`, the Mac shell's `mode=serve`, or `kajo run
   --protocol tcp`) and make its tables; since module 11a `device.sh`
   takes `PROJECT`, `SCHEME`, `CONFIG`, `PRODUCT` and `BUNDLE` (the shell's
   or the sample's identifier only), `new-check.sh` (`just new-check`)
   generates an app, builds its four products from clean and checks the
   Release binaries and the Debug VM's compile line (since the
   simulator-slices follow-up also the iOS Debug build for a generic
   simulator; `dist.sh` builds three slices per framework,
   `ios-arm64-simulator` the third; `docs/modules/simulator-slices.md`), and
   `app-roundtrip.sh mac|device` runs the generated app's live round trip;
   `perf-report.py` (the runtime comparison, 2026-11-07) writes the generated
   blocks and SVGs of `docs/performance/README.md` from
   `experiments/runtime-comparison/bench-raw.txt` and `slices-raw.txt`;
   since the gate-tiers module (2026-11-07, `docs/modules/gate-tiers.md`)
   `check-tier.sh` (`just check [base]`, `--dry-run`, `--tier`, `--paths -`)
   over `gates-lib.sh` (one gate: name, command, bound, output check;
   `gl_gate`, `gl_cleanup` kills the load loops and shells), its
   `check-tier-test.sh`, `weekly.sh` (`just weekly`; `KAJO_WEEKLY_QUICK=1`,
   `KAJO_WEEKLY_ONLY`, `KAJO_WEEKLY_DEVICES`, `KAJO_WEEKLY_ROOT`),
   `launchd/dev.katajamaki.kajo.weekly.plist` (`just weekly-install`
   fills `__HOME__` and `__REPO__`, copies it and prints the `launchctl`
   commands; `just weekly-status`), `device-rows.sh <udid> <out>` (the
   device build with the codesign watchdog, then the matrix), `ab.sh
   <base> <out>` with `ab-table.py` (the aligned `-enable-testing` A/B),
   `release.sh` (since 11b `just release <tag> [--dry-run]`: the local tag,
   `scripts/dist.sh`, the notes and the `gh release create` line), and `shell-report.py
   --bar <dir>` (the bar's columns over every raw row);
   `link-probe.sh` with `link-probe.py` (the devices investigation) times
   one small request against several serving targets in the same window
   beside each target's own serve times; the shells' `mode=spin` runs N
   threads for a fixed CPU time (the energy counters' known workload) and
   `KAJO_SHELL_CLASSES` bundles a generated image of that many classes.
   Since the large-bytes follow-up `Sources/KajoVM/ObjectModel/LongBytes.swift`
   holds the polled byte primitives over long objects, `Marking/Sweep.swift`
   the fallback record and the sweeps finished in a stop (since the
   sweep-stop follow-up the `sweep` stop kind, `SweepStopRecord`, the
   bounded partial apply `publishSwept`, `waitForSweep`, the `entryRate`
   trigger in `InitialMark.swift`, `kajo run --sweep-stop-words n|-1
   --entry-rate on|off`, `Tests/KajoVMTests/Marking/SweepStopTests.swift`;
   `docs/modules/sweep-stop.md`), the shells have
   `scenario=photo` (48 MB ByteArrays filled and dropped on a background
   Process), `experiments/large-bytes/` the sentinel-against-words
   experiment (since the collections-speed follow-up primitives 121 and
   122 take any byte object, `kernel/ByteArrayTest.class.st` exists, and
   `experiments/runtime-comparison/programs/collections-{oc,dict,stream,sort,empty}`
   are the collections program's parts, `bench.sh`'s `$PARTS`;
   `docs/modules/collections-speed.md`), and `KAJO_MEASURE_LONGBYTES=1` the long byte objects'
   measurement.
   Since the development answers primitive 165 (`Debugger class
   primHostStopsErrors`) reads the host's `stopsForDebugger`, the kernel
   has `Unwinding` (cut-off counting) and `Transcript showLine:`, the
   shells `debugstop=noclient` (an error with no client, serve, connect,
   proceed; `KAJO_MEASURE=1` for the memory a standing stop holds), and
   `session.open`'s answer lists standing stops. Since the discoverability
   follow-up primitives 167 and 168 (`ObjectModel/InstancePrimitives.swift`,
   the old-map walk in `ObjectMemory/Instances.swift`, the stop kind
   `instances`) back `Behavior>>allInstances`, `allInstances:`,
   `allSubInstances` and `instanceCount`; the tools' Smalltalk, context and
   Help menus are item lists in `DevTools` and the shells have `mode=devsession
   session=instances` (`docs/modules/discoverability.md`); since the
   `pointersTo:` follow-up primitives 169 and 170 (the slot scan
   `walkPointers` in `ObjectMemory/Instances.swift`) back `Object>>pointersTo`,
   `pointersTo:` and `pointerCount`, the Smalltalk menu's Objects pointing to
   it (⇧⌘O), the Inspector's slots menu and `session=pointers`
   (`docs/modules/pointers-to.md`). Since the third review (2026-11-20, the owner: mechanical sympathy, architecture and code reuse; six read-only reviewers, nothing built or measured) `docs/reviews/2026-11-20/` holds the six reports (memory, collectors, interpreter, hosts, smalltalk, verification; findings are named `<area>.M<n>`, `.A<n>` and `.R<n>`, each with the measurement that bounds it; none is built or decided). Since the second review (2026-11-10) `docs/reviews/2026-11-10/` holds the five reports (collectors, interpreter, kernel, primitives, tools; findings are named `<area>.F<n>`), `docs/modules/review-fixes.md` the fixes' brief and what was built, `Tests/KajoVMTests/ReviewFixes/` and `Tests/KajoCompilerTests/ReviewFixes{Kernel,Transport}Tests.swift` their tests, `kernel/Tests/RegistryTest.class.st` the registries' lock under load, and `VMTestSwitches` gained `slowPeek`, `buildingPauseUs` and `walksSeeBuilding`. Since part 2 (2026-11-11) `ObjectModel/IdentifierRule.swift` holds the one identifier rule and primitive 171, `Loader/KernelCompilerProbe.swift` the compilers' comparison (test and fuzz support only), `scripts/fuzz.sh syntax-kernel` (`KAJO_FUZZ_KERNEL`) the syntax fuzzer's kernel mode, `Tests/KajoCompilerTests/Fixtures/compiler-corpus/corpus.txt` the compilers' corpus, `Tests/KajoCompilerTests/ReviewFixesPart2Tests.swift` part 2's tests, `kernel/Streams/LimitedWriteStream.class.st` the bounded printing stream, and `check-tier.sh` takes `KAJO_CHECK_REPO` for its tests. Since the project-directory follow-up (2026-11-11, `docs/modules/project-directory.md`) `Sources/KajoDev/Project.swift` holds `ProjectRefusal` and `ProjectMemory` beside `ProjectWriter`, `ClientHost` has `setProject(_:for:)`, `setDirectoryPrompt` and `useProjectMemory` and the ops `project` and `chooseProject`, `setHostProjects` in `Sources/KajoShellCore/DevModes.swift` is the one place a host sets a directory, the product mode remembers choices in `<support>/project-directories`, and `Tests/KajoCompilerTests/ProjectDirectoryTests.swift` holds its tests. Since AOT 1 (2026-11-12, `docs/modules/aot.md`, ADR 0015) `Sources/KajoAOT/Generator.swift` is the generator from an image's methods to C (`kajo aot <image>|<file.kasm>... -o <dir>`; linked by `kajo`, the tests and `fuzz-kasm` only, never by an app; `AOTOptions.brokenNoSendCount` and `brokenNoFlushAtPoll` are its broken variants), `Sources/KajoVM/Native/` the runtime half (`NativeState`, `NativeLayout` with the constants the layout hash covers, `NativeBinding` with the content hash and the method-to-native side table, `NativeInterface` with the C-callable slow-path wrappers and the driver `drive`, `NativeInput` what the generator reads of an image), `kajo run --native <dylib>` and `kajo test --native <dylib>` bind a compiled module and the run line carries its counters (`nativeBound`, `nativeDeclined`, `nativeBindMs`, `nativeSends`, `toNativeAtPoll` and the rest), `scripts/native-check.sh golden|kernel-test|cc` are the gates `just native-golden`, `just native-kernel-test` and `just native-cc`, `KAJO_SHELL_AOT=1` makes `apps/Shared/build-images.sh` build each bundled image's module as a signed dylib that the shells' `native=1` binds, `KAJO_NATIVE_HARNESS=1 KAJO_NATIVE_RUNTIME=1` run the VM suite natively, `KAJO_FUZZ_AOT=1` runs the generator over every image a kasm fuzz input loads, and `Tests/KajoVMTests/Native/` holds its tests with the native random programs in `Tests/KajoVMTests/Workers/RandomPrograms.swift`. Since the allocation stalls (2026-11-13, `docs/modules/allocation-stalls.md`) `Sources/KajoVM/Marking/Pacing.swift` holds `stallForCollector`, the stall records, the per-cycle `CycleRecord` (`cycleRecs` on the run line, `gc_cycleRecs` in the shells' rows) and the marker's slowdown; `SafepointState.progress` is the word a stall waits on; `noteFullCollection` in `Marking/Sweep.swift` takes a cause and a requester and counts `unjustifiedFallbacks`; `ObjectMemory.reservePromotion(blocks:belowSoftLimit:)` and `canPromise` are the promise rule; `kajo run --stalls on|off --marker-slowdown n --stall-reloc plain|reserve|skip` and the shells' `stalls=off`, `markerslow=`, `stallreloc=`; the test switches `noStalls`, `stallsWithoutMarker`, `markerSlowdown`, `stallJustifiedByRunningCycle` and `stallIgnoresEntries`; the run line's `stalls*`, `fallbacks*` by cause and requester, `fallbacksAvoided`, `markerOverrides`, `youngAllocMain` and `promotedMainMB` (`allocWaits*` and `sweepWaits*` are gone); `shell-report.py --bar` has the columns unjustified fallbacks and stalls (longest ms); `Tests/KajoVMTests/Marking/AllocationStallTests.swift` holds the tests and the random programs have a `slowedMarker` configuration. Since the stop rows' follow-up (2026-11-13, 40ce930) `stopsByKind(_:workerCount:)` and `participantName(_:workerCount:)` in `Sources/KajoVM/Headless.swift` write each stop kind's last parker and how it parked, `longest_wait` in `scripts/shell-report.py` reads them for `--bar`, and `Tests/KajoVMTests/Workers/StopsByKindTests.swift` holds the test. Since gate speed (2026-11-13, `docs/modules/gate-speed.md`) `kajo test --test <Class>>selector>... --list` selects and lists tests by exact name (`TestRunner casesFilter:tag:tests:`), `KernelTestParts` in `Tests/KajoCompilerTests/KernelImageTests.swift` runs the kernel's tests as weighted parts in parallel VMs (`KAJO_KERNEL_TEST_PARTS`, two by default), `Tests/KajoVMTests/Native/NativeCache.swift` is the disk cache of compiled native test modules (`.build/native-test-cache`, `KAJO_NATIVE_CACHE=off|<dir>`), `scripts/fuzz-gate.sh <seconds> <out> <targets>` is the fuzz gate over `fuzz.sh --build` and `--run`, `gates-lib.sh` has `gl_skip` and `gl_weekly_ab_base`, `weekly.sh --gates` prints the weekly's steps, and `ToolsProbe class>>remoteState` is the reconnect test's diagnostic. Since the stall tests' follow-up (2026-11-14) `MarkingShared.slowdown` and `VM.setMarkerSlowdown(_:)` let a test change the marker's slowdown while it runs, `VM.markerThreadSample`, `stallsNow` and `markingCycleNow` read the collector without a stop, and `StallDiag` in `Tests/KajoVMTests/Marking/AllocationStallTests.swift` (`wait`, `waitProgress`, `unslow`, the `stall-diag` lines and each test's body time) is how a stall test waits and explains itself. Since Symbol interning without a stop (2026-11-15, `docs/modules/symbol-interning.md`) `Machine.internSlow`, `growBucket`, `makeWhole` and `discardSymbol` in `ObjectModel/Strings.swift` are the insert under `internLock` (beside `InternState` in `Workers/VMState.swift`), `verifySymbolTable` and `verifyInternLockFreeAtStop` in `ObjectModel/Symbols.swift` its verifiers, `models/Sources/SymbolInterningModel/` its model (`docs/models/symbol-interning.md`), the stop kind `intern` and the run line's intern counters read 0, the test switches are `internNoKeepAlive`, `internNoSecondLookup` and `internPublishBeforeFill`, `Tests/KajoVMTests/ObjectModel/SymbolInterningTests.swift` holds the tests and the random programs have an intern step. Since gate speed's follow-ups (2026-11-15) `DevClient>>requestTimerAfter:do:`, `cancelRequestTimer:`, `armTimeoutFor:` and `reopened` with `DevClient class>>sendLimit` are the request timeout across a reconnect (`FakeDevClient` records and fires the timers), `BytecodeGenerator>>literalIndex:` keeps `literalBuckets` by `BytecodeGenerator class>>literalKey:` past 32 literals, and in `AllocationStallTests.swift` `ringSlowdown`, `fullHeapMiB` and `StallDiag`'s progress (young collections included) are the stall tests' sizes and waits. Since AOT 2 (2026-11-15, `docs/modules/aot-product.md`) `AOTOptions` in `Sources/KajoAOT/Generator.swift` holds the size levers (`kajo aot --hot`, `--[no-]send-helper`, `--[no-]shared-tails`, `--[no-]cold-minsize`, `--subset`, `--no-subset`, `--full`; the default is the product's configuration and `excluded.txt` names what a subset left to the interpreter), `NativeModule.linkedInMainImage` in `Native/NativeBinding.swift` finds a module linked into the app through the section `__DATA_CONST,__kajo_native`, `ShellVM.nativeBindReport` and `nativeGenerated` feed the launch report's `native=` line (`Sources/KajoApp/Application.swift`), a generated project has `scripts/build-native.sh` and the setting `KAJO_NATIVE` (`kajo new --native`), `scripts/native-check.sh` runs each native gate in the product's configuration and in `--full`, `new-check.sh` has the `-native`, `-native-again`, `-native-truncated` and `-native-stale` rows, `KAJO_AOT_OPTIONS` passes generator options to the native random programs, and `Tests/KajoVMTests/Native/AOTProductTests.swift` holds the levers' tests. Since native by default (2026-11-16, `docs/modules/native-by-default.md`) `AppProjectSpec.native` defaults to `true` and a generated project has `KAJO_NATIVE: YES`, `NewArguments.parse` in `Sources/KajoGenerator/Generator.swift` reads `kajo new`'s arguments (`--no-native`, `--native` still accepted), `Sources/KajoApp/Frames.swift` holds `FrameWindow` and `FrameAccount` so that `kajo-frames=` prints a frames line in a Release app too, a generated `scripts/build-native.sh` names `KAJO_NATIVE=NO` when its step fails and removes the libraries of keys no platform links, and `new-check.sh`'s plain Release rows are the native ones with the `-off` rows (`KAJO_NATIVE=NO`) as their negative control and `macos-release-changed` for the pruning. Since the interning tests' follow-up (2026-11-16, `docs/modules/interning-tests.md`) `internConcurrently(_:_:processes:gate:)` in `Tests/KajoVMTests/ObjectModel/SymbolInterningTests.swift` starts a round's Processes at a gate (the kasm method `internAll:arrivals:index:` in `internAllSrc`), the two race tests pass `gate: true` and print their body's own time. Since the main worker always offloads (2026-11-17, `docs/modules/main-offload.md`) `YoungMode` has the two cases `stw` and `offload` and `YoungMode.refusal(_:)` is the one refusal of any other name (`kajo run --young stw|offload`, the shells' `young=`), `MainThreadCollections` in `YoungCollection/YoungState.swift` and `mainThreadYoungReport` in `Headless.swift` write the run line's `ycOnMain*`, `ycHost*` and `ycMainCollectorWait*` (the shells' `gc_` keys and `main_collector_wait_max_ms`), the counter `youngOnMainFailures` is the check that worker 0 collected nothing while the collector thread ran, the test switch `mainCollectsItsOwnNursery` is its broken variant, the model has the configurations `ownershipOffloaded`, `shell-matrix.sh` runs `stw offload` (147 rows), `shell-report.py --bar` has the columns young on the main thread and the host's nursery and lists an unknown young mode as UNKNOWN, `Tests/KajoVMTests/YoungCollection/MainOffloadTests.swift` holds the tests and the random programs' configurations are `backgroundCollection` and `exhaustedReserveOffload`. Since main flips (2026-11-17, `docs/modules/main-flips.md`) `shell-matrix.sh` has the part `mainload` (the storm with `mainalloc=` and `mainwork=0` under `offload` and `stw`, `MAINALLOC` and `MAINWORK`, 153 rows a matrix), `shell-report.py` has `mainload_tables`, `flips_waits` (the `--bar` columns main flips and main waits for the collector) and `unknown_files` (a row file it does not know is tabulated as UNKNOWN), the scenario's result line carries `mainalloc=` and `mainwork=`, and a change to either script owes `check-tier-test`. Since Types 1 (2026-11-17, `docs/modules/types-1.md`) `Parser.parsePattern`, `TypeNode`, `expectTypeEnd`, `parseClassType` and `parseTypedVariables` in `Sources/KajoCompiler/Syntax.swift` read Strongtalk-style types in a method's pattern and a class definition (the same methods in the kernel's `Parser`, with `kernel/Compiler/TypeNode.class.st`, `MethodNode>>argumentTypes` and `resultType`, `Scanner class>>patternEndIn:` and `Parser class>>patternOf:`), both Tonel readers and `TonelWriter>>headerOf:` take and write `#typeParameters`, `#superclassType` and a type after a name in `#instVars`, `ClassTypes` in `Smalltalk`'s `classTypes` table (`typesOf:`, `noteTypes:of:`, `recordClassTypes:`) holds the class-level types as text in every image but a release build's, code generation reads no type, 27 kernel class files carry the slice's 577 signatures inline (`experiments/optional-types/scripts/inline.py`), `SourceColorer` colours a type, `Tests/KajoCompilerTests/TypesTests.swift` (`KAJO_TYPES_OUT`) and `kernel/Tests/TypeSyntaxTest.class.st` hold the tests, the compilers' corpus has 186 entries and the syntax fuzzer four typed seeds. Since Types 2 (2026-11-18, `docs/modules/types-2.md`) `types/` is the type checker's package (`Checker/`, `Live/`, `Model/`, `Tests/` and `DevSession.extension.st`, the `diagnostics` request and the `diagnostics.changed` event), built into an image by `kajo build-image --with types` (`just dev-image` and a generated app's Debug image; never a release image, which `new-check.sh` asserts with `checker_classes` and `signature_text`); a signature without a method is a Tonel method entry with no body in both readers and `TonelWriter`, kept in `ClassTypes` (`Behavior>>signature:classified:`); `Smalltalk changeListener:`, `noteChange:of:in:` and `changesDuring:` are the kernel's change hook, `TypeService` (`start`, `startCheckingAll:`) the live recheck on a background Process, `experiments/optional-types/scripts/place45.py` placed the 45, and `Tests/KajoCompilerTests/SignatureTests.swift`, `types/Tests/` and `~/kajo-scratch/types-2/scripts/broken.sh` hold the tests and the broken variants. Since the Delay fix (2026-11-18, `docs/modules/delay-outlives-vm.md`) `VMLife` in `Processes/External.swift` is the cell every `VMRef` and Delay timer holds (`whileLive`, `armTimer`, `timerFired`, `end`), `pushExternal` the push a VM thread calls directly, `VMEndReport.timersPending` and `undeliveredSignals`, `VM.lateSignals` and `VM.timersPending` the counters, `VMTestSwitches.lateSignalsIgnoreEnd` the broken variant (`KAJO_BROKEN_DELAY_END=1`, by hand) and `Tests/KajoVMTests/Processes/DelayEndTests.swift` the tests. Since shell-close (2026-11-18, `docs/modules/shell-close.md`) `ShellVM.close()` destroys at once and answers a `ShellCloseReport` (`Sources/KajoVM/Shell/Shell.swift`; `DevTarget.close()` answers it, `kajo run --protocol` prints a line when signals were undelivered), `closeObserver`, `afterShutdownForTests` and `brokenOldWaitSeconds` (`KAJO_BROKEN_SHELL_CLOSE=1`, by hand) are its test seams and `Tests/KajoCompilerTests/ShellCloseTests.swift` its tests. Since closed-shell-calls (2026-11-18, `docs/modules/closed-shell-calls.md`) `ShellVM`'s closed flag is an `Atomic<Bool>`, `checkOpen(_:)` is the check at the top of every member that enters the VM or the image, `refusal(_:)` answers its message ("ShellVM.<call> after close") or nil, `post`, `postRequest`, `queuedEvents` and `queuedRequests` stay unchecked, and `Tests/KajoCompilerTests/ClosedShellCallsTests.swift` holds the guard test, the table test over the source (`shellVMChecked`, `shellVMExempt`, `shellVMDelegating`) and the hand-run `aCallAfterCloseByHand` (`KAJO_CLOSED_SHELL_CALL`). Since Types 3 (2026-11-19, `docs/modules/types-3.md`) `DevClient>>refuses:` and `noteRefusal:of:` remember for a session a kind the target answered as an unknown request, `BrowserModel`'s diagnostics category (`askDiagnostics`, `diagnostics`, `diagnosedSelectors`, `diagnosticsChanged:`, `marks`, `sourceEdited`) and list category (`listDiagnostics:`, `askList`) hold the class-scope request, the marks' states and the diagnostics list, `BrowserWindow>>diagnosticStylesIn:` with `BrowserWindow class>>diagnosticStyle` and `diagnosticMark` draw them, the Smalltalk menu has Type diagnostics of the class (⇧⌘E) and of the image (⇧⌘D), `method.source` answers a signature without a method (`signature` true), `TypeService class>>keysOfClass:` is the class scope's keys, `FakeDevClient` answers and emits the `diagnostics` request and event, and `theBrowserMarksADiagnosticAndFollowsTheFix` in `Tests/KajoCompilerTests/ToolsTests.swift` is the real-target test. Since the third review's small fixes, part 1 (2026-11-21, `docs/modules/review-3-small-fixes.md`) `Headless.Options.verify` is a `Bool?` (nil is the build's level; `verifies`), `kajo run` and `kajo test` take `--verify` and `--no-verify` and print `verify=on|off` and `verifies=N` (`kajo test`, `KernelTestParts`, `ShellVM` and the stall tests' helper stay off until the make primitive's fault is fixed), `transcriptText(ofLine:)` in `Sources/KajoVM/Shell/TranscriptLine.swift` is the one transcript sink's test, `ProtocolClient.lateReplies` counts replies dropped after their request gave up, `ClientHost`'s timers run on the serial queue `kajo-client-timers`, `DevClient` has `replyCount`, `repliesOf:`, `outageCount`, `latenciesDropped`, `outagesDropped` and `DevClient class>>logBound`, `DevSession` keeps `objectHandles` beside `handles`, `DebugStop>>variablesOf:` keeps a stop's frame variables per method, `Monitor` has an owner and `abandon:`, `Tests/KajoCompilerTests/Review3SmallFixesTests.swift` and `Fixtures/monitor/` hold the tests, and `ToolsProbe class>>remoteDebuggerState` with `HostLog` in `ToolsTests.swift` are the reconnect test's diagnostics. Since the verifier's two faults (2026-11-21, `docs/modules/verifier-faults.md`) `MethodHeap.storeLiteral` in `Loader/MethodBuilding.swift` is the store of a literal into a made method's frame (the make primitive's `LiveMethodHeap` through the barrier, `BarrierSite.methodLiteral`; the image build's raw), `placeKept` in `Nursery/Scavenge.swift` scans again the young holders after kept bodies moved across nurseries (the counter `keptAcrossHolders` on the run line), `describeEntry` and `scavengeHistory` in `Nursery/NurseryVerifier.swift` write what each entry of a remembered-set failure is, `ParticipantStats.movedAcross` the moves it names, the test switches are `keptAcrossNurseries` and `keptAcrossWithoutRescan`, `kajo test` verifies at the build's level, `KernelTestParts` and the stall tests' helper verify in a release build and print `kernel part N: verify=on|off verifies=N`, the gates `kernel-test` and `tools-test` say `--no-verify` (`scripts/gates-lib.sh`), `ShellVM` stays off, and `Tests/KajoVMTests/Nursery/VerifierFaultsTests.swift`, `Tests/KajoCompilerTests/VerifierFaultsKernelTests.swift` and `Fixtures/verifier-faults/` hold the tests. Since the third review's small fixes, part 2 (2026-11-22, `docs/modules/review-3-small-fixes-part-2.md`) `VerificationLevel` in `Workers/VMConfig.swift` (`off`, `stops`, `all`; `build`, `withoutHeap`, `apply`) is the one place a verifier switch is set from, `Headless.Options.verify` is a `VerificationLevel?`, `kajo run` and `kajo test` take `--verify-level off|stops|all` and print `verify=off|stops|all`, `barrierWordIndex` in `Marking/MarkingState.swift` is the native layout's `FLAG_BARRIER_WORD`, the generator writes frame indexes from `Frame` and `_Static_assert`s of `KResume`, `KGroup` and `KModule` against `ResumeOffset`, `GroupOffset` and `ModuleOffset` (`Native/NativeBinding.swift`), `smallFloatArith` in `ObjectModel/Numbers.swift` with `smallFloatSpecial` (`Interpreter/Special.swift`) and `floatPrimitiveQuick` (`Interpreter/Send.swift`) answer a SmallFloat operation before any register save, `integerArith` builds no `BigInt` unless an operand is a LargeInteger, the run line has `smallFloatAnswers`, `largeArithCalls`, `specialSendTier` and `floatsBoxed`, the test switch is `noSmallFloatPath`, `weakOnlyCopies` (`YoungCollection/Collect.swift`, `weakFrom` and `classifyWeak`) is on the run line, in the shells' rows, in `kajo test`'s summary and the devsession line beside `ycPromoted`, and `Tests/KajoVMTests/SwitchTableTests.swift` (a test switch with no row fails), `VerificationLevelTests.swift`, `Native/NativeLayoutTests.swift`, `ObjectModel/SmallFloatPathTests.swift` and `YoungCollection/WeakOnlyCopiesTests.swift` hold the tests. Since the tools test's fault (2026-11-22, `docs/modules/tools-test-fault.md`) `Behavior>>compile:classified:` records a method's source and category before it installs the method and takes them back if the install unwinds, `ClassBuilder`'s `primRedefine:` with its records and `primDefineClass:` with `noteDefinition:` each run inside one `Smalltalk registry:` block, `kernel/Tests/SourceRecordTest.class.st` with `SourceRecordSample` holds the forcing tests, `ToolsProbe class>>stops` prints every standing stop with its frames in the tools tests' failure lines (`LocalTools.standingStops`, and `probe` says "did not end"), and `KAJO_TOOLS_HOLD_INSTALL=<ms>` forces the fault in the tools test by hand. Since the weekly run's two failures (2026-11-24, `docs/modules/weekly-1123-failures.md`) `LocalTools.until` in `Tests/KajoCompilerTests/ToolsTests.swift` fails on 60 s with no request pending and no reply dispatched (`ToolsProbe class>>activity`) or after 300 s in all, and its failure line says which, the wait, the probes, the longest probe and each clause from a `...Why` companion probe (`definedInTagWhy:`, `readyWhy`, `tagProbeRemovedWhy`; `explains:`; "why none" for a probe without one), the tag test prints `tools-tags <step> s= t=` per step and `tools-tags replies` (every round trip), `KAJO_TOOLS_HOLD_LOOP=<ms>` (`ToolsProbe class>>holdLoop:`) forces the tag test's failure by hand, and `theMainWorkerNeverStallsAndItsFallbacksNameIt` ends when its ring ends or after 120 s (600 s under the sanitizer) with no progress of the collector, printing `stall-diag main` with `MainTurns` and `fallbackCauses`. Since the weekly margins (2026-11-24, `docs/modules/weekly-margins.md`) `Tests/KajoVMTests/Margins.swift` and `Tests/KajoCompilerTests/Margins.swift` hold the helper (`printMargin`, `printLargestMargin`, `marginLine`, `MarginKind`: `deadline`, `quiet`, `ceiling`, `time`) that prints `kajo-margin name= kind= value= bound= unit=` when a wait ends, 141 sites print through it (`eventually`, `waitAllTerminated`, `drive`, `LocalTools.until` and `probe`, `StallDiag`, the protocol clients' `open`, `request` and `send` through a `margin:` argument), `ToolsProbe class>>longestReplies` gives the longest round trip per request kind against the request timeout (`tools.roundtrip.<kind>`, printed at `LocalTools.close()`), `scripts/margins.py <dir> [--previous <dir>]` (`just margins`) tabulates them per gate with THIN at 0.8 and PAST at 1, the gates' own times against their bounds and the UNKNOWN, repeated, absent and gone names, exit 0 whatever it finds, its fixtures are `Tests/KajoCompilerTests/Fixtures/margins/` (`expected.md` byte for byte in `check-tier-test.sh`, `sample-line.txt` read by both helpers' tests), `gl_gate`'s start line ends `bound=<n>s`, `gl_weekly_previous_dir` names the last finished weekly run, `weekly.sh` writes `## Margins` in `summary.md` and `check-tier.sh` writes `margins.md` and prints it. Since check time (2026-11-27, `docs/modules/check-time.md`) `scripts/test-bundles.sh <out-prefix> [options]` runs the suite as shards (its outputs in `<out>/bundles/`, `KAJO_SWIFT` a stand-in for its test), `Tests/KajoCompilerTests/TestSize.swift` holds (there is no such file under `Tests/KajoVMTests`: no VM test is sized) `KAJO_TEST_SIZE`, `sized`, `.weeklyUnderSanitizer`, `sizedTests` and the table test (the line `kajo-test-size size= sized=`), `KernelTestParts.weeklyUnderSanitizer` names the three kernel tests a tier's sanitizer gate leaves out and the parts are three, `scripts/broken-variants.sh <out>` is the gate `broken-variants` (seven variants, each `ok` or not as recorded), `DevProtocol class>>requestCount` counts the requests for `session.open`, and the tools tests print `tools.reply.<kind>` (a reply's arrival against the request timeout) beside `tools.roundtrip.<kind>` (a time). Since the VM's known faults (2026-11-27, `docs/modules/known-faults.md`) `DelayLateness` in `Processes/External.swift` (in `VMLife`'s state; `VM.delayLateness`) is on the run line as `delaysFired`, `delayLateMeanMs`, `delayLateMaxMs`, `delaysLate10ms` and `delaysLate100ms` and in `kajo test`'s and each kernel part's line, `Machine.bucketAtLargest` in `ObjectModel/Strings.swift` is the wait at a full symbol-table bucket (`StallResource.symbols`, `FullCause.symbols`; the run line's `stallsSymbols`, `stallSymbolsMs`, `fallbacksSymbols`; the test switches `symbolBucketMax` and `symbolFullFailsAtOnce`), `frameHolding` in `ObjectModel/LiveClasses.swift` names the Process and method in primitive 147's refusal, `kernel/Collections/WeakIdentityTable.class.st` holds retired sources (`Smalltalk retireSourceOf:`, `retiredSourceCount`) and the frame variables per method (`Compiler class>>frameVariablesOf:`, `findFrameVariablesOf:`), `TypeService` has `errors`, `lastError` and `isAlive`, and `Tests/KajoVMTests/ObjectModel/SymbolTableFullTests.swift`, `Tests/KajoVMTests/Processes/DelayQueueTests.swift` (`delay.globalQueueFull`), `kernel/Tests/KnownFaultsTest.class.st` with `KnownFaultsSample` and `TypeServiceTest>>testAnErrorInARecheckIsCountedAndTheServiceGoesOn` hold the tests. Since gate reliability (2026-11-27, `docs/modules/gate-reliability.md`) `Sources/KajoVM/Shell/CloseWait.swift` holds `ShellLiveProcess`, `VM.liveProcesses(frames:)`, `terminateLive`, `terminateAllAndWait(quietNs:)` and `endAllProcesses` (the end of `kajo test` and of a resumed run), `ShellCloseReport` has `liveProcesses` and `lateProcesses`, `ShellVM` has `closeQuietSeconds`, `expectsLiveAtClose`, `liveAtCloseHook` and the broken variant `brokenUntimedWait` (`KAJO_BROKEN_CLOSE_WAIT=1`, by hand), `KAJO_CLOSE_TRACE=1` prints a close's wait, `gl_tagged` and `gl_leftovers` in `scripts/gates-lib.sh` find a gate's processes by `KAJO_GATE_TAG`, `randomScavengesNative` is the native random programs' tally, and `Tests/KajoCompilerTests/CloseWaitTests.swift` holds the tests. Since the Rust review (2026-11-28, the owner: would the runtime be safer, easier to implement, easier to port or better checked in Rust, and are its libraries better; one reader, nothing built or measured) `docs/reviews/2026-11-28/rust-review.html` holds the report (an HTML page with a glossary; its six proposals are rows of `docs/PLAN.md`) and `docs/decisions/59-rust-review.md` the decision and the two answers given after it. Since the descriptor module (2026-11-28, `docs/modules/descriptor.md`) `Sources/KajoDev/Descriptor.swift` holds `Descriptor`, the one owner of a file descriptor number in the protocol code (`read(into:)`, `write(_:)`, `waitReadable`, `waitWritable`, `accept(label:)`, `shutdown`, `setOption`, `withNumber`, `whileHeld`, an idempotent `close()`; `Descriptor.socket`, `listeningSocket` with its wake pipe, `pair`; `closeCount`, `systemCalls`, `inWindow`, `numberForTests`, `Descriptor.leaked` and `leakedByLabel`), `openStream` and `connectTCP` answer one, `Connection`, `ProtocolClient` and `ClientConnection` hold one, `ProtocolServer.listener` is the listening socket with the test switches `beforeAccept`, `listeningNumberForTests` and `acceptLoopEnded`, and `Tests/KajoCompilerTests/DescriptorTests.swift` holds the tests, `aStoppedServersAcceptLoopNeverTakesANewServersConnection` and `DescriptorRuleTests` (the test that reads the sources, with `descriptorExemptions`). Since the core's foundations (2026-11-29, `docs/modules/foundations.md`) `Sources/KajoVM/Platform/` holds every call the core makes to the operating system and is the only place of the core that imports Darwin, MachO or CommonCrypto: `Locks.swift` (`PlatformMutex`, `PlatformCondition`, `makeMutex`, `makeCond`, `freeMutex`, `freeCond`, `PoolLock`, and `LockedState<State>` with `withLock` and `withLock(waitingOn:until:_:)`, used by `VMState.errors`), `Threads.swift` (`PlatformThread`, `ThisThread`), `Priority.swift` (`ThreadPriority`, a four-byte struct, and `ThreadPriorityOverride`), `Clock.swift` (`ticks`, `nanoseconds`, `Clock.uptimeNs`, `threadCPUNs`, `wallNs`), `Sleep.swift`, `Telemetry.swift` (`ThreadTelemetry`, `CoreTime`, `thermalStateNow`), `Memory.swift` (`VirtualMemory`, moved from `ObjectMemory/VirtualMemory.swift`, with `Bytes` and `CHeap`), `NativeLoading.swift`, `Files.swift` (`PlatformFiles`), `Digest.swift` and `Environment.swift`; `ObjectMemory/HeapAtomics.swift` holds `atomicWord` and `atomicByte`, the one binding of heap memory to `Atomic`, the written rule for it and the fifteen `atomicProbe...` functions whose instructions `scripts/check-hot-path-arc.sh` checks (its check 4); `Tests/KajoVMTests/PlatformRuleTests.swift` reads the core's sources (`platformOnlyNames`, `foundationFiles`; the line `platform-rule files= platform= findings= foundation=`) and `Tests/KajoVMTests/Workers/LockedStateTests.swift` holds the lock type's tests. Since the seeded scheduler (2026-11-29, `docs/modules/seeded-scheduler.md`) `Sources/KajoVM/Platform/Seeded.swift` holds the scheduler (`Seeded.run(seed:options:_:)`, `SeededOptions`, `SeededStrategy`, `SeededOutcome` with `line`, `SeededScheduler`, `SeededThread`, `Seeded.atomicPoint`, `seededRefuses`) and `Platform/SeededPlatform.swift` the seeded forms of `PlatformMutex`, `PlatformCondition`, `PoolLock`, `PlatformThread.create` and `join`, `Sleep` and the clock, both wholly under `#if KAJO_SEEDED`, with the default definitions in `Locks.swift`, `Threads.swift`, `Sleep.swift` and `Clock.swift` under `#if !KAJO_SEEDED`; `HeapWordRef` and `HeapByteRef` in `ObjectMemory/HeapAtomics.swift` are what `atomicWord` and `atomicByte` answer (`SeededHeapWord` and `SeededHeapByte` in the seeded build); `perturb` (`Workers/Poll.swift`) and `startDelay` (`Processes/External.swift`) each have one seeded line; `scripts/seeded.sh` is the gate (`just seeded`; `KAJO_SEEDED_SCRATCH`, `KAJO_SEEDED_DEFAULT`); `Tests/KajoVMTests/Seeded/` holds `SeededToyTests.swift` (`Toy`, `toySpawn`, `KAJO_SEEDED_BYHAND=unregistered`), `SeededVMTests.swift` (`smallestVM`, `seededRandom`, `seededWait`, `seededStop`, `randomProgramsAgreeUnderSeeds`; `KAJO_SEEDED_PROGRAMS`, `KAJO_SEEDED_SCHEDULES`, `KAJO_SEEDED_COST`), `SeededVariantTests.swift` (`SeededVariant`, `variantGateSeeds`, `variantBudget`; `KAJO_SEEDED_SEARCH=<variant>|all`, `KAJO_SEEDED_SMOKE`) and `SeededReplayTests.swift` (`KAJO_SEEDED_REPLAY="variant= seed= broken=1"`, `"program= config= schedule="` or `"toy= seed="`), each empty in the default build, and `Tests/KajoVMTests/SeededRuleTests.swift` reads the sources (the line `seeded-rule files= findings=`). Since the headless VM on Linux (2026-11-29, `docs/modules/linux.md`) `Sources/KajoVM/Platform/` holds each system's forms: Darwin's where they were, under `#if canImport(Darwin)`, and Linux's in `LinuxLocks.swift`, `LinuxThreads.swift` (the port table under `LockedState`, `gettid` by `@_silgen_name`), `LinuxPriority.swift`, `LinuxClock.swift`, `LinuxMemory.swift` (the double mapping by `shm_open`), `LinuxTelemetry.swift`, `LinuxFiles.swift`, `LinuxNativeLoading.swift` and `LinuxDigest.swift`, each wholly `#if canImport(Glibc)`, with `SHA256.swift` compiled on both; `Sources/KajoDev/LinuxSockets.swift`, `Sources/KajoGenerator/LinuxGenerator.swift` and `Sources/kajo/Linux.swift` are the Linux halves outside the core; `Package.swift` leaves the Apple targets, `KajoCompilerTests` and the four fuzzers out on Linux; `scripts/linux.sh` and `scripts/linux-inside.sh` are the gate (`KAJO_LINUX_PIECES`, `KAJO_LINUX_OUT`, `GL_LINUX_PIECES`; the build directory `.build/linux`; the pieces `build`, `golden`, `kernel-test`, `vm-tests`, `vm-tests-load`, `tsan`, `tsan-load`, each ending `linux-piece <name> rc= s=`); `Tests/KajoVMTests/LinuxRows.swift` holds `linuxRows`, `linuxFindings`, the traits `.notOnLinux` and `.linuxFinding` and `LinuxRowsTests` (the line `kajo-linux-rows rows= findings=`), `LinuxTestShims.swift` the tests' Darwin names on Linux, `PlatformTests.swift` the platform types' tests on both systems, and `PlatformRuleTests` reads both systems' branches (the line `platform-branches darwin= glibc= findings=`). Since the Delay queue (2026-11-30, `docs/modules/delay-queue.md`) `VMLife.processDelays` in `Sources/KajoVM/Processes/External.swift` is the one serial queue of the process (`kajo-delays`, user-initiated) on which `startDelay` arms every VM's Delay timers through `VMLife.delays`, `VMTestSwitches.delaysOnGlobalQueue` is the broken variant (the default global queue again; its row in `SwitchTableTests`), and `Tests/KajoVMTests/Processes/DelayQueueTests.swift` holds `FullGlobalQueues` (48 spinning blocks and a canary on each of the five global queues; the line's `spinning=` per queue and `canariesRan=`) and the serialized suite `GlobalQueuesFull` with `aDelayFiresWhileTheGlobalQueueIsFull`, `theBrokenVariantsDelayWaitsForTheGlobalQueue` and `manyVMsEachGetTheirDelaysWhileTheGlobalQueuesAreFull` (the margins `delay.globalQueueFull`, `delay.brokenVariantAfterRelease` and `delay.manyVMsGlobalQueuesFull`); `linuxFindings` has two rows and the Linux gate's VM pieces read `findings_skipped=2`. Since `just arc-check` names what it did not find (2026-11-30, `docs/decisions/65-arc-check-names.md`) `scripts/check-hot-path-arc.sh` keeps the set of wanted names it found (`seen` for the functions, `pseen` for the atomics probes), prints `names: <found> of <wanted> found (<symbols> symbols of <functions> functions, <n> of 15 atomics probes)` and a `NOT FOUND: <object> <name>` line for each missing name, and exits 2 on one; `KAJO_ARC_PLANT=<Object>:<name>` adds one wanted name for a run (the failure path by hand). Since a gate's script owes its gate (2026-12-02, `docs/decisions/67-gate-scripts.md`) `script_owes` in `scripts/check-tier.sh` is the table of what each file under `scripts/` owes (gates, or `none`), the arrays `owed` and `unknown` carry it to the gate list, `GL_AB_BASE` and `GL_UDID[iphone]` are set whenever `ab` or `matrix-iphone` is in the list, and `scripts/check-tier-test.sh` checks each owing script's gates, that every tracked script has a row and that a planted one without a row is said (204 checks); `~/kajo-scratch/ab-second-side/` holds the A/B's second-side measurement (`measure.sh`, `measure-2.sh`, the rules with their times, a bench file and a table for each arm). Since the Delay row (2026-12-03, `docs/modules/delay-row.md`) `ShellVM.collectorReport` carries `Headless.delayLatenessFields` (the rows' `gc_delaysFired`, `gc_delayLateMeanMs`, `gc_delayLateMaxMs`, `gc_delaysLate10ms`, `gc_delaysLate100ms`), `ShellVM.onDelayQueue(timeoutNs:_:)` runs a block on the Delay queue (a checked member), `ShellBench class` has the tickers (`startTickers:ms:priority:burst:`, `stopTickers`, `tickersEnded`, `tickerReport`), the scenario takes `tickers=`, `tickms=`, `tickpri=` and `tickburst=` and its result line has the `tick*`, `delayq_*` and `delay_*` fields (`Sources/KajoShellCore/Scenario.swift`), `scripts/shell-matrix.sh` has the part `delays` (`TICKERS`, `TICKMS`, `TICKPRI`, `TICKBURST`; `delays.txt`), `scripts/shell-report.py` has `delays_of`, `delay_columns` and `delays_tables`, `Tests/KajoCompilerTests/DelayRowTests.swift` holds the test (the margins `delayRow.fired.*` and `delayRow.ended.*`), `scripts/check-tier-test.sh` has 213 checks, and `~/kajo-scratch/delay-row/leeway/probe.swift` is the timer probe (`asyncAfter`, leeway 0 and strict, by hand). Since the Linux small faults (2026-12-03, `docs/modules/linux-small-faults.md`) `serveTarget` in `Sources/kajo/main.swift` runs the target inside `withExtendedLifetime(sources)`, `Tests/KajoCompilerTests/ServeSignalTests.swift` holds the Mac's test (a debug `kajo` beside the bundle, a Unix socket; the margins `serve.signal.tokenLine` and `serve.signal.exit`), `scripts/linux-inside.sh` has the piece `stop`, `loopsAlive` and the end line's `test_size=` and `loops_alive=`, `scripts/linux.sh` the `-e` arguments (`envs`), `scripts/check-tier-test.sh` has 219 checks with a stand-in `docker`, and `~/kajo-scratch/linux-small-faults/verify/mac-release.sh` is the main session's probe of the Mac's release `kajo`. Since the seeded points (2026-12-03, `docs/modules/seeded-points.md`) `Sources/KajoVM/Workers/VMWords.swift` holds `VMWord`, a typealias of `Atomic` in the default build and `SeededVMWord` (a point of kind `word` before every non-relaxed operation, compare-exchange and exchange) in the seeded build; the ten taken words are declared `VMWord` (`VMState.epoch`, `WorkerShared.epoch`, `hazard0` and `hazard1`, `VMState.hazardsHeld`, `YoungState.collecting`, `afterH1` and `scanWords`, the flag line `VMState.flag` with the barrier word, `NurseryState.rem`, `MarkingState.rootScans`) with the pointers and parameters that carry them; `Platform/Seeded.swift` has `SeededPoint.word`, `SeededOptions.vmWordPoints`, `Seeded.wordPoint` and `SeededOutcome.kinds` with `count(_:)`; `Tests/KajoVMTests/SeededRuleTests.swift` holds `CoreWordRuleTests` with `coreWordTable` and `CoreWordRow` (the line `core-words files= declarations= points= problems=`), `PlatformRuleTests` refuses a `VMWord` bound with `assumingMemoryBound` and checks its layout, `Tests/KajoVMTests/Seeded/SeededWordTests.swift` holds the word points' tests, `SeededVariant` has `secondHandshake` and `handshakeStackScan`, `KAJO_SEEDED_WORD_POINTS=off` turns the new points off for a search and `KAJO_SEEDED_BUDGET` sets a search's seeds by hand; `~/kajo-scratch/seeded-points/part1/` holds the inventory (`InventoryShadow.swift` in `scripts/`), the rule and the models' runs under sequential consistency. Since the offloaded-collection test's order (2026-12-03, `docs/decisions/71-offload-test-order.md`) `anOffloadedCollectionFindsACrossNurseryHolder` in `Tests/KajoVMTests/YoungCollection/YoungCollectionTests.swift` waits for the first verifier run before it opens its second collection; `~/kajo-scratch/offload-test/` holds the rule and its addendum, the probe (`probe/Probe.swift`, never committed), the container scripts (`scripts/linux-probe.sh`, `linux-count.sh`, `mac-probe.sh`) and their outputs (`out/`). Since the A/B's second side, interleaved (2026-12-03, `docs/decisions/72-ab-interleaved.md`) `~/kajo-scratch/ab-interleaved/` holds the rule with its time, `measure.sh` (four arms, the order rotated each run), the four arms' bench files and tables, `read.py` with `read.txt` (the rule's checks, the table, the outcome) and `beside-start.txt` and `beside-end.txt` (what ran beside it). Since the seeded scheduler's strategy, measured (2026-12-03, `docs/decisions/73-seeded-strategy.md`) `~/kajo-scratch/seeded-strategy/` holds the rule with its time, `tree/` (a copy of the tree with the probe suite `SeededStrategyProbe` at the end of the variants' test file and the option `pctYieldLowers` in `Seeded.swift`, neither committed; `KAJO_STRATEGY_ARM=A..I`, `KAJO_STRATEGY_SEEDS`), `scripts/build.sh` and `arms.sh`, `out/arm-A.txt` to `arm-I.txt`, and `read.py` with `out/read.txt`; `docs/modules/seeded-walk.md` is the brief of the change. Since the strict Delay timer (2026-12-03, `docs/modules/strict-delay-timer.md`) `DelayTimerForm` in `Sources/KajoVM/Workers/VMConfig.swift` (`now`, `strict`, `percent`; `name`, `init(name:)`, `refusal`, `leewayNs`) and `VMConfig.delayTimer` name how a Delay's timer is armed, `VMLife.timerForm`, `hold(_:)`, `noteSource(made:)` and `sourceCounts` with `DelayTimerSource` in `Processes/External.swift` hold a source form's timer source from its arming until it fired, `Headless.Options.delayTimer` (a name), `kajo run --delay-timer`, `kajo test --delay-timer` and the shells' `delaytimer=` choose the form, `ProcessUsage` in `Sources/KajoShellCore/Telemetry.swift` reads the wake-ups, `Tests/KajoVMTests/Processes/DelayTimerTests.swift` holds the tests, and `~/kajo-scratch/strict-delay-timer/` holds the rule with its time (`part1/rule.txt`, `rule-time.txt`), `scripts/decide.py`, `part1.sh` and `table.py`, each machine's blocks (`part1/<machine>/A.txt`, `B.txt`, `L.txt`, the Mac's `X.txt`), `part1/decision.txt`, the timer probe (`probe/`), the broken variants (`broken/`), the tier's `check/`, the iPad's matrix (`matrix-ipad/`) and the main session's readings (`verify/`). Since the seeded walk (2026-12-03, `docs/modules/seeded-walk.md`) `Seeded.defaultStrategy` in `Sources/KajoVM/Platform/Seeded.swift` is `randomWalk(keep: 0.9)`, in `Tests/KajoVMTests/Seeded/SeededVariantTests.swift` `variantGateSeeds` holds the seeds found under it, `SeededVariant.run(seed:broken:options:)` runs a variant with options given, the search (`KAJO_SEEDED_SEARCH`) runs every seed of its budget and prints `seeded variant= hits= of= first= strategy= vmWordPoints=`, and the suite `SeededHitCount` (`KAJO_SEEDED_HITS=<variant>|all`, `KAJO_SEEDED_KEEP`, `KAJO_SEEDED_FIRST`, `KAJO_SEEDED_SEEDS`; the line `seeded hits variant= words= strategy= k= firstSeed= seeds= hits= first= passed= others= steps_per_seed= unbroken_failing= unbroken_others=`) counts a variant's failing seeds over a range with the VM words' points on and off; `~/kajo-scratch/seeded-walk/` holds the rule with its time (`part1/rule.txt`, `rule-time.txt`) and its counts (`part1/out/`), the search (`search/search-all.txt`, `search-all-wordsoff.txt`, `hits-*-2001.txt`, `hits-vs-part1.txt`), the gate run before the tier (`gate-1/`), the broken variant (`broken/`), the code sections (`cmp/`, `cmp-76aa44c/`, `scripts/cmp.sh`), the tier's `check/`, and the main session's rule and reading on seeds 4001 to 6000 (`verify/rule.txt`, `read.py`, `read.txt`, `hits-0.5-4001.txt`, `hits-0.9-4001.txt`). Since the weekly run's two failures of 2026-12-07 (`docs/decisions/76-weekly-1207-failures.md`; nothing built) `~/kajo-scratch/weekly-1207/` holds the rule with its time (`rule.txt`, `rule-time.txt`), the symbol test's probe (`probe-a.diff`: the helper `lookupsDuringAnInsert` with its sleep from `KAJO_PROBE_DELAY_US` and a `probe-A` line a round, never committed; `a/delay-<us>.txt`, `a/readers-only.txt`), the ring's runs at both sizes (`b/runs.txt`, with the kasm files as run) and `read.txt` (both readings under the rule's clauses); `~/kajo-scratch/answers-1207/` holds the broken variant's counts in the kept runs. Since the weekly run's two thin tests (2026-12-07, `docs/decisions/77-thin-tests-1207.md`) in `Tests/KajoVMTests/ObjectModel/SymbolInterningTests.swift` the kasm methods `countFound:arrivals:index:done:ceiling:` (a reader: marks its slot of `arrivals`, looks up until slot 1 of `done` is set or its ceiling, leaves its lookups in its slot) and `internAll:after:thenMark:` (the inserter: waits for every arrival, inserts, sets `done`) replace `countFound:times:`, `lookupsDuringAnInsert` answers a `LookupRound` (`found`, `lookups`, `atCeiling`) and returns before it reads a result when its wait ran out, the test prints `intern-lookup variant=whole found= lookups= atCeiling=` and `broken variant internPublishBeforeFill: N lookups ... (of M across the insert)`, `KAJO_INTERN_LOOKUP_DELAY_US` delays the inserter's spawn and `KAJO_INTERN_LOOKUP_CEILING` sets the readers' ceiling (both by hand), `theBrokenInsertIsSeenWhateverTheDelayByHand` (`KAJO_INTERN_LOOKUP_ROUNDS=<n>`; the line `intern-lookup round= delay_us= found= lookups= atCeiling=`) counts rounds of the broken variant, and `fragmentationIsToldFromAFullHeap` in `Tests/KajoVMTests/Marking/AllocationStallTests.swift` prints `stall-diag fragmentation iters= off: fallbacks= stalls= cycles= unjustified= on: ...` on every run; `~/kajo-scratch/thin-tests-1207/` holds the rule with its addendum and its time (`rule.txt`, `rule-time.txt`), the rounds at each delay (`after/`), the runs alone (`release-20.txt`, `debug-5.txt`, `ceiling-1000.txt`, `frag-release.txt`, `frag-debug.txt`), `read.txt`, the first pass kept apart (`first-pass/`), the tier's `check/`, and the two runs by hand (`test-release.txt`, `linux-vm-tests.txt` with `linux-logs/`). Since the Cranelift experiment (2026-12-07, `docs/decisions/78-cranelift-backend.md`; nothing under `Sources/` changed) `experiments/cranelift-backend/` holds `DESIGN.md` (the brief and the rule), `RESULTS.md`, `dump.diff` (the uncommitted patch that makes `kajo aot` write the layout constants and every `NativeMethodInfo` as text with `KAJO_AOT_DUMP=<file>`), `lower/` (the Rust lowering over Cranelift 0.138.1 with its `Cargo.lock`: `kajo-cranelift-lower <dump> <out.o> [--opt none|speed|speed_and_size] [--hot-after-special]`, six-word functions in the tail convention, the twelve shared slow-path functions `k_special`, `k_exec`, `k_fail`, `k_poll_jump`, `k_poll_send`, `k_send_rest`, `k_ret_slow`, `k_overflow`, `k_block_fallback`, `k_store_barriers`, `k_store_conflict` and `k_remember`, the line `lower: opt= methods= groups= declined= resumePoints= functions= objectBytes= readMs= lowerMs= usPerMethod=`), `build-modules.sh <kajo> <lower> <out>` (each kernel's dump, clang's dylib and Cranelift's, with each producer's time), `check.sh <kajo> <mods> [workers]` (the checksums, send counts and bound methods against the interpreter and clang's module), `measure.sh` with `table.py` (the rule's table) and `measure-after.sh`; `~/kajo-scratch/cranelift/` holds the probe and its twins in C (`probe/`), the rule with its time (`rule-DESIGN.md`, `rule-time.txt`), the nine kernels' dumps and modules (`mods/`), the kernel image's dump and test outputs (`kernel/`), every raw line and table (`runs/`) and the record script (`record/`). Since Cranelift in the process (2026-12-07, `docs/decisions/79-cranelift-in-process.md`; nothing under `Sources/` changed) `experiments/cranelift-in-process/` holds `DESIGN.md`, `RESULTS.md`, `jit/` (the crate `kajo-cranelift-jit`: `src/lib.rs` with the lowering generic over Cranelift's module kinds (`read_dump`, `target`, `lower_all`, `Lowered`), the C-callable `kajo_cranelift_jit(text, len, report)` with `KajoJitReport`, and `MapJit`, a cranelift-jit memory provider over memory mapped with `MAP_JIT` and written under `pthread_jit_write_protect_np`, chosen by `KAJO_CRANELIFT_MEMORY=mapjit`; `KAJO_CRANELIFT_OPT`; `src/main.rs` the front that writes an object file; the static library `libkajo_cranelift.a`), `kajo.diff` (the uncommitted patch: `nativeDump`, `jitNative`, `kajo run --native-jit` and `kajo test --native-jit` with the line `native-jit: methods= groups= declined= functions= dumpBytes= factsMs= readMs= lowerMs= finalizeMs= callMs=`, and the `kajo` target's linker setting with the library's directory written as `KAJO_CRANELIFT_LIB_DIR`), `check.sh <kajo> [workers]`, `measure.sh <kajo> <mods> <out> [runs]` and `table.py`; `~/kajo-scratch/cranelift-2/` holds the rule with its time (`rule-DESIGN.md`, `rule-time.txt`), every raw line and table, the hardened matrix and the Mac shell's build log (`runs/`), the kernel image's test outputs (`kernel/`), the two entitlement files (`hardened/`) and the record script (`record/`). Since Cranelift's code on the devices (2026-12-07, `docs/decisions/80-cranelift-device-rows.md`, `docs/modules/cranelift-release.md` the module's brief with part 1 as built; nothing under `Sources/` or `apps/` changed) `experiments/cranelift-device/` holds `RESULTS.md`, `lower/` (`kajo-cranelift-lower-target <dump> <out.o> [--target <triple>] [--opt ...]` over the second experiment's crate; `arm64-apple-ios18.0` gives an object Xcode's linker takes for a device), `device.diff` (the uncommitted patch: the method dump, the shells binding `<image>.<name>.dylib` for `native=<name>`, and `apps/Shared/build-images.sh` building `.full.dylib`, `.cranelift.dylib` and `.cranelift2.dylib` for each golden kernel when `KAJO_LOWER` names the lowering), `rows.sh <tree> <udid> <derived data> <out> [runs]` with `table.py` (the rule's clauses) and `rows-after.sh` (`KERNELS` a subset) with `table-after.py`; the second experiment's crate reads `KAJO_LOWER_HOT=special,exec` (a hot function after every special send and every instruction the VM runs) and builds for Linux (`cfg` lines leave `MapJit` out; `cargo build --lib --target aarch64-unknown-linux-gnu` on the Mac); `~/kajo-scratch/cranelift-device/` holds the rule with its time (`rule-brief.md`, `rule-time.txt`), every raw row and table, the builds' lines, the cooling log, the text sizes and the Linux trial (`runs/`) and the record script (`record/`). Since the Release module's part 2 (2026-12-07, `docs/decisions/81-cranelift-release-part-2.md`, `docs/modules/cranelift-release.md` with "Part 2 as built") `lower/` holds the crate `kajo-lower` (`src/lib.rs`: `read_facts` with `FACTS_VERSION`, `target`, `lower_all`, `object`, the flags `LOWER_VERIFY` and `LOWER_BROKEN_*`, the C-callable `kajo_lower_object` and `kajo_lower_abi`, `KajoLowerReport`, six unit tests; `Cargo.lock`; `rust-toolchain.toml`), `scripts/lower-build.sh host|linux|test` builds it into `.build/lower/` (`KAJO_LOWER_TARGET_DIR`), `Sources/KajoAOT/Lowering.swift` holds `NativeProducer`, `AOTLowering` (`facts`, `flags`, `object`, `libraryPath` with `KAJO_LOWER_LIB`, `hostTriple`), `LoweringReport` and `LoweringError`, `AOTOptions` has `lowerVerify`, `brokenLowerWrongFlush` and `brokenLowerWrongReload`, `nativeLibrarySymbol` in `Sources/KajoVM/Native/NativeBinding.swift` loads a library's symbol, `kajo aot --producer c|cranelift [--target <triple>] [--no-lower-verify]` writes `kajo_native.o` and the line `producer=cranelift target= options= methods= groups= declined= excluded= resumePoints= functions= bytes= readMs= factsMs= lowerMs= generateMs=`, `NativeTest.producer` (`KAJO_NATIVE_PRODUCER`), `producerOverride`, `lowerLibrary` and `lowered(for:options:)` in `Tests/KajoVMTests/Native/NativeSupport.swift` choose a test's producer, `Tests/KajoVMTests/Native/LoweringTests.swift` holds the seven tests, `randomProgramsAgreeWithTheirModelUnderTheLowering` with `nativeRandomPrograms` in `Tests/KajoVMTests/Workers/RandomPrograms.swift` the random programs, `scripts/native-check.sh` has the configurations `lowered-subset` and `lowered`, `scripts/linux.sh` cross-builds the static library (`KAJO_LOWER_BUILD` a stand-in) and `scripts/linux-inside.sh` links it and runs ten kernels under it, `fuzz-kasm` under `KAJO_FUZZ_AOT=1` lowers every image, and `~/kajo-scratch/cranelift-release/` holds step 1's measurements (`step1/`), the gates by hand (`*-1.txt`), the VM suite on the lowering (`suite-native-lowered.txt`), the tier's `check/` and the record script (`record/`). Since the review of the lowering (2026-12-07, one read-only reader at the owner's answer to decision 81; nothing built) `docs/reviews/2026-12-07/lowering.md` holds its report (findings `lowering.F1` to `F8`; no fault in the code generation, the object lacks the `__kajo_native` section, the inline store has no stress test), `docs/modules/cranelift-release-part-3.md` is the brief of the Release module's part 3 (the review's findings as its step 0, a rule written before the numbers), and `~/kajo-scratch/cranelift-release/review/` holds the reviewer's prompt and `~/kajo-scratch/cranelift-part-3/` the build agent's. Since the Release module's part 3 (2026-12-08, `docs/decisions/82-cranelift-release-part-3.md`, `docs/modules/cranelift-release-part-3.md` with "As built") `lower/src/lib.rs` has the flags `LOWER_FLOAT_PATH`, `LOWER_HOT_SPECIAL`, `LOWER_FUSE_COMPARE` and `LOWER_SPLIT_STORE_CHECK` (128 to 1024) with the broken variants `LOWER_BROKEN_PLAIN_STORE`, `LOWER_BROKEN_NO_REMEMBER`, `LOWER_BROKEN_FLOAT_NO_FIT` and `LOWER_BROKEN_FLOAT_NO_TAG`, `Plan.float_pc` (where the float path is taken), `decline_reason` and the used symbol `kajo_native_ref` in `__DATA_CONST,__kajo_native`; `AOTOptions` has `lowerFloatPath`, `lowerHotSpecial`, `lowerFuseCompare`, `lowerSplitStoreCheck`, their broken variants and `loweringArguments`, and `kajo aot --producer cranelift` takes `--[no-]float-path`, `--[no-]hot-special`, `--[no-]fuse-compare` and `--[no-]split-store-check` (its default is the subset rule with the four on; `AOTLowering.loweringOnlyOptions` are refused under the C producer and `unimplementedOptions` under the lowering); `AOTLowering.libraryPath` takes the executable's own path and never the current directory; `NativeState` counts `nativeStoreBarriers`, `nativeStoreConflicts` and `nativeRemembers` on the run line and in `kajo test`'s native line; `Tests/KajoVMTests/Native/FloatPathTests.swift` holds the float sweep (`sweepAnswers`) and the float path's broken variants, `LoweringTests.swift` the review's tests and `aLoweredStoreWithABrokenVariantByHand` (`KAJO_BROKEN_LOWER_STORE=no-remember`, `KAJO_BROKEN_LOWER_CONFIG`), the random programs have store steps through `RCell` and block temp vectors (`KAJO_RANDOM_STORES`, 15 percent a step) and a float step (`KAJO_RANDOM_FLOATS`, 10 percent), each from a stream of its own; `scripts/native-check.sh` has the configuration `lowered-plain`, the section and `stlr` checks and the `size` lines; and `~/kajo-scratch/cranelift-part-3/` holds the rule with its time (`rule.txt`, `rule-time.txt`), step 0's runs (`step0/`), step 1's rows and tables (`step1/`), the Mac bar (`bar/`), the device rows, verdicts and the device patch (`device/`, `apply.py` never committed), the loaded sanitizer repeats (`tsan12/`), one run of each option (`quoted/`), the tier's `check/`, the main session's runs (`verify/`) and the record script (`record/`). Since the Release module's size part (2026-12-08, `docs/decisions/83-cranelift-release-size.md`, `docs/modules/cranelift-release-size.md` with "As built") `lower/src/lib.rs` has the flag `LOWER_COLD_SEND_HELPER` (8192) with the shared function `k_send` (defined only when the flag is on: the poll, the count, the cache probe and the native activation's tail call, with `k_poll_send` and `k_send_rest` tail-called for the rest) and the broken variant `LOWER_BROKEN_HELPER_NO_COUNT` (16384), and the facts' constant `W_NFLOATS`; `AOTOptions` has `lowerColdSendHelper` and `brokenLowerHelperNoCount`, and `kajo aot --producer cranelift` takes `--[no-]cold-send-helper` (on in its default, off under `--full`); `FloatPathCounters.nativeFloatAnswers` is the worker's word the lowering's inline float path bumps (`NativeLayout.floatAnswersOffset`, outside the layout hash; `nativeFloatAnswers` on the run line); `theInlineFloatPathCountsItsAnswers` in `Tests/KajoVMTests/Native/FloatPathTests.swift` and `theColdSendHelperCountsItsSendsAndItsBrokenVariantDoesNot` in `LoweringTests.swift` are the tests, and `theSmallFloatPathAllocatesNothing` reads the counter of the engine that took the path; `scripts/native-check.sh cc` holds the size ceiling; and `~/kajo-scratch/cranelift-size/` holds the rule with its time (`rule.txt`, `rule-time.txt`), step 0's runs and bound (`step0/`), step 1's tables, counts, bounds, disassembly and the uncommitted patches (`step1/`, `patches/map.py` the size profile, `patches/bounds.py` the levers), step 3's checks (`step3/`), the Mac bar (`bar/`), the device rows, tables and patch (`device/`), the thin test's rule and counts (`thin/`), the tier's `check/`, the main session's run (`verify/`) and the record script (`record/`). Since the native tier's model (2026-12-08, `docs/models/native-tier.md`, the brief `docs/modules/native-tier-core.md`) `models/Sources/NativeTierModel/NativeTier.swift` holds the model of publishing and unbinding native code under running workers (one side-table line, units of two words, two workers, a publisher, a forwarding stop, a death in a final mark's stop, the entry's reuse and a unit's range given out again; `Configuration.publishOnly`, `publishAndForward`, `publishAndDie`; the switches `groupBeforeActivate`, `orderedPublish`, `unitBeforeLine`, `publisherParticipates`, `recheck`, `recheckAlways`, `rootUntilBound`, `weakBoundList`, `epochBeforeReuse`, `deathNeedsNoFrame` and `leaveIsAFence`), `models/Tests/NativeTierModelTests/` its tests, and `~/kajo-scratch/cranelift-tier/` the facts (`facts.md`), the runs (`runs/`, `runs.log`) and the drafts; `~/kajo-scratch/cranelift-part-4/` holds part 4's facts, prompt and record script. Since the Release module's part 4 (2026-12-08, `docs/decisions/84-cranelift-release-part-4.md`, `docs/modules/cranelift-release-part-4.md` with "As built") `Sources/KajoAOT/Lowering.swift` has `LoweringEntry` (`linked`, `library`), `AOTLowering.entry` (the library `KAJO_LOWER_LIB` names, else the lowering linked into the running executable, else the library beside it or under `.build/lower/release/`), `isLinkedIn`, `libraryCandidates`, `notFound` (every place it looked) and `loweringTriple` (clang's `macos<v>` and `-simulator` to the lowering's `macosx<v>` and `-sim`), and `LoweringReport.from`; `nativeMainImageSymbol` in `Sources/KajoVM/Native/NativeBinding.swift` over `NativeLoading.mainImageSymbol` (both systems' platform files) finds a symbol in the main executable; the `kajo aot --producer cranelift` line ends `lowering=linked|library` and `--target` takes a triple as clang spells it; `Templates.nativeAOTOptions` is empty and `nativeCFlags` is gone, and a generated `scripts/build-native.sh` calls `kajo aot --producer cranelift --target $a-apple-$osver$suffix` per architecture and `libtool -static`; `build_cli` in `scripts/dist.sh` links `libkajo_lower.a` into `Prebuilt/bin/kajo` (`-force_load`, `-u _kajo_lower_abi`, `-u _kajo_lower_object`) and step 8 logs `bundled kajo lowers:` and `the copied checkout's kajo lowers:`; `scripts/new-check.sh` has `platform()` and the fields `c_files`, `clang_or_c_in_script`, `kajo_lowering_entries` and `copied_checkout_lowering`; under `KAJO_SHELL_AOT=1` `apps/Shared/build-images.sh` makes `<image>.native.dylib` with the lowering (bound by the shells' `native=1`) and `<image>.c.native.dylib` with the C generator (bound by `native=c`, `shellNativeModule` in `Sources/KajoShellCore/Runtime.swift`) until part 5; the tests are `theNativePhaseLowersWithNoCompilerAndNoC` (`AppProjectTests`), `theTargetIsReadAsClangSpellsItAndTheObjectNamesItsPlatform` and `theLoweringIsFoundLinkedInOrBesideAndItsRefusalNamesWhereItLooked` (`LoweringTests`) and `theDistributedKajoHasTheLoweringLinkedInAndTheCopyKeepsIt` (`DistributionTests`, which reads `dist.sh`); and `~/kajo-scratch/cranelift-part-4/` also holds the rule with its time (`rule.txt`, `rule-time.txt`), step 1's probes (`step1/`), the rule's rows (`step4/`, the devices' in `step4/devices/`), the by-hand `new-check` (`new-check-1/`), the shells' rows (`shells/`, `apps/`), the round trips (`roundtrip/`), the scratch dmg's logs (`dist/`), the broken variants (`broken/`), the launch and median scripts (`scripts/`), the tier's `check/` and the owner's answer as noted (`answers-note.md`); `~/kajo-scratch/cranelift-part-5/` holds part 5's facts, the draft of its brief, its prompt and this note's script (`briefs.py`). Since the Release module's part 5 (2026-12-08, `docs/decisions/85-cranelift-release-part-5.md`, `docs/modules/cranelift-release-part-5.md` with "As built") `Sources/KajoAOT/Generator.swift` is gone with `AOTGenerator`, `AOTOutput`, `HotForm`, `NativeProducer`, `AOTLowering.refusal`, `unimplementedOptions` and `loweringOnlyOptions`, `kajo aot --producer`, `KAJO_NATIVE_PRODUCER`, `NativeTest.producer`, `producerOverride`, `compile` and `source`, `Tests/KajoVMTests/Native/NativeCache.swift` with its tests and `KAJO_NATIVE_CACHE`, the shells' `native=c` and `<image>.c.native.dylib`, and `scripts/native-check.sh`'s configurations `product` and `full`; `Sources/KajoAOT/Options.swift` holds `AOTOptions` (its parsing, the subset rule, `loweringArguments`, `lowerStoreTable`, `brokenLowerNoConflict`, and `removedOptions` with `removedRefusal`, the one line an old option or `--producer` meets, exit 2); `lower/src/lib.rs` has the flags `LOWER_STORE_TABLE` (32768) and `LOWER_BROKEN_NO_CONFLICT` (65536), the purposes `STORE_FRAME`, `STORE_WORKER` and `STORE_HEAP` as source locations 1000 apart and `record_stores`; `kajo aot --store-table` writes `kajo_native.o.stores` beside the object, which is the same object byte for byte, and `kajo aot`'s line has no `producer=`; `scripts/native-sends.txt` is the fixture (`fixture_check` in `scripts/native-check.sh`, `KAJO_NATIVE_SENDS`) and `scripts/store-check.awk` the store table's check; `W_NFLOATS` is one of `NativeLayout.constants`; the shells answer any `native=` value but `1` and `0` with `native=refused native=<v>` and run interpreted (`shellNativeModule`); `moduleLowered(from:editingFacts:)` in the native tests lowers facts edited first; the tests are `theStoreTableNamesEveryStoreAndAPlainHeapStoreFails` (a row of `linuxRows`), `aLoweredStoreIntoARelocatingObjectTakesTheConflictsSlowPath`, `theRemovedOptionsAndTheProducerAreRefused` and `theLoweringsModuleAgreesWithTheInterpreter` (`LoweringTests`) and `theLayoutHashCoversTheFloatCounter` (`NativeLayoutTests`), and `randomProgramsAgreeWithTheirModelNatively` runs the lowering; and `~/kajo-scratch/cranelift-part-5/` also holds the rule with its time (`rule.txt`, `rule-time.txt`), step 1's tables and raw files (`step1/`), the fixture's runs and the planted one (`step2/`), the flip commit's gates (`step3/`), the refusals and the old script (`step4/`), the store table's gate run (`step5/`), the stale module (`step6/`), the grep, the code comparison and the sizes (`step7/`), the gates by hand (`pretier/`), the tier's `check/`, the main session's checks (`verify/`: `levers.txt`, the shell's `native=c` launch), the owner's answer as noted (`answers-note.md`) and the record script (`record/`). Since the native tier's core, part 1 (2026-12-08, `docs/decisions/86-native-tier-core-part-1.md`, `docs/modules/native-tier-core.md` with "Part 1 as measured") the model has the switch `codeEpochOutsideWrappers` and the test `theCodeEpochIsTakenOutsideWrappers` (12 tests), `docs/models/native-tier.md` has the steps against the code, and `~/kajo-scratch/native-tier-core/` holds the prompts, the rule for the resume table's form with its time (`rule.txt`, `rule-time.txt`), the scratch patches never committed (`patches/position3-arm-w.diff` and `-g.diff`, `position4-table.diff`, `count.diff`), the scripts, every raw file (`runs/`: `position2/` the disassemblies, `position3/` and `position4/` with `bench.txt` and `read.txt`, `count/` the weak walk, the hash, the replacements and the leak estimate, the model's runs) and the record script (`record/`). Since the native tier's core, part 2 (2026-12-09, `docs/decisions/87-native-tier-core-part-2.md`, `docs/modules/native-tier-core.md` with "Part 2 as built") `Sources/KajoVM/Native/NativeUnits.swift` holds `publishNext`, `publisherLoop`, `startPublisherThread`, `stopPublisherThread`, `writeUnitEntries` and `verifyNativeAtStop`; `NativeBinding` (`Native/NativeBinding.swift`) has `units`, the one resume table (`resume`, `nativeResumeCapacity` of 2^22 entries), `enter` (unit 0's trampoline), `shared` (`NativeUnitsShared` with the `VMWord` `live` and `shutdown`), `bound` (`NativeBoundList` of `NativeBound`: the method, the group its publication wrote, its pending root's handle) and `publisher` (`NativePublisher`, its cursor in an allocation of its own); `nativeFormatVersion` is 2, `ModuleOffset` ends with `resumeBase` and `unit` (128 bytes) and `GroupOffset` with `unit` (64 bytes); `NativeWorkerState.resume` is `W_RESUME` and `Worker.nativeTier` (`NativeTierWorker`: `enter`, `crossUnitReturns`) is last in the worker; `VMConfig.nativeTier` is a `NativeTierConfig` (a class: `module`, `units`, `bindLate`, `publisherThread`, `publishIntervalUs`, `requestOrder`) in the slot `native` had; the publisher is participant `workerCount + 2` with no epoch word; `NativeRequestOrder` (`roundRobin`, `byUnit`) and `NativePublishHook` with `NativePublishPoint` (`requested`, `compared`, `lined`) are the tests' seams, `VM.publishNativeNext()`, `endNativePublication()`, `setNativePublishHook`, `stopRequestedNow`, `forwardMethods(_:to:)`, `nativeRequests`, `nativeBoundCount`, `nativeUnitCount` and `nativeCrossUnitReturns` their API; `forwardPendingRoots` in `Processes/External.swift` runs after the redefine primitive's `becomeForward`; the test switches are `publishWithoutRecheck`, `publishOutsideParticipation` and `publishLineBeforeUnit`; the lowering has `LOWER_COUNT_UNIT_RETURNS` (131072) and the facts' constants `RESUME_BASE`, `UNIT`, `W_RESUME` and `W_NCROSS`, and `resume_entry` loads the table from the worker; `AOTLowering.units` splits the methods by hash into `kajo_native.o`, `kajo_native.<u>.o`, `AOTOptions` has `units` and `lowerCountUnitReturns`, `kajo aot` takes `--units <1..64>` and `--count-unit-returns`, `kajo run` and `kajo test` take `--native` once per unit, `--bind-late` and `--bind-late-us <n>`; the run line has `nativeUnits`, `nativeBindLate`, `nativeRequests`, `nativeUnitsRegistered`, `nativeGroupsPublished`, `nativeRequestsDropped`, `nativeHashCompared`, `nativePublishedWhileRunning`, `nativePublicationStops`, `nativeCrossUnitReturns`, `nativeVerifies` and `nativeVerifierFailures`; `scripts/native-check.sh late` is the late check (`NATIVE_CONFIGS=lowered`); `Tests/KajoVMTests/Native/LateBindingTests.swift` holds the ten tests (the margins `lateBinding.*`), `unitRuntime` there and `NativeTest.units(for:units:)` in `NativeSupport.swift` their helpers, `randomProgramsAgreeWithTheirModelBoundLate` in `Tests/KajoVMTests/Workers/RandomPrograms.swift` the random programs bound late (`KAJO_NATIVE_SEEDS`), `SeededVariant` has the three publication variants and `CoreWordRuleTests` the rows `NativeUnitsShared.live` and `.shutdown`; `docs/models/native-tier.md` has "Part 2 of the module: the steps as built"; and `~/kajo-scratch/native-tier-core/part2/` holds the rule with its time (`rule.txt`, `rule-time.txt`), the start against itself (`ab-control/`), the gates by hand (`gates/`, with the sanitizer hang's sample), the runs (`runs/`: the disassembly diffs `disasm-1` to `disasm-3`, the late tests, the random programs, the seeded searches, the old module's refusal, `ab-read.txt`), the scripts (`scripts/disasm-diff.sh`, `read-ab.py`), the tier's `check/` and the main session's run of the late check on the final commit (`verify/native-late-head.txt`), with the main session's reading notes (`../part2-reading-notes.md`), the owner's answers as noted (`../answers-note.md`) and the record (`../record/87.md`, `record87.py`). Since the native tier's core, part 3 (2026-12-09, `docs/decisions/88-native-tier-core-part-3.md`, `docs/modules/native-tier-core.md` with "Part 3 as built") `Sources/KajoVM/Native/NativeRetirement.swift` holds `nativeDeathPass`, `nativeDeathsAtFinalMark` (called from `runFinalMark` after the weak slots), `nativeUnbindForward`, `unbindBound`, `retireUnit`, `serviceRetired`, `codeEpochEnterNative` and `codeEpochLeaveNative` (the driver's two stores), `nativeEpochWanted`, `smallestCodeEpochWord`, `verifyNoFrameOfDead`, `nativeRequestAtInstall` and the trap `kajo_native_retired_trap`; `Native/NativeUnits.swift` has `NativeUnitLife` (`state`, a `VMWord`; `groups`, `retiredAt`, `retiredStop`), `NativeUnitState` (`unregistered`, `registered`, `retired`, `released`), `NativeUnit.range` and `next`, `NativeReuse`, `NativeRequestQueue` under `requestLock`, `NativePublisherOwn` (`holder`, `deferred`, `ready`), `takeRequest`, `resolve`, `wakePublisher`, `nativeVerifierFailed` and `NativeBoundList.index`, `remove(at:)` and `messages`; `NativeBinding` has `lives`, `codeEpochNow`, `codeEpochWords`, `codeEpochWanted`, `trap`, `generation0`, `queue`, `requestLock` and `requestCond`; `NativeTierWorker` has `codeEpoch`, `codeEpochNow`, `codeEpochWanted`, `epochLeaves` and `wrapperHook` (`NativeWrapperHook`, `NativeWrapperKind`, `nativeWrapperHookAt`); `codeQuiescent` is a word's value outside native code; `nativeUnbound` and `nativeDeaths` of the collector's state (`om.gc`) are the object memory's two hooks; `NativeTierTestSwitches` in `NativeTierConfig` (`VMConfig.nativeTestSwitches`) holds `nativeDeathKeepsLine`, `nativeReuseWithoutCodeEpoch`, `nativeReuseOnStopEpoch` and `nativeDeathBeforeBound`; `AOTOptions` has `generations` and `unitClasses` and `kajo aot` takes `--generations <1..16>` and `--unit-class <Class>`; the run line and `kajo test`'s native event have `nativeUnboundForward`, `nativeUnboundDeath`, `nativeUnitsRetired`, `nativeRetiredWhileInNative`, `nativeRangesReused`, `nativeRangesReleased`, `nativeCodeEpochWaits`, `nativeCodeEpochWaitMs`, `nativeCodeEpochWaitMaxMs`, `nativeEpochLeaves`, `nativeRequestsAtRunTime`, `nativeRequestsDeferred`, `nativeRequestsNoUnit`, `nativeRequestsAlreadyBound` and `nativeRetiredUnitList`; the VM's seams are `replaceMethods(_:)` and `replaceMethods(selectors:)`, `unbindNativeForTest`, `setNativeWrapperHook`, `parkIfStopRequested(worker:)`, `serviceNativeRetired`, `nativeUnitStates`, `nativeUnitGroups`, `nativeCodeEpochWord(worker:)` and `nativeVerifierMessages`; `Tests/KajoVMTests/Native/RetirementTests.swift` holds the thirteen tests (the margin `retirement.nativeLoop`), `randomProgramsAgreeWithTheirModelReplacingMethods` in `Tests/KajoVMTests/Workers/RandomPrograms.swift` the random programs with a replacing thread, `SeededVariant` the four new variants, `CoreWordRuleTests` the rows of the new words, `Tests/KajoVMTests/Fixtures/smalltalk/replace/` the late check's st-replace (`ReplaceRing`); `scripts/gates-lib.sh` has the gate `native-late`; and `~/kajo-scratch/native-tier-core/part3/` holds the rule with its time (`rule.txt`, `rule-time.txt`), the start against itself (`ab-control/`), the runs (`runs/`: the disassembly diffs `disasm-1` and `disasm-2`, `final/` the final mark's launches, `retire-tests-*.txt`, `random-late-*.txt`, the seeded searches, `stale-entry-without-fix.txt`, `verifier-cost.txt`, `ab-read.txt`), the gates by hand (`gates/`, with `summary.txt`, the Linux runs and the new suites under the loaded sanitizer), the scripts (`scripts/`), the tier's `check/` and the main session's disassembly diff on the final code commit (`verify/disasm-head/`), with the prompt (`../prompt-part-3.md`) and the record (`../record/88.md`, `record88.py`). Since the native tier's core, part 3's follow-up (2026-12-09, `docs/decisions/89-native-tier-core-part-3-follow-up.md`, `docs/modules/native-tier-core.md` with "Part 3's follow-up as built") `serviceRetired` in `Sources/KajoVM/Native/NativeRetirement.swift` reads `smallestCodeEpochWord` for each retired unit after the acquiring load of the unit's state and again at the reuse, inside participation (`NativeReuse.wordAtReuse`, `workerAtReuse`, the second reuse check of `verifyNativeAtStop`); `NativePublishPoint.serviced` is the publisher hook's point after each retired unit's range was handled; `NativeTierTestSwitches` has `nativeReuseOneReading` (the one reading of 0110a25) and `nativeNoEpochLeave` (no worker is given the wanted epoch at the bind), each with its row in `SwitchTableTests`; in `Tests/KajoVMTests/Native/RetirementTests.swift` `retireBetweenUnits` with `RetireBetweenUnits` and `BetweenUnitsResult` runs `aUnitRetiredDuringThePublishersPassIsJudgedByWordsReadAfterIt` and its broken form `readOnceForThePassTheSecondUnitsRangeIsGivenOutUnderAWorkerInside` (the margins `retirement.betweenUnits.inside` and `.end`), `aCalleeReplacedWhileAWorkerIsInsideVTOverflowIsHeldByItsFrame` is VT_OVERFLOW's test (`retirement.deathInside.overflow`), and `nativeLoopRetirement` with `ReleaseOrder` and `NativeLoopResult` runs `aRetirementCompletesWhileAWorkerRunsANativeLoop` and its broken form `withNoLeaveAtANativePollTheRangeWaitsForTheLoopToEnd` (the margins `retirement.nativeLoop`, kind quiet, and `retirement.nativeLoop.total`, kind time; the line's `stopS` and `epochWaitMaxMs`); `groupsArePublishedWhileAProcessRunsThem` spawns its Process before the VM starts (`unitRuntime(... start: false)`); `Tests/KajoVMTests/ObjectModel/InstallRootsTests.swift` holds `anObjectHeldOnlyByAStackSurvivesAnInstallWhoseAllocationCollects` (by hand, `KAJO_INSTALL_ROOTS_BY_HAND=1`; it fails); `SeededVariant.nativeReuseOneReading` is the seeded scenario, with no row in `variantGateSeeds`; `docs/models/native-tier.md` has "Part 3's follow-up: two retirements in one pass"; and `~/kajo-scratch/native-tier-core/part3-followup/` holds the rule with its addendum and their times (`rule.txt`, `rule-time.txt`), part 3's rule copied (`part3-rule-copy.txt`), the runs (`runs/`: `item1-seam-only.diff` and its run, the seeded searches and the replay of seed 71, `item2-*`, `item4-shown.txt`, `item5-*`, `final/` with `read.txt`, `linux/` the ten counted runs, `thin/` the two failed tests' counts, `disasm-1/`), the never-committed patch (`patches/wait-published.py`), the gates by hand (`gates/`, with `summary.txt` and the new suites under the loaded sanitizer), the scripts (`scripts/`), the tier's `check/` and the main session's runs on the head (`verify/`: item 4's test and the seeded search), with the prompt (`../prompt-part-3-followup.md`) and the record (`../record/89.md`, `record89.py`). Since primitive stops (2026-12-09, `docs/decisions/90-primitive-stops.md`, `docs/modules/primitive-stops.md` with "As built") `Worker.primitiveMethod` in `Sources/KajoVM/Workers/Worker.swift` (the worker's last field) is the method whose primitive the worker runs, stored and cleared by `primitiveSend` (`Interpreter/Send.swift`), a root in `gatherRoots` (`Workers/Safepoint.swift`) and rewritten by `forwardPendingRoots` (`Processes/External.swift`); `primitiveFailedHookKind` (3, `Native/NativeState.swift`) with `primitiveFailedHookAt` is the test's hook after a failed primitive, on the worker's `nativeTier.wrapperHook`; `NativeTierTestSwitches.primitiveMethodNotARoot` is the broken variant; `primInstallMethod` in `ObjectModel/ObjectModelPrimitives.swift` passes `stop.roots()` to `installInDictionary(..., roots:)`; `serveTarget` in `Sources/kajo/main.swift` sets its signals and sources before its address line and reads `KAJO_SERVE_HOLD_MS` inside `withExtendedLifetime(sources)`; `Tests/KajoVMTests/Interpreter/PrimitiveMethodTests.swift` holds `primitiveMethodRound` and the tests (the margins `primitiveMethod.inside.<engine>` and `primitiveMethod.end.<engine>`), `Tests/KajoVMTests/ObjectModel/InstallRootsTests.swift` the install and remove tests, `aSignalWhileTheTargetIsHeldAfterItsTokenLineEndsInOrder` in `Tests/KajoCompilerTests/ServeSignalTests.swift` the hold's test, and in `Tests/KajoVMTests/Workers/RandomPrograms.swift` `randomSeedBound`, `ScavengeTally.peek` and the per-seed line `random-exhausted config= native= seed= tasks= exhausted= kept= scavenges= ycLocal= ycOffloaded= promoted= fullRun= reclaims= youngAllocs= blocks= heap=` drive the edge; and `~/kajo-scratch/primitive-stops/` holds the prompt, the rule with its times (`rule.txt`, `rule-time.txt`), the start against itself (`ab-control/`), the A/B of item 2 by hand (`ab-formA/`, `runs/ab-formA-read.txt`), part 1's runs and the two seam diffs (`runs/part1/`), the fixes' runs (`runs/part2/`), item 4's counts (`runs/item4/`), the final runs under the loaded sanitizer (`runs/final/`), the disassembly diff (`runs/disasm-1/`), the gates by hand (`gates/`), the tier's `check/` and `check-2/`, the main session's runs on the head (`verify/`) and the record (`record/90.md`, `record90.py`). Since the iPhone's speed on `walk`, part 1 (2026-12-09, `docs/decisions/91-iphone-walk-part-1.md`, `docs/modules/iphone-walk.md` with "Part 1 as measured" and "Parts 2 and 3 as revised after part 1"; nothing of the product changed) `~/kajo-scratch/iphone-walk/` holds the main session's look before the brief (`look/`), the prompts, the rule with its time (`rule.txt`, `rule-time.txt`), the micro kernels that do one kind of primitive send each and their base (`micro/*.kasm`), the scratch patches and the commit they apply to (`patches/count.diff`, the counting build; `patches/lever.diff` with `lever.py`, the cheating build whose arms `KAJO_CHEAT_LOWER` and `KAJO_CHEAT_VM` choose), the scripts (`scripts/`), item 1's table over the twelve kernels and the kernel's tests (`part1/item1/table.md`, `raw.txt`, the overlapped first run kept apart), item 2's reading, micro table, counts and disassembly (`part1/item2/`), item 3's table, `walk-vs-I.txt` and `text-kernel.txt` (`part1/item3/`), the devices' rows, tables, what ran beside them and the restore lines (`part1/item4/`), the agent's notes (`part1/notes.txt`) and the record (`record/91.md`, `part2-brief.md`, `record91.py`). Since the iPhone's speed on `walk`, parts 2 and 3 (2026-12-10, `docs/decisions/92-iphone-walk-parts-2-3.md`, `docs/modules/iphone-walk.md` with "Part 2 as built" and "Part 3 as measured") `nativePrimitive` in `Sources/KajoVM/Native/NativeInterface.swift` is the interface's slot 14 (VT_PRIM), `nativePrimitiveSend` beside it runs `primitiveSend` for a native send and decides the early answer (from VT_PRIM and, for a primitive method with no native code, from `nativeSendSlow`), and `nativePrimitiveNoSave` is the broken variant's slot; `Worker.goOn` (`NativeGoOn` in `Workers/Worker.swift`, the worker's last field: `stops`, `checked` and the helper's six counters) is the early answer's token, bumped in `noteEpoch` (`Workers/Safepoint.swift`), in primitive 158 (`Processes/Debugging.swift`) and in `afterPause` (`Interpreter/InterpreterState.swift`) and taken in `drive`; `nativeFormatVersion` is 3 and `NativeLayout.constants` has `ACT_PRIM_FIRST` and `ACT_PRIM_LAST`; `AOTLowering.factsVersion` and the lowering's `FACTS_VERSION` are 2; in `lower/src/lib.rs` `k_prim` (`Shared.prim`, `VT_PRIM`) is the shared half of a primitive method's activation and `k_send_rest` takes the answer 1 from VT_SEND_SLOW; `doesNotUnderstand` (`Interpreter/Send.swift`) holds its handler in `Worker.primitiveMethod` with the test hook `dnuHandlerHookKind` (4) and `dnuHandlerHookAt`; `processRunning` in `ObjectModel/LiveClasses.swift` is the running-frame rule for the seam `VM.forwardMethods`, which answers through `VM.lastForwardRefusal`; `VM.goOnCounters` sums the helper's counters and the run line has `nativePrimCalls`, `nativePrimGoOn`, `nativeSendSlowPrims`, `nativeSendSlowGoOn`, `nativePrimAfterStop` and `nativePrimOther`; `NativeTierTestSwitches` has `goOnIgnoresStops` and `primitiveHelperNoSave`, each with its row in `SwitchTableTests`; `Tests/KajoVMTests/Native/PrimitiveHelperTests.swift` holds the helper's ways out, the retired caller and the refused interface version, `Tests/KajoVMTests/Interpreter/DNUHandlerTests.swift` the handler's forcing test, `Tests/KajoVMTests/Native/ForwardSeamTests.swift` the seam's two, `PrimitiveMethodTests` the variants `native-late` and `native-none`, and `HelperTally` in `Tests/KajoVMTests/Workers/RandomPrograms.swift` the random programs' count; and `~/kajo-scratch/iphone-walk/` also holds the prompt (`prompt-parts-2-3.md`), step 0's runs (`part2/step0/`), the bound (`part2/step1/`), the real build's tables, probes and broken variants (`part2/step2/`), the A/B's control and head (`part2/ab-control/`, `part2/ab-head/`), the gates by hand with the disassembly diff (`part2/gates/`), the tier's `part2/check/`, the device rows, verdicts and restore lines (`part3/`), the main session's runs on the head (`verify/`), the owner's answers as noted (`answers-note.md`) and the record (`record/92.md`, `record92.py`). Since the product-configuration module's brief (2026-12-10, `docs/modules/product-config.md`; nothing built) `~/kajo-scratch/product-config/` holds the main session's look before the brief (`look/`: the kernel's tests interpreted, in the product's configuration and with every method, three runs each, with `/usr/bin/time -l`'s lines and the event streams), the prompt of part 1 (`prompt-part-1.md`) and the brief's record script (`record/brief.py`). Since the product-configuration module's part 1 (2026-12-10, `docs/decisions/93-product-config-part-1.md`, `docs/modules/product-config.md` with "Part 1 as measured" and "Parts 2 and 3 as revised after part 1"; nothing of the product changed) `~/kajo-scratch/product-config/` also holds the rule with its time (`rule.txt`, `rule-time.txt`), the scratch patches and the commit they apply to (`patches/`: `count.diff` with `CountBuild.swift`, the counting build; `subset.diff`, the subset rules that `KAJO_SUBSET_RULE` chooses (`specials`, `sp=<sel>;<sel>`, `depth=<n>`, `closure`, `budget=<bytes>`, `list=<file>`); `ss.diff`, `leverE.diff`, `leverHl.diff`, `leverR.diff`; `COMMIT`), the scripts (`scripts/measure.sh`, `micro.sh`, `mkarm.sh`, `kmods.sh`, `judge.py`, `table1.py`, `counts.py`), the micro kernels that do one send or one special `=` an iteration and their base (`micro/`), item 1's rows and table with the two test lists (`part1/item1/`: `kernel268.tests`, `nonkernel.tests`), the counting build's tables and the micro rows (`part1/item2/`, `part1/item3/`), the rule's copy (`part1/item4/`), the levers' rows, tables, texts and crossings (`part1/item5/`), the main session's rerun (`verify/`: `run.sh`, `texts.txt`, `ktests.txt`), the prompt of part 2 (`prompt-part-2.md`) and the record (`record/93.md`, `revised.md`, `record93.py`). Since the product's configuration on real code, part 2 (2026-12-10, `docs/decisions/94-product-config-part-2.md`, `docs/modules/product-config.md` with "Part 2 as built") `AOTSubset` in `Sources/KajoAOT/Options.swift` has `specials`, `depth`, `parse`, `spelling`, `usage`, `specialNames` and `product` (the default), `Image.nativeSpecialSelectors` in `Sources/KajoVM/Native/NativeInput.swift` is the image's special-selectors table by text, which `AOTLowering.object` and `units` take as `specialSelectors:`, `markedSend` in `Sources/KajoVM/ObjectModel/Frames.swift` holds its handler in `Worker.primitiveMethod` with the test hook `markedHandlerHookKind` (5, `Native/NativeState.swift`) and `markedHandlerHookAt`, `Tests/KajoVMTests/Interpreter/MarkedHandlerTests.swift`, `Tests/KajoVMTests/Native/StepTokenTests.swift` and `Tests/KajoVMTests/Native/SubsetSpecialsTests.swift` hold the tests, and `~/kajo-scratch/product-config/` also holds part 2's work (`part2/`: `step0/` the forcing tests' runs and the seam's diff, `step1/` the rule's two runs, tables, texts and crossings, `step2/` the cheat's rows, counts and disassembly, `patches/cheat.diff` with the commit it applies to, `gates/` the by-hand gates and the disassembly diff, the tier's `check/`), the main session's run on the head (`verify2/`: `run.sh`, `texts.txt`, `tests.txt`), the rule for the interpreter entering native code with its time (`enter-native/rule.txt`, `rule-time.txt`), the owner's answer as noted (`answers-note.md`) and the record (`record/94.md`, `record94.py`). Since the product's configuration on real code, part 3 (2026-12-10, `docs/decisions/95-product-config-part-3.md`, `docs/modules/product-config.md` with "Part 3 as measured"; nothing of the product changed) `~/kajo-scratch/product-config/` also holds the device rule with its time (`part3/rule.txt`, `rule-time.txt`), the prompt (`prompt-part-3.md`), the uncommitted device patch on 929fb50 (`part3/device.diff`: the image phase's `kernel.img.O`, `.O2` and `.CL.native.dylib`, `native=<name>` binding `<image>.<name>.native.dylib`, and the tests mode's `us_sel`, `n_sel`, `w_cycles`, `w_instr`, `workers_p_ghz`, `native_generated`, `native_bound` and `thermal_end` with the launch argument `exclude=`) and the scratch clone that holds it (`part3/tree/`), the Mac check (`part3/mac-check/`), each device's raw rows, console logs, block log, `kajo aot` lines and table (`part3/iphone/`, `part3/ipad/`), the verdicts and every arm's ten values (`part3/verdict-iphone.txt`, `verdict-ipad.txt`, `arms.txt`), the agent's notes and the restore lines (`part3/notes.txt`, `restore.txt`), its scripts (`part3/scripts/build.sh`, `blocks.sh`, `table.py`, `verdicts.sh`, `arms.py`), the main session's reader and readings (`verify3/p3.py`, `p3b.py`, `read.txt`, `read-cycles.txt`) and the record (`record/95.md`, `record95.py`). Since the brief of the module that compiles in the process (2026-12-10, `docs/modules/native-tier-compile.md`; nothing built) `~/kajo-scratch/native-tier-compile/` holds the prompt of part 1 (`prompt-part-1.md`) and the brief's record script (`record/brief.py`). Since the module's part 1 (2026-12-10, `docs/decisions/96-native-tier-compile-part-1.md`, `docs/modules/native-tier-compile.md` with "Part 1 as measured", "The main session's check of part 1" and "The parts as ordered after the check"; nothing of the product changed) `~/kajo-scratch/native-tier-compile/` also holds the agent's work (`part1/`: `patches/jit.diff` on 44796ea, the lowering's second front with `--native-jit`, `kajo jit-batches`, the live facts reader, the sampler `KAJO_SAMPLE_OUT`, the request order `KAJO_LATE_ORDER`, the verifier's switch `KAJO_NATIVE_VERIFY_AT` and the burn thread `KAJO_JIT_BURN`; `patches/enter.py <tree> A|B`, the entry's two forms with `KAJO_ENTER=0`; `rule/` the rule with its addendum and their times; `scripts/item1.sh` to `item8.sh`, `hc.py` and the tables' scripts; `results/item1` to `item9` with each item's raw file and table, the first passes kept apart, `item7-units-at-run-time.md` and `item10-signing.md`; `img/` the test lists `kernel268.tests`, `kernel267.tests` and `nonkernel.tests`), the main session's check (`verify/`: `rule.txt` and `rule-time.txt`, `prep.sh`, the driver `run.py`, the readers `read4.py` and `readk.py`, the probes of the publication rate `probe.txt` to `probe3.txt`, the policy rows `run-k.txt` with `read-k.txt`, the entry's rows `run-e-ktests267.txt` and `run-e-dtests.txt` with their readings, `ch-order.txt`), the entry part's rule and prompt (`entry/`) and the record (`record/96.md`, `record96.py`). Since the entry as measured (2026-12-10, `docs/decisions/97-native-tier-compile-entry.md`, `docs/modules/native-tier-compile.md` with "The entry as measured", "The main session's check of the entry" and "The machinery in parts"; nothing of the product changed) `~/kajo-scratch/native-tier-compile/entry/` also holds the patch scripts and their diffs on 6a65ff7 (`patches/base.py` the counters and the switch `KAJO_ENTER=0`, `M.py`, `M2.py`, `P.py`, `Z.diff`, `M.diff`, `M2.diff`, `P.diff`, `COMMIT`), the scripts (`scripts/build.sh` each tree plain and aligned, `prep.sh` the images and modules, `run.py <out> <runs> <row> <build> <arm>...`, `read.py`, `disasm.sh`, `fn.py`, `count.py`, `meas.sh`, `meas2.sh`, `second.sh`, `slowpaths.sh`), the images with their hashes (`img/`) and the results (`results/step0/table.md` the send path, `step0b/finding.md` form B, `step1/forms.md` with `disasm/identity.txt` and `fresh-apply.txt`, `step2/run1/`, `run2/` and `second/` each with `rows-ab.txt`, `rows-plain.txt` and `read.txt`, `step2/run2/late-ab.txt`, `step2/beside.txt`, `step3/list.md`), and `~/kajo-scratch/native-tier-compile/verify-entry/` the main session's check (`rule.txt` with its time, the reader `rd.py` with `read-agent.txt` and `read-mine.txt`, `go.sh` the rebuild, `Z.diff` and `M2.diff`, `interp-Z.txt` and `interp-M2.txt`, `rows-ab.txt`), with part 2a's prompt (`part2a/prompt.md`) and the record (`record/97.md`, `part2a-brief.md`, `record97.py`). Since the native tier compiling in the process, part 2a (2026-12-10, `docs/decisions/98-native-tier-compile-part-2a.md`, `docs/modules/native-tier-compile.md` with "Part 2a as built" and "The main session's check of part 2a") `lower/src/memory.rs` is the lowering's second front (`Region` with `process`, `reserve`, `take`, `stats` and `unmap`; `Arena` with `take` and `give_back`; `Provider`, the cranelift-jit memory provider; `Writing`, the write access of the compiling thread; `lower_into`; `Compiled`; `KajoMemoryReport`; the causes `CAUSE_REFUSED`, `CAUSE_FULL`, `CAUSE_FACTS` and `CAUSE_LOWERING`; the C entries `kajo_lower_memory`, `kajo_lower_memory_release`, `kajo_lower_memory_abi`, `kajo_lower_region_new`, `kajo_lower_region_free` and `kajo_lower_region_stats`; `BLOCK` 64 KiB, `RUN_BLOCKS` 4, `DEFAULT_REGION_BYTES` 1 GiB; its unit tests, with the broken variant `KAJO_LOWER_BROKEN_DATA_APART=1` by hand) and `target_for` in `lower/src/lib.rs` the code generator's settings for it (not position independent); `Sources/KajoAOT/Memory.swift` holds `CompileMode` (`all`, `product`; `parse`, `options`, `refusal`), `MemoryCause` with `goesOn`, `MemoryReport`, `CodeRegion` and `RegionStats` (the tests' seam), `AOTLowering.memory`, `memorySymbol`, `memoryABI` and `compileFields`, and `AOTLowering.chosenFacts` in `Lowering.swift` is the one function the object file's and the memory's facts come from; `Sources/KajoVM/Native/NativeCode.swift` holds `NativeCodeOwner` (`end`, once; a row in `CoreWordRuleTests`), `VMConfig.nativeCodeOwner` reaches it through `NativeTierConfig.codeOwner` and `VM.destroy` ends it after the native binding is released; `Headless.Options` has `nativeCode` and `nativeCompileReport`; `Sources/kajo/Compile.swift` holds `CompileRequest` and `compileBeforeStart` (`kajo run|test --compile all|product [--compile-verify]`; `KAJO_COMPILE_REGION_MIB` and `KAJO_COMPILE_REFUSE=1` for a run by hand); the run line and `kajo test`'s native event end with the eighteen `compile*` fields; `Tests/KajoVMTests/Native/CompiledInMemoryTests.swift` holds the five tests (the lines `compile-memory many-vms` and `compile-memory two-at-once`); `scripts/native-check.sh` has the configuration `memory`, `scripts/gates-lib.sh` the gate `native-memory`, `scripts/linux-inside.sh` the `golden` piece's `memory=`; and `~/kajo-scratch/native-tier-compile/part2a/` holds the prompt, the gate rule with its time (`rule/`), the lock's additions (`lock-added.txt`), the runs (`runs/`: `instructions/` with `raw.txt` and `table.md`, `images-tests/`, `refusals/`, the hardened copy's lines, `rule-times/`, `disasm-1/`, the lowering's tests on the start, the two `check-tier-test` runs, `sample-probe.out`, `tsan-new.txt`), the gates by hand (`gates/`), the thin test's clause and counts (`thin/`), the scripts (`scripts/`) and the tier's `check/`, `~/kajo-scratch/native-tier-compile/verify-2a/` the main session's check (`rule.txt` with its time, the readers `rd.py` and `rd2.py`, `read-agent.txt`, `rows.txt`, `read-mine.txt`, `refusals.txt`, the kernel image's test outputs `t-all`, `t-product` and `t-full`) and `~/kajo-scratch/native-tier-compile/record/` the record (`98.md`, `record98.py`), with part 2b's brief as written (`part2b-brief.md`, `brief2b.py`) and its prompt (`~/kajo-scratch/native-tier-compile/part2b/prompt.md`). Since the native tier compiling in the process, part 2b (2026-12-10, `docs/decisions/99-native-tier-compile-part-2b.md`, `docs/modules/native-tier-compile.md` with "Part 2b as built" and "The main session's check of part 2b") `NativeRequestList` in `Sources/KajoVM/Native/NativeUnits.swift` is the requests' weak list (in `NativeRequestQueue.list`, under `requestLock`; `takeRequestSlot`, `requestMethod`, `releaseRequestSlot`, `nativeForwardRequests`, `requestNamesAMethod`), `NativeRequest.slot` names a request's method, `nativeDeathPass` in `Native/NativeRetirement.swift` clears a dead method's slot and `forwardPendingRoots` in `Processes/External.swift` rewrites a forwarded method's; `NativeBinding.verifyEvents` with `nativeVerifyEvent` (`Native/NativeBinding.swift`) counts the events the native verifier checks, `verifyNativeAtStop` returns early when the count has not moved (`NativeBoundList.verifiedAt`) and `verifyNativeNow` holds the checks; `NativeCompileTestSwitches` in `Workers/VMConfig.swift` (`VMConfig.nativeCompileSwitches`, `Headless.Options.nativeSwitches`) holds `holdRunTimeRequests`, `nativeDeathLeavesRequest`, `nativeForwardLeavesRequest`, `nativeRequestReadOutside` and `nativeVerifyEveryStop`, each with its row in `SwitchTableTests`; the run line and `kajo test`'s native event have `nativeRequestsDead` and `nativeVerifyMs`; the model has the configuration switch `weakRequest` and the rules `deathClearsRequest`, `forwardRewritesRequest` and `readRequestInside` (`docs/models/native-tier.md`); `kajo_lower_memory` in `lower/src/memory.rs` runs inside one `catch_unwind` (the tests' seam `PANIC_FIRST`) and `read_facts` in `lower/src/lib.rs` cuts a refusal's line at a character's boundary; `scripts/lower-build.sh test` prints `lower-test: passed= defined= rc=` and `scripts/gates-lib.sh` has the gate `lower-test`; `Tests/KajoVMTests/Native/WeakRequestTests.swift` and `VerifierPlaceTests.swift`, `Tests/KajoCompilerTests/NativeRequestKernelTests.swift` and `Tests/KajoVMTests/Workers/TallyRuleTests.swift` (`tallyRows`; the line `tally-rule files= tallies= rows= problems=`) hold the tests, the replacing random test has the tallies `randomReplacingLate`, `randomReplacingNative` and `randomScavengesReplacing` (`KAJO_RANDOM_TALLY_HOLD` the forcing hold by hand), and `SeededVariant` has the three request variants; and `~/kajo-scratch/native-tier-compile/part2b/` holds the prompt, step 0b's rule with its time (`rule/`), the narrowed assertion's clause and counts (`thin/`), the seam diffs (`patches/`), the runs (`runs/`: `step0a` to `step0c`, `model/`, `step2/`, `step3/` with `verify-place.txt`, `seeded/`), the gates by hand with the disassembly diff (`gates/run1/`, and `gates/run0-switches-grew/` the diff before the switches moved), the start against itself (`ab-control/`), the scripts (`scripts/`) and the tier's `check/`, `~/kajo-scratch/native-tier-compile/verify-2b/` the main session's check (`rule.txt` with its time, `r1-model-check.txt`, `r2-suites.txt`, `r3-native-late.txt`, `r3-result.txt`), `~/kajo-scratch/native-tier-compile/answers-note.md` the owner's answers of 2026-12-10 as they came, and `~/kajo-scratch/native-tier-compile/record/` the record (`99.md`, `record99.py`). Since the owner's direction of 2026-12-10 (`docs/decisions/100-direction-2026-12-10.md`; nothing under `Sources/` changed) `docs/modules/native-tier-compile.md` ends with "The direction after part 2b" (the order of the JIT's parts), `docs/PROCESS.md` has the exception to "part 1 always measures" for the native tier's standard JIT techniques, the weekly Cranelift trial (the desktop app's scheduled task `kajo-cranelift-upgrade-check`, its prompt's copy `~/kajo-scratch/cranelift-upgrade/prompt.md`, its log `~/kajo-scratch/cranelift-upgrade/log.txt`, each trial under `~/kajo-scratch/cranelift-upgrade/<date>/`) and its Rust exception, `docs/modules/ffi.md` is the foreign-function interface's design draft, and `~/kajo-scratch/ffi/` holds its facts (`facts.md`), the draft as written (`design-draft.md`), libffi 3.8.3's archive and source (`download/`, `libffi-src/`) and the experiment not yet run (`experiment/`: `rule.txt` with its time, `targets.c`, the harnesses `bench_l.c`, `bench_a.c` with `tramp_arm64.S` and `bench_s.swift`, `run.sh`, `vendor.sh`), with the record in `~/kajo-scratch/native-tier-compile/record/` (`100.md`, `record100.py`). Since the foreign-function interface's experiment (2026-12-10, `docs/decisions/101-ffi-experiment.md`, `docs/modules/ffi.md` with "The experiment as run"; nothing under `Sources/` changed) `~/kajo-scratch/ffi/experiment/` also holds the rule's addendum, libffi's headers made once for each Apple platform (`vendored/`), the two runs' raw files with the primitive send's timing (`out1/`, `out2/`: `raw.txt`, `raw-a.txt`, `prim-send.txt`, `out1/cross/` the iPhone's and the simulator's objects), the arm `Ap` in `bench_a.c` (arguments placed at run time), the link-time table's probe (`table/`: `table.c`, `probe.txt`), the reading under the rule (`read.txt`), and `~/kajo-scratch/ffi/record/` the record (`101.md`, `record101.py`). Since the distributed `kajo`'s allow-jit (2026-12-10, `docs/decisions/102-allow-jit.md`) `scripts/kajo.entitlements` is the one entitlements file (`com.apple.security.cs.allow-jit`), `scripts/dist.sh` signs `Prebuilt/bin/kajo` and `Contents/Helpers/kajo` with it and logs `allow-jit: in both signed copies of kajo, not in the app` and `the signed kajo compiles into memory:`, `hard()` in `scripts/new-check.sh` is the signed copy's run with and without the file, `bothSignedCopiesOfKajoCarryAllowJITAndNothingElseDoes` in `Tests/KajoCompilerTests/DistributionTests.swift` reads the three files, and `~/kajo-scratch/allow-jit/` holds the first probe (`probe/`), the tier's `check/`, the scratch dmg's outputs (`dist/`), the failed test's rule and counted runs (`thin/`) and the record (`record/102.md`, `record102.py`); `~/kajo-scratch/native-tier-compile/record/part2c-brief.md` with `brief2c.py` is part 2c's brief as written and `~/kajo-scratch/native-tier-compile/part2c/prompt.md` its build agent's prompt. Since the native tier compiling in the process, part 2c (2026-12-11, `docs/decisions/103-native-tier-compile-part-2c.md`, `docs/modules/native-tier-compile.md` with "Part 2c as built" and "The main session's check of part 2c") `Sources/KajoVM/Native/NativeCompile.swift` holds the compile thread: `NativeJitConfig` (behind `VMConfig.nativeTier`; `VMConfig.nativeJit`, `Headless.Options.jit`), `NativeHashKey`, `NativeSpans` (the resume table's free spans: `take`, `give`), `NativeCompileOwn` (in `NativePublisherOwn.compile`), `liveNativeMethodInfo` (a method's facts from the running heap), `nativeFactsText` with `nativeFactsVersion` (the one writer of the facts' text, for `kajo aot` too), `compileLoop`, `compileStep`, `compileBatch`, `publishCompiled`, `startCompileThread`, `releaseCompiledUnits` and `nativeJitReport`; `NativeBinding` has `unitCapacity`, `made` (the unit slots in use, a row in `CoreWordRuleTests`) and `jit`, `NativeUnit.atRunTime` marks a unit made at run time, `serviceRetired` in `Native/NativeRetirement.swift` gives such a unit's span to the allocator, `nativeRequestAtInstall` queues every install under `--jit`, `NativePublishPoint` has `factsRequested` and `lowered`, `NativeCompileTestSwitches` has `jitFactsReadOutside` and `jitPublishIntoRetired` (rows in `SwitchTableTests`), `Counter` ends with the six `nativeJit*` counters and the stop records name participant `workerCount + 2` `compiler`; `Sources/kajo/Compile.swift` holds `JitRequest`, `jitBeforeStart` and `jitStoppedLine` (`kajo run|test --jit all|product`; `KAJO_JIT_BATCH`, `KAJO_JIT_HOLD_US`); the run line and `kajo test`'s native event end with the `jit*` fields; in `lower/src/lib.rs` `lower_all` answers a result, `Fail` (`Method`, `Batch`), `caught`, `define_stub` and `panic_text` are a method's failure with its batch standing and `LOWER_UNWRAPS` with the test `the_unwraps_left_are_the_tables` the unwraps that stay, and in `lower/src/memory.rs` a full region is an allocation error and `LIKELY_REFUSAL` names the entitlement; the model has the configurations `compileOnly`, `compileAndForward` and `compileAndDie`, the rule `factsInside` and the probe `witnessSpanReuse` (`docs/models/native-tier.md`, "Part 2c of the compiling module"); `scripts/native-check.sh` has the configuration `jit` and `scripts/gates-lib.sh` the gate `native-jit`; `Tests/KajoVMTests/Native/JitTests.swift` holds the nineteen tests (`NativeTest.jit`, `jitUnit0(for:)` and `jitConfig` in `NativeSupport.swift`; `VM.compileNativeNext()` drives the thread's steps on the test's thread) and `Tests/KajoVMTests/Workers/RandomPrograms.swift` the two compile-thread suites with tallies of their own; and `~/kajo-scratch/native-tier-compile/part2c/` holds the gate's rule with its time (`rule/`), the runs (`runs/`: step 0's failing runs on the start and the objects' comparison, `jit-tests-5.txt`, `random-jit-2.txt`, `measure-1/` with `table.md`, `qos-1/`, `qos-2/`, `rule-times/`, `tsan-new/`), the gates by hand with the disassembly diff (`gates/run1/`, `gates/disasm-1/`), the start against itself (`ab-control/`), the scripts and the tier's `check/`, `~/kajo-scratch/native-tier-compile/verify-2c/` the main session's check (`rule.txt` with its time, `r3-model-check.txt`, `r4-jit-tests.txt`, `r5-golden.txt`, `r5-kernel-test.txt` and each one's result line), `~/kajo-scratch/native-tier-compile/hot/` the next part's facts prompt and facts (`facts-prompt.md`, `facts.md`, read at f71aea4), `~/kajo-scratch/native-tier-compile/record/part3a-brief.md` with `brief3a.py` part 3a's brief as written, `~/kajo-scratch/native-tier-compile/part3a/prompt.md` its build agent's prompt, and `~/kajo-scratch/native-tier-compile/record/` the record (`103.md`, `record103.py`). Since the native tier compiling in the process, part 3a (2026-12-11, `docs/decisions/104-native-tier-compile-part-3a.md`, `docs/modules/native-tier-compile.md` with "Part 3a as built" and "The main session's check of part 3a") `Sources/KajoVM/Native/NativeHot.swift` holds what is hot and the entry: `NativeHotEntry` (a line of a worker's table of `nativeHotEntries`, 512), `NativeJitWorker` behind `Worker.jit` (the table, the thresholds, `entryOn`, the worker's copy of the publication word, the pending method of an entry) with `NativeJitWorkerCounters`, `attachJit` and `detachJit`, `jitBudgetCheck` (the tick and the flush, called at the end of `pollSlow` in `Workers/Poll.swift`), `jitCallOut` (from `nativeContinue`'s unbound answer) and `jitPrimCallOut` (from `nativeSendSlow`'s primitive path), `jitAsk` (a request from a worker under `requestLock`, room for `nativeHotRequestRoom`, 16 384, reserved at the bind), `lookupMissEntry`, `lookupPlain`, `lookupForNative`, `jitTakePending`, `enterBoundSend` and `enterDecide` (the entry at a send, from `lookupMiss` and `doesNotUnderstand` in `Interpreter/Send.swift`), `flushNativeCache`, `nativeHotReport` and the hook kind `jitEntryHookKind` (6); `Worker.nativeCache` is native code's lookup cache (`W_CACHE`; `nativeFormatVersion` 4) and `Worker.jit` the worker's last field; `NativeUnitsShared.published` is the publication word (a row in `CoreWordRuleTests`), `NativeRequest.raw` and `NativeRequestQueue.firstAt` serve the workers' requests and the gather (`gatherWait` in `Native/NativeCompile.swift`), `NativeSpans` counts spans taken again (`nativeSpansReused`), `NativeJitConfig` has `hot`, `ticks`, `calls`, `entry` and `gatherUs` and `unitCapacity` 16 384; `NativeCompileTestSwitches` has `jitRequestNoSlot`, `jitNoFlushAfterPublication`, `jitEntryIgnoresStepping` and `jitEntryInsideNative` (rows in `SwitchTableTests`); `Sources/kajo/Compile.swift` reads `kajo run|test --jit hot` with `KAJO_JIT_TICKS`, `KAJO_JIT_CALLS`, `KAJO_JIT_ENTRY=0` and `KAJO_JIT_GATHER_US`; the run line and `kajo test`'s native event have the fields from `jitTicks` to `jitToFirstEntryMs` (`jitEntered`, `jitPrimCallsTaken`, `jitLineEvictions` and `jitPastAsked` among them) and `nativeSpansReused`; `lower/src/memory.rs` has `RUN_BLOCKS` 1; the model has the configurations `hotAndForward`, `hotAndDie` and `twoGroupsAndForward` and the rules `requestHasSlot`, `entryWithoutStop`, `publishReadsUnitState` and `dropAlreadyBound` (`docs/models/native-tier.md`, "Part 3a of the compiling module"); `scripts/native-check.sh`'s configuration `jit` runs `hot`; `Tests/KajoVMTests/Native/HotTests.swift` holds the nineteen tests (`hotRuntime`, `Runtime.hot` and `hotLine`; the margins `hot.calls.*` and `hot.primCalls.*`) and `Tests/KajoVMTests/Workers/RandomPrograms.swift` the two hot suites with `HotTally`, `hotEntrySeedBound` and tallies of their own; and `~/kajo-scratch/native-tier-compile/part3a/` holds the prompt and the resume message, the rules with their times (`rule/`), the first tier as it stopped (`check/`) and the second (`check-2/`), the measurement (`measure/run1/` with `read.md`, `measure/blocks/`), the thin tests' and the relocation test's counts (`thin/`, `reloc/`), the addition's measurement with its two binaries (`prim/`), the runs (`runs/`, with the disassembly diffs `disasm-2` and `disasm-3` and `tsan-new/`), the gates by hand (`gates/run1/`), the start against itself (`ab-control/`), the scripts and the kept images (`build/img`), `~/kajo-scratch/native-tier-compile/verify-3a/` the main session's check (`rule.txt` with its time, `reading-notes.md`, `r3-model-check.txt`, `r4-suites.txt`, `r5.sh` with `r5/` and each one's result line), `~/kajo-scratch/inlining/answer-note.md` and `~/kajo-scratch/ffi/answer-note-libffi.md` the owner's two answers of 2026-12-11 as noted, and `~/kajo-scratch/native-tier-compile/record/` the record (`104.md`, `record104.py`), with part 3b's brief as written (`part3b-brief.md`, `brief3b.py`) and its build agent's prompt (`~/kajo-scratch/native-tier-compile/part3b/prompt.md`). Since the native tier compiling in the process, part 3b (2026-12-11, `docs/decisions/105-native-tier-compile-part-3b.md`, `docs/modules/native-tier-compile.md` with "Part 3b as built" and "The main session's check of part 3b") `blockEntry` and `enterBoundBlock` in `Sources/KajoVM/Native/NativeHot.swift` are the entry at a block's `value`, called on what `activateClosure` answered in `specialFastPath` and `activationPrimitive` (`Interpreter/Special.swift`), `enterDecide` takes `block:`, the hook kind is `jitBlockEntryHookKind` (7) and the counters `jitBlockEntered` and `jitBlockInterpreted` are on the run line and the native event under `--jit`; `Tests/KajoVMTests/Native/BlockEntryTests.swift` holds the twelve tests (`hotRuntime(blocksOf:)` with `isBlockName`, `Runtime.blockMethods(of:)`, `EntryHookBox(kind:)`; the margins `blockEntry.*`), `HotTests` the forcing test under `stopEveryPoll`, and `kernelEnds` with `relocationPerturbSleepUs` in `Tests/KajoVMTests/Relocation/RelocationKernelTests.swift` the relocation kernels' wait; and `~/kajo-scratch/native-tier-compile/part3b/` holds the rules with their times (`rule/`), the hunt for the interpreted cost (`hunt/`: `run1.txt`, `read1.txt`, `verdict.txt`, `addresses.txt`), the patches never committed (`patches/`: `Hpad.diff`, `Hpad2.diff`, `Spad.diff`, `reloc-seam.diff`, step 1's two forms), the runs (`runs/`), the forms' reading (`step1/`), the measurement (`measure/run2/` with `read.md`), the gates by hand (`gates/`), the first tier as it stopped (`check/`) and the second (`check-2/`), the tools test's rule and count (`thin-tools/`), the start against itself (`ab-control/`) and the scripts (`scripts/build-arm.sh` builds an arm again from a commit and a patch), `~/kajo-scratch/native-tier-compile/verify-3b/` the main session's check (`rule.txt` with its time, `answer-note.txt` the owner's answer as noted, `scripts/`, `build/addresses.txt`, `r3-rows.txt` with `r3-read.txt`, `r7/`, `product-address.txt`, `r8-model-check.txt`, `r8-suites.txt` and each one's result line), and `~/kajo-scratch/native-tier-compile/record/` the record (`105.md`, `record105.py`). Since the brief of the main loop's place and the hot default (2026-12-11, `docs/modules/loop-pin-hot-default.md`; nothing built) `~/kajo-scratch/loop-pin-hot-default/` holds the reader's prompt and its facts with a file and line for each (`facts-prompt.md`, `facts.md`, read at c5fd6f4), the build agent's prompt (`prompt.md`) and the brief's record script (`record/brief.py`). Since the main loop's place and the hot JIT as the default (2026-12-12, `docs/decisions/106-loop-pin-hot-default.md`, `docs/modules/loop-pin-hot-default.md` with "As built" and "The main session's check") `JitRequest.off`, `refuseJitOff`, `engineName`, `JitDefault`, `jitByDefault` and `JitFallback` in `Sources/kajo/Compile.swift` are `kajo test`'s default and the engine's name (`jitBeforeStart` takes `byDefault:` and answers a fallback where an explicit `--jit` stops; `KAJO_JIT_DEFAULT_SEAM=interface|full` is the tests' seam, read by the default only), `ProtocolClient.send(_:_:quiet:ceiling:)` with `QuietWait` in `Sources/KajoDev/Client.swift` is a wait for a reply bounded by the target's silence, `Tests/KajoCompilerTests/TestEngineTests.swift` holds the engine tests (`KAJO_ENGINE_TEST_KAJO` names another `kajo`; the margin `engine.run`), `ToolsProbe class>>holdTagProbe:`, `removeAsksNow` and `tagProbeRemoved` are the tag test's asking again (`KAJO_TOOLS_HOLD_CLASS=<ms>` the forced hold by hand; the line `tools-tags remove asks= refusals=`), `aSessionsProjectRebuildsTheImageItEdited` in `Tests/KajoCompilerTests/AgentInterfaceTests.swift` digests class by class and prints `roundtrip-wait step= total_s= longest_quiet_s= events=` with the margins `protocol.evaluate.aSessionsProjectRebuildsTheImageItEdited.quiet` and `.total` (`KAJO_ROUNDTRIP_SLOW_MS=<ms>` the forced slow target by hand), `scripts/gates-lib.sh` has the gate `jit-default` with `gl_check_jitdefault`, `scripts/check-hot-path-arc.sh` its check 5 (the loop's place), `scripts/ab.sh` and `scripts/new-check.sh` each a `loop_of`; and `~/kajo-scratch/loop-pin-hot-default/` also holds the agent's rules with their times (`rule/`: `step1-rule.txt`, `step2-addendum.txt`, `tiers-rule.txt`), step 0's forced runs (`step0/`), step 1's and step 2's raw launches and tables (`step1/`, `step2/`: `run1.txt`, `read1.txt`), the patches never committed (`patches/`: the pads `P0.diff` to `P48.diff`, `A32.diff`, the two pins `C1.diff` and `C2.diff`), the section probes (`probes/section/`), step 3's rows (`step3/rows.txt`), the gates by hand (`gates/`), the disassembly diff on the final code commit (`runs/disasm-final/`), the start against itself (`ab-control/`), the tier's `check/`, the scripts (`scripts/build-plain.sh`, `build-cand.sh`, `measure.sh`, `read-step1.py`, `read-step2.py`, `step3-measure.sh`), the main session's check (`verify/`: `rule.txt` with its two times, `answer-note.txt` the owner's answer as noted, `scripts/`, `build/addresses.txt`, `patches/P28.diff`, `rows/run1.txt` with `rows/read1.txt`, `r5/`, `r6-check-tier-test.txt`, `r8-suites.txt` and each one's result line) and the record (`record/106.md`, `record106.py` and the texts it reads). Since the brief of serving under the JIT (2026-12-12, `docs/modules/jit-serving.md`; nothing built) `~/kajo-scratch/jit-serving/` holds the reader's prompt and its facts with a file and line for each (`facts-prompt.md`, `facts.md`, read at b657b47), the build agent's prompt (`prompt.md`) and the brief's record script (`record/brief.py`). Since serving under the JIT (2026-12-12, `docs/decisions/107-jit-serving.md`, `docs/modules/jit-serving.md` with "As built" and "The main session's check") `Sources/KajoAOT/Jit.swift` holds the JIT's set-up (`JitSetups.make(mode:image:files:hasUnit0:environment:seam:library:)`, `JitSetup` with `apply(to:)`, `JitRefusal` with its word, the default's clause, the explicit option's line, its exit status and `goesOn`), which `jitBeforeStart` and `jitByDefault(... serving:)` in `Sources/kajo/Compile.swift` call; `Headless.Options.engine` names what runs a program and `nativeTierSwitches` carries the native tier's test switches; `ShellVM.engine` (a checked member; `ShellBridge.engine`) is the host's word that primitive 172 (`DevProtocol class primHostEngine`, `DevProtocol class>>hostEngine`) answers to the image and `DevSession>>info` puts into `session.open`'s answer; `DevTarget` sets it from its options; `ShellCloseReport.nativeFields` with `nativeField(_:)` carries the run's native fields out of a close; `serveTarget` and `serveEndLine` in `Sources/kajo/main.swift` print a serving `kajo`'s `kajo: engine=` and `kajo: end engine=` lines; `Sources/KajoVM/Shell/ShellInspection.swift` holds `ShellNativeLook` and the internal `ShellVM.nativeLook()` (the bound list's names, the workers' counters and each Process's native markers and place, read in a host stop, for tests); `scripts/serve-default.sh <image> [kajo]` is the gate `jit-default`'s serving check; `Tests/KajoCompilerTests/JitProtocolTests.swift` holds the table's eleven tests with `jitServeTarget`, `waitEngine` and `lookLine` (the margins `jitServe.<test>.<wait>.quiet` and `.total`), `ServeEngineTests.swift` holds `ServedProcess`, `serveRound`, `checkoutLowerLibrary`, `ServeEngineTests`, `ServeJitTests` and `ServeDefaultTests` (`KAJO_ENGINE_TEST_KAJO` names another `kajo`), `RunningTarget(jit:jitEnvironment:configure:)` in `DevProtocolTests.swift` makes a target under the JIT, `sendWatching` with `WatchedReply` in `ReviewFixesPart2Tests.swift` is a request's wait on a progress counter of the target, `Tests/KajoCompilerTests/Fixtures/ab-table/` is the A/B table's fixture, `FakeDevClient>>sessionOpened` answers an engine and the target picker's status shows it; and `~/kajo-scratch/jit-serving/` also holds the agent's rules with their times (`rule/`), step 0's forced runs and seam diff (`step0/`), step 1's runs alone, loaded, interpreted, broken and under the stress flags (`step1/`), step 2's (`step2/`), the measurements with their scripts and the wake-up probe (`measure/`, `scripts/`, `measure/probe/rusage.c`), Linux under the JIT (`linux-jit/`), the gates by hand (`gates/`), the disassembly diff (`runs/disasm-final/`), the start against itself (`ab-control/`), the tier's `check/`, the main session's check (`verify/`: `rule.txt` with its two times, `scratch-inside.diff` with `inside/` and `inside-result.txt`, `build/`, `scripts/r5.sh` and `r5b.sh` with `r5/`, `r6/`, `r8/` and each one's result text) and the record (`record/107.md`, `record107.py` and the texts it reads); `~/kajo-scratch/mac-apps-jit/facts-prompt.md` is the next module's facts prompt. Since the brief of the Mac apps under the hot JIT, part A (2026-12-12, `docs/modules/mac-apps-jit.md`; nothing built) `~/kajo-scratch/mac-apps-jit/` holds the reader's prompt and its facts with a file and line for each (`facts-prompt.md`, `facts.md`, 137 facts read at 22dda47), the build agent's prompt (`prompt.md`) and the brief's record script (`record/brief.py`). Since the Mac apps under the hot JIT, part A (2026-12-12, `docs/decisions/108-mac-apps-jit-part-a.md`, `docs/modules/mac-apps-jit.md` with "As built" and "The main session's check") `Sources/KajoApp/Engine.swift` holds the engine's seam (`AppJit`, `AppJitOutcome`, `AppJitSetup`, `AppEngineChoice`, `AppEngineResult` and `AppEngine.prepare`, which gives a VM's options a JIT or answers a fallback's word and line and never stops an app), `Sources/KajoAppJit/Compiler.swift` is the library product `KajoAppJit` (`KajoAppJit.compiler`, over `JitSetups.make`; linked by the Mac shell and `KajoCompilerTests` only, left out on Linux), `ShellRuntime.init(... engine:)` prepares the engine and is the one place an app's `ShellVM.engine` is set (`ShellRuntime.engine`, `engineResult`), `LaunchOptions.compiler` is the compiler a host carries (set by `MacShell.swift`; not a launch argument), `shellEngineChoice` in `Sources/KajoShellCore/Runtime.swift` reads `jit=hot|all|product|off` (refused with a line on a host with no compiler and beside a bound native module), `DevMode.hotByDefault` (false) is the developer UI's default, the golden mode's `goldenEngine` is `AppEngine.prepare`'s second caller, `Telemetry.noteEngine` with `ShellVM.engineReport()` puts `engine=`, `fallback=` and under a compile thread `jit_lowered= jit_groups= jit_entered= jit_block_entered= jit_code_bytes= jit_cpu_ms= jit_stopped= jit_pri=` on every result line, `LaunchReport.armShell` and `engineFields` end the launch report with the engine, the launch trace has the steps `engine-chosen`, `engine-image-read`, `engine-set-up`, `runtime-made` and `tools-opened`, `mode=dev` takes `quit=1` and `quit-after-ms=<n>` and prints `session_engine=`, the devsession line has `main_busy_frac=` and the `ru_*` fields, the product mode passes the launch's own options (`product=1`), `apps/KajoShell-macOS/project.yml` has the build phase "Build the lowering" (`KAJO_LOWER_DIR`, `ENABLE_DEBUG_DYLIB: NO`, `-force_load` of `libkajo_lower.a` with `-u` for its eight entries, arm64 only), `DevTarget.run` waits untimed between turns with `DevTarget.runCounts` (`RunCounts`: turns, empty turns, waits), `ProcessRecord.stepRewound` (`Sources/KajoVM/Workers/VMState.swift`, in the padding after `stepFresh`) is the pc of a send's poll that cleared a step's fresh state, read by `stepPoll` in `Processes/Debugging.swift`, `ShellNativeLook.inside` says for each Process on a worker whether its worker's code epoch word is not quiescent, `waitInside` in `Tests/KajoCompilerTests/JitProtocolTests.swift` waits for it, `Tests/KajoCompilerTests/ShellEngineTests.swift` holds the shells' engine tests (in-process), `TargetWaitTests.swift` the untimed wait's two tests and `WholeKernelTestRunTests`, `TestSize.swift` the trait `plainGatesOnly`, `DebuggerProtocolTests` (`DevProtocolTests.swift`) the two step tests, `compiler()` in `scripts/apps-check.sh` reads a binary for the compiler; and `~/kajo-scratch/mac-apps-jit/` also holds the agent's rules with their times (`rule/`), step 0's runs (`step0/`), the linking probe (`probe/`), step 1's app checks, suites and quits (`step1/`), the measurements with the kept binaries and image (`measure/`: `0c/`, `step2/run1/` with `read.txt`, `bin/`, `img/`), the scratch dmg (`dist/`), the gates by hand (`gates/run1/`), the scripts (`scripts/`), the first tier as it stopped (`check/`), the agent's tier (`check-2/`) and the tier on the main session's correction (`check-3/`), the main session's check (`verify/`: `rule.txt` with its time, `notes.md`, the reader `rd2.py`, `step/` the step tests' runs on each form of the poll, `r5.sh` with `r5/` the app's launches, `r8.sh` with `r8/` the suites, `idle-mine.txt`), the owner's answer on saving as noted (`~/kajo-scratch/image-save-path/answer-note.md`) and the record (`record/108.md`, `record108.py` and the texts it reads). Since the briefs of the hot JIT's set-up and of where an image may be saved (2026-12-12, `docs/modules/jit-setup.md` and `docs/modules/image-save-path.md`; nothing built) `~/kajo-scratch/jit-setup/` holds the reader's prompt and its facts with a file and line for each (`facts-prompt.md`, `facts.md`, 141 facts read at 508a778), the brief as written (`record/brief.md`), the build agent's prompt (`prompt.md`) and this note's script (`record/briefs.py`), and `~/kajo-scratch/image-save-path/` the owner's answer as noted (`answer-note.md`), the reader's prompt and its facts (`facts-prompt.md`, `facts.md`, 107 facts read at 508a778) and the brief as written (`record/brief.md`). Since the hot JIT's set-up (2026-12-12, `docs/decisions/109-jit-setup.md`, `docs/modules/jit-setup.md` with "As built" and "The main session's check") `JitSetups.make` in `Sources/KajoAOT/Jit.swift` is the set-up's first half and answers a `JitSetup` (a class: `apply(to:)`, `secondHalf`, `refusal`, `onRefusal`; the seams `KAJO_JIT_UNIT0_FAIL=1` and `KAJO_JIT_BROKEN=nosecondhalf`), `Headless.Options.jitAfterLoad` (a `NativeAfterLoad`: `mode`, `refused`, `run`, `wrapped(before:after:)`) carries the second half and `Headless.afterLoad(image, &options, &vc)` runs it in `ShellVM.init`, `Headless.run` and `Headless.test` after the host's load and before its VM is made, `Options.engine` reads `jit-<mode>` while a second half is pending or was had, `ImageLoadTally` in `Sources/KajoVM/Headless.swift` (`counting`, `loads`, `facts`) counts loads and walks of the facts on a test's own thread, `AppEngine.prepareHalves` and `AppEngine.secondHalf` with `AppJitSetup.refusal` in `Sources/KajoApp/Engine.swift` are the apps' two halves (`prepare` reads the image's first 64 bytes), `goldenSecondHalf` in `Sources/KajoShellCore/Modes.swift` the golden mode's, `JitDefault` in `Sources/kajo/Compile.swift` is a class read after the host made its VM and `jitBeforeStart` takes `onDefaultRefusal`, the launch trace has the steps `engine-image-loaded` and `engine-unit0 made|refused`, `ShellVM.jitWindow()` with `ShellJitWindow` (a checked member) reads the compile thread's and the workers' counters in a host stop, `mode=devsession` takes `typing-interval-us=<n>` and its line has `type_interval_us`, `stops_window`, the ten `jitw_*` fields and `steps_max_turn_ms`, `gl_check_hottests` in `scripts/gates-lib.sh` is the gates' check of the tests mode under `jit=hot`, `Tests/KajoCompilerTests/JitSetupTests.swift` holds the load-counting tests, and `~/kajo-scratch/jit-setup/` also holds the agent's rules with their times (`rule/`), step 0's runs (`step0/`), step 1's seam diff, runs, refusal tables and traces (`step1/`), step 2's launches and readings (`step2/`), step 3's raw rows and reading (`step3/run1/`), the kept binaries and images (`build/kajo-start`, `kajo-head-1`, `shell-start`, `shell-head2`, `img/`), the scripts (`scripts/`: `refusals.sh`, `step2a.sh`, `step3-*.sh`, `read-*.py`, `trace.sh`, `by-hand.sh`), the thin test's rule and counts (`thin/`), the gates by hand (`gates/run1/`), the start against itself (`ab-control/`), the tier's `check/`, the main session's check (`verify/`: `rule.txt` with its time, `r3.sh` with `r3/`, the readers `rd3.py` with `read-step3.txt` and `read-2a.txt`, the probe's rule with its time, `probe-f.sh`, `probe-f.txt` and `probe-f-read.txt`) and the record (`record/109.md`, `record109.py` and the texts it reads), and `~/kajo-scratch/image-save-path/prompt.md` is the next build agent's prompt. Since where an image may be saved (2026-12-13, `docs/decisions/110-image-save-path.md`, `docs/modules/image-save-path.md` with "As built", "The follow-up as built" and "The main session's check") `Sources/KajoVM/Processes/SaveName.swift` holds `ImageSaveName` (`refusal`, the one name rule, `maxBytes`), `savePrimitive` in `Processes/SavedProcesses.swift` is primitive 142 (a name checked before the save, a refusal answered as a String, the host's saver called in a blocking region, the folder answered with no argument: `Smalltalk saveDirectory`, `primSaveDirectory`) with `SavedImages` (the saver, how many nil images to keep, the host's claims), `Counter` ends with `savesWritten`, `savesRefused` and `savesDropped`, `Sources/KajoVM/Shell/ImageFolder.swift` holds `ImageSaver` (its `folder` optional), `ImageSaveAnswer`, `ImageFolder` (the confined write; `path`, `beforeRename` and `ImageFolderBroken` the tests' seams), `UnavailableSaveFolder`, `SaveHost`, `SaveSystem` and `ImageFolders` (`folder(for:system:home:environment:applicationSupport:bundleIdentifier:)`, `normalized(_:relativeTo:)`, `home`, `kajoAppSupport`), `PlatformFiles` has `openDirectory`, `createExclusive(_:in:mode:)`, `rename(_:_:in:)`, `remove(_:in:)`, `sync` and `makeDirectory(at:)` on both systems, `commandLineSaves` in `Sources/kajo/Saves.swift` reads `--saves`, `ShellVM` has `takeSavedImages()` and `saveDirectory` (checked members) and `snapshot(to:)` writes the host's path itself, `Headless.Options.keepSavedImages`, `KajoApplication.saveFolder()`, `shellSaveFolder` (`saves=`) and `ProductPaths.imagesFolder` are the apps' folders, `NativeAfterLoad.State` (`asked`, `had`, `refused`) is the JIT's second half's state, `Tests/KajoVMTests/Processes/ProgressWait.swift` holds `Runtime.waitAllTerminatedOnProgress`, `Tests/KajoVMTests/Processes/SavePathTests.swift` holds `SavePathTests`, `ImageFolderTests` and `SaveFolderTests`, `Tests/KajoCompilerTests/SavePathHostTests.swift` holds `SavePathHostTests` and `SavePathCommandLineTests`, and `~/kajo-scratch/image-save-path/` holds the facts and prompts, the tier's `check/` and the follow-up's `check-2/`, step 0's runs (`step0/`), the refusal tables on the start and the head (`table-start/`), the follow-up's prompt and runs (`followup/`), the main session's check (`verify/`: `rule.txt` with its two times, `build.sh` and `build2.sh`, `r3.sh`, `r3b.sh` and `r9.sh` with their outputs, the first pass kept in `f5a187e/`) and the record (`record/110.md`, `record110.py` and the texts it reads); `~/kajo-scratch/typing-idle/` holds the next module's facts prompt, facts and brief draft. Since typing on an idle Mac, part 1 (2026-12-13, `docs/decisions/111-typing-idle-part-1.md`, `docs/modules/typing-idle.md` with "As built", "The main session's check" and "The default's rule after part 1") `Sources/KajoShellCore/MeasurementActivity.swift` holds `MeasurementActivity.hold()` (the activity against App Nap that `mode=devsession` and `mode=scenario` take at their start; `held`), `Sources/KajoShellCore/KeyRecords.swift` holds `KeyRecorder` (a record for each typed key and a `gap` line for each frame gap over 1.5 intervals, kept in arrays reserved before the window and written after it as `keys-<tag>-<run>.txt` in `outdir`; `keyrecords=0` turns it off), `ShellVM.mainWorkerSample()` with `ShellMainSample` in `Sources/KajoVM/Shell/Shell.swift` (a checked member) reads worker 0's own interpreter, native and JIT counters, four atomic words of the VM and the compile thread's CPU with no stop, on the thread that runs worker 0's turns only, `mode=devsession` takes `typewait=diagnostics` (the typing starts when the type checker's first check has answered; `DevSessionBench class>>startTyping:afterDiagnostics:`, `diagnosticsAnswered`, `typeInto:`, the line `devsession: checked`), `Tests/KajoCompilerTests/TypingIdleTests.swift` holds the tests, and `~/kajo-scratch/typing-idle/` also holds the agent's rule and its addendum with their times (`part1/`), the five arms' block with every launch's console and key file (`part1/arms/T.txt`, `T-files/`, `read.txt`, `read-kind.txt`, `read-check.txt`), the records' own cost (`part1/cost/`), step 0a's rows and the assertion's proof (`step0a/`), the scripts (`scripts/`: `block.sh`, `launch.sh`, `beside.sh`, `build-shell.sh`, the readers `read.py`, `read_kind.py`, `read_check.py`, `fields.py`), the kept shells with their commits (`bin/start`, `bin/s0a`, `bin/head1`), the tier's `check/`, the main session's check (`verify/`: `rule.txt` with its time, the reader `rd.py` with `read-mine.txt`, `r6.sh` with `r6.txt`, `r6-files/` and `r6-read.txt`) and the record (`record/111.md`, `record111.py` and the texts it reads). Since the default's rule, third run (2026-12-13, `docs/decisions/112-hot-default-third-run.md`, `docs/modules/typing-idle.md` with "The default's rule, third run", "The main session's check of the third run" and "The rule's addendum (the fourth reading)"; nothing under `Sources/` changed) `~/kajo-scratch/typing-idle/default/` holds the rule with its time (`rule.txt`, `rule-time.txt`), the agent's scripts and reader (`scripts/`: `run.sh`, `devblock.sh <block file> <D|T|Tn> <none|storm> <rounds> <arm>...`, `ffblock.sh`, `idleblock.sh`, `launch.sh`, `beside.sh`, `read_rule.py`), the reader's test on kept files (`reader-test/`), the run (`run1/`: a block file and a directory of launch directories for each of D-none, D-storm, T-none, T-storm, Tn-none, Tn-storm, F-dev, F-app and I, `block.log`, `read.txt`), the main session's check (`verify/`: `rule.txt` with its time, `rule-hash.txt`, the reader `rd.py` with `read-mine.txt`), the addendum with its time and hash (`rule-addendum.txt`, `rule-addendum-time.txt`, `verify/rule-addendum-hash.txt`), and `~/kajo-scratch/typing-idle/record112/` the record (`112.md`, `record112.py` and the texts it reads). Since the developer UI's default on the Mac (2026-12-13, `docs/decisions/113-hot-default-on.md`, `docs/modules/typing-idle.md` with "The default's rule, fourth reading" and "The main session's check of the fourth reading") `DevMode.hotByDefault` in `Sources/KajoShellCore/DevModes.swift` is true under `#if os(macOS)`, `theDeveloperUIsDefaultOnTheMacIsTheHotJit` in `Tests/KajoCompilerTests/ShellEngineTests.swift` is its test, and `~/kajo-scratch/typing-idle/default/` also holds the fourth reading's prompt (`prompt-4.md`), the agent's reader and driver (`scripts/read_addendum.py`, `devblock4.sh`), the reader's test (`reader-test4/`), the block (`run2/`: `Ts-storm.txt`, `Ts-storm-files/`, `read.txt`, `try/`), step 3's test runs and launches (`step3/`), the tier's `check-4/`, `mac-shell-tests` by hand (`mac-shell-tests-byhand/`), the main session's check (`verify/`: `rule-4.txt` with its time, the reader `rd4.py` with `read4-mine.txt`, the three launches `w6/`), and `~/kajo-scratch/typing-idle/record113/` the record (`113.md`, `record113.py` and the texts it reads). Since the brief of the Mac apps under the hot JIT, part B (2026-12-13, `docs/modules/mac-apps-jit-part-b.md`; nothing built) `~/kajo-scratch/part-b/` holds the reader's prompt and its facts with a file and line for each (`facts-prompt.md`, `facts.md`, 128 facts read at b6781f5), the brief as written (`brief.md`), the rule that decides a generated Debug app's default with its time and hash (`rule.txt`, `rule-time.txt`, `rule-hash.txt`), the build agent's prompt (`prompt.md`), the main session's verification rule with its time (`verify/rule.txt`, `verify/rule-time.txt`) and this note's script (`record/brief.py`). Since the Mac apps under the hot JIT, part B (2026-12-13, `docs/decisions/114-mac-apps-jit-part-b.md`, `docs/modules/mac-apps-jit-part-b.md` with "As built" and "The main session's check") `KajoApplication.main(_:development:compiler:)` and `KajoAppRunner(configuration:platform:development:compiler:)` in `Sources/KajoApp/Application.swift` take the compiler a build carries (`AppJit?`; the runner's `arguments`, `environment` and `engineRefusal` are its tests' seams and its refusal's line), `KajoApplication.hotByDefault` is the generated app's default (true under `#if os(macOS)`), `AppEngine.appChoice(arguments:compiler:hotByDefault:native:environment:)` in `Sources/KajoApp/Engine.swift` reads the last `kajo-jit=` and `AppEngineChoice.argument` names the argument in a fallback's line (`jit` in the shells, `kajo-jit` in a generated app), an app's start prints `mode=app run=engine build=<debug|release> engine=<e>[ fallback=<word>]` and its launch trace has `did-finish-launching`, `engine-chosen` and `runtime-made`, a Debug app's frames line ends with the engine and the compile thread's counters (`Sources/KajoAppDevelopment/Development.swift`), `Templates.compilerFrameworks`, `loweringEntries`, `loweringFlags`, `macDebugReadme` and `dependencies(mac:)` in `Sources/KajoGenerator/Templates.swift` write the Mac target's Debug-only settings (`ENABLE_DEBUG_DYLIB: NO`, `KAJO_LOWERING`) and the generated Swift's `#if DEBUG && os(macOS)`, `scripts/dist-frameworks.yml` has the targets `KajoAOT` and `KajoAppJit` and the scheme `KajoFrameworksMac`, `scripts/dist.sh` copies the lowering to `Prebuilt/lib/libkajo_lower.a` and names the product `KajoAppJit` in `Prebuilt/Package.swift`, `scripts/new-check.sh` has `jitlaunch` and the `debug-compiler` checks, `scripts/app-roundtrip.sh` reads `KAJO_ROUNDTRIP_JIT`, `Tests/KajoCompilerTests/AppJitTests.swift` holds the five tests (the margin `appJit.hot.compiles`), and `~/kajo-scratch/part-b/` also holds the agent's readings of the rule with their time (`rule-readings.txt`), step 1's trials (`step1/`), the rule's run (`run1/`: `block-F.txt`, `block-I.txt`, a directory of launch directories for each, `pre-F.txt`, `pre-I.txt`, `read.txt`, `run.log`), the scripts (`scripts/`: `block.sh`, `run.sh`, `read_rule.py`, `app-byhand.sh`, `before-after.sh`, `tsan-run.sh`, `write-fixture.sh` with `FixtureWriter.swift`), the checks by hand (`byhand/`), the scratch dmg's outputs (`dist/`), the first tier (`check/`) and the second (`check-2/`), the failed test's clause and counts (`thin/`), the main session's check (`verify/`: `rule.txt` with its time, the reader `rd.py` with `read-mine.txt`, `v45.sh` with `v45/summary.txt` and each launch's file) and the record (`record114/`: `114.md`, `record114.py` and the texts it reads). Since the brief of inlined sends, part 1 (2026-12-13, `docs/modules/inlined-sends.md`; nothing built) `~/kajo-scratch/inlining/v1/` holds the reader's prompt and its facts with a file and line for each (`facts-prompt.md`, `facts.md`, 133 facts read at ac5ac50), the brief as written (`brief.md`), and part 1a's build agent's prompt and the main session's verification rule with its time (`part1a/prompt.md`, `part1a/verify/rule.txt`, `part1a/verify/rule-time.txt`). Since inlined sends, part 1a (2026-12-14, `docs/decisions/115-inlined-sends-part-1a.md`, `docs/modules/inlined-sends.md` with "Part 1a as built" and "The main session's check of part 1a") `Sources/KajoVM/Native/NativeDeps.swift` holds the dependencies (`NativeDepCheck`, `declareNativeDeps`, `publicationDeps`, `recordNativeDeps`, `nativeDepDeaths`, `nativeDepForward`, `verifyNativeDeps`, `nativePollMustLeave`, and the seams `VM.declareNativeDependencies` and `VM.nativeDependents(of:)`), `NativeBoundList.deps` (a method's `NativeDeps`: oops and hashes) with `depsGone` and `dependents(of:)` and `NativeRequestQueue.depDeclarations` (`NativeDepDeclaration`) are in `Native/NativeUnits.swift`, `NativeUnitsShared.unbinds` (bumped in `unbindBound`; a row in `CoreWordRuleTests`) with `Worker.nativePoll` (`NativePollWord.unbindsSeen`, the worker's last field) is what a poll compares, `NativeUnbindCause` has `depDeath` and `depForward`, `nativeLeaveBit` (bit 62 of VT_POLL_JUMP's pc, the lowering's `LEAVE_BIT`) is `continue_cold`'s way out with no group, `storeHalfHookKind` (8) with `storeHalfHookAt` is the test's hook after a store's slow half, `NativeDepTestSwitches` behind `NativeTierConfig` (`VMConfig.nativeDepSwitches`) holds the four switches with their rows in `SwitchTableTests`, `Counter` ends with `byteChunks`, `nativeDepGroups`, `nativeDepUnboundDeath`, `nativeDepUnboundForward`, `nativeDepPublishDropped`, `nativePollsLeftAfterStop`, `nativePollsIgnoredUnbinding` and `nativeColdNoGroup` (the run line's fields of the same names; `VM.nativePollCounters`), `lower/record-offsets.txt` is the fixture of the records' offsets (the lowering's `MOD_*`, `GROUP_*` and `RESUME_*`, its test `the_records_offsets_are_the_fixtures`), `SavedImages.claim`, `deliver` and `take(token:)` in `Processes/SavedProcesses.swift` are the host's own save (the seam `ownSaveSeamForTests`), `ServerStats.linesRead` and `posted` in `Sources/KajoDev/Server.swift` with `targetStanding` in the tests are the no-reply line, the model has the configuration switch `dependency`, the configurations `depAndForward`, `depAndDie`, `depCompileAndForward` and `depCompileAndDie`, the four rules and the probe `witnessDepUnbind` (`docs/models/native-tier.md`, "Part 1a of inlined sends"), `Tests/KajoVMTests/Native/DependencyTests.swift`, `ColdNoGroupTests.swift` and `LoopHandOverTests.swift` hold the tests, and `~/kajo-scratch/inlining/v1/part1a/` holds the prompt, the tier clause with its time, step 0's runs (`step0/`), the model's (`model/`), the runs by hand (`runs/`, with the disassembly diffs `disasm-1` to `disasm-4`), the A/Bs (`ab-control`, `ab-head`, `ab-head-2`, `ab-jit-control`, `ab-jit-head`, `ab-pad`, `ab-worker`, `ab-bisect`), the scripts, the tier's `check/`, the main session's check (`verify/`: `rule.txt` with its time, `w.sh`, `w-log.txt`, `w2-model-check.txt`, `w4-suites.txt`, `w5-disasm/`, `w8-open.txt`) and the record (`record115/`: `115.md`, `record115.py` and the texts it reads). Since inlined sends, part 1b (2026-12-14, `docs/decisions/116-inlined-sends-part-1b.md`, `docs/modules/inlined-sends.md` with "Part 1b as built" and "The main session's check of part 1b") `jitGuesses` in `Sources/KajoVM/Native/NativeHot.swift` reads a worker's guesses (a method's first 16 plain send selectors against the worker's two lookup caches, at most four) and `jitAsk(_:_:_:guesses:count:)` takes a weak slot for each under `requestLock` (`NativeRequest.g0` to `g3`, `guessSlots`, `clearGuesses`, `deps` of `NativeReqDep`; `releaseRequest`; the seams `VM.jitAskForTest(_:guesses:)` and `VM.nativeInlined`); `compileBatch` in `Native/NativeCompile.swift` reads each guess's slot again at the facts' read, writes the callees into the facts (`nativeFactsText(inlines:)`, the lines `inline`, `ilits`, `iins`, `iend`; `nativeFactsVersion` 3), reads the lowering's `inline:` and `inline-no:` lines and gives each group the callees compiled into it as its dependencies (`publicationDeps(compiled:)`, `NativeBoundList.inlineSites`); `NativeJitConfig` has `inline`, `inlineFlags` and `inlineByDefault` (false) and `nativeLowerInline` is the lowering's flag's value; `nativeInlineOut` in `Native/NativeInterface.swift` is the interface's slot 15 (VT_INLINE_OUT; `NativeWrapperKind.inlineOut`, 9, the test hook's kind) and `nativeFormatVersion` is 5; `Worker.inlined` (`NativeInlineWords`: `ran`, `plain`; the worker's last field) is `W_NINLINE` and `W_NINLINE_PLAIN`; in `Native/NativeDeps.swift` `nativeRebindNote`, `nativeRebindWait`, `nativeRebindDefer` and `nativeRebindService` are the republication rule (`NativeBoundList.rebindAfter`, `NativePublisherOwn.rebindDeferred`, the counter `nativeRebindDeferred`, the switch `NativeDepTestSwitches.republishBeforeCodeEpoch` with its row in `SwitchTableTests`), `NativeBoundList.depIndex` with `recordDeps`, `cutDeps` and `dependentsByScan` the index, and `VM.measureDepWalks` its measurement; `Counter` ends with `nativeRebindDeferred` and the seven `nativeInlineOut...` causes, and the run line under `--jit` has `jitInline`, `jitInlineGuesses`, `jitInlineSites`, `jitInlineGroups`, `jitInlineNot`, `jitInlined`, `jitInlinePlain` and `jitInlineOutRead` to `jitInlineOutJump`, with `nativeRebindDeferred` beside the dependency fields; `Sources/KajoAOT/Jit.swift` reads `KAJO_JIT_INLINE`; in `lower/src/lib.rs` `LOWER_INLINE` (262144) with `LOWER_BROKEN_INLINE_NO_FRAME`, `_WRONG_PC`, `_NO_ROOM` and `_NO_COMPARE`, `inline_reason` with `INLINE_REFUSED_FLAGS`, `Plan.inline_at`, `F::inline_body`, `inline_return`, `inline_store` and `inline_out`, the shared `k_inline_out` (defined only with the flag) and `VT_INLINE_OUT` are the inlined send, and `FACTS_VERSION` is 3; the model has the configuration switch `wrapperGoesOnInline` and the rule `republishAfterCodeEpoch` (`docs/models/native-tier.md`, "Part 1b of inlined sends, step 0"); `ProtocolClient.setNoReplyContext` in `Sources/KajoDev/Client.swift` is the hook a wait that runs out asks for a line about its target's address, and `TargetStandings` in `Tests/KajoCompilerTests/DevelopmentAnswersTests.swift` what the tests register their targets with; `weekly_devices` in `scripts/weekly.sh` reads the device list; `Tests/KajoVMTests/Native/InlineTests.swift`, `RepublishTests.swift` and `DepIndexMeasureTests.swift` hold the tests, `Tests/KajoVMTests/Workers/RandomPrograms.swift` the two inlining suites with tallies of their own (`NativeTest.jitInline`), and `SeededVariant` has `republishBeforeCodeEpoch`; and `~/kajo-scratch/inlining/v1/part1b/` holds the prompt and the brief's revision, the default's rule's runs with the agent's driver and reader (`rule/`: `run.py`, `read.py`, `run1.txt`, `run2.txt`, `read.txt`, `g.kasm`; the kept binaries in `build/rule-H` and `build/rule-S`), step 0's runs (`step0/`), the model's (`model/`), the runs by hand (`runs/`, with `aot/` the object comparison), the disassembly diffs and the three sites (`disasm/`), the A/Bs (`ab-control`, `ab-head`, `ab-jit-control`, `ab-jit-head`), the failed test's clause and counts (`thin/`), the first tier as it stopped (`check/`) and the second (`check-2/`), the owner's answer as noted (`answer-note-115.md`), the main session's check (`verify/`: `rule.txt` with its time, `x2-model-check.txt`, `x6-suites.txt`, the reader `rd.py` with `x8-read-mine-run2.txt` and `x8-mine-K.txt`, `x7/` the disassembly diff) and the record (`record116/`: `116.md`, `record116.py` and the texts it reads). Since inlined sends, part 2 (2026-12-15, `docs/decisions/117-inlined-sends-part-2.md`, `docs/modules/inlined-sends.md` with "Part 2 as built" and "The main session's check of part 2") in `lower/src/lib.rs` `LOWER_SPECIAL_FORMS` (1 << 23) with `form_size`, `form_divmod` and `form_at_put` are the inline forms and `LOWER_SPECIAL_SENDS` (1 << 24) with `special_kind`, `special_slow`, `special_send` and `send_sel` the special send made as a send (a special opcode is an inline site in `Plan::new`), the broken variants are `LOWER_BROKEN_FORM_NO_BOUNDS`, `_NO_READONLY`, `_NO_CHECK` and `_TRUNC_DIV` (1 << 25 to 28) and `LOWER_BROKEN_SEND_WRONG_SELECTOR`, `_WRONG_ARGC` and `_NUMBER` (1 << 29 to 31), and `FACTS_VERSION` is 4 (`CLS_BYTEARRAY`, `CLS_FLOAT`, `CLS_LARGEPOSITIVEINTEGER`, `CLS_LARGENEGATIVEINTEGER`, `HDR_LONG_BYTES_FROM`, `SPECIAL_SEL_0` to `_22` and the four counter words); `Worker.special` (`NativeSpecialWords`: `size`, `divMod`, `atPut`, `sends`; the worker's last field) is `W_NFORM_SIZE`, `W_NFORM_DIVMOD`, `W_NFORM_ATPUT` and `W_NSPECIAL_SENDS`, and `nativeFormatVersion` is 6; `NativeJitConfig` has `specialForms`, `specialSends`, `tally`, `specialFormsByDefault` (true) and `specialSendsByDefault` (false), and `Sources/KajoAOT/Jit.swift` reads `KAJO_JIT_SPECIAL_FORMS`, `KAJO_JIT_SPECIAL_SENDS` and `KAJO_JIT_TALLY`; `jitGuesses` in `Sources/KajoVM/Native/NativeHot.swift` also collects a method's special selectors when inlining and the special sends are on; `NativeSlowTally` there (behind `NativeJitWorker.slow`; `nativeSlowCount`, `nativeSpecialReport`, `nativeSlowReport`, `VM.nativeSpecialWords`, `VM.nativeSlowSpecialCalls`) is the count of calls into the VM, bumped by the counted wrappers `nativeSpecialCounted`, `nativeExecCounted`, `nativeSendSlowCounted` and `nativePrimitiveCounted` in `Native/NativeInterface.swift`, which `makeNativeInterface(primitiveNoSave:tally:)` puts in the interface's slots only when the tally is on; the run line under `--jit` has `jitFormSize`, `jitFormDivMod`, `jitFormAtPut`, `jitSpecialSendsMade`, `jitSpecialForms` and `jitSpecialSends`, and with the tally `jitSlowSpecial`, `jitSlowExec` and `jitSlowPrim` (entries `name:calls/goOn/fn/nil`); `Sources/kajo/Compile.swift` prints the memory line under `KAJO_MEMORY_LINE=1`; `Tests/KajoCompilerTests/MainThreadSuites.swift` holds the serialized parent suite `MainThreadSuites` and `MainThreadHoldTests`; `Tests/KajoVMTests/Native/SpecialFormsTests.swift` and `SpecialSendsTests.swift` hold the tests, `Tests/KajoVMTests/Workers/RandomPrograms.swift` the special-sends suite with a tally of its own; `gl_check_jitdefault` in `scripts/gates-lib.sh` asks for the forms; and `~/kajo-scratch/inlining/v2/` holds the reader's facts (`facts.md`), the default's rule with its time and hash (`rule.txt`), and under `part2/` the prompt, step 0's tables, seam diff and memory lines (`step0/`), step 1's and step 2's runs and tables (`step1/`, `step2/`), the rule's three runs with the agent's launcher, reader and kept binaries (`rule/`: `run.py`, `read.py`, `run1.txt` to `run3.txt`, `read.txt` to `read3.txt`, `H/`, `S/`), the disassembly diffs (`disasm/`), the runs by hand (`gates/`, `runs/` with the `kajo aot` comparison), the A/Bs (`ab-control/`, `ab-head/`), the tier's `check/`, the main session's check (`verify/`: `rule.txt` with its time, `notes.md`, the reader `rd.py` with `read-mine-run1.txt` to `read-mine-run3.txt`, `y8.py` with `y8.txt` and `y8-read.txt`, `y6-suites.txt`, `y6-nobounds.txt`, `y6-argc.txt`, `y7/out/` the disassembly diff, `c1-look.txt` the look at `st-sends`) and the record (`record117/`: `117.md`, `record117.py` and the texts it reads), with the owner's words on naming as noted (`~/kajo-scratch/naming/owner-note.md`). Since the brief of part 2b (2026-12-15, `docs/modules/inlined-sends.md`, "Part 2b: the special send's block"; nothing built) `~/kajo-scratch/inlining/v2/part2b/` holds the main session's look (`look/`: `c1.txt` and `c10.txt` the launches, `sends10/` the ten-times fixture, `line-off.txt` and `line-FS.txt` the run lines, `look-cold.diff` the scratch patch of the lowering, never committed), the defaults' rule with its time and hash (`rule.txt`), the brief as written and its record script (`brief.md`, `record/brief.py` and the texts it reads), the build agent's prompt (`prompt.md`) and the main session's verification rule with its time (`verify/rule.txt`). Since inlined sends, part 2b (2026-12-15, `docs/decisions/118-inlined-sends-part-2b.md`, `docs/modules/inlined-sends.md` with "Part 2b as built" and "The main session's check of part 2b") in `lower/src/lib.rs` `k_special_send` (`Shared.special_send`, defined only with `LOWER_SPECIAL_SENDS`) is the shared function a special site with no inlined callee tail-calls with three words (the packed word `k_special` takes, the continuation, and the selector's oop | resume << 32 | kind << 56), `send_helper` is the body it shares with `k_send`, `F::special_slow` keeps the send in the method only at a site with an inlined callee, and the tests' seam `SHARED_IR` holds each shared function's IR for the unit test `a_special_site_is_one_tail_call_of_the_shared_send`; `NativeJitConfig.specialSendsByDefault` and `inlineByDefault` are true; `gl_check_jitdefault` in `scripts/gates-lib.sh` counts each summary by its `native: ` line and asks both for the forms, the special sends and inlining on and working; `lines` in `scripts/shell-report.py` makes no row of a piece with no field; `Tests/KajoVMTests/Native/SpecialPathsTests.swift` (six tests: the `at:put:` form into an Array held RELOCATING, a Process stepped before a special send, a callee replaced while a worker is held inside VT_SPECIAL, each with its broken variant) and `SpecialSendHelperTests.swift` (the shared function's four ways out by counters) hold the tests, `formsRuntime` names the special sends off, and `MainThreadHold.reached` is marked by two tests of `DevelopmentAnswersTests` for the forcing by hand; and `~/kajo-scratch/inlining/v2/part2b/` also holds step 0's runs (`step0/`), step 1's dumped facts, disassemblies, the path walker and its traces (`step1/`: `dump.diff` never committed, `trace.py`, `trace/`, `finding.txt`), step 2's bar row, cost reading, site counts and the function's disassembly (`step2/`), the rule's block with the agent's launcher, reader and kept binaries (`rule/`: `run.py`, `read.py`, `ref.txt`, `run1.txt`, `read.txt`, `H/`, `S/`), the default commit's runs (`step3/`), the disassembly diff (`disasm/`), the runs by hand (`gates/`, `runs/`), the A/Bs (`ab-control/`, `ab-head/`), the tier's `check/`, the main session's check (`verify/`: `rule.txt` with its time, `w.sh` with `w-log.txt`, `z6/out/` the disassembly diff, `z5-suites.txt`, the reader `rd2b.py` with `read-mine.txt`, the launcher `z.py` with `z.txt`) and the record (`record118/`: `118.md`, `record118.py` and the texts it reads). Since the brief of part 3 (2026-12-15, `docs/modules/inlined-sends.md`, "Part 3: the VM's calls from compiled code"; nothing built) `~/kajo-scratch/inlining/v3/` holds the reader's prompt and its facts with a file and line for each (`facts-prompt.md`, `facts.md`, read at e0cf756), the main session's count of the calls into the VM under the new default on both test rows (`look/`: `k-tally.err`, `t-tally.err`), the defaults' rule with its time and hash (`rule.txt`), the brief as written and its record script (`brief.md`, `record/brief.py` and the texts it reads), the build agent's prompt (`prompt.md`) and the main session's verification rule with its time (`verify/rule.txt`). Since inlined sends, part 3 (2026-12-15, `docs/decisions/119-inlined-sends-part-3.md`, `docs/modules/inlined-sends.md` with "Part 3 as built" and "The main session's check of part 3") in `lower/src/lib.rs` `LOWER_PRIM_FORMS` (1 << 33) with `F::has_prim_form`, `prim_index` and `prim_form` is a primitive method's own form in its activation (called from `define_activation`, with `k_prim` as its slow body), `LOWER_EXEC_FORMS` (1 << 34) the `class_of` form in `instruction` (the class index by `classof`, the table through `W_OM_SHARED`, `SHARED_GC` and `GC_CLASS_TABLE`) and the hot pc after `push_closure` and `push_new_array` in `plan_sets`, the broken variants are `LOWER_BROKEN_FORM_PLAIN_STORE` (1 << 32) and `LOWER_BROKEN_PRIM_NO_BOUNDS`, `_NO_LONG` and `_NO_BARRIER` (1 << 35 to 37), and `FACTS_VERSION` is 6 (`CLS_STRING`, `CLS_SYMBOL`, `CHAR_TAG`, the seven `W_NPRIM_*`, `W_NEXEC_CLASSOF` and the class table's three constants); `Worker.part3` (`NativePart3Words`: a word a form and `classOf`; the worker's last field) holds the counters, `RawArray.storageOffset` is the class table's storage pointer's place, and `nativeFormatVersion` is 8; `NativeJitConfig` has `primForms`, `execForms` and `blocksWithMethod` with `primFormsByDefault` and `execFormsByDefault` (true) and `blocksWithMethodByDefault` (false), `Sources/KajoAOT/Jit.swift` reads `KAJO_JIT_PRIM_FORMS`, `KAJO_JIT_EXEC_FORMS` and `KAJO_JIT_BLOCKS`, `compileBatch` in `Sources/KajoVM/Native/NativeCompile.swift` adds a method's block methods to its batch (each with a slot by `takeRequestSlot`; the counter `blocksAdded`; the broken variant `NativeCompileTestSwitches.jitBlocksAddedRaw` with its row in `SwitchTableTests`); `nativePart3Report` in `Native/NativeHot.swift` writes the run line's `jitPrimForms`, `jitExecForms`, `jitExecClassOf`, `jitPrimAnswers` and a field a form (`jitPrimByteAt` to `jitPrimScalarSize`), `nativeInlineReport` `jitBlocks` and `jitBlocksAdded`, and `VM.nativePart3Words`, `nativeSlowPrimCalls` and `nativeSlowExecCalls` are the tests' readings; the model has the configuration `blockAddedAndForward` (the switch `blockAdded`, the rule `addedHasSlot`; `docs/models/native-tier.md`, "Part 3 of inlined sends, step 4"); `gl_xcode`, `gl_xcode_gate`, `gl_xcode_start` and `gl_xcode_change` in `scripts/gates-lib.sh` write a run's and a gate's Xcode into `gates.log`; `Tests/KajoVMTests/Native/PrimFormsTests.swift` (`primFormsRound`, `slotAtDuringMarking`, `slotAtDuringRelocating`), `ExecFormsTests.swift` and `BlocksWithMethodTests.swift` hold the tests, `LoweringTests.swift` the store table of the compile thread's shapes, `DependencyTests.swift` the forcing test for a dependency that dies in an allocation's collection, and `Tests/KajoVMTests/Workers/RandomPrograms.swift` the part 3 suite; and `~/kajo-scratch/inlining/v3/` also holds step 0's runs and the patch not built (`step0/`, `step0/item4/split.diff`), step 1's micro kernels, binary of the start's code and prices (`step1/`: `src/`, `micro-1.txt`, `value-1.txt`, `price.py`, `price-1.txt`), each step's tests, rows and tallies (`step2/`, `step3/`, `step4/`, with `step2/noctr.diff` never committed), the rule's two blocks with the agent's launcher, reader and kept binaries (`rule/`: `run.py`, `read.py`, `ref.txt`, `run1.txt`, `read.txt`, `run2.txt`, `read2.txt`, `H/`, `H-883311d/`, `S/`, the images), the disassembly diffs (`disasm/final/`, `disasm/final2/`), the runs by hand (`gates/`, `runs/` with the `kajo aot` comparison `runs/aot/`), the A/Bs (`ab-control/`, `ab-head/`), the tier's `check/`, the main session's check (`verify/`: `rule.txt` with its time, `w3.sh` with `w3-log.txt`, `v5-model-check.txt`, `v7-suites.txt`, `v7-broken-slotat.txt`, `z8/out/` the disassembly diff, the reader `rd3.py` with `read-mine-run1.txt` and `read-mine-run2.txt`, the launcher `z3.py` with `z3.txt`) and the record (`record119/`: `119.md`, `record119.py` and the texts it reads). Since the brief of part 4 (2026-12-15, `docs/modules/inlined-sends.md`, "Part 4: allocation in compiled code"; nothing built) `~/kajo-scratch/inlining/v4/` holds the reader's prompt and its facts with a file and line for each (`facts-prompt.md`, `facts.md`, read at c2d79ed), the defaults' rule with its time and hash (`rule.txt`), the brief as written and its record script (`brief.md`, `record/brief.py` and the texts it reads), the build agent's prompt (`prompt.md`) and the main session's verification rule with its time (`verify/rule.txt`). Since inlined sends, part 4 (2026-12-16, `docs/decisions/120-inlined-sends-part-4.md`, `docs/modules/inlined-sends.md` with "Part 4 as built" and "The main session's check of part 4") in `lower/src/lib.rs` `F::alloc_young` is the VM's young allocation (`placeYoungIfRoom`, `placeYoung`, `initializeObject`) restated for compiled code with `F::young_ok` as the insertion barrier's test of a value, `LOWER_ALLOC_FORMS` (1 << 38) with `F::form_closure` makes the closure of a block that needs no home (the block method read from the frame's method's literals and its `needsHome` tested at every closure), `LOWER_ALLOC_PRIMS` (1 << 39) with `F::alloc_prim` answers primitives 4 and 3 of fixed and variable pointer classes in their activation, the broken variants are `LOWER_BROKEN_ALLOC_NO_NEXT`, `_NO_BACKREF`, `_NO_END`, `_NO_FASTLIMIT`, `_NO_YOUNG_MARK`, `_STATE_FIRST` and `_NO_VALUE_TEST` (1 << 40 to 46), the store purposes `STORE_NURSERY`, `STORE_FRESH_BODY`, `STORE_FRESH_HEADER` and `STORE_FRESH_STATE` (4000 to 7000, rows 4 to 7 of the store table, their order read by `scripts/store-check.awk`), and `FACTS_VERSION` is 7 (the line `bhome`, the nursery's, the stash's and the class formats' constants); `Worker.part4` (`NativePart4Words`: closures, `basicNew`, `basicNewSize`; the worker's last field) holds the counters, `RawArray.countOffset` and `BackRef.wordsShift` are new constants and `nativeFormatVersion` is 9; `NativeJitConfig` has `allocForms` and `allocPrims` with `allocFormsByDefault` and `allocPrimsByDefault` (true) and `Sources/KajoAOT/Jit.swift` reads `KAJO_JIT_ALLOC_FORMS` and `KAJO_JIT_ALLOC_PRIMS`; `NativeSlowTally.alloc` with `nativeAllocSplitExec` and `nativeAllocSplitPrim` in `Native/NativeInterface.swift` is the tally's split of the allocations the VM is asked for (the run line's `jitSlowAlloc`); the run line has `jitAllocForms`, `jitAllocPrims`, `jitAllocClosures`, `jitAllocBasicNew` and `jitAllocBasicNewSize`; `VM.youngAllocWords(worker:)`, `setYoungAllocForTest` and `nativeSlowWord` are the tests' seams; `Tests/KajoVMTests/Native/AllocFormsTests.swift` and `Part4LeftoverTests.swift` hold the tests and `Tests/KajoVMTests/Workers/RandomPrograms.swift` the part 4 suite; and `~/kajo-scratch/inlining/v4/` also holds step 0's runs (`step0/`), step 1's micro kernels, binary of the start's code, tallies and prices (`step1/`), the later steps' rows (`step4/`), the rule's three blocks with the agent's launcher, reader and kept binaries (`rule/`: `run.py`, `read.py`, `run1.txt` to `run3.txt`, `read.txt`, `read2.txt`, `read3.txt`, `read2-pooled.txt`, `H/`, `H-ea52a3f/`, `S/`, the images), the disassembly diffs and the shapes (`disasm/`), the runs by hand (`gates/`, `runs/` with the `kajo aot` comparison `runs/aot/`), the A/Bs (`ab-control/`, `ab-head-2/`), the four tier runs (`check-1-stopped/`, `check-2-interrupted/`, `check/` the one with the warning, `check-2/` the one that counts), the main session's check (`verify/`: `rule.txt` with its time, `reading-notes.md`, `w4.sh` with `w4-log.txt`, `v5-model-check.txt`, `v7-suites.txt`, `v7-old-form.txt`, `v7-kernel-hot.txt` and `v7-kernel-all.txt`, `z8/out/` the disassembly diff, the readers `rd4.py` and `pool4.py` with their readings, the launcher `z4.py` with `z4.txt`) and the record (`record120/`: `120.md`, `record120.py` and the texts it reads). Since the brief of calling C, part 1 (2026-12-16, `docs/modules/ffi-call.md`, `docs/adr/0017-calling-c.md`; nothing built) `~/kajo-scratch/ffi/part2/` holds the reader's prompt and its facts with a file and line for each (`facts-prompt.md`, `facts.md`, read at 800db11), and `~/kajo-scratch/ffi/call/` the rule of the confirming block (`rule-blocks.txt`), the main session's verification rule (`verify/rule.txt`), both hashes with their time (`rules-hash.txt`) and the build agent's prompt (`prompt.md`). Since calling C, part 1 (2026-12-16, `docs/decisions/121-calling-c-part-1.md`, `docs/modules/ffi-call.md` with "As built", "The follow-up" and "The main session's check") `Sources/CFFI/` is libffi 3.8.3's sources with the made headers (`made/apple`, `made/linux`) and `kajo_ffi.c`, `Sources/KajoForeign/Engine.swift` is `KajoForeign.engine`, the `ForeignEngine` a host hands the VM through `Headless.Options.foreign` (a `ForeignConfig`: `engine`, `libraries`, `stamp`, `switches`), `Sources/KajoVM/Foreign/` holds `ForeignCall.swift` (`ForeignState` in `VMLife` with its table, `foreignResolve`, `foreignCall`, `foreignCallByMethod`, `foreignCallMade`, `foreignAnswer`; primitives 173 the call, 174 the resolution, 175 why not, 176 the call by the method, 177 the take of a stamp), `ForeignEngine.swift` and `ForeignTypes.swift` (`ForeignType`), `ForeignTestSwitches` the broken variants `answerFails`, `answerFailsSoftly`, `keyNotRooted` and `heapPointerPassed` with their rows in `SwitchTableTests`; `NativeLoading.librarySymbol` opens a library and finds a function; `Compiler.foreignForm` in `Sources/KajoCompiler/Compiler.swift` and `Compiler>>foreignForm:` in the kernel are the rule of a binding's form and make the literal `cfunction:types:`; `kernel/Foreign/` holds the C types' classes, `Foreign`, `ForeignError`, `ExternalAddress`, `ExternalBytes` and `LibC`, `Context>>foreignCall:` the body of a binding; `TypeTable>>foreign:node:side:` in `types/` reads a binding's C types; `Sources/kajo/Foreign.swift` reads `--foreign on|off`, the run line counts `foreignCalls` and `foreignRefused`; `VM.waitUntilOnlyFinalizationWaits` and `onlyFinalizationWaits` in `Workers/VM.swift` with `SchedulerState.doneGeneration` end a run; `NativeJitConfig.blocksWithMethodByDefault` is true; `Tests/ForeignTestFunctions/` holds the tests' C functions; and `~/kajo-scratch/ffi/call/` also holds the agent's work (`blocks/` the confirming block with its reader, `part1/` to `part7/`, `runs/`, `disasm/`, `gates/`, `ab-control/`, `page/`), the follow-up's prompt, runs and `before-7b8c6f4.txt` (`followup/`), the tiers (`check/` to `check-5/`), the main session's check (`verify/`: the two rules, `page/`, `fin/`, `VerifyForeignRaceTests.swift` with `race.txt`, the kernel's tests, and `followup/` with `run.sh`, `take/`, `live/` and `disasm/`) and the record (`record121/`: `121.md`, `record121.py` and the texts it reads), and `~/kajo-scratch/ffi/buffers/` the next part's facts prompt and facts. Since the brief of calling C, part 2 (2026-12-16, `docs/modules/ffi-buffers.md`; nothing built) it also holds the brief as written (`brief.md`), the build agent's prompt (`prompt.md`), the main session's verification rule (`verify/rule.txt`) and the three files' hashes with their time (`hash.txt`). Since calling C, part 2 (2026-12-17, `docs/decisions/122-calling-c-part-2.md`, `docs/modules/ffi-buffers.md` with "As built" and "The main session's check") in `Sources/KajoVM/Foreign/ForeignCall.swift` `foreignDirect` passes a run where it lies, `foreignCopyIn`, `foreignCopyBack` and `ForeignArena` (1024 bytes of the call's stack) are the small copy, `foreignLengths` and `foreignLengthRefusal` the declared lengths (checked on the arguments as made ready), `foreignCopyChecked` and `foreignCheckAfter` the checking mode (`ForeignConfig.checking` and `report`), `foreignMemory`, `ForeignState.beginUses` and `endUses` the uses of an `ExternalBytes` (primitive 178 counts them), `ForeignEntry` is an object that `Worker.foreignCache` (the worker's last field, a `ForeignCacheLine`) names and `ForeignState.generation` makes stale; the switches are `directForAny`, `usesNotCounted`, `cacheIgnoresGeneration` and `lengthsNotChecked`; both compilers read `<length: #n of: #buf>` (`foreignForm`) and keep `cfunction:lengths:`; `ExternalAddress` has the third slot `memory`; `Context>>runExit:`, `runExitTerminating:` and `leaveExit`, `Process>>terminateUnwinding` and `unwindToEnd`, `Unwinding class>>noteWaiting:for:` and `leftMarker` and `Mutex>>isHandedOver` are the exits (an unwind frame's temp 2 is nil, true, `#terminate` or false, temp 3 the left marker); in `Sources/KajoCompiler/Compiler.swift` each kind of node and each inlined shape has a function of its own (`genIfNil` and the rest); `kt_cell_limit` and `kt_cell_past` in `Tests/ForeignTestFunctions/` count a length past a limit; and `~/kajo-scratch/ffi/buffers/` also holds the agent's work (`part0/` to `part7/`, `disasm/`, `gates/`, `ab-control/`, `thin/`, `thin2/`, `fuzz-crash/`, `linux-abort/`), the tiers (`check/` to `check-4/` the agent's, `check-5-stopped/`, `check-5/` and `check-6/`, the failed gates again, the main session's), the main session's check (`verify/`: `rule.txt`, `run.sh`, the programs `cell/`, `exits/`, `nested/`, `chaos/`, `copies/`, `shared/`, `rebind/`, `odd/` with their outputs, `bench.txt`, `disasm/out/`, `nested-before.txt`, `notes-before.txt`, `testfix.sh` with `testfix/` the resized tests and the exits without the left mark) and the record (`record122/`: `122.md`, `record122.py` and the texts it reads), `~/kajo-scratch/ffi/leave-vm/` the next part's facts prompt, facts, brief, prompt, verification rule and the hashes with their time, and `~/kajo-scratch/structured-concurrency/` the owner's words, the proposal as written and the throwaway try (`try/`). Since calling C, part 3 (2026-12-19, `docs/decisions/123-calling-c-part-3.md`, `docs/modules/ffi-leave-vm.md` with "As built", "The follow-up" and "The main session's check") `awayBegin` and `awayEnd` in `Sources/KajoVM/Workers/Safepoint.swift` are a C call's way out of the VM and its door back (`AwayRules`, `awayCallsNow`, `AwayCall` in `Workers/VMState.swift`, and the stop verifier's check that no worker came back from C while a stop worked), `Sources/KajoVM/Workers/Spares.swift` holds the run slots and the watcher (`RunSlots` with `RunSlotsLocked`, `runSlotTake`, `runSlotRelease`, `runSlotFree`, `overCap`, `watcherLoop`, `watcherWantLocked`, `wakeWatcherLocked`, `wakeWatcherIfWantedLocked`, `startRunnerThread`; workers reach them through `Worker.runs`), `pushExternal` in `Processes/External.swift` wakes the watcher when no worker is idle, `youngAwayLocked` in `YoungCollection/Rounds.swift` is the proxy's part for a worker in C, `hold`, `unhold` and `heldBodies` with `foreignHeldRefusal` in `Foreign/ForeignCall.swift` (primitive 180) are what C holds, primitive 179 names the C function a Process is in (`Process>>awaitUnwinding` and `terminateReporting`, `Unwinding class>>inC:function:after:`), `VM.shutdown(awayBoundNs:)` with `WorkerShared.exited` and `VM.kept` and `ShellCloseReport.destroyed` with its calls left in C are the ending, `ForeignConfig.spareWorkers` and `VMConfig.workerSlots` the spares' count, `ForeignTestSwitches` in `Foreign/ForeignEngine.swift` has the away switches (`awayStillCounted`, `awayNoDoor`, `awayNoZero`, `awayNoFlush`, `awayKeepsEpoch`, `awayNotScanned`, `heldNotRefused`, `rootOnlyBuffers`, the hooks `afterAway` and `beforeDoor`) and the follow-up's (`watcherNoRecheck`, `signalsNotWatched`, `watcherTimedWhenExhausted`, `shutdownJoinsUntimed`, the seam `watcherBeforeSleep`), each with its row in `SwitchTableTests`, the young-collection model has the configurations `away` and `awayAcrossStops` and seven switches (`models/Tests/YoungCollectionModelTests/AwayCallTests.swift`), `Tests/KajoCompilerTests/ForeignAway*.swift` and `Tests/KajoVMTests/Workers/RandomForeignPrograms.swift` hold the tests, and `~/kajo-scratch/ffi/leave-vm/` also holds the agent's work (`part1/` to `part6/`, `runs/`, `disasm/`, `gates/`, `ab-control/`, `thin/`, `followup/` with the seam diffs and the runs before and after each fix), the tiers (`check/` the part's, `check-2/` to `check-4/` the follow-up's three that failed, `check-5/` the one that counts), the main session's check (`verify/`: `rule.txt`, `run.sh`, `lib/`, the programs `pipe`, `sleepers`, `churn`, `holds-*`, `delay`, `idle`, `onecall`, `left`, `term` and `price` with their outputs in `out/`, `notes-first-pass.md`, `models-second/` the model with rules of its own choice off, `disasm-second/` its disassembly diff, `start-tree/` the start's clone) and the record (`record123/`: `123.md`, `record123.py` and the texts it reads). Since the brief of calling C, part 4a (2026-12-19, `docs/modules/ffi-call-price.md`; nothing built) `~/kajo-scratch/ffi/price/` holds the rule that decides (`rule.txt`), the main session's verification rule (`verify/rule.txt`), the build agent's prompt (`prompt.md`) and the three files' hashes with their time (`hash.txt`). Since calling C, part 4a (2026-12-19, `docs/decisions/124-calling-c-part-4a.md`, `docs/modules/ffi-call-price.md` with "As built" and "The main session's check") `AwayWord` in `Sources/KajoVM/Workers/VMState.swift` names the states of `WorkerShared.away` (a `VMWord`: the call's number times four, plus inside, away or back), `WorkerShared.callEntry`, `callRecord` and `stopEpoch` are the call's record and the last stop's epoch for the fast door, `FastStopRules` in `SafepointState.fastRules` (its last field) the stopper's and the opener's broken variants and seam; in `Workers/Safepoint.swift` `awayBegin` and `awayEnd` are inlined into the call, `awayAfterFlag` and `awayDoor` their slow parts under the mutex, `awayRunner` the run slot's count and the watcher's loads, `awayBeginLocked` and `awayEndLocked` part 3's code whole, `awayCallFast` a reading of one worker's call with no mutex (`awayCallsNow` lists both kinds), `AwayFast` with `awayFastLocked` and `awayFastCameBack` the stopper's count and the stop verifier's check; `runRound` in `YoungCollection/Rounds.swift` adds its count before it reads the workers' words; `ForeignTestSwitches` in `Foreign/ForeignEngine.swift` has `fastWayByDefault`, `awayMutexWay`, `fastNoLoadAfterAway`, `fastNoLoadAfterBack`, `fastStopperLoadsFirst`, `fastBackReadAsAway`, `recordNoSecondLook` and `awaySeam` (`ForeignAwaySeam`, `AwaySeamPoint`), each with its row in `SwitchTableTests`; the counters are `foreignAwaySlow` and `foreignDoorSlow`; the young-collection model has `fastAway` with eleven more switches, the configurations `awayBesideStops`, `awayRecord` and `fast()` and claim 10 (`models/Tests/YoungCollectionModelTests/FastAwayTests.swift`); `Tests/KajoCompilerTests/ForeignFastWayTests.swift` holds the tests and `SeededVariant` four more cases; and `~/kajo-scratch/ffi/price/` also holds the agent's work (`step0/` to `step6/`, `patches/` with the cheating builds' diffs and the pad, `runs/`, `disasm/`, `gates/`, `ab-control/`), the tier's `check/`, the main session's check (`verify/`: `models-mine/` the model with runs of its own choice, `run2.sh` which runs a program both ways, the programs `zero8/` and `par8/`, `builds.sh` with `start-tree/` and `par-tree/` the scratch clones, `disasm/`, and `out/` with every output, `par-nocount.diff` and `price-mine.txt`) and the record (`record124/`: `124.md`, `record124.py` and the texts it reads). Since the brief of calling C, part 4b (2026-12-19, `docs/modules/ffi-parallel-calls.md`; nothing built) `~/kajo-scratch/ffi/parallel/` holds the rule that decides (`rule.txt`), the main session's verification rule (`verify/rule.txt`), the build agent's prompt (`prompt.md`), the three files' hashes with their time (`hash.txt`) and the brief's record script (`record/brief.py`). Since calling C, part 4b (2026-12-19, `docs/decisions/125-calling-c-part-4b.md`, `docs/modules/ffi-parallel-calls.md` with "As built" and "The main session's check") `Worker.foreign` (the worker's last field) is the VM's `ForeignState` unretained, written in `VM.init` for every worker slot, its lifetime written where it is declared; `WorkerShared.foreignCalls` is a worker's own count of its calls, which `VM.counters` adds to `foreignCalls` (a row in `CoreWordRuleTests`); `ForeignEntry` has the plain fields `argc`, `kinds` (its own memory, freed by its deinit), `hasLengths` and `result`, and `ForeignState` the `let`s `mayCall` and `engineCall`; in `Sources/KajoVM/Foreign/ForeignCall.swift` `foreignPrimitive` takes primitive 173 through the unretained state and sends the rest to `foreignPrimitiveRare`, `foreignCall` uses a line's entry guaranteed and `foreignCallLookingUp` fills a line that missed, and `foreignLengthsRefused`, `foreignBeginUses`, `foreignEndUses` and `foreignHold` are the rare paths out of line; `watcherLoop` in `Workers/Spares.swift` counts no call twice at a look taken while a stop is requested and waits 5 ms there (`RunSlots.actsInStop`, `ForeignTestSwitches.watcherActsInStop` with its row in `SwitchTableTests`; the counters `watcherTwice`, `watcherTwiceInStop`, `watcherActs`, `watcherLooksInStop`); `Workers/Safepoint.swift`, `YoungCollection/Rounds.swift` and the away words of `Workers/VMState.swift` are part 3's again (the last code with both ways is f0433ca); `models/Sources/RunSlotsModel/` with `docs/models/run-slots.md` is the model of the run slots' count and the watcher's wakes; `Tests/KajoCompilerTests/ForeignParallelTests.swift` holds the tests (`parallelCallersExpression`); and `~/kajo-scratch/ffi/parallel/` also holds the agent's work (`step0/` to `step7/`, `patches/` with `cheat.py` and each arm's diff on ad600f3, `progs/`, `runs/`, `disasm/`, `gates/`, `ab-control/`), the tier's `check/`, the main session's check (`verify/`: `builds.sh` with `both-tree/` the clone at f0433ca, `rows.sh`, `ttsp.sh` with `ttsp-loop/` the control with no call, `run.sh`, `rebind8/` the new program, `disasm/`, and `out/` with `rows.txt`, `ttsp.txt`, `price-mine.txt`, `progs-1.txt`, `progs-both.txt` and `disasm.txt`) and the record (`record125/`: `125.md`, `record125.py` and the texts it reads). Since the brief of calling C, part 4b's follow-up (2026-12-19, `docs/modules/ffi-parallel-calls.md`, "The follow-up: the lock-free way back, as the default"; nothing built) `~/kajo-scratch/ffi/parallel/followup/` holds the brief as written (`brief.md`), the rule that decides (`rule.txt`), the main session's verification rule (`verify/rule.txt`), the build agent's prompt (`prompt.md`), the four files' hashes with their time (`hash.txt`) and this note's script (`record/brief.py`). Since calling C, part 4b's follow-up (2026-12-20, `docs/decisions/126-calling-c-part-4b-follow-up.md`, `docs/modules/ffi-parallel-calls.md` with "The follow-up as built" and "The main session's check of the follow-up") `Workers/Safepoint.swift`, `YoungCollection/Rounds.swift`, `Workers/VMState.swift`, `Workers/VM.swift` and `Processes/Scheduling.swift` are f0433ca's again (the sentence before the last one is of code that was out of the tree for a day): `awayBegin` and `awayEnd` with their slow parts `awayAfterFlag` and `awayDoor`, `awayBeginLocked` and `awayEndLocked` the mutex way, `AwayWord`, `FastStopRules` and the stopper's count `AwayFast`, as decision 124's note names them; `runnersAway` in `Workers/Spares.swift` is the run slots' count read with every runner's own word (the lock-free way's runner counts nowhere; `RunSlots.countOnly` and `ForeignTestSwitches.awayCountOnly` its broken variant, with its row in `SwitchTableTests`), read by `runSlotTake`, `runSlotFree`, `overCap`, `watcherState` and `makeReadyLocked`; `ForeignTestSwitches.fastWayByDefault` in `Foreign/ForeignEngine.swift` is true; `Tests/KajoCompilerTests/ForeignFastWayTests.swift` is back and `ForeignParallelTests` has `workMadeReadyBesideAHeldFastCallGetsARunner`; and `~/kajo-scratch/ffi/parallel/followup/` also holds the agent's work (`part0/` the restore's diff against f0433ca, the suites both ways and the seeded search, `part2/` the watcher's counters, `part3/run1/` the rule's block with a `-read.txt` for each row, `patches/` with the restore's two diffs, the pads and the row scripts, `progs/` with `dstop` and `killstorm`, `runs/`, `disasm/`, `gates/`, `ab-control/`, `thin/` the two failed tests' clauses, counts and forcing diffs), the tier's `check/`, the main session's check (`verify/`: `builds.sh` with `start-tree/` the clone at d3144c5, `rows.sh`, `price.sh`, `ttsp.sh`, `run.sh`, `cstorm/` the new program, `models-mine/` the run slots' model with three configurations of its own, `disasm/start/` and `disasm/f0433ca/`, and `out/` with `rows.txt`, `price-mine.txt`, `ttsp.txt`, `progs-1.txt`, `cstorm-1.txt`, `y3-model-check.txt`, `y3-mine.txt`, `disasm-start.txt` and `disasm-f0433ca.txt`) and the record (`record126/`: `126.md`, `record126.py` and the texts it reads). Since the brief of calling C, part 4c (2026-12-20, `docs/modules/ffi-views-errno.md`; nothing built) `~/kajo-scratch/ffi/part4c/` holds the reader's prompt and its facts with a file and line for each (`facts-prompt.md`, `facts.md`, 160 facts read at 569a875), the brief as written (`brief.md`), the rule for what the part may cost (`rule.txt`), the main session's verification rule (`verify/rule.txt`), the build agent's prompt (`prompt.md`), the five files' hashes with their time (`hash.txt`) and this note's script (`record/brief.py`). Since calling C, part 4c (2026-12-20, `docs/decisions/127-calling-c-part-4c.md`, `docs/modules/ffi-views-errno.md` with "As built" and "The main session's check") `kernel/Foreign/ByteSpan.class.st` is the span (slots `bytes`, `start`, `size`; `on:from:size:`, `on:from:to:`, `asByteArray`), `Foreign class>>errno` is primitive 181 and `primResolve:library:addressClass:spanClass:` primitive 174 with a fourth argument; in `Sources/KajoVM/Foreign/ForeignCall.swift` `foreignSpanArgument` reads a span's slots once, `foreignSpanRoots` and `foreignSpanRootsRelease` hold each span's object by a pending root for the call, `foreignReadPart` reads a part by words, `foreignCopyIn`, `foreignCopyChecked`, `foreignDirect` and `foreignCopyBack` take an offset, `foreignKeepErrno` writes `ProcessRecord.foreignErrno` (`Workers/VMState.swift`, in the record's padding), and `ForeignEntry` has `spanClass` and `keepsErrno`; `ForeignArgument` (`Foreign/ForeignTypes.swift`) has `object`, `offset`, `span` and `root` and `ForeignSignature` `keepsErrno`; `ForeignEngine.callErrno` (`Foreign/ForeignEngine.swift`) is the engine's call that reads errno, `kajo_ffi_call_errno` in `Sources/CFFI/kajo_ffi.c` its C; `ForeignTestSwitches` has `spanWholeWords`, `spanNotRooted`, `spanLengthOfObject` and `errnoAfterDoor`, each with its row in `SwitchTableTests`; both compilers read `<errno>` in `foreignForm`; the counters are `foreignSpans` and `foreignErrnoCalls`; `Tests/KajoCompilerTests/ForeignSpanTests.swift` and `ForeignErrnoTests.swift` hold the tests and `kernel/Tests/ErrnoProbe.class.st` the kernel test's bindings; and `~/kajo-scratch/ffi/part4c/` also holds the agent's work (`part0/` to `part5/`, `progs/` with `price`, `par8`, `p7` and `mix8`, `disasm/`, `ab-control/control/`), the tier's `check-2/`, the main session's check (`verify/`: `builds.sh` with `start-tree/` the clone at 308b694, the programs `spans/`, `span8/`, `errno8/`, `esave/`, `ecomp/`, `spanpar/`, `bufpar/` and `price10/`, `run.sh`, `rows.sh`, `hot.sh` with `hotread.py`, `progs.sh`, `disasm/out/`, and `out/` with every output, the first wrong ones kept by name), the owner's answer as noted (`answers-note.md`) and the record (`record127/`: `127.md`, `record127.py` and the texts it reads). Since the brief of calling C, part 4c's follow-up (2026-12-20, `docs/modules/ffi-views-errno.md`, "The follow-up: buffer calls from several workers, and the hot JIT's 2 ns"; nothing built) `~/kajo-scratch/ffi/part4c/followup/` holds the brief as written (`brief.md`), the rule (`rule.txt`), the main session's verification rule (`verify/rule.txt`), the build agent's prompt (`prompt.md`), the four files' hashes with their time (`hash.txt`) and this note's script (`record/brief.py`). Since calling C, part 4c's follow-up (2026-12-21, `docs/decisions/128-calling-c-part-4c-follow-up.md`, `docs/modules/ffi-views-errno.md` with "The follow-up as built" and "The main session's check of the follow-up") `WorkerShared` holds a worker's own counts of buffers passed where they lie, buffers copied, spans and errno calls (`VM.counters` sums them; `foreignCountBuffers` in `Sources/KajoVM/Foreign/ForeignCall.swift` counts a call's buffers out of line), `foreignSpanSlots` (4) with `Worker.foreignSpanBase` are a worker's own pending-root slots for a call's spans (reserved in `VM.init` for every worker slot; `foreignSpanRoots` and `foreignSpanRootsRelease` store and clear them, `foreignRootNow` and `foreignRootPeek` read them, `foreignSpanSlotsHeld` counts them for `pendingRootCount` and `isQuiescent`, `foreignSpanSlotsStrayLocked` is the stop verifier's check), `ForeignTestSwitches` has `countersOneWorker`, `spanSlotKept` and `spanSlotsUnused`, each with its row in `SwitchTableTests`, `kt_add5` in `Tests/ForeignTestFunctions/` takes five buffers, `Tests/KajoCompilerTests/ForeignSpanSlotTests.swift` and `ForeignCountsTests.swift` hold the tests, and `~/kajo-scratch/ffi/part4c/followup/` also holds the agent's work (`part0/` to `part5/`, `patches/`, `progs/`, `disasm/`, `gates/`), the tier's `check/` with the script that started it after the weekly run (`start-after-weekly.py`, `starter.log`), the main session's check (`verify/`: `notes.md`, `builds.sh` with `start-tree/` the clone at 2ec275e, the programs `slot8/` and `slot8s/`, `rows.sh`, `hot.sh`, `ttsp.sh`, `progs.sh`, `disasm/`, `out/`), the failed tests' rule with its addendum, times and counts (`thin/`: `rule.txt`, `rule-time.txt`, `a1/`, `a1b/`, two stopped counts kept by name), the owner's answer on native memory as noted (`~/kajo-scratch/ffi/resume-list/owner-note.md`) and the record (`record128/`: `128.md`, `record128.py` and the texts it reads). Since the thin tests of 2026-12-21 (`docs/decisions/129-thin-tests-1221.md`, `docs/modules/thin-tests-1221.md` with "As built" and "The main session's check") in `Tests/KajoVMTests/Relocation/RelocationKernelTests.swift` `kernelRuntime` makes the runtime, `kernelRound` runs one round of the kernel on it, `underRelocation` runs rounds until two cycles selected blocks (`relocationRoundCeiling`, 8) and `relocMarkerSlowdown` reads `KAJO_RELOC_MARKER_SLOWDOWN`; `Tests/ForeignTestFunctions/functions.c` counts its holds (`kt_hold_counts_reset`, `kt_holds_entered`, `kt_holds_by_release`, `kt_holds_by_bound`, `kt_releases_asked`, `kt_holds_inside`, `kt_hold_fill_reset`); `HoldCounts`, `holdCaseStart` and `releaseEarlyIfAsked` in `Tests/KajoCompilerTests/ForeignAwayTests.swift` are the held call's line and its forcing; `delayRound` in `ForeignAwayFollowupTests.swift` is one round of the Delay test with its settle step; and `~/kajo-scratch/thin-tests-1221/` holds the prompt, the agent's rule with its time (`rule.txt`, `rule-time.txt`), each item's seam diff and forced runs (`part1/` to `part3/`), the table and its script (`part4/table.md`, `scripts/item4.py`), the counts before the tier (`runs/`), the tier's `check/` with the clause and its counts (`check/clause.txt`, `check/clause/`), the gates by hand (`check-byhand/`), the main session's check (`verify/`: `rule.txt` with its time, `v3.sh` with `v3/`), the follow-up's brief as written (`followup/brief.md`) and the record (`record/`: `129.md`, `record129.py` and the texts it reads). Since the thin tests' follow-up (`docs/decisions/130-thin-tests-1221-follow-up.md`, `docs/modules/thin-tests-1221.md` with "The follow-up as built" and "The main session's check of the follow-up") `foreignShell` in `Tests/KajoCompilerTests/ForeignCallTests.swift` takes `sliceMs:`, `BodyClock` in both `Margins.swift` files (`phase(_:)`, `end()`) prints a test's body time, and `~/kajo-scratch/thin-tests-1221/followup/` holds the brief as written, the prompt, the agent's rule with its time, each part's seam diff and forced runs (`part1/`, `part2/`), the sanitizer run by hand with its table and script (`part3/`: `tsan-load.compiler.txt`, `table.md`, `table.py`, `run-shard.sh`), the 20 loaded runs (`runs/count20/`), the tier's `check/` and `check-byhand/`, and the main session's check (`verify/`: `rule.txt` with its time, `w3.sh` with `w3/`), with the record in `~/kajo-scratch/thin-tests-1221/record130/` (`130.md`, `record130.py` and the texts it reads); `~/kajo-scratch/ffi/resume-list/` holds the owner's answer as noted, the reader's prompt and its 93 facts (`facts-prompt.md`, `facts.md`), the brief as written (`brief.md`), the build agent's prompt (`prompt.md`) and the main session's verification rule with its time (`verify/rule.txt`, `verify/rule-time.txt`). Since the resume list (2026-12-22, `docs/decisions/131-resume-list.md`, `docs/modules/resume-list.md` with "As built", "The main session's check" and "The follow-up: a restarted run that called C ends") `Smalltalk class` in `kernel/System/Smalltalk.class.st` has the class-instance variables `resumeList`, `resumeErrors`, `lastResumeError` and `resumeWaiters` and the methods `joinResumeList:`, `leaveResumeList:`, `resumeList`, `resumeListMembers` and `initializeResumeList` (the kernel's four; sent under the registry lock), `resumeMembers:` (the engine: each member in order, a removed class skipped, each send guarded), `noteResumeError:of:`, `resumeErrors`, `lastResumeError`, `resumeAfterSnapshot` (the list, then the count and the waiters) and `waitUntilResumed:`; `ClassBuilder class>>remove:` sends `leaveResumeList:`; `kernel/Tests/ResumeListTest.class.st` with `ResumeListProbe`, `ResumeListProbeA`, `ResumeListProbeB` and `ResumeListRaiser` holds the kernel's tests; `Tests/KajoCompilerTests/ResumeListRoundTripTests.swift` holds the round trips (`resumeListShell`, `waitResumed`, `saveScenario`; the margins `resumeList.<name>.resumed` and the rest) over `Fixtures/snapshot/Tests/ResumeScenarios.class.st`, the `ResumeMember` classes and `ResumeNativeBuffer`; `exitPollStep`, `exitSeconds` and `printExitSize` in `Tests/KajoCompilerTests/ExitTerminationTests.swift` are the suite's size; and `~/kajo-scratch/ffi/resume-list/` also holds the agent's work (`build/`: `part0/` the trial and `part0/smaller/` the smaller size's run, `part1/` and `part2/` with their broken variants' outputs, `runs/`, the tiers' `check/` and `check-smalltalk/`), the owner's answer on the smaller suite as noted (`owner-note-smaller-suite.md`), the main session's check (`verify/`: `rule.txt` with its time, `prog/src/` with `x4.sh`, `diag/src/` with `diag.sh`, and `out/` with `x4-log.txt`, `diag-head/`, `diag-startkernel/` and `broken/`) and the record (`record131/`: `131.md`, `record131.py` and the texts it reads). Since the resume list's follow-up (2026-12-22, `docs/decisions/132-resume-list-follow-up.md`, `docs/modules/resume-list.md` with "The follow-up as built" and "The main session's check of the follow-up") `ForeignState.tableRoots` with `giveBackRoot` in `Sources/KajoVM/Foreign/ForeignCall.swift` is the count of the pending roots the calling-C table holds (bumped in `foreignResolve` after `registerPending`), which `VM.isQuiescent` in `Sources/KajoVM/Workers/VM.swift` subtracts under the pending lock (`pendingRootCount` still counts every root); `Smalltalk class>>resumeAfterSnapshot` counts and wakes in an `ensure:`; `Tests/KajoCompilerTests/ResumeRunTests.swift` (`runResumeKajo`, `roundTrip(workers:jit:)`; `KAJO_ENGINE_TEST_KAJO` names another `kajo`) with the fixture `Tests/KajoCompilerTests/Fixtures/resume-run/` (`ResumeRunBuffer`) holds the forcing test, and `ResumeMemberTerminator` with `ResumeScenarios terminateAndSave` in the snapshot fixture the terminating member's round trip; and `~/kajo-scratch/ffi/resume-list/followup/` holds the prompt, the agent's work (`build/`: `part1/` the readers' list, the forcing diff and its runs on the start and the head, `part3/` the shard layout's scripts as tried and `part3/clause/` its run, `thin/` the tools test's clause and count, `runs/` the by-hand gates and the disassembly diff, the tiers' `check/` and `check-smalltalk/`), the main session's check (`verify/`: `rule.txt` with its addendum and `rule-time.txt`, `disasm/`, `out/disasm-log.txt`; its programs and their outputs are `~/kajo-scratch/ffi/resume-list/verify/prog/`, `diag/`, `out/` and the first pass's `out-131/`) and the record (`~/kajo-scratch/ffi/resume-list/record132/`: `132.md`, `record132.py` and the texts it reads). Since the brief of calling C, part 4d (2026-12-22, `docs/modules/ffi-main-thread.md`; nothing built) `~/kajo-scratch/ffi/part4d/` holds the reader's prompt and its facts with a file and line for each (`facts-prompt.md`, `facts.md`, 158 facts read at e02a2571), the brief as written (`brief.md`), the rule for what the part may cost (`rule.txt`), the main session's verification rule (`verify/rule.txt`), the build agent's prompt (`prompt.md`), the four files' hashes with their time (`hash.txt`) and this note's script (`record/brief.py`). Since calling C, part 4d (2026-12-22, `docs/decisions/133-calling-c-part-4d.md`, `docs/modules/ffi-main-thread.md` with "Revision 1", "As built" and "The main session's check") `ForeignSignature.mainThread`, `ForeignEntry.mainThread` and `callArgc` (-1 for a marked binding) in `Sources/KajoVM/Foreign/` carry the mark, `foreignCallMarked` is primitive 173's branch for it, `foreignMainRefusal` the check and its two messages, `foreignNoMainWorker` the refusal at a resolution in a host with no `wakeMain`, `foreignMainAfterCall` the deadline check after a C call on the main worker, `ForeignConfig.mainThreadStandsIn` a host's word that its turning thread stands in for the main thread; primitive 27 (`ProcessorScheduler class>>primToMain`, `Processes/ProcessPrimitives.swift`) is the move to the main worker and `ProcessorScheduler class>>onMainDo:` the helper; `VM.mainWorkerLeft` in `Workers/VM.swift` is the shutdown's wait for worker 0 and `ShellVM.mainWorkerCall` (a checked member) the C function the main worker is in; `Sources/kajo/ServeEnd.swift` holds `serveEnd`, `serveEndLine` and `ServeEnding`, a serving `kajo`'s end from its signal's watcher thread; both compilers read `<mainThread>` in `foreignForm`; the young-collection model has `Configuration.mainAway(flipFirst:returnsAfter:)` (`models/Tests/YoungCollectionModelTests/MainAwayTests.swift`); `Tests/KajoCompilerTests/ForeignMainWorkerTests.swift` and `ForeignMainThreadTests.swift` hold the tests, `kernel/Tests/MainThreadProbe.class.st` the kernel test's marked binding, `kt_main_expect`, `kt_main_checked`, `kt_main_calls`, `kt_main_misses` and `kt_is_main_thread` in `Tests/ForeignTestFunctions/` what the tests ask of the turning thread; and `~/kajo-scratch/ffi/part4d/` also holds the owner's question and answer as noted (`owner-note.md`), the revision as sent (`revision-1.md`), the agent's work (`build/`: `part0/` the tools test's forcing, `part1/` with `on-start/` each new test on the start, `part3/ways-out.md` and `wakes.md`, `part4/` the cost rows and `rule-reading.md`, `thin/` the failed tests' clause and counts, `gates/`, `runs/`, the tier's `check/`), the main session's check (`verify/`: `rule.txt`, `mt/src` the program, `sv/src` the save control, `serve.sh` which serves an image and asks its rows through `kajo eval` with the token in a directory of its own, `ctl.sh`, `c2.sh`, `builds.sh`, `disasm-objs.sh` with `disasm/`, and `out/` with every output: `serve-*.txt`, `c2.txt` and `c2-2.txt`, `product-ab.txt`, `disasm-log.txt`) and the record (`record133/`: `133.md`, `record133.py` and the texts it reads). Since the brief of calling C, part 4e (2026-12-22, `docs/modules/ffi-call-slices.md`; nothing built) `~/kajo-scratch/ffi/part4e/` holds the brief as written (`brief.md`), the rule for what the part may cost and must gain (`rule.txt`), the main session's verification rule (`verify/rule.txt`), the build agent's prompt (`prompt.md`) and the four files' hashes with their time (`hash.txt`), and `~/kajo-scratch/ffi/apps/` the facts prompt and the facts for apps calling C (`facts-prompt.md`, `facts.md`). Since calling C, part 4e (2026-12-23, `docs/decisions/134-calling-c-part-4e.md`, `docs/modules/ffi-call-slices.md` with "As built" and "The main session's check") `watcherLoop` in `Sources/KajoVM/Workers/Spares.swift` holds W (its local `waitedLooks` against `sliceNs` over half a millisecond; the counter `watcherWaited`; `ForeignTestSwitches.watcherIgnoresWaitedWork` the start's watcher), `VM.mainWorkerLeft` in `Workers/VM.swift` gives up at the close's bound on a main worker inside a turn (`VM.mainTurnName`, "(the main worker's turn)" in `ShellCloseReport.callsLeftInC`; `ForeignTestSwitches.mainTurnUnbounded` the broken variant), `serveForeignLine` in `Sources/kajo/ServeEnd.swift` is a serving `kajo`'s `kajo: foreign` line, `DevProtocol class>>resumeAfterSnapshot` in `kernel/Development/DevProtocol.class.st` registers the protocol's Semaphore with a resumed image's host (`start` joins the resume list), the run slots' model has `Configuration.loopingCalls` with `calls`, `looks`, `waitedLooks`, `lastStands` and the probe `witnessWaitedAct` (`docs/models/run-slots.md`), `Tests/KajoCompilerTests/ForeignSliceTests.swift` and `ServedSaveTests.swift` hold the tests with `ExitProbe`'s helper method in `Fixtures/exits/`, and `~/kajo-scratch/ffi/part4e/` also holds the agent's work (`build/`: `rule-readings.txt`, `step0/`, `part1/` with the forced reading and the four cheating builds' diffs and rows, `part2/`, `part3/` with `wakes.md` and the forcing tests' runs on the start, `part4/` the rule's rows on the real builds, `runs/` with the by-hand gates, the sanitizer runs and the disassembly diff, the tier's `check/` and the gate again in `check-2/`), the main session's check (`verify/`: `rule.txt`, `builds.sh` with `start-tree/` and `head-tree/`, `serve.sh`, `rows.sh`, `more.sh`, `ctl.sh`, `c2.sh`, `disasm-objs.sh` with `disasm/`, `models-mine/` the run slots' model with `MineTests.swift`, and `out/` with every output: `serve-tick-*.txt`, `serve-mt-*.txt`, `serve-mt2-*.txt`, `serve-mix-*.txt`, `serve-many-H.txt`, `ctl-start.txt`, `ctl-head.txt`, `c2.txt`, `v4-mine.txt`, `disasm-log.txt`) and the record (`record134/`: `134.md`, `record134.py` and the texts it reads). Since the brief of calling C, part 5 (2026-12-23, `docs/modules/ffi-apps.md`; nothing built) `~/kajo-scratch/ffi/apps/` also holds the trials' rule (`rule.txt`), the main session's verification rule (`verify/rule.txt`), the build agent's prompt (`prompt.md`), the four files' hashes with their time (`hash.txt`) and this note's script (`record/brief.py`). Since calling C, part 5, part 1 (2026-12-23, `docs/decisions/135-calling-c-part-5-part-1.md`, `docs/modules/ffi-apps.md` with "As measured" and "The main session's check of part 1"; nothing under `Sources/` changed) `experiments/ffi-apps/` holds `DESIGN.md`, `RESULTS.md`, the four patches on 6e302d2b (`patches/t1-frameworks.diff`: the targets `CFFI` and `KajoForeign` in `scripts/dist-frameworks.yml` and `scripts/dist.sh` and `internal import CFFI`; `t2-engine-in-an-app.diff`: the engine as a parameter of `KajoApplication.main` and the project setting `KAJO_FOREIGN`, applied after the first; `t4-foreign-table.diff`: `lower/examples/foreign_table.rs`, the table and the link request; `t5-bindings.diff`: a scratch command `kajo bindings <image>`), the three classes added to the Sample (`sample/`) and the scripts (`scripts/`: `t1-read.sh`, `make-project.sh`, `build.sh`, `build-mac.sh`, `build-ios.sh`, `symbols.sh`, `t2-debug.sh`, `t2-release.sh`, `t3-frames.sh`, `t4-links.sh`, `t4-read.sh`, `t5-link-each.sh`), and `~/kajo-scratch/ffi/apps/` also holds the agent's work (`part1/`: `rule-readings.txt`, `tools.txt`, a directory a trial `t1/` to `t6/` with `t2-first/`, the scratch checkout `a checkout/Kajo`, the generated projects `app/` and `app-device/`, the patched clones `tree/` and `tree4/`, `tier.sh` with the gates' `check/`), the main session's check (`verify/`: `rule.txt`, `v3.sh`, `v4.sh` with `v4/`, the clone `v8-tree/`, `linux/`, and `out/` with `v3-on.txt`, `v3-none.txt`, `v4.txt`, `v8.txt`, `v-rest.txt`, `linux.txt`) and the record (`record135/`: `135.md`, `record135.py` and the texts it reads), and `~/kajo-scratch/swift-644/owner-note.md` the owner's answer on Swift as noted. Since the inlining draft (2026-12-10; nothing built; accepted by the owner on 2026-12-11, decision 104) `docs/adr/0016-inlined-sends.md` is ADR 0016, and `~/kajo-scratch/inlining/` holds the reader's prompt (`facts-prompt.md`), its facts with a file and line for each (`facts.md`, read at 05d5915), the draft as written (`adr-0016-draft.md`) and this note's script (`record-adr16.py`).
 * `tools/` the developer UI (module 9c, `docs/modules/developer-ui.md`,
   ADR 0013): 30 Tonel class files in the tag subdirectories `Client/`,
   `Models/`, `Tests/` and `Windows/` since tags as subdirectories
   (`docs/modules/tags-as-subdirectories.md`; a class file carries no
   `#category`, its tag is its subdirectory), `DevClient` over primitive 164, the
   models and windows of the browser, workspace, inspector, debugger, test
   runner, transcript and target picker, `FakeDevClient` and the SUnit
   tests; compiled into a development image by `kajo build-image --with
   tools` (`just dev-image`), opened on its own socket by `just tools`
   (the Mac shell's `mode=dev`; `mode=devsession` runs the scripted
   session and the typing measurement). Changes made through the tools are
   written back here.
 * `kernel/` Smalltalk sources the image is built from (module 8b: the
   kernel of `docs/modules/kernel.md` as built in
   `docs/modules/kernel-image.md`, with its SUnit tests beside the classes;
   174 Tonel class files, since tags as subdirectories (2026-11-09,
   `docs/modules/tags-as-subdirectories.md`) each in its tag's
   subdirectory (`Classes/`, `Collections/`, `Compiler/`, `Development/`,
   `Exceptions/`, `Methods/`, `Numbers/`, `Objects/`, `Processes/`,
   `SUnit/`, `Streams/`, `System/`, `Tests/`, `Text/`, `UI/`; nothing at
   the root but the README) with no `#category` key in the file, the tag
   being the subdirectory and the package the directory, in the canonical
   form the image itself writes (`Smalltalk writeTonel:`;
   `scripts/canonical-tonel.sh --check` asserts byte identity); `just
   build-image`, `just kernel-test`). The image is never committed.
   Its compiler in Smalltalk compiles every method and is compared with the
   bootstrap compiler's output by `CompilerTest`, and since module 8d
   (`docs/modules/kernel-live.md`) installs: `Behavior>>compile:`,
   `Compiler evaluate:`, class variables, Pharo's per-iteration temp
   vectors, the release flag. `Sources/KajoVM/ObjectModel/LiveMethods.swift`
   (primitives 143, 85, 144) and `Loader/MethodBuilding.swift` (what the
   image build and the make primitive share) are 8d's. Module 8e
   (`docs/modules/live-classes.md`) added defining, reshaping and removing
   classes, categories and comments in the image, and the Tonel writer and
   reader in Smalltalk: `ObjectModel/LiveClasses.swift` (primitives 145 to
   149) and `Loader/ClassRules.swift` (the class rules the build and the
   primitives share); `kajo run --sources <dir>` and `kajo test --sources
   <dir>` open the file primitives on one directory.
   Module 9a added the view wrappers (View, Window, Label, Button, TextView,
   Slider, UIEvent, UIEventLoop; ADR 0010); module 9c the second round
   (TextView's selection, styles, keys and change events, OutlineView,
   TableView, SplitView, ScrollView, Toolbar, Menu, the window frame).
 * `apps/` the shells (module 9a, built): `KajoShell-macOS` (AppKit) and
   `KajoShell-iOS` (UIKit), Xcode projects generated by xcodegen from their
   committed specs (both committed; `xcodegen` is a Homebrew install), over
   the root package; since module 11a their hosts are `KajoApp`'s and each
   keeps under 70 lines of Swift; `apps/Shared/smalltalk` the scenario
   loads and the demo, bundled as images by a build phase that uses the
   PATH toolchain.
 * `experiments/` throwaway spikes with a design brief and results each.
 * `docs/PROCESS.md` the working process: briefs, build agents, hand-back
   verification, recording, the machine's rules.
 * `docs/PLAN.md` the module order for building the production core from
   the experiments; `docs/modules/` one brief, later description, per module.
 * `models/` a separate SwiftPM package holding the exhaustive interleaving
   models of the concurrent protocols (`cd models && swift test`;
   `docs/models/` one brief, later description, per model). The relocation
   model precedes module 6, the young-collection model module 7 and the
   save-hold model module 8c; each is updated in the same commit as any
   change to its protocol.
 * `docs/CONTEXT.md` domain vocabulary. `docs/adr/` one decision per file.
   `docs/VERIFICATION.md` how the experiments become the production core
   and what verification that core needs beyond tests and ThreadSanitizer.
 * `references/` contains prior art and other references we might benefit from
   in the design. Gitignored; see `references/MANIFEST.md`.
 * `justfile` has the common commands: `just build`, `just test`, `just run`,
   `just bench`, `just perf` (the runtime comparison and the report), `just
   perf-report`, `just ios-check`, `just build-image`, `just kernel-test`,
   `just fuzz <target> <seconds>`, `just apps`, `just new-check`, `just
   mac-shell`, `just device`, `just shell-matrix`, `just check [base]`,
   `just weekly`, `just weekly-install`, `just weekly-status`, `just
   release-build`, `just dist <version>`, `just release <tag>`; `kajo new <Name>
   --bundle-id <id> --kajo <path>`; `kajo run --protocol <socket> --project
   <dir>`, `kajo mcp --target <socket>`, `kajo eval|compile|browse|debug`.
