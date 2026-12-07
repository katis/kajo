# Cranelift in the process: results

2026-12-07, the main session, on the Mac mini (M2 Pro). The brief and the
rule are `DESIGN.md`, copied with its time (14:41:48) and committed
(0f4f480) before anything of the experiment ran. Cranelift and
cranelift-jit 0.138.1, rustc 1.100.1, swift.org 6.4.2. The tree is 0f4f480
with `kajo.diff`, built in a scratch copy; nothing under `Sources/`
changed. Raw files are in `~/kajo-scratch/cranelift-2/`.

## The answer

It fits, by the rule: the lowering runs inside `kajo`, its code runs from
memory the process mapped, it is right and exactly as fast as the object
file's code, and a process signed with the hardened runtime runs it with
the narrow `allow-jit` entitlement. Three of the four starting positions
held; one was wrong (below).

## 1. The lowering inside `kajo`

- **The Rust side** is one crate (`jit/`) built as a static library with
  one C-callable function, `kajo_cranelift_jit(text, len, report)`, which
  takes the method facts as text and answers the address of the module's
  descriptor. The crate's other front writes an object file, and for `fib`
  that file is byte for byte the first experiment's.
- **The Swift side** (`kajo.diff`, 123 lines over three files) declares the
  function with `@_silgen_name`, gathers the facts as `kajo aot` does, and
  hands the descriptor to `NativeModule(descriptor:)`. `kajo run
  --native-jit` and `kajo test --native-jit` are the two entries.
- **Linking** (the rule's clause 5):

| Mechanism | Result |
|---|---|
| `linkerSettings: [.unsafeFlags(["-L<dir>"]), .linkedLibrary("kajo_cranelift")]` on the `kajo` target | links, debug and release |
| `.linkedLibrary` alone, the directory in `LIBRARY_PATH` | `ld: library 'kajo_cranelift' not found` |
| `.linkedLibrary` alone, `swift build -Xlinker -L<dir>` | links |

  A changed library relinks `kajo` at the next `swift build`.
- **Size.** `kajo` in release is 7.33 MB with the library against 3.80 MB
  (the repository's own release build of 2026-12-03, the same `Sources/`;
  not rebuilt beside it). The static library is 27.0 MB before the link
  drops what is unused. The crate pulls 66 others (`jit/Cargo.lock`),
  against 45 for the first experiment: cranelift-jit brings the
  memory-mapping and cache-flushing crates.
- **The Mac shell.** `xcodebuild` of `KajoShell-macOS` (Release, clean) from the
  patched tree, with the unsafe flag on the `kajo` target: exit 0, 0
  errors, 0 warnings, and the app's binary holds no symbol and no string
  of Cranelift (`runs/apps-macos.txt`). The package still resolves as the
  shells' local dependency. Whether that build's image phase built `kajo`
  itself was not read from the log. The iOS shell was not built.
- **A clean build of the crate**: 39.9 s (92 s of CPU), the crates
  already downloaded.

## 2. Code in memory the process mapped

Correct (the rule's clause 1), with cranelift-jit's own memory and again
with memory mapped for JIT use: on the nine kernels the checksum and the
send count equal the interpreter's at 1 and at 8 workers and every method
binds (`runs/check-w1.txt`, `check-w8.txt`, `check-mapjit-w1.txt`,
`check-mapjit-w8.txt`). The kernel image: 3554 methods lowered and bound,
`kajo test` 271 of 271 passed, as interpreted (`kernel/test-jit.err`,
`test-mapjit.err`, `test-interp.err`). Every first run was right.

The same speed (the rule's clause 2): 1 worker, five runs, arms K (the
object file's code through a dylib), J (the same lowering in the process)
and K again, the order rotated (`runs/measure-1.txt`, `table-1.txt`).

| Kernel | K ms | J ms | J/K | K2/K | J/K instructions |
|---|---|---|---|---|---|
| arith | 225.3 | 227.8 | 1.011 | 1.014 | 1.0002 |
| fib | 416.1 | 415.4 | 0.998 | 0.995 | 0.9998 |
| sends | 979.5 | 984.2 | 1.005 | 1.005 | 1.0000 |
| alloc | 2135.4 | 2136.8 | 1.001 | 1.006 | 0.9999 |
| ivars | 480.9 | 471.2 | 0.980 | 1.003 | 0.9999 |
| walk | 3367.0 | 3362.7 | 0.999 | 0.997 | 0.9999 |
| storeheavy | 727.2 | 719.0 | 0.989 | 1.000 | 0.9998 |
| closures | 1595.3 | 1601.7 | 1.004 | 1.002 | 1.0000 |
| floats | 1865.9 | 1862.7 | 0.998 | 0.996 | 0.9999 |

Geometric mean of J/K 0.998; K against itself 1.002, from 0.995 to 1.014.
No kernel is outside the rule's bounds: "same". The instruction counts
agree to four digits, so the code is the same code; the object file's is
position-independent and the process's is not, and that changes nothing
that shows.

## 3. From facts to bound code

The library's own clock, one thread (the rule's clause 3):

| | Methods | Functions | Facts | Lowering | Into memory | Bind |
|---|---|---|---|---|---|---|
| A kernel (nine, summed) | 315 | 1268 | about 2 to 6 ms each | 273 ms | 0.03 ms each | 0.07 ms each |
| The kernel image | 3554 | 20 758 | 113 to 115 ms | 5.43 to 5.46 s | 4.6 to 5.3 ms | 5.2 to 5.3 ms |

`kajo test` on the kernel image takes 15.2 s of wall clock with the image
compiled first against 11.4 s interpreted, though its tests then run in
9.6 s against 11.3. So compiling a whole image at start does not pay for a
run of ten seconds; a tier has to compile in the background or compile
what is used. The facts are gathered from a second load of the image
here. Not measured: the same start with the dylib (the first experiment
read its bind as 7.5 ms).

## 4. The hardened runtime

The scratch `kajo` signed ad hoc, `fib` with `--native-jit`
(`runs/hardened.txt`). "Stock" is cranelift-jit's own memory (plain pages,
then protected as executable); "JIT-mapped" is `MapJit` in `jit/src/lib.rs`
(one region mapped with `MAP_JIT`, written under
`pthread_jit_write_protect_np`, the data beside it).

| Signing | Stock memory | JIT-mapped memory |
|---|---|---|
| No hardened runtime | runs | runs |
| Hardened, no entitlement | killed (exit 137) | refused cleanly: the mapping fails |
| Hardened, `allow-jit` | killed (exit 137) | runs |
| Hardened, `allow-unsigned-executable-memory` | runs | runs |

The same hardened binaries run the kernel interpreted. With JIT-mapped
memory the nine kernels at 1 and 8 workers and the kernel's 271 tests are
right, so code written by one thread runs on eight.

## Where a starting position was wrong

- "`cranelift-jit` works on this Mac as it is": only without the hardened
  runtime. Under it the process is killed unless it holds the broad
  entitlement. A memory provider of about 60 lines for JIT-mapped memory
  is needed, and the crate has the hook for one.
- Found while writing that provider: the data (the resume table, the
  descriptor) must lie within 2 GiB of the code, because the code reaches
  it with a page-relative address. Data from the ordinary heap failed with
  an overflow in cranelift-jit's relocation.

The other three held: the manifest's linker setting links the library, a
process without the hardened runtime needs nothing, and the code in
memory is as fast as the object file's.

## What this says for the tier

- The whole path exists in one process: facts, lowering, memory, bind.
  What is left for the core module is what the brief left out: tables that
  grow, publishing under running workers, freeing code.
- A Debug app with the hardened runtime needs one entitlement,
  `com.apple.security.cs.allow-jit`, and memory mapped for JIT use. Write
  access to that memory is per thread: the thread that compiles cannot run
  compiled code while it writes, which fits a compile thread that is not a
  VM worker.
- With Cranelift for Release (decision 78's answer 2) `kajo` holds the
  lowering, and `kajo` then needs the Rust library wherever it is built.
  The Linux gate's container has no Rust and no network: it needs either
  an image with a Rust toolchain and the crates in it, or the library
  cross-built on the Mac for Linux and mounted. Neither was tried.

## Not done, not verified

- Nothing binds while workers run. The module is compiled and bound
  before the image starts.
- No second compile thread, no compiling of only what is hot.
- arm64 macOS only; no device; no speed number at 8 workers.
- ThreadSanitizer cannot see the code; no gate, no random programs.
- `kajo`'s size without the library is another build's.
- The facts cross as text (2.5 MB for the kernel image, read in 19 ms). A
  tier would pass them as they are.
- A panic in the lowering is caught and answered as "the lowering
  failed"; what a failed lowering leaves mapped was not looked at.
- The signings are ad hoc. A Developer ID signing and notarization with
  `allow-jit` were not tried.

## Files

`jit/` (the crate: `src/lib.rs`, `src/main.rs`, `Cargo.toml`,
`Cargo.lock`), `kajo.diff` (the library's directory written as
`KAJO_CRANELIFT_LIB_DIR`), `check.sh`, `measure.sh`, `table.py`. In
`~/kajo-scratch/cranelift-2/`: `rule-DESIGN.md` and `rule-time.txt`,
`runs/` (every raw line and table, the hardened matrix, the Mac shell's
build log), `kernel/` (the kernel image's test outputs), `hardened/` (the
signed copies and the two entitlement files).
