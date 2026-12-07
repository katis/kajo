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
was recommended): "you". Parts 3 to 5 are named and get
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

### Part 2: the lowering in the repository, beside the C generator (briefed here; next)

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

### Part 3: the product's configuration, and the slow paths (not briefed)

The subset through the lowering (free: the rule is Swift's), the send
helper, the hot forms, Cranelift's `speed_and_size`; the continuation
after a slow path (part 1's arm) and an inline SmallFloat path. Measured
on the Mac, then on the devices with decision 80's rule unchanged. The
Sample's module is 2.59 MB today at 0.962 of the full configuration's
speed.

### Part 4: the generated project and the distribution (not briefed)

`scripts/build-native.sh` in a generated project calling
`kajo aot --producer cranelift --target ...` and `libtool`, no clang;
`new-check`'s rows; the shells' `build-images.sh`; the `kajo` in the dmg.

### Part 5: the default flips and the C generator goes (not briefed)

`Sources/KajoAOT/Generator.swift`'s emitter, `native-cc`'s compile of C
and the tests' clang path removed; ADR 0015's "Built" note. What the bar
for it is, is decision 80's question 2.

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
