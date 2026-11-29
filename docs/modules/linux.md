# The headless VM on Linux

## Status

Briefed 2026-11-29 by the main session. Not built. The owner, 2026-11-28,
after the Rust review (`docs/decisions/59-rust-review.md`): "You can
implement those", and the same day, on the Swift image for the Docker on
the mini: "Yes, pull it." This module is the report's item 3. It is the
last of four modules; it builds on the platform module of the second
(`docs/decisions/61-foundations.md`).

Tier: core (it changes files under `Sources/KajoVM/Platform/`). The core
tier takes two hours and uses the devices; it does not start on a Sunday
after 21:00.

## What it is

`kajo`, the headless VM with its compiler and its command line, built and
tested on Linux, and a gate that keeps it so.

It is a check, not a product. Nobody ships Kajo for Linux in this module.
Three things come from it. The platform module's interface is proved by a
second implementation. The VM's tests run on a second kernel, a second C
library, a second page size and a second ThreadSanitizer. And a later
port, to any system, starts from a tree that already builds on two.

The Mac and iOS builds do not change. That is the first item of the bar.

## What is known

Measured by the main session on 2026-11-29 (`~/kajo-scratch/linux/probe/`:
`syms.sh`, `syms.txt`, `build/build.log`).

**The image.** `swift:6.4.2`, id a8c602b8b0a5, linux/arm64, in the mini's
Docker (OrbStack, server 29.8.2). Swift 6.4.2 for
`aarch64-unknown-linux-gnu`, Ubuntu 26.04.1, glibc 2.43, clang 21.0.0,
kernel 7.2. A container sees 12 processors and 15 GB. **The page size is
4096**; the Mac's is 16 384. `/dev/shm` is 7.9 G. The image has `bash`,
`git`, `clang` and `lldb`. It has no `zsh`, `python3`, `just`, `make`,
`gcc`, `valgrind`, `rr` or `perf`, and nothing is installed into it.

**Swift's modules there.** `Synchronization`, `Testing`, `Foundation`,
`FoundationEssentials`, `Dispatch` and `XCTest` exist. The runtimes of
ThreadSanitizer, AddressSanitizer and libFuzzer are in the toolchain.
`Network`, `CryptoKit` and `Crypto` do not exist.
`ProcessInfo.thermalState` does not exist. `-strict-memory-safety` works
and warns as on the Mac.

**What Swift's `Glibc` module does not show.** Everything behind
`_GNU_SOURCE`: `memfd_create`, `gettid`, `getrandom`, `dl_iterate_phdr`,
`pthread_setname_np`, `pthread_cond_clockwait`, `pipe2`, `mremap`,
`sched_setattr`, `O_TMPFILE`. `syscall` is variadic and so unavailable. It
does show `shm_open`, `pthread_condattr_setclock`,
`pthread_cond_timedwait`, `pthread_getcpuclockid`, `MADV_FREE`,
`MAP_FIXED_NOREPLACE`, `setpriority`, `arc4random_buf`, `dlopen`,
`MSG_NOSIGNAL`, `poll`, `mkdirat`, `O_NOFOLLOW`.

**The tree as it stands.** `swift build -c release --product kajo` in the
container, the repository mounted read-only and the scratch path outside
it, starts compiling and stops in 6 s at `Platform/Clock.swift:1`: "no
such module 'Darwin'". A read-only source mount works. The package has no
dependency, so a build needs no network.

**What the platform module must give** is the table "What a second system
would have to implement" in `docs/modules/foundations.md`. Its entries
with no plain POSIX form: the relative timed wait, `os_unfair_lock`,
thread priority and its override, the thread port, `isMain` and the
thread id, the per-thread telemetry and the per-core-type time, the
thermal state, the double mapping of the heap (ADR 0007), the main
image's section lookup, SHA-256.

**Outside the core.** `KajoCompiler`, `KajoAOT`, `KajoGenerator` and
`Sources/kajo` import nothing of Apple's but Foundation. `KajoDev` imports
`Darwin` in six files, and `Network` and `dnssd` in one
(`Transport.swift`, Bonjour). `KajoApp`, `KajoAppDevelopment` and
`KajoShellCore` are AppKit and UIKit and are not for Linux.
`KajoCompilerTests` depends on those three. `KajoVMTests` (100 files)
depends on `KajoVM` and `KajoAOT` only; 31 of its files import `Darwin`
(`usleep` 41 uses, `clock_gettime_nsec_np` 24, `pthread` calls, a few of
`proc_pidinfo`, `thread_info`, `qos_class`, `mach_timebase_info`).

**The scripts.** Every gate script is zsh, and several call `python3`.
None can run inside the container.

## Starting positions

Candidates. Say where one was wrong.

1. **The Linux forms live in the platform module and nowhere else.**
   `import Glibc` appears only under `Sources/KajoVM/Platform/`, as
   `import Darwin` does. The rule test reads both branches.
2. **The Mac build does not change.** The Darwin definitions keep their
   instructions and their line numbers. Module 3 showed the way:
   directives on lines that were blank, new code in new files.
3. **The timed wait** is `pthread_cond_timedwait` on a condition made
   with `CLOCK_MONOTONIC`. **The pool lock** is a `pthread_mutex`.
4. **Thread priority is a label on Linux.** A thread remembers what it
   was given and answers it; nothing reaches the kernel's scheduler. The
   override counts and does nothing. A test that asserts an effect of
   priority asks the platform whether priority has one.
5. **The thread port** is a small number from a table the platform module
   keeps, since `gettid` is not visible. Another thread's CPU time comes
   from `pthread_getcpuclockid`.
6. **What Linux cannot measure is printed as unknown.** Cycles,
   instructions, per-core-type time and the thermal state have no form
   here. Each prints a value the readers name as unknown. A zero that
   reads as a measurement is a fault.
7. **The double mapping** is `shm_open`, `shm_unlink` at once,
   `ftruncate`, and two `mmap`s of the descriptor. No C target enters
   the package for `memfd_create`. Say where the mapping is made that
   ThreadSanitizer does not see the alias, as the Mac's does.
8. **The page size is read, never assumed.** Find every place that holds
   16 384 or a Mac page constant, and every alignment that is right only
   by the Mac's page size.
9. **SHA-256 is written in Swift** for Linux, and a Mac test compares it
   with `CC_SHA256` on a thousand seeded inputs. The Mac keeps
   `CC_SHA256`.
10. **The main image's section** answers "none" on Linux. A native module
    linked into an app is an Apple product path.
11. **`KajoDev` builds on Linux without Bonjour.** The Unix socket and
    TCP stay (`MSG_NOSIGNAL` where the Mac has `SO_NOSIGPIPE`); the
    browser and the advertiser are compiled out, and a call to them is a
    refusal with a message. So `kajo run --protocol`, `kajo eval` and
    `kajo mcp` work there. If this is not done when part 3's rule says
    stop, `kajo` on Linux is built without `KajoDev` and its development
    commands answer "not on this platform".
12. **`Package.swift` decides by host.** On Linux it leaves out the three
    Apple targets and `KajoCompilerTests`. On the Mac the package graph
    is the same as before (`swift package describe` compared).
13. **The kernel's SUnit tests run through `kajo test`** on Linux, not
    through `KajoCompilerTests`.
14. **A test that cannot run on Linux is a row.** One table that a test
    reads, each row with the facility Linux lacks. No assertion changes
    and none is weakened. A test that fails on Linux for another reason
    is a finding, handed back.
15. **The gate is a zsh script on the Mac that drives one named
    container.** What runs inside is `bash`. The container never
    outlives the gate.
16. **Docker not reachable is a failed gate with that line.** Never a
    skip.

## Docker on the mini

The owner's. In this module an agent may use it, with these limits.

- The image `swift:6.4.2` only. Never `docker pull`, `build`, `commit`,
  `push`, `login`, `import` or `load`.
- `docker run --rm --network none --name kajo-linux-<what>`, bounded by
  `gtimeout`. Mounts: the repository read-only, and one build directory
  (under `~/kajo-scratch/linux/` for the work, `.build/linux` for the
  gate). Nothing else of the Mac is mounted. Never the Docker socket,
  never a named volume, never `--privileged`, `--cap-add`, `--pid`,
  `--ipc` or `--network` with another value.
- One exception, only if ThreadSanitizer cannot start without it:
  `--security-opt seccomp=unconfined` on the sanitizer's container. Try
  without it first. If it is used, the doc says so first in its
  deviations, and it is open question 5.
- Never start, stop or configure OrbStack. If Docker is not reachable,
  report it and stop.
- Read-only looks are free: `docker ps`, `docker images`, `docker
  version`. Stop and remove only containers named `kajo-linux-*`. Before
  the hand-back `docker ps -a --filter name=kajo-linux` is empty.
- A process inside a container is not in the Mac's process list. The
  weekly run's refusal does not see it. So no container is alive from
  Monday 01:30.

## Parts

Each part is one commit, with the doc. After each: the Mac's default
build still compiles, its code is compared with part 1's baseline, and
`just arc-check` passes.

**Part 1: measured, nothing built.**
- The baseline of the Mac's default build on both toolchains: the
  disassembly, and the release `kajo`'s code section (`__text`) kept for
  a byte comparison.
- The inventory: for each target `kajo` links, each file's uses of a
  name Linux does not have, made with the compiler (the foundations
  module's way), with both `#if` branches said.
- Every use of a page-size constant in `Sources/KajoVM`.
- Is `kajo build-image` deterministic on the Mac? Build the kernel image
  twice and compare the bytes.
- Three rules, each written to a file and copied with its time and hash
  before the count it governs: the `KajoDev` rule (when to stop porting
  it and build without it); the gate's size rule (what runs in the tier
  and what in the weekly run only, by measured seconds); the skip rule
  (which tests may be rows of the table, and what a row must say).

**Part 2: the platform module on Linux.** `KajoVM` builds in the
container. The warnings of its clean build are counted by kind; the aim
is 0. The rule test covers `Glibc`.

**Part 3: `kajo` on Linux.** The compiler, the generator of C, the
command line, `KajoDev` by its rule. Then, in the container:
- every golden kernel `scripts/golden.sh` runs, each checksum equal to
  the published one;
- `kajo build-image`, the image's bytes compared with the Mac's (equal,
  or what differs and why);
- `kajo test` on that image at `--verify-level all`: the count of tests
  equal to the Mac's, 0 failures, `verifies` above 0;
- one probe, recorded and not pursued: does the C that `kajo aot` writes
  for one kernel compile with the image's clang, and does `kajo run
  --native` bind it?

**Part 4: the VM's tests on Linux.** `KajoVMTests` builds and runs in the
container, alone and beside twelve busy loops inside the same container.
The table of rows. The counts: run, passed, rows.

**Part 5: ThreadSanitizer on Linux.** `KajoVMTests` under
`--sanitize=thread`, once alone and once loaded, at the size the Mac's
tier runs. Each report is read. A report in this module's Linux code is
fixed. A report in code the Mac also runs is a finding: keep its text,
hand it back, do not fix it.

**Part 6: the gate.** `scripts/linux.sh` (`just linux`), in the tiers its
rule gives, with `check-tier-test`. Its end line says what ran and how
long each piece took. Its broken variants, by hand from a copy: Docker
not reachable; one golden checksum changed; a Darwin-only name used
outside the platform module (the Mac builds, the gate fails); a container
left alive.

**Part 7: the doc and the tier.**

**The clock.** If part 4 is not committed by Sunday 15:00, parts 5 and 6
are cut to what is done: the gate is then build, golden kernels and
kernel tests, and the doc says what is not in it.

## Tests

- The rule test for imports, both branches, with a planted violation for
  each system.
- SHA-256 in Swift against `CC_SHA256` (the Mac) and against fixed
  vectors (both).
- The table test: a test skipped on Linux without a row fails; a row
  whose test no longer exists fails.
- The platform types' own tests run on both systems: the lock, the
  condition and its timed wait running out and being signalled, thread
  creation and join, the double mapping (a store through one address
  read through the other), the clock going forward.
- `scripts/check-tier-test.sh` knows the gate.
- No existing assertion changes.

## The bar

1. The Mac's default build is untouched. The release `kajo`'s code
   section is equal to the start's byte for byte, or each differing
   instruction is named with its cause; every function of the
   `-enable-testing` build is identical on both toolchains, the names
   that could not be paired listed; functions added are listed; `just
   arc-check` passes; `just ios-check`, `just apps` and `just new-check`
   pass.
2. `kajo` builds on Linux from an empty scratch path. `KajoVM`'s warnings
   there are 0, or each kind is listed.
3. Every golden checksum is equal on Linux.
4. The kernel image builds on Linux and its SUnit tests pass there at
   `verify=all`, the same count as on the Mac.
5. `KajoVMTests` on Linux: every test runs and passes or is a row; the
   rows are counted and each names what Linux lacks. Alone and loaded.
6. ThreadSanitizer on Linux ran, or the doc says why it could not;
   reports are counted and each is read.
7. `just linux` is a gate with its test; each broken variant fails with
   its line; no container outlives it.
8. What Linux cannot measure prints as unknown, and the doc lists each.
9. The core tier passes on the final code commit, with the new gate; the
   bar's columns over the matrices' rows are read beside the last run's.
10. Each starting position is answered, right or wrong.

## Rules of the house

Lessons of `AGENTS.md` this module leans on. Read each before the part it
governs.

- "A path never exercised is a path never tested"; "A row that stands in
  for the device is a row that does not test the device's path."
- "A test that assumes the headless host fails on every real one": a
  test asks the host what it supports.
- "A test left out of a gate is a row of a table a test reads."
- "A step that gets no answer is a `FAILED` line, never a measured
  zero"; "A summary that classifies a field lists the field's every
  value first."
- "A gate that counts warnings hides errors"; "A check runs in the mode
  the product builds in"; "A gate that waits on a prompt is a blocked
  gate."
- "Any variant that ties block size to page size makes block size a
  correctness parameter."
- "ThreadSanitizer cannot see that two mappings of the same memory
  alias"; "ThreadSanitizer does not intercept `vm_allocate`": on Linux
  the interceptors are another set; say what was found.
- "A type that replaces another keeps its size"; "A source line number
  is an operand"; "A check that looks names up says which names it did
  not find"; "The cheapest proof that a product build did not change is
  the two binaries' code sections compared byte for byte."
- "A grep cannot tell an operating-system call from the core's own
  method"; "An inventory and a source rule say which `#if` branches they
  read."
- "The toolchains differ on which Darwin calls are unsafe": now three
  toolchains. A line that needs `unsafe` on one and warns on another
  lives in the platform module, one form per system.
- "A descriptor closed twice closes someone else's"; "A new test's own
  faults are found by the gates" (SIGPIPE).
- "A QoS override is worth what the process's ceiling lets it be."
- "A changed gate script is run once on its own before the gate run";
  zsh keeps `status`, `path` and `argv`.
- "A wait loop on `pgrep -f` whose own command line holds the name waits
  for itself"; "Work files live outside the session's temporary
  directory."
- "A hand-back's count is counted again from its file."

## Not in this module

- The shells, the apps, a user interface, or Bonjour on Linux.
- The native engine on Linux beyond part 3's probe.
- The fuzzers on Linux; `rr` and Valgrind (not in the image, and nothing
  is installed).
- The seeded build on Linux (`Platform/Seeded.swift` calls Darwin
  directly).
- Another processor, another C library, Windows or Android.
- Speed on Linux. One table of the golden kernels' times beside the
  Mac's is welcome, as a record and not as a bar.
- A release for Linux, or any word in the README that Linux is
  supported.
- A change of a protocol, a lock's scope, a wait or a bound.
- Fixing a fault that Linux shows in code the Mac also runs.

## Deliverables

- The platform module's Linux forms; `kajo` and `KajoVMTests` building
  and passing in the container.
- The tests of the section above; the gate with its test and its broken
  variants' outputs.
- `docs/modules/linux.md`, a section "As built" at its end: part 1's
  inventory and rules; for each entry of the platform table what Linux
  does; what prints as unknown; the page-size findings; the image
  comparison; the table of rows; the sanitizer's reports; the gate's
  pieces and times; how to run one test in the container by hand (the
  command line); the terms for `docs/CONTEXT.md` and the sentence for
  `AGENTS.md`'s Verification (handed back, not edited).
- Work files in `~/kajo-scratch/linux/`.

## Open questions

1. The double mapping: `shm_open`, or the package's first C target for
   `memfd_create` (position 7)? Recommended: `shm_open`.
2. `KajoDev` on Linux, sockets without Bonjour (position 11)?
   Recommended: yes, under part 1's rule.
3. Foundation in the core (decision 61's question 4): what does it cost
   on Linux, in the binary and in what must be installed beside it?
   Recommended: keep it; the doc gives the numbers.
4. Is `linux` a gate of the Swift tier as well as the core tier and the
   weekly run? Recommended: yes if it takes under five minutes there,
   since a change in the command line or the protocol code can break the
   Linux build.
5. The sandbox option for the sanitizer's container, if it was needed.
   Recommended: allowed for that one container; the owner sees the line.
6. Thread priority on Linux: a label only (position 4)? Recommended: a
   label in this module; `nice` or a scheduling class is a later
   question, with a measurement.
7. Is Linux a check or a supported system? Recommended: a check, until
   the owner says otherwise.
