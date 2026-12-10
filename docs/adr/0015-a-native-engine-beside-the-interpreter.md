# ADR 0015: A native engine beside the interpreter, generated as C from an image's methods

Date: 2026-11-11
Status: proposed (module AOT 1, `docs/modules/aot.md`)

## Context

iOS forbids generating code at run time but not code compiled at build
time and signed with the app. A sealed Release image is a closed world (the
make, install and class primitives refuse there), and the object table
(ADR 0003) means an oop held in compiled code needs no fix-up when its
object moves. The interpreter after the interpreter-speed module runs fib
at 58 cycles per send and arith at 107 cycles per iteration on the M2 Pro;
LuaJIT's interpreter is 1.5 to 2.1 times faster. The owner decided on
2026-11-11 to compile images ahead of time, generating C.

## Decision

- **A second engine, not a replacement.** `kajo aot <image>` (the target
  `KajoAOT`, which only the `kajo` tool and the tests link) writes one C
  module for an image's methods: a header, one file per 150 groups, the
  tables and a descriptor `kajo_native_module`. The VM binds it at start
  (`VMConfig.native`, `Headless.Options.native`, `Interpreter.bind(native:)`)
  and runs it beside `interpret`; the interpreter stays whole and runs
  everything the module does not bind, a development image's runtime-made
  methods among them.
- **One frame layout, bytecode pcs only** (the module's rules 1 to 4): native
  frames are the VM's frames; a resume point is a bytecode pc with the
  traced operand depth, so either engine continues any frame there and the
  interpreter continues any frame at all. Collectors, Contexts, unwinding,
  stack growth, the saver and the loader see one kind of frame.
- **A flat C stack**: sends and returns are `musttail` calls with
  `preserve_none`; slow paths are ordinary calls of C-callable wrappers over
  the VM's own slow paths, each answering "go on", "tail-call this resume
  function" or "back to the driver". Neither engine calls the other; a
  driver above both chooses (`drive`), and the interpreter leaves for native
  code only in `pollSlow` and `returnSlow`. `interpret` is unchanged
  instruction for instruction.
- **Returns find their caller by lookup**: the caller's method, its group,
  the group's resume index at the caller pc. A marker in the context word
  measured equal (fib 18.9 against 18.4 cycles per send, sends 39.0 against
  39.6) and was kept only for an interpreted frame a slow path activates
  above a native one, so the interpreter's return leaves for the driver.
- **Binding by content**: a SHA-256 of what the generator folded (plain
  bytecodes, the header counts, the primitive, the literal count, every
  folded literal's oop) per method, and a layout hash of every offset and
  constant the C reads; a mismatch runs the method interpreted, a wrong
  layout or version refuses the module whole.
- **The collectors' rules bind the generated code**: relaxed atomic loads of
  state words, headers and slots, the body from the state word just loaded,
  stores restating `storeWithBarrier` (the post-store check seq_cst on both
  halves, the barrier word, the young barrier), operands flushed to the frame
  before every call into the VM.

## Evidence

Aligned release builds on the Mac mini, five interleaved runs, one worker,
native against interpreter at the same commit: fib 3.4 times (17.0 against
58.1 cycles per send), `sends` 1.8, `st-sends` 4.7, `arith` 9.8, `ivars` 4.4,
`storeheavy` 3.6, `alloc` 1.36, `st-closures` 2.5; eight workers alike. The
kernel image's 3276 methods bind with none declined; 249 of 249 kernel
tests and 292 of 292 tools tests pass bound; the whole VM suite (421 tests,
the random programs in every configuration, saves resumed across engines)
passes under the native engine; ThreadSanitizer reports nothing with the
generated code sanitized, alone and under load. `docs/modules/aot.md`'s
"As built" has the rest, with the runtime comparison's rows in
`docs/performance/README.md`.

## Costs

- A second engine to verify: every protocol rule and every verification
  layer now holds for generated code too, and each future change to a slow
  path, a frame word, the bytecode set or a barrier must keep the
  generator's restatement in step (the layout hash catches offsets, not
  semantics). The gates gain three (`native-golden`, `native-kernel-test`,
  `native-cc`) and the suites run in both engines.
- Debug and Release diverge: a development image runs mostly interpreted
  (its methods change), a sealed Release image mostly native. A bug of one
  engine shows only where that engine runs; the cross-engine tests and the
  KAJO_NATIVE_* switches exist for that.
- Size: the kernel image's module is 16 MB of arm64 objects (42 MB of C)
  for 2573 groups; compiling it takes about 16 s on ten cores at -O2.
  Module 2 decides the product's flag and whether to compile only reached
  methods.

## Built (AOT 2)

`docs/modules/aot-product.md`, 2026-11-15. A generated app's Release build
compiles its sealed image's methods with the developer's Xcode clang into a
cached static library the link takes whole (`scripts/build-native.sh`, the
project's `KAJO_NATIVE`, opt-in by `kajo new --native`); the app finds the
module by one section of its main executable and binds it at launch, and a
stale module is refused with its reason and the app runs interpreted. The
product's configuration is part 1's rule's choice: methods with a loop and
the methods they send to, sends through one shared helper, cold functions
for size, `-O2`: the Sample's module 2.59 MB against 14.06 at AOT 1's full
configuration, 0.962 of its speed on the eight kernels. No configuration at
0.9 or better brings the module under the app's own binary (1.70 MB
stripped on the Mac). The content and layout hashes did not change: the
levers change only what is inside a module.

*Note of 2026-11-16 (`docs/modules/native-by-default.md`):* the module is on
by default in a generated project's Release build since then (the owner's
answer of 2026-11-15 to AOT 2's first question): `KAJO_NATIVE: YES` unless
`kajo new --no-native`, and a failed native step stops the Release build
with a line naming `KAJO_NATIVE=NO`. The text above is not rewritten.

## Built (the Release module, part 5)

`docs/modules/cranelift-release-part-5.md`, 2026-12-08. The C generator is
removed (the owner's decision of 2026-12-08): `kajo aot`
lowers every module with the lowering over Cranelift (`lower/`, decisions
78 to 84), one object file, no C compiler, and refuses `--producer` and the
C generator's options with a line naming `KAJO_NATIVE=NO`. The engine this
record decided is unchanged: the same descriptor, binding by content, the
VM's own slow paths. `W_NFLOATS` joined the layout constants, so every
module made before is refused at bind. Lost with the C generator and not
replaced: a ThreadSanitizer view of generated code's own loads and stores
(the tests compiled the C with `-fsanitize=thread`), a second
implementation whose native sends the lowering's were compared with (a
fixture of the counts both agreed on stands in its place), and the C
compiler's warnings over generated code (Cranelift's verifier on every
function stands there).


## Built (the native tier's core, part 2)

`docs/modules/native-tier-core.md`, 2026-12-09 (decision 87). The
interface this record decided is version 2. A process has one resume
table for all the code it binds, reserved once and never moved; a
module is a unit of it, its descriptor ends with its resume base and
its unit number, and a group record names its unit. Generated code and
the VM find the table by one load from the worker's state. A group can
be bound while workers run: the line's `group` and then its `activate`
are written by a thread that is a VM participant for the two stores,
after the method's hash is compared again. The driver enters through
one trampoline, unit 0's. Binding by content, the VM's own slow paths
and the product's one module bound at start are unchanged; every module
made before is refused at bind.

## Built (the native tier's core, part 3)

`docs/modules/native-tier-core.md`, 2026-12-09 (decision 88). The
interface is still version 2 and no fact was added. Bound at start, a
method stays a root and nothing below runs. Bound late, a method is held
weakly: the stop that finds it dead, or that forwards it, empties its
line, and a unit whose last line is emptied retires in that stop. A
retired unit's range of the one resume table holds a trap until every
worker's code epoch word is quiescent or past the retirement; the word
is stored by the driver alone, E just before a native entry and
quiescent just after it. The range then goes to another unit. The
vehicle unloads nothing; freeing real code memory belongs to the module
that compiles in the process, at the point where the range changes
hands.

## Built (the product's configuration on real code, part 2)

`docs/modules/product-config.md`, 2026-12-10. The product's subset rule
also counts a special send of `=`, `size` or `at:` as a send of that
selector, so their implementors are compiled as a `send`'s callees are
(`kajo aot --subset callees,special==,special=size,special=at:`, the
default; `special=all` and `depth=<n>|all` are options no default
chooses). Nine tenths of the product configuration's crossings in the
kernel's tests went into those fallbacks. No rule of this record
changed: the interpreter still leaves for native code only at
`pollSlow` and `returnSlow`.
