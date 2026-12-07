# Cranelift as a backend for the native engine: the experiment, and the owner's word to proceed

Asked by the owner on 2026-12-07, after a discussion that began with how
Pharo binds native libraries and went on to a JIT for the platforms that
allow one (the owner: "I'm having second thoughts", of the earlier position
of no JIT and no general FFI; "the macos (possibly Linux, Windows, Android,
etc.) in the future could really benefit from it"). The discussion weighed
three ways to make code while an image runs (the existing generator with a
C compiler in the background, copy-and-patch, a classical JIT), a backend
library in place of an own assembler per CPU, and a Rust core again
(decision 59 stands: the core stays in Swift; a Rust lowering is one
component behind the engine's descriptor). The owner then: "Ok, how could
we proceed with a Cranelift experiment? You can install whatever is
needed, rustup should already be installed", and: "Actually, let's test
this in a different way this time. No Opus subagent for implementation, do
the experiment yourself".

Built and measured by the main session the same day. The brief and the
rule are `experiments/cranelift-backend/DESIGN.md`, copied with their time
(13:53:55) before the first kernel ran; the results are `RESULTS.md` beside
it. Nothing under `Sources/`, `kernel/`, `tools/` or `Tests/` changed. No
gate ran: the diff is an experiment's files and docs.

## Not met and not verified, said first

- By the letter of the rule the speed clause reads "not a candidate": the
  clause "slower than the interpreter on any kernel" is met by `floats` at
  1.004, inside the spread of the base against itself (0.988 to 1.011).
  The clause had no margin; that is a fault of the rule as the main session
  wrote it. Without that clause the numbers are the rule's "candidate".
- No dynamic tier was built. The experiment emits an object file and binds
  it at start, as clang's module is bound. Executable memory, a binding
  table that changes under running workers and freeing code are not
  designed.
- arm64 macOS only. No speed number at 8 workers was read.
- ThreadSanitizer cannot see Cranelift's output; no random programs, no
  stress mode, no broken variant and no gate ran over this code.
- The comparison is against `kajo aot --full` at `-O2`, not the product's
  configuration.
- The lowering restates the C generator by hand; it was checked by its
  results, not line against line.

## What was built

- A probe (`~/kajo-scratch/cranelift/probe/`): send-shaped steps chained
  by indirect tail calls, with a slow path that calls C, in Cranelift and
  twice in C.
- `dump.diff`: 29 lines for `kajo aot`, applied in a scratch copy of the
  tree at d756a4b and never committed to `Sources/`: with `KAJO_AOT_DUMP`
  it writes the layout constants and every `NativeMethodInfo` as text.
- `lower/`: one Rust file (1528 lines as formatted) over Cranelift 0.138.1
  that reads the dump and writes one object file holding what the C
  generator's module holds at `--full`. The system linker makes the dylib;
  `kajo run --native` and `kajo test --native` bind it unchanged.

## What was measured

The probe, before any kernel: the C generator's shape moved to Cranelift as
it is (seven words, slow-path calls inline) takes 2.47 to 2.56 ns a step
against clang's 0.63 to 0.67; with six words and every slow path in a stub
reached by a tail call, 0.80. Cranelift's tail convention passes six words
in registers and keeps the C convention's callee-saved registers, and it
has no shrink-wrapping.

The nine kernels of `native-check.sh golden`, 1 worker, five runs with the
four arms' order rotated (`runs/measure-1.txt`): Cranelift's module over
clang's 1.097 by the geometric mean of the medians (1.098 by the fastest
runs), from 0.991 (`walk`) to 1.207 (`floats`), clang against itself 0.988
to 1.011; 1.16 times clang's instructions. Every checksum and send count
equals the interpreter's at 1 and 8 workers, every method binds, and one
run a kernel with every verifier on is right.

Compile time, one thread: 0.86 ms a method on the kernels and 1.52 ms on
the kernel image (3554 methods in 5.42 s) against clang's 13.9 and 30.2 ms
of CPU: 16.2 and 19.8 times. Text: 0.95 to 0.99 of clang's on the kernels,
11.80 against 13.91 MB on the kernel image. The dependency: 45 crates, a
3.69 MB tool, 55 s to build clean.

Beyond the brief: the kernel image's 3554 methods all lower and bind, and
`kajo test` passes 271 of 271 on that code (9571 ms; clang's module 9523;
interpreted 11 361; one run each).

After the numbers, labelled so: a hot function after every special send
moves `floats` from 1.207 to 1.173 and nothing else.

## Decided

The owner, 2026-12-07, on the results: "The results sound good, we can
proceed with Cranelift. What next?"

Cranelift is the backend for a tier that compiles while an image runs, on
the platforms that allow it. ADR 0015 is not changed by this record: the
tier is a second producer behind its descriptor, and what it changes in
the binding is the next module's to say. Decision 59 stands.

The lowering's shape is the experiment's: six-word functions, no ordinary
call in a hot function, the slow paths in shared functions.

## Found, and not this record's

- A foreign-function interface written as Kajo only was discussed at
  length (the owner: "I would like for it to be very easy to distribute
  modules binding native code as Kajo, not with a C/Swift layer") and not
  decided. It does not need the dynamic tier. An idea row of
  `docs/PLAN.md`.
- A speculative optimizer above the bytecode (Sista's shape), which would
  reach iOS through `kajo aot`, was discussed and not decided.
- The dump shows that `NativeMethodInfo` and the layout constants are
  enough for a producer in another language.

## Open questions

1. Where does the tier run? Recommended: development images only (Debug
   apps, the tools, `kajo run`, `kajo test`), macOS first. A sealed Release
   image keeps `kajo aot` and clang on every platform, and no iOS product
   links the tier.
2. Do both producers stay, the C generator for Release and the Cranelift
   lowering for the tier? Recommended: yes for now. One opcode table that
   both print from is an idea to weigh once the tier runs.
3. How does Rust enter the build? Recommended: the lowering as a static
   library built by a script from locked crates, as `Prebuilt/` is built,
   linked by one target that no Release app and no iOS product links
   (checked on the binary by `new-check`); the toolchain's version pinned
   in the repository.
4. The next step. Recommended: a second experiment with no core change
   (the lowering in the process: compile and load a module into executable
   memory at start, in place of the dylib; the build shape tried in both
   configurations), then a core module for binding while workers run, with
   its model first.

## The owner's answers

2026-12-07, asked as four questions with the recommendation first in each:

1. Where the tier runs: "Decide after experiment 2". Open until the second
   experiment shows the binary size and what the hardened runtime asks.
2. The producers: "Cranelift for Release too". Against the recommendation
   (keep both for now). The C generator is to be retired and Release code
   emitted with Cranelift: one lowering beside the interpreter. What this
   costs is known from this record and is the owner's to weigh: about 10
   percent on the Mac's kernels against clang (not measured on a device),
   no ThreadSanitizer over generated code (`native-cc` compiles the
   generated C sanitized today), and AOT 2's size levers (the subset, the
   send helper, cold functions for size) to be built again in the
   lowering. It is a module of its own after the second experiment, with
   the device rows as its part 1; `docs/PLAN.md` has its row.
3. Rust in the build: "Cargo run by the gates". Against the recommendation
   (a prebuilt static library). The gates call cargo and fetch crates from
   the lock file when the cache is empty, so a gate can need the network;
   `docs/PROCESS.md`'s "nothing downloaded" gets that exception when the
   first gate does so, not before.
4. The next step: the second experiment, as recommended.

Found while recording the answers, not decided: with answer 2 the `kajo`
tool itself links the lowering, so every build of `kajo` needs the Rust
library, the Linux gate's among them. The container `swift:6.4.2` holds no
Rust and runs with no network; the second experiment says what that needs.
