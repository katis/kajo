# The native tier: compiling in the process

## Status

Brief, 2026-12-10, by the main session while the owner was away. The
owner, 2026-12-07, on the Cranelift experiment: "The results sound good,
we can proceed with Cranelift"; on where the tier runs (decision 79's
answer 1): development images only, macOS first. The tier's core (binding
and unbinding while workers run, decisions 86 to 90) is built and has no
compiler: its test vehicle binds groups of an ahead-of-time module late.
This module puts the compiler in the process. It is the next planned
module after the product's configuration (decisions 93 to 95).

Nothing is built yet. Part 1 measures and builds nothing of the product.

## What it is

A development image starts interpreted. While it runs, a thread of the
`kajo` process lowers methods to machine code with the repository's own
lowering (`lower/`), puts the code in memory the process maps for it, and
publishes it through the core's protocol: a unit registered, a group's
line stored while workers run, no stop and no lock. A method replaced or
collected is unbound by the core as today, and its unit's code is freed
when the unit retires.

The module answers four things in this order: how code gets into memory
and becomes a unit made at run time; how a method's facts are read from a
running heap; what is compiled and when; and whether the interpreter
enters native code when it activates a compiled method (decision 94's
item, the owner: "Whatever makes sense for a production grade
implementation").

It is for the `kajo` tool on macOS (`kajo run`, `kajo test`, a serving
`kajo`), off unless asked for. No app, no device and no signing change is
part of it.

## What is known (check these before building on them)

Numbers carry their commit. Read each against the code at the starting
commit before leaning on it.

- **The path exists in one process, as an experiment** (decision 79,
  0f4f480, `experiments/cranelift-in-process/`): facts, lowering,
  cranelift-jit with a memory provider over memory mapped with `MAP_JIT`
  (`MapJit`, about 60 lines), bind through `NativeModule(descriptor:)`.
  The nine kernels and the kernel's 271 tests were right at 1 and 8
  workers; the code ran at 0.998 of the object file's. That lowering was
  the experiment's crate, not `lower/`, and it bound everything before
  the image started.
- **Time to lower** (the same experiment): the kernel image's 3554
  methods in 5.43 to 5.46 s on one thread with Cranelift's verifier on;
  the verifier is 39 percent of the lowering's time (decision 81: 5.42 s
  against 3.33 s). So about 1.5 ms a method with it and 0.9 without.
  `kajo test` with the whole image compiled first took 15.2 s against
  11.4 s interpreted, its tests 9.6 s against 11.3.
- **The hardened runtime** (the same experiment): cranelift-jit's own
  memory is killed under it; memory mapped for JIT use runs with the
  `allow-jit` entitlement and is refused cleanly without one. Write
  access to such memory is per thread. The data a unit's code reaches by
  a relative address must lie within 2 GiB of the code.
- **The core** (decisions 87 to 89, `Sources/KajoVM/Native/NativeUnits.swift`,
  `NativeRetirement.swift`): one resume table of 2^22 entries whose
  address the worker holds; units with a range of it each; the publisher,
  a participant thread outside the worker table, takes a request (a
  method held by a pending root, a unit, a group), compares the method's
  hash again, and stores the line with two releasing stores; bound
  methods are weak and die in the final mark's stop; a unit whose last
  group went retires in that stop and its range is given out again after
  the code epoch. `nativeRequestAtInstall` makes requests when primitive
  97 installs a method.
- **What the core fixes at bind** and a compiler cannot know then: the
  array of units and their states (`units`, `lives`, `generation0`), each
  range's later generations (`NativeUnit.next`), and a request's unit and
  group (`NativeRequest`), which today name code that already exists.
- **Facts are read from an image file today.** `Image.nativeMethodInfos()`
  (`Native/NativeLayout.swift`) walks a loaded image with no VM and
  nothing young, and runs the heap verifier over each method to get the
  stack depth at every instruction. The publisher already reads a live
  method for its hash (`nativeMethodHash`), inside participation.
- **The lowering's code depends on its unit**: the facts carry
  `RESUME_BASE` and `UNIT` (decision 87), so a batch is lowered for a
  range it was given first.
- **What native code is worth on real code** (decisions 93 and 94, the
  Mac, ahead of time): on the kernel's 268 tests every method compiled
  reads 0.648 of interpreted and the shipped subset about 0.81; the
  subset's module leaves 30.0 million activations of bound methods to
  the interpreter, because a callee runs in its caller's engine. The
  interpreter leaves for native code only at a poll and at a return
  (ADR 0015).
- **The interpreter entering native code at a bound activation**
  (decision 94, a cheat on e42e60d, one run): 0.977 of the new default
  on the kernel's tests and 0.831 on the development tests, crossings
  back out ninefold, and in the cheat's form `interpret` grew from 1403
  to 1541 instructions and interpreted `sends` read 1.316. The rule it
  was read by is `~/kajo-scratch/product-config/enter-native/rule.txt`.
- **The native verifier at every stop** costs five to six times a stop's
  own work (decision 88); the decision there was to move it to the
  pauses that follow its work in this module.
- **A session replaces methods**: 213 methods replaced in a test session,
  about 155 KiB of code (decision 86).
- **The crates**: `lower/Cargo.lock` names 46 packages, the experiment's
  lock 67; `cranelift-jit` 0.138.1 and what it pulls are in this
  machine's cargo cache from the experiment.

## Starting positions (to be measured in part 1; say where one was wrong)

1. `lower/` can put a batch into memory with cranelift-jit and the
   experiment's memory provider, and the code is the object file's code
   but for position independence (instruction counts equal to four
   digits on the kernels).
2. A batch has a fixed cost: each unit carries its own shared slow-path
   functions. The cost in bytes and in milliseconds decides the batch
   size; one method a unit is too small and the whole image too large.
3. A method's facts can be read from a running heap by a participant
   thread: a method is read-only and pinned for good from the make
   primitive on, its literal frame does not change, and the hash compared
   again at publication covers a method replaced meanwhile. The facts so
   read equal `nativeMethodInfos()` of the same image for every method.
4. The compiling thread is the publisher: a participant while it reads a
   method and while it publishes, outside the VM while it lowers. It
   never runs compiled code, so write access per thread costs nothing.
5. Units made at run time need: a capacity of units reserved at start,
   ranges of the resume table given from a free list, and a request that
   names a method only. The model's steps do not change; its unit and
   range are already given out again.
6. The policy that wins is not "everything at start". Candidates:
   everything in the background from start; what a sample at the poll's
   slow path shows running, with what it sends; what is installed at run
   time. A policy can be bounded before it is built: the core's vehicle
   binds ahead-of-time units late in any order and at any rate, so
   "compiled at the rate the lowering has" is a run with no compiler.
7. Under such a policy the interpreter's missing entry matters less than
   under the shipped subset, since a loop enters native code at its next
   poll and native code then calls native code. The count of interpreted
   activations of bound methods says so or not.
8. A retired unit's code memory can be freed at the point its range is
   released, under the same code epoch.
9. Cranelift's verifier is off in the tier (the ahead-of-time gates keep
   it on over the same lowering), and the compile thread runs at utility
   QoS without starving on the Mac.
10. The lowering with cranelift-jit runs in the Linux gate's container
    with stock memory, so the tier's tests can run there.

## Parts

### Part 1: measurements; nothing of the product is built

Scratch patches are allowed, are never committed and are kept as diffs
with the commit they apply to. A rule for items 4 to 6 is written, with
its time, before their first number. Items:

1. **Into memory** (position 1). `lower/` with cranelift-jit and the
   memory provider as a scratch patch; one whole kernel image and the
   twelve kernels bound before start through it; checksums, native sends
   against `scripts/native-sends.txt`, instruction counts against the
   object file's code.
2. **The batch** (position 2): for batches of 1, 10, 100 and 1000
   methods, the time by step (facts, lowering with the verifier on and
   off, into memory) and the bytes of code and data, with the fixed part
   named.
3. **Facts from a running heap** (position 3): a table of every slot the
   facts read, each with who can write it and when; then a scratch
   reader on a participant thread compared with `nativeMethodInfos()`
   for every method of the kernel image, while the kernel's tests run.
4. **The policies, bounded with the vehicle** (position 6): each
   candidate emulated by late binding of ahead-of-time units at the rate
   item 2 measured, on the kernel's 268 tests, the development image's 95
   and the twelve kernels: the whole command's wall clock from process
   start, the CPU a compiler would have spent and on which thread, the
   crossings in both directions, and activations by engine. The controls
   are interpreted and everything bound at start.
5. **The interpreter's entry** (position 7; decision 94's item): under
   the policy item 4 favours, a product form of the check (registers as
   scalars, decided where the activation's slow path already is; the
   disassembly of `interpret` diffed and said), a wider subset beside
   it, both test rows, and a threshold for each row written first.
   Conditions if it is built are E6 of the entry rule.
6. **The verifier's place** (decision 88's question 1): its cost a stop
   at the publication rate of item 4's policy, and the same with the
   verifier run only at the pauses that follow a publication, an unbind
   or a reuse.
7. **Units at run time** (position 5): every site of the core that
   assumes the units are known at bind, as a list, and each step of the
   model beside it; what the model must gain, if anything, is written
   before part 2.
8. **Code memory** (positions 4 and 8): the size reserved, what a write
   costs the threads that run code, where a retired unit's memory is
   freed, and what a mapping that is refused looks like to the user.
9. **Linux** (position 10): the patched lowering cross-built and one
   kernel run in the container, by hand.
10. **What is signed how**: which of today's binaries run hardened
    (`dist.sh`'s `kajo`, the Kajo app, a generated Debug app), read from
    the scripts. Nothing is signed and no entitlement file is written.

Part 1 ends with the brief's parts 2 to 4 revised from what it found.

### Part 2: code in memory and units at run time

The lowering's second front (code into memory) in `lower/`; a unit made
at run time and registered; requests that name a method; `kajo run` and
`kajo test` with an option that compiles a named set before start and
one that compiles everything before start (the oracle's mode). A release
image refuses. The model first if item 7 says it changes.

### Part 3: compiling while the image runs

The compile thread, the policy the rule chose, requests at install, code
memory freed at retirement, the verifier where item 6 put it.

### Part 4: what the rule chose of items 5 and 6, and the default

The interpreter's entry if the rule says build (ADR 0015 amended in that
commit, a model step with its switch). Whether a `kajo` that serves or
tests turns the tier on by default is decided here by a rule on the test
rows, and is the owner's to reverse.

## Tests

Before the code where possible. Named now; part 1 may add.

- Everything compiled before start: the twelve kernels at 1 and 8
  workers against `scripts/native-sends.txt` and their checksums; the
  kernel's and the tools' tests.
- Compiling while running: the same kernels and tests with the compile
  thread racing them; the random programs in a configuration with the
  compiler on and a method-replacing thread; the seeded build over the
  new points.
- Facts read from a running heap equal the image file's, for every
  method, while a program runs.
- A method replaced while its batch is lowered is not published (the
  hash compared again): a forcing test with a hook at the lowering.
- A retired unit's code memory is given out again only after the code
  epoch: a forcing test, and its broken variant by a verifier.
- The mapping refused (a stand-in for a hardened process without the
  entitlement): the run goes on interpreted and says so in one line.
- A release image refuses the option.
- Broken variants: a batch published without the second hash comparison;
  code memory freed at retirement at once; a unit registered before its
  code is executable; each fails a named check or is by hand with its
  message recorded.
- The idle test: with nothing to compile the compile thread waits
  untimed (wake-ups counted).

## The bar

- With the option off: `interpret` identical instruction for instruction
  (`just arc-check`, the disassembly diff), the aligned A/B within the
  start's own spread, and every existing gate as it was.
- Everything compiled before start agrees with the fixture on twelve
  kernels at 1 and 8 workers.
- Compiling while running: the kernel's 268 tests and the development
  95, the whole command's wall clock against interpreted and against
  everything bound at start, under the rule written in part 1.
- Each broken variant fails its check. Each new counter is on the run
  line. Every fallback to the interpreter (a batch refused, memory
  full, the mapping refused) is a counter with its cause.
- `new-check` still reads `lowering=0` in every app binary.
- The core tier on the final code commit of each part, the Linux VM
  pieces by hand before it when a protocol changes.

## Rules of the house that bind here

- A slow feature stays off the fast path by deciding it where the slow
  path already is; `interpret` keeps one jump table.
- A second engine is a faster mutator on every provisioning rule: the
  row that falls back first is read first.
- Idle threads wait untimed; a timed wait is the VM's idle cost.
- A model with switches is believed when each switch off finds its
  violation; the model is updated in the commit that changes the
  protocol.
- A settings struct the hot path reads through does not grow; new
  settings go behind `VMConfig.nativeTier`.
- An epoch is stored where its claim changes; a new thing freed by
  epoch gets its own list of points.
- A library's default is in every number until someone turns it off;
  a library is run under the product's signing before it is counted on.
- The whole command's wall clock is read beside the engine's own
  number; a workload's fixed waits are taken out.
- A cheat built to bound a gain does not measure its cost.
- Lessons of decisions 86 to 95 on rules: written first with their
  time, a clause for "near", the control arm named, both test rows with
  a threshold each.

## Not in this module

Any app: the Kajo app, the shells, a generated Debug app. Signing and
entitlements, which are the owner's. iOS, where code made at run time is
not allowed. x86-64. A profile kept across launches. An optimizer above
the bytecode. Carried for the part that brings the tier to an app or a
device row: the tests mode's counters of decision 95's scratch patch
(worker cycles, clock, the end thermal state, a module by name) and the
development tests on a device.

## Deliverables

Part 1: the tables of items 1 to 10 with their raw files, the rule with
its time, the scratch patches as diffs, "Part 1 as measured" in this
file, and parts 2 to 4 revised. No code of the product, no tier.

## Open questions (build the recommended option; decisions only)

1. Does `lower/` take `cranelift-jit` as a dependency (about twenty more
   crates in the lock, all in this machine's cache), or does the module
   write its own step from compiled functions to memory? Recommended:
   cranelift-jit with the module's own memory provider, if part 1's item
   1 holds.
2. Does the tier's front live in the one lowering library, so the
   distributed `kajo` grows with it? Recommended: one library; no app
   links it either way.
3. Is the tier on by default anywhere at the end of this module?
   Recommended: off until part 4's rule reads the test rows; then on for
   `kajo test` and a serving `kajo` on macOS if the rule passes.
4. The hardened `kajo` of a release needs the `allow-jit` entitlement to
   run the tier. Recommended: not in this module; the tier refuses with
   one line there and the question goes to the owner with part 4's
   numbers.
5. What does the compile thread's QoS default to? Recommended: utility,
   raised as the marker's is when something waits on it; part 1's item 4
   says what it costs.
