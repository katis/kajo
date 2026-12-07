# Cranelift in the process: the lowering inside `kajo`, its code in memory the process maps

Decision 78's answer 4 (the owner, 2026-12-07): the next step is a second
experiment with no core change. Built and measured by the main session the
same day. The brief and the rule are
`experiments/cranelift-in-process/DESIGN.md`, copied with their time
(14:41:48) and committed (0f4f480) before anything ran; the results are
`RESULTS.md` beside it. Nothing under `Sources/`, `kernel/`, `tools/` or
`Tests/` changed. No gate ran: the diff is an experiment's files and docs.

## Not met and not verified, said first

- Nothing binds while workers run: the module is compiled and bound
  before the image starts. Tables that grow, publishing and freeing code
  are the core module's.
- One starting position was wrong: cranelift-jit as it is does not run
  under the hardened runtime (below).
- arm64 macOS only, no device, no speed number at 8 workers.
  ThreadSanitizer cannot see the code; no gate and no random programs ran.
- `kajo`'s size without the library is another build's (the repository's
  release build of 2026-12-03, the same `Sources/`).
- The iOS shell was not built from the patched tree. Whether the Mac
  shell's image phase built `kajo` itself was not read from its log.
- The signings are ad hoc; a Developer ID signing and notarization with
  the entitlement were not tried.
- The Linux gate's container was not tried.

## What was built

- `jit/`: the first experiment's lowering, generic over Cranelift's module
  kinds, as a Rust static library with one C-callable function
  (`kajo_cranelift_jit`) and a second front that writes an object file
  (byte for byte the first experiment's for `fib`). `MapJit`, a memory
  provider for cranelift-jit over memory mapped for JIT use.
- `kajo.diff`: 123 lines over `Package.swift`, `Sources/kajo/main.swift`
  and `Test.swift`, applied in a scratch copy and never committed to
  `Sources/`: `kajo run --native-jit` and `kajo test --native-jit` gather
  the method facts, call the library and bind the descriptor it answers
  through `NativeModule(descriptor:)`.

## What was measured

- **Correct** (the rule's clause 1): the nine kernels' checksums and send
  counts equal the interpreter's at 1 and 8 workers, every method bound,
  with cranelift-jit's memory and again with JIT-mapped memory; the kernel
  image's 3554 methods bound and `kajo test` 271 of 271, both ways.
- **The same speed** (clause 2): in-process over the object file's code
  0.998 by the geometric mean (0.980 to 1.011), the object file's code
  against itself 0.995 to 1.014, the instruction counts equal to four
  digits. "Same".
- **From facts to bound code** (clause 3): the kernel image's facts in 113
  to 115 ms, lowering 5.43 to 5.46 s at one thread, into memory in 5 ms,
  bound in 5.3 ms. `kajo test` then takes 15.2 s of wall clock against
  11.4 s interpreted (its tests 9.6 s against 11.3): compiling a whole
  image at start loses on a ten-second run.
- **The hardened runtime** (clause 4): with cranelift-jit's own memory the
  process is killed (exit 137) without an entitlement and with
  `allow-jit`, and runs with `allow-unsigned-executable-memory`. With
  JIT-mapped memory it is refused cleanly without an entitlement and runs
  with `allow-jit`.
- **The build** (clause 5): the library links through
  `linkerSettings: [.unsafeFlags(["-L<dir>"]), .linkedLibrary(...)]` on the
  `kajo` target, debug and release, and through `swift build -Xlinker
  -L<dir>`; `LIBRARY_PATH` is not read. `kajo` is 7.33 MB against 3.80.
  The Mac shell builds from the patched tree with 0 warnings and its
  binary holds no symbol or string of Cranelift. The crate pulls 66
  others and builds clean in 39.9 s.

By the rule: "fits".

## Decided by the main session, reversible

- The memory for generated code on macOS is mapped for JIT use and the
  entitlement asked of a hardened process is `allow-jit`, the narrower of
  the two that work.

## Found, and not this record's

- The data a module's code reaches (the resume table, the descriptor)
  must lie within 2 GiB of the code. cranelift-jit's relocation fails with
  an overflow otherwise.
- With Cranelift for Release (decision 78's answer 2) every build of
  `kajo` needs the Rust library. The Linux gate's container has no Rust
  and no network.
- Write access to JIT-mapped memory is per thread: the thread that
  compiles cannot run compiled code while it writes.

## Open questions

1. Where does the tier run (decision 78's question 1, which the owner
   left until this experiment)? What this experiment adds: `kajo` grows by
   3.5 MB, a hardened app needs one narrow entitlement, and a Release
   image is covered by code made at build time on every platform.
   Recommended: development images only, macOS first.
2. The Linux gate once `kajo` holds the lowering: a container image with a
   Rust toolchain and the crates in it (a download, and Docker on the mini
   is the owner's), or the library cross-built on the Mac for Linux and
   mounted into the existing image. Recommended: cross-built and mounted,
   tried first in the Release module's part 1; it changes nothing of the
   owner's Docker.
3. Which module is briefed next: the core module for binding while workers
   run (the tier), or Release code with Cranelift (the device rows first)?
   Recommended: the Release module's part 1 first, the device rows alone.
   It is a measurement, it decides whether answer 2 of decision 78 stands
   on the phones, and the core module's brief and model can be written
   while it runs.

## The owner's answers

2026-12-07: "go with your recommendations for the questions and proceed".

1. The tier runs in development images only, macOS first.
2. The Linux gate gets the Rust library cross-built on the Mac and mounted
   into the existing container; tried first in the Release module's part 1.
3. The Release module's part 1, the device rows alone, is next; the core
   module's brief and model are written beside it.
