# Cranelift in the process: the second experiment's design brief

## Status

Brief, 2026-12-07, written by the main session before anything of this
experiment ran. The owner the same day, on the first experiment
(`../cranelift-backend/`, decision 78): "The results sound good, we can
proceed with Cranelift", and to the question of the next step: the second
experiment, with no core change. Two other answers bind here: Release code
is to be emitted with Cranelift too, and the gates are to run cargo.

This is an experiment: evidence, not production code. It changes nothing
under `Sources/`, `kernel/`, `tools/` or `Tests/`. The main session builds
it, as it built the first.

## The question

The first experiment wrote an object file; the system linker and `dlopen`
did the rest. A tier that compiles while an image runs has neither, and
with Cranelift for Release the `kajo` tool itself must hold the lowering.
Three things are unproven:

1. **The lowering inside `kajo`.** Can a Swift package link a Rust static
   library, in debug and in release, and by which mechanism? What does it
   add to the tool's size and to a clean build?
2. **Code in memory the process mapped.** Compiled at start, relocated by
   the process itself, bound through the same descriptor: is it right, and
   is it the same speed as the object file's code?
3. **The hardened runtime.** What does macOS ask of a signed process that
   runs code it made?

And one number the tier's design needs: how long from the method facts to
bound code for a whole image, in the process.

## What is known

- From the first experiment: the lowering's shape (six-word functions, no
  ordinary call in a hot function), its speed against clang (1.10), 1.5 ms
  a method on the kernel image at one thread.
- `NativeModule(descriptor:)` is public and `Headless.Options.native`
  takes one, so a descriptor in memory binds as a dylib's does. Read in
  `Sources/KajoVM/Native/NativeBinding.swift` and `Headless.swift`; to be
  shown by running.
- `kajo aot` loads the image as `kajo run` does, so the oops it folds are
  the run's. `kajo run` with code made in the process will load the image
  twice, once for the facts; that time is reported apart.

## Starting positions, to be measured (say where one was wrong)

- `cranelift-jit` (the crate that maps memory and applies relocations)
  works on this Mac as it is.
- SwiftPM can link the static library through a linker setting in
  `Package.swift`.
- A process without the hardened runtime needs nothing; one with it needs
  the `allow-jit` entitlement.
- The code in memory is as fast as the object file's.

## The method

- **One crate** (`jit/`): the first experiment's lowering, generic over
  Cranelift's module kinds, with two fronts: a tool that writes an object
  file (arm K, the first experiment's shape, rebuilt from this source) and
  a C-callable function that compiles into memory and answers the
  descriptor (arm J).
- **`kajo` in a scratch copy of the tree** with an uncommitted patch
  (`kajo.diff`): the first experiment's dump as a function, the static
  library linked, and `kajo run --native-jit` and `kajo test --native-jit`
  that gather the facts, call the library and bind what it answers.
- **Kernels and tests**: the nine kernels with their published checksums,
  and the kernel image's tests.
- **The hardened runtime**: the scratch `kajo` signed ad hoc (no keychain,
  no certificate) with the hardened runtime, without and with the
  entitlement, and one kernel run under each.

## The rule, written before the numbers

Every clause that compares has its margin. The thresholds are the main
session's; the owner may move them.

1. **Correct first.** Under J every kernel's checksum and send count equal
   the interpreter's at 1 and at 8 workers, every method binds, and the
   kernel image's tests pass as they do interpreted. If one fails and is
   not fixed, nothing else is read.
2. **The same speed** (1 worker, five runs, arms K, J and K again with the
   order rotated, the median of `ms`): J over K per kernel. *Same*: the
   geometric mean is within 0.97 to 1.03 and no kernel is outside 0.95 to
   1.05, or outside K against itself widened by 0.02 if that is wider.
   Otherwise *different*, and the record says which kernels and what the
   disassembly of the two shows.
3. **From facts to bound code**: the library's own clock for the kernel
   image at one thread, and the whole start of `kajo test` against the
   dylib's. Reported; no threshold.
4. **The hardened runtime**: for each of the three signings, whether the
   kernel runs and, if not, how it fails. Reported.
5. **The build**: the mechanism that worked and the ones that did not,
   `kajo`'s size with and without the library, a clean build's time of
   the crate. Reported.

The experiment says "fits" when clauses 1 and 2 hold and some signing with
the hardened runtime runs.

## Not in this experiment

- Binding while workers run: tables that grow, publishing, freeing code.
  That is the core module after this.
- Compiling on a second thread while the image runs, and compiling only
  what is hot.
- Release with Cranelift: an iOS object, the devices, the size levers. Its
  own module (`docs/PLAN.md`), with the device rows first.
- The Linux gate's container, which holds no Rust and has no network. This
  experiment says what it would need; it builds nothing there.
- Any gate, and ThreadSanitizer over Cranelift's code.

## Work files

`~/kajo-scratch/cranelift-2/`: `tree/` (the scratch copy, removed at the
end), `target/` (cargo's, removed at the end), `mods/`, `runs/`,
`rule-DESIGN.md` and `rule-time.txt`.

## Deliverables

`RESULTS.md` beside this file, `jit/` (the crate with its `Cargo.lock`),
`kajo.diff`, the scripts, a row in `experiments/README.md`, and a decision
record.
