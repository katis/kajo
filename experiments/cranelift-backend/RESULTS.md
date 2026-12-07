# Cranelift as a backend for the native engine: results

2026-12-07, the main session, on the Mac mini (M2 Pro). The brief and the
rule are `DESIGN.md`, written and copied with its time (13:53:55) before the
first kernel ran. Cranelift 0.138.1, rustc 1.100.1, Apple clang 21.0.0,
swift.org 6.4.2. The tree is d756a4b with the dump patch (`dump.diff`), built
in a scratch copy; nothing under `Sources/` changed. Raw files are in
`~/kajo-scratch/cranelift/`.

## The answer

Cranelift fits the native engine and the VM needs no change for it. Its
code runs the nine kernels at 1.10 times clang's time (geometric mean; 0.99
to 1.21 by kernel) and compiles a method in about a twentieth of clang's
CPU time. Its module binds every method of the kernel image and passes the
kernel's 271 tests.

By the letter of the rule the speed clause reads "not a candidate", on one
kernel: `floats` under Cranelift takes 1.004 times the interpreter's time.
That ratio is inside the spread of the base against itself (0.988 to
1.011), and the clause had no margin, which is a fault of the rule as the
main session wrote it. Without that one clause the numbers are the rule's
"candidate". Both readings are here; the verdict is the owner's.

## 1. Does it fit? Yes

- **Tail calls.** The tail convention and `return_call_indirect` give the
  engine's flat stack: 300 million chained steps in the probe, 80 million
  native sends in `fib`.
- **The VM's slow paths.** Ordinary calls in the C convention through the
  interface table, from the shared functions only.
- **The post-store check.** `atomic_store` and `atomic_load` are `stlr` and
  `ldar`, the pair clang emits (`stlur`, `ldar`); 22 of each in
  `storeheavy`'s module from both. A relaxed load is a plain load.
- **The descriptor.** Data objects with relocations hold the resume table,
  the group table and `kajo_native_module`. The system linker makes a
  dylib of the one object file and `kajo run --native` binds it. No C
  compiler is in the path.
- **Correct** (the rule's clause 1): on the nine kernels the checksum and
  the send count equal the interpreter's at 1 and at 8 workers, every
  method binds, none is declined (`runs/check-w1.txt`, `check-w8.txt`). One
  run a kernel with every VM verifier on (`--verify-level all`) gives the
  same checksums, with 332 verifier runs in `alloc`, 32 in `walk` and 3 in
  `closures` (`runs/check-verify.txt`). The first run of every kernel was
  right; no fault was found and fixed on the way.

## 2. How fast is its code?

1 worker, five runs, the four arms' order rotated each run, the median of
the run line's `ms` (`runs/measure-1.txt`, `runs/table-1.txt`; `measure.sh`,
`table.py`). I is interpreted, C is `kajo aot --full` with clang `-O2`, K
is Cranelift at `opt_level=speed`, C2 is C again.

| Kernel | I ms | C ms | K ms | K/C | C2/C | K/I | K/C instructions |
|---|---|---|---|---|---|---|---|
| arith | 1822.4 | 195.6 | 227.3 | 1.162 | 0.997 | 0.125 | 1.333 |
| fib | 1394.3 | 400.7 | 411.2 | 1.026 | 1.003 | 0.295 | 1.120 |
| sends | 1694.3 | 900.9 | 981.0 | 1.089 | 0.994 | 0.579 | 1.089 |
| alloc | 2923.1 | 2137.1 | 2160.5 | 1.011 | 1.002 | 0.739 | 1.053 |
| ivars | 1811.4 | 413.8 | 478.6 | 1.157 | 1.011 | 0.264 | 1.095 |
| walk | 3621.1 | 3359.0 | 3328.9 | 0.991 | 1.004 | 0.919 | 1.066 |
| storeheavy | 2107.9 | 599.5 | 720.7 | 1.202 | 0.988 | 0.342 | 1.426 |
| closures | 3162.3 | 1511.9 | 1591.5 | 1.053 | 1.001 | 0.503 | 1.096 |
| floats | 1850.5 | 1539.4 | 1858.3 | 1.207 | 1.004 | 1.004 | 1.189 |

Geometric mean of K/C: 1.097 by the medians, 1.098 by the fastest runs.
The base against itself: 1.000, from 0.988 to 1.011. Every checksum is
equal across the arms. The machine was not silent (load average 4.8 at the
start, 2.4 at the end; `runs/beside-start.txt`, `beside-end.txt`); the
fastest runs give the same ratios as the medians to 0.01.

What the disassembly shows for the gap: Cranelift puts a condition in a
register and tests it (`cset`, then `tst`, then a branch) where clang
branches on the flags; `storeheavy`'s module has 506 `cset` under K and
none under C. It runs 1.16 times clang's instructions for 1.10 times the
time.

`floats` is the kernel where native code does least: every operation is
the VM's special send, and clang's module itself is only 0.83 of the
interpreter there.

## 3. How fast does it compile?

One thread each. Clang's number is the user and system CPU of compiling
the module's C files; Cranelift's is the lowering's own clock from the
parsed dump to the object file's bytes (`runs/compile-time.txt`,
`kernel/clang-time.txt`).

| Module | Methods | clang CPU | Cranelift | Ratio | Per method: clang, Cranelift |
|---|---|---|---|---|---|
| The nine kernels, summed | 315 | 4380 ms | 270 ms | 16.2 | 13.9 ms, 0.86 ms |
| The kernel image | 3554 | 107.4 s | 5.42 s | 19.8 | 30.2 ms, 1.52 ms |

The rule expected ten times or more. A method is about four functions
here (20 758 functions for 3554 methods), so a function takes about a
quarter of a millisecond.

## 4. How big?

| Module | Text under K | Text under C | K/C |
|---|---|---|---|
| The nine kernels | 54.7 to 74.1 KB | 55.3 to 75.4 KB | 0.95 to 0.99 |
| The kernel image | 11.80 MB | 13.91 MB | 0.85 |

The twelve shared functions are 2356 bytes (`runs/text-size.txt`, `nm` of
`mods/fib/k.o`). C here is `--full` at `-O2`, AOT 1's configuration, not
the product's subset.

The dependency: the lowering is one Rust file of 1528 lines as formatted. Its
release binary is 3.69 MB, not stripped. It pulls 45 crates
(`lower/Cargo.lock`). A clean build of Cranelift's four crates with the
probe took 55 s (90 s of CPU).

## 5. What shape must the lowering have?

This is the experiment's main finding, and the probe found it before any
kernel ran (`DESIGN.md` has the table): the C generator's shape, moved to
Cranelift as it is, is 3.8 times slower than clang on a send-shaped step.
Shaped for Cranelift it is 1.2 times.

- **Six words, not seven.** The tail convention passes six words in
  registers and the seventh on the stack. The activation's two packed
  words became one.
- **No ordinary call in a hot function.** The tail convention keeps the C
  convention's callee-saved registers, and Cranelift has no
  shrink-wrapping: one ordinary call anywhere in a function makes every
  entry save and restore them. So a slow path flushes the operands to the
  frame and tail-calls a shared function; that function calls the VM and
  tail-calls the function that continues.
- **Twelve shared functions** carry every slow path, with the site's
  constants packed in one word. Code that continues after a slow path
  re-enters through the hot function at that pc, or the cold function.

Both follow from the convention between a module's own functions being
private to the module. Nothing in the VM, the frame layout, the bytecode
or the descriptor changed, and the layout and content hashes are the ones
`kajo aot` computes.

Kept as the C generator has it: one function per resume point, the cold
function entered at any pc, returns by lookup, the inline send's probe,
the inline store with the post-store check, closure activations.

## Beyond the brief: the kernel image

The brief left the kernel image out. Since the nine passed on their first
run, it was tried (`kernel/`):

- 3554 methods, 2789 groups, 19 227 resume points: all lowered, none
  declined, all bound (`nativeBound` 3554).
- `kajo test kernel.img --native k.dylib`: 271 tests, 271 passed, in
  9571 ms; under clang's module 271 passed in 9523 ms; interpreted 271
  passed in 11 361 ms. One run each, so the times are not a measurement.
- The native counters agree with clang's module's to a few in 88 million
  sends (`nativeSends` 88 457 074 against 88 457 149; the suite has tests
  that depend on time).

So every opcode of the image goes through the lowering, the ones the
kernels do not reach among them (`push_closure`, `nonlocal_return`,
`send_super`, `push_this_context`, the `ext` forms through the VM's own
code).

## After the numbers: one more arm

Added after the table above was read, so it is no part of the rule's
verdict. To see whether `floats` is slow because code continues in the
cold function after a slow path, `--hot-after-special` makes a hot
function after every special send (`measure-after.sh`,
`runs/measure-after.txt`, five rotated runs):

| | K/C | K2/C |
|---|---|---|
| floats | 1.207 | 1.173 |
| arith | 1.151 | 1.185 |
| geometric mean of the nine | 1.102 | 1.104 |

It moves `floats` by 3 percent and nothing else. The cold continuation is
not the cause; the stub's own call and the flush are what is left. The
default stays as first written.

## Not done, not verified

- No dynamic tier: nothing here publishes code while the image runs.
  Executable memory, a binding table that changes under running workers
  and freeing code are all still to design.
- arm64 macOS only. No x86-64, Linux, Windows or Android run.
- ThreadSanitizer cannot see Cranelift's output. The evidence of
  correctness is the checksums, the send counts, the VM's verifiers, eight
  workers and the kernel's tests. No random programs, no stress modes, no
  broken variants and no gate ran over this code.
- The kernels ran at 8 workers for correctness only; no speed number
  there was read.
- The comparison is against `--full`, not the product's configuration
  (the subset, the send helper, cold functions for size).
- Why Cranelift's module is smaller than clang's on the kernel image was
  not looked into.
- The clang CPU numbers include a process start and the header's parse
  for each file; on the nine small modules that is a visible share.
- The lowering restates the generator by hand a second time. It was
  checked by its results, not line against line.

## Found on the way

- `NativeMethodInfo` and the layout constants are enough for a generator
  in another language; the dump is 29 lines of patch. A committed
  `kajo aot --dump` would owe the core tier, since `Sources/KajoAOT` is a
  core directory.
- The rule's clause "slower than the interpreter on any kernel" needs a
  margin no tighter than the base's own spread, as AGENTS.md already says
  of rules.

## Files

`lower/` (the lowering, `Cargo.toml`, `Cargo.lock`), `dump.diff`,
`build-modules.sh`, `check.sh`, `measure.sh`, `table.py`,
`measure-after.sh`. In `~/kajo-scratch/cranelift/`: `probe/` (the probe,
its variants and its twins in C), `rule-DESIGN.md` and `rule-time.txt`,
`mods/` (the nine kernels' dumps and modules), `kernel/` (the kernel
image's dump and test outputs), `runs/` (every raw line and table).
