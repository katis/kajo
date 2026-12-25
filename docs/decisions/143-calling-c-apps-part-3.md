# 143. Calling C from apps, part 3: a Release app calls the functions its build bound

2026-12-25. Brief and as built: `docs/modules/ffi-apps.md` ("Part 3" and
"As built, part 3"). Built by a build agent from 1fdd72c2 (74d4b27a the
hung test's lines, e8bebe5b the VM's rule, 58d4200f `kajo foreign-table`,
fe01415c the generated project and the gate, e7f6b502 a count and the
doc, aaf7596a the gates as run), verified by the main session under a
rule written first (`~/kajo-scratch/ffi/apps/part3/verify/rule.txt`).

## What is not met, first

 - **The protocol gates on e7f6b502 read `failed=1` once.** `tsan-load`
   was `rc=1` with no sanitizer report: two tests of the compiler's
   bundle, each in its broken case alone, answered as the fixed rule
   would (`check-protocol/tsan-load.txt`).
   - `ForeignAwayFollowupTests.withTheSparesUsedUpTheWatcherSleeps`,
     `broken: true`: the watcher looked 0 times in the counted second
     where over 100 are wanted, with `sparesExhausted=1` (a passing run
     reads about 550).
   - `ForeignFastWayTests.aReadingOfACallIsOfOneCall`, `broken: true`:
     the reading named `kt_hold` where `kt_count` is wanted.
   - Counted by the build agent under a rule written first
     (`thin/rule.txt`, `thin/count.log`): under twelve loops and the
     sanitizer 20 of 20 on this code and 20 of 20 on 1fdd72c2. The whole
     gate once more was `rc=0` (`check-tsan2/gates.log`).
   - The cause is not known. The switches reach the VM by one plain path
     (`foreignShell` makes a `ForeignConfig` for each shell and caches
     nothing; read by the main session), so "the switch was lost" has
     nothing under it. Leads, not shown: the first test counts over a
     second of the clock; the second pins its reader to the worker that
     held the call and not the worker that writes the next record, so a
     Process that came back on another worker would read as it did.
   - `seeded`, `model-check` and `soak` were `rc=0`.
 - **A wrong library is not always found out.** A class that names one
   library and binds a function another linked library holds builds, and
   the app calls the other library's function (`manual/elsewhere.log`:
   `sqlite3` named, zlib's `adler32` called). The table says a function
   exists, not whose it is. A library that does not exist at all is
   refused by the build step.
 - **A project made before this part has no table.** Its Release app
   hands no engine and says the setting is off, also when it is `YES`.
   The remedy is a new project or the lines of the fixture's diff.
 - **An app cannot bind `malloc`, `free` or `memcpy` from a library of
   its own**: the kernel's `LibC` binds them from the process, and a link
   binds a name once. The build refuses and names both.
 - Not tried: an iPhone (part 4), the hardened runtime, an archived or
   App Store build, the dmg, `<mainThread>`, `<errno>` and buffers other
   than `crc32`'s in a Release app, a framework's link request in a
   generated app (a unit test and trial T4 only), a stripped binary.
 - `ForeignAwayTests.twoProcessesMeetInC` (142) did not hang in any gate
   of the part. It now prints a line before each entry into the VM.

## Expected results that changed

 - The generated project's fixture
   (`Tests/KajoCompilerTests/Fixtures/app-project/Sample/`):
   `project.yml` (the frameworks' and the condition's lines moved from
   the Mac target's Debug configuration to the target; Release names the
   table's object; one new build phase), `Sources/App.swift` (a Release
   build hands the engine), `scripts/build-foreign.sh` (new),
   `scripts/build-images.sh` (a release image is built with
   `--test-classes`), `README.md`.
 - `Tests/KajoCompilerTests/Fixtures/foreign-table/kernel-bindings.txt`,
   new: the kernel's 13 bindings by the test-class rule, 4 kept (`LibC`)
   and 9 left out (`ErrnoProbe`, `ForeignNoLibrary`, `LibZ`,
   `MainThreadProbe`).
 - Counts inside gate scripts, which the dry run does not name: the
   lowering's entries in a Mac Debug app and the Mac shell are 9, were 8
   (`scripts/new-check.sh`, `scripts/apps-check.sh`); the checkout's
   `kajo` exports 3 of them, was 2, and the static library holds 9, was
   8 (`scripts/new-check.sh`, `scripts/dist.sh`). The products link the
   lowering whole, so they carry the table's writer and never call it.
 - The words of the iOS refusal (a text test).
 - No golden checksum moved; no kernel file changed; the image's format
   is the same.

## What was decided

 - **A release image finds a C function in its host's table and nowhere
   else** (FFI-32). It opens no library and looks up no symbol by name,
   whatever names a running program makes. The broken variant
   `releaseFindsByName` is the last test switch (FFI-31).
 - **The table is made by the build from the release image**: `kajo
   foreign-table` lists the methods with primitive 173 and writes one
   object through the lowering's writer (`lower/src/foreign.rs`): a
   16-byte entry a function in `__DATA_CONST,__kajo_ffi`, marked used,
   and the link requests inside the object. No compiler runs in an app's
   build and no project file changes with a binding.
 - **The owner's "Leave them out"**: the table takes no binding of a
   test class (FFI-33). A test class inherits from `TestCase`, or its
   file lies in the directory `Tests` of its package. A release image
   holds no sources, so the image's build writes the names beside it
   (`kajo build-image --test-classes <file>`).
 - A function that does not exist fails the link, which names it and the
   method that binds it. A library that is not where the linker looks,
   and one function bound from two libraries, are refused by the build
   step, by name.
 - The host reads the table out of its own binary and hands names and
   addresses in `ForeignConfig.libraries`; no new field was needed and
   no oop crosses.
 - A host's refusal needs no engine: `KajoApp`'s stand-in engine (140)
   is gone.
 - `foreignCall` lost its test of a release image (three loads and a
   branch): a binding that is not in the table is never resolved, so
   there is nothing to call. No price was measured and none is claimed.

## What the main session checked

Under the rule, written before the runs:

 - Scope: no `AGENTS.md`, `docs/PLAN.md`, `docs/OPEN.md`, no kernel file,
   no golden checksum in the diff. aaf7596a after e7f6b502 is one doc.
 - From kept files: the fast gate on e7f6b502 `failed=0`, 12 gates, each
   `rc=0 leftover=0` (`check2/gates.log`); the protocol gates as above.
 - The core change read: one call of `NativeLoading.librarySymbol` in the
   core, in the branch a release image does not take; `mayCall` still
   guards the call; the switch is read on the resolving path only.
 - `ForeignReleaseTests` and `ForeignTableTests` alone: `rc=0`, 8 tests
   (`verify/release-table-tests.txt`). With the rule: `getpid` "is not
   in this app's table", also through a library the program names while
   it runs; with the variant: the pid. A release image compiles no new
   binding (`InstallForbidden`) and a pragma's name is read-only.
 - `just check --only new-check`, run by the main session: `rc=0`, `failed=0`, 511 s on
   aaf7596a (`verify/newcheck/`). The `YES` Release app launched and
   printed `whyNot=[nil] getpid=[pid] crc32=[891568578]` and, for its
   test class's binding, "the function 'kajo_no_such_function' is not in
   this app's table"; the build that must fail ended with `exit=65` and
   the linker's line; the `NO` Release app reads `ffi=0 KajoForeign=0
   table=0` and says the setting is off.

## Questions for the owner

 1. Should the build check, after the link, that each function came
    from the library its binding names? Recommended: not until someone
    meets it.
 2. May an app bind `malloc`, `free` or `memcpy` from a library of its
    own? Recommended: no; the build refuses with its reason.

## Not verified

`tsan-load` and `soak` were not run again by the main session (the night
runs them on the pushed head). The agent's counts under load, its `nm`
and `otool` readings beyond what `new-check` reads, the manual builds
under `manual/` and the disassembly are the agent's.
