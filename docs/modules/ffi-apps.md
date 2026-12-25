# Calling C, part 5: an app calls C

## Status

Briefed 2026-12-23 by the main session, after part 4e (decision 134), while
the owner was away. Part 1 is briefed and builds nothing of the product.
Parts 2 to 4 waited for the owner's answers to three questions asked on
2026-12-22; the owner answered on 2026-12-23, as recommended (the last
section). They are sketched here and each is briefed after part 1's
results. Part 1 is done (decision 135; "As measured" and "The main
session's check of part 1" at the end).

The order is the owner's: "then apps, then structures" (decisions 121 and
122). The goal is the owner's of 2026-12-07: "I would like for it to be
very easy to distribute modules binding native code as Kajo, not with a
C/Swift layer."

The facts this brief stands on were read at 8b251f72 by a read-only reader:
`~/kajo-scratch/ffi/apps/facts.md`, 166 facts, each with a file and line.
Numbers in "(fact N)" below point there.

## What it is

Today a Kajo program calls C in `kajo run`, in `kajo test` and in a serving
`kajo` started with `--foreign on`. No app does: no shell and no generated
app links libffi or the module that hands the VM its engine, and two gates
hold that on the binaries (`ffi=0 KajoForeign=0`, facts 82 and 83). This
part lets an app made with `kajo new` call C.

Four things are missing, and each is a part:

1. Nobody knows yet whether the pieces fit: C and assembly in the prebuilt
   frameworks, a generated project that links them, a table of C symbols
   written with no C compiler, a call on an iPhone. **Part 1 tries each in
   a scratch copy and commits only what it found.**
2. A Mac app's Debug build calls C (the engine reaches `KajoApp` as a value
   the host hands in, as the compiler does; fact 124).
3. A Release app calls C, held to what its build found in its image (ADR
   0017, decision 7).
4. The iPhone.

## What is known (check these before building on them)

- **The design's rule for an app** (the owner agreed to it on 2026-12-10,
  "Otherwise agreed"): an app calls "exactly the table its build made ...
  for Debug and Release apps alike" (fact 6). The build step reads the
  bindings out of the image and writes an object whose only content is a
  table of references to the C symbols; a missing function is a link error;
  the call accepts only entries of the table (facts 3 and 4).
- **Decision 101's probe of such a table**, made with clang: the reference
  survives dead stripping, a missing function is a link error that names
  it, and the request to link a library (`-lz`) can ride inside the object
  as an `LC_LINKER_OPTION` load command, on the Mac and for an iPhone link
  (facts 40 to 45). Not tried: the lowering's object writer writing it (an
  app's build phase runs no C compiler), `-framework`, and anything run on
  a device (fact 47). The probe's commands were not kept (fact 46).
- **The engine's path.** A host hands a `ForeignConfig` in
  `Headless.Options.foreign`; `kajo` is the only product that makes one
  (facts 48, 49, 51). `KajoAppRunner.start` builds its own options and has
  no way to be handed one; `ShellRuntime.init` does take options, and one
  test already calls C through it (facts 122, 123, 134).
- **The compiler's path into a generated Mac Debug app** is the worked
  example of handing an app something `KajoApp` does not depend on: a
  package product, two framework targets, `dist.sh`, the templates' flags,
  `KajoApplication.main(_:development:compiler:)`, and the checks (fact 97).
- **C is not built for an app today.** `CFFI` is a SwiftPM target with C
  and one assembly file, arm64 only, with made headers for Apple and Linux;
  the frameworks spec has no C target and its frameworks "hold Swift
  modules only" (`DEFINES_MODULE: NO`); nothing builds `CFFI` for iOS (facts
  78, 102 to 105). Decision 101 compiled libffi's sources for the iPhone
  and the simulator once with plain clang (fact 156).
- **A serving target calls no C unless it was asked** (ADR 0017, decision
  8), and a generated app's Debug build serves from its launch (fact 17).
- **A release image calls no C at all** today: `foreignUnavailable` answers
  "a release image calls no C" first (fact 55).
- **The library's name has no iOS form**: a build for iOS would take the
  `linux:` name and the `.so` form (facts 64, 65).
- **The kernel's own sources hold bindings**, some of which cannot resolve
  on purpose (`kajo_no_such_function`, the library `kajo-no-such-library`),
  and a generated app's image is built from the kernel whole (facts 76,
  77). A link-time table made from every binding in the image would fail
  to link on them.
- **Sizes**: libffi adds about 33 000 bytes to an executable; `CFFI`'s
  object is 53 798 bytes (fact 159). The Sample's Mac Debug binary is
  10 987 184 bytes and its Release binary 7 607 808 (fact 162).
- **A native module is already found in an app's own binary** through a
  used pointer in the section `__DATA_CONST,__kajo_native`, kept under
  `-dead_strip`, read with `getsectiondata` on the main executable (facts
  107 to 109). With Xcode's debug dylib on, force-loaded code lands outside
  the main executable (fact 112).
- **The main thread.** In an app the main worker turns on the process's
  main thread, a `<mainThread>` binding and `ProcessorScheduler onMainDo:`
  pass their checks there, and a C call on the main worker counts against
  its turn (facts 129 to 135).

## Starting positions (to be measured; say where one was wrong)

1. `CFFI` builds as a static framework from the frameworks spec for macOS,
   iOS and the simulator with 0 warnings, and `KajoForeign` beside it, with
   no change to libffi's sources.
2. A Swift framework that imports a C module can be a prebuilt binary
   target a generated project links, if the import is not part of its
   public interface.
3. The lowering's object writer can write an object whose only content is
   a used table of references to undefined C symbols. Whether it can write
   an `LC_LINKER_OPTION` is not known.
4. libffi's arm64 code, as the tree builds it, makes a plain call on an
   iPhone with no code made at run time (`ffi_call` needs none; closures
   are compiled and never used).
5. With the engine linked, a Mac Debug app grows by less than 150 000
   bytes.

## Parts

### Part 1: the trials (this brief; nothing of the product changes)

Everything is tried in scratch clones under `~/kajo-scratch/ffi/apps/`.
What is committed: `experiments/ffi-apps/` with `DESIGN.md` (this part's
plan and the rule's verdict words), `RESULTS.md`, the patches as diff
files and the scripts. No file under `Sources/`, `lower/`, `scripts/`,
`apps/`, `kernel/`, `Tests/` or `Package.swift` changes in the repository.

A rule written before the agent starts says what each trial's "works"
means: `~/kajo-scratch/ffi/apps/rule.txt`.

- **T1. C in the prebuilt frameworks.** In a scratch checkout, give
  `scripts/dist-frameworks.yml` and `scripts/dist.sh` what they need to
  build `CFFI` and `KajoForeign` for macOS, iOS and the simulator and put
  them in `Prebuilt/`. Read the compile lines and the warnings. Say which
  settings it took and what a client of `KajoForeign` must see of `CFFI`.
- **T2. A generated Mac app calls C.** With the smallest patch that hands
  the engine through (`KajoApplication.main` and `KajoAppRunner`, the
  templates' flags and `App.swift`), generate the Sample from the scratch
  checkout, build its Mac Debug and Release products with `xcodebuild`
  from clean, and launch the Debug app: a binding to a libz function and
  one to a libc function, compiled over the protocol, answer right, and
  `Foreign whyNot` says what it says. The trial may lift the serving
  refusal by a launch argument of its own; that is not a design. Say what
  the Release build does with the same bindings in its release image
  (today: refused).
- **T3. What it weighs.** The Debug and Release binaries' bytes with and
  without the engine; the `ffi=` and `KajoForeign=` counts of each
  product; the first frame's time with and without, three launches each.
- **T4. The table with no C compiler.** In a scratch copy of the lowering,
  write an object whose only content is a used table of references to
  named C symbols in a section of its own. Link it for the Mac and for
  iOS with `-dead_strip` beside a `main` that calls nothing: the
  references are kept, a missing function is a link error that names it.
  Try the link request for a library and for a framework inside the
  object; if the writer cannot write it, try the next cheapest way that
  runs no C compiler and changes no project file per binding, and say
  which.
- **T5. What a table would hold.** From the kernel image and the Sample's
  release image, list every binding (class, selector, C name, library) and
  mark the ones that cannot link. Say what the release image is built from
  and which bindings are the kernel's tests'. No rule is chosen here.
- **T6. The iPhone.** Build the scratch Sample's iOS Debug and Release
  products for a device and for the simulator with the engine linked (build
  only; read the binaries). Then, if `scripts/device.sh build` answers
  without a prompt, one launch on the attached iPhone that makes a C call
  (a libc function, the process itself as the library) and prints its
  answer; put the repository's own shell back afterwards and say so. A
  prompt is a stop for this trial, reported, never answered.

### Parts 2 to 4 (sketched; each briefed after part 1's results)

- **Part 2**: a generated app's Mac Debug build calls C. How a function is
  found there (by name, or by a table) is question 1; how a serving app
  says it may call C is question 2.
- **Part 3**: a Release app calls C through its build's table; what the
  table leaves out of the kernel's bindings; the release image's refusal
  becomes "not in this app's table".
- **Part 4**: the iPhone, if question 3 is answered so.

### Part 2: a generated app's Mac Debug build calls C (briefed 2026-12-24)

Kind of change (`docs/PROCESS.md`): a feature outside the core. If it
turns out to need a change under `Sources/KajoVM/` beyond a host-surface
line, stop and say so: that is another kind, with other gates.

What is wanted, from the owner's three answers and trial T2:

1. `kajo new` writes a project with one setting, `KAJO_FOREIGN`, `NO` by
   default (the trial's name; keep it unless it collides). With `NO` the
   app is what it is today: its binaries hold no libffi and no
   `KajoForeign`, and the two gates that read that (`ffi=0
   KajoForeign=0`) pass unchanged.
2. With `YES`, the Mac Debug build links the engine and hands it to
   `KajoApplication.main` as a value, as the compiler is handed. The
   setting is the developer's word that this app may call C: a Debug app
   built with it calls C while it serves its development session, with no
   launch argument. (The trial's `kajo-foreign=on` argument was the
   trial's, not a design.) Nothing a session's client sends can turn it
   on: the setting is in the project and decided at the build.
3. A function is found by name, as in `kajo run` (the owner's answer 1).
4. `Foreign whyNot` says the truth in each case, in words a developer can
   act on: the setting is off (and names the setting); a Release build
   (unchanged: "a release image calls no C", part 3's work); iOS (part 4's
   work).
5. The prebuilt frameworks carry what a generated app needs: `CFFI` and
   `KajoForeign` built for the Mac by the script that builds the others,
   with `internal import CFFI` in `Sources/KajoForeign/` (trial T1). The
   iOS and Release products do not change in what they hold; the gates
   that read their binaries say so.
6. The Sample and the Kajo app are not turned on. A second generated
   project in the gate is: `new-check` (or a gate beside it, if that keeps
   `new-check` under its time) builds a generated app with `KAJO_FOREIGN=YES`
   under a path with a space, launches its Debug build, defines a class
   with a binding over the protocol and reads `getpid` and one function of
   a named library, then reads `Foreign whyNot` in the `NO` build.

Tests and expected results:

 - The generated project is compared byte for byte
   (`Tests/KajoCompilerTests/Fixtures/app-project/`): it is an expected
   result, and it changes here. Say so in the commit, the hand-back's
   first lines and "As built", with the diff of the fixture explained
   line by line.
 - A size ceiling or a count that moves is the same: named, never
   quietly raised.
 - `docs/STATUS.md`'s cell "C from a generated app, macOS" moves in the
   same commit if the gate now runs it (you may edit `docs/STATUS.md`,
   `docs/INVARIANTS.md`, `docs/GATES.md` and `docs/STRUCTURE.md`; not
   `AGENTS.md`, `docs/PLAN.md`, `docs/OPEN.md`).
 - A rule that is new (the setting alone decides; a client cannot turn it
   on) gets its row in `docs/INVARIANTS.md` with the test that holds it.

Not in part 2: the Release table, the iPhone, the Sample calling C,
structures, callbacks, a package format, any change to how `kajo run` or
a serving `kajo` decides.

What it owes before the hand-back: `just check` on the final commit
(`failed=0`; by the files it will run `apps`, `new-check` and `linux`);
the new gate piece's output; the binaries' `nm` and `otool` lines for the
`NO` and the `YES` builds; warnings counted on each product (0, or
quoted); what the `YES` Debug app weighs against the `NO` one.

### Part 3, step 0: two things decision 134 left for the next change of the core (briefed 2026-12-24)

Part 3 changes the core's calling C (a release image looks a function up
in its app's table) and will add a test switch for that rule. Decision
134 said what comes first. Kind of change (`docs/PROCESS.md`): the core's
protocols. Two items, each in commits of its own, each handed back with
its own "not met".

**0a. A new test switch moves no field of `ForeignState`.**
`ForeignTestSwitches` sits inline in `ForeignState`; two new switches
moved the fields after it by 8 bytes, and 40 functions of `ForeignCall.o`
load them, the call's own closure among them (decision 134). Put the
switches behind a reference or last, so that the next switch moves
nothing.

 - A check that fails without it: a test that reads the offsets of the
   fields a call loads and fails when a switch is added before them (show
   it failing with a planted switch in a scratch copy), or a test that
   reads the source for the order. Its row goes into
   `docs/INVARIANTS.md`.
 - A call must not get dearer. Write the rule before the numbers, with a
   control (the same commit built twice): the tool and the rows decision
   134 and 128 used for a C call's cost, interpreted and under the hot
   JIT. `just arc-check` reads the same; read the disassembly of the
   call's path before and after and say what changed.
 - If "behind a reference" costs a load on the call's path, take "last".

**0b. A resumed image ends the request Processes it was saved with.**
A request Process that was running when the image was saved goes on in
the resumed image and may reply to a connection number the new host gave
to another client (decision 134, "read and not tested").

 - First the forcing test, failing before the fix: an image saved while a
   request Process is held, resumed, a new client given the same
   connection number; the old Process's reply must not reach it. The test
   makes the order it asserts.
 - The fix belongs where the image resumes its development protocol; say
   where, and what it does with a request that was half done (its client
   is gone: nothing is owed to it). A release image serves nothing and is
   not changed.
 - While there: decisions 102, 114 and 136 each met no reply to
   `session.open` on a resumed target with a stop standing, and 136 left
   a lead (the resumed image's `DevProtocol start` makes a new Mutex, and
   the first `critical:` on it waited, at `DevProtocol class>>take:`).
   Say whether 0b's fault is that fault. If it is, the forcing test shows
   it; if it is not, say what you read and leave it.
 - `kernel/` changes here: the kernel's checksums in `scripts/golden.sh`
   and beside it may be expected results that move. Name each.

What it owes before the hand-back: `just check` on the final commit
(`failed=0`), then `just check --only tsan-load,seeded,model-check,soak`
(`failed=0`); the rule's reading for 0a; each new test alone 20 times,
plain and under the sanitizer; the failing runs kept.

### Part 3: a Release app calls C through its build's table (briefed 2026-12-25)

Kind of change (`docs/PROCESS.md`): a change of the core (the refusal a
release image gives, and what a release image may resolve), with a part in
the lowering (`lower/`: the object writer writes the table) and a part
outside the core (the generated project, its build phase, `KajoApp`, the
gates). It changes no concurrent protocol: resolving a binding is one
worker's slow path under the lock it has today. If it turns out to change
one (the order of a stop and a resolve, a new lock), stop and say so: that
starts in a model.

What is known is in "What is known", trials T4 and T5 ("As measured"), "As
built, part 2" and decisions 135, 140 and 141. Check each before building
on it.

#### What is wanted

1. **The setting.** With `KAJO_FOREIGN: YES` a generated app's Mac Release
   build calls C. With `NO` it is what it is today: no libffi, no
   `KajoForeign`, no table (`ffi=0 KajoForeign=0` and no section). The
   Debug build does not change: it finds a function by name (the owner's
   answer 1). The iOS products do not change in what they hold (part 4).
2. **The table is made by the build, from the image.** The Release build
   step lists the bindings of the release image it has just built (the
   methods with primitive 173, read as `kajo aot` reads an image; trial
   T5's patch is the start), leaves out the bindings of test classes
   (below), and writes one object through the lowering's own object
   writer: a pointer for each function in a section of its own, marked
   used, and beside it what the app needs to find an entry by the
   binding's library and function. No C compiler runs in an app's build
   phase. The link requests for the libraries and frameworks the
   bindings name ride inside the object (T4's load command), so no
   project file changes with a binding.
3. **The owner's answer of 2026-12-24** ("Leave them out"): the table
   takes no binding of a test class. Calling such a binding in a Release
   app is the ordinary error of a binding that cannot be resolved, and
   `Foreign whyNot:` says it is not in this app's table. A binding
   outside test classes whose function does not exist fails the build,
   and the build's output names the function and the class and selector
   that bind it (the linker names the symbol; the step knows whose it
   is).
4. **What a test class is** must be a rule the build can check, and a
   test holds it. Starting position: a class is a test class when it
   inherits from `TestCase` or its source file lies in a directory named
   `Tests` of its package (`kernel/Tests/`; in a project, wherever `kajo
   new` puts tests, or `src/Tests/` if it puts them nowhere). A release
   image holds no sources, so the step that writes the table has to
   learn this from the build of the image, not from the image: say how.
   The test compares the kernel's own bindings sorted by the rule with a
   written list (today 13 bindings: 4 of `LibC` kept, 9 left out). That
   list is an expected result from then on.
5. **The VM, in a release image, resolves a binding through the table
   and through nothing else.** It opens no library by name and looks up
   no symbol by name (`NativeLoading.librarySymbol` is not reached in a
   release image). The host finds the table in the app's own binary, as
   it finds the native module, and hands the VM names and addresses in
   `ForeignConfig`; no oop crosses, and the VM reads no section itself.
   `ForeignConfig.libraries` already lets a host provide a library by
   name: use it or say why another field is needed.
   - A release image whose host handed no table keeps a refusal a
     developer can act on (the setting is off, and its name).
   - A binding not in the table: the refusal names the function and says
     "not in this app's table".
   - This is the rule the part is for: **a Release app calls exactly the
     functions its build bound, and nothing a running program makes can
     add one.** It gets its row in `docs/INVARIANTS.md` and a test that
     fails without it: a broken variant behind a test switch in which a
     release image falls back to the lookup by name, and a test that
     makes a binding at run time for a function that is in the process
     and not in the table. A new test switch goes last (FFI-31).
6. **Two bindings, one function name, two libraries.** A link binds a
   symbol once. Starting position: the step refuses such a pair and
   names both. Say what was found.
7. **A library that does not exist.** T4 and T1 found that a link request
   for a missing library is ignored when no symbol is missing. Say what
   a developer sees for a binding outside test classes whose library is
   wrong and whose function exists elsewhere, and whether the step can
   refuse it. Do not hide it.
8. **`KajoApp`'s stand-in engine** (decision 140) was there so the VM
   could say "the setting is off" with no change in the core. The core
   changes here: the VM takes a host's refusal without an engine, the
   stand-in leaves, and the comment in
   `Sources/KajoVM/Foreign/ForeignEngine.swift` that says every app hands
   nothing is made true. If removing it costs more than it saves, say so
   and leave it.
9. **The gate.** `new-check` builds the second generated project (the
   `YES` one, under a path with a space) in Release too and launches it:
   the app's own source holds a class with bindings (a function of the
   process, one of a named library through the link request) and a test
   class with a binding; the launch prints what each answered. A Release
   app serves nothing, so the gate reads the app's own lines, not a
   session. The `NO` Release app is read as today. Keep `new-check`
   under its time or put the piece beside it, as part 2 did.
10. **The hung test says where it stands** (decision 142, a test-only
    item, first): `ForeignAwayTests.twoProcessesMeetInC` prints a line
    before each entry into the VM it makes (the shell, `FT pipeOpen`, the
    coordinator's spawn) so a second hang names its wait. No bound is
    changed and nothing is retried. If it hangs in one of your gates,
    keep its output as `~/kajo-scratch/soak-wrong-answer/hang/` did, end
    your own test process, and say it in the hand-back's first lines.

#### Expected results that change here

Named in the commit, in the hand-back's first lines and in "As built",
each with its diff explained:

 - the generated project's fixture
   (`Tests/KajoCompilerTests/Fixtures/app-project/`): the build phase and
   whatever of `project.yml` moves;
 - the list of the kernel's bindings by the test-class rule (new);
 - any size ceiling or symbol count a gate reads (`ffi=`, `KajoForeign=`
   for the `YES` Release product).

No golden checksum should move: the image's format does not change. If one
does, stop and say so.

#### Not in part 3

The iPhone and the library pragma's iOS form (part 4); structures;
callbacks; whether a release image should hold the kernel's tests at all;
the Sample or the Kajo app calling C; anything about who may make a
method with a primitive number (a later step: primitive 173 stays open
to every class here, and the table is tied to no mark on a class).

#### What it owes before the hand-back

 - `just check` on the final commit, `failed=0`; the dry run's list of
   gates quoted. If the dry run names the protocol gates for the core's
   files, they are owed too (`just check --only ...`, commas).
 - `just arc-check` and the disassembly read if a line of the call's hot
   path moved (resolving is not it; say which lines moved).
 - The broken variant's failing run, kept. The failing-first runs of the
   new tests, kept.
 - `nm`, `otool -l` (the section, the link requests) and the bytes of the
   `YES` and the `NO` Release products; the control (the table without
   its used mark is gone under `-dead_strip`).
 - Warnings counted on a clean build and on each product: 0, or quoted.
 - One quoted run of each refusal's words.
 - `docs/STATUS.md`, `docs/INVARIANTS.md`, `docs/GATES.md`,
   `docs/STRUCTURE.md` in the commits that move them; not `AGENTS.md`,
   `docs/PLAN.md`, `docs/OPEN.md`.

### Part 4: the iPhone (briefed 2026-12-25)

Kind of change (`docs/PROCESS.md`): outside the core for the most part
(the generated project, `KajoApp`'s iOS branch, the prebuilt frameworks,
the gates), with one function of the core: which file name a library
pragma gives on which system (`foreignLibraryFile`,
`Sources/KajoVM/Foreign/ForeignCall.swift`). It changes no concurrent
protocol. If it turns out to change one, stop and say so.

What is known: trial T6 ("As measured": the builds work and a signed
Debug app made C calls on the iPhone 13 Pro, the documented zlib binding
asked for the Linux name), trial T4 (the table's object links for iOS),
"As built, part 2" and "As built, part 3", decisions 135, 140 and 143.
Check each before building on it.

#### What is wanted

1. **The setting covers the iOS products.** With `KAJO_FOREIGN: YES` a
   generated project's iOS builds, for a device and for the simulator,
   call C as its Mac builds do: Debug finds a function by name, Release
   calls the functions of its build's table and no other (FFI-32 and
   FFI-33 hold as they are). With `NO` every product is what it is
   today (`ffi=0 KajoForeign=0 table=0`). A project with no Mac target
   too. The Mac products do not change.
2. **A library's name on an Apple system.** Today the choice is
   `#if os(macOS)`, and every other system reads the pragma as Linux
   does: a bare name becomes `lib<name>.so` and `<library: 'z' macOS:
   ... linux: ...>` gives the iPhone the Linux name. Starting position:
   every Apple system (iOS, its simulator) takes what macOS takes, the
   `macOS:` name and `lib<name>.dylib`. No new keyword is added to the
   pragma: whether it gets an `iOS:` form of its own is the owner's, and
   goes into the hand-back as a question with what each answer costs.
   - `kajo foreign-table` runs on the Mac for an iOS target: the name it
     writes is the target's, not the host's. A test holds that the name
     the builder writes for a target is the name the VM asks for on that
     system (one function that takes the system as a value, or say what
     was done instead).
3. **Debug, on the device and in the simulator.** Say what looking a
   library up by its file name does there (the system's libraries are
   in the shared cache and not in the file system), for a bare name, for
   the `macOS:` name and for a path. The kernel's documented zlib
   binding answers on the iPhone with no path.
4. **Release, on the device and in the simulator.** The table's object
   is written for the iOS target and for the simulator's, with its link
   requests; a library that is not where the linker looks is refused as
   on the Mac, looking in the SDK the build names (its libraries are
   `.tbd` files). The host finds the table in its own binary
   (`ForeignLinkTable.linkedInMainImage`): say in which image of an iOS
   app the section lies (T6 found a Debug app's code in
   `Sample.debug.dylib`; a Release app's is the question here) and that
   the look finds it.
5. **The frameworks.** T1 built `KajoForeign` and libffi for iOS and the
   simulator. Say what the checkout's prebuilt products hold for them
   today, what was added, and what each weighs in the iOS Release app.
6. **The words.** The iOS refusal with the setting off names the
   setting as the Mac's does; "an iOS app calls no C yet" goes.
7. **The gate.** `new-check` reads the `YES` project's iOS products as
   it reads the Mac's (`ffi=`, `KajoForeign=`, `table=`, Debug and
   Release, device and simulator; the `NO` build of each reads zeros).
   It launches nothing on iOS. Keep `new-check` under its time or put
   the piece beside it.
8. **The devices.** One launch each of the `YES` project's Debug and
   Release app on the iPhone 13 Pro, and on the iPad if it is attached,
   through `scripts/device.sh` (its `PROJECT`, `SCHEME`, `CONFIG`,
   `PRODUCT` and `BUNDLE`): the app's own source holds bindings (a
   function of the process, one of a named library) and a test class
   with a binding, and the launch prints what each answered, as the
   Mac's does in `new-check`. Only the Sample's bundle identifier is
   used; no new identifier is made. Afterwards the plain Sample is
   installed again, as T6 did. Say whether this run should be a piece
   of the weekly run's device part, and build that piece if it is
   small; it is in no fast gate.
9. **Small things part 3 left**: the comment of `Foreign
   class>>isAvailable` in the kernel says "on a development image". Fix
   it if no expected result moves by it; if one does, name it and leave
   the comment.

#### The devices' rules, here

`docs/PROCESS.md` and `docs/lessons/devices.md` bind. In short: a device
is driven only through the repository's scripts (`xcrun devicectl list
devices` to look), never while a gate or a measurement runs on the mini,
and never by a script of your own that calls `devicectl` or
`xcodebuild` for a device. Signing is the automatic development signing
the scripts use. A prompt of the keychain, of Xcode's accounts or of the
device (trust, a passcode, developer mode) is not answered: keep what
was shown, stop the device work, finish the rest and say it in the
hand-back's first lines. A device that is locked, absent or not ready
is said the same way. Item 8 is then not met and the part is handed
back without it.

#### Expected results that change here

 - the generated project's fixture
   (`Tests/KajoCompilerTests/Fixtures/app-project/`): `project.yml`,
   `Sources/App.swift`, the scripts, the README, as far as they move;
 - the counts `new-check` reads for the iOS products of the `YES`
   project (`ffi=`, `KajoForeign=`, `table=`), and any count of the
   prebuilt products a gate reads;
 - the text test of the iOS refusal;
 - FFI-29's words in `docs/INVARIANTS.md` (no shell and no app holds the
   engine but the builds of a project whose setting is `YES`);
 - a golden checksum only by item 9, and then it is named first.

The list of the kernel's bindings by the test-class rule does not
change. The image's format does not change.

#### Not in part 4

Structures; callbacks; the Sample, the shells or the Kajo app calling C;
`<mainThread>` beyond what holds today; the App Store's view of libffi
(nothing is submitted; say what is known and what is not); an `iOS:`
form of the library pragma; who may make a method with a primitive
number (`docs/modules/kernel-primitives.md`, which ties nothing to the
table).

#### What it owes before the hand-back

 - `just check` on the final commit, `failed=0`; the dry run's list of
   gates and its `EXPECTED RESULTS CHANGED:` lines quoted. Gates the dry
   run names beyond the fast tier's for the files changed are owed too.
 - The failing-first runs of the new tests, kept.
 - `nm` and `otool -l` of the iOS `YES` and `NO` Release products (the
   section, the link requests), and their bytes.
 - The device launches' lines, kept, with the device and the
   configuration of each; or what stopped them.
 - Warnings counted on a clean build and on each product: 0, or quoted.
 - `docs/STATUS.md`, `docs/INVARIANTS.md`, `docs/GATES.md`,
   `docs/STRUCTURE.md` in the commits that move them; not `AGENTS.md`,
   `docs/PLAN.md`, `docs/OPEN.md`.

## Tests

Part 1 adds no test to the repository. Each trial's evidence is a file
under `~/kajo-scratch/ffi/apps/part1/` that the hand-back names: the build
logs with their warning counts, the binaries' `nm` and `otool` lines, the
launch's lines, the link errors as printed.

## The bar

- `git diff --stat` of the part touches `experiments/ffi-apps/` and this
  file's "As measured" only.
- Each of T1 to T6 has a verdict in the rule's words and a file that
  shows it, or says what stopped it.
- Every scratch build that the hand-back counts read 0 errors and 0
  warnings, or the warnings are quoted.
- Each starting position is said right or wrong.
- The devices hold the repository's own shell at the end, or the hand-back
  says what they hold.
- No tier is owed (the tier tool's dry run says so); nothing of Kajo's
  gates is run but what a trial needs.

## Rules of the house that bind here

- A pin is what the build system can resolve: try the shape in Debug and
  in Release before a generator would write it.
- Where a build system puts code decides who finds it (the debug dylib).
- A check of one way to load says nothing of the other.
- What must survive the linker is marked in the object and shown with a
  control (the same object without the mark).
- A library's spelling of a triple is not the build system's.
- A gate that waits on a prompt is a blocked gate: report it.
- A trial uses the path the product really has (a checkout under a path
  with a space).
- A hand-back quotes one run of every switch it adds; a count is counted
  again from its file.
- Work files live in `~/kajo-scratch/ffi/apps/`; a record of the
  environment holds `PATH` and versions, never `env`; no token is printed
  into a kept file.

## Not in this module

Structures, callbacks, bindings generated from headers, packages,
Objective-C, the AppKit and UIKit wrappers on C bindings, Linux apps, a
library loaded into an App Store app at run time.

## Deliverables

`experiments/ffi-apps/DESIGN.md` and `RESULTS.md` (what is not met first),
the patches and scripts, an "As measured" section at the end of this file,
and a hand-back that maps the scratch files.

## The owner's three answers (2026-12-23)

The owner on 2026-12-23, after the three questions below: "I updated the
app and all the devices as well. Agree to your recommendations". So:

1. A Debug app may look any C function up by name; only the Release build
   is held to the table its build made. This changes the design's decision
   4 ("Debug and Release apps alike"), by the owner's word.
2. A Debug app says it may call C by a setting in its project, off by
   default; with it off the app links no libffi.
3. Mac apps first; the iPhone is a part of its own.

## The questions as asked

1. **May a Debug app look any C function up by name**, as `kajo run` does,
   with only the Release build held to the table its build made? The
   design the owner agreed to says "Debug and Release apps alike" call
   only the table. The reason to change it: in a Debug app bindings are
   written and compiled while the app runs, and a table fixed at build
   time cannot hold a function for a binding written after the build.
   Recommended: yes.
2. **How does a Debug app say it may call C?** It serves a development
   session from its launch, and ADR 0017 lets a serving target call C only
   when it was asked to, because a client of the session could otherwise
   reach any file through C. Recommended: a setting in the app's project,
   off by default; with it off the app links no libffi.
3. **Mac apps first, the iPhone as a part of its own?** No C of the
   package has been built for iOS by the product's build and no C call has
   been made on a device. Recommended: yes.

## As measured (part 1, 2026-12-23)

The six trials, by a build agent, on 6e302d2b; nothing of the product
changed. `experiments/ffi-apps/RESULTS.md` has each trial's numbers, the
patches and the scripts; the raw files are under
`~/kajo-scratch/ffi/apps/part1/`.

Not met, or met with something:

- T1's first attempt reads NO. The frameworks built with 0 warnings for
  macOS, iOS and the simulator, and no client could import `KajoForeign`:
  its interface names `CFFI`. With `internal import CFFI`, one line of
  `Sources/KajoForeign/Engine.swift`, the second attempt reads WORKS-WITH.
- The lowering's object writer writes the table and cannot write a link
  request; the trial puts the load command into the written bytes (43
  lines, WORKS-WITH for a library and for a framework).
- A link does not check the library a binding names: a request for a
  library that does not exist is ignored when no symbol is missing.
- On the iPhone `<library: 'z' macOS: ... linux: ...>` asks for the Linux
  name and fails; the function by its library's path answers.
- The VM's look into a table, a Release app linked with one and the App
  Store's view of libffi were not tried.

| trial | verdict |
|---|---|
| T1, C in the prebuilt frameworks | NO, then WORKS-WITH the internal import |
| T2, a generated Mac Debug app calls C | WORKS; the Release app's release image refuses, as today |
| T3, what it weighs | 53 712 bytes in Mac Debug, 70 176 in Mac Release; no difference in the first frame over three launches an arm |
| T4, the table with no C compiler | WORKS on the Mac and iOS; the link request WORKS-WITH the edited object |
| T5, what a table would hold | 13 bindings, 11 functions; 9 in the kernel's test classes; 2 cannot link, both on purpose; the generated Sample has none |
| T6, the iPhone | the builds WORK; the call WORKS (`labs(-42)` is 42, `getpid` the app's pid) |

The starting positions: 1 and 2 right with the internal import; 3 right for
the table, wrong for the request; 4 right; 5 right.

## The main session's check of part 1

2026-12-23, under `~/kajo-scratch/ffi/apps/verify/rule.txt`, written before
the agent started. The record is
`docs/decisions/135-calling-c-part-5-part-1.md`.

What is not as it should be, first:

- The main session began this check on a "completed" notice. The agent had
  only ended its turn while its gates ran, and it was continued when they
  ended. It removed builds while the main session launched its app beside
  it. Nothing collided.
- The agent could not run the Linux gate: the main session's prompt named
  the tier and forbade Docker. The main session ran the Swift tier's four
  Linux pieces on 9eeff164: `build golden kernel-test stop`, each rc 0.
- Nothing on the phone was checked by the main session. The devices are
  listed "available (paired)"; what is installed is the agent's word and
  its two kept listings.
- The agent's builds were read, not repeated.

What was checked:

- The diff 6e302d2b..9eeff164 touches `experiments/ffi-apps/` and this file
  and nothing else. The tree was clean and nothing was pushed.
- Each verdict against its file: the frameworks' logs (0 lines with
  `warning:`, `BUILD SUCCEEDED`, libffi's sources and the engine's among
  the C compiles for each platform), the symbol counts, the client's error
  as printed, the launches' lines, the link errors as printed.
- T3's and T5's counts counted again from their files: 53 712 and 70 176
  bytes; 13 bindings, 11 functions, 3 libraries, 9 in the kernel's test
  classes, 2 that cannot link.
- The table, linked again by the main session for the Mac with a `main` of
  its own under `-dead_strip` (`verify/out/v4.txt`): the section is 16
  bytes with `libz/_crc32` and `libSystem/_getpid` bound; the control
  without the used mark has no section; the missing function fails the
  link by name; the two request objects link with nothing on the line.
- The app, launched twice more by the main session with bindings of its
  own (`verify/out/v3-on.txt`, `v3-none.txt`): `getpid` is the launch's
  pid, `abs: -7` is 7, `crc32` of 'hello' is 907060870, and a declared
  length of 6 for 5 bytes is refused before C is called. With the engine
  not handed every call is the host's refusal.
- The four patches apply to 6e302d2b, T2's after T1's, and all together
  (`verify/out/v8.txt`).
- The gates: `failed=0` in 8755 s, 0 issues, 0 sanitizer reports, no THIN
  or PAST margin. Nothing of the agent's runs, no simulator is booted, and
  the kept files hold no token and no output of `env`.

Next: the owner's answer of 2026-12-23 ("Yeah, update Swift after") puts a
small module that moves the repository to Swift 6.4.4 first; then part 2
is briefed from these results.

## As built, part 2 (2026-12-24)

A generated app's Mac Debug build calls C when its project says so. The raw
files are under `~/kajo-scratch/ffi/apps/part2/`; the numbers below are from
`newcheck1/` and `newcheck1.txt` there.

What is not met, or not as one might expect:

- **The generated project's fixture changed** (an expected result): three
  files, below.
- The VM says a host's own refusal only for a host that handed it an engine
  (`foreignUnavailable`). To say "the setting is off" without a change in the
  VM's core, `KajoApp` hands a stand-in engine that prepares and calls
  nothing, with the refusal. The VM asks a refused engine nothing and makes
  no spare worker for it.
- `Sources/KajoVM/Foreign/ForeignEngine.swift` still says in a comment that
  every app hands nothing. A core file was not touched for a comment.
- The iOS words of `Foreign whyNot` are tested as text. No iOS app was
  launched.
- A project made by an earlier `kajo new` has no such setting: its build
  hands nothing over, and over a new checkout its `Foreign whyNot` names a
  setting its `project.yml` lacks. The remedy is a new project, or the
  lines of the fixture's diff.

### What a developer does

1. In `project.yml`, `KAJO_FOREIGN: NO` becomes `KAJO_FOREIGN: YES`.
2. `xcodegen generate` in the project's folder. (Or, for one build and with
   neither step: `KAJO_FOREIGN=YES` on the `xcodebuild` line.)
3. Build and run the Mac target's Debug configuration.
4. Write a class with a class-side `library` method and a method for each C
   function (`docs/modules/ffi-call.md`), in `src/` or in the running app.
   A function is found by name, as in `kajo run`.

With `YES`, whoever holds the app's pairing token can call any C function
as the user who runs the app. The project's README and the comment above
the setting say so.

### What `Foreign whyNot` says

| The app | The answer |
|---|---|
| Mac Debug, `YES` | nil |
| Mac Debug, `NO` | this app was built with KAJO_FOREIGN off; to let it call C set KAJO_FOREIGN: YES in project.yml, run xcodegen generate and build Debug again |
| Release, either | a release image calls no C |
| iOS Debug, either | an iOS app calls no C yet; the Debug build of the project's Mac app can (KAJO_FOREIGN in project.yml) |

Every binding that is sent raises a `ForeignError` with the same words. The
shells say what they said.

### How it is made

- **The setting** is read by the Mac target's Debug configuration alone: it
  picks the two frameworks for the link line and a compilation condition,
  under which `Sources/App.swift` hands `KajoForeign.engine` to
  `KajoApplication.main(_:development:compiler:foreign:)`. Any value but
  `YES` is off.
- **The frameworks**: `CFFI` and `KajoForeign` for macOS arm64 alone, in
  the scheme that builds the compiler's two (`scripts/dist-frameworks.yml`,
  `dist.sh`), 0 warnings. `KajoForeign` imports `CFFI` internally. `dist.sh`
  stops when the C is not `-O2` (Xcode's own default is `-Os`; SwiftPM
  builds `kajo`'s with `-O2`) or when the engine's interface names `CFFI`.
- **Nothing but the build turns it on**: `KajoAppRunner` reads no argument
  and no environment variable for it (INVARIANTS, FFI-30). With a variant
  that reads the trial's argument, `onlyTheBuildTurnsCallingCOn` fails
  (`variant.txt`).

### The fixture's diff, line by line

- `project.yml`: the setting with its comment (4 lines); in the Mac target's
  Debug configuration a comment (2), the frameworks, the condition's name
  and the line that sets it (3), and the frameworks' variable at the end of
  the link line (1 changed); the `KajoForeign` product with `link: false` (3).
- `Sources/App.swift`: the import under the condition (3), the call that
  hands the engine (2, with the old call's `#if` now an `#elseif`), the
  header's comment (1 line became 2).
- `README.md`: one item (6 lines).

An iOS-only project has none of these lines.

### What the products hold

The second project of `new-check`, one project built with `YES` and again
with `KAJO_FOREIGN=NO` on the line:

| Mac Debug | `YES` | `NO` |
|---|---|---|
| `nm`: `_ffi_call`, `_ffi_prep_cif`, `_kajo_ffi_prepare`, `_release`, `_call`, `_call_errno` | all six | none |
| the gate's counts | `ffi=5 KajoForeign=22` | `ffi=0 KajoForeign=0` |
| bytes | 11 064 144 | 10 994 080 |

`YES` weighs 70 064 bytes more; the trial read 53 712 with the C at `-Os`,
and a segment grows by whole pages of 16 384. `otool -L` is the same for
both: no dynamic library is added. With `YES`, the Release, iOS Debug and
iOS Release products read `ffi=0 KajoForeign=0`. Every product built with 0
errors and 0 compiler warnings; a log that links holds Xcode's own line
"Metadata extraction skipped, no AppIntents.framework dependency found",
which the gate does not count.

### The gate

`new-check` launches the first project's Mac Debug app (`NO`) and asks it,
over its protocol, `Foreign whyNot`, `getpid` and `crc32` of zlib through
two classes defined and compiled there: three refusals that name the
setting. The second project lies, with its checkout, under paths with a
space; its setting is changed in `project.yml` as a developer changes it.
It answers nil, the app's own pid and 891568578. The second project takes
90 s. Since the two modules are in an app now, a change of `Sources/CFFI/`
or `Sources/KajoForeign/` owes `new-check` in the fast gate.

## As built, part 3, step 0 (2026-12-24)

Two items from e5a0efdd: 0a in a63f3104, 0b in dfdf3359. The raw files are
under `~/kajo-scratch/ffi/apps/part3-step0/`. No expected result changed: no
kernel checksum moved.

What is not met, or not as one might expect:

- **The protocol gates read `failed=2`** (`check-protocol/gates.log`),
  where the brief asks for 0.
  - `soak`: one wrong answer in the random programs,
    `exhaustedReserveOffload`, interpreted, seed 489 of 1000:
    `doesNotUnderstand #+` in `root` at pc 517, and nil where the model says
    92194. The program calls no C and serves nothing. Counted under a rule
    written first (`thin/rule.txt`): the configuration alone, 1000 seeds a
    run, 0 of 60 runs on this step's code and 0 of 60 on the start; the whole
    soak 0 of 6 and 0 of 6. So it was seen once, on this step's code, and not
    reproduced on either side. It is a wrong answer of the VM or of the
    test's model, its cause is not known, and the soak is not called passed.
  - `seeded`: its tests did not run. The gate calls `script`, which refuses a
    standard input that is a socket, as a background shell's is. With
    `< /dev/null` it reads `rc=0` (`check-seeded/gates.log`).
- **0b is not the fault behind the missing reply to `session.open`**
  (decisions 102, 114, 136). That fault stays open; what was read is below.
- 0b changed two primitives of the host surface beside the kernel. The
  kernel alone cannot close the time between the resume and the moment the
  resume list is told: only the host knows that nothing is registered yet.
- An image of this kernel needs this VM: an older VM refuses primitive 160's
  argument and serves nothing. An older image in this VM serves as before,
  without 0b's rule.
- 0a's rows on the head are 0.1 to 1.6 percent slower than the start's in
  all twelve time rows, at equal instructions and inside the rule's bound of
  3 percent. The main loop lies at 56 mod 64 against 28. The rule did not ask
  for a second layout and none was run.

### 0a: a new test switch moves nothing

`switches` is the last stored field of `ForeignState`, and of
`ForeignConfig`, whose fields after it a new switch moved as well. A new
switch goes after `awaySeam`, the last one: a call reads the ones before it
where they lie. Not chosen: a reference. It needs a load, or a load and a
retain, at each of the reads on the call's path, and "last" costs nothing.

`ForeignStateLayoutTests` (FFI-31) reads the order in the source, on every
system; the offsets in the running class, on the Mac; and the places of the
19 switches a call reads. On the order before a63f3104 it fails
(`0a/test-first.txt`; that run also shows places not filled in yet). In a
scratch copy a switch put in the middle fails it (14 places), a field after
the switches fails it, and a switch put last passes (`0a/plants.txt`).

The rule was written before any number (`0a/rule.txt`); decision 134's
programs and scripts, seven rounds, the start built in two places as the
control. Every clause reads yes.

| instructions a call | start | start again | head |
|---|--:|--:|--:|
| `labs`, interpreted | 1104.39 | 1104.40 | 1104.40 |
| a buffer, interpreted | 1882.45 | 1882.46 | 1882.46 |
| a span, interpreted | 2155.47 | 2155.48 | 2155.47 |
| `labs`, hot | 1145.81 | 1145.78 | 1146.08 |
| a buffer, hot | 1836.47 | 1836.55 | 1836.28 |
| a span, hot | 2108.01 | 2108.06 | 2108.69 |

Five of the 21 launches of the hot `labs` row at eight callers entered no
compiled code and do not count; without them the row reads 21 670 and 21 814
µs, inside the bound.

The disassembly (16 objects and `ForeignEngine`, 3774 functions;
`0a/classify-*.txt`):

- Start against head: `interpret` is the same. On the call's path every
  difference is an offset, and each function has as many instructions as
  before. The state's and the config's initializers and deinitializers
  store and release in another order. `foreignBinding`, which resolves a
  binding and is not on the call's path, has other registers; it differs
  between two builds of the start as well when one holds a planted switch.
- Head against head with one switch planted last: in `ForeignCall.o` only the
  state's making and size and a default argument that makes the switches
  differ.
- The control, the start with the same plant: `foreignArgument` and
  `foreignSpanArgument` load `checking` one byte further on.
- `just arc-check` prints the same for both but for the loop's address.

### 0b: a resumed image ends its request Processes

**The rule.** The Semaphore registered with the host names the serving. A
request carries the one it came under. Primitive 161 takes it as a second
argument with a reply, and the host sends the line on only while it is the
registered one; primitive 160 gives a request to the protocol Process of the
registered one alone. A saved image's Semaphore is registered with nobody.

**Where the image resumes its protocol**
(`DevProtocol class>>resumeAfterSnapshot`, told by the resume list):

1. The old protocol Process ends. It may stand inside a request.
2. The sessions and the pending requests are let go.
3. A new Semaphore is registered, with a protocol Process of its own.
4. The old request Processes are terminated one after another, each within
   `Process unwindBudgetMs`. The new host is served meanwhile.

**A request that was half done** unwinds: its `ensure:` blocks run, and it
answers nobody. One that had not run yet runs nothing. One that ends before
the list is told ends by itself, and its reply is refused. The request that
saved the image goes on, because it tells the list. A request stopped for the
debugger was answered when it stopped and keeps its stop. What a request had
changed before the save stays changed.

**Two things beside it.** A host's `start` can run before the list is told
in an image that was saved while it did not serve; the hook then dropped the
new host's sessions. It leaves such a serving alone now. And a reply is taken
only once its result is written, so a request that ends while it writes is
answered with an error, where it was not answered at all.

A release image has no protocol Process, so the hook returns at once, and
primitives 159 to 161 fail there as before.

**The tests** (`ResumedRequestTests`, DEV-13 and DEV-14): four of the six
that can run on a63f3104 fail there (`0b/failing-before.txt`): the new client
is sent the old reply; the held Process waits on for ever; the protocol
Process answers the request it was taking; the hook drops this host's
session. The other two hold what must stay. The seventh is the broken
variant, `ShellBridge.anyRegistrationPasses`: the old reply arrives.

**The models.** None speaks of what changed. `docs/models/save-hold.md`
models the scheduler up to the save ("What it models", its table of steps)
and names no resume, Semaphore, request or connection;
`docs/models/run-slots.md` names none either. No wait, wake, lock order or
atomic of a protocol is new: the registration is read under the inbox's own
lock.

### The missing reply to `session.open`: not this fault

- Decision 102's test saves no image.
- In 114's and 136's test nothing serves when the image is saved, so it holds
  no request Process. 136's kept line says `requests=0` and names two live
  Processes: the stopped one and the new protocol Process, on the Mutex in
  `take:`.
- 102 and 114 are older than the protocol's place on the resume list (134),
  so the hook did not cause them.
- Since 134 the hook could run beside a `start` of the new host and take the
  same Mutex. That is a second user of the Mutex in 136's test, which its
  reading did not name. It cannot now. Whether it had a part in 136's
  failure is not known.

### The gates

On dfdf3359, the last commit of code; this section came after it.

- `just check` (`check/gates.log`): `check-tier done fast failed=0 2046s`,
  14 gates, every one `rc=0` and `leftover=0`, no margin THIN or PAST.
- `just check --only tsan-load,seeded,model-check,soak`
  (`check-protocol/gates.log`): `failed=2 7796s`. `tsan-load` `rc=0` in
  7113 s with no sanitizer report, `model-check` `rc=0`; `seeded` and `soak`
  above.
- Each of the 11 new tests alone: 20 of 20 plain and 20 of 20 under the
  sanitizer (`runs/count-plain.txt`, `runs/count-tsan.txt`).

## As built, part 3 (2026-12-25)

A generated Mac app's Release build calls C through a table its build made
from its release image, and through nothing else. The raw files are under
`~/kajo-scratch/ffi/apps/part3/`; the products' numbers are from
`check/new-check.txt` and `newcheck-products/` there.

What is not met, or not as one might expect:

- **Expected results changed**: the generated project's fixture (four files
  and one new, below); the list of the kernel's bindings, new; and three
  counts in gate scripts: a Mac Debug app (`new-check`) and the Mac shell
  (`apps`) have nine entries of the lowering (eight before), the checkout's
  `kajo` three beside the memory front's six (two before). An app and a
  shell that carry the compiler link the lowering whole, so they carry the
  table's writer and never call it. The first run of the fast gate failed
  at `apps` on that count (`check/`).
- **A library that exists and lacks the function is not found out** when
  another library of the link has it. A class that names `sqlite3` and binds
  zlib's `adler32` built, and the app called zlib's (`manual/elsewhere.log`,
  `nm -m`: `_adler32 (from libz)`). The table promises that a function
  exists, not that it is the one its binding's library holds.
- A library outside the SDK needs its directory in `LIBRARY_SEARCH_PATHS`
  of `project.yml`: a link request carries no path. The build says where it
  looked.
- An app that binds a name the kernel binds from the process itself
  (`malloc`, `free`, `memcpy`, in `LibC`) from a library of its own does not
  build: a link binds a name once.
- A project made before this part has no table: its Release app hands no
  engine and says the setting is off, also when it is `YES`. The remedy is a
  new project, or the lines of the fixture's diff.
- The names of an app's bindings (`CProbe class>>getpid`) are local symbols
  of its Release binary, as long as it is not stripped.
- `Foreign class>>isAvailable`'s comment in the kernel still says "on a
  development image". No kernel file was touched for a comment.
- No iPhone, no hardened runtime and no App Store build was tried.

### What a developer does

What part 2 says, and builds Release. Nothing else: no project file changes
with a binding. The build's log has a line for each function with the
methods that bind it.

| What is wrong | What says so |
|---|---|
| A function does not exist | the linker: `"_kajo_gone_function", referenced from: _CProbeZ class>>gone in kajo_foreign.o` |
| A library is not where the linker looks | the build step: `error: no library 'libkajo-none.dylib' (bound by COther class>>f) where the linker looks: ` and the directories |
| One function from two libraries | the build step: `error: the function 'crc32' is bound from two libraries, and a link binds a name once: 'libsqlite3.dylib' (bound by COther class>>f), 'libz.dylib' (bound by CProbeZ class>>crc32:bytes:length:). Name one library in all of them` |
| A class names no library, or one no request can ask for | the build step, by the method's name |
| A test class's binding is sent | `ForeignError: the function 'kajo_no_such_function' is not in this app's table` |
| `KAJO_FOREIGN` is `NO` | `Foreign whyNot` and every binding: `this app was built with KAJO_FOREIGN off; to let it call C set KAJO_FOREIGN: YES in project.yml, run xcodegen generate and build Release again` |

### How it is made

- **What a test class is**: a class that inherits from `TestCase`, or whose
  file lies in the directory `Tests` of its package (its tag). `Plan` in
  `KernelBuilder.swift` decides it, where the files are known, and `kajo
  build-image --test-classes <file>` writes the names beside the image; the
  image does not hold them. A binding an extension file adds is judged by
  its class.
- **The list** (`Image.foreignBindings`): the methods with primitive 173,
  each with the library file the VM would look for on this system, found by
  the same function (`foreignLibraryFile`).
- **The table** (`kajo foreign-table`, `ForeignTablePlan`,
  `lower/src/foreign.rs`): one 16-byte entry a function in
  `__DATA_CONST,__kajo_ffi`, its address and the address of its names,
  marked used. An entry's symbol is the names of the methods that bind it,
  which is how the linker's own error names them. The link requests are
  trial T4's load commands: `-l<name>` for `lib<name>.dylib`, `-framework
  <name>` for a path with `<name>.framework`.
- **The build phase** (`scripts/build-foreign.sh`, the Mac target's) runs
  before the link and hands the step the directories the linker looks in.
  When the object changed it removes the product's executable, as
  `build-native.sh` does; an unchanged build links nothing.
- **The host** reads the entries by the section (`ForeignLinkTable`, through
  `Platform/`) and hands them over as `ForeignConfig.libraries`, which was
  enough: a table of a library's functions by name is what it is.
- **The VM**, in a release image, looks there and nowhere else (FFI-32), by
  the file name and the function. No library is opened and no symbol looked
  up. The check of a release image left the call's path: a binding that is
  not in the table is never resolved, so nothing is there to call.
  `foreignCall` lost that check's three loads and its branch (`dis.txt`);
  `just arc-check` reads the same. No price was measured.
- **The stand-in engine left.** A host's refusal needs no engine now. A
  release image whose host hands neither a refusal nor a table (`kajo`
  itself) says "a release image calls no C", as before.

### The fixture's diff

- `project.yml`: the setting's comment (4 lines); the frameworks' and the
  condition's lines moved from the Mac target's Debug configuration to the
  target, since both configurations read them; in Release a comment, the
  table's object and the two variables at the end of the link line; the new
  build phase.
- `Sources/App.swift`: the import of `KajoForeign` left the Debug block; a
  Release call that hands the engine; the header's comment.
- `scripts/build-foreign.sh`: new.
- `scripts/build-images.sh`: a release image is built with
  `--test-classes`, and again when that file is missing; the comment.
- `README.md`: the item on calling C.

An iOS-only project gains the lines of `build-images.sh` alone.

### What the products hold

The second project of `new-check`, its Mac Release build with `YES` and
again with `KAJO_FOREIGN=NO` on the line, both with the native module:

| Mac Release | `YES` | `NO` |
|---|---|---|
| the gate's counts | `ffi=5 KajoForeign=22 table=1` | `ffi=0 KajoForeign=0 table=0` |
| section `__DATA_CONST,__kajo_ffi` | 80 bytes, five functions | none |
| bound by the link (`nm -m`) | `_crc32 (from libz)`, `_getpid`, `_malloc`, `_free`, `_memcpy (from libSystem)` | |
| the object's request (`otool -l`) | `LC_LINKER_OPTION`, `-lz` | no object |
| bytes | 7 708 944 | 7 638 384 |
| launched | `whyNot=[nil] getpid=[pid] crc32=[891568578]`, the test class's binding refused | four refusals that name the setting |

`YES` weighs 70 560 bytes more. The control, a table without its used mark,
has no section after a link with `-dead_strip`
(`ForeignTableTests.theLinkBindsTheTableAndNamesWhatIsMissing`). Every
product built with 0 errors and 0 warnings. The iOS products and the first
project's read `ffi=0 KajoForeign=0 table=0`.

### The gates

On e7f6b502, the last commit of code; this section came after it.

- `just check` (`check2/gates.log`): `check-tier done fast failed=0 2008s`,
  12 gates, every one `rc=0` and `leftover=0`, no margin THIN or PAST.
  `new-check` takes 513 s (496 at part 2), its second project 105 s (91).
- `just check --only tsan-load,seeded,model-check,soak`
  (`check-protocol/gates.log`): **`failed=1`**. `seeded`, `model-check` and
  `soak` `rc=0`. `tsan-load` `rc=1`, no sanitizer report, two tests, each in
  its broken variant alone: `withTheSparesUsedUpTheWatcherSleeps` (the
  variant's watcher looked 0 times in a second, 100 wanted) and
  `aReadingOfACallIsOfOneCall` (the variant's reading named `kt_hold`, not
  `kt_count`). Counted under a rule written first (`thin/rule.txt`,
  `thin/count.log`), the two tests under the sanitizer: 5 of 5 pass on a
  quiet machine; under twelve loops 20 of 20 on this code and 20 of 20 on
  1fdd72c2. The whole gate once more is `rc=0` (`check-tsan2/gates.log`).
  The cause is not known. The kept nights of 23 to 25 December read the
  variants' values as wanted. Both cases answered as the fixed rule would.
- The failing runs: `item5/failing-first.txt` (the tests on the start's
  rule), `item5/rule-taken-out.txt` (the rule taken out: `getpid` answers
  the pid).

## As built, part 4 (2026-12-25)

A generated app's iPhone and iPad builds call C as its Mac builds do, when
its project says `KAJO_FOREIGN: YES`. The raw files are under
`~/kajo-scratch/ffi/apps/part4/`; the products' numbers are from
`newcheck1.txt` and `newcheck1/` there.

What is not met, or not as one might expect:

- **The iPad was not used.** `devicectl` listed it "unavailable". The
  weekly run launches the app on it when it is there.
- **Expected results changed**: the generated project's fixture (five
  files, below), and what `new-check` wants of the `YES` project's iOS
  products (`ffi=`, `KajoForeign=` and `table=`, all 0 before). No
  checksum moved, by item 9 neither.
- **A path to a library works in Debug and seldom in Release.**
  `/usr/lib/libz.1.dylib` answers by name on the iPhone; in Release it is a
  file name of its own, whose binding has to be in the table under that
  name, as on the Mac.
- Debug's words for a library that is not there hold the loader's whole
  list of places, over 500 characters on the iPhone.
- A project made before this part has no iOS lines: its iOS Release says
  the setting is off, also when it is `YES`. The remedy is a new project,
  or the lines of the fixture's diff.
- The Sample stays installed in the simulator "iPhone 17" of the mini.
  The build agent's removal of it was refused by its harness and not tried
  again.
- `new-check` takes 555 s in the fast gate (513 at part 3), under the ten
  minutes a short gate may take.
- Not tried: the App Store, an archived build, `<mainThread>`, a span and `<errno>` on a device.

### A library's name

| The pragma | macOS | iPhone, iPad, simulator | Linux |
|---|---|---|---|
| `<library: 'z'>` | `libz.dylib` | `libz.dylib` | `libz.so` |
| `<library: 'z' macOS: 'libz.dylib' linux: 'libz.so.1'>` | `libz.dylib` | `libz.dylib` | `libz.so.1` |
| a name with a `/` or a `.` | as it is | as it is | as it is |
| `<library: ''>` | the process | the process | the process |

`foreignLibraryFile` takes the system as a value (`ForeignSystem`). The VM
asks for the one it runs on; `kajo foreign-table` for its target's
(FFI-34). Before the change both tests failed with `libz.so.1` for iOS
(`item2/failing-first.txt`).

### What the loader does with a name (Debug)

One launch on the iPhone 13 Pro and one in the simulator (iOS 27.2), the
same answers (`device-names/launch-Debug-console.log`,
`sim/launch-Debug.txt`):

| Asked for | Answer |
|---|---|
| `libz.dylib` (a bare name, the `macOS:` name, the kernel's own `LibZ`) | found |
| `libz.1.dylib`, `/usr/lib/libz.dylib`, `/usr/lib/libz.1.dylib` | found |
| a framework's path (Security, UIKit) | found |
| `libz.so.1`, `libkajo-none.dylib` | `no library ...`, with every place looked in |

For a bare name the loader ends at `/usr/lib/<name>` and finds it in the
shared cache, where no file is. In the simulator it looks under the
simulator's own root.

### How it is made

- **The project**: what the setting turns on stands once, beside the
  setting; each target names the condition, the frameworks and, in Release,
  the table, which lies in a directory for each platform
  (`.build/kajo/foreign/<platform>/`). The iOS target has the Mac's build
  phase. Its target triple has the simulator's suffix. A project with no Mac
  target is the same (built by hand, `manual/`).
- **The frameworks**: until now the checkout held `CFFI` and `KajoForeign`
  for macOS alone. Both are built in the three slices now, with 0 warnings;
  `dist.sh` reads the C's `-O2` and the engine's interface for each. The
  libraries: `CFFI` 54 552 bytes for a device, `KajoForeign` 8 224.
- **Where the table lies**: in the app's own executable, for a device and
  for the simulator. Only Debug has a second image (`Sample.debug.dylib`,
  which holds the engine there), and Debug has no table.
  `ForeignLinkTable.linkedInMainImage` finds it as it is: a launch in the
  simulator and one on the iPhone called through it.
- **A library that is not in the iOS SDK** is refused by the build step,
  which looks in the SDK the build names, `.tbd` files included: AppKit's
  framework and `libkajo-none.dylib` were refused by name, Security's
  linked, and a missing function failed the link with its method's name
  (`manual/refuse-appkit.log` and the ones beside it).
- **The words**: with the setting off an iOS app says what a Mac app says.

### The fixture's diff

- `project.yml`: the setting's comment (shorter, and of every build); the
  frameworks', the condition's and the table's lines moved from the Mac
  target to the project; the table's path has the platform in it; the iOS
  target gains the condition, the variables at the end of both link lines,
  the `KajoForeign` product and the build phase.
- `Sources/App.swift`: a Debug call that hands the engine and no compiler
  (2 lines); a word of the header's comment.
- `scripts/build-foreign.sh`: the platform in the table's path, the
  target's suffix, two comments.
- `scripts/build-images.sh`: a comment.
- `README.md`: the item on calling C.

An iOS-only project has all of it now.

### What the products hold

The second project of `new-check`, with `YES` and again with
`KAJO_FOREIGN=NO` on the line:

| iOS Release | device, `YES` | device, `NO` | simulator, `YES` | simulator, `NO` |
|---|---|---|---|---|
| `ffi=` `KajoForeign=` `table=` | 5, 22, 1 | 0, 0, 0 | 5, 22, 1 | 0, 0, 0 |
| section `__DATA_CONST,__kajo_ffi` | 80 bytes, five functions | none | the same | none |
| bytes | 7 524 136 | 7 504 360 | 7 583 000 | 7 563 096 |

`YES` weighs 19 776 bytes more on a device and 19 904 in the simulator.
Debug reads 5, 22, 0, in `Sample.debug.dylib`; the first project's (`NO`)
reads 0, 0, 0. The link binds `_crc32 (from libz)` and `_getpid (from
libSystem)`; the object asks for `-lz`. Every product built with 0 errors
and 0 compiler warnings.

Beside the table's functions the link of `YES` binds two that `NO` does not,
`abort` and `__error`, both public. The app holds no code of libffi's
closures. That is what is known of the App Store's view; nothing was
submitted.

### The devices

`scripts/foreign-device.sh <udid> <dir>` makes the project, launches it in
Debug and in Release through `scripts/device.sh`, reads what its calls
answered and installs the plain Sample again. It is the weekly run's
`foreign-<device>`, after the matrices, and in no other gate. The iPhone
13 Pro (`foreign-iphone.txt`), with no prompt:

| | `whyNot` | `getpid` | `crc32` | the test class's binding |
|---|---|---|---|---|
| Debug | nil | 2682 | 891568578 | `no function 'kajo_no_such_function' in the library ''` |
| Release | nil | 2688 | 891568578 | `the function 'kajo_no_such_function' is not in this app's table` |

Release ran on the native module. No frame was missed in either.

### The gates

On dd2a0452, the last commit of code; this section came after it.

- `just check` (`check/gates.log`): `check-tier done fast failed=0 2596s`,
  15 gates, every one `rc=0` and `leftover=0`.
- `just check --only foreign-iphone` (`check-device/gates.log`):
  `rc=0` in 288 s, `failed=0`, the same answers, the checkout made by the
  gate itself.
