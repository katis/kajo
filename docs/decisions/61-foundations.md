# The core's foundations in one place

The second of the four modules that came from the Rust review
(`59-rust-review.md`; the report's items 2, 4 and 6). Briefed 2026-11-28,
built 2026-11-28 and 29 (`docs/modules/foundations.md`, with "As built").
Core tier. Final code commit 833fe3f; the doc's last commit is d87ffa8.

## Not met, said first

- The bar's speed clause, on one row of the module's own A/B: `arith` at 8
  workers read 0.947 (faster) against a bound of 1 ± 0.050
  (`part7/ab-final/table.md`). The rule was written first
  (`part1/rule.txt`, 22:51, its hash unchanged). Under it the row is
  placement: the instructions ratio is 0.998, both sides' fastest run is
  246 ms, and the dispatch loop is identical. The tier's own A/B gate an
  hour later had the row at 0.976 and every row inside the rule
  (`check/ab/table.md`). The A/B was run once, as the rule says.
- One function that `just arc-check` names differs from the start:
  `markerPoll`, on both toolchains. The start chose between two QoS
  constants with two `csel`s; the head branches on the same test. Both
  are 91 instructions. It is the marker thread's poll, not a mutator's
  path.
- The agent's disassembly diff never named `interpret`. objdump names an
  object's first function by the section's first label (`ltmp0`), and the
  diff script printed no line for a name it did not find; "0 of the
  checked functions differ" was said of a list without the dispatch loop.
  The main session compared the function directly (below): identical.

## What was built

**The platform module.** `Sources/KajoVM/Platform/`, eleven files:
`Locks`, `Threads`, `Priority`, `Clock`, `Sleep`, `Telemetry`, `Memory`
(`ObjectMemory/VirtualMemory.swift` moved whole), `NativeLoading`, `Files`,
`Digest`, `Environment`. No other file of the core imports Darwin, MachO
or CommonCrypto. The inventory, made by typechecking each file with its
imports removed, read 647 uses of an operating-system name outside the
module at the start and 0 at the end. Foundation stays in 7 core files and
Dispatch in 1, each with its uses listed in the doc.
`Tests/KajoVMTests/PlatformRuleTests.swift` reads the sources and keeps
the rule; it is a text rule, and a file that imports Foundation could
still call a Darwin function by a name the test's list lacks.
`check-tier.sh` and its test name `Platform` a core directory.

The types keep the size of what they replaced: a mutex, a condition and a
thread are one pointer each, and `ThreadPriority` is a four-byte struct.
The doc has a table of what a second system would have to implement, with
the Darwin facility behind each entry. No plain POSIX form exists for: QoS
and the priority override, Mach thread ports, the relative timed wait,
`os_unfair_lock`, the thread telemetry and the thermal state, the double
mapping of the heap, the main image's section lookup, and `CC_SHA256`.

**One rule for atomics on heap words.**
`ObjectMemory/HeapAtomics.swift` is the one file that binds raw memory to
`Atomic` (`atomicWord`, `atomicByte`); all 18 sites call them. The file's
header is the rule: what Swift promises (the layout) and what it does not
(that memory used as plain integers in one place may be used as `Atomic`
in another), the ordering of each accessor and why, and every case in
which a plain access to the same memory is allowed. Because the language
does not promise it, a gate checks what the compiler emits: fifteen probe
functions, one per operation, whose instructions `just arc-check` compares
with the shapes the rule names (`ldr`, `ldapr`, `ldar`, `str`, `stlr`,
`cas`, `casal`, `ldset`, `ldclr`, and the post-store check's `stlr` then
`ldar`), with no call. The C11 alternative compiled to the same
instructions and was not taken.

**A lock that hands out its state.** `LockedState<State>` in
`Platform/Locks.swift`: a mutex and the state it guards, each allocated
apart, the state reached only through `withLock { (inout State) in }`, and
a second form that waits on a condition until a predicate over the state
holds. Tried on the error log's lock (two lock pairs). Its rule, written
before any number (`part1/lock-rule.txt`), holds in all five clauses: the
closure inlines (no thunk, retain or release); eight threads count to
800 000 exactly, also under ThreadSanitizer with load; the uncontended
cost is the raw pair's (5.606 against 5.655 ns a round, the same
instructions); with the lock left out the count fails (125 150 of
800 000); each converted site needs fewer `unsafe`. The rule's verdict is
to spread the type to the other locks. That is the owner's decision.

## Numbers

- Inventory: `part1/inventory-before/` 680 uses in 59 files (647 Darwin,
  MachO or CommonCrypto; 33 Foundation types); `part7/inventory-after/` 0
  and 32 in 8 files.
- `unsafe`, clean builds, 0 warnings on both toolchains: 6333 to 6379
  expressions, 36 to 42 `@unsafe` declarations (`part1/unsafe-start.txt`,
  `part7/unsafe-after.txt`). `Platform/` holds 111; the rest of the core
  has 65 fewer.
- The start against itself, aligned (`part1/ab-base/table.md`): 0.996 to
  1.004 at 1 worker, 0.982 to 1.042 at 8.
- The head against the start (`part7/ab-final/table.md`): 0.997 to 1.002
  at 1 worker; 0.947 to 1.040 at 8; instructions 0.998 to 1.001; checksums
  the same on every row.
- The atomics on the iOS target (`part1/atomics/`, probes compiled for
  it): every read-modify-write is a load-exclusive loop, because the
  target's base CPU has no LSE instructions.
- Broken variants, by hand from copies (`broken/`): a wrong shape in
  arc-check fails with "atomicProbeLoadRelaxed(_:) ldr ret (expected ldar
  ret)"; `withLock` without its lock fails the count; a planted `import
  Darwin`, a planted `usleep` and a second binding to `Atomic` fail the
  source test.

All files are under `~/kajo-scratch/foundations/`.

## Gates

`check/gates.log`, 46 lines, every line on 833fe3f, last line `check-tier
done core failed=0 6938s` (the last core tier, known faults on 46f7510:
6628 s). Every gate `rc=0 leftover=0`. Against that run: tsan-load 2559 s
(2462), swift-test-load 369 (361), arc-check 60 (45: the probes),
test-release 203 (142: its build line reads 97.5 s against 39.6 after a
longer build log; the tests took 94 s against 92; the cause was not looked
for), apps 144 (130), fuzz 670 (645), matrix-mac 797 (771), matrix-iphone
854 (840); the others within 5 s. The shards ran 492, 3, 2, 178 and 39
tests in both test gates, all passed, 0 sanitizer reports. The four
fuzzers say "build=ok": kasm 2 058 093 runs, snapshot 3 257 034, syntax
762 676, protocol 1 835 642. `margins.md`: no wait THIN or PAST.

The bar's columns over every row (`check/bar.txt`), beside the weekly run
of 2026-11-23: Mac 153 rows, launches failed 0, checksums not ok 0, rows
missing frames 6 (13), frames missed 3595 (3649; 3579 of them the hog
rows), fallbacks 0, unjustified 0, stalls 705 with the longest 24.60 ms
(731, 24.06), main flips 714 (726), longest stop 12.14 ms (15.78).
iPhone 153 rows, launches failed 0, checksums 0, rows missing frames 5
(7), frames missed 3584 (3585), fallbacks 0, stalls 0, main flips 366
(366), longest stop 15.27 ms (15.77). The iPad is not in the tier.

## Verified by the main session

From files: the commits, each part in one of its own, and the clean tree;
no Kajo process alive; every line of `gates.log` on 833fe3f; the test
counts per shard and 0 sanitizer reports; both A/B tables and the base's;
the rule files' hashes against `rules-times.txt`; the `unsafe` counts; the
broken variants' failing lines; the source test's line
("platform-rule files=121 platform=11 findings=0 foundation=8") in both
test gates. Run again: `shell-report.py --bar` over both matrices, the
same rows as `bar.txt`; a grep of the head for imports (Darwin, MachO and
CommonCrypto under `Platform/` only) and for bindings to `Atomic` (one
file). Read: `Platform/Locks.swift`, `HeapAtomics.swift`, the three gate
scripts' changes, the two changed tests (three constants renamed, no
assertion changed), the error log's two converted sites.

`interpret`, compared directly: in the agent's disassembly of the start
and of the head, the first function of `Dispatch.o` is 1403 instructions
with one indirect branch (the tier's arc-check prints `interpret` at 1403
and one jump table), and the two files are equal byte for byte, on the
PATH toolchain and on Xcode's.

Not verified: the broken variants and the lock benchmark were not run
again; the iOS atomics were read from the agent's probe files only; the
opcode-counting build was typechecked by the agent, not built or run.

## Decided (the brief's open questions)

Built as recommended; the owner may reverse each.

1. Swift's `Atomic` with the written rule and the gate, not a C header.
2. The trial lock is the error log's.
3. The file calls live in the platform module, so the import rule has no
   exemption.
4. Foundation in the core before a port: not decided. The Linux module
   will show what the 8 files cost there.
5. Spread the lock type to the other locks: the rule says yes. Open, the
   owner's.

## Deviations

- `ThreadPriority` is a struct, not the enum the brief drew: a one-byte
  enum moved every later field of `VMConfig` and `VMState` and changed 48
  checked functions by an offset.
- Every atomics site calls the two binding functions; the brief had new
  accessors for five of them.
- `Environment` is an eleventh file, for the opcode-counting build's
  calls. That build could not compile from part 4's commit to part 7's
  (0efb56d to fd0cfe2); no product or gate builds it.
- Parts 3 and 4 were edited before part 2 was committed; part 2's commit
  was rebuilt from a replay and its disassembly compared with the tested
  build's (identical).
- Two orders moved inside thread creation and the VM's destroy (a thread
  attribute's destroy, the error log's mutex freed first). No other
  thread reads either at that point.
- The agent used a bounded `pgrep -f` wait once and wrote one file to
  `/tmp`, which it removed. Both are against its constraints.

## Not done, and found

- The gate checks the atomics' instructions on the toolchain it runs on
  (PATH's) and for the Mac. Xcode's toolchain was checked once by hand;
  the iOS target is not checked. The rule's text in `HeapAtomics.swift`
  reads as if the gate ran on both toolchains.
- The iOS target has no LSE atomics, though every phone iOS 18 runs on
  has them. Whether a CPU flag for the target is worth it is not
  measured. A row of `docs/PLAN.md`, an idea.
- `scripts/fndiff.py` (scratch only) prints nothing for a checked
  function it does not find. If the script is used again it lists them.
- `ToolsTests.aClassDefinedIntoATagFromTheBrowserMovesWithItsTag` (known
  thin) failed once in a part check and passed in the tier.
- The seeded scheduler would replace `PlatformMutex`, `PlatformCondition`
  and `PlatformThread` at a VM's start; they are structs of one pointer
  today. That module decides the shape.
