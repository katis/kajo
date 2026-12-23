# The repository moves to Swift 6.4.4

## Status

Built and recorded 2026-12-23 (decision 136). Briefed the same day by the main session, after decision 135. The owner the
same day, asked "Are there updates to Swift?" and told what the move takes:
"Yeah, update Swift after". The main session installed the toolchain and
pulled the Linux image at that word; this module changes the pins, measures
what the compiler changed and runs the gates.

## What it is

The package builds with the swift.org toolchain first on PATH, chosen by
`.swift-version` through swiftly: 6.4.2 since 2026-11. Swift 6.4.3 and
6.4.4 are out. Xcode 27.3, which builds the apps, the generated projects
and `just ios-check`, ships 6.4.4 since 2026-12-15, so the gates have run
on two compilers for a week. After this module they run on one version:
6.4.4 on PATH, in Xcode and in the Linux gate's container.

It is a small module. It writes no feature. What it can find is what a
compiler change finds: a new warning or error, a gate that reads
disassembly and meets a new form, another speed where the code lies
differently.

## What is known (check before building on it)

- The pins: `.swift-version` (the one that decides), `image=swift:6.4.2` in
  `scripts/linux.sh`, and words in `justfile`, `scripts/gates-lib.sh`,
  `Sources/CFFI/README.md`, `docs/CONTEXT.md` and `docs/PROCESS.md`. Two
  comments in the core (`Sources/KajoVM/Marking/Pacing.swift`,
  `Sources/KajoVM/YoungCollection/Rounds.swift`) name 6.4.2 as history and
  stay as they are: a core file is not edited for a word, and a line count
  there is an operand (decision 61's lesson).
- The fixtures that hold "6.4.2" (`Tests/KajoCompilerTests/Fixtures/margins`,
  `Fixtures/perf`) are fixtures and stay.
- Both toolchains are installed (`swiftly list`), and both images
  (`swift:6.4.2`, `swift:6.4.4`). 6.4.2 stays installed: `scripts/ab.sh`
  builds its base side from an export of the base commit, whose
  `.swift-version` says 6.4.2, so the tier's A/B and the next weekly run's
  A/B compare the two compilers by themselves, and would fail to build
  their base side without it.
- `just arc-check` asserts instructions (one jump table in the dispatch
  loop, the atomics probes, retain sites counted against numbers written in
  the script). It broke once on a toolchain's form (module 7, the lesson
  "`just arc-check` depends on the toolchain").
- The toolchains have differed on which Darwin calls are `unsafe` under
  strict memory safety. With PATH and Xcode on one version that may end;
  it is read, not assumed.
- `scripts/fuzz.sh` builds with the swift.org toolchain's libFuzzer.
- The lowering is Rust and does not change.

## Parts

### Part 1: measure, change nothing in the repository

In scratch clones under `~/kajo-scratch/swift-644/`, under the rule
`~/kajo-scratch/swift-644/rule.txt`, written before the agent starts:

1. **The build.** The head built clean in debug and in release with each
   toolchain (two clones that differ in `.swift-version` only): errors,
   warnings by module, `KajoVM`'s strict-memory-safety warnings, the build
   times. `just ios-check` and the `-DKAJO_SEEDED` build with 6.4.4.
2. **The speed.** The aligned `-enable-testing` builds as `scripts/ab.sh`
   makes them, in four arms: 6.4.2 built in two clones (the control) and
   6.4.4 built in two clones (two layouts of each), the arms rotated run by
   run, the nine kernels of the A/B at 1 worker and at 8, five runs. Each
   launch printed; milliseconds, cycles, instructions and the loop's place
   mod 64 for each arm. Then the product's plain release build of each
   toolchain on the same kernels at 1 worker, three launches.
3. **The engines.** `kajo test` on the kernel image under each toolchain's
   release build: interpreted and under the hot JIT, three launches each,
   wall clock and CPU.
4. **The sizes.** `kajo`'s release binary and its text for each toolchain.
5. **arc-check** on a clone with 6.4.4: what it prints and where it fails,
   if it does.

Part 1 ends with the rule's verdict: move, or stop and report.

### Part 2: the move (only if the rule says move)

- `.swift-version` to 6.4.4; `scripts/linux.sh` to `swift:6.4.4`; the words
  in `justfile`, `scripts/gates-lib.sh`, `Sources/CFFI/README.md`,
  `docs/CONTEXT.md`, `docs/PROCESS.md`.
- Whatever part 1 found that must change for the gates to pass: a warning
  fixed where it is, an `unsafe` marker, a form `scripts/check-hot-path-arc.sh`
  must read. Each such change is its own commit with the compiler's line
  quoted in its message. A retain-site number in arc-check that rises is
  not raised without the function's disassembly read and the reason said.
- No other change. Nothing is tidied.

### Part 3: the gates

- The core tier on the final commit: `just check --tier core` with
  `KAJO_CHECK_OUT=~/kajo-scratch/swift-644/check`. Its A/B is the toolchain
  comparison a second time (the base side builds with 6.4.2).
- By hand after it, each once: `native-late`, `native-memory`, `lower-test`
  (the weekly-only gates a compiler change can reach), `scripts/linux.sh`
  with all of `build golden kernel-test stop vm-tests vm-tests-load`
  (the tier runs these) and one bounded try of the Linux `tsan` piece,
  which dies in the sanitizer's own check under 6.4.2 (decision 63):
  say what it does under 6.4.4, and do not chase it.
- The fuzz gate's "libFuzzer build: ok" line read for each target.

## Tests

No new test is expected. If part 1 finds a behaviour that differs between
the compilers, a test that fails on one of them comes before its fix.

## The bar

- Every gate of the core tier passes on the final commit, and the by-hand
  gates above.
- 0 warnings where there are 0 today (the clean build, `apps`, `new-check`,
  `ios-check`, the Linux build's `kajovm_warnings`).
- The speed, by the rule: said per kernel, both layouts, with the control.
- `kajo`'s size said.
- What is not met is said first.

## Rules of the house that bind here

- "`just arc-check` depends on the toolchain": run the gates on the
  toolchain first on PATH and say which one in the doc.
- "Placement decides single A/Bs": two layouts of each side, the loop's
  place printed, the control's spread before any ratio is read.
- "A median of five over launches that spread 10 percent above a floor is
  not a number to compare": at 8 workers print every launch and the
  fastest.
- "Arms that are to be compared are interleaved run by run."
- "The toolchain first on PATH is every compiler the gates call": record
  `PATH`, `swift --version`, `clang --version`, `xcodebuild -version` and
  `swiftly list` at the start and the end of every run kept. Never `env`.
- "A gate that got faster is explained from its own file": read the tier's
  gate times against decision 134's `gates.log` and say what moved.
- "Incremental builds hid 82 unmarked unsafe constructs": warnings are
  counted on clean builds.
- "A type that replaces another keeps its size" and "a source line number
  is an operand" do not bind a compiler change: every function changes.
  Say so in the doc in place of a disassembly diff.

## Not in this module

- Xcode, macOS, the Rust toolchain, Cranelift.
- The swift-tools-version of `Package.swift`.
- Uninstalling 6.4.2 or removing the `swift:6.4.2` image.
- Any use of a 6.4.4 feature.

## Deliverables

- The commits of part 2, the doc's "As built" (this file) with part 1's
  tables, the tier's `gates.log` quoted.
- `~/kajo-scratch/swift-644/` with every raw file, the scripts and the
  kept environment records.
- A hand-back: what is not met first, the rule's verdict with its numbers,
  each change with the compiler's line, the gates, what is not verified.

## Open questions for the owner

None blocks. One is asked with the hand-back if part 1 finds a kernel more
than 3 percent slower in both layouts: move anyway, or stay on 6.4.2 until
the cause is read.

## As built

### Part 1, as measured (2026-12-23, on 8aaf7ff2)

Files: `~/kajo-scratch/swift-644/part1/`. A1 and A2 are clones built with
6.4.2, B1 and B2 with 6.4.4 (they differ in `.swift-version` only). The
readings of the rule were written before the first number
(`rule-readings.txt`). The verdict is **MOVE** (`part1/verdict.txt`).

- **The build (R1).** With 6.4.4: debug with the tests 36 s, release 75 s,
  0 errors, 0 warnings. With 6.4.2: 41 s, 75 s, 0, 0. `just ios-check`
  passes (it runs Xcode's compiler whatever the pin says) and the same line
  with the PATH's 6.4.4 passes too, both with no output. The `-DKAJO_SEEDED`
  build and its 17 tests pass. No new warning, so part 2 has no source
  change. (The first seeded run failed because the clone had no lowering
  library: the agent's setup, `arc/seeded-B1-nolib.txt`.)
- **The speed at 1 worker (R2).** Aligned builds, five runs, the arms
  rotated run by run, medians of the workers' cycles, ratios in the order
  B1/A1 B1/A2 B2/A1 B2/A2, the bound 0.015 (0.016 for `st-closures` in the
  padded block). No kernel is slower.

| kernel | control | four ratios, cycles | instructions | read | padded block: control | four ratios, cycles |
|---|--:|---|--:|---|--:|---|
| alloc | 0.0011 | 1.000 0.999 1.003 1.002 | 1.0000 | LEVEL | -0.0041 | 0.994 0.999 1.001 1.005 |
| arith | 0.0007 | 1.000 1.000 1.002 1.001 | 1.0000 | LEVEL | +0.0044 | 1.002 0.998 0.999 0.994 |
| fib | 0.0006 | 0.999 0.999 0.999 0.999 | 1.0000 | LEVEL | +0.0001 | 1.000 1.000 1.000 1.000 |
| ivars | 0.0019 | 1.001 0.999 1.001 1.000 | 1.0000 | LEVEL | +0.0008 | 1.001 1.000 1.001 1.000 |
| sends | 0.0003 | 1.000 1.000 1.001 1.001 | 1.0000 | LEVEL | +0.0008 | 1.001 1.000 1.002 1.001 |
| storeheavy | 0.0005 | 0.999 1.000 0.998 0.998 | 1.0000 | LEVEL | -0.0004 | 0.999 1.000 0.999 1.000 |
| st-closures | 0.0016 | 0.983 0.984 0.982 0.984 | 0.9999 | FASTER | -0.0158 | 0.986 1.002 0.985 1.001 |
| st-ivars | 0.0007 | 1.001 1.000 1.000 0.999 | 1.0000 | LEVEL | +0.0003 | 1.001 1.001 1.001 1.001 |
| st-sends | 0.0010 | 1.001 0.999 1.000 0.999 | 1.0000 | LEVEL | -0.0009 | 1.000 1.001 1.000 1.001 |

  The rule's "two clones" are one layout, not two: the code of A1 and A2 is
  equal byte for byte, and so is that of B1 and B2, so the first control
  holds launch noise only. An added block, run after the verdict and
  changing nothing in it, put a dead function into A2 and B2, which moved
  the main loop by 64 bytes. There 6.4.2's own code moved by 64 bytes is
  1.6 percent faster on `st-closures` (the padded control's sign is A2
  against A1), which is all 6.4.4 gained: the FASTER row is where the code
  lies, not the compiler.
- **8 workers (R3) and the plain build (R4)**, which decide nothing:

| kernel | A1 ms (fastest of 5) | A2 | B1 | B2 | plain build, 1 worker: 6.4.2 ms | 6.4.4 ms | cycles ratio |
|---|--:|--:|--:|--:|---|---|--:|
| alloc | 436.2 | 428.6 | 428.0 | 432.4 | 3077 3080 2848 | 2852 2859 2857 | 0.929 |
| arith | 247.4 | 247.7 | 249.8 | 247.2 | 1812 1809 1807 | 1837 1828 1838 | 1.015 |
| fib | 178.0 | 177.9 | 177.8 | 178.0 | 1370 1370 1369 | 1370 1372 1368 | 1.000 |
| ivars | 233.4 | 233.4 | 233.7 | 233.9 | 1783 1784 1779 | 1792 1789 1790 | 1.005 |
| sends | 214.6 | 214.8 | 214.7 | 214.5 | 1640 1644 1643 | 1638 1646 1640 | 0.998 |
| storeheavy | 272.0 | 271.8 | 271.4 | 272.1 | 2069 2072 2070 | 2088 2089 2087 | 1.008 |
| st-closures | 418.1 | 417.5 | 411.5 | 409.9 | 3145 3151 3152 | 3149 3149 3148 | 0.999 |
| st-ivars | 233.3 | 232.8 | 233.1 | 233.1 | 1784 1783 1782 | 1792 1791 1788 | 1.004 |
| st-sends | 179.4 | 179.5 | 179.7 | 179.9 | 1376 1374 1374 | 1378 1376 1379 | 1.003 |

  No kernel's fastest launch at 8 workers differs by 5 percent. In the plain
  build the loop is at 44 mod 64 with 6.4.2 and 56 with 6.4.4, one layout
  a side; two of 6.4.2's three `alloc` launches were slow (3077, 3080 against
  2848 ms), so its 0.929 is not a gain. Every launch is in
  `speed-aligned/read.txt`, `speed-pad/read.txt` and `speed-plain/read.txt`.
  A system process (`mediaanalysisd`) used about one core throughout.
- **The engines (R5).** `kajo test` on the kernel image: 300 of 300 in all
  twelve launches, each under the engine asked for. Interpreted 13.6 s of
  wall clock and 5.8 s of CPU under both, hot 11.2 to 11.5 s and 4.8 to
  4.9 s under both (`engines/rows.txt`).
- **The sizes.** The release `kajo` is 4 819 336 bytes with 6.4.2 and
  4 872 088 with 6.4.4 (1.1 percent more), its `__text` section 2 263 512
  and 2 279 896.
- **arc-check (R6).** It passes with 6.4.4, 162 of 162 names, and its output
  is that of 6.4.2 line for line but for the loop's two addresses.
- **What the compiler changed.** A disassembly diff does not bind here, but
  one was cheap: of 507 functions in ten of the hot path's objects 499 are
  the same, `interpret` among them; the eight that differ are
  `gatherRoots`, three specializations of `stopWorld`, three of
  `_arrayForceCast` and `Interpreter.bind(native:)` (`disasm/list.txt`).

Found and not this module's: the kernel image is not reproducible on the
Mac. Of 20 builds a toolchain gave 9 different hashes each with 6.4.2 and
6.4.4 alike (`imgcount/count.txt`); the two compared differ in four words
at byte 2 590 288, not read further. Decision 63 had two equal builds.

### Part 2, as built

e1fd5d0a changes the pins: `.swift-version`, the image in
`scripts/linux.sh`, and the words in `scripts/linux-inside.sh` (which the
brief did not list), `scripts/gates-lib.sh`, `justfile`, `docs/CONTEXT.md`
and `docs/PROCESS.md`. Two words the brief listed stay at 6.4.2 because they
are history and not pins: `Sources/CFFI/README.md` says in which container
the Linux headers were made, and the example line at the top of
`gates-lib.sh` is a log line of 2026-11-07. The compiler asked for no
change.

### Part 3, the gates

**Not met: the core tier reads `failed=1`** in 15 556 s on d3cceb52 (code
e1fd5d0a; d3cceb52 adds this file only) and was not run again. The failure
is one test of `tsan-load`'s tools phase,
`DevelopmentAnswersTests.aSavedImageKeepsItsStops`: no reply to
`session.open` in 60 s on a resumed image with a stop standing. The same
test failed the same way under 6.4.2 on 2026-12-13 (decision 114, cause
not known), so the fault is older than this compiler. Under a clause
written before the count (`~/kajo-scratch/swift-644/thin/clause.txt`), in
the gate's own sanitizer build beside twelve loops (12 of 12 alive in
every run), it failed 0 of 3 runs of the whole tools phase and 0 of 20
runs alone with 6.4.2, and 0 of 3 and 0 of 20 with 6.4.4: no difference
seen, and nothing learned about the rate or the cause (`counts.txt`).

The failure's line is new, since decision 114's run printed none. The
protocol Process stood in
`DevProtocol class>>take:` at `lock critical:`, waiting on the Mutex's
Semaphore, and the image's only other live Process was the stopped one,
waiting in `DebugStop>>serve`. So no live Process held the lock, though
`DevProtocol class>>start` makes a new Mutex in the resumed image. Read in
`kernel/Development/DevProtocol.class.st`, no path takes that lock before
the first request. That is a reading: nothing here forced the state, and
whether the Semaphore lost its signal or a Process ended inside the lock
is not known (`check/bundles/tsan-load.tools.txt`, line 170).

The other 23 gates pass, each `leftover=0`:

```
2026-12-23 13:59:46 d3cceb52 check-tier core: 8 files from origin/master...HEAD (8aaf7ff2...d3cceb52) and the working tree (xcode=27.3/27C47)
2026-12-23 13:59:46 d3cceb52 start check-tier-test (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) bound=900s
2026-12-23 14:00:21 d3cceb52 end check-tier-test rc=0 35s leftover=0
2026-12-23 14:00:21 d3cceb52 start clean-build (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) bound=3600s
2026-12-23 14:00:42 d3cceb52 end clean-build rc=0 21s leftover=0
2026-12-23 14:00:42 d3cceb52 start swift-test-load (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) bound=3600s
2026-12-23 14:17:09 d3cceb52 end swift-test-load rc=0 987s leftover=0
2026-12-23 14:17:09 d3cceb52 start tsan-load (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) bound=10800s
2026-12-23 16:16:00 d3cceb52 end tsan-load rc=1 7131s leftover=0
2026-12-23 16:16:00 d3cceb52 start ios-check (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) bound=3600s
2026-12-23 16:16:23 d3cceb52 end ios-check rc=0 23s leftover=0
2026-12-23 16:16:23 d3cceb52 start arc-check (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) bound=3600s
2026-12-23 16:18:47 d3cceb52 end arc-check rc=0 144s leftover=0
2026-12-23 16:18:47 d3cceb52 start seeded (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) bound=2400s
2026-12-23 16:23:38 d3cceb52 end seeded rc=0 291s leftover=0
2026-12-23 16:23:38 d3cceb52 start golden (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) bound=3600s
2026-12-23 16:24:08 d3cceb52 end golden rc=0 30s leftover=0
2026-12-23 16:24:08 d3cceb52 start native-golden (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) bound=3600s
2026-12-23 16:27:08 d3cceb52 end native-golden rc=0 180s leftover=0
2026-12-23 16:27:08 d3cceb52 start native-kernel-test (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) bound=3600s
2026-12-23 16:28:59 d3cceb52 end native-kernel-test rc=0 111s leftover=0
2026-12-23 16:28:59 d3cceb52 start native-cc (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) bound=3600s
2026-12-23 16:31:26 d3cceb52 end native-cc rc=0 147s leftover=0
2026-12-23 16:31:26 d3cceb52 start native-jit (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) bound=3600s
2026-12-23 16:33:48 d3cceb52 end native-jit rc=0 142s leftover=0
2026-12-23 16:33:48 d3cceb52 start test-release (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) bound=3600s
2026-12-23 16:41:10 d3cceb52 end test-release rc=0 442s leftover=0
2026-12-23 16:41:10 d3cceb52 start model-check (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) bound=3600s
2026-12-23 16:42:31 d3cceb52 end model-check rc=0 81s leftover=0
2026-12-23 16:42:31 d3cceb52 start soak (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) bound=3600s
2026-12-23 16:47:51 d3cceb52 end soak rc=0 320s leftover=0
2026-12-23 16:47:51 d3cceb52 start fuzz (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) bound=4200s
2026-12-23 16:59:22 d3cceb52 end fuzz-kasm rc=0 601s runs=2041880 build=ok
2026-12-23 16:59:22 d3cceb52 end fuzz-snapshot rc=0 601s runs=3168506 build=ok
2026-12-23 16:59:22 d3cceb52 end fuzz-syntax rc=0 601s runs=706797 build=ok
2026-12-23 16:59:22 d3cceb52 end fuzz-protocol rc=0 601s runs=1764463 build=ok
2026-12-23 16:59:22 d3cceb52 end fuzz rc=0 691s leftover=0
2026-12-23 16:59:22 d3cceb52 start apps (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) xcode=27.3/27C47 bound=3600s
2026-12-23 17:02:37 d3cceb52 end apps rc=0 195s leftover=0
2026-12-23 17:02:37 d3cceb52 start kernel-test (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) bound=3600s
2026-12-23 17:04:59 d3cceb52 end kernel-test rc=0 142s leftover=0
2026-12-23 17:04:59 d3cceb52 start jit-default (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) bound=3600s
2026-12-23 17:07:22 d3cceb52 end jit-default rc=0 143s leftover=0
2026-12-23 17:07:22 d3cceb52 start linux (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) bound=3600s
2026-12-23 17:36:08 d3cceb52 end linux rc=0 1726s leftover=0
2026-12-23 17:36:08 d3cceb52 start new-check (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) xcode=27.3/27C47 bound=3600s
2026-12-23 17:42:54 d3cceb52 end new-check rc=0 406s leftover=0
2026-12-23 17:42:54 d3cceb52 start ab (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) bound=7200s
2026-12-23 17:48:51 d3cceb52 end ab rc=0 357s leftover=0
2026-12-23 17:48:51 d3cceb52 start matrix-mac (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) xcode=27.3/27C47 bound=21600s
2026-12-23 18:03:23 d3cceb52 end matrix-mac rc=0 872s leftover=0
2026-12-23 18:03:23 d3cceb52 start matrix-iphone (swift: Apple Swift version 6.4.4 (swift-6.4.4-RELEASE)) xcode=27.3/27C47 bound=25200s
2026-12-23 18:19:02 d3cceb52 end matrix-iphone rc=0 939s leftover=0
2026-12-23 18:19:02 d3cceb52 check-tier done core failed=1 15556s
```

By hand after the tier, on the same commit (`byhand/gates.log`):

```
2026-12-23 18:21:50 d3cceb52 end native-late rc=0 167s leftover=0
2026-12-23 18:23:35 d3cceb52 end native-memory rc=0 105s leftover=0
2026-12-23 18:23:36 d3cceb52 end lower-test rc=0 1s leftover=0
```

- **The Linux `tsan` piece**, one try: it does under 6.4.4 what it did under
  6.4.2 (decision 63). The VM tests die in the sanitizer's own check
  (`tsan_rtl.cpp:261`), the random programs then stop making progress, and
  the piece was ended by its own bound at 10 830 s (`rc=137`). Not chased.
  The changed `scripts/linux.sh` was run once alone before the tier (`build
  golden kernel-test stop`, all rc 0), and `check-tier-test` too (283
  checks).
- **Warnings.** 0 in the clean build, `ios-check`, `apps` and every product of
  `new-check`. The Linux build is not at 0 and was not before: a build from
  the start gives 55 warning lines, 39 of them in `KajoVM`, the same 55
  lines with 6.4.2 and 6.4.4 (`part2/warn-642.txt`, `warn-644.txt`). The
  tier's own line reads 0 because its build was warm. Decision 63 had 36 in
  `KajoVM`; the three more came between, with 6.4.2.
- **The fuzzers.** "libFuzzer build: ok (Apple Swift version 6.4.4)" for all
  four.
- **The tier's A/B** compares the compilers again, its base built with 6.4.2
  by the base commit's `.swift-version`: every row is 0.984 to 1.006 in
  milliseconds with instructions at 1.000 and equal checksums.
  `st-closures` reads 0.984 and 0.988, the row part 1 gives to placement.
- **Gate times** against decision 134's tier (6.4.2, macOS 27.2): most are
  within 10 s. `tsan-load` 7131 s against 6462, but 7071 in decision 135's
  run with 6.4.2 on macOS 27.3.1, so the step came before this move.
  `swift-test-load` 987 s against 854: 25 s more of build and the random
  shard 884 s against 778 (850 in part 4d's tier), one run, not explained.
  `model-check` 81 s against 61 and `linux` 1726 against 1831.

Not verified: a dmg or a hardened signature with a `kajo` built by 6.4.4;
the iPad; why eight functions differ; the four words of the kernel image.
The weekly run of 2026-12-28 is the first with 6.4.4, and its A/B's base
builds with 6.4.2.

## The main session's check

Under a rule written before the agent started
(`~/kajo-scratch/swift-644/verify/rule.txt`); outputs in
`~/kajo-scratch/swift-644/verify/out/`.

 - The diff from 8aaf7ff2 is the pins and this doc (eight files); the tree
   was clean and nothing was pushed.
 - A reader of its own (`verify/rd.py`) over the 360 raw launches of
   `part1/speed-aligned/bench.txt` gives the agent's verdict kernel by
   kernel: at 1 worker eight LEVEL and `st-closures` FASTER (0.9825 to
   0.9844 in cycles, instructions equal), at 8 workers nine LEVEL, every
   checksum the same. Its largest control is 0.0034 (`alloc`, the two
   6.4.4 clones) where the agent's verdict file says 0.0019; the bound is
   0.015 either way.
 - Warnings counted with the colour codes stripped: the release builds 0
   and the debug builds with tests 14, the same 14 under both compilers,
   all in test files. The agent's table says 0 for the debug builds; its
   grep met an escape code between the position and the word.
 - `gates.log`: every start line names 6.4.4; the one failed gate is
   `tsan-load` on `aSavedImageKeepsItsStops`; the margins table has one
   PAST, that test's own wait.
 - The test read: `answersVM` starts no protocol, so the image is saved
   with no protocol Process and the resumed target's `DevProtocol start`
   makes its Mutex new. The protocol Process then waited inside
   `Mutex>>critical:` on its first use. Which Process took the Mutex, or
   whether its Semaphore began with no signal, is not known.
 - By the main session on 9902d11b: a release build (rc 0, 69 s), the
   kernel image, `kajo test --jit off` (300 of 300, 13.7 s), `kajo test`
   with the lowering's library named (engine `jit-hot`, 300 of 300,
   11.4 s, 608 methods lowered), `just arc-check` (rc 0, 162 of 162
   names; 7 s, a warm build of the tier's).
 - Not repeated: the sanitizer, seeded and Linux runs, the padded block,
   the 46 counted runs of the failed test.
