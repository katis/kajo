# Kajo

Kajo is my dream programming language project.

I want a Smalltalk that renders native UI (for now, macOS and iOS) and makes live development possible.

Performance must be considered carefully and research of multithreaded and state-of-the art VM designs is needed.
iOS doesn't allow JIT, so a snappy VM and GC is needed. We don't want to make scrolling and animations choppy.

We must find a way to make development smooth (no VM to UI thread delay), while making it hard to lock up the UI thread by accident.

## Use cases
 - Develop iOS app remotely and live from Macbook, with a Smalltalk developer UI in the Macbook with AI agent integration
 - Debug, with all the Smalltalk magic
 - Build and release an iOS or Macbook app

## Design principles:
 - Live, image based development is the key
 - Research state-of-the art
 - But also experiment and invent, be creative
 - Do not lock in a tight roadmap, a step or two at a time, rest are ideas
 - References are for inspiration and research, not for copy-paste. This is a greenfield project, no legacy cruft.

## Development principles:
 - Experiment technical details carefully before locking in designs.
 - "Modules hide decisions, not just data"
 - Use TDD wherever possible

## Implementation language

Swift, for the VM core and the native shells alike (ADR 0001). Smalltalk for
everything above the primitives. Rust for the lowering to native code over
Cranelift (`lower/`). Swift was chosen by building the same VM slice in Rust
and Swift and benchmarking it (`experiments/vm-language-bench/RESULTS.md`).
The toolchain is the swift.org one that
`.swift-version` names, first on PATH through swiftly.

## This file is short on purpose

It is loaded whole into every session and every agent before any work
starts. It holds what binds every change and where to read the rest. It
holds no history and no list that grows with the modules, and it imports
no other file. A
gate script's test fails when it passes 12 KB. What a module found goes
into its record in `docs/decisions/`, a lesson into the file of its area
in `docs/lessons/`, never here.

## How work is done

`docs/PROCESS.md`: the owner, the main session and a build agent; what a
change owes by its kind; the constraints on every agent (git, the
machine, secrets, the devices, Docker); how work is verified and recorded.
Read it before starting or verifying anything. `docs/CONTEXT.md` is the
vocabulary; use its terms.

## Rules that bind every change

 - The VM core (`Sources/KajoVM/`) is raw pointer code. It builds with
   strict memory safety: every unsafe construct carries `unsafe`. The
   compilers and the generator have none, and code outside the core
   should not need it. Warnings are counted on a clean build.
 - The hot paths (the dispatch loop, sends, primitives, allocation, the
   collectors' copy and mark loops) have no ARC traffic, no classes and no
   existentials; one opcode per `case`; a slow path is one out-of-line
   call. After touching one, run `just arc-check` and read the
   disassembly.
 - VM workers are OS threads, never Swift `Task`s. No global mutable
   state: everything hangs off one VM state struct, with one separately
   allocated sub-state per lock and the lock beside the state it guards.
 - Every call the core makes to the operating system goes through
   `Sources/KajoVM/Platform/`; an atomic on a heap word goes through
   `atomicWord` and `atomicByte`.
 - Once objects move, host code never reads a heap object outside the VM.
   No oop crosses the host surface (`Sources/KajoVM/Shell/`).
 - Trust boundaries are primitives and hosts, never compilers. Class,
   Method and MethodDict are sealed from Smalltalk; a method enters a
   class only through the verifier; every development-protocol request is
   checked in the target; a release image does not serve. A token never
   enters the image or a log, and a kept one lies in a file only its user
   can read. A place the host writes is decided
   by the host.
 - A change to a concurrent protocol (safepoints, the collectors, binding
   native code, workers in C) starts in its model (`models/`,
   `docs/models/`) and the model changes in the same commit.
 - A new rule in the VM has a test that fails without it (a broken
   variant behind a test switch), and a new invariant gets its row in
   `docs/INVARIANTS.md` in the same commit.
 - A test waits on progress, never on a clock; makes the order it
   asserts; and prints what it compared.
 - A speed claim or a default is decided by a rule written before the
   numbers, on aligned builds, with a control.
 - A commit that changes an expected result (a golden checksum, a
   fixture a test compares, a size ceiling, a table of skipped tests) is
   named in the hand-back's first lines and to the owner.

## Read before you touch

| Working on | Read first |
|---|---|
| Anything | `docs/PROCESS.md`, `docs/STRUCTURE.md` (where things are), `docs/GATES.md` (what to run) |
| Object memory, the collectors | ADRs 0003, 0005 to 0008; `docs/modules/object-memory.md`, `nursery.md`, `concurrent-marking.md`, `relocation.md`, `young-collection.md`; `docs/lessons/collectors.md` |
| The interpreter, the object model | ADR 0009; `docs/modules/interpreter.md`, `object-model.md`, `workers.md`; `docs/lessons/interpreter.md`, `swift-and-performance.md` |
| Native code, the JIT, inlining | ADRs 0015, 0016; `docs/modules/native-tier-core.md`, `native-tier-compile.md`, `inlined-sends.md`; `docs/models/native-tier.md`; `docs/lessons/native-and-jit.md` |
| Calling C | ADR 0017; `docs/modules/ffi.md` and the `ffi-*.md` beside it; `docs/models/run-slots.md`; `docs/lessons/calling-c.md` |
| The kernel in Smalltalk, images | `docs/modules/kernel-image.md`, `kernel-live.md`, `live-classes.md`, `image-processes.md`; `docs/lessons/kernel-and-image.md` |
| Shells, generated apps, the dmg | ADRs 0010, 0014; `docs/modules/shells.md`, `app-project.md`, `distribution.md`; `docs/lessons/hosts-and-apps.md` |
| The development protocol, the tools | ADRs 0011 to 0013; `docs/modules/development-protocol.md`, `developer-ui.md`; `docs/lessons/protocol-and-tools.md` |
| The devices | `docs/lessons/devices.md`; the device rules in `docs/PROCESS.md` |
| Linux | `docs/modules/linux.md`; `docs/lessons/linux.md` |
| A test | `docs/lessons/tests.md` |
| A measurement, a rule, an A/B | `docs/lessons/measuring.md` |
| A gate or its script | `docs/GATES.md`; `docs/lessons/gates-and-scripts.md` |
| A brief, a hand-back, a record | `docs/PROCESS.md`; `docs/lessons/process.md` |

Before changing an area, read its record: `docs/decisions/INDEX.md` has
one line per record. What is open with the owner, thin or unexplained is
`docs/OPEN.md`; the order of work is `docs/PLAN.md`; why the verification
layers exist is `docs/VERIFICATION.md`. What must stay true, each rule
with the check that holds it, is `docs/INVARIANTS.md`; what is solid on
which platform is `docs/STATUS.md`. What the long sections of this
file said until 2026-12-23 is kept, unchanged, in `docs/history/`.
