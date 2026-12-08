# Release code emitted with Cranelift

## Status

Brief, 2026-12-07, by the main session. The owner the same day, to
decision 78's question about the two producers: "Cranelift for Release
too" (against the recommendation to keep both), and to decision 79's
questions: "go with your recommendations for the questions and proceed".
The recommendation taken there: this module's part 1 first, the device
rows alone.

Part 1 was built by the main session, as the two experiments were
(decision 80). Part 2 is briefed below and is built by the main session
too: the owner, 2026-12-07, to this brief's first question (a build agent
was recommended): "you". Part 2 is built (decision 81; "Part 2 as
built" at the end, with the tier's result). Part 3 is briefed in a file
of its own, `cranelift-release-part-3.md`, and is a build agent's (the
owner, 2026-12-07, decision 81's answers). Parts 4 and 5 are named and get
their own brief before anyone builds them.

## What it is

Today `kajo aot` writes C and clang compiles it at an app's build time
(ADR 0015, AOT 2). The owner's decision makes Cranelift the one producer
of native code: `kajo aot` writes object files with the Rust lowering, no
C and no C compiler in the path, and `Sources/KajoAOT/Generator.swift` is
removed last. The interpreter stays as it is.

## What is known (check these before building on them)

- On the Mac mini, 1 worker, Cranelift's module takes 1.10 times clang
  `-O2`'s time on the nine kernels (0.99 to 1.21), compiles in a twentieth
  of the CPU and is no larger (decision 78, d756a4b). No device number
  exists.
- The lowering as a library inside `kajo` links and runs (decision 79).
- On the devices (decision 80, part 1 below): correct on the iPhone 13 Pro
  and the iPad Pro; 1.11 and 1.04 of clang's time over twelve kernels;
  `floats` 8 to 9 percent slower than interpreted on both; a kernel
  image's module 11.8 MB against the product's 2.3. The library
  cross-built on the Mac runs in the Linux gate's container.
- Read on 2026-12-07 while writing this brief: Xcode's linker refuses the
  lowering's object for iOS ("building for 'iOS', but linking in object
  file built for 'macOS'"). The lowering needs an iOS target.
- `apps/Shared/build-images.sh` with `KAJO_SHELL_AOT=1` builds each
  bundled image's module as a signed dylib, in `kajo aot`'s default
  (product) configuration; the shells bind it with `native=1`
  (`Sources/KajoShellCore/Runtime.swift`), and `mode=golden` runs one
  kernel a launch.
- AGENTS.md on devices: the phone core overlaps little independent work
  with a miss; a thermal state is a label; a comparison of two engines is
  read with each block's thermal state, and rows are interleaved.

## What the decision costs, to be measured or answered here

1. Speed on the devices, where no JIT can make it up.
2. ThreadSanitizer over generated code: `native-cc` compiles the generated
   C sanitized today, and nothing can instrument Cranelift's output.
3. AOT 2's size levers (the subset, the send helper, cold functions for
   size: the Sample's module is 2.59 MB against 14.06 at `--full`).
4. `kajo` then needs the Rust library wherever it is built, the Linux
   gate's container among them.

## Parts

### Part 1: the device rows (built; "Part 1 as built" at the end)

Nothing under `Sources/`, `apps/`, `kernel/`, `tools/` or `Tests/` is
committed. A scratch copy of the tree carries an uncommitted patch
(`experiments/cranelift-device/device.diff`): the method dump of the first
experiment, `build-images.sh` building two more modules for each golden
kernel, and the shells choosing a module by `native=<name>`.

Arms, all in one installed bundle so the rows interleave:

- I: interpreted.
- P: `kajo aot`'s defaults with the product's flag, as shipped today.
- C: `kajo aot --full`, Xcode's clang for iOS at `-O2`.
- K: the Cranelift lowering (the first experiment's shape), an iOS object
  linked by Xcode's linker.
- C2: C again, the base against itself.

Kernels: the nine kasm kernels and the three Smalltalk kernels (`sends`,
`ivars`, `closures`, each a whole kernel image's module). `mode=golden`,
one kernel a launch, 1 worker, three runs with the arms' order rotated
each run, the thermal state on every line. iPhone 13 Pro, then iPad Pro
12.9 (3rd generation); never while anything measures on the mini.

**The rule, written before the rows** (the thresholds are the main
session's; the owner may move them):

1. *Correct first.* Every K row has `ok=1`, the send count of its I row
   and `native=loaded`. If one fails and is not fixed, no speed number of
   that device is read.
2. *Speed, per device*, the ratio K over C by the medians of `ms`. With s
   the half-width of C2 over C on that device (at least 0.02):
   - *stands*: the geometric mean is at most 1.15 and no kernel is above
     1.30 + s;
   - *does not stand*: the geometric mean is above 1.25, or K is slower
     than I on some kernel by more than s;
   - *near*: anything between; the record names the kernels and no arm is
     added for the verdict.
3. *Thermal.* Each arm's rows by thermal state are tabulated. If any arm
   has a row at `serious` or worse, the device's block is run once more
   after a wait and both blocks are shown.
4. *Against what ships*: K over P per kernel and the three modules' text
   bytes. Reported; no threshold. It is the number the size levers of part
   3 are weighed against.

Also in part 1, after the rows: the Rust library cross-built on the Mac
for Linux and linked in the Linux gate's container (decision 79's answer
2). Reported as tried or not tried, with what failed.

### Part 2: the lowering in the repository, beside the C generator (built; "Part 2 as built" at the end)

The owner, 2026-12-07, with part 1's rows known: "go with cranelift for
release" (decision 80). Part 2 puts the Rust lowering into the product as
a second producer that `kajo aot` can be told to use, with every native
gate run on both. It does not change what an app ships: the default stays
the C generator until part 5.

**What it builds**

- `lower/`, a Cargo crate at the repository's root: the experiments'
  lowering (`experiments/cranelift-in-process/jit/src/lib.rs`), read again
  line against `Sources/KajoAOT/Generator.swift`, with its `Cargo.lock`
  and a pinned toolchain file. Its front for an object file takes a target
  triple. The front that compiles into memory is the tier's and stays out
  until the tier's module.
- `scripts/lower-build.sh`: `cargo build --release --locked` into
  `.build/lower/`, the one place cargo is called. `just build`, the gates'
  clean build, `apps/Shared/build-images.sh` and `scripts/dist.sh` call it
  before `swift build`.
- `Sources/KajoAOT`: the facts and the layout constants handed to the
  library through one C-callable function as a versioned byte block (the
  constants are data, so the layout hash stays Swift's), and
  `kajo aot --producer c|cranelift [--target <triple>]` writing either the
  C files or one object file. The subset rule (`AOTSubset`) stays in Swift
  and feeds both producers.
- The tests' native support (`Tests/KajoVMTests/Native/NativeSupport.swift`,
  `NativeCache.swift`): a producer named by `KAJO_NATIVE_PRODUCER`, the
  Cranelift one linked by the system linker with no C compiler.
- `scripts/native-check.sh`: each of `golden`, `kernel-test` and `cc` run
  for both producers; for Cranelift `cc` is "an object for the Mac and for
  iOS that the linker takes, the descriptor's fields at the Swift mirrors'
  offsets, Cranelift's own verifier on".
- The Linux gate: the library cross-built on the Mac
  (`aarch64-unknown-linux-gnu`) into the gate's build directory before the
  container starts (decision 79's answer 2; tried in part 1).
- `scripts/check-tier.sh`: `lower/` a core directory; `docs/PROCESS.md`:
  cargo may fetch the locked crates (decision 78's answer 3).

**Starting positions, to be measured in step 1 (say where one was wrong)**

- A linker setting with a path relative to the package (`.build/lower/...`)
  links `kajo`, the test bundles and `fuzz-kasm` in debug and release, and
  the shells' Xcode builds and `just ios-check` do not see it. (The
  experiment used an absolute path.)
- The byte block costs less than the text dump's 19 ms for a kernel image.
- Cranelift's verifier on costs under a tenth of the lowering's time.
- The cross-built library goes through `scripts/linux.sh` as it went
  through the trial's one container.
- `cargo build` adds about 40 s to a clean build and nothing to a warm one.

**Steps**

1. Measure the five positions above with patches that are not committed.
   Build nothing else.
2. The crate, the build script, the interface, `--producer`.
3. The tests' producer switch; the whole native suite under Cranelift.
4. The gates: `native-check.sh`, the Linux gate, the tier tool's rows.
5. The module doc's "As built", the hand-back.

**What replaces the sanitized compile of generated C**

Nothing can instrument Cranelift's output, so that layer is lost for this
producer and the brief does not pretend otherwise. What stands in its
place, all in the gates:

- the C producer kept as an oracle until part 5: for the nine kernels and
  the three Smalltalk kernels the two modules give the same checksum, send
  count and native send count, at 1 and 8 workers;
- the kernel's and the tools' tests under each producer;
- the native random programs in every configuration under each producer;
- Cranelift's verifier on in every gate;
- ThreadSanitizer over the VM with a Cranelift module bound, which sees
  the VM's side of every slow path.

Part 5 removes the first of these. That cost is named in its brief.

### Part 3: the product's configuration, and the slow paths (built: `cranelift-release-part-3.md`, decision 82)

The brief is `docs/modules/cranelift-release-part-3.md` (2026-12-07, after
the owner's answers to decision 81). What this section said before it:

The subset through the lowering (free: the rule is Swift's), the send
helper, the hot forms, Cranelift's `speed_and_size`; the continuation
after a slow path (part 1's arm) and an inline SmallFloat path. Measured
on the Mac, then on the devices with decision 80's rule unchanged. The
Sample's module is 2.59 MB today at 0.962 of the full configuration's
speed.

### The size part (built: `cranelift-release-size.md`, decision 83)

The owner, 2026-12-08 (decision 82's answers): a part of its own before
part 5. What the product module's text is made of, and the levers a rule
written first lets through. Built the same day: one lever passed
(`--cold-send-helper`), the product module is 1.51 of the C product's
text (2.09 before) at the same speed, and by the rule's text that "does
not stand". The owner: "Remove anyway"; it does not hold part 5.

### Part 4: the generated project and the distribution (built: `cranelift-release-part-4.md`, decision 84)

`scripts/build-native.sh` in a generated project calling
`kajo aot --producer cranelift --target ...` and `libtool`, no clang;
`new-check`'s rows; the shells' `build-images.sh`; the `kajo` in the dmg.
Built 2026-12-08: the lowering is linked into the distributed `kajo`,
the object's platform comes from the triple, and the rule's three
clauses are met on the Mac, the iPhone and the iPad.

### Part 5: the default flips and the C generator goes (built: `cranelift-release-part-5.md`, decision 85)

`Sources/KajoAOT/Generator.swift`'s emitter, `native-cc`'s compile of C
and the tests' clang path removed; ADR 0015's "Built" note. The bar was
decision 80's device rule (decision 81's answer 1) until the owner's
answer of 2026-12-08 to decision 82: "just remove the old code generator,
and we can work on the iPhone speed when the other work is done." The C
generator is removed without that rule. Its brief says what stands in
place of the oracle (the C producer's native sends) and of `native-cc`'s
sanitized compile of generated C.

## Tests

Part 1 has none of its own: its checks are the kernels' published
checksums, the send counts and the bind lines on the device.

Part 2, before the code where possible:

- Every test under `Tests/KajoVMTests/Native/` and the native random
  programs pass with `KAJO_NATIVE_PRODUCER=cranelift`. Tests of a new
  engine cannot fail on the starting commit; their evidence is the broken
  variants.
- Broken variants, each failing a named check: the two the C generator has
  (`brokenNoSendCount`, `brokenNoFlushAtPoll`) carried into the lowering,
  and two for its own shape: a slow path that does not flush the operands
  before its tail call, and a continuation that does not reload them.
- The two producers agree (the oracle above), as a test and in the gate.
- The interface: a block of another version is refused with a line, a
  truncated block is refused, and a panic in the library is an exit code
  and a line, never a trap of `kajo`.
- The descriptor the object holds read back at `ModuleOffset`,
  `GroupOffset` and `ResumeOffset`.
- `KAJO_FUZZ_AOT=1` runs the lowering as well as the generator over every
  image a kasm fuzz input loads.
- A release build of an app links nothing of the crate: `new-check` on the
  binary, by symbol and by string.

## The bar (part 2)

- Step 1's five positions measured and written, each with its file.
- The whole native suite and the three native gates pass under both
  producers; the oracle test passes; each broken variant fails its check.
- `kajo aot --producer cranelift` for the kernel image: every method
  bound, none declined, `kajo test` as interpreted.
- The default producer is unchanged: a module made without `--producer`
  is byte for byte the starting commit's.
- `just check` on the final code commit: the core tier, with the Linux
  gate building `kajo` with the library, and the aligned A/B showing the
  interpreter and the C producer's code unchanged.
- `just ios-check`, `just apps` and `new-check` unchanged in what they
  build; no Release or iOS binary holds a symbol of the crate.
- The gate times against the previous module's `gates.log`, cargo's share
  said.

## The bar (part 1)

- The rule's four clauses read for the iPhone and the iPad from raw rows
  kept in `~/kajo-scratch/cranelift-device/`.
- The Linux trial reported.
- `experiments/cranelift-device/RESULTS.md`, a decision record, and the
  devices left as they were (the shell reinstalled from the repository's
  own tree is not owed: the next device run builds it).

## Rules of the house that bind here

Devices only through the repository's scripts; a signing prompt is the
owner's and is reported, not answered; one thing measures at a time; rows
with their thermal state; a rule's clause no tighter than the spread;
cheating builds never committed; files added by name.

## Not in this module's part 1

Any committed change to the product; the Sample app or a generated
project; 8 workers; the scenario matrix; the tier that compiles while an
image runs (its own module, for development images on macOS).

## Not in part 2

The tier that compiles while an image runs and the front that compiles
into memory; the product's size levers and any change to the lowering's
slow paths (part 3); the generated project and the dmg (part 4); any
change of default (part 5); x86-64; Windows.

## Deliverables (part 2)

The crate, the build script, the interface and `--producer`; the tests
and the gates on both producers; this doc's "As built"; a hand-back map
(commits, each number with its file, `gates.log`, deviations, not done,
found and not the module's, open questions, processes checked dead).

## Open questions

Decisions only; build the recommended option where one is given.

1. Who builds part 2: a build agent from this brief, as `docs/PROCESS.md`
   has it, or the main session, as the experiments were built?
   Recommended: a build agent. It is product code in a core directory with
   a three-hour gate run, which is what the process is for.
2. The bar for part 5 (decision 80's question 2). Recommended: part 1's
   rule read again on both devices after part 3, and "stands" required.
3. The toolchain pin (`rust-toolchain.toml`) makes rustup fetch that
   version on a machine that lacks it. Recommended: yes, pinned to the
   version on the mini (1.100.1); it is the same kind of fetch as the
   crates'.

## Part 1 as built (2026-12-07)

`experiments/cranelift-device/RESULTS.md`; the record is
`docs/decisions/80-cranelift-device-rows.md`. By the rule's clause 2 the
speed "does not stand" on the iPhone and on the iPad: correct everywhere
and 1.04 (iPad) to 1.11 (iPhone) of clang's time over twelve kernels, but
slower than the interpreter on `floats` on both and 1.34 of clang's on
`st:closures` on the iPhone. The Linux trial worked. The later parts wait
for the owner's answer to that record's first question.

## Part 2 as built (2026-12-07, the main session)

Starting commit 75fb9cb. Rust 1.100.1 (pinned), Cranelift 0.138.1,
swift.org 6.4.2, Apple clang 21.0.0. Work files in
`~/kajo-scratch/cranelift-release/`.

### Step 1: the five starting positions

| Position | Measured | Held? |
|---|---|---|
| A linker setting with a path relative to the package links `kajo` | links from the package root and from another directory with `--package-path` (`step1/a-link.txt`) | yes, and not used: see the first deviation |
| The byte block costs less than the text's 19 ms | not built; the text costs 18 ms to read and about 40 ms to write of 5.4 s for the kernel image, 1 percent (`step1/bcd-verifier-facts.txt`) | moot |
| Cranelift's verifier costs under a tenth of the lowering | 5.42 s with it and 3.33 s without for the kernel image's 3554 methods, three runs each: 39 percent | **no** |
| The cross-built library goes through `scripts/linux.sh` | yes, as a static library only: the crate's dynamic form needs a Linux linker the Mac lacks (the first run of the gate failed on it) | yes, with that change |
| `cargo build` adds about 40 s to a clean build and nothing warm | 37 s cold, 0 to 2 s warm | yes |

The verifier was on, as Cranelift's default, in every number of the three
experiments. Without it the lowering takes 0.94 ms a method on the kernel
image, not 1.52. It stays on by default here (`kajo aot --no-lower-verify`
turns it off), because it is one of the checks that stand where the
sanitized compile of C stood.

### Deviations from the brief, each the main session's and reversible

1. **The lowering is a dynamic library loaded when asked, not a library
   linked by the manifest.** The relative linker setting works, but every
   build of a target that links `KajoAOT` would then need cargo to have
   run first: 62 call sites of `swift build`, `swift test` and `swift run`
   in 19 scripts, the iOS shell's image phase (a clean PATH with no cargo)
   and the Linux container among them, and `scripts/ab.sh` builds each
   side in its own copy. Loaded at run time, no build of the package
   changes and no binary holds the crate; a missing library is a refusal
   with a line. `KAJO_LOWER_LIB` names it, else it is found beside the
   executable or in `.build/lower/release/`.
2. **The facts cross as text with a version line, not a byte block.** One
   percent of the lowering's time, and a person can read it.
3. **Positions b and c were measured with the product code**, after step
   2, because the experiments' method dumps had been removed.
4. **`kajo aot --producer cranelift` takes the subset rule and none of
   the C generator's other levers** (`--hot`, the send helper, the shared
   tails, cold functions for size). They are part 3's.
5. **The random programs run under the lowering as a test of every gate**
   (`randomProgramsAgreeWithTheirModelUnderTheLowering`), not only under
   `KAJO_NATIVE_PRODUCER`.

### What was built

- `lower/`: the crate `kajo-lower` (`src/lib.rs`, 1733 lines with its six
  unit tests; `Cargo.lock`, 45 crates; `rust-toolchain.toml`). One entry,
  `kajo_lower_object(facts, len, triple, flags, out_path, report, message,
  message_len)`, and `kajo_lower_abi()`. The facts' reader refuses another
  version, a line that does not parse, a method without its `end` and a
  missing layout constant; a target that is not arm64 or that Cranelift
  does not know is refused; a panic is caught and answered as a failure.
- `scripts/lower-build.sh` (`host`, `linux`, `test`): the one place cargo
  is called, into `.build/lower/`.
- `Sources/KajoAOT/Lowering.swift`: `NativeProducer`, `AOTLowering`
  (`facts`, `flags`, `object`, `libraryPath`, `hostTriple`),
  `LoweringReport`, `LoweringError`. `AOTOptions` gained `lowerVerify`,
  `brokenLowerWrongFlush` and `brokenLowerWrongReload`.
  `Sources/KajoVM/Native/NativeBinding.swift` gained
  `nativeLibrarySymbol`, the one core line of the module.
- `kajo aot --producer c|cranelift [--target <triple>]
  [--no-lower-verify]`: with `cranelift`, one file `kajo_native.o` and the
  line `producer=cranelift target= options= methods= groups= declined=
  excluded= resumePoints= functions= bytes= readMs= factsMs= lowerMs=
  generateMs=`.
- The tests: `NativeTest.producer` (`KAJO_NATIVE_PRODUCER`),
  `producerOverride` (a test's own), `lowered(for:)`, `lowerLibrary`;
  `Tests/KajoVMTests/Native/LoweringTests.swift`; the random programs'
  third test with tallies of its own.
- `scripts/native-check.sh`: the configurations `lowered-subset` and
  `lowered` beside `product` and `full`, the oracle in `golden`, an
  object for the Mac and for iOS in `cc`.
- The Linux gate: `scripts/linux.sh` cross-builds the static library into
  the gate's build directory (`KAJO_LOWER_BUILD` a stand-in for its test);
  `scripts/linux-inside.sh` links the shared library in the container,
  exports `KAJO_LOWER_LIB` and runs ten kernels under the lowering in
  `golden`.
- `scripts/test-bundles.sh`, `just test` and `just test-release` build the
  library first. `scripts/check-tier.sh`: `lower/` a core directory, a row
  for `lower-build.sh` (the three native gates).
  `scripts/check-tier-test.sh`: 226 checks. `scripts/new-check.sh`: no
  app's binary holds a string of the crate. `fuzz-kasm` under
  `KAJO_FUZZ_AOT=1` lowers every image an input loads. `docs/PROCESS.md`:
  cargo's fetch as the one exception.

### Tests

`LoweringTests`, seven, all passing (`swift test --filter`, 1.8 s):

| Test | What it shows |
|---|---|
| the two producers and the interpreter agree | three programs: the answer, the send count, and the two modules' native sends |
| a send the lowering does not count | broken variant: fewer sends counted than the whole lowering's |
| an operand left out of the frame at a poll | broken variant: 9000 is not answered under `preemptEveryPoll` |
| a slow path that flushes the wrong operands | broken variant: `17 // 5` answers 1 (`7 // 7`) |
| an entry that reloads the wrong operands | broken variant: 40 answers 27 (`7 + 20`) |
| the descriptor at the mirrors' offsets | magic, version, layout hash, the three oops, every group's hash, order and code length, every resume entry |
| what the lowering refuses | another version, no version line, a truncated text, a line that does not parse, a target that is not arm64, a target unknown to Cranelift, a panic inside the library, a library that does not load |

Each broken variant fails its check with a value the variant defines.
Tests of a new engine cannot fail on the starting commit, which has none.

- The random programs under the lowering: 23 configurations, ten seeds
  each by hand in 17 s, none failing; a hundred seeds a configuration in
  the gates.
- By hand, `KAJO_NATIVE_PRODUCER=cranelift KAJO_NATIVE_HARNESS=1
  KAJO_NATIVE_RUNTIME=1 swift test`: 527 tests in 8 suites passed in 836 s
  and 219 in 41 suites in 101 s, no issue recorded
  (`suite-native-lowered.txt`). Every harness and runtime test of the VM
  suite ran on the lowering's modules.
- By hand, `KAJO_FUZZ_AOT=1 scripts/fuzz.sh kasm 120` with the library:
  "libFuzzer build: ok", 92 992 runs in 121 s, no crash and no refusal
  (`fuzz-aot-1.txt`).
- The crate's own six unit tests: `scripts/lower-build.sh test`.

### The native gates on both producers (by hand, before the tier)

- `golden` (`native-golden-1.txt`): the twelve kernels in four
  configurations, every checksum and send count right. The oracle: the
  lowering's module makes exactly the C producer's native sends in the
  same configuration, for every kernel, in the full and in the subset
  configuration; at 8 workers its checksum and send count are the
  interpreter's. 4 min 41 s for the four.
- `kernel-test` (`native-kernel-test-1.txt`): the kernel's 271 tests and
  the tools' 332 pass under each; the lowering binds what the C producer
  binds (3554 of 3554 and 4490 of 4490 with every method; 1583 of 3554 and
  1881 of 4490 with the subset), none declined.
- `cc` (`native-cc-1.txt`): an object for `aarch64-apple-darwin` and one
  for `arm64-apple-ios18.0`, linked, the descriptor exported. The kernel
  image's object: 14.95 MB with every method (the C files' objects 18.06
  MB), 5.87 MB with the subset (the C files' 4.35 MB).
- The Linux gate, pieces `build golden vm-tests` (`linux-1.txt`): ten
  kernels under the lowering in the container, each the published
  checksum; 526 VM tests, none failed, the lowering's among them.

### Found, and not this part's

- `st-closures` under the lowering takes 1.39 of clang's time on the Mac
  too (1828 against 1317 ms, one run each in the golden gate). Decision 80
  called it an iPhone result; the Mac's rows of the first experiment did
  not hold the Smalltalk kernels. It is the iPad that does not show it.
- With the subset the lowering's module for the kernel image is 1.35
  times the C producer's (5.87 against 4.35 MB of objects): part 3 starts
  from there, not from 5 times.

### Not done, not verified

- Nothing ships: the default producer is the C generator, and no app, no
  generated project and no release script uses the lowering.
- ThreadSanitizer cannot see the lowering's code. What stands in its
  place is listed above under "What replaces the sanitized compile".
- The lowering was checked by its results against the C generator's, not
  read line against line a second time.
- x86-64 is refused, not built.
- Not a rate: the lowering's tests under the loaded sanitizer ran once.

### The tier (072d016)

`just check` chose the core tier from 24 files and ran its 22 gates on
072d016, the final code commit, in 8939 s: `failed=0`, every gate
`rc=0` and `leftover=0` (`~/kajo-scratch/cranelift-release/check/gates.log`;
swift.org 6.4.2 first on PATH). The last core tier before it is the
seeded walk's (e2e0037, 8116 s).

| Gate | Result | Before, s | Now, s |
|---|---|--:|--:|
| `check-tier-test` | 226 checks | - | 32 |
| `swift-test-load` | 746 tests in five phases (521 VM, 180, 39, 4, 2), no issue | 433 | 509 |
| `tsan-load` | the same 746, 0 sanitizer reports; two tests left to the weekly run as before | 2796 | 2810 |
| `arc-check` | 162 of 162 names; each of the 157 symbols has the instruction count it had on e2e0037 (its build was warm from the run by hand) | 46 | 7 |
| `seeded` | 17 tests, the default `kajo` holds no symbol of the scheduler | 178 | 200 |
| `native-golden` | twelve kernels in four configurations, the oracle on both lowered ones | 162 | 284 |
| `native-kernel-test` | 271 and 332 tests in each of the four | 92 | 156 |
| `native-cc` | the C files for the Mac and iOS with 0 warnings; the lowering's object for each, linked | 40 | 57 |
| `test-release` | 521 tests, `verify=all` | 179 | 173 |
| `soak` | six random-program tests, the lowering's among them | 64 | 168 |
| `fuzz` | "libFuzzer build: ok" four times; 2.05, 3.22, 0.77 and 1.78 million runs, no crash | 646 | 625 |
| `linux` | six pieces; `golden` 22 kernels, 10 of them lowered; 526 VM tests plain and beside 12 of 12 loops, `findings_skipped=2` | 695 | 1086 |
| `new-check` | every app row `lowering=0` | 278 | 277 |
| `ab` against 75fb9cb | 1 worker 0.997 to 1.004, instructions 1.000 on every row, checksums the same | 335 | 334 |
| `matrix-mac` | 159 rows, no launch failed, no checksum wrong, 0 fallbacks | 847 | 863 |
| `matrix-iphone` | 159 rows, no launch failed, no checksum wrong, 0 fallbacks | 911 | 936 |

`clean-build`, `ios-check`, `golden`, `model-check`, `apps` and
`kernel-test` passed at their earlier times.

What the tier's own files add:

- **The lowering's tests under the loaded sanitizer**: the seven
  `LoweringTests` and the random programs' 23 configurations passed
  (`bundles/tsan-load.vm.txt`, `tsan-load.random.txt`).
- **The A/B at 8 workers** read 0.976 to 1.050 (`fib` 1.050 with
  instructions at 1.001), inside what one commit against itself reads
  there (decisions 66 and 72). The module's one core line is a function
  nothing in a hot path calls.
- **The lowering against the C producer on the Mac, from the golden
  gate's single runs**: 1.15 by the geometric mean of twelve kernels with
  every method (1.01 to 1.42), 1.10 with the subset against the
  product's module (0.92 to 1.51). `st-closures` is the largest in both
  (1.42 and 1.51), `floats` 1.26 and 1.21 and level with the interpreter
  (1.02 and 1.01). One run each, so a reading, not a row.
- **What the new tests cost**: the Linux gate's VM pieces went from 267
  and 292 s to 452 and 494 s (526 tests against 517), its `golden` from 30
  to 73 s, the soak from 64 to 168 s, the native gates from 294 to 497 s
  together, `swift-test-load` from 433 to 509 s. The loaded sanitizer gate
  is level (2810 against 2796 s). In all the tier is about 14 minutes
  longer. Why the nine tests cost the Linux pieces three minutes each and
  the Mac's sanitizer gate nothing was not looked for.
- **The margins table**: no row THIN or PAST.
- **The iPhone's matrix ran at "serious" throughout** (the phone had run
  the device rows that afternoon). Its ring rows under the stop-the-world
  oracle missed 4, 3 and 32 frames of 1200, where the two tiers before
  read 1 to 6 a row; the longest stop was a 22.7 ms scavenge. The VM's
  code did not change and the shells load nothing of the lowering. Seen
  once, in the oracle mode, on a hot phone; not repeated.
