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
