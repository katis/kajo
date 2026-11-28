# The Rust review: the runtime stays in Swift

Asked by the owner on 2026-11-28: would the runtime be safer, easier to
implement, easier to port, or better checked if it were written in Rust,
and (added while the review ran) does Rust have better libraries. Read at
6bcde97 by the main session. Nothing was built, run or measured. The report
is `docs/reviews/2026-11-28/rust-review.html` (a page for a reader who is
not an expert in collectors or unsafe code).

## What was read and counted

ADR 0001 and `experiments/vm-language-bench/RESULTS.md`, `docs/VERIFICATION.md`,
the second review's 42 findings (`docs/reviews/2026-11-10/`), the 314
lessons of `AGENTS.md`, and parts of the core: the object memory's
accessors, the dispatch loop, the virtual memory code, the safepoint code,
the host surface, the native engine's layout table.

Counts on 6bcde97 (`wc` and `grep` over the tree): `Sources/KajoVM` 35 402
lines of Swift with about 6 400 uses of the word `unsafe`; the other Swift
under `Sources/` 15 062 lines with 166; the Swift tests 30 502 lines (698
test functions); `models/` 10 162; the Smalltalk of `kernel/`, `tools/`,
`types/` and the shells 30 423. The package has no dependency outside
Apple's frameworks. 68 files of `Sources/KajoVM` import Darwin and none
has an alternative for another system.

## What it found

- Safer: a little, and in the Swift around the core. Of the 42 findings of
  the second review, 22 are in Smalltalk or in gate scripts, 15 are wrong
  logic in unsafe code or in the protocol's design, 3 are a resource used
  after it was given back (two connection numbers, one Process handle;
  Rust's ownership rules stop the first two and likely the third), 1 is a
  slow path of the hand-written JSON reader and 1 is a trap on a number
  conversion. None of the three is in a collector or the interpreter. Of
  the 314 lessons about 28 are Swift's or Apple's toolchain's own, about 5
  are lifetime mistakes of the kind Rust catches and about 20 are tests
  whose result depends on thread timing (the main session's reading of
  their text).
- One place in the core where Rust stands on firmer ground: atomic access
  to a heap word. Rust has `AtomicU64::from_ptr` with its conditions
  written down. Kajo reaches the same instructions through
  `assumingMemoryBound(to: Atomic<UInt64>.self)` at 18 sites (13 in
  `ObjectMemory/ObjectMemory.swift`), on memory that other code reads and
  writes as plain integers, and no Swift document says the mix is allowed.
  Not tested here; nothing has failed.
- Easier to implement: about equal for new code (the experiment's 1 334
  against 1 163 lines, 1 to 8 percent in speed). A rewrite is about 50 000
  lines of Swift and 30 000 of tests, and the load, sanitizer and device
  runs that made the core reliable would be owed again.
- Easier to port: Rust's standard library has threads, locks, condition
  variables and clocks for every system (349 and 64 call sites in the
  core). The double mapping (62 sites with the reservations) and the
  thread priority classes (35) are per system in either language.
- Tools for the checks: Rust's strongest point. Miri for the rules of
  unsafe code, `loom` and `shuttle` for interleavings and seeded
  schedules, `cargo-nextest` for process-per-test runs. Against it:
  ThreadSanitizer, the gate Kajo leans on most, is part of Swift's
  toolchain and was still unstable in Rust (a 2026 project goal not
  finished on the pages found). `docs/VERIFICATION.md` already names the
  gap that matters: "Swift has no deterministic scheduler we can run the
  VM under".
- Libraries: larger and better kept in Rust, but they would replace one
  to two thousand of Kajo's lines (JSON, large integers, the transport's
  ownership of sockets). The one library that could change the project's
  size, MMTk, has direct pointers and no object table and does not fit
  ADRs 0003, 0006 and 0008.

Two answers given after the report, not in it:

- The generated project and signing would hardly change with a Rust core
  (a static library is signed as part of the app's binary). The cost
  moves to a C interface between the core and the Swift hosts, to Cargo
  inside the shells' Xcode projects, and to ThreadSanitizer across the two
  languages.
- With a Smalltalk GUI layer and a thin native host per platform, a Swift
  core is workable on Android (low risk; Swift 6.3 has an official kit)
  and on Windows (more work and more risk: no POSIX threads or `mmap`, a
  smaller group behind the toolchain). A C-level host interface is needed
  there with a Swift core and with a Rust core alike. This narrows the
  report's "easier to port: Rust".

## Decided

The owner, 2026-11-28: "Ok, let's stick with Swift. I think you had good
ideas in the report on how to improve the current checks and
implementation. You can implement those."

The runtime stays in Swift. ADR 0001 stands. The report's six proposals
are built as modules, in this order (rows of `docs/PLAN.md`):

1. A descriptor that closes once (the report's item 5; Swift tier):
   `docs/modules/descriptor.md`, briefed 2026-11-28.
2. The core's foundations in one place (items 2, 4 and 6; one core-tier
   run for the three): the system calls behind one platform module, one
   rule and one gate for atomics on heap words, a lock that hands out its
   state tried on one lock and measured.
3. A seeded scheduler for protocol tests (item 1), the largest.
4. The headless VM built and tested on Linux (item 3), after the platform
   module. It waits for an answer (below).

The order is the main session's: the small Swift-tier module first because
it fits an evening, the core module next because it needs a core-tier run
that must start before Sunday 21:00, the scheduler last because it builds
on the platform module's thread and lock types.

## When to look at Rust again

A Windows, Android or Linux version becomes a committed goal; Rust's
ThreadSanitizer becomes stable and Miri's GenMC mode leaves its
experimental state; or reviews keep finding lifetime mistakes in the host
code after module 1.

## Limits

The only Rust compared directly is the experiment's 1 300 lines. The
sorting of the findings and the lessons is one reader's. Tool status is
from web pages found on 2026-11-28, some undated; the report lists them.
Whether Swift's atomics over raw memory can be miscompiled was not tested.

## Open questions

1. The Linux build needs a Swift toolchain for Linux. Docker (OrbStack,
   linux/arm64) is on the mini and holds no Swift image; pulling the
   official `swift` image is a download, which no agent may do. May the
   main session pull it? Recommended: yes, the official image at the
   version of the mini's toolchain, used only inside the container.
2. The host interface written down as C functions and plain values while
   there are two hosts (not in the report; from the answer about other
   platforms). Recommended: an idea row until a second platform is a goal;
   the surface already passes only values.
3. The two answers above are in this record and not in the report. Add
   them to the report as sections? Recommended: yes, at the next change of
   the report.

## The owner's answers

2026-11-28, question 1 (may the main session pull the official Swift image
for the Docker on the mini): "Yes, pull it". Pulled by the main session
after the descriptor module's hand-back: `swift:6.4.2` for linux/arm64, 4.21 GB, digest `sha256:0384f00cf80f` (`swift --version` in it: 6.4.2, target `aarch64-unknown-linux-gnu`; `~/kajo-scratch/linux/pull.txt`). Questions 2 and 3 are
open.
