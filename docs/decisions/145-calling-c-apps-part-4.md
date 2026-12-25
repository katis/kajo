# 145. Calling C from apps, part 4: a generated app's iPhone and iPad builds call C

2026-12-25. Brief and as built: `docs/modules/ffi-apps.md` ("Part 4" and
"As built, part 4"). Built by a build agent from 98084a55 (9708ed21 a
library's name, 2dfc07ea the generated project, the frameworks and the
gate, bb353761 the weekly device piece, dd2a0452 the kernel's comment,
58d57155 as built, d56c9fe5 a cell of `docs/STATUS.md`), verified by the
main session under a rule written first
(`~/kajo-scratch/ffi/apps/part4/verify/rule.txt`).

## What is not met, first

 - **The iPad was not used.** `devicectl` listed it "unavailable" at both
   looks. Every launch of the part is the iPhone 13 Pro's. The weekly
   run launches the app on the iPad when it is attached; its first
   reading is 2026-12-28.
 - **Two commits do not pass on their own.** 58d57155 fails
   `InvariantsTests` (backticks round `<errno>` in a cell of
   `docs/STATUS.md`; d56c9fe5 is the fix), and 2dfc07ea adds
   `scripts/foreign-probe.sh` one commit before its row in
   `scripts/check-tier.sh` (read, not run). The head passes both. A
   bisect that lands on either will read a failure that is not its own.
 - **The build agent's fast gate ran on dd2a0452**, two commits of docs
   below the head. The main session ran it again on the head (below).
 - **`new-check` took 555 s in the agent's run and 558 s in the
   main session's**, of the 600 a short gate may take (513 at part 3):
   it builds four more iOS products and one of them again with `NO`.
   The next thing added to it takes it out of the short tier.
 - **The Sample is left installed in the mini's simulator "iPhone 17"**,
   shut down. The build agent's harness refused its removal and the main
   session did not remove it by hand. No gate launches in a simulator.
   About 1.4 GB of the agent's builds are left under
   `~/kajo-scratch/ffi/apps/part4/` for the same reason.
 - **A path to a library works in Debug and seldom in Release**, as on
   the Mac: in Release the path is a file name of its own and its
   binding has to be in the table under that name.
 - **A project made before this part has no iOS lines.** Its iOS Release
   app says the setting is off, also when it is `YES`.
 - Debug's words for a library that is not there hold the loader's whole
   list of places, over 500 characters on the iPhone.
 - Not tried on a device: `<mainThread>`, a span, `<errno>`, an archived
   build, the App Store. The words of an iOS app with the setting off are
   tested on the Mac alone.

## Expected results that changed

 - The generated project's fixture
   (`Tests/KajoCompilerTests/Fixtures/app-project/Sample/`), all in
   2dfc07ea: `project.yml` (what the setting turns on moved from the Mac
   target to the project; the table's path has the platform in it; the
   iOS target gains the condition, the link variables, the `KajoForeign`
   product and the build phase), `Sources/App.swift` (a Debug call that
   hands the engine without the compiler), `scripts/build-foreign.sh`
   (the platform in the path, the simulator's target suffix),
   `scripts/build-images.sh` (a comment), `README.md` (the item on
   calling C).
 - What `new-check` wants of the `YES` project's iOS products: `ffi=5
   KajoForeign=22`, with `table=1` in Release and 0 in Debug (all 0
   before).
 - The test of the iOS refusal's words is gone with the words; FFI-29
   and FFI-30 are reworded (every build, not the Mac's alone).
 - No golden checksum moved and the kernel's list of bindings is as it
   was; the kernel's one changed line is a comment.

## What was decided

 - **A library's name on an Apple system is the Mac's.** `<library: 'z'>`
   is `libz.dylib` on the iPhone, the iPad and the simulator, and the
   `macOS:` name of the three-name form is theirs too. The pragma has no
   `iOS:` form (a question below).
 - **One function says the name, for a system given as a value**
   (`foreignLibraryFile(_:on:)`, `ForeignSystem`): the VM asks for the
   system it runs on, `kajo foreign-table` for its target's, so the
   table a Mac writes for an iPhone holds the names the iPhone's VM will
   ask for (FFI-34).
 - **The setting covers every target.** `KAJO_FOREIGN: YES` links the
   engine into the iOS builds too; Debug finds a function by name,
   Release through its table alone, which lies in the app's own
   executable on a device and in the simulator. The checkout's
   `CFFI` and `KajoForeign` frameworks have the three slices.
 - **A library the iOS SDK lacks is refused by the build step**, by
   name; a missing function fails the link with its method's name.
 - **The weekly run launches an app that calls C on each attached
   device** (`scripts/foreign-device.sh`, gates `foreign-iphone` and
   `foreign-ipad`, after the matrices), and installs the plain Sample
   again whatever failed. It is in no fast and no nightly gate.
   `docs/PROCESS.md` names the script among those that may drive a
   device (the agent's edit; it follows from the brief's item 8).
 - The comment of `Foreign class>>isAvailable` says a Release app calls
   its table's functions.

## What the main session checked

 - Scope: no `AGENTS.md`, `docs/PLAN.md`, `docs/OPEN.md`, checksum or
   kernel code in `98084a55..d56c9fe5`; the two commits after dd2a0452
   are docs.
 - The agent's kept files: `check/gates.log` on dd2a0452, 15 gates each
   `rc=0 leftover=0`, `check-tier done fast failed=0 2596s`, the five
   `EXPECTED RESULTS CHANGED` lines all of the fixture;
   `check-device/gates.log`, `foreign-iphone rc=0 288s`.
 - The device lines, both runs (`foreign-iphone.txt`,
   `check-device/foreign-iphone.txt`): Debug `whyNot=[nil]`, a pid,
   `crc32=[891568578]`, `no function 'kajo_no_such_function' in the
   library ''`; Release the same with `the function
   'kajo_no_such_function' is not in this app's table`, on the native
   module; no frame missed; the plain Sample installed again as the last
   step. The probe's zlib class names `libz.so.1` for Linux, so the
   Debug launch finding `crc32` by name is the iPhone asking for the
   Mac's name.
 - The core's change, read: one function decides a name and both readers
   call it; the system the VM runs on is fixed at compile time; nothing
   on a call's path changed.
 - Its own run of `ForeignTableTests`, `AppForeignTests`,
   `AppProjectTests` and `InvariantsTests` on the head: rc=0, 30 tests;
   the three systems' names printed as the table above says
   (`verify/own-tests.txt`).
 - Its own `just check` on the head d56c9fe5 (`verify/check/gates.log`):
   15 gates, each `rc=0 leftover=0`,
   `check-tier done fast failed=0 2354s`; `new-check` 558 s.
 - No new private fact in the diff: the team's identifier in the new
   script is the one `scripts/new-check.sh`, `scripts/app-roundtrip.sh`
   and the shells' projects already hold, and the iPhone's identifier in
   `scripts/check-tier.sh` was there.

## Questions for the owner

 1. Should the library pragma get an `iOS:` form? Recommended: no, until
    someone meets a library whose file differs between the Mac and iOS.
    Until then such a library needs a class for each system. Yes is a
    second pragma form in the kernel's `Foreign`, in both readers, the
    author's page and tests; the image's format would not change (the
    agent's reading).
 2. Should Debug shorten the loader's message for a missing library?
    Recommended: no; the long form says where the loader looked.

## Not verified

 - Anything on the iPad.
 - The weekly script's changed device loop with a device: its no-device
   path ran, and the gate ran by itself. First on 2026-12-28.
 - `tsan-load`, `seeded`, `soak` and the other gates left to the night
   on this code: the night of 2026-12-26.
 - What the App Store makes of libffi in an app. Known: the iOS Release
   app holds none of libffi's closure code, and beside the table's
   functions its link binds `abort` and `__error` more than a `NO`
   build. Nothing was submitted.
 - The agent's `manual/` builds, its simulator launches and its `nm` and
   `otool` readings beyond what `new-check` asserts are the agent's.
