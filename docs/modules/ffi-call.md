# Calling C, part 1: the call

## Status

Briefed 2026-12-16 by the main session while the owner was away. The
owner's words: "I would like for it to be very easy to distribute modules
binding native code as Kajo, not with a C/Swift layer" (2026-12-07),
"Yes, start design" (2026-12-10), "libffi" (2026-12-11). The design is
`docs/modules/ffi.md`, the decisions `docs/adr/0017-calling-c.md`. Built
by a build agent after decision 120 ("As built", "The main session's
check" and `docs/decisions/121-calling-c-part-1.md`).

## What it is

A Kajo program on the Mac or Linux calls a C function by sending a
message:

    LibZ class >> crc32: crc <UInt32> bytes: buf <ByteArray> length: n <UInt32> ^<UInt32> [
        <cfunction: 'crc32'>
    ]

    LibZ class >> library [
        <library: 'z' macOS: 'libz.dylib' linux: 'libz.so.1'>
    ]

Numbers, booleans, C strings, byte buffers and pointers, on the worker
that sends. The person who writes the binding writes nothing else.

## What is known

Checked by the main session on 2026-12-16: `libz.dylib` opens by that
name on the Mac and answers `crc32('abc')` as 891568578; the Linux
gate's image holds `libz.so.1`, `libm.so.6`, `libc.so.6` and `clang`,
and no `make`.

From the reader's facts (`~/kajo-scratch/ffi/part2/facts.md`, at
800db11; letters are its own; check one before building on it):

- 173 to 255 are free primitive numbers; 172 is taken (A4, A5). A
  primitive cannot give its fallback a reason (A11). It finds its own
  method in the worker's `primitiveMethod` word, on the compiled path too
  (A13, A14).
- A primitive that ends with the heap full has its send rewound (A10).
  For a C call that would be a second call.
- Both compilers keep an unknown pragma as a literal and have the
  pattern's types in hand where they consume pragmas (B4, B8, B9). No
  type reaches a compiled method (B10). Two compilers are compared by
  the corpus, by every method of the image and by a fuzz mode (B12).
- The type checker reports an Integer sent where `UInt32` is declared
  (C7).
- The blocking region keeps young rounds out of the way and holds off no
  stop (D1 to D3). Its present users copy everything out before it and
  allocate only after it (D10). A Process is terminated after the call
  returns (D16); the VM's end joins a worker inside one (D18).
- No helper converts a UInt64, none makes a NUL-terminated copy (E2, E8).
- A forgotten object's finalizer runs after the next old-space cycle and
  not at the VM's end (E13, E16). The resume hooks are a fixed list
  (E15). Nothing the image can read names a launch (E17).
- The package has no C target. `just ios-check` typechecks `KajoVM` from
  a list of files with no include path, and the app frameworks hold Swift
  modules only (F1, F4, F7): the reason the C code stays out of `KajoVM`.
- libffi's build for arm64 is eight files; two of them give warnings on
  Apple's compiler and are for other languages' bindings. Its made
  headers exist for Apple's systems and are the same for all three; none
  exist for Linux (G2, G3, G5).
- A directory added under `Sources/KajoVM/` is not a core directory until
  `scripts/check-tier.sh` says so (I1).

## Starting positions (say where one was wrong)

1. **Two new targets.** `CFFI`: libffi 3.8.3's needed files, unchanged,
   with its licence, the made headers for Apple and for Linux, and a
   README that names the version, the archive's hash, each file taken and
   why each one left out is not needed. `KajoForeign`: Swift over it,
   which answers the VM's two questions (prepare a signature, make a
   call). `KajoVM` depends on neither.
2. **The core's half** lives in `Sources/KajoVM/Foreign/`, a core
   directory from its first commit. It holds the primitives, the C types'
   table, the copying in and out, and the table of resolved functions.
   Opening a library and finding a symbol go through
   `Platform/NativeLoading.swift`, which gets what it lacks.
3. **The host hands the engine over** as a small struct of functions, by
   one reference in an options field that exists for such things. No
   struct the hot path reads grows or moves.
4. **The compilers' rule.** A method with `<cfunction: 'name'>`:
   - its primitive is 173;
   - the pragma it keeps is `cfunction:types:`, the name and an Array of
     Symbols: each argument's type and the result's;
   - its body, which the author leaves empty, is compiled as
     `^ thisContext foreignCall: {each argument}`, the code that runs
     when the primitive does not answer;
   - refused, in the same words by both: a body with statements or
     temporaries, a second primitive, an argument or a result with no
     type, a type that is not one plain name, a name that is not a
     non-empty String.
   A method with no result wanted says `^<Void>`.
5. **The first call and every refusal go through Kajo.** Primitive 173
   answers only when the function is resolved and every value fits.
   Otherwise the body runs: Kajo code reads the class's `library` pragma,
   asks primitive 174 to resolve the function and primitive 175 what is
   wrong with the values, and raises a `ForeignError` that names the
   function and the reason, or makes the call again by running the method
   on the same receiver. So the fast path is one primitive and every
   message is written in Kajo.
6. **The table of resolved functions** belongs to the VM, never to the
   image. Its key is the method, and the table keeps the method alive
   while it holds it: an entry number that can be freed and given to
   another method must never find the old function (decision 120's
   fault, in a new place). A method that a stop forwards is resolved
   again.
7. **A function is called exactly once for each send.** Whatever the
   answer needs is allocated before the call, or the answer is put where
   a rewound send cannot repeat it. Nothing after the call may fail the
   primitive.
8. **The types**, each a class of `kernel/Foreign/`:

   | type | takes | gives |
   |---|---|---|
   | `Int8` to `Int64`, `UInt8` to `UInt64` | an Integer in range | an Integer |
   | `Float32`, `Double` | a Float, or an Integer that converts exactly | a Float |
   | `CBool` | true or false | true or false |
   | `CString` | a String with no NUL inside, or nil | a String or nil, copied; bytes that are not UTF-8 repaired as primitive 131 does |
   | `ByteArray` | a ByteArray or a String's bytes, copied in | not a result |
   | `InOutBytes` | a ByteArray that is not read-only, copied in and back | not a result |
   | `ExternalAddress` | an `ExternalAddress` of this launch, or nil | an `ExternalAddress`, or nil for NULL |
   | `Void` | not an argument | nil |

   Up to 16 arguments. A byte object past the short limit is refused by
   name.
9. **`ExternalBytes`**, a kind of `ExternalAddress`: C memory of a known
   size, made and freed by the C library's own `malloc` and `free` through
   this same interface, read and written by copies with its bounds
   checked, freed by `free`, or by a finalizer when forgotten. A second
   `free`, a use after it and a use in another launch are errors. It
   needs no primitive of its own.
10. **The stamp of a launch** is a number the host makes when the VM
    starts. Loading an image that holds addresses is never an error;
    using one is.
11. **Who may call.** `Foreign isAvailable` and `Foreign whyNot` in
    Kajo. A release image: no. `kajo run` and `kajo test` on a
    development image: yes. A `kajo` that serves the protocol: only with
    `--foreign on` (ADR 0017, 8). `--foreign off` turns it off anywhere.
    The apps hand nothing over: no.
12. **The type checker** reads a declared C type as what the table above
    takes and gives, so a correct call has no diagnostic and a String
    where `UInt32` is declared has one. The knowledge is the type's own
    (a class-side method of the C type), not a list in the checker.

## Parts, in order

**0. Two leftovers of decision 120, each its own commit.**
a. The blocks compiled with their method: one confirming block under
   `~/kajo-scratch/ffi/call/rule-blocks.txt`, on the starting commit, and
   the default it names.
b. `primBasicNew`'s refusals through the compiled form, one by one, in a
   test of their own (a byte class, a sealed class, a negative size, a
   size past the limit, an abstract size for a fixed class).

**1. libffi in the package, and nothing else.** `CFFI` and `KajoForeign`
build in every build there is: the Mac's debug, release, sanitizer,
seeded, fuzz and A/B builds, `just apps`, and the Linux container with no
network. Ten C functions of a test target are called through it from
Swift (the experiment's ten are the start). What it adds to `kajo` in
bytes. If SwiftPM cannot build it, that is the hand-back's first line and
the part stops there.

**2. The compilers**, with the corpus first.

**3. The core**: the types' table with each row's checks, the primitives,
the resolved functions, the stamp.

**4. The kernel**: the types, `Foreign`, `ForeignError`,
`ExternalAddress`, `ExternalBytes`, a binding of the C library as far as
`ExternalBytes` needs it; `LibZ` as the tests' binding.

**5. The hosts**: `kajo run`, `kajo test`, the serving rule, the flag,
the run line's count of calls.

**6. The type checker.**

**7. Measured**: one call of a trivial function in nanoseconds and
instructions, interpreted and under the hot JIT, beside a primitive send
of two arguments; a `crc32` of 1 KiB and of 1 MiB beside the same in
Swift. Reported; no number refuses to build anything.

## Tests (before the code where possible)

- **The values.** For each type, each edge: the least, the greatest, one
  past each, zero, -1; a LargeInteger both ways for `UInt64` and
  `Int64`; a Float that is not finite; -0.0; an Integer that does not
  convert exactly to `Double` and to `Float32`; a String with a NUL; an
  empty String and an empty ByteArray; nil where it is allowed and where
  it is not; a wrong class for each. The C side is a test target that
  echoes what it got.
- **Narrow results**: an `Int8` of -1 and a `UInt8` of 255 come back as
  themselves.
- **Sixteen arguments**, integers and doubles mixed, arrive in order; a
  seventeenth is refused when the method is compiled.
- **Exactly once.** A C function that counts its calls, sent a thousand
  times under every stress flag that stops, parks, collects or fails an
  allocation, with a result that needs an allocation, and once with the
  heap full when the answer is made: the count is the number of sends.
  Broken variant: the answer allocated after the call.
- **The copies.** Eight workers call a C function that fills and checks
  its buffer slowly while young collections, marking and relocation run
  (hold the state, do not hope for it): every byte right, `InOutBytes`
  back in the right object. Broken variant: the pointer into the heap
  passed.
- **A stop waits for a call**, and the stop's record names the worker.
- **The table.** A binding replaced by another C name calls the new one;
  a method removed and its entry taken by another binding never calls
  the old function (drive it as decision 120's test does); a forwarded
  method. Broken variant: the key not kept alive.
- **Every refusal** has its message tested in Kajo: no such library, no
  such function, each wrong value, a stale address, a release image, a
  serving target without the flag, a host with no engine.
- **An image saved** with an `ExternalAddress` and an `ExternalBytes` in
  it, loaded in a new process: it runs, the use is an error, the
  finalizer frees nothing.
- **`ExternalBytes`**: bounds, double free, use after free, the finalizer
  after a cycle (counted on the C side), under the sanitizer once.
- **Both compilers** agree on the new corpus entries, each refusal among
  them; the fuzz mode that compares them runs with a seed that has the
  pragma.
- **Serving**: `evaluate` of a C call in a target without the flag is an
  error with its reason; with `--foreign on` it answers.
- **`crc32`, `compress` and `uncompress`** of zlib from Kajo on the Mac
  and on Linux, the sums against known values.
- **The extreme integers** test has the three new primitives.
- **The apps**: no libffi symbol and no `KajoForeign` in any shell or
  generated app; `Foreign isAvailable` is false there and the kernel's
  tests say so and pass.
- Each broken variant is named with the check it fails. A test built
  narrower than its line here is said as narrower.

## The bar

- `interpret` and every checked function of the hot path the same, or
  each difference named with its reason.
- `kajo aot`'s objects the start's byte for byte, if no version moves.
- 0 warnings in every build, libffi's files included, with no file of
  libffi edited.
- `kajo`'s growth in bytes, said.
- The A/B beside its control; nothing slower.
- The core tier `failed=0` on the final code commit.
- A person can read the ten lines at the top of this file and bind a
  function of their own with no other help: the module's doc ends with
  that page, tried on a library the tests do not use (the C library's
  `getpid` and `strlen`, and SQLite's `sqlite3_libversion` on the Mac).

## Rules of the house that bind here

`docs/PROCESS.md`'s constraints. And: one way to state a rule in both
compilers; a primitive checks its bounds before any arithmetic; oops in
Swift locals are not roots across an allocation; a limit has a test at
the limit; nothing is downloaded (the source is in
`~/kajo-scratch/ffi/download/libffi-3.8.3.tar.gz`, sha256
ec4eced49619165c5a18a66b00a0a501250e74eb1b0e7b6547c8beabf95a98e2).

## Not in this module

Structures, callbacks, variadic functions, `errno`, calls on another
thread or on the main thread, apps and the iPhone, direct calls from
compiled code, generating bindings from headers, packages.

## Deliverables

The code and its tests, the "As built" section at this file's end with
the page for the binding's author, ADR 0017's "Built" note, the files
under `~/kajo-scratch/ffi/call/`, the hand-back's map.

## Open questions (build the recommended option)

1. The C code outside the core, handed over by the host. Recommended:
   yes.
2. A serving target calls no C without `--foreign on`. Recommended: yes.
3. The bytes of a `CString` result that are not UTF-8 are repaired and
   not refused, because the call has already been made. Recommended:
   yes; a binding that wants the bytes declares `ExternalAddress`.
4. A distributed `kajo` is signed with the hardened runtime, which loads
   only libraries signed by Apple or by the same team. So zlib and SQLite
   work and a Homebrew library does not. Letting it load others is one
   more entitlement, and signing is the owner's. Recommended: ask when
   someone needs it.

## As built

Built by a build agent from 843ea98 (2026-12-16). The final code commit
was 2889c59; after the main session found four faults that no gate met,
the follow-up (below, "The follow-up") fixed them, and its final code
commit is 26d55d9 (a comment and two `unsafe` markers after
67fab27); the main session then fixed a fifth fault in cbb94b0, the
final code commit ("The main session's check"). What follows says the state after the follow-up.

### What is not met, said first

- **A call costs about 100 ns** (1577 instructions over the loop),
  against 9 ns for an interpreted primitive send of two arguments and 1 ns
  under the hot JIT: ten primitive sends. And a byte argument is copied
  one relaxed atomic load a byte, so a `crc32` of 1 MiB from Kajo takes
  448 µs where zlib takes 33 to 45 µs from Swift. Reported, refusing
  nothing (the brief's part 7); the copy and the table's lock are the
  first levers.
- **Four faults no gate met, found by the main session after the
  hand-back** and fixed in the follow-up: a binding called through super
  ran the override twice on its first call and answered wrong; two workers
  resolving one binding freed a signature in use; `ExternalBytes>>free`
  freed before it marked; `kajo run` never ended once an Ephemeron existed.
  Each has a test that fails on 7b8c6f4 (see "The follow-up").
- **The copies' test does not hold the state.** `theCopiesSurviveCollectionsDuringTheCall`
  calls with collections around the call (the `scavenge` flag, eight
  workers) but nothing makes a collection or a relocation move the buffer
  while C runs: its broken variant `heapPointerPassed`, run by hand, did not
  fail (`runs/byhand-heapPointerPassed.txt`). A young object is not moved
  during the call (its own nursery is collected only by its owner or in a
  stop, and every stop waits for the call); an old one can be moved by the
  relocator, and that is what a holding test needs. Narrower than the
  brief's line. Not built in the follow-up either (what was weighed is
  there).
- **The table's broken variant shows the state, not the wrong call.**
  With `keyNotRooted` the table names a freed entry after the binding is
  removed and collected; no new binding took that entry in 200 tries, so
  the old function being called through it was not seen.
- **Tested since the follow-up**: the `ExternalBytes` finalizer counted on
  the C side, the saved image's finalizer freeing nothing, both under the
  sanitizer beside twelve loops with the new suites.
- **The `every` stress flag is left out of the exactly-once test**: a
  collection at every allocation made the expression's own compile outlast
  the drive's bound. The allocation that fails is held by the switch
  `answerFails` instead.
- **`stopWorld` differs** in the disassembly diff (an inlining of
  `parkLocked` that moved with 40f5729), named but its cause not read.
- **A `kajo run` of a program that made an Ephemeron** ended only since the
  follow-up; the fault was older than the module.
- **A termination inside `Mutex>>critical:`'s exit can lose the lock**
  (found in the follow-up, not this module's, not fixed): `ensure:` sets
  its complete flag before it runs its block, so a termination at the poll
  of `semaphore signal` in that block leaves the Mutex taken for good.
  `ExternalBytes>>free` first used `Smalltalk registry:` and the
  every-poll test hung on it; it takes the stamp with a primitive instead.
- **The core tier ran three times.** The first (`check/`, a3c044a) was
  stopped after `swift-test-load` failed four tests of the module's own; the
  second (`check-2/`, 41d79f8) read `failed=2`: the stop test timed its
  call and read a 91 ms stop under the loaded sanitizer (now it holds the
  call in C), and `native-cc`'s size ceiling (the product module grew 2.9
  percent with the kernel's new classes; the ceiling moved with it); the
  third (`check-3/`, 2889c59) `failed=0` in 11 648 s.
- **The A/B past its control after the follow-up**: at 1 worker
  `st-closures` 1.026 and `arith` 1.015 at equal instructions (check-4),
  `interpret` the same; placement read, not established.
- **The A/B past its control**: at 1 worker `st-closures` 1.007 (the
  start against itself 0.996 to 1.004) at equal instructions, the loop
  moved from 32 to 0 mod 64; at 8 workers `st-closures` 1.063 (control at
  most 1.039), instructions 1.001. Read as placement and the 8-worker
  spread, cause not established.
- The part 3 code was written before the two tables, which were committed
  before it.

### The follow-up: four faults the main session found

The main session read the hand-back on 7b8c6f4 and found four faults
that every gate had passed. Each fix has its test first, run on 7b8c6f4's
code (`~/kajo-scratch/ffi/call/followup/before-7b8c6f4.txt`, eight tests
failing), then the fix (tests 5ff5c61, fixes 0924e8d and 67fab27).

1. **A binding called through super ran the override twice.** The body
   (`Foreign class>>call:receiver:arguments:`) made the call again with
   `perform: aMethod selector`, which found the receiver's own method: an
   override that calls super ran twice on the first call (`FTSub
   u64echo: 9` answered 11 with the override counted twice, where 10 and
   once are right; the main session's `ceil: 2.5` 13.0 for 8.0). Now the
   body calls the method itself: primitive 176, `Foreign primCall:
   aMethod arguments: anArray`, the same checks, copies and call as 173
   (one function, `foreignCallMade`, with two ways of reading the
   arguments). Each slot of the Array is read once before any check; an
   `InOutBytes` value is held by a pending root (a root of every stop,
   rewritten by a forward) for the call and its bytes copied back into
   the object that root names. Exactly once on this path: 176 fails only
   before the call (and its body then asks why and raises a ForeignError,
   never calling); after the call only an answer the heap cannot hold
   fails, and that ends the Process. `ForeignRetry` has no use and is
   gone. Tests: `ForeignSuperTests` (the override, first and second call,
   value and count; an override that calls another unresolved binding
   first; `perform:` of a binding; a binding removed while its body runs,
   at each poll of three bindings' first calls: the call is made once with
   the method it was, and a later send finds no method). A removal cannot
   land while C runs: it is a stop, and every stop waits for a call.
2. **Two workers resolving one binding freed a signature in use.**
   `foreignResolve` looked, resolved, then inserted, and `insert` let go of
   the entry it replaced and freed its signature, with which the first
   worker could be calling (the main session's test, through the engine's
   own closures: `releasedInCall=1`). Now an entry whose root still names
   its method is never replaced: the loser gives back its own root and
   signature, which nobody else has read. An entry whose method was
   forwarded is retired: its root given back, its signature kept until the
   VM's end. That is a second net: a forward is a stop, a stop waits for a
   worker inside a primitive to leave it, and a worker reads its entry and
   calls inside one primitive, so no call can still be using an entry
   whose method a forward has moved; keeping the signature costs a few
   hundred bytes a redefined binding. Where a signature is freed, then: the
   loser's own (never published), and `ForeignState.deinit` at the VM's
   end (no worker runs). Test: `ForeignResolveRaceTests`.
3. **`ExternalBytes>>free` freed before it marked.** C's free ran, then the
   stamps were set to 0: a termination between the two, or two senders at
   once, or a sender and the finalizer, freed twice. Now the cell's stamp
   is taken first by primitive 177 (`Foreign primTake:`: the stamp set to
   0 and its old value answered, under the state's lock that every taker
   takes, with no poll inside), and only the taker with a stamp frees; a
   termination after the take leaks, the safe side. The finalizer
   (`ExternalBytes class>>release:`) takes the same way. Tests
   (`ExternalBytesFreeTests`, with a counting C library handed as `''`
   through `ForeignConfig.libraries`): `free` terminated at each of its
   polls and then sent again (each address freed at most once, none twice
   after the finalizer ran for all); two senders at once, the second
   started 0 to 59 polls after the first (one frees, one is told); the
   finalizer counted in C (once); a saved image (each use and `free` a
   ForeignError, the finalizer frees nothing, counted).
4. **`kajo run` never ended once an Ephemeron existed.** The finalization
   Process waits on its Semaphore for ever, and the run waited for every
   Process. Now `kajo run` (and its setup step) waits with
   `VM.waitUntilOnlyFinalizationWaits`: no Process alive, or the one alive
   waits on the finalization Semaphore (primitive 36's, read in a stop).
   No timed wait: the done condition is also broadcast when a Process ends
   with one left and when the one left starts to wait, with a generation
   word so the host looks once per change. A resumed image's run already
   ended at quiescence (the finalization Process waiting is quiescent).
   Tests: `RunWithAnEphemeronTests` (interpreted and under the hot JIT,
   bounded; a program whose forked Process still works runs its 400 ms).
5. **Two smaller things.** A library is opened inside a blocking region
   (`NativeLoading.librarySymbol` between `blockingBegin` and `blockingEnd`;
   the names are Swift strings by then). `heapPointerPassed` is still not
   held: a holding test needs an old ByteArray moved by the relocator while
   a call is held in C, and the relocation steps (`stepBegin`, `stepCopy`,
   `stepSwitch`) are VM test seams in `KajoVMTests`, which has no compiler
   for a binding; joining them (a kasm binding with primitive 173 and its
   pragma, or the steps reached from the compiler's tests) was weighed and
   not built in this follow-up.

Also changed: the stop test's expression goes on after its call (with
primitive 176 the Process ended right after the call, its worker went
idle, and the stop's record named no last parker); 176 and 177 are in
`ExtremeIntegerTests`.

The follow-up's checks by hand (`~/kajo-scratch/ffi/call/followup/gates/`,
`byhand.log` with each step's time and commit):

- The main session's own programs on the fixed code: `page/` answers 8.0
  for `MyMathSub ceil: 2.5` and runs `floor:`'s override once a call
  (`followup/page-after.txt`); `part4/hang/` ends (`hang-after.txt`);
  `fin/` ends with the freed addresses taken again (`fin-after.txt`).
- `just ios-check` and `just apps`, 0 warnings, on 26d55d9 (their first
  run on 67fab27 found two `unsafe` markers Xcode's compiler asks for,
  added in 26d55d9); `just new-check` ok on 26d55d9.
- The new suites with the foreign ones under ThreadSanitizer beside
  twelve loops (30 tests, 0 reports, 12 of 12 loops alive; the margin
  `foreign.runEnds` 7.6 to 8.8 s of 600) and in a release build.
- The kernel's tests at `--verify-level all`, interpreted and under
  `--jit all`: 279 of 279 each, 2158 verifier runs.
- The disassembly diff of 843ea98 against 26d55d9
  (`followup/disasm/final.txt`): 432 compared, 401 the same, the same 31
  differing as at 8158828 (`primitive` and `stopWorld`'s 30), `interpret`
  and `primitiveSend` the same.
- The Linux pieces on 26d55d9 (`followup/gates/linux.txt`): build,
  kernel-test (279 of 279, `verify=all`), vm-tests and vm-tests-load (780
  tests, 0 failed, 12 of 12 loops alive).
- The core tier on 827e8a7 (the doc commit after 26d55d9; the two differ
  in this doc only), `~/kajo-scratch/ffi/call/check-4/gates.log`:
  `failed=0` in 11 757 s, 31 gates. No THIN or PAST margin; the compiler
  bundle 277 tests (266 before the follow-up), the VM bundle 764; both
  matrices 159 rows with no fallback. The A/B against 843ea98, with the
  loop moved from 32 to 0 mod 64: at 1 worker `st-closures` 1.026 and
  `arith` 1.015 at equal instructions, past the start's own spread (0.996
  to 1.004; part 1's third tier read `st-closures` 1.007), and at 8 workers
  1.098 at most (`st-sends`, instructions 1.002); `interpret` is the same
  instruction for instruction, so read as where the code lies, not
  established.

### The C types: each check, its place in the argument buffer, its way back

`Sources/KajoVM/Foreign/ForeignTypes.swift` and `ForeignCall.swift`
(`foreignArgument`, `foreignAnswer`). Every argument has one 8-byte slot;
libffi is handed a pointer to each slot (`kajo_ffi_call`). A check reads the
heap and allocates nothing in it; a refusal names the argument, the
function, the type and the reason, and nothing is called. The result is an
8-byte buffer: libffi widens an integral result narrower than a register to
8 bytes, and the VM reads only the declared width and extends it itself.

| type | takes (every check, in order) | slot holds | gives (from the 8-byte result) |
|---|---|---|---|
| `Int8` `Int16` `Int32` `Int64` | a SmallInteger, or a LargeInteger of at most 8 bytes (read as a magnitude and a sign before any arithmetic); its value in the type's range | the value, two's complement (libffi reads the declared width, the low bytes) | the declared width, sign-extended; a SmallInteger, or for `Int64` past SmallInteger's range an 8-byte LargeInteger |
| `UInt8` `UInt16` `UInt32` | as above, 0 to the type's maximum | the value | the declared width, zero-extended; a SmallInteger |
| `UInt64` | as above; a negative Integer refused as negative; up to 2^64 - 1 | the value | a SmallInteger, or an 8-byte LargePositiveInteger past 2^62 - 1 |
| `Float32` | a Float (SmallFloat or boxed), rounded to 32 bits, refused when a finite value rounds to infinity; or an Integer that converts exactly to a Double and to a Float32 | the Float32's bits | widened to a Double; a Float |
| `Double` | a Float; or an Integer that converts exactly (`Double(exactly:)` and back) | the Double's bits | a Float (a SmallFloat when it fits, else boxed) |
| `CBool` | true or false | 1 or 0 (libffi's `uint8`) | the low byte not 0: true, else false |
| `CString` | nil (NULL); or a String or Symbol that is short (not past `Header.longBytesFrom`) with no NUL inside | NULL, or a pointer to a malloc'd copy with a NUL added | NULL: nil; else the bytes up to the NUL copied into a new String, bytes that are not UTF-8 repaired with U+FFFD (as primitive 131) |
| `ByteArray` | a ByteArray, String or Symbol, short | a pointer to a malloc'd copy (one byte at least, so an empty one is a valid pointer) | not a result |
| `InOutBytes` | a ByteArray, short, not read-only | a pointer to a malloc'd copy | not a result; after the call the copy is stored back into the same object (read again from the stack, `checkedStoreByte`), unless it became read-only during the call |
| `ExternalAddress` | nil (NULL); or an object whose class is the binding's address class (resolved with it: `ExternalAddress`) or a subclass, with slot 2 a SmallInteger equal to this launch's stamp, and slot 1 a non-negative Integer of at most 8 bytes | NULL, or the address | NULL: nil; else a new instance of the address class with the address (a SmallInteger, or a LargeInteger) and this launch's stamp |
| `Void` | not an argument | | nil |

Up to 16 arguments (both compilers refuse a seventeenth; primitive 174
refuses a method past 16 too). A byte object past the short limit is refused
by name. Copies live in C memory (malloc) from before the call to after the
answer is made, and are freed by the primitive.

### A call's steps, from the send to the answer

`primitiveSend` (`Interpreter/Send.swift`) saves the registers, stores the
method in the worker's word `primitiveMethod` and calls primitive 173
(`foreignCall`).

| step | what can happen there | fails the primitive? | why the function runs once |
|---|---|---|---|
| 1. who may call (`foreignUnavailable`: a release image, no engine, the host's refusal) | nothing | yes, before any call | nothing called yet |
| 2. the table: the entry for the worker's `primitiveMethod`, whose pending root still names that method (`ForeignState.entry`, a lock) | nothing (no allocation, no stop) | yes: the body resolves (primitive 174) and sends again | nothing called yet |
| 3. each argument checked and copied into C memory (`foreignArgument`) | reads the heap; no allocation in it, no poll, no stop | yes: the body asks why (primitive 175) and raises a ForeignError | nothing called yet; the copies are freed |
| 4. `blockingBegin`: owed young rounds serviced first | a young round this worker owes runs here; no stop can be requested of this worker inside a primitive but at its own allocations (none here) | no | nothing called yet |
| 5. the call (`engine.call`, libffi) | C runs; young rounds opened by others are acknowledged by proxy and scan this worker's flushed stack; every stop waits for the call's end (`stopWorld` waits for every active worker to park); a terminate or an interrupt waits for the next poll | no | the one call |
| 6. `blockingEnd`, the count `foreignCalls` | nothing | no | |
| 7. `InOutBytes` copied back into the object read again from the stack | a store with the post-store check (a relocation in progress); no allocation | no (a buffer made read-only during the call is not written) | |
| 8. the answer made (`foreignAnswer`) | an allocation (a LargeInteger, a boxed Float, a String, an ExternalAddress): it may collect, stall or park for another worker's stop | never with no error: an answer the heap cannot hold records out of memory, which ends the Process (`Workers/Run.swift`: a VM error terminates it); the send is never made again | the body never runs after a call; with the broken variant `answerFailsSoftly` it does, and the function runs twice |
| 9. `primitiveSend` writes the answer over the receiver | | | |

A rewound send (`m.failed`) leaves the Process to its error and the
Process ends: nothing in the VM resumes it.

### Broken variants

Each is a field of `ForeignTestSwitches` (`Foreign/ForeignEngine.swift`),
with its row in `SwitchTableTests`:

- `answerFails`: every answer is made as if the heap had no room for it
  (the exactly-once test holds the state rather than filling a heap).
- `answerFailsSoftly`: the broken variant of "nothing after the call fails
  the primitive": the primitive fails with no error, the body runs and the
  function is called twice (`anAnswerTheHeapCannotHoldEndsTheProcessAfterOneCall`).
- `keyNotRooted`: the table does not keep its methods alive; after a binding
  is removed and collected the table names a freed entry
  (`withTheKeyNotKeptAliveANewBindingFindsTheOldFunction`).
- `heapPointerPassed`, by hand only: a byte argument is passed as its body's
  address in the heap, which a young collection during the call moves; it
  damages memory, so no gate runs it:
  `KAJO_FOREIGN_BROKEN=heapPointerPassed swift test --filter theCopiesSurviveCollectionsDuringTheCall`.
- `LOWER_BROKEN_ALLOC_FIXED_ANY_SIZE` (part 0 b): `basicNew:`'s form with no
  test that a fixed class takes size 0
  (`withoutTheFixedClassTestTheFormAnswersWhereTheVMRefuses`).

### Part 0

- **a. The blocks compiled with their method.** One confirming block under
  `~/kajo-scratch/ffi/call/rule-blocks.txt` (its hash as given) on 843ea98:
  a plain release `kajo` of the start, arms D1, D2 (nothing set) and B
  (`KAJO_JIT_BLOCKS=1`), rows K, T, C1x, C2x, C3x, eighteen launches each,
  rotated (`blocks/run1.txt`, the reader `blocks/read.py`,
  `blocks/read.txt`). G 0.9838 of the twins on K's wall clock (at most
  0.995 asked); C at most 1.0013 over every row's wall clock and CPU (at most
  1.010); F 0.9993 on K and 0.9982 on T (at most 1.05); R every launch right,
  80 blocks added on K (median); Q the twins within 0.0078 on every row (at
  most 0.010). All hold: `NativeJitConfig.blocksWithMethodByDefault` is true
  (eedf8d5), its test reads true and `jit-default`'s check asks each summary
  for `jitBlocks` 1 and a block added (a new case in `check-tier-test.sh`).
  Spotlight's indexer ran beside the block's start (99 percent of a core at
  the reference launches) and its end (125 percent); the twins agreed.
- **b. `primBasicNew`'s refusals through the compiled form**
  (`Tests/KajoVMTests/Native/AllocRefusalsTests.swift`, 8f4eb05): a byte
  class, a sealed class (by `basicNew:` and by `basicNew`), a negative size,
  a size past the count field, a size other than 0 for a fixed class. For
  each the form answers nothing itself, the VM's primitive runs once through
  the helper and the answer is the interpreter's (the byte class is the
  VM's answer, an object: the form does not make byte objects, which is no
  refusal). The broken variant `LOWER_BROKEN_ALLOC_FIXED_ANY_SIZE` (1 << 47)
  fails the fixed class's row.

### Part 1: libffi in the package

- `Sources/CFFI`: libffi 3.8.3's thirteen files under `libffi/`, each byte
  for byte the archive's (`~/kajo-scratch/ffi/call/part1/cmp-files.txt`
  empty; the scratch source equal to the archive,
  `part1/src-vs-archive.txt` empty), the made headers under `made/apple`
  (the experiment's, the three Apple platforms' equal) and `made/linux`
  (made by libffi's `configure --disable-dependency-tracking` in the
  `swift:6.4.2` container, `--network none`), Kajo's `kajo_ffi.c` and its
  header, and a README naming each file and why each one left out is not
  needed. Apple's and Linux's made headers differ in
  `FFI_EXEC_TRAMPOLINE_TABLE` against `FFI_EXEC_STATIC_TRAMP`,
  `SYMBOL_UNDERSCORE`, `HAVE_MEMFD_CREATE` and the size of `long double`
  (`part1/linux-headers/diff.txt`).
- `Sources/KajoForeign`: `KajoForeign.engine`, the `ForeignEngine` a host
  hands the VM. `kajo` and the two test targets depend on it; KajoVM, the
  shells and the apps do not.
- `Tests/ForeignTestFunctions`: the tests' C functions, a table by name.
- Built with no warning in the files added: the Mac's debug, ThreadSanitizer,
  seeded and aligned A/B builds, `just apps` (both shells, 0 warnings) and
  the Linux container's build (`part1/builds/summary.txt`); `just
  ios-check` 0 warnings (it typechecks KajoVM, which imports no C). The
  release build of the tests needs `-enable-testing`, as `test-release`
  gives it; the plain `swift build -c release --build-tests` tried first
  fails on `@testable import` for every test target, not on these.
- Size: the release `kajo` is 4 600 440 bytes against the start's
  4 463 704 (+136 736; `__TEXT` +98 304), the whole module's code with it;
  CFFI's object is 53 798 bytes (`__text` 51 672), most of it `sysv.S`'s
  trampoline table page (`part1/size.txt`).
- `ForeignEngineTests` (KajoVMTests, on the Mac and on Linux) calls ten
  functions through the engine from Swift with no VM, and a signature past
  sixteen arguments or of no kind is not prepared. The experiment's
  structures and its variadic `snprintf` are not among the ten: neither is
  in this module.

### Part 2: the compilers

Both compilers state the rule of starting position 4 in the same words
(`Compiler.foreignForm` in `Sources/KajoCompiler/Compiler.swift`,
`Compiler>>foreignForm:` in `kernel/Compiler/Compiler.class.st`), checked
in this order: a second primitive or a second `cfunction:` ("a binding has
no other primitive"), the name ("cfunction: takes a non-empty String"),
the body ("a binding's body is empty"), more than 16 arguments ("a binding
takes at most 16 arguments"), each type in order ("argument N of a binding
has no type", "a binding's result has no type", "a binding's types are
plain names"). The synthesized body's nodes carry the source range 0 to 0
in both. Eighteen corpus entries (three accepted, fifteen refused) after
the pragma entries; both compilers agree on all. A syntax fuzz seed
(`LibZ-cfunction.class.st`). `TypeSyntaxTest>>testTypesCompileToNothing`
leaves bindings out: their types are not nothing.

### Part 3: the core

The two tables above. `Sources/KajoVM/Foreign/ForeignCall.swift`:

- **Exactly once.** Every check and copy before the call can fail the
  primitive, which has then called nothing; after the call nothing can.
  An answer the heap cannot hold records out of memory, which ends the
  Process (a VM error terminates it; nothing resumes the send). The body
  of a binding runs only when the primitive failed before a call, and
  calls the method itself through primitive 176 (the follow-up), which
  fails only before its call. Held by
  `eachSendCallsOnce` (2000 sends, 2000 calls, under no flag, `stop`,
  `preempt` and `scavenge`) and `anAnswerTheHeapCannotHoldEndsTheProcessAfterOneCall`
  (the switch `answerFails` holds the state; its broken variant
  `answerFailsSoftly` calls twice).
- **No heap address reaches C.** Each byte argument is copied into malloc'd
  memory; `InOutBytes` is copied back into the object read again from the
  stack after the call.
- **The table.** `ForeignState` (one per VM, in `VMLife`): an entry per
  method, keyed by the method's oop and holding a pending root
  (`registerPending`) that keeps the method alive while the entry holds it
  and that a forwarding stop rewrites; a lookup checks that the root still
  names the key, so a forwarded method misses and is resolved again, and an
  entry a forward left behind is retired at the next insert (its root given
  back, its signature kept until the VM's end); of two resolutions of one
  method the first to insert wins and the loser frees its own signature
  (the follow-up). The stamp is the host's or 61 random bits drawn at
  the VM's start, never 0.
- Primitives 173 (the call), 174 (`Foreign primResolve:library:addressClass:`)
  and 175 (`Foreign primWhy:arguments:`), all in `ExtremeIntegerTests`.
  Libraries are opened by `NativeLoading.librarySymbol` (the platform
  module; `''` is every image the process has loaded), or found in a table
  the host provides by name (the tests' `kajo-test`). The run line counts
  `foreignCalls` and `foreignRefused`.

### Part 4: the kernel

`kernel/Foreign/`: the type classes `Int8` to `Int64`, `UInt8` to
`UInt64`, `Float32`, `Double`, `CBool`, `CString`, `InOutBytes`, `Void`
(each with a class-side `foreignTakes` and `foreignGives`; `ByteArray` and
`ExternalAddress` have them too); `Foreign` (`isAvailable`, `whyNot`,
`call:receiver:arguments:`, `libraryOf:`, the two primitives);
`ForeignError` (with `function`); `ExternalAddress`
(`address`, `stamp`, `+`); `ExternalBytes` (`new:`, `at:`, `at:put:`,
`copyFrom:to:`, `replaceFrom:to:with:startingAt:`, `free`, `isFreed`; a
finalizer through an Ephemeron whose value is a cell the instance shares);
`LibC` (`malloc:`, `free:`, `copyInto:from:size:`, `copyTo:from:size:`,
all of the process's C library). `Context>>foreignCall:`. The tests'
binding `LibZ` and `ForeignTest` (crc32 against two known sums, compress
and uncompress of 1 KiB, `ExternalBytes`' bounds, double free and use after
free, the refusals' messages, and that a headless host calls C).

### Part 5: the hosts

`kajo run` and `kajo test` hand the engine (`Sources/kajo/Foreign.swift`);
`--foreign on|off`; a serving `kajo run --protocol` hands it refused unless
`--foreign on`. The shells and the generated apps hand nothing:
`apps-check.sh` and `new-check.sh` print and require `ffi=0
KajoForeign=0` for every product. `ForeignServeTests`: `evaluate` of a
call in a serving target says why without the flag and answers 891568578
with it.

### Part 6: the type checker

`TypeTable>>foreign:node:side:`: in a binding (primitive 173) each declared
C type reads as its class's `foreignTakes` (an argument) or `foreignGives`
(the result). Over a development image (two binding classes, LibC and
LibZ): 113 diagnostics before the change, 78 after; `argType` 50 and 15;
known sends 13 666 and 13 679; known results 9168 and 9175
(`~/kajo-scratch/ffi/call/part6/before.txt`, `after.txt`).
`TypeCheckerTest>>testABindingReadsItsCTypes`.

### Part 7: measured

`~/kajo-scratch/ffi/call/part7/` (`raw.txt`, `read.txt`; a release `kajo`,
one worker, five runs each interleaved, medians, the base loop subtracted):

| | interpreted | `--jit hot` |
|---|---:|---:|
| a call of `labs` (one Int64) | 100.9 ns, 1577 instructions | 99.1 ns, 1613 instructions |
| a primitive send of two arguments (`at:put:`) | 9.2 ns, 150 instructions | 1.1 ns, 29 instructions |
| `crc32` of 1 KiB from Kajo | 665 ns | 670 ns |
| `crc32` of 1 MiB from Kajo | 448 µs | 460 µs |
| `crc32` of 1 KiB from Swift (zlib directly) | 53 to 82 ns | |
| `crc32` of 1 MiB from Swift | 33 to 45 µs | |

A call costs about ten primitive sends: the table's lock and lookup, the
checks, the copies, two temporary allocations and the engine's closures.
A byte argument is copied in byte by byte (one relaxed atomic load each),
which is most of a 1 MiB call's 448 µs against zlib's own 33 to 45.

### Tried from the page alone

`~/kajo-scratch/ffi/call/page/`: two classes written from the page above
and nothing else, run by `kajo run` on the Mac: the C library's `getpid`
(27038) and `strlen: 'hello'` (5), and SQLite's `sqlite3_libversion`
(`'3.54.0'`), with no library the tests use.

### An image saved with addresses in it

By hand (`~/kajo-scratch/ffi/call/part4/saved/`): a program made an
`ExternalBytes` of 16 bytes and an address from `LibC malloc:`, saved its
image by name, and the saved image was run in a new `kajo`: it ran, and
each use was a ForeignError ("argument 2 of memcpy (ExternalAddress): an
address of another launch, or freed", and the same for `free`); the
`ExternalBytes` was then dropped and collected. Narrower than the brief's
line: no test holds it, and that the finalizer freed nothing is argued (it
calls `LibC free:` with the stale cell and the refusal is caught), not
counted on the C side. Found on the way, not this module's: a `kajo run` of
an image never ends once any Ephemeron exists (the finalization Process
waits for ever); `Ephemeron key: Object new value: 1 finalizer: [...]`
alone shows it (`part4/hang/`, gtimeout 20 s), so a `kajo run` of a program
that makes an `ExternalBytes` does not end.

### The checks of the bar

- The disassembly diff, 843ea98 against 8158828
  (`~/kajo-scratch/ffi/call/disasm/final.txt`): 432 functions compared,
  401 the same, `interpret` among them. `primitive(_:_:_:)` differs by its
  new case (173 to 175 go to `foreignPrimitive`). `stopWorld` and its 29
  specializations differ: in the final build one of its two calls of
  `parkLocked(_:_:via:)` is inlined (calls of `parkLocked` 2 to 1,
  `flushNativeCache` and `participateInScavenge` now called from it,
  `disasm/calls-*.txt`). The change comes with 40f5729 (a build of the
  start with only the counters' two cases differs nowhere,
  `disasm/counter-only.txt`; one at 8f4eb05 nowhere, `disasm/part0b.txt`;
  one at 40f5729 the same 30, `disasm/part1.txt`): the commit that gives
  `NativeTierConfig` its `foreign` field (and `KajoVM` its first
  `Foreign/` files); why the optimizer's decision moved with it was not
  read further. An inlining decision at a stop, not an instruction of the
  interpreter's or the send's path.
- `kajo aot`'s objects of six golden kernels (fib, sends, alloc, arith,
  ivars, storeheavy) and their `excluded.txt`: the start's and the head's
  byte for byte (`gates/aot-compare.txt`); no version moved.
- The Linux pieces before the tier (`gates/linux.txt`, on 030689e, the
  doc commit after 8158828): build, kernel-test (279 of 279 at
  `verify=all`, zlib from Kajo among them), vm-tests (780 tests, 0 failed)
  and vm-tests-load (780, 0 failed, 12 of 12 loops alive); the engine calls
  its ten functions on Linux too.
- The start against itself under `scripts/ab.sh` (`ab-control/ab/table.md`):
  every ratio at 1 worker 0.996 to 1.004; at 8 workers 0.967 to 1.039.
- By hand before the tier, on 030689e (the code of 8158828;
  `~/kajo-scratch/ffi/call/gates/byhand.log` with each step's time):
  `just new-check` ok (every product `ffi=0 KajoForeign=0`), `just seeded`
  ok (17 tests), `just model-check` (98 tests), `native-late` and
  `native-memory` ok, the new suites under ThreadSanitizer beside twelve
  loops (22 tests, 0 reports, 12 of 12 loops alive at the end) and in a
  release build (22 tests), the kernel-mode syntax fuzzer for 600 s with
  the new seed (`INITED` at run 3096, 40 579 runs, 574 new units, no
  crash), and the kernel's tests under `--jit hot` and `--jit all` with
  `--verify-level all` (279 of 279 each, 2158 verifier runs).
- The first core tier (`~/kajo-scratch/ffi/call/check/gates.log`, on
  a3c044a) failed `swift-test-load` on four tests of the compiler bundle,
  all this module's, and was stopped there (its process group killed, the
  loops and the test processes it left killed by pid): the kernel's tests
  in Swift ran headless with no engine; the Swift twin of
  `typesCompileToNothing` compiled the bindings with their types blanked;
  the types package now has 35 tests. Fixed in 7ed29e7 (three test files), then the tier ran again into `check-2/`.
- The core tier on 2889c59 (`~/kajo-scratch/ffi/call/check-3/gates.log`):
  `failed=0` in 11 648 s, 31 gates with `native-late` and `native-memory`
  (owed by the changed `scripts/native-check.sh`); against part 4's
  (`~/kajo-scratch/inlining/v4/check-2/gates.log`, 29 gates) `tsan-load`
  3873 s (3709), `swift-test-load` 744 (795), `test-release` 253 (168, a
  cold release-tests build), `soak` 324 (262), `seeded` 190 (146),
  `arc-check` 64 (112, warm). No THIN or PAST margin. Both matrices 159 rows,
  no fallback, frames missed only in the oracle's ring rows (Mac 2 to 5,
  iPhone 4 to 6) and the hog control. The compiler bundle 266 tests, the VM
  bundle 764.

### Binding a C function: the page for the person who writes one

You write one class per library and one class-side method per C function.
Nothing else: no C, no Swift.

    MyLib class >> library [
        <library: 'mylib' macOS: 'libmylib.dylib' linux: 'libmylib.so.1'>
    ]

    MyLib class >> add: a <Int32> to: b <Int32> ^<Int32> [
        <cfunction: 'add'>
    ]

    MyLib class >> sum: buf <ByteArray> length: n <UInt32> ^<UInt64> [
        <cfunction: 'sum'>
        <length: #n of: #buf>
    ]

- **The library.** A class-side method `library` with a `<library:>`
  pragma: the library's base name, and optionally its file name on the Mac
  (the iPhone and the iPad take the same) and on Linux. A name with a `/` is a path; `''` is the process itself
  (the C library is always there: `<library: ''>`).
- **The function.** A method whose body is only `<cfunction: 'name'>`, the
  C name. The pattern's arguments are C's, in C's order (`memchr(p, c, n)`
  is `in: p <ExternalAddress> find: c <Int32> size: n <UInt64>`). Every
  argument and the result carry a C type; a function that
  answers nothing says `^<Void>`. At most 16 arguments. Both compilers
  refuse a body, a temporary, a missing type, a type that is not one plain
  name and a second primitive.
- **The types.** `Int8` `Int16` `Int32` `Int64`, `UInt8` to `UInt64`
  (Integers in range), `Float32` and `Double` (Floats, or Integers that
  convert exactly), `CBool` (true or false), `CString` (a String with no
  NUL, or nil; a String back, or nil for NULL), `ByteArray` (bytes copied
  in), `InOutBytes` (a ByteArray copied in and back), `ExternalAddress` (a C
  pointer, or nil for NULL), `Void` (nothing), and a structure (below).
  Callbacks and variadic functions are not built.
- **Structures** (`docs/modules/ffi-structures.md`). A C structure is a
  subclass of `CStruct` whose instance variables are its fields, typed, in
  C's order:

      Class {
          #name : #TimeVal,
          #superclass : #CStruct,
          #instVars : [ 'seconds <Int64>', 'microseconds <Int32>' ]
      }

  A field is an integer type, `Float32`, `Double`, `CBool`,
  `ExternalAddress` (any pointer), or another structure class, which lies
  inside. Write `<TimeVal>` where C takes or answers the structure itself
  and `<Pointer[TimeVal]>` where it takes or answers a pointer to one:

      LibC class >> now: tv <Pointer[TimeVal]> zone: z <ExternalAddress> ^<Int32> [
          <cfunction: 'gettimeofday'>
      ]

      LibC class >> localtime: t <InOutBytes> ^<Pointer[Tm]> [
          <cfunction: 'localtime'>
      ]

  `tv := TimeVal new. LibC now: tv zone: nil. tv seconds` answers the time.
  `new` gives every field 0 (0.0, false, nil; a new structure inside). By
  value C has a copy. By pointer every field is written back after the call,
  so a read-only object is refused; nil is NULL; one object given for two
  pointers is two copies, and the later argument's is what it holds after.
  A result is a new object:
  by pointer, what C's pointer led to at the return, or nil; C's memory
  stays C's, so free it if C says so (declare that binding
  `^<ExternalAddress>`). The object is of the class itself, not of a
  subclass. A wrong object or a value that does not fit is a `ForeignError`
  before C is called: "argument 1 of gettimeofday (Pointer[TimeVal]): field
  2 of TimeVal (Int32): out of range".
  What to know: C must not keep the pointer after the call (zlib's
  `z_stream` cannot be bound so yet). Many of C's structures differ between
  Apple's systems and Linux in order, size or both (`stat`, `sockaddr_in`,
  `passwd`), and nothing checks a declaration against the header: write a
  class for each system. Arrays inside a structure, unions and bit fields
  have no notation yet; for those use bytes at offsets. By value a
  structure is at most 1024 bytes.
- **Errors.** A wrong value is a `ForeignError` before anything is called;
  its `function` is the C name and its `messageText` says which argument
  and why. So is a library or a function that does not exist.
- **Lengths** (calling C, part 2). When an argument is the number of
  bytes in a buffer, say so: `<length: #n of: #buf>` after the
  `cfunction:` pragma, one for each buffer that has a length, both names
  those of the pattern. The buffer is a `ByteArray`, an `InOutBytes` or an
  `ExternalAddress`; the length an integer type, or an `InOutBytes` that
  holds the length as C's own integer of 4 or 8 bytes (zlib's `compress`
  takes its length so). Before the call Kajo checks 0 <= n <= the bytes the
  buffer holds (for an address into an `ExternalBytes`, the bytes left in
  it; for an address C gave, nothing), and a length past it is a
  `ForeignError` with C not called. Declare it: without it nothing stops
  `crc32: 0 bytes: 'abc' length: 100` from reading 97 bytes past.
  `<cfunction: 'f' length: ...>` is refused: `cfunction:` is a pragma of
  its own.
- **What is copied and what is not.** A buffer of 32 761 bytes or more that
  is not read-only (a `ByteArray`, `String` or `Symbol` for `ByteArray`, a
  `ByteArray` for `InOutBytes`) is passed where it lies: C reads and writes
  Kajo's own bytes, with no copy, for as long as the call lasts and not a
  moment longer (C must not keep the pointer). A smaller one, a read-only
  one and every `CString` are copied in, and an `InOutBytes` copied back.
  A Process that writes the same buffer while C uses it gets mixed bytes,
  as two threads of a C program would.
- **The checking mode.** `kajo run --foreign check` (and `kajo test`, and a
  serving `kajo`) copies every buffer whatever its size between guards of
  known bytes and compares a `ByteArray`'s copy after the call: a byte C
  wrote past or before a buffer, or into one it may only read, is one line
  on standard error naming the function and the argument, and the run
  line's `foreignFindings` counts it. The answer stands; nothing else
  changes. Run a new binding's tests under it.
- **C memory.** `ExternalBytes new: n` is C memory of `n` bytes (`malloc`),
  read with `copyFrom:to:` and `at:`, written with
  `replaceFrom:to:with:startingAt:` and `at:put:`, freed with `free` or by
  the collector when forgotten. A second free or a use after it is an error.
  An address made from it (`+`, `asExternalAddress`) knows it: `+` may not
  leave it, a declared length is checked against the bytes left, the
  address keeps the memory from being collected, and once `free` began any
  use of it is an error. `free` waits for the calls already using the
  memory to return.
- **A call that waits** (calling C, part 3, `docs/modules/ffi-leave-vm.md`).
  A Process in a C call holds its worker's thread and nothing else: the
  rest of the VM goes on (collections, stops, saves, the other Processes),
  and when every worker is in C beside work ready, a spare thread takes
  the work (8 spares by default). So a C function may wait for something
  another Kajo Process does: a pipe it writes, a flag it sets through C.
  What C is given stays where it is for the call: an object passed as an
  argument is not collected, a buffer passed where it lies does not move,
  and `become:` of it is refused while C holds it (the refusal says so).
  A save waits for every call to return. Redefining the class of a method
  that a Process in C is running is refused, as for any running method.
- **A loop of short calls** (calling C, part 4e,
  `docs/modules/ffi-call-slices.md`). A Process that calls C again and
  again (polling a device, reading a pipe in small pieces) keeps its worker
  between the calls, and the VM checks its time slice only every 1024 sends
  and backward jumps, which in such a loop can be a tenth of a second. Other
  ready work does not wait for that check: when work has waited about a
  time slice (5 ms) and the VM found every worker in C each time it looked,
  a spare thread takes the work, as for one long call. So a Delay beside
  such a loop fires within a few milliseconds of its time, and the loop
  goes on making its calls on its own thread. Each such loop can end up
  with a thread of its own (at most the 8 spares). Nothing of this costs a
  call anything. On the main worker a loop of calls ends its turn at the
  turn's budget instead (part 4d).
- **Ending a Process in C.** `terminate` of a Process in C does not cut it
  off: it answers false, and `Process>>terminate` says on the Transcript
  which C function it waits for; the Process unwinds (its `ensure:` blocks
  run) at its first poll after C returns (the next send or backward jump).
  So what the method does before that poll still runs: the call's answer is
  stored and a statement with no send after it runs too. In
  `fd := Lib open: path. self use: fd` the answer is stored in `fd`, then
  the termination is taken at the send of `use:`, and the `ensure:` block
  that closes `fd` sees it: write the cleanup to read the variable, not to
  assume the call never answered. A C function that never returns keeps its
  Process: a close of the VM (an app's, `kajo`'s end) waits a few seconds,
  then names the function on standard error and leaves the thread and the
  VM's memory to the process. Make long waits in C end on a signal you
  control (a pipe, a timeout).
- **Where it runs.** `kajo run` and `kajo test` call C on a development
  image; a serving `kajo` only when started with `--foreign on`; an app made
  by `kajo new` in its Mac Debug build, when its project says
  `KAJO_FOREIGN: YES` (`docs/modules/ffi-apps.md`, part 2); nothing calls C
  in a release image or on iOS yet. `Foreign isAvailable` and
  `Foreign whyNot` say whether and why not.
- **Overriding.** A binding may be overridden in a subclass and called
  through super; the call is the method's own, made once.
- **What no check catches.** A wrong declaration (a type that is not the
  C function's) corrupts memory or ends the process. A binding is as
  powerful as C.
- **Across a restart** (the resume list, `docs/modules/resume-list.md`).
  Nothing of C memory is saved with the image: in the next launch an old
  address or `ExternalBytes` is a ForeignError when used, and its
  finalizer frees nothing. A class that owns C memory joins the resume
  list and allocates again in its hook:
  `MyBuffer class >> initialize [Smalltalk joinResumeList: self]`
  (run by the image build; a class defined live joins where it is
  defined), and
  `MyBuffer class >> resumeAfterSnapshot [bytes := ExternalBytes new: 16]`.
  The hook runs in the Process that saved, after the kernel's four, in the
  order the classes joined; an Error in it is one Transcript line and the
  next member is told. Other saved Processes are not held back: one that
  uses the memory reads `Smalltalk resumeCount` before the save and waits
  in `Smalltalk waitUntilResumed: count` first. A hook that terminates
  the Process that runs the list (or a termination that lands on it) ends
  the list there: the members after it are not told, but the resume is
  still counted and the waiters go on. A `kajo run` of the saved image
  ends when its work is done, whatever C its hooks called (since the
  resume list's follow-up).
- **On the main thread** (part 4d, `docs/modules/ffi-main-thread.md`).
  A binding whose library must be called on the process's main thread
  (AppKit, UIKit, most of Apple's frameworks, window and input libraries)
  says so with one more pragma:
  `MyLib class >> mainWindowCount ^<Int32> [<cfunction: 'my_count'> <mainThread>]`.
  The mark only checks: sent by a Process that is not on the main worker
  it is a `ForeignError` before C is called ("... is marked <mainThread>
  and is called on the main worker only: send it inside
  ProcessorScheduler onMainDo: [...]"). Put the call in the helper:
  `n := ProcessorScheduler onMainDo: [MyLib mainWindowCount]`. The helper
  moves the Process to the main worker, answers the block's value and
  moves it back, by every way out of the block (its value, an error, a
  `^` out of it, a termination); an Error in the block reaches your
  handler with the Process off the main worker again. A Process that is
  main-affine already (the user interface's own) just evaluates the block.
  The Process keeps its priority: at normal priority it waits for a turn
  of the main worker that has budget left. Keep the block short: it holds
  the user interface for as long as it runs. A plain binding sent from
  the main worker is called on the main thread too, and holds the user
  interface for its length: whatever may take long is forked, never called
  from the main worker. A turn of calls ends at the first poll after the
  call that passed the turn's budget. Where no main worker is turned
  (`kajo run`, `kajo test`) the helper is an Error at once and a marked
  binding is refused when it is first resolved; nothing waits. A host
  whose main worker is turned by a thread that is not the process's main
  thread refuses a marked call before C is called.

## The main session's check

Two rules written before each hand-back (`~/kajo-scratch/ffi/call/verify/rule.txt`
and `rule-followup.txt`), everything run by the main session while the
owner was away. The record is `docs/decisions/121-calling-c-part-1.md`.

- **The first hand-back** (7b8c6f4, its tier `failed=0`): libffi's files
  equal to the archive's, the blocks' block read again with the same
  numbers, the models and the kernel's tests at `--verify-level all`
  right; and four faults, two shown by a program written from the page
  above and a program that forgets its buffers, one by a race test through
  the engine's closures, one by reading. They went back to the agent
  ("The follow-up").
- **The follow-up** (13f2e38, its tier `failed=0`): the same programs give
  the right answers on the first call, interpreted and under the hot JIT;
  the program that never ended ends; the race test, taken into the suite,
  reads `releasedInCall=0` with both resolutions made. Bindings compiled in
  a running image work, and one compiled again to another C function calls
  the new one.
- **A fifth fault, in the follow-up's own fix, found by reading the diff
  and then shown**: primitive 177 (`Foreign primTake:`) wrote slot 1 of any
  pointer object. `Foreign primTake: aProcess` set the Process's state to 0
  and a `terminate` after it ended the VM with exit status 133
  (`verify/followup/take/`). cbb94b0 refuses a sealed class's instance, as
  `instVarAt:put:` does; `ForeignTest>>testTheTakeOfAStampRefusesTheVMsOwnObjects`
  fails before it (a Process, a Semaphore, a class, a String, an integer,
  nil and a read-only address are refused). The comment at the library's
  opening is corrected in the same commit: a stop does wait for it, which
  is why the method held across it is still the same one after.
- **The disassembly** of 843ea98 against cbb94b0
  (`verify/followup/disasm/`): 432 functions compared, 401 the same, `interpret` and `primitiveSend` among them; the 31 that differ are the ones the agent named (`primitive` for its new case and `stopWorld` with its specializations for one inlining).
- **The core tier on cbb94b0** (`~/kajo-scratch/ffi/call/check-5/gates.log`):
  `failed=0` in 12 140 s, 31 gates, nothing left running after any; every line names cbb94b0 and Xcode 27C47. The kernel 280 tests, the compiler bundle 277, the VM bundle 764, the Linux VM pieces 780 each with 12 of 12 loops alive in the loaded one; no margin THIN or PAST; the loaded sanitizer gate 4044 s (3873 and 3777 s in the two tiers before). The A/B's 18 rows read 0.980 to 1.012 at instructions within 0.5 percent, and the two rows the follow-up's tier read slower, `st-closures` and `arith` at 1 worker, read 1.001 and 1.000 here. The Mac's matrix missed 13 frames of 25 200 in the scenarios and the iPhone's 9, with 3 in one load row, every one under the stop-the-world oracle; no fallback in either. The Mac shell and the iOS shell built by the gate hold no symbol of libffi or `KajoForeign` by the main session's own `nm` (`verify/app-nm/`; `kajo` as the control holds 88).
- **One sentence of "What is not met" is wrong**, found by the reader for
  the next part and read in the code by the main session: a young object
  can be moved during a call (the main worker's offloaded half,
  `YoungCollection/Owner.swift:9-16`, and an object of another worker's
  nursery, whose owner collects it while the caller stands in C). The
  copies are what makes both harmless; nothing in the product passes a
  heap address.
