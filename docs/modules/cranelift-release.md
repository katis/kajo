# Release code emitted with Cranelift

## Status

Brief, 2026-12-07, by the main session. The owner the same day, to
decision 78's question about the two producers: "Cranelift for Release
too" (against the recommendation to keep both), and to decision 79's
questions: "go with your recommendations for the questions and proceed".
The recommendation taken there: this module's part 1 first, the device
rows alone.

Part 1 is built by the main session, as the two experiments were. Parts 2
onward are not briefed in detail here: they are decided from what part 1
prints, and get their own brief before anyone builds them.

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

### Part 1: the device rows (this brief's only built part)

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

### Later parts (named, not briefed)

2. What replaces the sanitized compile of generated C.
3. The size levers in the lowering, to the product's configuration.
4. `kajo aot` writing objects; the generated project's build phase and
   `new-check`; the three native gates on the new producer; cargo in the
   gates and the Linux gate.
5. `Sources/KajoAOT/Generator.swift` removed.

## Tests

Part 1 has none of its own: its checks are the kernels' published
checksums, the send counts and the bind lines on the device.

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

## Open questions

None before part 1. Part 1's record asks what its rows raise.

## Part 1 as built (2026-12-07)

`experiments/cranelift-device/RESULTS.md`; the record is
`docs/decisions/80-cranelift-device-rows.md`. By the rule's clause 2 the
speed "does not stand" on the iPhone and on the iPad: correct everywhere
and 1.04 (iPad) to 1.11 (iPhone) of clang's time over twelve kernels, but
slower than the interpreter on `floats` on both and 1.34 of clang's on
`st:closures` on the iPhone. The Linux trial worked. The later parts wait
for the owner's answer to that record's first question.
