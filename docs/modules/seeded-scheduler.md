# A seeded scheduler for protocol tests

## Status

Briefed 2026-11-29 by the main session. Not built. The owner, 2026-11-28,
after the Rust review (`docs/decisions/59-rust-review.md`): "You can
implement those." This module is the report's item 1, which the report
calls the largest gain and the largest piece of work. It is the third of
four modules; it builds on the platform module of the second
(`docs/decisions/61-foundations.md`).

Tier: core (it changes files under `Sources/KajoVM/Platform/`). The core
tier takes two to three hours and uses the devices; it does not start on a
Sunday after 21:00.

## What it is

A test instrument. In a build made for it, the threads of one VM run one
at a time. At each scheduling point the scheduler chooses, from a seed,
which thread runs next. A failure that depends on timing then depends on
the seed only, and the same seed gives the same run again.

`docs/VERIFICATION.md`, layer 5, names the gap: "Swift has no deterministic
scheduler we can run the VM under; widening the windows on purpose is the
substitute." About twenty lessons of `AGENTS.md` are about failures that
came once in thirty loaded runs and had to be forced by hand before they
could be fixed. This module builds the scheduler, shows on known broken
variants that it finds what load and repeats find, and says what it
cannot find.

Two words to keep apart. **The Process scheduler** (module 3) decides
which Smalltalk Process a worker runs. **The seeded scheduler** (this
module) decides which operating-system thread of a VM runs. The doc and
the code use both names in full.

It does not replace anything. The perturbation hooks, the loaded gates,
ThreadSanitizer and the models stay as they are.

## What is known

Counted by the main session on 833fe3f with `grep`; check each count
before building on it (the foundations module's inventory script asks the
compiler and is better: `~/kajo-scratch/foundations/scripts/inventory.py`).

- Since the foundations module every blocking call of the core is in
  `Sources/KajoVM/Platform/`: `PlatformMutex` (`lock` 124 uses outside the
  module, `unlock` 138, `tryLock` 2, and `lockCounted` 10),
  `PlatformCondition` (`wait` 11, `signal` 5, `broadcast` 20, one timed
  wait `wait(_:relativeNs:)`), `LockedState.withLock` (10),
  `PlatformThread.create` (3: the workers in `Workers/VM.swift`, the
  marker in `Marking/Marker.swift`, the young collector in
  `YoungCollection/Owner.swift`) and `join` (3), `Sleep.microseconds` (11)
  and `Sleep.yield` (8). Each is `@_transparent` over one system call.
- Time: `nanoseconds()` 135 uses, `Clock.` 31, `ticks()` 11. Budgets,
  slices, stalls and records read them.
- The perturbation hooks: `Perturbation` in `Workers/VMConfig.swift`
  (seed, probability, a sleep bound), `perturbSlow` and `perturbWindow`
  in `Workers/Poll.swift`, 31 lines in 14 files name them (polls, the
  Process scheduler, the relocator's copy steps, the marker, the young
  rounds). A hook draws from a per-worker generator (`nextRandom`) and
  yields or sleeps.
- The heap words' atomics are in one file since the foundations module
  (`ObjectMemory/HeapAtomics.swift`: `atomicWord`, `atomicByte`); the
  accessors that use them are in `ObjectMemory/ObjectMemory.swift`. The
  post-store check is inline in `interpret`.
- Outside the platform module's types: `Processes/External.swift` uses a
  `DispatchQueue` for Delay timers, `Shell/Shell.swift` an `NSLock`. A
  one-line `grep` finds two loops that wait on an atomic load
  (`YoungCollection/YoungHost.swift`, `Mutator.swift`); loops written over
  several lines are not counted.
- Other random draws: `PlatformFiles.randomWord` (the file primitives'
  temporary names).
- The test switches: the 78 rows of `Tests/KajoVMTests/SwitchTableTests.swift`
  name every switch and the test that sets it. Many of those tests force
  their schedule by hand: a hook (`YoungTestSwitches.hook`), a pause
  (`internPauseUs`, `buildingPauseUs`), a window (`perturbWindow`), a gate
  that starts racers together, or repeated rounds.
- The random programs (`Tests/KajoVMTests/Workers/RandomPrograms.swift`)
  build six `Perturbation`s; `ProcessRootsTests.swift` and
  `RelocationKernelTests.swift` one each.
- ThreadSanitizer sees every hand-over of the run token as a
  synchronization, so in a seeded run it can report nothing. The seeded
  build is not a sanitizer build.

## Starting positions

Candidates. Say where one was wrong.

1. **A build of its own.** The seeded scheduler is compiled only under a
   flag (for example `-DKAJO_SEEDED`, or a define that `Package.swift`
   adds when an environment variable is set). The default build has no
   instruction of it: every function of the default release build is
   identical to the starting commit's, and no `Seeded` symbol is in the
   `kajo` binary or an app. The other way, a branch in every lock call
   chosen at a VM's start, would let the seeded tests run in the normal
   test build; part 1 prices it with one disassembly diff and one aligned
   A/B of a build that has the never-taken branch, so that the owner's
   question (open question 1) has numbers.
2. **One token per scheduler.** A scheduler belongs to one VM (no global
   state; a thread finds its scheduler through a thread-local slot set
   when it registers). Exactly one registered thread holds the run token.
   A thread gives the token up only inside a scheduling point, and waits
   on a real condition of its own until it is chosen. Two seeded VMs in
   one process do not see each other.
3. **Scheduling points.** (a) Every operation of `PlatformMutex`,
   `PlatformCondition`, `LockedState`, `PlatformThread.create` and
   `join`, `Sleep.microseconds` and `Sleep.yield`. A lock held by another
   thread, a condition wait and a join make the thread not runnable; an
   unlock, a signal, a broadcast and a thread's end make others runnable.
   (b) Every perturbation hook, whatever the probability says. (c) Each
   non-relaxed atomic operation on a heap word (the seq_cst stores and
   loads and the compare-exchanges through `atomicWord` and `atomicByte`),
   so that the post-store check, the relocator's switch and a collector's
   claim can interleave at the step the models use. Relaxed loads and
   stores are not points: there are too many. Part 1 measures what (c)
   costs in steps and in time, and whether the inline post-store check
   can carry a point in the seeded build.
4. **Waits that are loops.** A loop that waits for another thread without
   a platform call never ends when one thread runs at a time. Part 1
   lists every such loop by reading (the acknowledgement waits of the
   young rounds, the spinners of the post-store and hazard slow paths,
   the epoch waits). Each gets a scheduling point in the seeded build
   only. A thread that runs a bounded number of steps of real time with
   no scheduling point is reported by a watchdog with its stack, never
   left to hang the test.
5. **Time is the scheduler's.** In a seeded run the clock is virtual: it
   advances by a fixed amount per scheduling point, and jumps to the
   earliest timed wait when no thread is runnable. A timed wait may also
   run out at any point the seed chooses once its time has passed. So
   budgets, slices and bounded waits depend on the seed and not on the
   machine. Records and counters that hold times read the same clock.
6. **Threads outside the schedule.** The test's own thread registers
   before it creates the VM and is a scheduled thread like the others. A
   thread that is not registered and touches a seeded VM's lock is a trap
   with a message, never a real lock taken silently. Delay timers: either
   the scheduler fires them as events of its virtual clock, or a seeded
   VM refuses a Delay with a message; build the first only if the tests
   chosen in part 1 need it.
7. **The choice.** A random walk: at a point the running thread keeps the
   token with a fixed probability, else a runnable thread is drawn
   uniformly. Probabilistic concurrency testing (a random priority per
   thread and a few seeded priority change points) is the known
   alternative for faults that need few ordering constraints. The
   strategy and its numbers are fixed on the toy programs of part 2 and
   are not tuned on the VM's variants afterwards.
8. **The trace.** Each step is (step number, thread, kind of point). The
   scheduler keeps a running 64-bit hash and a ring of the last steps. A
   failing run prints `seed=`, `steps=`, `hash=` and the ring. "The same
   run" means the same hash at the same step count.
9. **Determinism has enemies.** Anything a run reads that the seed does
   not decide: real time (position 5), addresses (a hash or an order
   taken from a pointer; `mmap` gives different addresses per run),
   unseeded random draws, threads outside the schedule, the Swift
   runtime's own locks (allocation, metadata) which stay real and are
   never held across a scheduling point. Part 1 lists what it finds; the
   determinism test of the bar is what proves the list complete enough.
10. **A deadlock is a report.** No runnable thread and no timed wait
    pending: the scheduler prints each thread, what it waits for and who
    holds it, with the seed, and fails the test.
11. **It finds only what its points allow.** One thread at a time gives
    sequentially consistent interleavings at the grain of the points. A
    fault that needs the processor to reorder two memory operations (the
    young-collection model's store overtaken by a later load) cannot
    appear. A preemption between two instructions with no point between
    them cannot appear. The doc says both, with the list of points.

## Parts

Each part is one commit, with the doc. Part 1 measures and builds nothing
of the product. After every part: the default build's disassembly against
part 1's baseline (every function, both toolchains at parts 1 and 7, the
PATH toolchain between), `just arc-check`, and the default suite's test
gates are not broken (`swift build`, the changed tests).

1. **Measured first.** The baseline disassembly of the default build. The
   inventory: every blocking call by kind and file (from the platform
   module), every wait loop without one (position 4), every clock read
   that decides something (a budget, a bound, a slice) against the ones
   that only record, every source of position 9, every thread that can
   enter a VM in the tests (workers, marker, young collector, the test's
   thread, a GCD queue). The price of the runtime option (position 1):
   one build with a never-taken branch in the lock, condition and thread
   calls, its disassembly diff over the functions `just arc-check` names
   and one aligned A/B, under a rule written before the A/B. The choice
   of VM variants for part 5, under a rule written first: from the switch
   table, the variants whose tests today need a hand-made window, a
   pause, a gate or repeats, at least one from each of the stop protocol
   (`Workers/`), the Process scheduler (`Processes/`), Symbol interning,
   the young rounds and relocation; say for each what its test forces
   today. The rule for "found" (a seed budget per variant, fixed before
   any search) and for "the same run".
2. **The scheduler alone.** Its code in files of its own under the flag,
   with the platform types' seeded forms. Tested on toy threads with no
   VM: a counter incremented without its lock around a yield (a lost
   update), a signal sent before the waiter waits (a lost wakeup), two
   locks taken in two orders (a deadlock, reported), a timed wait that
   runs out and one that does not, a thread created and joined. Each
   fault is found inside the budget and replayed from its seed; the same
   seed gives the same hash with and without twelve busy loops beside it.
   The strategy's numbers are fixed here (position 7).
3. **The smallest VM under it.** Two workers and the collector threads on
   a kasm program that allocates and stops the world; the test's thread
   registered; the virtual clock. The determinism test: one seed, twenty
   runs, one hash, alone and under twelve busy loops. Then every wait
   loop of position 4 that this program reaches.
4. **The points of position 3 (b) and (c)**, and the remaining wait loops
   for the configurations part 5 needs (the concurrent young collector,
   marking, relocation). The cost: steps and wall time per run of one
   random program, with and without (c).
5. **The variants.** For each variant chosen in part 1: its switch on and
   its hand-made forcing off, the seeds searched until the existing check
   fails, the seed and hash, ten replays; then the switch off and the
   whole budget passing. A variant not found inside the budget is
   recorded as not found, with what its fault needs that the points do
   not give; the budget and the strategy are not changed to find it. For
   one variant the existing test's failure rate without its forcing, in
   loaded runs, beside the seeds it took here.
6. **The random programs under seeds**, in the seeded build: a number of
   program seeds times schedule seeds chosen so that the gate below takes
   under five minutes; every one agrees with its model. A disagreement in
   unbroken code is a finding: stop, keep the seed, the hash and the
   trace, and hand it back. It is not fixed in this module.
7. **The gate and the rule tests.** `just seeded` builds the seeded build
   and runs its tests; it is a gate of the core tier and of the weekly
   run (`scripts/gates-lib.sh`, `check-tier.sh`, `weekly.sh`, their test
   `check-tier-test.sh`), with its bound and its time said. A test that
   reads the sources keeps the rule that seeded code is compiled only
   under the flag. The default binary is checked for the absence of the
   scheduler's symbols. The doc.

If by Sunday 2026-11-29 15:00 part 4 is not complete and committed, parts
5 and 6 are cut to what is done, part 7 is finished and the tier is run.
A module that ends with the scheduler, the smallest VM and the
determinism test whole is worth more than one with every part half done.

## Tests

- Part 2's toys, each with a broken form that must be found and a right
  form that must pass the whole budget.
- The determinism tests (toys and VM), alone and under load.
- The deadlock report: its text names every thread and its wait.
- The watchdog: a toy loop with no point is reported, not hung.
- An unregistered thread on a seeded VM's lock traps (run by hand; the
  message in the doc).
- Part 5's table as tests that search a small fixed set of seeds known to
  hold a failing one, so that the gate proves the scheduler still finds
  each variant; the full search's counts are in the doc.
- No existing test changes. The existing forcing tests stay: they are
  the regression tests of their rules.

## The bar

1. The default build is untouched: every function of the default release
   `-enable-testing` build is identical to the start's on both toolchains,
   or each difference is listed with its cause (a line number is an
   operand: an edit keeps its file's line count); `just arc-check`
   passes; no scheduler symbol in the default `kajo` binary or in a
   generated app.
2. The same seed gives the same hash: twenty of twenty for each toy and
   for the VM test, alone and with twelve busy loops.
3. Each toy fault is found inside the budget and replayed ten of ten.
4. Each chosen VM variant: found or not found inside the budget written
   first, each found one replayed ten of ten, and the unbroken code
   passing the whole budget. At least three variants from three protocols
   are found, or the module says plainly that the scheduler does not yet
   do what it is for.
5. A deadlock is a report with every thread's wait; a loop with no point
   is a report.
6. The cost is said: steps per second, seconds per seed for the VM test
   and for a random program, the gate's time.
7. `just seeded` is a gate of the core tier and the weekly run;
   `check-tier-test` passes.
8. The limits are written in the doc (position 11) with the list of
   points and of what a seeded VM refuses.
9. The core tier passes on the final code commit; the bar's columns over
   the matrices' rows are read beside the last run's.
10. Each starting position is answered, right or wrong.

## Rules of the house

Lessons of `AGENTS.md` this module leans on. Read each before the part it
governs.

- "A model with switches is believed only when each switch off finds its
  violation." The same for a scheduler: it is believed when it finds the
  known faults.
- "A race test starts its racers at a gate"; "A test that asserts an edge
  was crossed drives the system to the edge."
- "A stress mode that preempts at every poll livelocks": every slice
  executes at least one instruction. A schedule that never lets a thread
  finish is the same fault in a new place.
- "A stop request must wake every participant waiting inside the VM, on
  whatever condition it waits": every wait inside the VM is a place the
  seeded scheduler must know.
- "A lock-free push is not a lock-free wakeup."
- "A wait's broken variant removes every wake path."
- "A broken variant's test reads a value the variant defines."
- "A test variant whose broken protocol is a data race by construction is
  a ThreadSanitizer report, not a failing check": such a variant is not a
  candidate here either; one thread at a time hides the race.
- "A type that replaces another keeps its size"; "A source line number is
  an operand"; "A check that looks names up says which names it did not
  find" (the foundations module; `scripts/fndiff.py` in its scratch
  directory prints nothing for a function it does not find, and
  `interpret` is the first function of `Dispatch.o`, which objdump names
  `ltmp0`: compare it by that file, and list what was not paired).
- "A file's time is proof of order only until the file is edited": rules
  are copied with their times and hashes before any count.
- "A count from a script is checked on three rows by hand."
- "A changed gate script is run once on its own before the gate run";
  "A seed count is part of a gate's time."
- "A timer on the process's global queue is as late as the queue is
  full."
- "Tests that run side by side share every global of the test file."
- "A wall-clock assertion in a test fails under load": the seeded tests
  assert on hashes, counts and checks, never on time.
- "The toolchains differ on which Darwin calls are unsafe": a line that
  adds a Darwin call is typechecked with `just ios-check` and `just apps`.

## Not in this module

- Exhaustive exploration of schedules, or partial-order reduction.
- Processor reordering of memory operations. The models stay.
- The development protocol's threads (`Sources/KajoDev/`), the shells and
  the apps. A seeded VM has no host but its test.
- The native engine, unless it costs nothing to keep.
- Running the whole suite in the seeded build.
- Changing a perturbation hook, a loaded gate, or an existing test.
- Fixing a fault the scheduler finds in unbroken code (hand it back with
  its seed).
- Any change of a protocol, a lock's scope, a wait or a bound in the
  default build.
- A second operating system.

## Deliverables

- The seeded scheduler and the platform types' seeded forms, under the
  flag; the build's recipe (`just seeded`).
- The tests of the section above; the gate in the scripts with its test.
- `docs/modules/seeded-scheduler.md`, a section "As built" at its end:
  part 1's inventory and the price of the runtime option; the list of
  scheduling points; the strategy and its numbers; the determinism runs;
  the table of variants (what forces each today, seeds searched, the
  failing seed and hash, replays, the unbroken run); the cost; the
  limits; how to replay a seed by hand (the command line); what a seeded
  VM refuses; the terms for `docs/CONTEXT.md` (handed back, not edited);
  the sentence for `AGENTS.md`'s Verification.
- Work files in `~/kajo-scratch/seeded-scheduler/`.

## Open questions

1. A build of its own, or a branch chosen at a VM's start (position 1)?
   Recommended: a build of its own, so that the product has no
   instruction of the scheduler; the owner sees part 1's price of the
   other way.
2. Are the non-relaxed atomics on heap words scheduling points (position
   3 c)? Recommended: yes in the seeded build, if part 4's cost leaves the
   gate under five minutes.
3. Delay timers in a seeded VM: virtual events or refused (position 6)?
   Recommended: refused, unless a chosen variant needs one.
4. Random walk or priorities (position 7)? Recommended: whichever finds
   part 2's toys in fewer seeds, fixed before part 5.
5. Is `just seeded` in the Swift tier as well as the core tier?
   Recommended: the core tier and the weekly run only; a diff that cannot
   change the VM's threads does not owe it.
6. Do new protocol changes owe a seeded test from now on, as they owe a
   model update? Recommended: decided by the owner after the table of
   variants is read.
