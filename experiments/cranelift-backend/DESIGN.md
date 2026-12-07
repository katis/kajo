# Cranelift as a backend for the native engine: the experiment's design brief

## Status

Brief, 2026-12-07, written by the main session before any kernel was run
through Cranelift. The owner the same day, after a discussion of a JIT for
the platforms that allow one: "Ok, how could we proceed with a Cranelift
experiment? You can install whatever is needed, rustup should already be
installed", and then: "Actually, let's test this in a different way this
time. No Opus subagent for implementation, do the experiment yourself".

This is an experiment: evidence, not production code. It changes nothing
under `Sources/`, `kernel/`, `tools/` or `Tests/`. The main session builds
it; no build agent.

## The question

ADR 0015 made the native engine a second producer of code behind one
contract: the VM's frames, bytecode pcs as resume points, a module
descriptor bound by content. Today the only producer is `kajo aot`, which
writes C that clang compiles at build time. A tier that compiles while the
image runs (macOS, Linux, Windows, Android; never iOS) needs a producer
that works in the process. Cranelift is a code generator library in Rust
with arm64 and x86-64 backends.

1. **Does it fit?** Can Cranelift express the engine's code: functions
   chained by tail calls, calls of the VM's C-callable slow paths, the
   post-store check's two sequentially consistent accesses, a module
   descriptor with tables that the existing `bind(native:)` takes with no
   change to the VM?
2. **How fast is its code?** Against clang `-O2` on the same methods,
   through the same binding and the same slow paths.
3. **How fast does it compile?** Per method, against clang.
4. **How big is its code**, and how big is the dependency?
5. **What shape must the lowering have?** What of the C generator's shape
   carries over and what does not.

## What is known before the kernels

Measured by the probe (`~/kajo-scratch/cranelift/probe/`, Cranelift
0.138.1, rustc 1.100.1, this Mac mini), 300 million send-shaped steps, each
an overflow-checked add, a load from a table and an indirect tail call, with
a slow path that calls a C function once in a million steps:

| Shape | ns per step |
|---|---|
| clang `-O2`, `preserve_none` and `musttail`, 7 words | 0.63 to 0.67 |
| Cranelift, tail convention, 7 words, the slow call inline | 2.47 to 2.56 |
| Cranelift, 6 words, the slow call inline | 2.53 |
| Cranelift, 6 words, the slow call in a stub reached by a tail call, frame pointers kept | 1.02 |
| the same, frame pointers not kept | 0.80 |
| Cranelift, 7 words, stub, no frame pointers | 1.44 |

Read from the disassembly and from `cranelift-codegen`'s
`isa/aarch64/abi.rs`: the tail convention passes six words in registers
(x2 to x7) and the seventh on the stack, and it keeps the C convention's
callee-saved registers. A function that holds an ordinary call anywhere
saves and restores them on every entry, the fast path included; Cranelift
has no shrink-wrapping and no convention without callee-saved registers
that supports tail calls.

So the lowering here is shaped for that, which the C generator's is not:

- functions take six words (`s, fp, hdr, a, b, c`); the activation's two
  packed words become one;
- a hot function holds no ordinary call. Every slow path flushes the
  operands to the frame and tail-calls a stub; the stub calls the VM and
  tail-calls the function that continues.

The convention between a module's own functions is private to the module
(the VM enters through the descriptor's `enter` and gets its functions back
from the module's tables), so neither changes the VM.

## The method

- **Input.** `kajo aot` with an uncommitted patch
  (`dump.diff` beside this file): with `KAJO_AOT_DUMP=<file>` it also writes
  the layout constants and every method's facts (`NativeMethodInfo`: the
  plain instructions with the verifier's traced depth, the literals, the
  content hash) as text. Built in a scratch copy of the tree
  (`git archive`), never committed to `Sources/`.
- **The lowering.** A Rust program (`lower/`) reads the dump and writes one
  object file with Cranelift: per method an activation, a hot function per
  resume point and a cold function entered at any pc, the resume and group
  tables and the descriptor `kajo_native_module`. It follows
  `Sources/KajoAOT/Generator.swift` at its `--full` configuration (every
  method, sends inline, a hot function at every resume point, stores and
  closure activations inline) rule for rule, in the shape above.
- **Binding.** The system linker makes a dylib of the one object;
  `kajo run --native <dylib>` binds it. No C compiler is in the path.
- **Kernels.** The nine of `scripts/native-check.sh golden` with their
  published checksums: `arith`, `fib`, `sends`, `alloc`, `ivars`, `walk`,
  `storeheavy`, `closures`, `floats`.
- **Arms.** I: interpreted. C: `kajo aot --full`, clang `-O2`. K:
  Cranelift, `opt_level=speed`. One `kajo` binary (the scratch build) for
  all three.

## The rule, written before the numbers

The thresholds are the main session's choice; the owner may move them.

1. **Correct first.** Every kernel's checksum and send count under K equal
   the interpreter's, at 1 and at 8 workers, and K binds every method the
   dump holds (`nativeDeclined` 0, bound equal to C's). If one fails and
   is not fixed, no speed number is read.
2. **Speed** (1 worker, five runs with the arms' order rotated each run,
   the median and the fastest both printed, the run line's `ms`): the
   ratio K over C per kernel.
   - *Candidate*: the geometric mean of the nine ratios is at most 1.5 and
     no kernel is above 2.0.
   - *Not a candidate*: the geometric mean is above 2.0, or K is slower
     than the interpreter on any kernel.
   - *Near*: anything between. Then the record says which kernels and
     what the disassembly shows, and no arm is added after the numbers.
3. **Compile time**: the lowering's own time for the nine modules against
   clang's CPU time for the same modules, each at one thread. Reported as
   time per method. Expected to favour Cranelift by ten times or more; if
   it does not, said.
4. **Size**: the module's text bytes under K against C. Reported with the
   stubs' share. No threshold.
5. **The dependency**: the lowering's binary size, the crates it pulls and
   its clean build time. Reported. No threshold.

A base against itself: C against C in the same loop gives the spread a
ratio is read against (AGENTS.md: a rule's clause is no tighter than the
measurement's own spread).

## Not in this experiment

- The Smalltalk kernels (`st-sends`, `st-closures`) and the kernel image's
  3276 methods. If the nine pass, binding the kernel image is the next
  step, said in the results.
- Code published at run time: executable memory, a binding table that
  changes while workers run, freeing code. This experiment emits an object
  file and binds it at start, as the C module is bound.
- x86-64, Linux, Windows, Android.
- ThreadSanitizer over Cranelift's output (it cannot instrument it), and
  any gate. The verification here is the checksums, the send counts, the
  VM's verifiers at `--verify-level all` on one run per kernel, and 8
  workers.
- A speculative optimizer above the bytecode.

## Work files

`~/kajo-scratch/cranelift/`: `probe/` (the probe and its twin in C),
`tree/` (the scratch copy with the patch, removed at the end),
`dump.diff`, `runs/` (raw run lines), `rule-time.txt`.

## Deliverables

`RESULTS.md` beside this file, `lower/` (the Rust lowering, with its
`Cargo.lock`), `dump.diff`, a row in `experiments/README.md`.
