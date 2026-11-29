# The core's foundations in one place

## Status

Briefed 2026-11-28 by the main session. Not built. The owner, 2026-11-28,
after the Rust review (`docs/decisions/59-rust-review.md`): "You can
implement those." This module is the report's items 2, 4 and 6, taken
together because each changes files under the core directories and one
core-tier run can carry the three.

Tier: core. The core tier takes about 3.2 hours and uses the devices; it
does not start on a Sunday after 21:00.

## What it is

Three changes to what the core stands on. None changes what the core does.

A. **A platform module.** Every call the core makes to the operating
   system goes through `Sources/KajoVM/Platform/`. No other file of the
   core imports Darwin. There is one implementation, for Darwin. The
   module's interface is what a second system would have to implement; no
   code for another system is written here, because nothing on this
   machine could compile or run it yet (the Linux build is a later
   module).

B. **One rule for atomics on heap words.** The core reads and writes heap
   words atomically through `Atomic<UInt64>` bound onto raw memory, at 18
   sites in six files. The same words are also written as plain integers
   when the world is stopped. No Swift document says the mix is allowed,
   and nothing in the gates would notice if a toolchain compiled it
   differently. This part puts every such access in one file, writes the
   rule down there, and adds a gate on the instructions the accessors
   compile to.

C. **A lock that hands out its state.** A lock type that owns a pointer to
   the state it guards and gives the state only to a closure that runs
   with the lock held. It is tried on one cold lock and measured.
   Spreading it to the other locks is not this module; the rule for
   "spread it or not" is written before the numbers.

## What is known

Counted by the main session on 2024f93 with `grep`; check each count
before building on it.

Calls in `Sources/KajoVM`, by name: `pthread_mutex_unlock` 134,
`pthread_mutex_lock` 120, `pthread_mutex_trylock` 2;
`clock_gettime_nsec_np` 32; `pthread_cond_broadcast` 20,
`pthread_cond_wait` 10, `pthread_cond_signal` 5,
`pthread_cond_timedwait_relative_np` 1; `usleep` 11; `sched_yield` 8;
`qos_class_self` 9, `pthread_set_qos_class_self_np` 3,
`pthread_attr_set_qos_class_np` 3, `pthread_override_qos_class_start_np`
and `_end_np` 1 each; `pthread_create` and `pthread_join` 3 each;
`thread_info` 6; `proc_pidinfo` 2; `mmap` 3, `munmap` 5, `madvise` 1,
`vm_map` 1, `mach_make_memory_entry_64` 1; `os_unfair_lock_lock` and
`_unlock` 1 each (the pool lock, wrapped as `lockPools`); `dlopen`,
`dlsym`, `getsectiondata`, `_dyld_get_image_header` 1 each; `CC_SHA256` 1;
file calls (`open` 3, `close` 6, `read` 4, `write` 6, `stat` 2, `lstat` 2,
`rename`, `unlink` 2, `realpath`).

68 files import Darwin; MachO, CommonCrypto and Dispatch one file each;
Foundation 8.

Files with the most calls: `YoungCollection/Owner.swift` 45,
`Workers/VM.swift` 42, `Workers/Safepoint.swift` 36, `Marking/Marker.swift`
35, `Shell/ShellBridge.swift` 28, `ObjectMemory/VirtualMemory.swift` 28,
`Marking/Pacing.swift` 28.

Wrappers that exist: `nanoseconds()` (`Workers/Worker.swift:149`),
`lockCounted`, `makeMutex`, `makeCond`, `freeMutex`
(`Workers/VMState.swift:462` to 486), `lockPools`.

Locks: 10 pthread mutexes and 6 conditions, held as pointers in `VMState`,
`YoungState`, `NurseryState` and `MarkingShared`. Sites by name:
`errorsLock` 7 in 3 files, `hostLock` 7 in 2, `packetLock` 10 in 2,
`samplerLock` 11 in 3, `internLock` 17 in 4, `waitsLock` 25 in 4,
`pendingLock` 28 in 7.

Atomics on raw memory: `assumingMemoryBound(to: Atomic<` at 18 sites, 13
in `ObjectMemory/ObjectMemory.swift`; the other five are
`YoungCollection/Mutator.swift:118`, `YoungCollection/Rounds.swift:21`,
`ObjectMemory/Allocation.swift:143`, `ObjectMemory/OldMap.swift:108` (a
`UInt8`) and `Nursery/Scavenge.swift:386`. The same memory is written
without atomics by `storeBytes` (`setStateWord`, `setHeaderWord`), "with
the world stopped only".

`scripts/check-hot-path-arc.sh` (`just arc-check`) already asserts one
jump table in `interpret` and an `stlr` directly followed by an `ldar`
(the post-store check).

`scripts/check-tier.sh` names the core directories on its lines 20 and 60;
`Sources/KajoVM/Platform` is not among them.

A module that touched the dispatch loop's neighbours has cost speed before
through register allocation alone (`docs/decisions/20-interpreter-speed.md`,
`42-fused-sends.md`, `52-review-3-small-fixes-part-2.md`).

## Starting positions

Each is a candidate. Say where one was wrong.

1. The wrappers are `@_transparent` or `@inline(__always)` functions and
   small structs over the same pointers the code holds today. `interpret`
   and every function `just arc-check` covers stay identical instruction
   for instruction. Where one does not, the difference is listed and
   explained before the next part starts.
2. The platform module's parts: **Locks** (mutex, condition, the counted
   lock, the pool lock); **Threads** (create with a priority and a stack
   size, join, self, ids); **Clock** (uptime in nanoseconds, a thread's
   CPU time, cycles and instructions); **Priority** (the QoS classes as an
   enum with a name for the logs; self, set, override start and end);
   **Memory** (`VirtualMemory.swift` moves here whole: reserve, commit,
   the double mapping, advise); **Telemetry** (energy, thermal state, the
   per-thread counters); **NativeLoading** (`dlopen`, `dlsym`, the
   linked-in section); **Files** (what the file primitives and the
   snapshot call); **Digest** (SHA-256); **Sleep** (`usleep`,
   `sched_yield`).
3. After the module, `import Darwin`, `import MachO` and `import
   CommonCrypto` appear only under `Sources/KajoVM/Platform/`. A test that
   reads the sources keeps it so, in the shape of
   `ClosedShellCallsTests`' table test and the descriptor module's
   `DescriptorRuleTests`. Foundation (8 files) and Dispatch (1 file) stay;
   the doc lists what each file uses of them, because both exist on other
   systems but not whole.
4. A type the platform module hands out carries no Darwin type in its
   public shape where a plain one does (a priority is the enum, a thread
   is the module's own handle, a time is a `UInt64`). Where a Darwin type
   must show (a `pthread_mutex_t` pointer inside the lock struct), it is
   private to the module.
5. `Sources/KajoVM/Platform` is a core directory for the tiers:
   `check-tier.sh`, its test and the "Verification" section of `AGENTS.md`
   say so. The agent changes the script and its test and hands the
   sentence for `AGENTS.md` back; the main session edits `AGENTS.md`.
6. Atomics. `Atomic<UInt64>` has `UInt64`'s size, stride and alignment (a
   test asserts it). Its load, store and compare-exchange on an address
   compile to `ldr`, `str`, `ldar`, `stlr`, and a `cas` or an
   `ldaxr`/`stlxr` loop, with no call. The five outside sites go through
   accessors beside the 13, so one file is the only one that says
   `assumingMemoryBound(to: Atomic<`; a source test keeps it. The rule is
   written at the accessors: which orderings each accessor uses and why,
   and that a plain access to the same word happens only when no other
   thread can reach it (name each such place: the stops, a block not yet
   published). `just arc-check` asserts the instruction shapes of small
   probe functions, on the PATH toolchain and on Xcode's.
7. The other candidate for 6 is a C header with `static inline` functions
   over `_Atomic(uint64_t)`, which C does define on memory used as plain
   integers elsewhere (ADR 0001's escape hatch). Part 1 says what it would
   compile to and what it would cost the build (a C target in the package;
   the prebuilt frameworks have `DEFINES_MODULE: NO`). Recommended: stay
   with Swift's `Atomic`, with the rule written and the gate added, unless
   part 1 finds a call or a different instruction.
8. The lock type: a small struct of two pointers, the platform mutex and
   the separately allocated state (never the lock inside the struct it
   guards), with `withLock { (inout State) in ... }` and a wait on a
   condition that hands the state back in. Tried on `errorsLock` (7 sites
   in 3 files) or `hostLock` (7 in 2). It is clean under ThreadSanitizer,
   adds no retain or release, and its closure inlines (read the
   disassembly of one site).
9. Nothing in this module changes a protocol, a lock's scope, the order of
   two operations, a wait or a bound. A wrapper that would have to (a
   timed wait whose Darwin form has no plain equivalent) is listed and
   left as it is behind the module's interface.

## Parts

1. **Measure only.** Nothing of the core changes in this part.
   - The inventory as a table per file and per call, made by a script that
     is kept, so that the same script counts again at the end.
   - The disassembly of `interpret` and of every function `just arc-check`
     names, saved as the baseline (the `-enable-testing` release build the
     check uses), on the PATH toolchain and on Xcode's.
   - The aligned A/B of the starting commit against itself
     (`scripts/ab.sh`), for the spread of every kernel at 1 and 8 workers.
     The bar's speed clause is written from this spread, in a file, before
     any change (`rule.txt`, copied with its time).
   - The atomics: the instructions each of the 18 sites compiles to today,
     on both toolchains; the `MemoryLayout` facts; whether any site is a
     call.
   - The lock for C chosen, with its sites listed, and the rule for
     "spread it later or not" written before any number.
   - The `unsafe` count from a clean build.
2. **Platform: locks, conditions, threads.** The largest part by sites.
3. **Platform: clock, priority, sleep, telemetry.**
4. **Platform: memory, native loading, files, digest.**
   After each of 2 to 4: a commit, the disassembly diff against the
   baseline, `just arc-check`, `just ios-check`, the VM tests once.
5. **Atomics**: the accessors, the rule, the probe functions and the gate.
6. **The lock type** on the one lock, with its test.
7. **The source tests**, `check-tier.sh`'s list and its test, the counts
   again, the gates.

If the clock runs short, parts 5 and 6 are whole modules of their own and
may be left out; say so and hand back parts 1 to 4 and 7 complete. A part
is never left half done.

## Tests

- The import rule: a test reads every file under `Sources/KajoVM` and
  fails on an `import Darwin`, `import MachO` or `import CommonCrypto`
  outside `Platform/`, and on a Darwin call by name from the inventory's
  list outside it. Its broken variant plants one.
- The atomics rule: a test fails on `assumingMemoryBound(to: Atomic<`
  outside the one file. A test asserts the `MemoryLayout` facts. The
  probe functions' instruction shapes are asserted by `just arc-check`;
  its broken variant is a probe whose expected shape is wrong, which must
  fail the script.
- The lock type: mutual exclusion under contention from several threads
  (a count that must come out exact), a wait and a signal, and the same
  under ThreadSanitizer with the twelve busy loops. Its broken variant
  leaves the lock out of `withLock` and must fail the count or be a
  sanitizer report (say which; a sanitizer-only variant is run by hand).
- No existing test changes except for a renamed call. A test that must
  change for another reason is listed with why.

## The bar

1. `interpret` and the functions `just arc-check` covers are identical
   instruction for instruction to the baseline, or each difference is
   listed with its cause. `just arc-check` passes on both toolchains.
2. The aligned A/B against the starting commit is inside the
   base-against-base spread of part 1 on every kernel at 1 and 8 workers,
   under the rule written in part 1.
3. No `import Darwin`, `import MachO` or `import CommonCrypto` outside
   `Platform/`; the test fails on a planted one.
4. One file names `assumingMemoryBound(to: Atomic<`; the rule is written
   there; the gate fails on a wrong shape.
5. `just ios-check` and `just apps` pass with 0 warnings.
6. The `unsafe` count before and after, from clean builds, with the
   difference explained.
7. ThreadSanitizer: 0 reports, the lock type's test included.
8. The core tier passes on the final code commit. The matrices' bar
   columns (`shell-report.py --bar`) are read beside the last weekly
   run's, every column.
9. Each starting position is answered, right or wrong.

## Rules of the house

Lessons of `AGENTS.md` this module leans on. Read each before the part it
governs.

- "A slow path called from the interpreter loop must be one out-of-line
  call with nothing of the current instruction live across it."
- "A lock inside the struct it guards is a Swift exclusivity race to
  ThreadSanitizer"; "that struct must hold pointers to separately
  allocated sub-states, one per lock."
- "Incremental builds hid 82 unmarked unsafe constructs": count from a
  clean build.
- "`just arc-check` depends on the toolchain": run the gates on the
  toolchain first on PATH and say which.
- "Placement decides single A/Bs even with the alignment flags": before
  attributing a slowdown to code, diff the disassembly.
- "For an A/B of two binaries, build both with the alignment flags."
- "A rule's clause is no tighter than the measurement's own spread."
- "Twenty-four instructions in the dispatch loop are enough to move its
  registers."
- "The tier's A/B table is read when every gate passed."
- "The toolchains differ on which Darwin calls are unsafe": a line that
  adds or moves a Darwin call is typechecked with `just ios-check` and
  `just apps` before the long run.
- "A check runs in the mode the product builds in."
- "The compiler does not merge atomic loads."
- "Inlining moves ARC": anything that allocates Swift objects stays out of
  line from the paths the check covers.
- "ThreadSanitizer does not intercept `vm_allocate`": reserve with `mmap`.
- "`mach_vm.h` is unsupported in the iOS SDK."
- "A QoS override is worth what the process's ceiling lets it be."
- "A changed gate script is run once on its own before the gate run."
- "A rule every member of a type must keep is kept by a test that reads
  the source."
- "A file's time is proof of order only until the file is edited."

## Not in this module

- Code for another system, or `#if os(...)` branches for one.
- The seeded scheduler (the next module; it will build on the platform
  module's thread and lock types, so their interface should leave room
  for a second implementation chosen at a VM's start).
- Any change of a protocol, a lock's scope, a wait or a bound.
- Spreading the lock type beyond the one lock.
- `KajoDev`'s, `KajoApp`'s and the shells' Darwin calls.
- The models under `models/`.

## Deliverables

- `Sources/KajoVM/Platform/`, one file per part of starting position 2.
- The atomics' accessors and rule in one file, the probes, the changed
  `scripts/check-hot-path-arc.sh`.
- The lock type and its use on one lock.
- The source tests; `scripts/check-tier.sh` and `check-tier-test.sh` with
  the new core directory.
- `docs/modules/foundations.md`, a section "As built" at its end: the
  inventory before and after, the disassembly diffs, the A/B tables, the
  atomics' instruction table per toolchain, the lock type's numbers, what
  a second system would have to implement (the platform module's
  interface as a list, with the Darwin facility behind each entry and
  whether a plain POSIX one exists), the sentence for `AGENTS.md`.
- Work files in `~/kajo-scratch/foundations/`.

## Open questions

1. Swift's `Atomic` with a written rule and a gate, or a C header
   (positions 6 and 7)? Recommended: Swift's `Atomic`, unless part 1 finds
   a call or a wrong instruction.
2. Which lock carries the lock type's trial? Recommended: `errorsLock`,
   the coldest with the fewest sites.
3. Do the file calls belong to the platform module or stay with the file
   primitives? Recommended: the platform module, so the import rule has
   no exemption.
4. Is Foundation in the core something to remove before a port?
   Recommended: no decision now; the doc counts what is used so the Linux
   module can decide.
5. Is the lock type spread to the other locks? Recommended: decided by the
   rule written in part 1; the owner sees the numbers first.

## As built

Built 2026-11-28 and 29 by the build agent from f16e09c. Work files are
under `~/kajo-scratch/foundations/` (named below relative to it). The PATH
toolchain is swiftly's swift.org 6.4.2 (`/Users/jonikatajamaki/.swiftly/bin`,
with its `clang`); Xcode's is 6.4.2 (swiftlang-6.4.2.1.9) from
`/Applications/Xcode.app` (`part1/env.txt`).

### Part 1: measured, nothing of the core changed

**The inventory** (`scripts/inventory.py`, kept; `part1/inventory-before/`).
A grep of names cannot tell a Darwin call from a method of the same name
(`read`, `close`, `signal`, `free`, `send` are all both in the core), so the
script asks the compiler: it copies `Sources/KajoVM`, removes the OS imports
from every file outside `Platform/`, adds a shim that names the OS types,
and typechecks every file as the primary file in turn. Each "cannot find"
is one use of an OS name in that file; uses of the shimmed types are
counted from the text. At f16e09c: 680 uses in 59 files, 647 of them
Darwin's, MachO's or CommonCrypto's and 33 Foundation's types; 134 names.
By name: `pthread_mutex_unlock` 134, `pthread_mutex_lock` 120,
`clock_gettime_nsec_np` 32, `pthread_cond_broadcast` 20,
`CLOCK_THREAD_CPUTIME_ID` 17, `pthread_mutex_t` 14, `CLOCK_UPTIME_RAW` 12,
`usleep` 11, `pthread_cond_wait` 10, `qos_class_self` 9, `sched_yield` 8,
`thread_info` 6, `memset` 5, `memcpy` 5, `munmap` 5, `memmove` 4, `errno` 4
(`part1/inventory-before/by-name.txt`). Imports: Darwin 68 files,
Foundation 8, MachO 1, CommonCrypto 1, Dispatch 1
(`imports.txt`). The brief's counts by `grep` were right for the lock and
condition calls and the clock; its file-call counts (`close` 6, `read` 4,
`write` 6) counted the core's own methods of those names: the compiler
finds `open` 3, `close` 3, `read` 1, `write` 1. Not in the brief's list:
`memset`, `memcpy`, `memmove`, `memcmp`, `realloc`, `free`, `getpid`,
`errno`, `arc4random_buf`, `mkdirat`, `pthread_main_np`,
`pthread_threadid_np`, `mach_absolute_time`, `mach_timebase_info`,
`mach_port_deallocate`; and `proc_pidinfo` is reached twice through
`@_silgen_name` declarations, which no import rule sees.

**The disassembly baseline** (`scripts/disasm.sh`, `part1/disasm-start-path/`
and `part1/disasm-start-xcode/`): every function of `KajoVM` in the release
`-enable-testing` build `just arc-check` uses, one normalized file per
function (addresses removed, branch targets as symbol and offset), 14 863
functions on the PATH toolchain and 14 911 on Xcode's. `scripts/fndiff.py`
compares two such directories by demangled name, the functions
`just arc-check` names first. The two toolchains differ from each other in
47 of the checked functions and 1 369 others
(`part1/disasm-path-vs-xcode.txt`), so each part is compared with its own
toolchain's baseline. Both clean builds: 0 warnings.

**The aligned A/B of the start against itself** (`part1/ab-base/table.md`,
RUNS=5, 22:46 to 22:50 with Spotlight indexing on the machine): at 1 worker
every ratio 0.996 to 1.004, instructions ratio 1.000; at 8 workers 0.982 to
1.042, instructions 0.999 to 1.003, one side's range up to 28 percent
(storeheavy 270 to 351 ms). The speed clause was written from it at 22:51
(`part1/rule.txt`, copied with its time and hash in `part1/rules-times.txt`):
at 1 worker within 1 +/- 0.010, at 8 within 1 +/- 0.050, every
instructions ratio within 1 +/- 0.005, checksums equal; a row outside the
time clauses with identical disassembly is placement and is said.

**The atomics** (`part1/atomics/`). The 18 sites at f16e09c, by what they
do: the state word (`stateWordAtomic`, and `stateWord`'s load), the header
word (`headerAtomic` in the object memory and in the scavenger), body slots
(`load`, `store`, `storeChecked`, `storeByteChecked`, `storeSlot`,
`storeByte(atState:)`, `wordAtomic`, `setWordAtomic`, `loadAtomic`,
`loadByte`, `storeByte`), a new object's words (`initializeObject`), the
young collector's scan (`scanWords`), the slow peek (`primSlowPeek`) and the
mark bytes (`markAtomic`). The operations made through them: loads relaxed,
acquiring and seq_cst; stores relaxed, releasing and seq_cst; compare-
exchanges (acquiring-and-releasing, seq_cst, releasing with a relaxed
failure); bitwise or and and (the read-only bit). Probe functions with each
operation (`probes.swift`), compiled `-O` with each toolchain for
`arm64-apple-macosx15.0` and `arm64-apple-ios18.0`:

| operation | macOS, both toolchains | iOS, both toolchains |
|---|---|---|
| load relaxed / acquiring / seq_cst | `ldr` / `ldapr` / `ldar` | `ldr` / `ldar` / `ldar` |
| store relaxed / releasing / seq_cst | `str` / `stlr` / `stlr` | the same |
| byte load, byte store | `ldrb`, `ldaprb`, `ldarb`; `strb`, `stlrb` | `ldrb`, `ldarb`; `strb`, `stlrb` |
| compare-exchange relaxed / acq-rel / seq_cst / release | `cas` / `casal` / `casal` / `casl` | `ldxr`/`stxr`, `ldaxr`/`stlxr` loops |
| bitwise or, and | `ldset`, `ldclr` (and `al` forms) | `ldxr`/`stxr` or `ldaxr`/`stlxr` loops |
| post-store check (seq_cst store, seq_cst load) | `stlr` then `ldar` | the same |

No probe is a call on either toolchain or target, and the two toolchains
give the same instructions (`diff` of `path-*.txt` against `xcode-*.txt`).
`MemoryLayout<Atomic<UInt64>>` is size 8, stride 8, alignment 8, as
`UInt64`; `Atomic<UInt8>` 1, 1, 1 (`layout-path.txt`, `layout-xcode.txt`).
The iOS target has no LSE atomics: the compilers take the triple's base CPU
and every read-modify-write is a load-exclusive loop on the phone, though
iOS 18 runs only on cores that have LSE (found, not this module's).

The C candidate (starting position 7, `probes.c`): C11 `_Atomic(uint64_t)`
over the same addresses compiles with Xcode's clang to the same
instructions on both targets (`c-macosx.txt`, `c-iphoneos.txt`). It would
cost a C target in the package and a module map in the four prebuilt
frameworks (`DEFINES_MODULE: NO`), and buys no instruction. Part 1 found no
call and no different instruction, so open question 1 goes to Swift's
`Atomic` with the rule and the gate (recommended).

**The lock for part 6**: `errorsLock` (open question 2 as recommended). Its
sites at f16e09c: the field (`Workers/VMState.swift:57`), its allocation
and free (`Workers/VM.swift:67`, `:259`), and two lock pairs: the reader
`VM.error(of:)` (`Workers/VM.swift:345`) and the writer in
`Workers/Run.swift:97`. The rule for spreading the type was written before
any number (`part1/lock-rule.txt`, 22:44, with its hash).

**The `unsafe` count** (`scripts/unsafe-count.py`, code only, comments and
strings removed): 6 333 `unsafe` expressions and 36 `@unsafe` declarations
in `Sources/KajoVM` (`part1/unsafe-start.txt`); 0 warnings in both clean
release builds.

### Part 2: locks, conditions, threads

`Platform/Locks.swift`: `PlatformMutex` and `PlatformCondition`, each one
pointer to a separately allocated pthread object (the word the structs
held before), with `lock`, `unlock`, `tryLock`, `wait`, `signal`,
`broadcast` as `@_transparent` calls of the one pthread function each
replaced, and the timed wait (`wait(_:relativeNs:)`, Darwin's relative
form, behind the interface); `makeMutex`, `makeCond`, `freeMutex`,
`freeCond` moved here; `PoolLock` for the object memory's
`os_unfair_lock` (used in part 4). `Platform/Threads.swift`:
`PlatformThread` (one `pthread_t`, so `PlatformThread?` is one word as
`pthread_t?` was) with `create(priority:arg:entry:)`, `join`, `port`,
`fromPort`; `ThisThread` with `port()`, `isMain`, `id()`.
`Platform/Priority.swift`: `ThreadPriority` and `ThreadPriorityOverride`.
The 254 mutex calls, 35 condition calls, the three thread creations and
joins, the four thread fields and the timed wait now use them
(`scripts/convert.py locks`, then three edits by hand). `lockCounted`
stays in `Workers/VMState.swift`: it counts with the VM's counters and is
not the platform's.

Starting position 2 was wrong in one detail: `ThreadPriority` is a struct
of one `UInt32`, not an enum. The first build used an enum, and the
disassembly diff showed 48 of the checked functions changed, every one by
a field offset 8 lower (`ldrb w8, [x0, #0x1ba]` became `#0x1b2` in
`pollAndSend`): `YoungConfig.collectorQoS` held a four-byte `qos_class_t`
and the enum took one byte, which moved every later field of `VMConfig`
and so of `VMState`. As a four-byte struct with the six classes as static
members, nothing moves. A thread made by `create` is no longer given a
stack size: no thread of the core sets one.

Order of operations: `PlatformThread.create` initializes and destroys the
attribute object around `pthread_create` inside itself, so the attribute's
destroy now comes before the creator stores the handle (it came after),
and the young collector's attribute is made after its `started` flag is
set under the safepoint lock (it was made before). Neither the attribute
nor the handle is read by another thread at that point; no protocol order
changed.

Checks (`part2/`): the disassembly against the start's (`fndiff-path.txt`):
**0 of the checked functions differ**; of the rest, 31 changed, 71 added,
1 removed: the thread creations and joins now inlined from
`PlatformThread.create` into `VM.start`, `startMarkerThread` and
`startYoungCollector`; the close wait's timed wait; `makeMutex` and the
other helpers, `lockCounted` and the thread fields' accessors under new
mangled names (their types changed); host functions of `MarkingHost` and
`RelocationHost` with two blocks swapped (`finalMark`, `stepCopy`: the
same instructions, the `nil` test of the thread field compiled the other
way round). `fndiff.py` ignores three things that are not code: the symbol
objdump prints after an unrelocated `adrp` page (whatever symbol sits at
that offset of the object), local label numbers (`lCPI424_0`), and a
function's own name in its branches. `just arc-check` passes
(`arc-check-path.txt`); `just ios-check` 0 warnings, 0 errors; the whole
suite through `scripts/test-bundles.sh` passes, 486, 3, 2, 178 and 39 tests
(`tests.out`). The part 2 commit was rebuilt from a replay of its edits on
part 1's commit and its disassembly compared with the tested build's:
identical, 0 changed functions (`fndiff-replay-vs-tested.txt`), because the
working tree had part 3's edits by then.

### Part 3: clock, priority, sleep, telemetry

`Platform/Clock.swift`: `ticks()`, `nanoseconds()`, the timebase and its
conversions (moved whole from `Workers/Worker.swift`), and `Clock.uptimeNs`,
`threadCPUNs`, `wallNs`, each `@_transparent` over
`clock_gettime_nsec_np` with its clock. `Platform/Sleep.swift`:
`Sleep.microseconds` and `Sleep.yield`. `Platform/Priority.swift` (part 2's
file) is used now: the stopper's raise, the marker's own QoS, the
allocation stall's override of the marker thread, the QoS the threads
store for the logs. `Platform/Telemetry.swift`: `ThreadTelemetry.sample`
(CPU time, priorities, run state by port), `threadID`, `counts` (the
private `proc_pidinfo` flavor), and `CoreTime` and `thermalStateNow`
moved whole from `Marking/FinalMarkRecord.swift`, which imports nothing
now; the two `@_silgen_name("proc_pidinfo")` declarations are one, in
this file. Thirty-one clock reads, eleven sleeps, eight yields, seven QoS
reads by `scripts/convert.py clock`; the five `thread_info` blocks, the
override and the QoS sites by hand. `VM.workerQoS(_:)` and
`VM.youngCollectorQoS` answer a `ThreadPriority` (starting position 4):
two tests changed only the constants they compare with
(`QOS_CLASS_USER_INITIATED` to `.userInitiated`, `QOS_CLASS_UNSPECIFIED`
to `.unspecified`; `SafepointTests.swift`, `YoungCollectionTests.swift`).

The disassembly against the start's (`part3/fndiff-path.txt`): **one checked
function differs, `markerPoll`**, through `applyWantedQoS` inlined into it.
The start chose between the two QoS constants with two `csel`s (Darwin's
constants reach the optimizer as opaque values); with `ThreadPriority`'s
constants known, the optimizer threads the `want` test into two branches,
each with its constant and counter offset (36 instructions either way, one
fewer on the path taken). It is the marker thread's poll, not a mutator's
path; nothing it reads or orders changed. Making the constants computed
`@_transparent` properties, as Darwin's are imported, did not change it
(`part3-staticlet/` is the first build, with stored constants). Of the
rest, 42 changed (the part 2 list, `stallForCollector` with the override
through the type, `markerLoop` with `applyWantedQoS`, `CoreTime.now` and
the instructions counters in their new file), 91 added, 3 removed:
`CoreTime.now` moved to `Telemetry.o`, `qos_class_t`'s metadata accessor
is no longer needed, and `Worker.make` is not gone: with the clock moved
out of `Worker.swift` it sits at offset 0 of its object, where objdump
names the section's first label (`ltmp0`) instead of the function, so the
script cannot pair it. `just
arc-check` passes; `just ios-check` 0 warnings, 0 errors; the whole suite
passes, 486, 3, 2, 178 and 39 tests (`part3/tests.out`). The first run, on
the stored constants (`part3-staticlet/tests.out`), failed one test that is
not this module's and is known thin,
`ToolsTests.aClassDefinedIntoATagFromTheBrowserMovesWithItsTag`
("tagProbeRemoved never held ... ClassDefinitionError: the Process 37
holds ToolsTagProbe on its stack (DevSession>>[])"); it passed in the run
above.

### Part 4: memory, native loading, files, digest

`Platform/Memory.swift` is `ObjectMemory/VirtualMemory.swift` moved whole
(plain `mv`; `ReservationProbe`, `reserve`, `reserveTwice` with the double
mapping, the releases), with the memory entry handed out as
`MemoryObject` (a `UInt32`, which `mach_port_t` is) instead of a Mach type
(`BlockHeap.memoryEntry`), and three additions: `VirtualMemory.adviseFree`
(`madvise(MADV_FREE)`, the nursery region's release), `Bytes.set`, `copy`,
`move`, `compare` (`memset`, `memcpy`, `memmove`, `memcmp`, 14 sites, each
`@_transparent`) and `CHeap.reallocate` and `free` (the two raw arrays that
grow with `realloc`). `PoolLock` (part 2's file) replaces the object
memory's `os_unfair_lock_t`. `Platform/NativeLoading.swift`: `dlopen` and
`dlsym` with the loader's message, and the main executable's section
(`_dyld_get_image_header`, `getsectiondata`); `NativeModule.load` and
`linkedInMainImage` call them and their messages are unchanged.
`Platform/Files.swift`: what the file primitives need, as operations on
paths and plain `Int32` descriptors opened and closed inside one function
of the caller (`isLink`, `makeDirectory(_:in:)`, `realPath`, `rename`,
`remove`, `randomWord`, `createExclusive`, `openForReading`, `write`
answering whether a failure was an interruption, `read`, `close`); each
keeps the exact system call, flags and `errno` reading of the code it
replaced (open question 3 as recommended: the file calls belong to the
platform module, so the import rule has no exemption).
`Platform/Digest.swift`: `Digest.sha256` (CommonCrypto), used by
`nativeDigest`. Then `import Darwin`, `import MachO` and `import
CommonCrypto` were removed from every file outside `Platform/`; the files
compile without them because nothing outside `Platform/` names Darwin any
more (the compiler sees no Darwin in a file that does not import it,
`part1` probe `work/leak/`); the eight Foundation files still could, and
part 7's test reads them.

The disassembly (`part4/fndiff-path.txt`): only `markerPoll` (part 3)
differs of the checked functions. A first build differed in 20 more
(`part4/fndiff-path-before-lines.txt`), each in one instruction:
`mov w8, #22` became `#20` before a trap. It was the line number of the
`fatalError("out of memory")` in `RawArray.reserve` and in the entry
stash's `reserve` (Generations.swift), inlined into the scavenger, the
marker and the collectors: removing `import Darwin` and its blank line
moved every line of the two files up by two. Each file's first line is now
a comment that names where its C heap calls went, and the code is the same
as the start's. Of the rest, 77 changed (the same line-number immediates
in functions the check does not name, the native loading and file
primitives through their new calls), 140 added, 4 removed. `just
arc-check` passes, `just ios-check` and `just apps` 0 warnings (a
line that moves a Darwin call, so `apps` ran here and not only in the
tier), the suite passes, 486, 3, 2, 178 and 39 tests (`part4/tests.out`,
built before the two comment lines, which change only those line
numbers).

### Part 5: the heap words' atomics

`ObjectMemory/HeapAtomics.swift` is the one file that binds raw memory to
`Atomic`: `atomicWord(_:)` and `atomicByte(_:)`, `@_transparent`, and the
rule (the file's header): what Swift promises (the layout) and what it
does not (no document allows the mix of plain and atomic access, so the
gate checks the instructions instead), the ordering of each accessor and
why, and every place a plain access to the same memory is allowed (the
world stopped; memory not yet published; byte bodies, which no collector
reads), with the rule that a new plain access names its case there in the
same commit. All 18 sites go through the two functions: the 13 in
`ObjectMemory.swift` by a regular expression (9 words, 4 bytes), the five
others by hand (`primSlowPeek`, `scanWords`, `initializeObject`,
`markAtomic`, `Scavenger.headerAtomic`), each keeping its line count so no
trap's line number moves. Starting position 6 was right on the layout and
the instructions and wrong in one detail: the five sites did not get
accessors of their own beside the 13; every site, the 13 included, calls
the two binding functions, which is the smaller change and leaves one file
naming `assumingMemoryBound(to: Atomic<`.

Fifteen probe functions in the same file, one per operation the core makes
on a heap word (loads relaxed, acquiring, seq_cst; stores relaxed,
releasing, seq_cst; byte load and stores; compare-exchange relaxed,
acquiring-and-releasing, seq_cst; bitwise or and and; the post-store
check's seq_cst store then load). `scripts/check-hot-path-arc.sh` has a
fourth check: it disassembles each probe from its `-enable-testing` object
and compares its mnemonics with the shape the rule names (`ldr ret`,
`ldapr ret`, `ldar ret`, `str ret`, `stlr ret`, `ldrb ret`, `strb ret`,
`stlrb ret`, `mov cas cmp cset ret`, `mov casal cmp cset ret`, `ldset ret`,
`mvn ldclr ret`, `stlr ldar ret`); a different shape or a missing probe
fails the script. The probes are internal and called by nothing, so a
plain release build strips them.

Checks (`part5/`): the disassembly against the start's: only `markerPoll`
of the checked functions differs (part 3); 77 other functions changed (as
part 4) and 156 added (the probes and their thunks among them).
`just arc-check` passes with the 15 shapes on the PATH toolchain
(`arc-check-path.txt`) and on Xcode's (`arc-check-xcode.txt`, run with
`/usr/bin` first on PATH, `swiftlang-6.4.2.1.9`). The broken variant, a
copy of the script expecting `ldar ret` for the relaxed load
(`broken/arc-check-wrong-shape.sh`), fails: "atomicProbeLoadRelaxed(_:)
ldr ret (expected ldar ret)", "FAIL: atomicProbeLoadRelaxed(_:) is not the
shape the heap words' rule names", exit status 1
(`broken/arc-check-wrong-shape.txt`). `just ios-check` 0 warnings; the
suite passes, 486, 3, 2, 178 and 39 tests (`part5/tests.out`).

### Part 6: the lock type on one lock

`LockedState<State>` (`Platform/Locks.swift`): the state in lines of its
own (`lined`) and a `PlatformMutex`, two words, state first;
`withLock { (inout State) in ... }`, and `withLock(waitingOn:until:_:)`,
which waits on a condition with the lock held until a predicate over the
state holds, handing the state in again after every wake, then runs the
body. It is `@unsafe`: it is freed by hand, and a body can still let the
state escape or take the lock again. Starting position 8 was right; the
wait takes a predicate rather than handing out a waiter, so no second
access to the state can overlap the body's.

On `errorsLock` (open question 2 as recommended): `VMState.errors` is a
`LockedState<ErrorLog>` in the place the pointer and the mutex were (the
same two words at the same offsets, 0x298 and 0x2a0: the disassembly of
every other function that reads `VMState` is unchanged); the writer in
`recordError` and the reader `VM.error(of:)` take it through `withLock`
(each keeping its line count, so no trap's line number in `Run.swift`
moves), and the VM's destroy frees it (its mutex before the other five
now, at the same point of the destroy, with no thread left).

The rule of part 1 (`part1/lock-rule.txt`), item by item:
- S1, the closure inlines: both converted functions call exactly what they
  called before (`pthread_mutex_lock`, `pthread_mutex_unlock`, the
  dictionary's lookup, `enter`/`leave`; no closure thunk, no added retain,
  release or allocation), in 81 and 106 instructions against 78 and 105:
  the two words are loaded up front as one value
  (`part6/S1-sites.txt`, against part 5's build). Holds.
- S2, the tests (`Tests/KajoVMTests/Workers/LockedStateTests.swift`):
  eight threads released at a gate, a hundred thousand `withLock`
  increments each, "locked-state count=800000 expected=800000"; a waiter on
  the condition sees the state it waited for, "locked-state wait seen=41
  count=42" (`part6/tests/plain.vm.txt`). Under ThreadSanitizer with twelve
  busy loops: part 7. Holds in the plain build.
- S3, the uncontended cost (`part6/bench/`, `Locks.swift` itself compiled
  `-O -wmo` with a benchmark of 10 000 000 lock-add-unlock rounds, five
  interleaved runs a side): raw pthread pair median 5.655 ns a round
  (5.599 to 6.287), `withLock` 5.606 ns (5.587 to 5.835); the medians differ
  by 0.048 ns against the larger range, 0.689 ns. The two loops are the
  same instructions (`bl pthread_mutex_lock; ldr; add; str; bl
  pthread_mutex_unlock`). The load average read 17.9 at the start, from the
  suite that had just ended. Holds.
- S4, the broken variant: below.
- S5: each converted site reads with one `unsafe` where it had three, and
  no lock is held across anything it was not held across before. Holds.

The broken variant (S4), run by hand from a copy of the tree with the lock
left out of `withLock` (`broken/Locks-no-lock.swift`, `KAJO_BROKEN_LOCKED_STATE`
in its comment, never committed): the count fails, "locked-state
count=125150 expected=800000", "Expectation failed: count == threads *
rounds" (`broken/locked-state-no-lock.txt`); the wait test, whose overload
keeps its lock, passes. A failing check, not only a sanitizer report.

The rule's verdict: S1 to S5 hold (S2's sanitizer run is part 7's), so the
recommendation is to spread the type to the other locks, a later module
(open question 5); the owner decides.

Checks (`part6/`): the disassembly against the start's: only `markerPoll`
of the checked functions differs; `just arc-check` passes, `just
ios-check` 0 warnings; the suite passes, 488 (the two new tests), 3, 2, 178
and 39 tests (`part6/tests.out`).

### Part 7: the source tests, the tiers, the counts

`Tests/KajoVMTests/PlatformRuleTests.swift` reads every file of
`Sources/KajoVM`:
- `noOperatingSystemCallOutsideThePlatformModule`: outside `Platform/`, no
  `import Darwin`, `MachO`, `CommonCrypto`, `Glibc`, `Musl`, `WinSDK` or
  `ucrt`; no `Darwin.`; no `@_silgen_name`; no name of `platformOnlyNames`
  (the inventory's 134 names less the ones the core declares itself, such
  as `read`, `close`, `free`, `signal`, `index`, plus the counting build's
  five) used other than after a `.`; and Foundation or Dispatch only in
  the files of `foundationFiles`, each with what it uses. Comments and
  string literals are removed first. "platform-rule files=121 platform=11
  findings=0 foundation=8".
- `oneFileBindsHeapWordsToAtomic`: `assumingMemoryBound(to: Atomic<` in
  `ObjectMemory/HeapAtomics.swift` only. (`bindMemory(to: Atomic<...>)`,
  five sites binding freshly allocated side tables, is not the rule's
  case: that memory is never used as plain integers.)
- `anAtomicIsLaidOutAsItsInteger`: the `MemoryLayout` facts.
- `thePlantedViolationsAreFound`: the scan over planted lines.
It is a text rule: a file that imports Foundation could still call a
Darwin function by a name the list lacks. The files without Foundation
are kept clean by the compiler, which shows them no Darwin at all.

The test found what the inventory had not: `Interpreter/OpcodeCounts.swift`,
compiled only into the opcode-counting build (`-DKAJO_COUNT_OPCODES`, no
product), calls `mmap`, `atexit`, `getenv`, `fopen`, `fputs` and `fclose`;
part 4 had removed its `import Darwin`, so the counting build did not
compile from part 4's commit until this part. They go through
`Platform/Environment.swift` (`Environment.value`, `atExit`, `append`) and
`VirtualMemory.reserve`; the counting build typechecks again
(`scripts/tc-count.py`: 0 errors, 0 warnings). The inventory's typecheck
reads the default build only; `#if` branches of the core are three
(`KAJO_COUNT_OPCODES`, `KAJO_NO_POST_STORE`, `DEBUG && !KajoAppBuild`), and
only the first calls the system.

Its broken variant, run from a copy (`broken/platform-rule-planted.txt`):
`import Darwin` planted in `Workers/Poll.swift`, `usleep(1)` in
`Shell/Shell.swift` (a Foundation file, so it compiles) and a second
`assumingMemoryBound(to: Atomic<` in `Poll.swift`: "Workers/Poll.swift:
import Darwin: an operating-system name outside Sources/KajoVM/Platform/",
"Shell/Shell.swift: usleep: func plantedSleep() { usleep(1) }: ...",
"files that bind raw memory to Atomic: [\"ObjectMemory/HeapAtomics.swift\",
\"Workers/Poll.swift\"]", 2 of 4 tests failed.

`scripts/check-tier.sh` names `Platform` among the core directories (its
header and `classify`); `scripts/check-tier-test.sh` expects the core tier
for `Sources/KajoVM/Platform/Locks.swift` and for an `X.swift` in every core
directory, `Native` and `Platform` added to its loop. The script alone on
`Sources/KajoVM/Platform/Locks.swift`: "tier: core"
(`part7/check-tier-platform-dryrun.txt`); its test: "check-tier-test: 139
checks, ok" (`part7/check-tier-test.txt`).

The changed and new test files under ThreadSanitizer with twelve busy
loops (`scripts/tsan-loaded.sh`, `part7/tsan-loaded.txt`): every test of
`SafepointTests.swift` and `YoungCollectionTests.swift`, `LockedStateTests`
and `PlatformRuleTests`, 39 tests passed, 0 sanitizer reports
("locked-state count=800000 expected=800000", "locked-state wait seen=41
count=42"). The twelve loops were started and killed by pid.

**The inventory after** (`part7/inventory-after/`): 0 uses of a Darwin,
MachO or CommonCrypto name outside `Platform/` (647 at the start); 32 uses
of Foundation's types in 8 files (33 in 9; `FinalMarkRecord.swift` no
longer imports Foundation). Imports: Darwin in 10 files, all in `Platform/`;
MachO 1 and CommonCrypto 1, in `Platform/`; Foundation in 7 files outside
`Platform/` and in `Platform/Telemetry.swift`; Dispatch in 1.

What each Foundation file uses (open question 4: no decision now; the test
keeps the list honest): `Headless.swift` `String(format:)`, `FileManager`,
`Data` (the run line and its files); `Loader/FuzzEntry.swift`
`FileManager`, `Data`, `Date`, `ObjCBool` (the fuzz driver's corpus);
`ObjectMemory/Snapshot.swift` and `Processes/SavedProcesses.swift` `Data`
and `URL` (an image file read and written whole); `Shell/CloseWait.swift`
`FileHandle`, `Data` (the close trace); `Shell/Shell.swift` `NSLock`,
`FileManager`, `FileHandle`, `Data`, `ProcessInfo`; `Shell/TranscriptLine.swift`
`JSONSerialization`, `Data`; `Processes/External.swift` Dispatch's
`DispatchQueue` and `DispatchTime` (the Delay timers);
`Platform/Telemetry.swift` `ProcessInfo.thermalState`. All of these exist
in swift-corelibs-foundation; `thermalState` and `String(format:)` with
`%f` are the ones to check first on another system.

**The disassembly at the end** (clean builds, `part7/disasm-path/`,
`part7/disasm-xcode/`): against each toolchain's start, one checked
function differs, `markerPoll`, the same two-branch form on both
toolchains (part 3); 86 other functions changed, 175 added, 13 removed
(the old `VMState.init` and `errorsLock` accessors, `CoreTime.now` moved,
`Worker.make` at an object's offset 0). A third form of the QoS choice
(`ThreadPriority(rawValue: want ? ... : ...)`, built in a copy) gave the
same branches; it stays as it is.

**The `unsafe` count** (`part7/unsafe-after.txt`, against
`part1/unsafe-start.txt`; both clean release builds 0 warnings on both
toolchains): 6 379 `unsafe` expressions (6 333) and 42 `@unsafe`
declarations (36). The six new declarations are `PlatformMutex`,
`PlatformCondition`, `PoolLock`, `PlatformThread`,
`ThreadPriorityOverride` and `LockedState`, each over a raw pointer whose
lifetime is kept by hand. Of the expressions, `Platform/` holds 111 (each
wrapper has its own, and `Memory.swift` brought `VirtualMemory`'s with it);
the rest of the core lost 65: the call sites keep their `unsafe` because
the types are `@unsafe`, and lose it where several lines became one call
(the thread creations, the five `thread_info` blocks, `CC_SHA256`, the
error log's lock pairs).

### What a second system would have to implement

The platform module's interface, internal to `KajoVM`, with the Darwin
facility behind each entry and whether a plain POSIX one exists:

| entry (file) | Darwin | POSIX or portable |
|---|---|---|
| `PlatformMutex` lock, unlock, tryLock; `makeMutex`, `freeMutex` (Locks) | `pthread_mutex_*` | yes |
| `PlatformCondition` wait, signal, broadcast; `makeCond`, `freeCond` | `pthread_cond_*` | yes |
| `PlatformCondition.wait(_:relativeNs:)` | `pthread_cond_timedwait_relative_np` | no: `pthread_cond_timedwait` with an absolute deadline (a monotonic clock through `pthread_condattr_setclock`) |
| `PoolLock` | `os_unfair_lock` | no: a `pthread_mutex` (or a spin lock) |
| `LockedState` | (built on `PlatformMutex`) | nothing per system |
| `PlatformThread.create(priority:arg:entry:)`, `join` (Threads) | `pthread_create`, `pthread_attr_set_qos_class_np`, `pthread_join` | the thread yes; the priority no (Linux: `sched_setattr`, nice, or nothing) |
| `PlatformThread.port`, `fromPort`, `ThisThread.port()` | Mach thread port (`pthread_mach_thread_np`, `pthread_from_mach_thread_np`) | no: a thread id (`gettid`) and a table from id to thread |
| `ThisThread.isMain`, `ThisThread.id()` | `pthread_main_np`, `pthread_threadid_np` | no: Linux `gettid() == getpid()`, `gettid` |
| `ThreadPriority.current`, `currentRaw`, `setCurrent` (Priority) | `qos_class_self`, `pthread_set_qos_class_self_np` | no |
| `ThreadPriorityOverride.start`, `end` | `pthread_override_qos_class_*_np` | no |
| `ticks()`, `timebase`, `ticksToNs`, `nsToTicks` (Clock) | `mach_absolute_time`, `mach_timebase_info` | `clock_gettime(CLOCK_MONOTONIC)` with a 1/1 timebase |
| `nanoseconds()`, `Clock.uptimeNs` | `clock_gettime_nsec_np(CLOCK_UPTIME_RAW)` | `clock_gettime(CLOCK_MONOTONIC)` (stops in suspend on Linux, as UPTIME_RAW) |
| `Clock.threadCPUNs`, `Clock.wallNs` | `CLOCK_THREAD_CPUTIME_ID`, `CLOCK_REALTIME` | yes |
| `Sleep.microseconds`, `Sleep.yield` (Sleep) | `usleep`, `sched_yield` | yes (`nanosleep` for `usleep`) |
| `ThreadTelemetry.sample(port:)`, `threadID(port:)` (Telemetry) | `thread_info` | no: `/proc/self/task/<tid>/stat`, `pthread_getcpuclockid` |
| `ThreadTelemetry.counts`, `CoreTime.now` | `proc_pidinfo(PROC_PIDTHREADCOUNTS)`, private | no: `perf_event_open` on Linux, nothing per core type |
| `thermalStateNow` | Foundation `ProcessInfo.thermalState` | no |
| `VirtualMemory.reserve`, `release` (Memory) | `mmap`, `munmap` | yes |
| `VirtualMemory.reserveTwice`, `releaseTwice` (the alias of ADR 0007) | `mach_make_memory_entry_64`, `vm_map`, `mach_port_deallocate` | no: `memfd_create` or `shm_open`, then `mmap(MAP_FIXED)` twice |
| `VirtualMemory.adviseFree` | `madvise(MADV_FREE)` | Linux has `MADV_FREE`; POSIX's `posix_madvise` has none |
| `Bytes.set`, `copy`, `move`, `compare`; `CHeap.reallocate`, `free` | C library | yes (C standard) |
| `NativeLoading.open` (NativeLoading) | `dlopen`, `dlsym`, `dlerror` | yes |
| `NativeLoading.mainImageSection` | `_dyld_get_image_header`, `getsectiondata` | no: an ELF section through `dl_iterate_phdr`, or a linker symbol |
| `PlatformFiles` (Files) | `lstat`, `open` with `O_NOFOLLOW`/`O_DIRECTORY`/`O_EXCL`, `mkdirat`, `realpath`, `rename`, `unlink`, `read`, `write`, `close`, `errno` | yes |
| `PlatformFiles.randomWord` | `arc4random_buf` | glibc 2.36 and later; else `getrandom` |
| `Digest.sha256` (Digest) | CommonCrypto `CC_SHA256` | no: any SHA-256 (the same bytes) |
| `Environment.value`, `atExit`, `append` (Environment) | `getenv`, `atexit`, `fopen`/`fputs`/`fclose` | yes (C standard) |

A second implementation chosen at a VM's start (the seeded scheduler's
need, brief "Not in this module") would replace `PlatformMutex`,
`PlatformCondition` and `PlatformThread`; the types are structs of one
pointer each today, so that module decides whether they become a protocol,
a function table or a build-time choice.

### Starting positions, answered

1. Right, with one listed difference: `interpret` and every function
   `just arc-check` names are identical instruction for instruction but
   `markerPoll` (part 3, on both toolchains). On the way, three things
   that would have moved the checked code and were kept from doing so: an
   enum priority (moved `VMConfig`'s fields), trap line numbers (the
   removed import lines), and the line counts of the edited functions.
2. Right as a list, with two changes: no thread is made with a stack size
   (none of the core's is), and an eleventh part, **Environment**, for the
   counting build's `getenv`, `atexit` and file append. Memory moved whole
   as `Platform/Memory.swift`.
3. Right: `import Darwin`, `MachO` and `CommonCrypto` appear only under
   `Platform/`, and `PlatformRuleTests` keeps it so. Foundation stays in
   7 files and Dispatch in 1, with the use of each listed.
4. Right, with one deviation: `ThreadPriority` is a four-byte struct, not
   an enum, for the layout. A thread is `PlatformThread`, a time a
   `UInt64`, a memory entry `MemoryObject` (`UInt32`); the Darwin types are
   stored only inside `Platform/` (as internal fields, which the module's
   other files could read but cannot use without importing Darwin).
5. Right: `check-tier.sh` and its test name `Platform`; the sentence for
   `AGENTS.md` is below.
6. Right on the layout, the instructions and the absence of calls; the
   iOS target compiles every read-modify-write to a load-exclusive loop
   (no LSE), which the brief did not say. Wrong on the shape of the
   change: every site calls `atomicWord` or `atomicByte` in place of new
   accessors for the five.
7. Right as the alternative: C11 atomics compile to the same instructions
   on both targets and would cost a C target and the frameworks' module
   maps. Not taken (open question 1 as recommended).
8. Right: two pointers, state first, `withLock`, a wait that hands the
   state back in (as a predicate), clean under the sanitizer, no retain or
   release, the closure inline (S1).
9. Right: no protocol, lock scope, order, wait or bound changed. Two
   orders inside thread creation moved (the attribute object's setup and
   destroy, part 2), and the error log's mutex is freed before the other
   five at the VM's destroy; neither is read by another thread. The timed
   wait stays a relative wait behind `wait(_:relativeNs:)`.

### The sentence for AGENTS.md's Verification

"Since the core's foundations (2026-11-29, `docs/modules/foundations.md`)
`Sources/KajoVM/Platform/` is a core directory (`check-tier.sh`,
`check-tier-test.sh`), and `just arc-check` also asserts the instructions
of the heap words' atomics (the probes in `ObjectMemory/HeapAtomics.swift`)
on the toolchain it runs on."

### The aligned A/B against the start

`scripts/ab.sh f16e09c` on 833fe3f, RUNS=5, 00:14 to 00:18 on 2026-11-29,
nothing else running (`part7/ab-final/table.md`, raw lines in `bench.txt`):

| kernel | 1 worker | 8 workers | instructions (1, 8) |
|---|--:|--:|--:|
| alloc | 1.001 | 0.983 | 1.000, 1.001 |
| arith | 1.000 | **0.947** | 1.000, 0.998 |
| fib | 0.997 | 0.994 | 1.000, 1.000 |
| ivars | 1.002 | 0.985 | 1.000, 0.999 |
| sends | 0.997 | 1.026 | 1.000, 1.000 |
| st-closures | 0.999 | 1.040 | 1.000, 1.001 |
| st-ivars | 0.999 | 1.020 | 1.000, 1.001 |
| st-sends | 0.999 | 0.973 | 1.000, 0.999 |
| storeheavy | 1.000 | 0.969 | 1.000, 1.000 |

Under the rule written before it (`part1/rule.txt`): C1 met (1 worker 0.997
to 1.002, within 1 +/- 0.010); C3 met (instructions 0.998 to 1.001, within
1 +/- 0.005); C4 met (checksums the same on every row). **C2 not met on one
row: arith at 8 workers, 0.947, outside 1 +/- 0.050 on the fast side.** The
rule reads such a row against the disassembly: `interpret` and every
checked function but `markerPoll` (the marker thread's poll) are identical
instruction for instruction, the instructions ratio is 0.998, and the
sides' minimums are equal (246 ms each); the base side's median, 264.3 ms
in a range of 246 to 268, is where the difference is. The row is placement
and noise, not code, and the clause is recorded as not met for it. The A/B
was run once, as the rule says.

The tier's own A/B gate (`check/ab/table.md`, the same base, run 01:42)
read every row inside the rule: 1 worker 0.997 to 1.001, 8 workers 0.967
to 1.038, instructions 0.999 to 1.001; arith at 8 workers 0.976.

### The gates

`KAJO_CHECK_OUT=~/kajo-scratch/foundations/check just check origin/master`
on 833fe3f, the core tier (`--dry-run`: "tier: core", 20 gates with
`check-tier-test`, `part7/check-dryrun.txt`). `check/gates.log`, every line
on 833fe3f, last line `check-tier done core failed=0 6938s` (the last core
tier, known-faults on 46f7510: 6628 s). Times against that run:
check-tier-test 31 s (new in this tier: a gate script changed),
clean-build 20 (20), swift-test-load 369 (361), tsan-load 2559 (2462),
ios-check 18 (17), arc-check 60 (45, the probes), golden 78 (73),
native-golden 162 (163), native-kernel-test 92 (91), native-cc 41 (40),
test-release 203 (142: its release build took 97.5 s against 39.6, the
tests 94.2 s against 92.2), model-check 36 (35), soak 64 (62), fuzz 670
(645; kasm 2 058 093 runs, snapshot 3 257 034, syntax 762 676, protocol
1 835 642, each "libFuzzer build: ok"), apps 144 (130), kernel-test 132
(129), new-check 273 (271), ab 334 (331), matrix-mac 797 (771),
matrix-iphone 854 (840). `leftover=0` on every gate. The test gates: 492,
3, 2, 178 and 39 tests in the shards, all passed, in both the loaded plain
and the loaded sanitizer gate; 0 sanitizer reports. `margins.md`: no wait
THIN or PAST.

The matrices' bar columns (`shell-report.py --bar`, `check/bar.txt`),
beside the weekly run of 2026-11-23 (`~/kajo-weekly/2026-11-23/summary.md`):
Mac, 153 rows: launches failed 0 (0), checksums not ok 0 (0), rows
missing frames 6 (13), frames missed 3 595 (3 649; 3 579 of them the hog
rows with the budget off, 3 575 in the weekly), rows with no frames 0,
fallbacks 0, unjustified 0, stalls 705 longest 24.60 ms (731, 24.06),
sweep stops 0, young on the main thread 0, host's nursery 0, main flips
714 (726), main waits 0, longest stop 12.14 ms scavenge (15.78), longest
wait for a safepoint 0.73 ms finalMark w2/poll (0.43 scavenge w2/poll).
iPhone, 153 rows: launches failed 0, checksums 0, rows missing frames 5
(7), frames missed 3 584 (3 585; hog 3 577 against 3 576), fallbacks 0,
unjustified 0, stalls 0, sweep stops 0, young on the main thread 0, host's
nursery 0, main flips 366 (366), main waits 0, longest stop 15.27 ms
scavenge (15.77), longest wait for a safepoint 4.82 ms scavenge
marker/poll (4.75). The iPad's matrix is the weekly's only.

### The bar

Not met, first: **2**, on one row of the module's A/B (arith at 8 workers,
0.947, faster; placement under the rule; the tier's A/B had it at 0.976).
**1** is met with one difference listed (`markerPoll`, its cause given).
Met: 3 (the test, and its planted variant fails), 4 (one file, the rule
there, the wrong-shape variant fails arc-check), 5 (`ios-check` and
`apps` 0 warnings in every part and in the tier), 6 (6 333 to 6 379
expressions, 36 to 42 declarations, explained; clean builds 0 warnings),
7 (0 reports: the tier's loaded sanitizer gate and part 7's run with the
lock type's tests), 8 (the tier passed; the bar columns above), 9 (each
position answered above).

### Deviations

- Parts 3 and 4 were edited in the working tree before part 2 was
  committed; part 2's commit was rebuilt from a replay of its edits and
  checked against the tested build's disassembly (identical), and part 4
  was prepared in a copy under the scratch directory.
- `ThreadPriority` is a struct; the five heap-word sites call the binding
  functions rather than getting accessors of their own; `Environment` is
  an eleventh part; the trial's wait takes a predicate (each above).
- Part 4's commit left the opcode-counting build (`-DKAJO_COUNT_OPCODES`)
  unable to compile until part 7's commit; no product or gate builds it.
- The broken variants were run from copies of the tree in the scratch
  directory and are not committed; the copies are removed, the failing
  outputs kept in `broken/`.

### Not done, and found

- Not verified: the iPad (not in the tier); a counting build was
  typechecked, not built and run; the opcode-counting and
  `KAJO_NO_POST_STORE` builds' disassembly; the iOS target's atomics are
  read from probes compiled for it, not from the app's binary.
- Found, not this module's: the iOS target compiles every atomic
  read-modify-write to a load-exclusive loop (no LSE: the triple's base
  CPU), though iOS 18 runs only on cores with LSE; whether a CPU flag
  would be worth it is not measured.
  `ToolsTests.aClassDefinedIntoATagFromTheBrowserMovesWithItsTag` (known
  thin) failed once in a part check (`part3-staticlet/tests.out`) and
  passed in the five other full runs and the tier's two.

### Open questions, with what was built

1. Swift's `Atomic` with the rule and the gate, or a C header? Built:
   Swift's `Atomic` (part 1 found no call and no different instruction).
2. Which lock carries the trial? Built: `errorsLock`.
3. The file calls in the platform module? Built: yes, `Platform/Files.swift`.
4. Foundation in the core before a port? Not decided; the use of each of
   the eight files is listed above and kept by the test.
5. Spread the lock type? The rule recommends it (S1 to S5 hold); the owner
   decides, and it is a later module.
