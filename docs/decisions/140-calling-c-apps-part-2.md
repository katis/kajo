# 140. Calling C from apps, part 2: a generated app's Mac Debug build calls C

2026-12-24. Module: `docs/modules/ffi-apps.md` ("Part 2" and "As built,
part 2"). Built by a build agent from c95b6290 (b56d41bd the prebuilt
frameworks, 42249a42 the setting and the hand-over, 504f0b24 the gate and
the docs), verified by the main session under a rule written first
(`~/kajo-scratch/ffi/apps/part2/verify/rule.txt`). The owner's answers of
2026-12-23 decide the shape: a Debug app looks a function up by name; it
says it may call C by a setting in its project, off by default; Mac
first.

## What is not met, first

 - Expected results changed, by name:
   `Tests/KajoCompilerTests/Fixtures/app-project/Sample/project.yml`
   (the setting `KAJO_FOREIGN: NO`, the Mac Debug configuration's flags
   and condition, the `KajoForeign` product with `link: false`),
   `Sources/App.swift` (the import and the hand-over under the
   condition) and `README.md` (one item). No ceiling or count was raised.
 - With `YES`, everyone who holds the app's pairing token can call any C
   function as the developer, while the app serves. That is what the
   setting means, and the generated README and `project.yml` say it.
 - No iOS app was launched (its refusal is tested as text), and the `YES`
   Release app was built and read, not launched (the refusal of a release
   image with the engine handed is a unit test).
 - A project made by an earlier `kajo new` has no such setting; over a
   new checkout its refusal names a setting its `project.yml` lacks.
 - `KajoApp` hands a stand-in engine with its refusal, because the VM
   says a host's refusal only when an engine was handed. A comment in
   `Sources/KajoVM/Foreign/ForeignEngine.swift` still says no app hands
   one. Both wait for the next change of the core.
 - Not verified: the dmg with the two new frameworks (its signing step
   loops over every framework and was not run); first-frame times with
   the setting on; a `YES` app under the hardened runtime; an app closed
   while a call is in C.

## What was decided

 - `kajo new` writes `KAJO_FOREIGN: NO`. With `YES` (in `project.yml`, or
   on one `xcodebuild` line) the Mac Debug build links `KajoForeign` and
   `CFFI` from the prebuilt Kajo and hands the engine to
   `KajoApplication.main`, as the compiler is handed. Functions are found
   by name.
 - The build alone decides (FFI-30): no argument, no environment and no
   request of a session's client turns calling C on. Any value but `YES`
   is off.
 - `Foreign whyNot` and every refused binding say what to do: the
   setting by name in a `NO` build; "a release image calls no C"; on iOS
   that the Mac's Debug build can.
 - The two frameworks are built for the Mac only, the C at `-O2` as
   SwiftPM builds it for `kajo`; `KajoForeign` imports `CFFI` internally,
   and `scripts/dist.sh` stops if its interface names it. An iOS-only
   project does not get the setting.
 - `new-check` builds a second generated app under a path with a space,
   sets `YES` as a developer does, launches it and reads `getpid` and
   `crc32` of the system's `z` over the protocol; the first app's three
   refusals name the setting. `Sources/CFFI/` and `Sources/KajoForeign/`
   owe `new-check` in the fast gate.

## What was measured

 - The fast gate on 504f0b24: `failed=0` in 1995 s, ten gates;
   `new-check` 496 s (396 before), its second project 91 s.
 - Mac Debug `YES`: 11 064 144 bytes, `ffi=5 KajoForeign=22`; the same
   project `NO`: 10 994 080, 0 and 0: 70 064 bytes. Every other product
   of both projects reads `ffi=0 KajoForeign=0`. 0 warnings.
 - The `YES` app answered `whyNot=[nil] getpid=[pid] crc32=[891568578]`.
 - The main session: no file of the core, the kernel or the lowering in
   the diff; `AppForeignTests` alone, 4 of 4; the gate's lines and counts
   read from its file; the fixture's diff read line by line; the agent's
   variant that reads a launch argument fails `onlyTheBuildTurnsCallingCOn`.
