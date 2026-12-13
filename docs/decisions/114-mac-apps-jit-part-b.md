# 114. A generated app's Debug build on the Mac carries the compiler and runs the hot JIT (the Mac apps under the hot JIT, part B)

2026-12-13. Built by a build agent from ac5ac50 (commits cce7458,
2030d4f, 8be6469, e080f62, a9384a9 the last commit of the product's
code, c5476a0, 3d71f05, c56151c the final code commit, which changes one
test file, 6a561a6, b587d60), verified by the main session with a
reader, a build and launches of its own while the owner was away. The
brief and what was built are `docs/modules/mac-apps-jit-part-b.md` ("As
built", "The main session's check"). Before it: decision 108 (part A,
the Kajo app carries the compiler) and decision 113 (the Kajo app's
default is the hot JIT).

An app made with `kajo new` now links Kajo's compiler in its Mac Debug
build and runs its methods under the hot JIT there. The launch argument
`kajo-jit=off` runs them interpreted (`kajo-jit=hot|all|product|off`).
Every Release build and every iOS and simulator build holds none of the
compiler and runs as it did.

## What is not met, said first

- **The tier reads `failed=1`** (the Swift tier, 4954 s on c56151c;
  every gate `leftover=0`). One test of the loaded sanitizer gate's
  tools phase failed, `DevelopmentAnswersTests.aSavedImageKeepsItsStops`:
  no reply to `session.open` in 60 s. Under a clause written before the
  count it failed 0 of 3 on the head and 0 of 3 on the start, alone
  beside twelve loops; the diff does not reach its path; the tier was
  not run again. This is the second test of that suite to get no reply
  at all to a `session.open` on a target with a stop standing (decision
  102's was the first, at 30 s). Twice in one suite is a pattern, and
  its cause is not known.
- **The first tier failed on the module's own test** and was run again.
  The new hot test waited on the main actor for 53 s while a serving
  test beside it needed the main thread for a view call; fixed in
  c56151c (the wait runs off the main thread), forced both ways by hand.
- **The rule's rows could not show what the default does to an app at
  work.** In row F the hot arm lowered 0 methods in all twelve launches:
  the Sample does nothing hot in its first second. So the YES says that
  carrying and starting the compiler costs an idle app little (8.3 ms of
  set-up in every hot launch, nothing in the first frame beyond the
  twins, no wake-up more). What the JIT does once the app runs code is
  in no clause; the round trip, where the live window lowered 401
  methods, is reported and decides nothing. The rule was the main
  session's.
- **The rule's app was built on e080f62**, the head at the time of the
  run, two code commits before the final one; a9384a9, the flip the YES
  asked for, changes the default's constant, its test and texts. The
  two launches the rule's "IF YES" names ran on a9384a9's app, and the
  main session's own launches on b587d60's.
- **Block F ran beside a busy system** (the load average 2.07 at its
  start and 11.35 at its end: Spotlight and the photo analysis). No
  launch failed or was late, and the interpreted arms' own range, 61.4
  ms, is C1's bound: C1 could hardly have read NO.
- **C2 is a measured cost under its bound**: the set-up adds 8.3 ms
  between `engine-chosen` and `runtime-made`, 12 of 12 hot launches
  above every interpreted one; the bound is the floor, 20 ms.
- **The checkout and the dmg grow.** `Prebuilt/` 39 760 to 68 040 KiB,
  of which the lowering's static library is 28 078 232 bytes; the dmg
  30.0 to 40.6 MB; a generated Debug app 11 592 to 18 728 KiB (one
  executable where there were a stub and a debug dylib). Said, not
  capped (the brief's fifth choice).
- **A generated Mac Debug build has no debug dylib** (`ENABLE_DEBUG_DYLIB:
  NO`): with it the lowering lands in `Sample.debug.dylib`, where the
  compiler does not look, and the app falls back (`fallback=no-lowering`,
  shown). What Xcode's previews or its other tools lose without the
  debug dylib is not read.
- The compile thread's counters at the end of row I are not read (the
  launch ends by a signal).
- `scripts/dist.sh checkout <dir>` fails when `<dir>` has a space (found
  by the agent, older than the module, not fixed). The generated project
  itself builds over a checkout path with a space, as the Kajo app's
  copy under `Application Support` has.
- Not done: New App from a dmg's own checkout; a device; the Developer
  ID signature and notarization (the owner's).

## What the rule read

`~/kajo-scratch/part-b/rule.txt` (sha256 b06eb83f..., written 10:57:56,
before the agent started; the agent's readings of its clauses 12:59:46;
the first launch 13:00:30). One Debug build of the generated Sample,
arms O1 and O2 `kajo-jit=off` and H `kajo-jit=hot`, twelve rounds
rotated, a warm-up first. No launch failed or was late in any arm.

| clause | m(O1) | m(O2) | m(H) | d | twin | range | bound | reads |
|---|---|---|---|---|---|---|---|---|
| C1 first frame, ms | 262.55 | 255.70 | 263.95 | 6.50 | 6.85 | 61.40 | 61.40 | YES |
| C2 engine chosen to runtime made, ms | 45.70 | 45.50 | 53.90 | 8.30 | 0.20 | 2.00 | 20 | YES, above the twins |
| C3 idle wake-ups a second | 0.366 | 0.400 | 0.399 | 0.000 | 0.033 | 0.266 | 1.0 | YES |

The verdict is YES, so `KajoApplication.hotByDefault` is true on macOS:
a generated Debug app that carries the compiler runs the hot JIT with no
`kajo-jit=`. Reported beside it: over row I's 30 s the process used 17.0,
16.6 and 17.1 ms of CPU (O1, O2, H) and its footprint was 65.6, 65.5 and
66.7 MB.

## Built

- **KajoApp**: `KajoApplication.main(_:development:compiler:)`;
  `KajoAppRunner(compiler:)` with `arguments`, `environment` and
  `engineRefusal`; `AppEngine.appChoice` reads the last `kajo-jit=`;
  `AppEngineChoice.argument` names the argument in a fallback's line;
  `KajoApplication.hotByDefault`; the start line `mode=app run=engine
  build=<debug|release> engine=<e>[ fallback=<word>]`; the trace steps
  `did-finish-launching`, `engine-chosen` and `runtime-made`.
- **KajoAppDevelopment**: a Debug app's frames line ends with the engine
  and the compile thread's counters.
- **The generator**: for the Mac target's Debug configuration only,
  `ENABLE_DEBUG_DYLIB: NO`, `KAJO_LOWERING` (the checkout's
  `Prebuilt/lib/libkajo_lower.a`), the two frameworks and the lowering
  force-loaded with its eight entries kept; the product `KajoAppJit` as
  `link: false` on the Mac target; the generated Swift hands the
  compiler in under `#if DEBUG && os(macOS)`. An iOS-only project's
  Swift is as it was.
- **`scripts/dist.sh`** and `dist-frameworks.yml`: `KajoAOT` and
  `KajoAppJit` as prebuilt frameworks for macOS alone (the scheme
  `KajoFrameworksMac`), the lowering's library in `Prebuilt/lib/`, the
  package's product `KajoAppJit`.
- **`scripts/new-check.sh`**: the Mac Debug product is one executable
  that holds `KajoAOT` and `KajoAppJit` symbols and the lowering's eight
  entries and, launched with no `kajo-jit=`, lowers and enters a loop
  evaluated over the protocol with no fallback; every Release row and
  the iOS Debug rows (a device and a simulator, built again) hold none
  of it. **`scripts/app-roundtrip.sh mac`** checks each launch's engine
  (`KAJO_ROUNDTRIP_JIT`).
- **Tests**: `AppJitTests` (five; the broken variant
  `KAJO_APP_JIT_TEST=nocompiler` by hand fails three of four),
  `AppProjectTests.theMacDebugBuildAloneCarriesTheCompiler`.

## The main session's check

Under a rule written before the agent started
(`~/kajo-scratch/part-b/verify/rule.txt`); the whole of it is in the
module's doc. In short: the main session's own reader over the raw
launch files gives the same three readings and the same YES; its own
checkout, project and six builds of b587d60 show the compiler in the
Mac Debug executable (924 `KajoAOT` symbols, 22 `KajoAppJit`, the
lowering's eight entries, no debug dylib) and none of it in the Mac
Release executable or in any file of the iOS and simulator builds; its
own launches read `engine=jit-hot` with no `kajo-jit=`,
`engine=interpreter` with `kajo-jit=off`, ten methods lowered and 6859
entries into compiled code for a loop evaluated over the protocol,
`fallback=refused` with its line and exit status 0 under the refusing
seam, and a Release app that answers `kajo-jit=hot` with one line and
runs its native module. The diff touches no core directory. Tried once
on a copy: `strip -S` takes the lowering's library from 28.1 to 11.0 MB
with its entries kept; not tried in a link.

## Decided

By the main session, and the owner may reverse each:

- Recorded with the tier as it read. The failed test's failure line is
  made to say where the target stood, and the path is read for a lock a
  stopped Process can hold, as step 0 of the next core module.
- The default stays on: a generated Debug app on the Mac runs the hot
  JIT, and `kajo-jit=off` is the way back.
- The agent's two questions: `dist.sh checkout` under a path with a
  space is fixed in the next module's step 0; the larger checkout is
  accepted for now. Stripping the lowering's
  library's debug symbols is tried in the same step.
- The brief's five choices stay as built (two more prebuilt frameworks
  and the lowering's static library; no debug dylib in a generated Mac
  Debug build; the argument `kajo-jit=`; the default by the rule; the
  growth said, not capped).
- Next is inlining (ADR 0016), part 1a, the protocol
  (`docs/modules/inlined-sends.md`).

## Not verified

- The agent's by-hand runs (twenty quits, the scratch dmg, the two round
  trips, the debug-dylib and the hardened fallbacks) were read from
  their files, not repeated.
- Why `session.open` got no reply, and whether this failure and
  decision 102's share a cause.
- What Xcode's own tools lose in a Mac Debug build with no debug dylib
  (previews; the Sample has none).
- A project made by the Kajo app's New App and built over its copied
  checkout, end to end.
- An app at work under the default beyond the round trip and one
  evaluated loop: no frames row and no memory row under load.
- A project generated before this module, built against the new
  checkout (read in the code only: the compiler's argument defaults to
  none, so it runs as it did).

## For the owner

Nothing blocks. Two things to know: a project made with `kajo new`
before this module keeps its old `project.yml` and carries no compiler
until it is generated again (read in the code, not built); and a
generated Mac Debug build is now one executable with no debug dylib.
