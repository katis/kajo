# The repository moves to Swift 6.4.4

## Status

Briefed 2026-12-23 by the main session, after decision 135. The owner the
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
