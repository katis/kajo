# Stage 0: a primitive is the kernel's

## Status

The brief, since 2026-12-25. Written as a draft on 2026-12-24 by the
study session of `docs/modules/remote-and-isolates.md`; read whole by the
main session, which folded its five additions into the parts below and
made it its own. Built on 2026-12-25 ("As built", at the end; decision
148). Nothing of
Kajo was run for the brief: every fact below is a reading of the tree at
8778e875, with its file and line, and is to be checked before it is built
on (calling C from apps, parts 3 and 4, went into the same area since:
decisions 143 and 145).

The owner, 2026-12-24, on that proposal's question 7 (the two
experiments, then stage 0 built first): yes. Stage 0 is the first of
the stages the owner agreed to (0 to 3, with 1b), and the one every
route needs.

Kind of change (`docs/PROCESS.md`): the core's protocols. It adds a bit
to the class format and so moves an image format.

Its order: after calling C from apps (done, 145) and the module try
(run, 147).

Part 1 ran on 2026-12-25 and stopped the work as this brief told it to:
starting position 1 was wrong. "Part 1 as found" below says what it
found and what the main session decided on it; parts 2 to 4 are built
from there. Where that section and an older sentence of this brief
differ, the section holds.

## What it is

Today any code that can have a method made can give it any primitive
number, in any class. The file primitive then writes for it. This
module makes the make refuse that: a method with a primitive number is
made, installed, remade and loaded only in a class that the image
builder marked as the kernel's.

By itself it confines nothing: any code can still compile a method into
a kernel class. It becomes a wall at stage 1, when code can be a module
that cannot name a kernel class, and at stage 2, when compiling into a
class is a mirror's. It is built first because every later stage rests
on it and because it breaks nothing today.

## The rule, in one sentence

A method carries a primitive number only if its class has the kernel
mark, which the image builder alone sets; the one number free of the
rule is 173, a C binding, which stays as it is today under the host's
own switch.

## What is known (check these before building on them)

Where a method is made and verified:

- **The make.** `primMakeMethod`,
  `Sources/KajoVM/ObjectModel/LiveMethods.swift:155`, calls
  `makeMethod` (`:185`) in a stop.
  `CodeReader.read` takes the primitive number from the CompiledCode
  at `:241` and checks only that it is a small non-negative integer
  below 2^20. `makeMethodObjects` stores it
  (`Sources/KajoVM/Loader/MethodBuilding.swift:141`).
- **The verifier.** `verifyHeapMethod`,
  `Sources/KajoVM/ObjectModel/ObjectModelPrimitives.swift:403`. At
  `:417` it checks `prim < primitiveTableSize` (256,
  `Sources/KajoVM/Interpreter/Primitives.swift:2`). At `:419` a block
  method must have none. Nothing ties a number to a class.
- **A primitive does not check who calls it.** The file primitive
  (`filePrimitive`, `Sources/KajoVM/ObjectModel/LiveClasses.swift:912`)
  checks its two arguments and never its receiver.
- **The one rule about primitives and classes that exists** is for a
  method added to a sealed class: it has no primitive
  (`sealedExtensionProblem`, `LiveMethods.swift:118` to `:123`).

Who reaches the make and the verifier (each must hold the rule, and
`verifyHeapMethod` is on every path but the image build's own):

| Path | Where |
|---|---|
| The make primitive, 143 | `LiveMethods.swift:155`; from `CompiledCode>>makeMethodIn:`, `kernel/Compiler/CompiledCode.class.st:144` |
| The kernel's compiler | `Behavior>>compile:classified:`, `kernel/Classes/Behavior.class.st:104`; doits, `kernel/Compiler/Compiler.class.st:894` and `:831`; a redefinition's methods, `:781` |
| The development protocol | `method.compile`, `kernel/Development/DevSession.class.st:350`; `class.define`, `:320`; `evaluate`, `:373` to `:383`; `process.evaluate`, `:415` |
| Loading a Tonel file in the image | `kernel/System/TonelLoader.class.st:8` and `:67` |
| Install, 97 | `ObjectModelPrimitives.swift:279` verifies the method again |
| Redefine, 146 | `LiveClasses.swift:507` makes every method of the reshaped classes again; the stub of a removed method has no primitive (`:694` to `:703`) |
| The image build | `Sources/KajoVM/Loader/Image.swift:327`, `:355`, `:820`, from the bootstrap compiler (`Sources/KajoCompiler/KernelBuilder.swift`) and from kasm (`prim=`, `Sources/KajoVM/Loader/KasmParser.swift:246`) |
| The image loader | `Sources/KajoVM/Loader/ImageFile.swift:362`, every method of a saved image |
| The fuzzer's entry | `Sources/KajoVM/Loader/FuzzEntry.swift:125` |

Run-once, 85, refuses a method with a primitive already
(`docs/modules/kernel-live.md`), so a doit cannot carry one.

The compilers' part. Neither is a boundary. Both take `<primitive: n>`
for 1 to 255 (`Sources/KajoCompiler/Compiler.swift:1032` to `:1039`;
`kernel/Compiler/Compiler.class.st:294` to `:303`). Both turn
`<cfunction: 'name'>` into primitive 173 and a `cfunction:types:`
pragma (`Compiler.swift:919` to `:1007`; `Compiler.class.st:332` to
`:389`).

What carries a primitive today (a script over `kernel/`, and searches):

- `kernel/` has 204 methods with a primitive or a C binding, on 159
  numbers. 195 are outside its tests, in 28 classes. 31 numbers are on
  more than one method.
- The other 9 are C bindings in four probe classes of `kernel/Tests`
  (`LibZ`, `ErrnoProbe`, `MainThreadProbe`, `ForeignNoLibrary`).
- `tools/`, `types/` and `apps/Shared/smalltalk` declare none.
- No test of `kernel/Tests` makes a method with a primitive in a class
  outside the kernel and expects it to work. Three files have such
  source in a String: `CompilerTest` (`:118`, `:120`) only compiles;
  `LiveCompileTest` (`:138`) and `DevelopmentTest` (`:294`) expect a
  refusal for a sealed class.
- 38 files of `Tests/KajoVMTests` name a kasm `prim=`, and 9 files of
  `Tests/KajoCompilerTests` name `<primitive:` in a source. Those read
  compile into `Object` (`ForeignMainThreadTests.swift:237`,
  `ClassVariableTests.swift:147`). Which of the others make a
  primitive in a class that would have no mark was not settled by
  reading (`RedefineOrderTests.swift:17` is one to look at).

The image build knows where a class came from
(`KernelBuild.package(ofFile:tag:)`, `KernelBuilder.swift:39`), and
`kajo build-image` takes
the kernel's directories as plain arguments and every other package
as `--with <dir>` (`Sources/kajo/main.swift:340`).

The class format word has bits 0 to 22 in use (`ClassFormat`,
`Sources/KajoVM/ObjectMemory/Generations.swift:108` to `:110`) and is
saved with an image. The image file's version is 6
(`ImageFile.swift:86`).

## What "the kernel" means before there are modules

Stage 0 comes before stage 1, so "the kernel's module" is not there to
ask. Three ways to say which class may carry a primitive:

| | A mark on the class | A list in the VM | The host's switch |
|---|---|---|---|
| What it is | One bit of the class format, set by the image builder for a class read from a kernel directory, and for every class of a kasm program | For each number, the classes and selectors that may carry it, kept in the core and compared with `kernel/` by a test | A target makes a method with a primitive only if it was started to (as `--foreign on` is for C) |
| A primitive in a class of an app or a module | Refused | Refused | Allowed, when the switch is on |
| A new method in a kernel class that borrows a number (`Object>>myWrite:contents:` with 148) | Allowed | Refused | Allowed, when on |
| Editing a kernel method that has a primitive, live | Works | Works for the same class, selector and number; a new home for a number needs the core's list changed first | Works, when on |
| What it costs | One bit; one test in the verifier; the image builder | About 200 rows to keep true, and a test that reads `kernel/` | A flag from the host to the VM; nothing about classes |
| What stage 1 needs from it | The mark is what "the kernel's module" will mean | The same, and more | Nothing: a module's class is not told from the kernel's |

Recommended: **the mark on the class.** It is the smallest thing that
tells a module's class from the kernel's, which is what the later
stages need. The list is stronger and can be laid over the mark later;
part 1 counts what it would take. The switch alone does not serve: it
cannot refuse a module while it allows the kernel.

The rule reads the mark of the class the methods are for, as
`installTarget` reads the sealed bit (`LiveMethods.swift:79`): `Foo
class` may carry a primitive when `Foo` has the mark.

No primitive sets the mark. Define (145) makes a class without it.
Redefine (146) keeps a class's mark, since the class keeps its index.

## What happens to live development of the kernel

It must keep working, and with the mark it does:

- Changing a kernel method that has a primitive, adding one to a
  kernel class, or giving a kernel method a primitive it did not have:
  allowed in a development image, as today. The class has the mark.
- A new kernel class that is defined in a running image has no mark.
  Its methods without primitives work at once. One with a primitive is
  refused, with a reason that says what to do: write the class's file
  under `kernel/` (the tools do) and build the image again.
- A release image makes and installs nothing already (IMG-5). Nothing
  changes for it but the loader's check, which its marks pass.

## What happens to a C binding

Today any class can hold one, and since 2026-12-24 a generated app's
Mac Debug build with `KAJO_FOREIGN: YES` calls C from its own classes
(ADR 0017, part 5). The proposal's rule has a second half, "a C
binding only in a module that was given C", and no module exists
before stage 1.

So stage 0 leaves C bindings alone. Primitive 173 is free of the rule,
in any class, and what decides whether it runs is what decides today:
whether the host handed an engine (`--foreign`, `KAJO_FOREIGN`). The
second half of the rule waits for stage 1. The other calling-C numbers
(174 to 181) are methods of `Foreign`, a kernel class, and fall under
the rule like any other.

Calling C from a Release app (decisions 143 and 145) ties its table to
no mark on a class and leaves 173 open to every class: a release image
finds a function in its host's table, whichever class binds it. The two
rules do not meet in code. Part 1 checks that against master as it is,
and FFI-29 to FFI-34 stay true as they are written.

## The error

The reason is the make's String, which the kernel signals as a
CompileError already (`CompiledCode.class.st:148`), so no path gets a
new kind of error:

- from the make: "the VM refused the method: a primitive (148) in a
  class that is not the kernel's";
- for a class defined in the image, the same with ": write its file
  under kernel/ and build the image again";
- from install (97) and redefine (146), through the reasons they
  give today;
- from the image loader, a load error that names the method.

## Part 1 as found (2026-12-25)

By a build agent on 853caf46, nothing committed; its findings are
`~/kajo-scratch/rpc-study/stage0/part1.md`, its scratch change
`instrument.patch` beside it. The main session reproduced the first
finding on an unchanged `kajo` (`verify/` there) and read the two places
in the code. The counts are the agent's, from a scratch copy with the
rule on.

- **Position 1 is wrong: the image build runs methods no verifier saw.**
  `Image.installKernelMethods` makes the build's methods with the
  assembler's bytecode check alone, and `KernelBuild.build` then runs
  `Smalltalk initializeKernel`, which sends `initialize` to every class
  that has it, an app's too. An app class with `<primitive: 19>` in a
  second directory was built and its primitive ran in the build. `kajo
  run x.kasm` makes and runs the same way.
- **Decided by the main session: the rule is one function, called from
  two places.** "Why may this class not carry this primitive" is asked
  by `verifyHeapMethod` and by the builder's planning in
  `installKernelMethods`, before anything of the build is made or run. A
  build that wrote such a method would write an image its own loader
  refuses, so the builder has to refuse it, with the file and the line.
  The builder is the host's, not a compiler; the compilers stay as they
  are. A kasm program's classes all have the mark, so nothing changes
  for `kajo run x.kasm`.
- **The command decides the kernel from its directory argument**, not
  from where the first file lies: with an empty first directory "the
  first file's directory" marked the app. Open question 2's answer
  stands as written.
- Positions 2, 4, 5 (by reading), 6, 7 and 8 are right. With the rule on
  and the builder marking, no method was refused in 1259 Swift tests,
  the kernel's 300 and the development image's 397; with nothing marked
  the same check refuses in them. Position 3 is right for fixtures in
  source and wrong for kept image files. `LiveClassTests`,
  `RedefineOrderTests` and `ReviewFixesKernelTests` give primitives 145
  to 149 to classes of their own: they pass when the builder marks the
  test's first directory, which is what the library's build does for a
  test as the command does for `kernel/`.
- The mark is set in three places, not one: the well-known definitions
  (`verifyImage` compares their format), the kasm loader, and
  `defineKernelClasses`.
- **Expected results that move** (named to the owner, 2026-12-25): the
  image file's version, 6 to 7, with the words an older image gets (they
  name the large-bytes work today); a bad-version case of
  `ImageFileTests` that writes 7; seven kept fuzz seeds written again
  (`class-pool`, `image`, `large-objects`, `live-class`, `long-bytes`,
  `saved-shapes`, `saved-states`). No golden checksum moves (they are
  program answers), and not the generated project's fixture.
- An app's extension of a kernel class may carry any primitive: the mark
  is the class's. The table above allows it, and stage 1 is what closes
  it.
- Two cases read and not run, each owed a test in part 3: a kernel class
  removed and defined again in a running image has no mark (as the
  brief says of any class defined in an image); and a class-side method
  with a primitive that is still held after its kernel class was removed
  and freed. Starting position for the second: such a method is in no
  class, can be run by nothing (85 refuses a primitive, 97 verifies
  against the class it would enter), and must not make a saved image
  refuse to load; say what the loader does with it and why that is safe.
- Two test-only seams copy a verified method without verifying
  (`replaceMethodInStop`, from `VM.replaceMethods`): say that they stay
  test-only, or put the rule there.
- The list (the second way) would be 191 rows for 158 numbers, 31 with
  more than one home, and rows in 48 test files: not small, not built. A
  `--kernel` option would change every generated project's script. A
  marking switch needs a host flag and a path in define that a session
  could reach: not built.

## Starting positions (to be measured; say where one was wrong)

1. Putting the check into `verifyHeapMethod` covers the make, install,
   redefine and the loader, and nothing else makes a method that can
   run.
2. No test of the plain gate, the kernel's tests or the compiler tests
   makes a primitive in a class that would have no mark, but for tests
   that expect a refusal.
3. Every kasm fixture and every Tonel build of the tests gets its
   marks from the builder with no change to the fixture.
4. No generated app, shell scenario or `--with` package declares a
   primitive other than 173.
5. The check costs nothing that a measurement can see: it runs when a
   method is made and when an image is loaded, never on a send.
6. No primitive runs a method object that lookup did not find, except
   run-once (85), which refuses a method with a primitive. If one runs a
   hand-made method, the verifier's check is not on every path.
7. kasm is read by a host and never by a primitive: no command that
   reads kasm is reachable from a session. ("Every class of a kasm
   program has the mark" is right only while that holds.)
8. Whoever gives `kajo build-image` more than one plain directory means
   the first as the kernel and no later one: a generated app's build
   does (`$kajo_root/kernel $project/src`, read by the main session in
   the fixture's `scripts/build-images.sh`), and no later plain
   directory of any script, gate or test declares a primitive other
   than 173.

## Parts

1. **Count and decide, build nothing else.** The eight positions above,
   each with its file. For position 6, a list of every primitive that
   takes a method object as an argument (the debugger's restart and
   step, `process.evaluate`, any `valueWithReceiver:` form), each with
   what it does with a primitive number. For position 7, which commands
   read kasm. For position 8, every caller of `kajo build-image` and of
   `KernelBuild.sources(in:)` with more than one directory, each with
   what its later directories declare (the generated project's fixture
   is an expected result, and is not to change for this).
   The four things reading could not decide (the last section). For the
   list (the second way): how many rows, how many numbers have more than
   one home, which tests would need a row. The expected results that
   will move, each named (below): whether the image file's version and
   the golden checksums move is settled here, before part 2. A scratch
   build that cheats (the rule on, the builder marking nothing) to see
   what breaks first; never committed. Part 1's findings go to a file in
   the scratch directory before part 2 starts. **If position 1 or 6 is
   wrong** (a method can run that the verifier never saw), or position
   8 is wrong in a way that would give an app's classes the mark, the
   work stops there and is handed back: the rule's place changes, and
   that is not decided by building.
2. **The mark and the rule.** The bit in `ClassFormat`; the image
   builder sets it; the rule as one function, called by the verifier
   and by the builder's planning ("Part 1 as found"), with the exception
   for 173; the reasons, the builder's with the file and the line; the
   image's version, 7.
3. **The tests** (below), each failing on the commit before part 2 or
   with the switch.
4. **The records**: the row for `docs/INVARIANTS.md`, a line in
   `docs/STATUS.md` if a cell moves, "As built" here.

## Tests

Before the code where possible.

- **The broken variant**: a test switch, `anyClassMayCarryAPrimitive`,
  that turns the rule off in the verifier. Named in the switch table.
- **In the kernel**, `LiveCompileTest>>testAPrimitiveIsTheKernelsOnly`:
  a class defined in the test (so without the mark) is given `probe
  <primitive: 19> ^ 0`; the compile must signal a CompileError whose
  text names the rule; the same source compiles into a kernel class;
  `<cfunction: 'labs'>` compiles into the class without the mark. With
  the switch on, the first compile succeeds and the test fails: that
  is the test failing without the rule.
- **In Swift**: the image loader refuses an image in which a method of
  a class without the mark has a primitive (a mutation of a built
  image, as `ImageFileTests` mutates today); install (97) refuses a
  hand-made such method; a redefinition that would remake one is
  refused whole (IMG-7 stays true); a kasm image and the kernel image
  load as before.
- **The fuzzers**: the snapshot fuzzer's and the kasm fuzzer's seeds
  still load or are refused cleanly; say which seeds had to be made
  again.
- A test waits on progress, makes the order it asserts, and prints
  what it compared.

## The row for `docs/INVARIANTS.md`

In IMG, the next free number:

> A method with a primitive number is made, installed, remade and
> loaded only in a class the image builder marked as the kernel's; a C
> binding (173) is the one exception. | kernel-primitives.md | `kernel
> LiveCompileTest>>testAPrimitiveIsTheKernelsOnly`, `test <the Swift
> test's file and name>`, `verifier verifyHeapMethod`

## What it owes

By `docs/PROCESS.md`'s table for the core's protocols: a brief (this
one, made the main session's); no model exists for the make and none
is added (the make's stop is unchanged; `docs/modules/kernel-live.md`
says why it needed none); the broken variant named; then the fast
gate (`just check`), and `just check --only
tsan-load,seeded,model-check,soak`; the new tests alone 20 times,
plain and under the sanitizer.

Expected results that move, each to be named in the commit, the
hand-back's first lines and to the owner: the image file's version;
the kernel image's checksums in `scripts/golden.sh` and
`scripts/expected-results.txt`, if they cover the class formats;
whatever image fixtures the tests and the fuzzers keep.

## The bar

- Every path of the table refuses a primitive in a class without the
  mark, the image build among them, and each refusal has a test: the
  build of an app class with a primitive fails before anything runs.
- The kernel's tests, the tools' and the checker's pass unchanged, or
  each changed test is named with its reason.
- A development image still takes a changed kernel method with a
  primitive: shown by a test, and once by hand through the browser.
- A generated app's Debug build with `KAJO_FOREIGN: YES` still calls
  C: its gate passes.
- An image built before this module is refused with a reason that says
  it is older, not that it is damaged.
- Each starting position is said right or wrong.

## Rules of the house that bind here

- Trust boundaries are primitives and hosts, never compilers: the rule
  is in the verifier, and the compilers are not changed to enforce it.
- A new rule in the VM has a test that fails without it, and its row
  in `docs/INVARIANTS.md` in the same commit.
- A commit that changes an expected result names it.
- The hot paths are not touched; if a diff reaches the dispatch loop,
  a send or a primitive's entry, `just arc-check` and the disassembly.
- Every loaded word of an image is untrusted: the loader runs the
  check.

## Not in this module

Modules (stage 1). "A module that was given C". Any change to who may
compile into a kernel class. The list in the VM, unless part 1 shows it
is nearly free. A change to either compiler. The development
protocol's kinds of session.

## Deliverables

The code and tests, "As built" at the end of this file with what is
not met first, the record's raw files in the scratch directory, and a
hand-back map.

## Open questions, each answered by the main session as a starting position

Built as recommended; the hand-back says where one turned out wrong, and
each goes to the owner as built, to confirm or change.

1. **The mark, or the list as well?** The mark now; the list only if
   part 1 finds it small, and then as a question in the hand-back, not
   built.
2. **What makes a directory the kernel's for the image builder?** The
   first plain directory of `kajo build-image` (`kernel/` when none is
   given); no later plain directory and no `--with` directory. The
   draft said "any plain argument", but today plain and `--with`
   directories are one list (`Sources/kajo/main.swift`, `dirs +=
   with`) and a generated app's build gives its own `src/` as the second
   plain directory, so that reading would mark an app's classes. Who
   builds the image says which directory is the kernel, and that is the
   app's own build, a host. The other ways: an option that names the
   kernel (`--kernel <dir>`), which changes every generated project's
   script, an expected result; the package name `Kernel`, which any
   directory's `package.st` can claim. The hand-back says what the
   option would cost.
3. **May a development image be started so that a class defined in it
   can get the mark?** No. Rebuilding the image is rare and plain, and a
   switch would be one more thing an agent's session could reach.

## What could not be decided from reading

- Whether every image the tests build goes through a path that sets
  class formats in one place, so that the builder's mark needs one
  edit. `Image.swift` has three call sites that make methods.
- Which of the 47 test files that name a primitive make one in a class
  that would have no mark.
- Whether the golden checksums cover the class format words.
- Whether an image file needs a new version or the loader can tell an
  older image by its marks being all clear.
- How this meets calling C from apps as built (143, 145), which changed
  how a release image finds a C function.
- Whether the native tier reads a method's primitive number in a way
  the mark should be part of. Nothing read suggests it.

## As built (2026-12-25)

Parts 2 to 4, by a build agent, from 7bdb79de. Raw files are in
`~/kajo-scratch/rpc-study/stage0/build/`.

### Not met, and what is not shown

- The bar's "once by hand through the browser" was done on the browser's
  own code on a serving image, headless (`browser.txt`, a scratch test that
  is not committed): it accepted `Object>>identityHash` with its primitive,
  wrote the file and showed the refusal for a class without the mark. No
  window was clicked.
- `process.evaluate` cannot carry a primitive, so it has no refusal of the
  rule: its text goes into a block, where a pragma is a compile error
  (`testKeepsAFramesDoitWithoutAPrimitive`).
- Position 5, "costs nothing a measurement can see", is argued and not
  measured: the rule runs when a method is made, a class is planned or an
  image is loaded, and no hot path changed.
- The rule confines nothing yet, as the brief says: any code can compile
  into a kernel class, and an app's extension of one may have a primitive.

- `tsan-load` failed once, on the rule's commit (73fab140):
  `TypeCheckerTests.aTargetWithoutTheCheckerRefusesTheRequest`, no reply to
  `protocol.describe` in 60 s, the shape of decision 133 in the same test.
  The request's Process was running when the wait gave up. It passed in the
  run on the final code commit, which the lighter tests owed. That the
  module has no part in it is not shown.

### The rule

`primitiveProblem` (`Sources/KajoVM/ObjectModel/PrimitiveRule.swift`)
answers why a method of a class may not have a primitive, or nil. It reads
the mark of the class the methods are for: `Foo class` has the mark of
`Foo`. 0 and 173 are free of it. Who asks:

| Asker | Covers |
|---|---|
| `verifyHeapMethod` | the make (143) and so every compile, doit, request and Tonel load; install (97); redefine (146); the image loader |
| `Image.installKernelMethods`, planning | the image build, by file and line, before a method is made |
| `Image.check`, the kasm loader's planning | a method kasm adds to a class that was there before; a kasm program's own classes all have the mark |

The third was not in the brief. No command reaches it with a class that has
no mark; it is there so that no way to make a method in an image is without
the question.

One text for every asker: "a primitive (19) in a class that is not the
kernel's: write its file under kernel/ and build the image again". The brief
gave the advice to a class defined in the running image only; the VM cannot
tell that class from one of the app's build, and the advice holds for both.
Install answers as it did, without the reason. The image loader now names
the method (`method P class>>h (@188): ...`) for every refusal of the
verifier.

### The mark

Bit 23 of the class format (`ClassFormat.kernelBit`), set in three places:
the well-known definitions, the kasm loader, and `defineKernelClasses` for a
class the builder says is the kernel's. `KernelBuild.build(kernel:others:)`
says so by the list a file is in; `kajo build-image` gives its first plain
directory as the kernel, an empty one too, `kajo test` gives `kernel/`. The
form without the two lists is the tests': the kernel is the first file's
package directory. Define makes a class without the mark; redefine keeps it.

### Held after its class is gone

A class-side method with a primitive that is held after its kernel class was
removed and freed: its metaclass names no class, so there is no mark. The
rule lets it lie in an image when that metaclass is in no class table and
its method dictionary is nil. It is safe because nothing can run it: no
lookup finds it, 85 refuses a primitive, 97 refuses a class that is not in
the table. Without the exception the saved image does not load
(`no-exception.txt`). A kernel class removed and defined again has no mark.

`replaceMethodInStop` stays test-only and copies without verifying; its
comment says what a caller outside the tests would owe.

### Tests

| Path | Test |
|---|---|
| Compile, on both sides; 173; a kernel class edited live | kernel `LiveCompileTest>>testAPrimitiveIsTheKernelsOnly` |
| Compile in a class of the app's build; a doit; a Tonel file and an extension; a redefinition refused whole; a class defined again; a reshape keeps the mark | `KernelPrimitiveTests.everyWayToAMethodAsksTheRule` |
| `method.compile`, `class.define` and then a compile, `evaluate`; a kernel method edited by a request | `theProtocolsRequestsAskTheRule` |
| The image build | `theBuildRefusesAnAppsPrimitiveBeforeAnythingRuns`, `theHostSaysWhichFilesAreTheKernels`, `theCommandsFirstDirectoryIsTheKernels` |
| Install (97) | `PrimitiveRuleTests.installRefusesAPrimitiveInAClassWithoutTheMark` |
| The image loader, both sides | `theLoaderRefusesAPrimitiveInAClassWithoutTheMark` |
| kasm onto a class without the mark | `kasmGivesAClassWithoutTheMarkNoPrimitive` |
| The held method | `aHeldMethodOfAFreedKernelClassDoesNotStopAnImageFromLoading` |

The broken variant is `TestSwitches.anyClassMayCarryAPrimitive`. With it the
kernel's test, six of the probe's nine, the loader's and the install's
fail or load, as each asserts; the three others hold with the rule off too
and say so in their names. On the starting commit the kernel's test fails
with "LivePrimitiveSample took a primitive" (`before-kernel-test.txt`).

The refusals of the build use the small kernel of the tests, so the suite
compiles the whole kernel once.

The fuzzer's entry makes methods in a kasm class, which has the mark, so it
is as it was.

### Expected results that changed

- The image file's version, 7. An older image: "unsupported image version 6
  (an older image: this kajo reads version 7; build it again from its
  sources)".
- `ImageFileTests`: the bad version is the present one plus one; version 6
  joins the refused ones.
- Seven fuzz seeds. Against the seeds the starting commit's code writes they
  differ in the version byte and 29 to 31 mark bits, nothing else
  (`seed-diff-start-rewritten.txt`). Against the kept files they differ in
  more: those were written before the fused bytecodes.

No golden checksum, no generated project's fixture, no other fixture.

### The starting positions

1 wrong (part 1). 2, 4, 6, 7 and 8 right. 3 right for fixtures in source,
wrong for the kept seeds. 5 argued.

### The three questions, as built

1. The mark, not the list. The list would be 191 rows for 158 numbers and
   rows for 48 test files (part 1's count).
2. The first plain directory. A `--kernel` option would change the
   generated project's script and its fixture, an expected result, and every
   script that names a second directory.
3. No switch. It would need a host's flag, a field of the VM's
   configuration and a second path in define, which a session could reach.

### The gates

On 7f34b2cc, the final code commit: `just check` `failed=0`, 14 gates, 1832 s
(`check/`); `new-check` and the four fuzzers at 300 s each, `failed=0`
(`more/`); `tsan-load` `failed=0`, 7334 s, no sanitizer report
(`protocol/`). On 73fab140, which differs from it by one test file: `seeded`,
`model-check` and `soak` pass, `tsan-load` fails as said above
(`protocol-1/`). The new tests alone 20 times: 0 failed plain
(`twenty-plain.txt`), 0 failed under the sanitizer (`twenty-tsan.txt`). No warning from Swift in a
clean build; clang prints one about an unused argument, as before.
