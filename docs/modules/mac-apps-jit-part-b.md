# The Mac apps under the hot JIT, part B: a generated app's Debug build

Brief, 2026-12-13, by the main session while the owner was away, from a
reader's facts (`~/kajo-scratch/part-b/facts.md`, 128 facts read at
b6781f5; each has a file and a line). It follows part A (decision 108:
the Kajo app, which builds the package from its sources, carries the
compiler) and the set-up (decision 109). The owner's decision stands
("they should", 2026-12-11): the Mac apps carry the compiler and run the
hot JIT in development. A generated app (`kajo new`, the Kajo app's New
App…) links prebuilt frameworks from the checkout's `Prebuilt/` package
and today carries no compiler in any configuration.

In one sentence: a generated app's Debug build on macOS links the
compiler and runs under the hot JIT; its Release build, its iOS build
and its simulator build never hold any of it.

Built and then measured (the owner's direction, decision 100). What
stays: tests before the code, each failing on the start or with a broken
variant; the gates; a rule written before numbers wherever a rule
decides something; a shape tried in a scratch project before the
generator writes it.

## Where things stand (from the facts)

- A generated app's Swift is 19 lines: `KajoApplication.main(app,
  development: Development())` under `#if DEBUG`, `main(app)` otherwise
  (facts 18 to 20). `KajoAppRunner.start` makes its `ShellRuntime` with
  no engine choice, so no generated app reaches `AppEngine` on any path
  (facts 81 to 83). `docs/modules/jit-setup.md` says otherwise in one
  sentence; the code is right.
- The compiler reaches the Mac shell through one line of its own Swift
  (`options.compiler = KajoAppJit.compiler`), and `LaunchOptions`, the
  `jit=` argument and `DevMode.hotByDefault` are the shells' (facts 76
  to 78, 85). A generated app reads `kajo-bench=`, `kajo-launch-report`
  and `kajo-frames=` only (fact 84).
- The development half is kept out of Release by the linker's flags:
  the package product is a dependency with `link: false`, and only
  Debug's `OTHER_LDFLAGS` name `-framework KajoAppDevelopment
  -framework KajoDev`; the import is under `#if DEBUG` (facts 14, 15,
  21). The compiler is kept out the same way.
- `Prebuilt/` holds four static xcframeworks (KajoVM, KajoDev, KajoApp,
  KajoAppDevelopment; three slices each), `Package.swift`, `FLAGS.txt`
  and `bin/kajo` (facts 38 to 46). There is no KajoAOT and no KajoAppJit
  framework and no copy of the lowering's static library, though
  `dist.sh` builds that library for `bin/kajo` (fact 44).
- Nothing has ever compiled `KajoAOT` or `KajoAppJit` for iOS, or with
  library evolution on, where their `package` access across modules is
  untried (facts 54 to 58, "Not sure").
- A Mac Debug build of a generated app puts the app's code and the
  frameworks into `Sample.debug.dylib` behind a stub executable (facts
  16, 93). The lowering's entries are looked up in the main executable
  alone (`dlsym` with `RTLD_MAIN_ONLY`, fact 91), so a lowering linked
  into the debug dylib would probably not be found. Read, never run
  (fact 94). The Mac shell's spec turns the debug dylib off (fact 64).
- The Mac target is signed to run locally, not hardened and not
  sandboxed (facts 11, 16, 35, 36). Part A found that such an app maps
  its code region with no entitlement (fact 101).
- `new-check` asserts `KajoAOT=0` and `lowering=0` on the Debug product
  today, on `Sample.debug.dylib` (facts 106, 107). It builds no iOS
  Debug row since 30c2298, though its header and `AGENTS.md` say it
  does (fact 105). It took 307 s in the last two tiers (fact 112).
- Since the facts were read, decision 113 (9aace07) turned the Kajo
  app's default on: `DevMode.hotByDefault` is true on macOS, and the
  gates `apps` and `mac-shell-tests` launch `mode=dev` with no `jit=`
  and with `jit=off`. A fact that says the shells' default is the
  interpreter is stale. Beside the storm the hot arm's footprint was
  about 100 MB larger there, cause not established; step 4 reports a
  generated app's footprint under each engine.
- Three stale sentences: the README template says Release native code
  is built with clang (fact 31), `docs/modules/app-project.md` says the
  image script builds `kajo` (fact 32), the generator's head comment
  leaves out `scripts/build-native.sh` (fact 3).

## Step 0: three stale sentences

Correct the three (facts 3, 31, 32) and `new-check.sh`'s header (fact
105). The fixture changes with the README template; nothing regenerates
the fixture (fact 122), so write it from the generator's output and say
how.

## Step 1: the shape, tried before the generator writes it

In a scratch project generated over a scratch checkout
(`dist.sh checkout`), by hand, each tried in Debug and in Release and
with a second, changed build:

1. Two more prebuilt frameworks, `KajoAOT` and `KajoAppJit`, static, in
   `dist-frameworks.yml`'s settings. Whether they compile with library
   evolution on. Whether a macOS-only xcframework is taken by a package
   whose iOS target does not depend on the product; if not, build the
   three slices and say what the iOS slices hold.
2. The lowering's static library in `Prebuilt/` (a path the generated
   project's Debug Mac flags name with `-force_load` and the eight `-u`
   entries, as the Mac shell's spec does), from the library `build_cli`
   already builds.
3. The debug dylib. Try the lowering linked into `Sample.debug.dylib`
   and say what the lookup finds. Then `ENABLE_DEBUG_DYLIB: NO` for the
   Mac target's Debug configuration, which is what this brief builds
   (below, choice 2).
4. That the code region is mapped in the generated Debug app as it is
   signed, and what a hardened copy says (a fallback line, the app
   runs).

Write what each trial showed into the doc before step 2. If a shape
does not hold, say which one replaces it and why, before building it.

## Step 2: the compiler in a generated Debug app on the Mac

- `KajoApp`: `KajoApplication.main` takes a compiler (`AppJit?`, nil by
  default) and `KajoAppRunner.start` passes an `AppEngineChoice` to
  `ShellRuntime.init` when it has one. No launch argument, request or
  image method gives a host a compiler it does not carry (decision
  108's rule).
- A launch argument `kajo-jit=hot|all|product|off` in `KajoApp`. With
  none, the default of step 4. A choice that cannot be had falls back
  with one line and the app runs (part A's rule); a Release app that is
  given `kajo-jit=` says it carries no compiler and runs.
- The generated Swift hands the compiler in under `#if DEBUG` and
  `#if os(macOS)` (`import KajoAppJit`), and the generated project's
  Mac target names the two frameworks and the lowering in Debug's
  linker flags only. The iOS target names none of it.
- The engine is said where part A says it: the launch report's line,
  `session.open`'s answer (it is already the host's word), and a line
  at start.
- `dist.sh` builds and checks the new parts of `Prebuilt/` (the compile
  flags' check covers the two new modules) and its sizes file lists
  them.

Tests first. In-process: `KajoAppRunner` with the compiler runs
`engine=jit-hot` and compiles; without one, and with a release image,
it does not; a refused region falls back. The fixture's tests: the
exact Debug flags, the `#if`, and that the iOS target and Release name
none of it.

## Step 3: the checks on the binaries

- `new-check`: the Mac Debug product holds `KajoAOT` and `KajoAppJit`
  symbols and the lowering's eight entries, and a launch of it says
  `engine=jit-hot` with no fallback and code compiled (a method lowered
  and entered: run something, do not ask for the word alone). Every
  Release row keeps `KajoAOT=0`, `KajoAppJit=0`, `lowering=0`. An iOS
  Debug build row for a generic simulator comes back if it costs under
  a minute, and asserts the same zeros; if it costs more, a test reads
  the project's text and the doc says no build checks it.
- `app-roundtrip.sh mac` reads the engine in the Debug launches (hot)
  and in the Release launches (the app's own, no JIT), and its live
  step (a method compiled over the protocol, then a press) passes under
  the JIT.
- The falling-back runs by hand, each line kept: `KAJO_COMPILE_REFUSE=1`,
  `kajo-jit=off`, the project with the debug dylib turned back on, a
  hardened copy.
- Twenty quits while compiling end with status 0.

## Step 4: the default, by a rule written before its numbers

The rule is `~/kajo-scratch/part-b/rule.txt`, written by the main
session before the build agent starts. The agent does not change it.
In short: arms O1, O2 (`kajo-jit=off`) and H (`kajo-jit=hot`) rotated,
twelve rounds, a warm-up; rows: the first frame of the generated Debug
app, and its idle wake-ups while it serves with no client; every row
launched once in each arm before its block, and a row that cannot run
stops the run. YES: `kajo-jit` defaults to `hot` in a Debug app that
carries the compiler. NO: it defaults to `off`, and the hand-back says
by how much.

## The gates

The tier `just check` names on the final code commit (the Swift tier,
with what the changed scripts owe), into
`~/kajo-scratch/part-b/check/`. By hand on the final code commit:
`scripts/app-roundtrip.sh mac`; a scratch dmg signed ad hoc
(`scripts/dist.sh`), its sizes beside decision 108's; the new suites
once under the sanitizer beside twelve loops, read for their margins.
No core directory changes; if the lookup in `Platform/` has to change,
stop and say so first (that is the core tier and choice 2 below).

## The bar

- A generated Mac Debug app runs under the hot JIT and says so; its
  live round trip passes.
- No Release binary, no iOS binary and no simulator binary holds a
  `KajoAOT` or `KajoAppJit` symbol or a lowering entry, checked on the
  binaries.
- A generated project still builds from clean with 0 warnings in its
  four products, and an unchanged second build does nothing new.
- Sizes said: `Prebuilt/`, the dmg, a Debug app, a Release app, each
  beside its size before.
- The first frame and the image phase of a Debug build, before and
  after.

## Not in this part

iOS under any JIT. A Release app compiling at run time. Code kept
across launches. The Developer ID signature, notarization, a release.
Inlining (ADR 0016). The type checker's priority beside a busy image
(decision 112).

## Choices this brief builds as recommended

The owner may reverse each.

1. The compiler travels as two more prebuilt frameworks and the
   lowering's static library in `Prebuilt/`, linked by Debug's flags on
   the Mac. The other way, a dynamic library loaded at run time, is
   smaller in the checkout and breaks when a developer turns on the
   hardened runtime with their own team.
2. A generated Mac target's Debug configuration turns Xcode's debug
   dylib off, as the Mac shell does, so the lowering is in the
   executable where it is looked up. The other way, a lookup that
   searches every loaded image, is a change in the core's platform
   module and is not built here.
3. A generated app's argument is `kajo-jit=`, beside `kajo-frames=`.
4. The default is decided by a rule over the generated app's own rows,
   not by the Kajo app's rule.
5. The checkout grows by the two frameworks and the library. Said in
   the bar, not capped.

## As built

Built by a build agent from ac5ac50, 2026-12-13. Work files under
`~/kajo-scratch/part-b/`. The toolchain first on PATH is swift.org 6.4.2;
Xcode builds the apps and the frameworks. The final code commit is
c56151c (2026-12-13 15:24:03 +0200), which changes one test file after
a9384a9 (13:26:50), the last commit of the product's code; the commits
after c56151c change this doc only.

### What is not met, said first

- **No prompt was met.** Nothing waited on a dialog; every signature is ad
  hoc.
- **The tier reads `failed=1`** (`check-2/gates.log`, c56151c, 4954 s):
  `tsan-load`, `DevelopmentAnswersTests.aSavedImageKeepsItsStops`, no reply
  to `session.open` in 60 s; 0 of 3 on the head and 0 of 3 on the start
  under a clause written first; not shown to be this module's, not run
  again ("The tier").
- **The first tier failed on this module's own test** and was run again:
  `AppJitTests`' hot test held the main thread while a serving test beside
  it needed a view hop (fixed in c56151c; "The tier").
- **The rule's app was built on e080f62, not on the final code commit.**
  The rule names the head's `kajo new` over the head's checkout; the run
  (13:00 to 13:25) used the head of that time. a9384a9, the flip the YES
  asked for, changes the default's constant, its test and texts; the two
  launches the rule's "IF YES" names ran on a9384a9's app (below).
- **Block F ran beside a busy system:** the load average went from 2.07 to
  11.35 during its 93 s (corespotlightd 104 percent and contactsd 82 at
  its start, mediaanalysisd 95 at its end). No launch was late or failed,
  and the interpreted range (61.4 ms, one O1 launch at 293.4) is the C1
  bound. Read as it fell; not run again (the rule: one run).
- **The compile thread's counters at the end of row I are not read** (the
  rule's "reported" list): the I launch ends by a signal and prints
  nothing, and reading them would need a client in the window. Its CPU and
  footprint are reported; at the end of F the counters read 0 in every H
  launch.
- **C2 is a measured cost under its bound:** the hot JIT's set-up adds
  8.3 ms between `engine-chosen` and `runtime-made` in every H launch (12 of
  12 above every interpreted launch); the bound is the floor, 20 ms. The
  first frame does not show it (d 6.5 ms, twin 6.85).
- **The sizes grow:** a generated Debug app 11 592 KiB to 18 728 KiB (one
  executable of 10 575 184 bytes where there were a 40 528-byte stub and a
  3 204 064-byte debug dylib); `Prebuilt/` 39 760 KiB to 68 040 KiB, of
  which the lowering's library is 27 424 KiB; the dmg 30 014 896 bytes
  (decision 108's) to 40 555 350. Said, not capped (the brief's choice 5).
- `scripts/dist.sh checkout` fails under a path with a space (found in
  step 1, not fixed: not this module's; the generated project itself
  builds over a checkout path with a space).

### Step 1: the shape, tried before the generator writes it

In scratch checkouts made by `scripts/dist.sh checkout` from the working
tree with the drafted changes (`~/kajo-scratch/part-b/step1/ck`, then `ck2`
with the new `KajoApp`), and a project generated over `ck2` copied by
`ditto` to a path with a space (`step1/App Support/ck2`, as the Kajo app's
`Application Support` checkout has one) by that checkout's own `kajo new`,
which carries the drafted templates (`step1/t2/`). Each build reads its
exit status, its errors and its warnings; each line below is in
`step1/t2/build-<tag>.log` and `step1/ck*.work/dist.log`.

1. **Two more prebuilt frameworks.** `KajoAOT` and `KajoAppJit` build in
   `dist-frameworks.yml`'s settings (library evolution, `-O`, whole
   module, strict memory safety, `-package-name kajo`) with 0 warnings and
   0 errors, in 5 to 8 s, as a scheme of their own (`KajoFrameworksMac`)
   built for macOS only; their compile lines pass `dist.sh`'s flag check.
   `package` access from KajoAOT into KajoVM and from KajoAppJit into
   KajoAOT holds between the separately compiled frameworks. The two
   xcframeworks have one slice, `macos-arm64`, and the package's iOS
   target, which does not depend on the product, takes them: the iOS
   Debug and Release builds, for a device and for the simulator, each
   exit 0 with 0 warnings, and none of their binaries holds a `KajoAOT` or
   `KajoAppJit` symbol or a lowering entry. So no iOS slice is built and
   nothing of the compiler is compiled for iOS. Sizes: `KajoAOT` 367 008
   bytes, `KajoAppJit` 17 672 (macOS), the two xcframeworks 948 KiB.
2. **The lowering in `Prebuilt/`.** `build_cli` copies the static library
   it already builds into `Prebuilt/lib/libkajo_lower.a` (28 078 088
   bytes, arm64; the eight entries checked with `nm -gU`). The generated
   Mac target's Debug flags name it through a setting `KAJO_LOWERING`
   (the checkout's path, here with a space) as `"-Wl,-force_load,$(KAJO_LOWERING)"`
   and `-u` for the eight entries. The Debug build links, 0 warnings; an
   unchanged second build links nothing; a touched source compiles and
   does not link (the object is the same); the library touched, and the
   `KajoVM` framework touched, each link again (`links=1`): Xcode tracks
   a `-force_load` file named by the flags. `Prebuilt/` grows from 38 284
   KiB (decision 108's dmg) to 67 984 KiB, of which the library is
   27 424 KiB.
3. **The debug dylib.** With the debug dylib on (`ENABLE_DEBUG_DYLIB=YES`
   on the command line, `step1/t2/dd-dylib/`), the stub `Sample` (40 528
   bytes) holds nothing of the compiler and `Sample.debug.dylib`
   (10 577 920 bytes) holds 924 `KajoAOT` and 22 `KajoAppJit` symbols and
   the 8 entries; a launch with `kajo-jit=hot` reads `engine=interpreter
   fallback=no-lowering`, the line "no lowering was found (the lowering
   is not linked into this kajo and its library libkajo_lower.dylib is
   not at .../Sample.app/Contents/MacOS/libkajo_lower.dylib ...)", and the
   app runs (`launch-dylib-hot.txt`). The fact read in the code holds: the
   lookup (`RTLD_MAIN_ONLY`) reads the stub only. With `ENABLE_DEBUG_DYLIB:
   NO` in the Mac target's Debug configuration (the shape built) the
   Debug app is one executable of 10 578 352 bytes with the compiler and
   the 8 entries, and `kajo-jit=hot` reads `engine=jit-hot`, unit 0 made
   (`launch-debug-hot.txt`). The debug dylib stays on for the iOS
   target's Debug build, as before.
4. **The code region.** The generated Debug app as Xcode signs it
   (`adhoc`, no hardened runtime, `get-task-allow` only) maps its region
   and makes unit 0. A copy signed again ad hoc with the hardened runtime
   and no entitlement reads `engine=interpreter fallback=refused` and the
   line "the code region of 1024 MiB was refused: Invalid argument (os
   error 22) (likely a hardened process signed without ... allow-jit
   ...)", and runs (`launch-hardened-hot.txt`).

The Release builds: the Mac Release binary (6 945 392 bytes) and the iOS
and simulator Release binaries hold 0 `KajoAOT`, 0 `KajoAppJit` and no
lowering entry. Found on the way: `scripts/dist.sh checkout` fails under a
directory whose path has a space (`cp $(swift build ... --show-bin-path)/kajo`
splits the path), so the trial's checkout was built under a plain path and
copied; not this module's (said under "Found").

No shape had to be replaced: the brief's shape is what step 2 builds.

### Step 0: four stale sentences (cce7458)

The generator's head comment names `scripts/build-native.sh`; the README
template says the native module is lowered by the checkout's prebuilt
`kajo` with no C compiler (fact 31); `app-project.md` says the image phase
runs `Prebuilt/bin/kajo` since 11b and builds no `kajo` (fact 32);
`new-check.sh`'s header says no iOS Debug row is built (fact 105; step 3
brings two back and the header says so). The fixture's README is the
generator's new text.

**How the fixture is written.** Nothing in the repository regenerates it.
`~/kajo-scratch/part-b/scripts/write-fixture.sh` copies a scratch test
(`scripts/FixtureWriter.swift`, never committed) into
`Tests/KajoCompilerTests/`, runs it once (it calls
`AppProjectGenerator.write(fixtureSpec, into:)` into a scratch directory),
removes it, checks the file list is the fixture's and copies the files
over the fixture's. Step 0's one-sentence change was made by hand and
checked by `theOutputForAFixedInputIsTheFixtureByteForByte`; step 2's
fixture was written by the script.

### Step 2: the compiler in a generated Debug app on the Mac (8be6469)

- `KajoApp`: `KajoApplication.main(_:development:compiler:)` takes an
  `AppJit?` (nil by default) and hands it to `KajoAppRunner`
  (`init(configuration:platform:development:compiler:)`), whose `start`
  asks `AppEngine.appChoice` for the choice and passes it to
  `ShellRuntime.init(... engine:)`. No launch argument, request or image
  method gives an app a compiler: only the app's own Swift does.
- `AppEngine.appChoice(arguments:compiler:hotByDefault:native:environment:)`
  reads the last `kajo-jit=` (`hot`, `all`, `product`, `off`). With none,
  the hot JIT where `KajoApplication.hotByDefault` and the app carries a
  compiler, else the interpreter (or the native module). An app with no
  compiler refuses any `kajo-jit=` but `off` with the line
  `kajo-jit=refused kajo-jit=hot: this app carries no compiler (only a
  Debug build on the Mac does); it runs interpreted` (or `its native
  module` in a Release app that has one) and runs; beside a bound native
  module it is refused too. A choice whose set-up fails falls back with
  part A's line, now naming the app's argument (`AppEngineChoice.argument`,
  `jit` in the shells, `kajo-jit` here): "engine: kajo-jit=hot was asked
  for, and ...; the image runs interpreted (kajo-jit=off names the
  interpreter)".
- The engine is said where part A says it: a line at start
  (`mode=app run=engine build=debug|release engine=<e>[ fallback=<w>]`,
  every launch), the launch report's line (`engine=`), `session.open`'s
  answer (`ShellVM.engine`, set in `ShellRuntime.init` as before), the
  launch trace (`engine-chosen`, `runtime-made`, and since step 3
  `did-finish-launching`, which a generated app's trace lacked), and the
  Debug frames line, which now ends with `engine=` and the compile
  thread's counters (`ShellVM.engineReport()`).
- The generator: the Mac target's Debug configuration sets
  `ENABLE_DEBUG_DYLIB: NO` and `KAJO_LOWERING` (the checkout's
  `Prebuilt/lib/libkajo_lower.a`) and adds `-framework KajoAppJit
  -framework KajoAOT "-Wl,-force_load,$(KAJO_LOWERING)"` and `-u` for the
  eight entries to its `OTHER_LDFLAGS`; the Mac target depends on the
  product `KajoAppJit` with `link: false`; the iOS target and both Release
  configurations name none of it. The Swift imports `KajoAppJit` under
  `#if DEBUG` and `#if os(macOS)` and calls `KajoApplication.main(app,
  development: Development(), compiler: KajoAppJit.compiler)` under `#if
  DEBUG && os(macOS)`. A project with no Mac target is as before. The
  README says what the Mac's Debug build carries and that `kajo-jit=`
  chooses.
- `dist.sh`: the scheme `KajoFrameworksMac` (KajoAOT, KajoAppJit) built
  for macOS after the three slices, its two modules' compile flags checked
  as the others', one-slice xcframeworks, two more products and binary
  targets in `Prebuilt/Package.swift` (`KajoAppJit`: KajoAppJit and
  KajoAOT), `Prebuilt/lib/libkajo_lower.a` copied by `build_cli` and its
  eight entries checked, and the sizes file lists the library and only
  the slices a framework has.

Tests: `AppJitTests` (four): with the compiler and `kajo-jit=hot` the
runner's VM says `jit-hot` and a loop it runs is lowered and entered
(`jit_lowered=10 jit_entered=1005`); with no compiler, with `off`, with no
compiler and `hot` (the refusal's line), and over a release image (the
fallback `release-image`) it runs interpreted; a refused region
(`KAJO_COMPILE_REFUSE=1`) falls back with `refused` and the line names
`kajo-jit`; the argument's table. `AppProjectTests.theMacDebugBuildAloneCarriesTheCompiler`:
the exact Debug configuration, each piece once, the product under the
Mac target only, no Release configuration and no iOS-only project naming
any of it, and the `#if`. Failing runs: the start has no `compiler:`, no
`kajo-jit=` and no `KajoAppJit` in a generated project, so the new tests
do not compile there; the broken variant `KAJO_APP_JIT_TEST=nocompiler`
(every runner of the suite carries no compiler, as the start's runner)
fails three of four (`step1/appjit-tests-broken-nocompiler.txt`: 8
issues; the argument's table, which does not make a runner, passes);
the start's generator against the new fixture test is under "Checks by
hand".

### Step 3: the checks on the binaries (e080f62)

- `new-check`: `symbols` counts `KajoAppJit` too and `strs` adds
  `lower_entries` (the lowering's exported entries, `nm -gU`). The Mac
  Debug product is checked on `Contents/MacOS/Sample` (no debug dylib; the
  row fails if one is made) and must hold `KajoAOT` and `KajoAppJit`
  symbols and `lower_entries=8`; the Debug app is then launched with a
  frames window, a loop is evaluated in it over the protocol on loopback
  (the token from the Sample's own Application Support file into a 0600
  targets file in the scratch directory, never printed), and its frames
  line must say `engine=jit-hot` with no fallback and `jit_lowered` and
  `jit_entered` above 0. Since the flip (step 4) that launch names no
  `kajo-jit=`: it checks the default. Every Release row (the Mac's, iOS's
  and now the simulator's, which ran no `check` before) asserts
  `KajoAOT=0 KajoAppJit=0 lowering=0 lower_entries=0`; the iOS Debug rows
  come back for a device and for a generic simulator (5 s each, under the
  brief's minute) and assert the development half and no compiler, on the
  debug dylib and on the stub.
- `scripts/app-roundtrip.sh mac` reads the line at start of every launch:
  a Debug launch must say the engine `KAJO_ROUNDTRIP_JIT` asks for (empty
  by default since the flip: the app's own default, `jit-hot`;
  `kajo-jit=off`: the interpreter) and a Release launch `engine=module`,
  each with no fallback, or the step is a `FAILED` line.
- A generated Mac app's launch trace gains `did-finish-launching`
  (`AppKitAppDelegate.applicationDidFinishLaunching`), as the Mac shell's
  has it: the rule's late launches are told by it.

`new-check` on the working tree before the commit
(`~/kajo-scratch/part-b/step1/new-check-1.txt`, `new-check: ok`, the
launch under `kajo-jit=hot`):

```
macos-debug: binary_bytes=10583920 ... KajoAOT=924 KajoAppJit=22 KajoVM=8320 ... lowering=188 lower_entries=8 ...
macos-debug: debug_dylib=0 app_bytes=18736KiB
macos-debug: launch kajo-jit=hot mode=app run=engine build=debug engine=jit-hot eval=1 jit_lowered=10 jit_entered=22324
macos-release: binary_bytes=6945424 ... KajoAOT=0 KajoAppJit=0 KajoVM=8247 ... lowering=0 lower_entries=0 ...
macos-release-off: binary_bytes=2636528 ... KajoAOT=0 KajoAppJit=0 ... lowering=0 lower_entries=0 ...
ios-debug: binary_bytes=3111400 ... KajoAOT=0 KajoAppJit=0 KajoVM=8244 ... lowering=0 lower_entries=0 ...
ios-simulator-debug: binary_bytes=3119408 ... KajoAOT=0 KajoAppJit=0 KajoVM=8244 ... lowering=0 lower_entries=0 ...
ios-release: binary_bytes=6809872 ... KajoAOT=0 KajoAppJit=0 KajoVM=8227 ... lowering=0 lower_entries=0 ...
ios-release-off: binary_bytes=2509376 ... KajoAOT=0 KajoAppJit=0 ... lowering=0 lower_entries=0 ...
ios-simulator-release: binary_bytes=6846648 ... KajoAOT=0 KajoAppJit=0 KajoVM=8227 ... lowering=0 lower_entries=0 ...
```

Every build of the rows exited 0 with 0 errors and 0 warnings; an
unchanged second Debug build linked nothing.

### Step 4: the default, by the rule: YES

The rule (`~/kajo-scratch/part-b/rule.txt`, sha256 b06eb83f..., written
2026-12-13 10:57:56) was not changed; the agent's readings of its
ambiguous clauses are a file of their own written before the first
launch (`rule-readings.txt`, 12:59:46): I's 3 s to settle counted from the
app's serving line (the stricter of two readings), late F launches told
against the median over the whole block, a launch without the
did-finish-launching step counted as failed. The reader
(`scripts/read_rule.py`) was tried first on planted files
(`reader-test1/`: a late O1 launch and a fallen-back H launch left out, a
29 ms first-frame cost read NO and "a cost"). The app: the Debug build of
a project made by e080f62's `kajo new` over e080f62's checkout
(`run1/`, built 13:00:24), unchanged Sample sources. The first launch:
13:00:30 (`run1/run.log`). Each row ran once in each arm first (`pre-F.txt`,
`pre-I.txt`, all six with their lines); block F 13:02:21 to 13:03:54, block
I 13:03:54 to 13:25:16; the warm-ups did not fail. What ran beside them:
the load average 2.07 at F's start and 11.35 at its end (corespotlightd
104 percent and contactsd 82 at the start, mediaanalysisd 95 to 118
percent at F's end and I's start), 1.82 at I's end; nothing of Kajo.
No launch failed and none was late, in either block.

Block F, every launch in launch order (position, arm, first frame ms,
engine-chosen to runtime-made ms, did-finish-launching ms):

```
 1 O1 266.2 45.1 122.4 |  2 O2 243.2 46.6 111.5 |  3 H 242.4 53.6 116.1
 4 O2 252.9 45.5 130.4 |  5 H  252.0 55.2 122.6 |  6 O1 256.8 44.7 124.1
 7 H  273.5 54.8 128.9 |  8 O1 254.0 45.7 111.0 |  9 O2 240.6 45.4 122.4
10 O1 262.8 46.2 120.6 | 11 O2 232.0 46.5 114.1 | 12 H 263.0 52.6 112.3
13 O2 256.1 46.1 113.9 | 14 H  265.1 53.1 118.1 | 15 O1 233.9 45.7 125.4
16 H  258.3 54.5 110.3 | 17 O1 252.9 44.7 132.9 | 18 O2 268.5 46.2 122.7
19 O1 293.4 46.0 151.8 | 20 O2 281.9 44.9 139.6 | 21 H 254.4 54.9 120.0
22 O2 255.9 44.8 116.8 | 23 H  265.6 53.7 116.0 | 24 O1 260.9 46.1 119.8
25 H  249.8 53.3 124.3 | 26 O1 265.4 46.4 122.3 | 27 O2 255.5 45.5 111.5
28 O1 262.3 45.2 116.0 | 29 O2 250.7 46.1 123.4 | 30 H 264.9 53.0 118.3
31 O2 258.1 45.1 120.6 | 32 H  266.1 54.1 116.8 | 33 O1 264.1 44.6 120.2
34 H  283.4 54.6 131.5 | 35 O1 277.8 46.5 128.7 | 36 O2 260.4 45.2 121.0
```

Block I (position, arm, wake-ups a second, CPU ms in the window,
footprint MB): O1 0.400 12.3 62.6, O2 0.433 16.6 62.3, H 0.400 17.0 63.6,
O2 0.399 18.7 62.4, H 0.399 17.5 63.6, O1 0.433 14.2 62.5, H 0.400 17.1
63.5, O1 0.366 15.1 62.5, O2 0.400 13.4 62.7, O1 0.433 17.8 62.3, O2 0.466
15.0 62.4, H 0.333 20.4 63.6, O2 0.366 19.6 62.3, H 0.433 11.4 63.5, O1
0.366 17.3 62.5, H 0.366 18.1 63.7, O1 0.399 17.6 62.3, O2 0.399 15.4 62.5,
O1 0.333 18.1 62.2, O2 0.400 14.4 62.4, H 0.366 14.9 63.6, O2 0.466 16.7
62.4, H 0.366 14.8 63.5, O1 0.366 17.1 62.6, H 0.400 18.8 63.6, O1 0.300
17.0 62.7, O2 0.366 16.2 62.6, O1 0.366 16.9 62.5, O2 0.400 16.7 62.3, H
0.433 19.5 63.6, O2 0.399 18.1 62.5, H 0.399 15.3 63.9, O1 0.366 17.5 62.6,
H 0.366 15.1 63.6, O1 0.466 15.8 62.5, O2 0.566 16.7 62.7 (each window
30.03 to 30.04 s).

| clause | m(O1) | m(O2) | m(H) | off | d | twin | range | floor | bound | reads | H above the largest interpreted |
|---|---|---|---|---|---|---|---|---|---|---|---|
| C1 first frame (ms) | 262.55 | 255.70 | 263.95 | 257.45 | 6.50 | 6.85 | 61.40 | 20 | 61.40 | YES | 0 of 12 |
| C2 engine-chosen to runtime-made (ms) | 45.70 | 45.50 | 53.90 | 45.60 | 8.30 | 0.20 | 2.00 | 20 | 20 | YES, above the twins | 12 of 12 |
| C3 idle + interrupt wake-ups a second | 0.366 | 0.400 | 0.399 | 0.399 | 0.000 | 0.034 | 0.266 | 1.0 | 1.0 | YES | 0 of 12 |

**Verdict: YES** (`run1/read.txt`). C2 is a measured cost under its bound:
the JIT's set-up adds 8.3 ms between engine-chosen and runtime-made in
every H launch (52.6 to 55.2 against 44.6 to 46.6), and the first frame
does not show it (d 6.5 against a twin of 6.85). Two clauses read by hand
from the raw lines (the trace's two steps and the probe's two readings,
per launch): C2's H median (53.7 + 54.1) / 2 = 53.9 and C3's H median
(0.399 + 0.400) / 2 = 0.3995, as the reader. Reported, deciding nothing:
CPU in I's window, medians 17.05, 16.65 and 17.05 ms; footprint 62.5,
62.4 and 63.6 MB (H 1.1 MB more); the compile thread at the end of F:
`jit_lowered=0 jit_entered=0 jit_cpu_ms=0.0` in every H launch (an app
that only opens its window compiles nothing in its first two seconds);
at the end of I not read (rule-readings 7; under "Not done").

**The default** (a9384a9): `KajoApplication.hotByDefault` is true on
macOS; a generated app that carries the compiler runs the hot JIT with no
`kajo-jit=` named, and `kajo-jit=off` names the interpreter. Its test,
`AppJitTests.theDefaultIsTheHotJitWhereTheAppCarriesTheCompiler`, failed
before the flip with 2 issues (`run1/default-test-before.txt`) and
passes after (`run1/default-test-after.txt`, 53 tests in 6 suites). The
README, `new-check`'s launch and the round trip's Debug launches use the
default. The rule's two launches are under "Checks by hand".

### Checks by hand on the final code commit

On a9384a9 (13:26:50), each into its file under `~/kajo-scratch/part-b/`
(the file's time beside it):

| check | file (time) | reading |
|---|---|---|
| the app of the head, Debug from clean | `byhand/app/summary.txt` (13:32:15) | exit 0, 0 errors, 0 warnings |
| the rule's "IF YES": no `kajo-jit=` named | same | `engine=jit-hot`, no fallback, no line |
| the rule's "IF YES": `kajo-jit=off` | same | `engine=interpreter`, no line |
| a refused region (`KAJO_COMPILE_REFUSE=1`) | same | `engine=interpreter fallback=refused`, "engine: the default engine is the hot JIT, and its first unit was not made: the code region of 1024 MiB was refused: the test seam refuses it ...", rc 0 |
| the debug dylib turned back on (`ENABLE_DEBUG_DYLIB=YES`) | same | `engine=interpreter fallback=no-lowering`, "no lowering was found (the lowering is not linked into this kajo ...)", rc 0 |
| a hardened copy (ad hoc, `--options runtime`, no entitlement) | same | `flags=0x10002(adhoc,runtime)`, `engine=interpreter fallback=refused`, "... Invalid argument (os error 22) (likely a hardened process ...)", rc 0 |
| twenty quits while compiling (`kajo-jit=all`, `KAJO_JIT_HOLD_US=200000 KAJO_JIT_BATCH=4`, the app quitting at its frames window's end) | `byhand/app/quits.txt` (13:32:15) | 20 of 20 exit status 0, each at 28 or 32 methods lowered (51 to 71 ms of the compile thread's CPU), no crash report before or after |
| `scripts/app-roundtrip.sh mac`, the default | `byhand/roundtrip-hot/roundtrip-mac.txt` (13:34:42) | 0 failures; every Debug launch `engine=jit-hot`, every Release launch `engine=module`; the CLI's compile to the change showing 0.053 s; the live window lowered 401 methods (`jit_entered=1961619`, 665.8 ms of the compile thread's CPU, 2 413 952 bytes of code) and missed 0 frames of 3780; the tools' change written and the rebuilt app starts with it; the Release app does not serve |
| the same with `KAJO_ROUNDTRIP_JIT=kajo-jit=off` | `byhand/roundtrip-off/roundtrip-mac.txt` (13:36:58) | 0 failures; every Debug launch `engine=interpreter`; compile to change 0.052 s; 0 frames missed of 3780 |
| a scratch dmg, ad hoc (`KAJO_SIGN_IDENTITY=- scripts/dist.sh 0.0.114`) | `dist/0.0.114/dist.log`, `sizes.txt` (13:48:02) | the frameworks 41, 40, 39 and 5 s, 0 warnings; `codesign --verify --deep --strict` ok; allow-jit in both copies of kajo and the app; `spctl` rejects, as every ad hoc dmg; the bundled kajo's tests pass, it lowers, the copied checkout's kajo lowers, the signed kajo compiles 1207 methods into memory |
| the new and changed suites under the sanitizer beside twelve loops (`AppJitTests`, `AppProjectTests`, `AppServingTests`, `DistributionTests`, `ShellEngineTests`) | `byhand/tsan/summary.txt` (13:52:32) | 41 tests in 5 suites passed, 0 reports, 12 of 12 loops alive; no margin near its bound (the largest 0.695 of 300 s) |
| `scripts/check-tier-test.sh` (scripts changed; each has its row, `none`) | `byhand/check-tier-test.txt` (13:53:15) | 265 checks, ok (unchanged count) |
| `new-check`'s failing run: the head's project with the debug dylib on (`APP_PROJECT`) | `byhand/nc-broken.txt` (13:55:48) | `macos-debug: FAILED the debug checks`, `FAILED the compiler checks`, `FAILED a debug dylib was made`, `FAILED ... did not compile what it ran` (`fallback=no-lowering`), `new-check: FAILED` |
| the new fixture test on the start's generator (a clone at ac5ac50 with the head's `AppProjectTests.swift`) | `byhand/start-appproject.txt` (13:43:04) | `theMacDebugBuildAloneCarriesTheCompiler` failed with 8 issues (and the two adjusted expectations with 1 each) |
| `AppJitTests` on the start | `byhand/start-appjit-build.txt` (13:43:07) | does not compile: "extra argument 'compiler' in call", "type 'AppEngine' has no member 'appChoice'", "value of type 'KajoAppRunner' has no member 'engineRefusal'" |

### Sizes and times, before and after

Before is ac5ac50's generated Sample built here (`byhand/before-after/`,
13:37 to 13:42) or decision 108's scratch dmg (`~/kajo-scratch/mac-apps-jit/dist/0.0.108/sizes.txt`);
after is a9384a9's.

| part | before | after |
|---|---|---|
| `Prebuilt/` (checkout) | 39 760 KiB | 68 040 KiB |
| `Prebuilt/` in the dmg | 38 284 KiB (0.0.108) | 68 360 KiB |
| `KajoAOT.xcframework`, `KajoAppJit.xcframework` | none | 920 KiB, 68 KiB (macOS 367 008 and 17 672 bytes) |
| `Prebuilt/lib/libkajo_lower.a` | none | 28 078 232 bytes |
| the dmg | 30 014 896 bytes (0.0.108) | 40 555 350 bytes |
| Kajo.app | 90 896 KiB (0.0.108) | 121 872 KiB |
| a generated Debug app (Mac) | 11 592 KiB: stub 40 528, `Sample.debug.dylib` 3 204 064 | 18 728 KiB: `Sample` 10 575 184 |
| a generated Release app (Mac) | 13 852 KiB, binary 6 942 592 | 13 856 KiB, binary 6 945 392 |
| the iOS Release binary | 6 807 088 (the last tier's new-check) | 6 809 872 |
| the Debug app's first frame (ten launches each, alternating, `kajo-launch-report kajo-frames=1`) | median 270.0 ms (245.1 to 299.2), interpreted | median 277.5 ms (259.8 to 300.9), under the default hot JIT |
| the image phase (new-check's `image-phase`) | first Debug 0.18 s, again 0.02, first Release 0.16 (the last tier) | the same, 0.18, 0.02, 0.16 |
| a Debug build from clean (new-check's `macos-debug`) | 7 to 8 s | 8 s; unchanged again 2 s, nothing linked |
| `dist.sh`'s frameworks step | 129 s (0.0.108) | 129 s (the compiler's scheme 5 s) |

### Deviations

- **Two launch trace steps were added before the run**, as the rule's C2
  says to: `engine-chosen` and `runtime-made` (step 2), and
  `did-finish-launching` (step 3), which a generated app's trace lacked
  and which the rule's late launches are told by.
- **The fixture is written by a scratch test**, never committed, and the
  doc says how (step 0).
- **`AppEngineChoice` gained `argument`** (the launch argument the
  fallback's line names), so a generated app's line says `kajo-jit=` and
  the shells' still `jit=`.
- **The Debug frames line carries the engine and the compile thread's
  counters** (`Development`'s frames window): the rule's "reported"
  counters at the end of F come from it.
- **`new-check` evaluates over the protocol on loopback** to make the
  Debug app compile something (the brief: "run something, do not ask for
  the word alone"); it reads the Sample's own token file, as the round
  trip does, into a 0600 targets file it removes.
- **The rule's I row starts its 3 s from the serving line** (the stricter
  reading, `rule-readings.txt`).
- **The simulator Release row now runs `check`** (it did not before),
  so it asserts the same zeros as every Release row.

### Not done

- The compile thread's counters at the end of row I (above).
- A New App from the scratch dmg's own checkout (the round trip ran over a
  `dist.sh checkout` of the head, not over the dmg's copy).
- A device run, a Developer ID signature, notarization: not this part's.

### Not verified

- A person's project in a directory with a space built end to end from
  the Kajo app (the trial built over a checkout path with a space; the
  project's own directory had none).
- Why the round trip's third cold Debug launch read `frames=0 missed=124`
  in its one-second window (`roundtrip-hot`, `debug-launch-3`; its first
  frame was 282.2 ms and every other launch missed 0); seen once.

### Found and not this module's

- `scripts/dist.sh checkout <dir>` fails when `<dir>` has a space: `cp
  $(swift build ... --show-bin-path)/kajo ...` splits the path in zsh
  ("Not a directory"). The Kajo app's own path (Application Support) is
  not built by it; a developer who runs it by hand meets it.

### Open questions

1. Should `dist.sh` be made to work under a path with a space?
   Recommended: yes, as a small follow-up (quote the two command
   substitutions; a test that builds a checkout under such a path costs
   four minutes, so by hand).
2. Is the larger checkout acceptable (the lowering's 28 MB static library
   in `Prebuilt/lib`, the dmg 10.5 MB larger)? Recommended: yes for now
   (the brief's choice 1); a smaller form would be a dynamic library,
   which a developer's own hardened signing would break.

### The tier

`just check --dry-run` on c5476a0 named the Swift tier (16 of 18 files
chose it; the changed scripts each have the row `none`), 8 gates.

**The first run** (`~/kajo-scratch/part-b/check/gates.log`, on c5476a0,
the code of a9384a9): `check-tier done swift failed=1 5103s`. The one
failure was this module's: `tsan-load`'s compiler shard,
`AppServingTests.aDevelopmentBuildServesAtLaunchWithItsStoresToken`, "no
reply to evaluate within 60.0 s". The shard's own order showed the cause:
the serving test opened its session (line 396) and then waited for an
evaluate that hops to the main thread for a view call, while
`AppJitTests.aDebugAppWithTheCompilerRunsTheHotJitAndCompiles`, a
`@MainActor` test in a suite run beside it, held the main thread in its
wait for 53 s; both ended at 1110 s. Forced by hand with
`KAJO_APP_JIT_TEST=nocompiler` (the hot test's wait then runs its whole
60 s): the old form fails the serving test with the gate's own line, the
new form passes it (`byhand/force-old.txt`, `force-new.txt`). Fixed in
c56151c (the wait runs off the main thread, a test file only); the
changed suites passed again under the sanitizer beside twelve loops (41
tests, 0 reports, `byhand/tsan-2/summary.txt`, 15:27:45).

**The second run** (`~/kajo-scratch/part-b/check-2/gates.log`, on c56151c,
the true final commit): `check-tier done swift failed=1 4954s`, every gate
`leftover=0`. Gate times against the last Swift tier's
(`~/kajo-scratch/typing-idle/default/check-4/gates.log`, 9aace07):

| gate | this run | the last tier |
|---|---|---|
| clean-build | 20 s | 20 s |
| swift-test | 532 s | 565 s |
| tsan-load | 3343 s, rc 1 | 3449 s |
| kernel-test | 131 s | 132 s |
| jit-default | 233 s | 231 s |
| linux | 159 s | 160 s |
| apps | 157 s | 157 s |
| new-check | 379 s | 305 s (the two iOS Debug rows and the Debug app's launch with its evaluate) |
| the tier | 4954 s | 5052 s |

Test counts: the compiler shard 250 tests in 49 suites (244 in 48), the
tools phase 41, the VM shard 665; 0 sanitizer reports in every shard.
`apps`: `compiler macos: KajoAOT=994 KajoAppJit=14 lowering=10
lower_entries=8`, `compiler ios:` 0 of each. `new-check`: `macos-debug:
launch (the default) ... engine=jit-hot eval=1 jit_lowered=10
jit_entered=9998`, `new-check: ok`. The margins table has no THIN row and
one PAST row, the failure itself.

**Its one failure is not shown to be this module's.** `tsan-load`'s tools
phase, `DevelopmentAnswersTests.aSavedImageKeepsItsStops`, "no reply to
session.open within 60.0 s" (the target made from a saved image with a
stop standing; the other seven `session.open` waits of the gate took 0.15
to 1.17 s). Under a clause written before any count
(`thin/clause.txt`, 16:33:25): the suite under the sanitizer beside twelve
loops failed 0 of 3 on the head and 0 of 3 on the start (`thin/count.txt`,
16:51 to 17:05, 12 of 12 loops alive each time, 128 s a run). Read: the
test runs a `RunningTarget` over `ShellVM.snapshot`, and the diff touches
neither; a wait with no reply at all is the class of decision 102's
`anErrorWithNoClientStopsAndALaterClientFindsIt` in the same suite (no
reply to `session.open` once, 0 of 3 after). Counted alone it is counted
without the tools phase's load beside it, so the counts say nothing of how
often the gate will fail. The tier was not run again.

The checks by hand ran on a9384a9; c56151c changes one test file, whose
suites were run again by hand under the sanitizer (above) and in the
second tier.

## The main session's check

2026-12-13, on b587d60 (the code of c56151c), under a rule written
before the agent started (`~/kajo-scratch/part-b/verify/rule.txt`,
12:28:29). Files in `~/kajo-scratch/part-b/verify/`.

- **V1, the hand-back against the brief.** Every step, test and bar item
  has a line. Not done, as the agent says: the compile thread's counters
  at the end of row I, New App from a dmg's own checkout, a device.
- **V2, the rule.** `rule.txt` hashes as `rule-hash.txt` says; its time
  (10:57:56) and the agent's readings (12:59:46) are before the first
  launch (13:00:30). No addendum.
- **V3, the verdict, by a reader of the main session's own** (`rd.py`,
  `read-mine.txt`) over the raw launch files: no launch failed or late
  in any arm; C1 d 6.50 against a bound of 61.40 (twin 6.85), C2 d 8.30
  against 20 (twin 0.20, twelve of twelve hot launches above every
  interpreted one), C3 d 0.000 against 1.0 (twin 0.033; the agent's
  0.034). YES on all three, as the agent read. What the reader also
  printed: every hot launch of row F ends `jit_lowered=0`, so the rows
  show the compiler at rest only.
- **V4, the binaries, read by the main session** from its own checkout,
  project and six builds of b587d60 (`v45.sh`, `v45/summary.txt`). The
  Mac Debug executable (`Contents/MacOS/Sample`, 10 575 184 bytes; no
  debug dylib beside it) holds 924 `KajoAOT` symbols, 22 `KajoAppJit`
  and the lowering's eight exported entries. The Mac Release executable,
  the iOS Debug stub and its `Sample.debug.dylib`, the iOS Release
  executable and the same three files of the simulator builds hold 0 of
  each, 0 symbols named `kajo_lower` and 0 strings of the lowering.
- **V5, the launches, by the main session.** The Mac Debug app with no
  `kajo-jit=`: `engine=jit-hot`. With `kajo-jit=off`:
  `engine=interpreter`. With `kajo-jit=hot` and a loop evaluated over
  the protocol on loopback: `engine=jit-hot`, the right answer, `jit_lowered=10
  jit_entered=6859`, no fallback. With `KAJO_COMPILE_REFUSE=1`:
  `engine=interpreter fallback=refused`, its line, exit status 0. The
  Mac Release app with `kajo-jit=hot`: "kajo-jit=refused kajo-jit=hot:
  this app carries no compiler (only a Debug build on the Mac does); it
  runs its native module", `engine=module`, exit status 0.
- **V6, the diff.** No file of a core directory. The generated Swift
  hands the compiler in under `#if DEBUG && os(macOS)`; the template's
  linker flags, `ENABLE_DEBUG_DYLIB: NO` and `KAJO_LOWERING` are in the
  Mac target's Debug configuration only; an iOS-only project's Swift is
  as it was. A compiler reaches an app only as the argument of
  `KajoApplication.main`: no launch argument, request or image method
  hands one in. A nit, not fixed: an unknown mode's fallback line says
  "jit= takes hot, all, product or off" in a generated app too.
- **V7, the tier**, from its files: on c56151c, `failed=1`, every gate
  `leftover=0`, no THIN row and one PAST row (the failure), gate times
  as the agent's table, 250 tests in the compiler shard. The failure is
  read above ("The tier"); the main session adds that it is the second
  no-reply to `session.open` in that suite (decision 102's the first).
- **V8, sizes**, from a listing of the main session's checkout:
  `Prebuilt/` 68 036 KiB (the agent's 68 040), of which `lib/` 27 420
  KiB; the Debug app 18 728 KiB, the Release app 13 856. Tried once, on
  a copy: `strip -S` takes `libkajo_lower.a` from 28 078 008 to
  11 025 448 bytes with its eight entries still defined; whether an app
  links and runs with it was not tried.
- **V9.** The doc's hunks are one, after the brief's last line, and the
  brief's text is unchanged. No process of Kajo alive, the tree clean,
  no secret-named value and no copy of the Sample's token in a kept
  file, nothing of Kajo newer than the run under the real `Application
  Support` but the Sample's own token file.
- **Not verified by the main session:** the twenty quits, the scratch
  dmg, the round trips and the debug-dylib and hardened fallbacks (the
  agent's files were read, the runs not repeated); the step 1 trial
  over a path with a space; the fixture against the generator beyond
  the tier's own test; the agent's test code line by line beyond
  `AppJitTests`.
