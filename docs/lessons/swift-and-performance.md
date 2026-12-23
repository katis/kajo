# Lessons: Swift in the VM core: performance and safety

Moved here as they were from AGENTS.md on 2026-12-23 (process 2). Each is one
finding of one module; the decision records in `docs/decisions/` hold the story.
A new lesson goes into the file of its area, and only when it would change what
the next person does.

 - Zero ARC traffic in the hot path is achievable but only by design: VM and
   worker state are structs in raw memory, state is passed by value or
   pointer, no classes or existentials inside the interpreter, GC, allocation
   or send paths. Grep disassembly for `swift_retain` and `swift_release`
   after changes there.
 - The hot path must opt out of traps explicitly: `&+ &- &* &>>`,
   `truncatingIfNeeded:`, `unsafelyUnwrapped`. Everywhere else keep the
   default trapping arithmetic and bounds checks; they are a safety net.
 - Pad every per-worker state struct to its own 128-byte cache lines. The
   first experiment's "allocation scales only 4.3x" was partly false sharing
   between adjacent worker structs; padded, compute kernels scale 7.4 to
   7.7x and allocation 5.3x, the rest being single threaded marking.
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
 - Keep per-object atomics and side-table scans out of copy loops. One CAS,
   one fence and one hazard-slot scan per object halved the copy rate.
 - The phone's single-thread slow regime is not a power-saving state: 1.4
   to 1.5x the CPU energy per hop at a higher clock and half the IPC. A
   `wfe` loop on the other P core prevents it for 0.3 W; a spin costs 2.9 W;
   timers and a utility-QoS spin do not prevent it (experiments/power).
 - Strict memory safety cost the object memory 211 `unsafe` sites in 2,200
   lines and forced no design change; the SDK differences (`mach_task_self_`
   needs `unsafe` on macOS and warns on iOS) go behind one accessor.
 - A lock-free push is not a lock-free wakeup. Waking an idle worker that
   waits untimed needs the scheduler lock, or the signal can land between
   its check and its wait and be lost. The push stays lock-free; the wake
   takes the lock.
 - Incremental builds hid 82 unmarked unsafe constructs; the strict memory
   safety warnings appear only on a clean build. Clean-build before
   counting or claiming the unsafe surface.
 - A check runs in the mode the product builds in. `just ios-check`
   typechecked in Swift 5 mode and never saw that Swift 6 mode flags
   `mach_task_self_` as an unsafe global, which Xcode's iOS build of the
   package did; the recipe now passes the package's language mode. Second
   time this gate hid something (8b: `-package-name`); a gate's command
   line is compared with the real build's before it is trusted.
 - A starved thread cannot raise itself. The policy asked the marker to
   rise, but at utility on a saturated phone it never reached the poll
   where it reads the request; the allocation that needs the cycle raises
   the marker from its own thread and waits a bounded time, outside every
   stop, with its object a pending root.
 - A pin is what the build system can resolve, not what the design
   drew. SwiftPM refuses an absolute `binaryTarget` path, and a thin
   package with any Swift source is compiled for every architecture of
   an Any Mac Release build, which arm64-only frameworks cannot serve;
   so a generated project names the checkout's package of binary targets
   directly and no Swift is compiled from any package. Try the pin's
   shape in both configurations before the generator writes it.
 - A report made under a lock is called by the caller after its unlock,
   never sent to a global queue: under the sanitizer and twelve loops no
   thread of the queue ran the block in 120 s, and the earlier answer
   to the same test, a longer wait, had only moved the bound. When a wait
   for something that must come runs out twice, remove the queue, not
   the bound.
 - A signal queued for another thread holds what it will signal. The
   bridge's post read the Semaphore under its lock and signalled after
   it with no root; a re-registration between the two could free the
   Semaphore and the drain signal whatever took its entry, an excess
   signal that on a Mutex's Semaphore breaks mutual exclusion. The
   root is taken where the object is still known to be held and the
   drain releases it.
 - Swift's `case a, b, c where cond` applies the condition to `c` only. A
   "without" build inlined two of three cases and the step read as no
   difference. Write the condition on each pattern, and check that an A/B
   switch switches before believing a null result.
 - What is made before a lock is made by every loser of it. The brief's
   order made the Symbol and then took the table's lock; eight workers
   interning the same bytes in step made 137 000 Symbols a run for
   nothing, each an old allocation, and the native run read 1.63 times
   its 1-worker time against 1.35 with the lock first. Under a lock that
   decides a winner, do the lookup again first and make the object only
   when it will be published.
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
 - A type that replaces another keeps its size, or the layout is a
   change of its own. A one-byte enum in place of a four-byte C enum
   moved every later field of `VMConfig` and `VMState` and changed 48
   checked functions by one offset; a four-byte struct changed none.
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
 - A strategy from the literature is run on the real program before it
   is preferred. The priority strategy, as the scheduler had it, ran past
   the step bound (a thread that spins on a yield at the highest priority
   never gives way), and with a yield rule it found one variant 0 times
   in 2000.
 - Before the manifest gains a prerequisite, count who builds the package.
   A Rust library linked by `Package.swift` would have made 62 call sites
   of `swift build`, `swift test` and `swift run` in 19 scripts need cargo
   first, the iOS shell's image phase and the A/B's two copies among
   them. Loaded when asked, no build changes and a missing library is a
   refusal with a line.
 - A settings struct the hot path reads through does not grow. New fields
   of `VMConfig` moved every later field of it and of `VMState`, and 82
   functions differed by an offset; a module's settings go behind one
   reference in a slot that exists. This is "a type that replaces another
   keeps its size" for a type that gains fields.
 - A lesson about a struct covers the structs inside it. A day after "a
   settings struct the hot path reads through does not grow", a field
   more in `VMTestSwitches`, which sits in `VMConfig`, moved 61 functions
   by an offset; the disassembly diff caught it, and the switches went
   behind the tier's one reference.
 - A value replaced in a table may be in use by a reader that let the
   table's lock go. The winner of two makers is the one already there and
   the loser throws its own away, which nobody has read.
 - A lock on a path queues whatever lies beside it. With the mutex taken
   out of a C call's way out and back, eight workers calling at once took
   twice as long: something else on the call's path is contended, and the
   mutex had been letting the callers through one at a time. Before a lock
   leaves a hot path, time the path from 1, 2, 4 and 8 workers at once,
   with the lock and with a cheat that has none.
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
 - A fix that hands work to a spare thread is read at one more than the
   threads. W made twenty 10 ms Delays beside two looping callers take
   0.23 s where they took 6.3 s, and every row of the rule had at most
   eight loopers; beside ten, one more than the nine runner threads, the
   same Delays take 1.2 s and beside sixteen 3.1 s. When a rule's rows
   prove a fix that draws on a pool, one row is past the pool's size.
 - Giving way and being given a thread are two outcomes. Ending the
   looper's slice at its way back (D) made two loopers share a worker at
   half their rate each and left the storm row at 7.5 s; a thread for the
   waiting work left the loopers alone. A brief that says "X gives up its
   worker" names one of them; the rule should price both.
