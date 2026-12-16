# Calling C, part 1: the call

## Status

Briefed 2026-12-16 by the main session while the owner was away. The
owner's words: "I would like for it to be very easy to distribute modules
binding native code as Kajo, not with a C/Swift layer" (2026-12-07),
"Yes, start design" (2026-12-10), "libffi" (2026-12-11). The design is
`docs/modules/ffi.md`, the decisions `docs/adr/0017-calling-c.md`. Built
by a build agent after decision 120; nothing is built yet.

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

Built by a build agent from 843ea98 (2026-12-16). What is not met is
said first in "What is not met" below, which is written last; the two
tables come first because the core was built after them.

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

### Binding a C function: the page for the person who writes one

You write one class per library and one class-side method per C function.
Nothing else: no C, no Swift.

    MyLib class >> library [
        <library: 'mylib' macOS: 'libmylib.dylib' linux: 'libmylib.so.1'>
    ]

    MyLib class >> add: a <Int32> to: b <Int32> ^<Int32> [
        <cfunction: 'add'>
    ]

- **The library.** A class-side method `library` with a `<library:>`
  pragma: the library's base name, and optionally its file name on the Mac
  and on Linux. A name with a `/` is a path; `''` is the process itself
  (the C library is always there: `<library: ''>`).
- **The function.** A method whose body is only `<cfunction: 'name'>`, the
  C name. Every argument and the result carry a C type; a function that
  answers nothing says `^<Void>`. At most 16 arguments. Both compilers
  refuse a body, a temporary, a missing type, a type that is not one plain
  name and a second primitive.
- **The types.** `Int8` `Int16` `Int32` `Int64`, `UInt8` to `UInt64`
  (Integers in range), `Float32` and `Double` (Floats, or Integers that
  convert exactly), `CBool` (true or false), `CString` (a String with no
  NUL, or nil; a String back, or nil for NULL), `ByteArray` (bytes copied
  in), `InOutBytes` (a ByteArray copied in and back), `ExternalAddress` (a C
  pointer, or nil for NULL), `Void` (nothing). Structures, callbacks and
  variadic functions are not in this part.
- **Errors.** A wrong value is a `ForeignError` before anything is called;
  its `function` is the C name and its `messageText` says which argument
  and why. So is a library or a function that does not exist.
- **C memory.** `ExternalBytes new: n` is C memory of `n` bytes (`malloc`),
  read with `copyFrom:to:` and `at:`, written with
  `replaceFrom:to:with:startingAt:` and `at:put:`, freed with `free` or by
  the collector when forgotten. A second free or a use after it is an error.
- **Where it runs.** `kajo run` and `kajo test` call C on a development
  image; a serving `kajo` only when started with `--foreign on`; nothing
  calls C in an app or a release image yet. `Foreign isAvailable` and
  `Foreign whyNot` say whether and why not.
- **What no check catches.** A wrong declaration (a type that is not the
  C function's) corrupts memory or ends the process. A binding is as
  powerful as C.
