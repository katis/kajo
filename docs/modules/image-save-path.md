# Where an image may be saved

Brief, 2026-12-12, by the main session while the owner was away, from a
reader's facts (`~/kajo-scratch/image-save-path/facts.md`, 107 facts
read at 508a778; each has a file and a line). The owner, 2026-12-12, on
the question whether the host should decide where a save may write:
"The image file path should be limited and follow standard OS
conventions" (decision 108).

The main session's reading of that sentence, which the owner may
correct: a program in the image gives at most a file name and never a
folder; the host decides the folder; the folder is the system's place
for an app's data; anything that tries to leave the folder is refused
as a value. This is the shape of the project directory (decision 31)
and of the pairing token: what the less trusted side used to hand the
host, the host now owns.

## Where things stand (from the facts)

- Primitive 142 (`savePrimitive`) takes nil or a String or Symbol. A
  String is a path, written as it is with one Foundation call: no check
  of its components, no link handling, relative paths accepted, in a
  release image and in a serving target alike (facts 3, 5, 39, 41, 45,
  46). nil hands the bytes to the host (fact 6).
- The save happens before the file is written and is counted even when
  the write fails (facts 4, 8). The kernel's one error text covers every
  cause (fact 48).
- No Smalltalk or kasm code passes a path: every sender passes nil
  (facts 13 to 16). Three Swift tests pass one, each under the temporary
  directory: two through `ShellVM.snapshot(to:)`, one as source through
  `evaluate` (facts 17, 19, and section G).
- The host's own save, `ShellVM.snapshot(to:)`, goes through the image's
  method with a String path; its only callers are those two tests
  (facts 18, 19).
- Nobody takes a `snapshot: nil` image in a `ShellVM` host: up to eight
  images stay in memory (facts 20, 21). `kajo run --snapshot-to` takes
  them in `Headless.run` and writes the person's own path with host code
  (fact 23).
- No protocol request and no menu item saves; over the protocol the only
  way is `evaluate` (section A, "The development protocol and the
  developer UI").
- The file primitives of module 8e already confine a write to a
  directory the host named: `sourcesPath` and `writeTemporary(beside:)`
  over `PlatformFiles` (a temporary file created exclusively without
  following a link, then a rename), on Darwin and Linux (facts 51 to 56,
  section F).
- Standard places today are two forms on the Mac, `Application
  Support/Kajo` for the Kajo app and `Application Support/<bundle
  identifier>` for the token, and the container's Application Support on
  iOS; the command-line `kajo` has `~/.kajo/targets` and nothing else;
  no code reads an XDG variable (facts 58 to 68).
- Primitive 142 is in a core directory; the hosts are not (section H).

## What is built

**1. The image gives a name.** Primitive 142's argument is nil, as
today, or a file name: one path component of valid UTF-8, 1 to 255
bytes, with no `/` and no NUL, not `.` or `..`, not starting with `.`.
Anything else is refused before anything is saved. A refusal is a value
the kernel turns into an Error that says which rule refused (the make
primitive's way), never a trap and no longer one text for every cause.

**2. The host owns the folder and the write.** The primitive writes no
file. With a name it hands the name and the bytes to the host, through
one host hook called as the blocking hooks are, and answers what the
host answered. A host that set no folder refuses a name ("this host
gives no place to save"). The host writes with the confined write that
exists (a temporary file beside the target, created exclusively without
following a link, renamed over it), into its folder and nowhere else;
the folder itself is made by the host when it sets it, and a folder
whose last component is a link is refused. A save of the same name
replaces the file. If the agent finds the hook costs more core change
than a confined write inside the primitive (the directory a setting the
host gives, as `--sources` is), it builds that instead and says why;
either way no path from the image is ever joined to anything but the
host's folder.

**3. Each host's folder, by the system's convention.**

| host | folder |
|---|---|
| the Kajo app (product mode) | `<support>/Images`, where `<support>` is its existing `Application Support/Kajo` (`KAJO_SUPPORT_DIR` in tests) |
| a generated app on the Mac | `Application Support/<bundle identifier>/Images`, found through `FileManager.urls(for:in:)` |
| a generated app on iOS, and the iOS shell | `Library/Application Support/Images` in the app's container |
| `kajo run`, `kajo test` and a serving `kajo` | `--saves <dir>` when given; else the user's data folder: `~/Library/Application Support/kajo-cli/Images` on the Mac, `$XDG_DATA_HOME/kajo/images` or `~/.local/share/kajo/images` on Linux |
| the shells' measuring modes (`mode=tests`, `scenario`, `golden`, ...) | none unless `saves=<dir>` is given: a name is refused |

One function a system decides the default folder, outside the core, and
a test reads it on both systems. The folder is made on the first save,
not at launch (a host that never saves leaves no empty folder).

**4. The image may ask.** `Smalltalk saveDirectory` answers the host's
folder as a String, or nil where the host gives none (a primitive that
reads the host's value, as the image may ask which project directory it
has). `Smalltalk snapshot:` keeps its name and its answers.

**5. The host's own save.** `ShellVM.snapshot(to:)` no longer passes a
path through the image: it asks the image to save with nil, takes the
bytes and writes them itself (the host's own path is the host's
business). `ShellVM` gains the accessor for saved images that
`Headless.run` has, so a `snapshot: nil` in an app is something the host
can take, and the hosts that never take one drop the bytes instead of
keeping eight images.

**6. The count.** `snapshots` counts saves made; say so in the doc, and
add a counter of saves written and of saves refused, on the run line.

## Tests, first

Each fails on the start or has a broken variant.

- The refusals, as a table over the primitive: an absolute path, a
  relative path with a `/`, `..`, `.`, a name starting with `.`, an
  empty String, 256 bytes, a NUL, invalid UTF-8, a non-String. Each is
  refused with its reason, nothing is saved (the counter), and no file
  appears anywhere (a watched temporary tree). On the start the first
  two write a file.
- A good name lands in the host's folder and nowhere else; the same name
  twice leaves the second image; the saved file loads and resumes.
- Links: the target name is a link to a file outside (the link is
  replaced, the outside file untouched); the folder's last component is
  a link (refused); a link planted while a save is in progress does not
  move the write (the temporary file is created exclusively).
- No folder set: a name is refused with its line and `snapshot: nil`
  still works.
- Each host's default folder, by a seam for the home directory and the
  environment, on the Mac and on Linux (`XDG_DATA_HOME` set, unset,
  relative: a relative value is ignored, as the XDG text says).
- A serving target: `Smalltalk snapshot: 'a.img'` through `evaluate`
  writes into the target's folder; `Smalltalk snapshot: '/tmp/a.img'`
  is an error reply and writes nothing.
- A release image saves a name into its folder (see the questions).
- `ExtremeIntegerTests` gets primitive 142 (it does not reach it today,
  fact section G), and the snapshot fuzzer's seeds are unchanged.
- The three tests that pass a path today are changed to a name with a
  folder the test sets, or to the host's own save.

## The gates

Core tier. `interpret` identical in the disassembly diff; if `VMConfig`
or `VMState` gains a field, the diff says which functions moved by an
offset (the lesson: a settings struct the hot path reads through does
not grow; put a new setting behind a reference that exists). The Linux
gate by hand before the tier for the default folder's test. A gate
script that changes owes `check-tier-test`.

## The bar

- No write of an image outside the host's folder from any image code,
  shown by the refusal table with a watched tree.
- Every refusal a value with its reason.
- Each host's folder is the table's, read by a test.
- The docs say it: `docs/modules/image-processes.md` (how a save is
  written), the kernel's method comment, `kajo`'s usage text.

## Not in this module

A menu item or a protocol request that saves; choosing the folder in a
panel; moving the Kajo app's support folder or the token; the sandbox;
iCloud; `kajo build-image -o` and `kajo seal`, whose paths are the
person's own words on a command line.

## Choices this brief builds as recommended

The owner may reverse each.

1. The image gives a name only; no sub-folders.
2. The command-line `kajo` has a default folder by the system's
   convention, and `--saves` names another. (The other reading: no
   default, so a `kajo` with no `--saves` refuses a name.)
3. A release image may save a name into its app's folder. (An app that
   keeps its state by saving its image needs it; the folder is the
   app's own.)
4. The Kajo app saves beside its checkout under `Application
   Support/Kajo`; a generated app under its bundle identifier, where its
   token is.
5. Saved images are not listed, pruned or limited in number or size by
   the host; a program that saves in a loop fills the folder as any
   program that writes files does.

## Step 0, added 2026-12-12 after decision 109

Three things the set-up's module left, each a commit of its own with its
test first, before anything of the above.

- **0a. A wait on a clock.**
  `GenerationalTests.sharedYoungObjectsAreClaimedOnceByParallelScavengers(.offload)`
  waits 600 s for eight Processes. In forty-nine kept loaded sanitizer
  tables the wait read 127 to 442 s, and in the set-up module's tier it
  ran out with seven Processes live and nothing in its line to tell late
  from stuck. The wait fails on a quiet stretch of the VM's own progress
  with a ceiling, prints its margin in both kinds, and its failure line
  says where each live Process stood and what the collector was doing. A
  forced slow run, by hand, shows the new wait bears it. The suite is
  read for the same shape, and what is found is listed.
- **0b. A comment that moved.** The doc comment of `ShellPause` in
  `Sources/KajoVM/Shell/Shell.swift` sits above `ShellJitWindow`; it goes
  back.
- **0c. An engine named for a run that loaded nothing.** `kajo test` on
  an image that does not load prints `engine=jit-hot` on its summary
  (the JIT's second half never ran). A run that made no VM names no
  engine as run; `TestEngineTests` gets the rows, and the refusal table
  differs from the set-up module's in those rows only.

## A correction, 2026-12-12, before the build

The table first gave the command-line `kajo` the folder `~/Library/Application
Support/kajo/Images` on the Mac. On the Mac's default file system, which
ignores case, that is the Kajo app's own `Application Support/Kajo/Images`:
two hosts would have shared one folder, and a name saved by one would have
replaced the other's file. The command-line tool's folder is
`~/Library/Application Support/kajo-cli/Images`. A test shows that no two
hosts of the table name the same folder when case is ignored.

## As built

Build agent, 2026-12-12, from ec33069. This section is written as the
work goes and its first part says what is not met.

### What is not met, said first

- No save was made in an app: the Kajo app, a generated app and the iOS
  shell are shown to build (`just apps`, `just new-check`) and their
  folders are read by tests of the functions that decide them; no app was
  launched to save, and nothing reads the iOS folder on a device or a
  simulator.
- The host's own save (`ShellVM.snapshot(to:)`) takes the next
  `snapshot: nil` image; a nil save another Process makes while it waits
  can be the image it takes.
- A name may hold control characters (a newline, a tab): the brief's rule
  refuses only `/` and NUL, and the rule was built as written. (Since the
  follow-up the rule refuses them; see "The follow-up as built".)
- A named save whose write the host refused is counted in `snapshots`
  (made) and `savesRefused` (refused); a save refused by the name rule or
  for want of a folder is counted in `savesRefused` only.
- `longBytes.runLongWork` keeps its deadline (step 0a): no progress word
  moves while its one Process works inside long byte primitives.
- The snapshot fuzzer does not reach primitive 142 (as before); its seeds
  are unchanged and its gate line passed (684 280 runs in 121 s by hand).
- `savePrimitive` is not in the objects the disassembly diff compares
  (`SavedProcesses.o`); `interpret` and the 410 other checked functions are
  the same.

### Step 0

**0a. A wait on the VM's progress.** `Runtime.waitAllTerminatedOnProgress`
(`Tests/KajoVMTests/Processes/ProgressWait.swift`) waits for a test's
Processes and fails on a quiet stretch of the VM's own progress, not on a
clock: any change of the stops, the slices, the preemptions, the
terminations, the young collections opened (each nursery's sequence word)
or the marking cycle, all atomic reads, so a held collector cannot hold
the waiter; quiet 120 s (600 under the sanitizer) and a ceiling of 1800 s
(3600) for a run that keeps moving. It prints `<name>.quiet` (kind quiet)
and `<name>` (kind deadline, against the ceiling), a `progress-wait` line
a minute while it waits, and on a failure the collector's state from
atomic reads (`collecting=`, `done=`, `opened=`, the young collector's
and the marker's CPU) and a line for each live Process with its state,
its worker, what it waits on and its frames (`VM.liveProcesses`, in a
host stop on a thread of its own given 30 s).

The forced runs, by hand, in a debug build
(`~/kajo-scratch/image-save-path/step0/a/runs/`): `KAJO_WAIT_HOLD_MS`
holds the safepoint mutex (the young collector, every stop, every
collection opened) for that long, `KAJO_WAIT_GAP_MS` apart.
- Held for good, `KAJO_WAIT_QUIET_S=30` (`held-for-good.txt`): both modes
  fail `QUIET ... for 30.0 s` with 8 Processes live, the collector line
  (`young=offload collecting=[] done=10/10 opened=0 collectorCpu=0.000s`)
  and each Process's place (`process 2 running ... runningOn=6`, `process
  5 ready ... frames=[UndefinedObject>>sharer:]`).
- Held 5000 ms of every 5100 (`held-periodic-2.txt`): both pass, the
  offloaded case in 325.6 s with a longest quiet stretch of 6.7 s, the
  stop-the-world case's two rounds in 427.5 and 610.0 s (13.5 and 14.4 s
  quiet). The old wait ran out at 120 s in this build and at 600 under
  the sanitizer; held 2000 of every 2200 ms (`held-periodic.txt`) they
  took 87.9 and 94.0 s.

The suite read for the same shape: every `waitAllTerminated(...,
margin:)` of `Tests/KajoVMTests` (`step0/a/names.txt`), its history in
every kept Mac margin line under `~/kajo-scratch` and `~/kajo-weekly`
(`step0/a/mac-margins.txt`; every path under a `linux` directory left
out, since Linux's sanitizer pieces cannot pass, decision 63), the largest fraction of its bound per name
(`step0/a/history-mac.txt`, by `scripts/wait-history.py`). Moved to the
new wait, each past half its bound in a kept gate run:
- `generational.sharedYoungObjectsAreClaimedOnceByParallelScavengers` (both
  modes; offload 0.50 to 1.00 in most loaded sanitizer gates);
- `marking.oldheapUnderConcurrentMarking` (four names, up to 0.70);
- `jit.running.end` (0.85 once, decision 103's thin margin);
- `safepoint.operationsWhileOtherWorkersRun` (0.57 of its 60 s once);
- `safepoint.kernelsOnEightWorkersMatchTheirModels` (`fib` 0.51; the one
  call site serves every kernel).
Named and not moved: `longBytes.runLongWork` (two names, up to 0.77 of
120 s in `swift-test-load`): one Process inside long byte primitives
moves none of the words while it works (moved, its quiet stretch read
67.6 of a 67.7 s wait, `step0/a/runs/sites-1.txt`), so a quiet bound
there is the clock again; it keeps its deadline and needs a progress word
of its own (a count of the primitive's polls), not built here.
`hot.entryStopEveryPoll.end` read 1.00 only in part
3b's first tier, before its own fix, and at most 0.24 since;
`primitiveHelper.exhaust` read 1.00 only in a by-hand broken-variant run
(`iphone-walk/part2/step2/suites-1.txt`). Every other name stays under
half.

**0b.** `ShellPause`'s doc comment is back above `ShellPause` in
`Sources/KajoVM/Shell/Shell.swift`; the file's line count is unchanged.

**0c.** `NativeAfterLoad.State` (`asked`, `had`, `refused`) is the JIT's
second half's own state; `kajo test` reads it after the run, and a
second half still `asked` then never ran (the host made no VM), so the
summary says `engine=none jit=<mode> jitState=never-ran`.
`TestEngineTests.anImageThatDoesNotLoadNamesNoEngineAsRun` has the
default's row and the explicit option's; run against the start's `kajo`
(`KAJO_ENGINE_TEST_KAJO`) both fail (`kajo test: engine=jit-hot ...`,
`step0/c/test-on-start.txt`). The refusal table by the last module's
script (copied to `scripts/refusals.sh`), start
(`step0/c/refusals-start.txt`, equal to the set-up module's own) against
head (`refusals-head.txt`), differs in two lines, the summaries of
`default-bad-image` and `explicit-bad-image`:
`kajo test: engine=jit-hot` became
`kajo test: engine=none jit=hot jitState=never-ran`.

### The name rule (item 1)

One function: `ImageSaveName.refusal(_:)` in
`Sources/KajoVM/Processes/SaveName.swift` (core), over bytes or a Swift
String. Its callers: primitive 142 (`savePrimitive`, before anything is
saved), `ImageFolder.save(name:bytes:)` (the name checked again where it
is used) and `ImageFolders.folder` (a generated Mac app's bundle
identifier as one component). Primitive 142 answers the reason as a String;
`Smalltalk snapshot:` signals `the image was not saved: <reason>`. The
table (`SavePathTests.everyNameTheRuleRefusesIsAValueAndNothingIsWritten`,
a watched temporary tree, `snapshots` unchanged and `savesRefused` up by
one in every row):

| row | reason | the start (`table-start/start.txt`, by `scripts/table-on.sh`) |
|---|---|---|
| absolute path | the name holds a /: an image gives a file name, never a folder | wrote the file |
| relative path with `/` | the same | wrote the file under the process's directory |
| `..`, `.` | the name is . or .. | primitive failed |
| `.hidden.img` | the name starts with . | wrote it in the process's directory |
| empty | the name is empty | primitive failed |
| 256 bytes | the name is longer than 255 bytes | primitive failed |
| a NUL | the name holds a NUL | (not a kasm literal) |
| a newline, a tab, 0x1F, 0x7F (the follow-up) | the name holds a control character (a byte below 0x20, or 0x7F) | saved under that name |
| invalid UTF-8 | the name is not valid UTF-8 | (not a kasm literal) |
| 42, an Array | the name is not a String or a Symbol | primitive failed |

The same rows through the head's `kajo` (`table-start/head.txt`) answer a
String and leave one file, the good name's, under the run's own
`Library/Application Support/kajo-cli/Images`. A host with no folder
answers `this host gives no place to save`. `ExtremeIntegerTests` calls
primitive 142 with minVal, maxVal, -1, 0 and 1: refused as values.

### Who writes (item 2): the hook

A hook, not a confined write inside the primitive. `SavedImages`, the
reference `VMState` already holds, carries the host's saver
(`ImageSaver`, a protocol in `Sources/KajoVM/Shell/ImageFolder.swift`)
beside the kept images; the primitive calls `saver.save(name:bytes:)` in
a module 7 blocking region, as it called Foundation's write before, and
answers what it answered. No settings struct grew (`VMConfig` and
`VMState` are unchanged; the setting is `Headless.Options.saves`, applied
by `VM.setImageHost` after the VM is made), the write lives outside the
core, and `Processes/SavedProcesses.swift` no longer imports Foundation
(its row left `PlatformRuleTests.foundationFiles`). A confined write in
the primitive would have needed a directory in `VMConfig` (as
`--sources` has) and the write's code in a core file.

`ImageFolder` writes into its folder and nowhere else: the folder (and
each missing parent) made on the first save with `mkdirat` on a parent
opened without following a link, refused when its last component is a
link, then held by a descriptor (`PlatformFiles.openDirectory`, `O_NOFOLLOW
| O_DIRECTORY`); a temporary name `.kajo-save-<16 hex>` (a leading dot no
saved name can have) created in it with `openat(O_CREAT | O_EXCL |
O_NOFOLLOW)`, mode 0600, written, `fsync`ed and renamed over the name with
`renameat`, all relative to the descriptor. The platform module gained
`openDirectory`, `createExclusive(_:in:mode:)`, `rename(_:_:in:)`,
`remove(_:in:)` and `sync` on Darwin and Linux, and `PlatformRuleTests`
lists `openat`, `renameat`, `unlinkat` and `fsync` as platform-only names.

The link tests (`ImageFolderTests`): a link at the name to a file outside
is replaced and the outside file untouched; a folder whose last component
is a link is refused and nothing lands where it points; a link planted at
the name between the write and the rename is replaced; the folder moved
away and a link to another folder put in its place between the write and
the rename leaves the image in the moved folder (the descriptor's) and
nothing in the other.
Their broken variants (`ImageFolderBroken`, an argument of the internal
initializer, in the suite as `theLinkTestsFailOnTheirBrokenVariants`):
with the names joined to the folder's path (`pathNotDescriptor`) the
swapped folder's save is refused (the rename goes through the link) and
the moved folder keeps only the temporary file; written in place under its
name (`inPlace`) a link at the name refuses the save (`gave no temporary
name`). The folder-link refusal has two guards, the `lstat` check and
`O_NOFOLLOW` on the descriptor; no variant breaks both, because the
platform module has no call that follows a link.

### Each host's folder (item 3)

One function decides the default folder, `ImageFolders.folder(for:system:
home:environment:applicationSupport:bundleIdentifier:)` in
`Sources/KajoVM/Shell/ImageFolder.swift` (outside the core); it takes the
home directory, the environment and the system's own Application Support
answer as arguments. `ImageFolders.kajoAppSupport` is the Kajo app's
support folder, which `ProductPaths` now reads too (one rule for
`KAJO_SUPPORT_DIR`). No folder is made at launch: `ImageFolder` makes it on
the first save.

| host | folder | set where | read by |
|---|---|---|---|
| the Kajo app (product mode) | `<support>/Images`, `<support>` = `KAJO_SUPPORT_DIR` or `~/Library/Application Support/Kajo` | `ProductPaths.imagesFolder`, passed to `DevMode` as `saves=` | `SavePathHostTests.eachAppHostNamesItsFolder`, `SaveFolderTests.eachHostsDefaultFolder` |
| a generated app on the Mac | `<Application Support>/<bundle identifier>/Images` | `KajoApplication.saveFolder()` in `KajoAppConfiguration.start` | the same two |
| a generated app on iOS, and the iOS shell's own modes (dev, demo) | the container's `Library/Application Support/Images` | `KajoApplication.saveFolder()`; `DevMode.saveHost` is `.iosApp` on iOS | `SaveFolderTests` (the function), no iOS test (below) |
| `kajo run`, `kajo test`, a serving `kajo` | `--saves <dir>` (relative to the current directory), else `~/Library/Application Support/kajo-cli/Images` on the Mac, `$XDG_DATA_HOME/kajo/images` (an absolute value only) or `~/.local/share/kajo/images` on Linux; `HOME` when absolute is the home | `commandLineSaves` in `Sources/kajo/Saves.swift` | `SavePathCommandLineTests` (a `kajo` run with `HOME` set to a directory of the test), `SaveFolderTests` |
| the shells' measuring modes and the Mac shell's other modes | none unless `saves=<dir>` (absolute; a relative one is the line `saves=refused ...` and no folder) | `shellSaveFolder` in `Sources/KajoShellCore/Runtime.swift` | `SavePathHostTests.eachAppHostNamesItsFolder` |

`SaveFolderTests.noTwoHostsShareAFolderWithCaseIgnored` compares the
command line's, the Kajo app's, a generated app's and the Kajo app's token
folder's `Images` with case ignored.

### The image asks, the host saves, the counts (items 4 to 6)

**4.** `Smalltalk saveDirectory` (kernel) sends `primSaveDirectory`,
primitive 142 with no argument: the host's folder as a String, or nil
where the host gives none. The same primitive number keeps the dispatch
switch of `Interpreter/Primitives.swift` as it was. `Smalltalk snapshot:`
keeps its name and its answers (false, true in the resumed image); its
argument is now named `aNameOrNil` and a refusal is an Error.

**5.** `ShellVM.snapshot(to:)` claims the next `snapshot: nil` image
(`SavedImages.claim`), saves with nil, takes the bytes and writes the
host's path with Foundation in host code; no path passes through the
image. `ShellVM.takeSavedImages()` and `ShellVM.saveDirectory` are new
checked members (`ClosedShellCallsTests`' table has both). A `ShellVM`
keeps no `snapshot: nil` image unless `Headless.Options.keepSavedImages`
asks (`Headless.run` and `test` keep eight, as before): the bytes are
dropped and counted. Not met: a `snapshot: nil` of another Process made
while the host's own save waits can be the image the host's save takes.

**6.** `snapshots` counts saves made (a named save the host then refused
to write is counted there too). New counters at the end of `Counter`
(`Workers/VMState.swift`, the counters are one allocation, so no field of
`VMState` moved): `savesWritten` (named saves the host wrote),
`savesRefused` (refused with a reason: the name rule, no folder, the
host's write) and `savesDropped` (`snapshot: nil` images no host kept).
`kajo run`'s line carries `snapshots`, `savesWritten`, `savesRefused` and
`savesDropped`, and a resumed run's line the same four.

### What changed under the core directories

- `Processes/SaveName.swift` (new): the name rule.
- `Processes/SavedProcesses.swift`: `SavedImages` holds the host's saver,
  how many nil images to keep and the host's claims; `savePrimitive`
  checks the name, answers a refusal as a String, calls the saver, and
  answers the folder with no argument; `snapshotAtPoll` counts a dropped
  image; `import Foundation` gone. The file grew by 33 lines, all at and
  after line 40: the two `precondition`s of `installSavedProcesses` moved
  by 33 lines (not a function of the hot path's objects).
- `Workers/VMState.swift`: three `Counter` cases at the end of the enum
  (the counters are one allocation sized by the enum; no field of
  `VMState` moved). `VMConfig` and `VMState` gained no field.
- `Platform/Files.swift`, `Platform/LinuxFiles.swift`: five functions at
  the end of `PlatformFiles` (`openDirectory`, `createExclusive(_:in:mode:)`,
  `rename(_:_:in:)`, `remove(_:in:)`, `sync`).

### Gates

The core tier on 317978d (the final code commit; its last commit touches
a test file and this doc only, the one before it, 73f0a7b, the code):
`failed=0` in 10 591 s (`~/kajo-scratch/image-save-path/check/gates.log`;
10 764 s and `failed=1` in the set-up module's), 23 gates. Against the
set-up module's times: clean-build 21 s (20), swift-test-load 678 s
(687), tsan-load 3516 s (3522, then failed on step 0a's test), arc-check
56 s (126), seeded 241 (235), test-release 234 (235), soak 352 (324),
fuzz 628 (672), apps 158 (160), kernel-test 134 (135), jit-default 233
(232), linux 1234 (1265), new-check 312 (310), ab 343 (344), matrix-mac
864 (871), matrix-iphone 935 (937). Test counts: the VM shard 661 (651),
the compiler shard 237 (230), random 9, resume 2, tools 41. The margins
table has no THIN and no PAST row. The new waits in the loaded sanitizer
gate: the generational offloaded case waited 337.2 s with a longest quiet
stretch of 12.9 of 600 s, the stop-the-world case 176.6 and 8.1.

By hand, on 317978d or later: `scripts/check-tier-test.sh` 262 checks,
ok; `just arc-check` OK, `names: 162 of 162 found`; the disassembly diff
against ec33069 `functions compared=411 same=411 differ=0 unpaired=0`,
`interpret` the same; the snapshot fuzzer's gate line `rc=0 build=ok
runs=684280`; the new and changed suites under the sanitizer beside
twelve loops, 43 and 35 tests passed, no report; the Linux gate's build,
golden, kernel-test and vm-tests (`linux: ok`, the VM pieces 671 tests,
`SavePathTests`, `ImageFolderTests` and `SaveFolderTests` among them and
no row of `linuxRows`); `scripts/canonical-tonel.sh --check` clean.

The A/B: the start against itself (`ab-control/table.md`, both loops at
32 mod 64) reads 0.993 to 1.008 at 1 worker and 0.945 to 1.117 at 8; the
tier's A/B (head loop at 0 mod 64, the start's at 32) reads 0.983 to
1.006 at 1 worker at instructions 1.000, `st-closures` 0.983 the one row
past the control's spread, on the fast side, with the loop moved.

## The follow-up as built

Build agent, 2026-12-13, from f5a187e, on three faults the main
session's own runs found (`~/kajo-scratch/image-save-path/followup/prompt.md`).
The failing runs on f5a187e are `followup/runs/tests-on-f5a187e.txt` (the
new tests copied onto a `git archive` of f5a187e), the passing runs on
the head `followup/runs/tests-on-head-1.txt`.

### What is not met, said first

- A name refused by a default folder that could not be had is refused
  after the save is made: `snapshots` counts it, as for any write the host
  refused (`followup/runs/unavailable-default.txt`: `snapshots=1
  savesWritten=0 savesRefused=1`).
- `..` in a folder's path is resolved lexically (below), so
  `<link>/..` names the link's own parent, not its target's.
- A relative `KAJO_SUPPORT_DIR` is read from `/` by the default folder's
  normalizing; the Kajo app's support root itself (its checkout's path) is
  read as before.
- The host's own save still takes the next nil image (question 2 of the
  hand-back) and `longBytes.runLongWork` keeps its deadline (question 3):
  neither is in this follow-up.

### F1. A folder is read as a path, and a default never stops a run

`ImageFolders.normalized(_:relativeTo:)` (`Sources/KajoVM/Shell/ImageFolder.swift`)
is the one normalizing function: a relative path is taken from the
current directory, empty components (repeated or trailing `/`) and `.`
are folded, and `..` removes the component before it, staying at the root
above it. It resolves `..` lexically, not through the file system: the
folder and its parents may not exist yet (it is made on the first save),
and what the person wrote is what the host shows back
(`Smalltalk saveDirectory`). Its callers: `kajo`'s `--saves`
(`commandLineSaves`), the shells' `saves=` (`shellSaveFolder`) and every
default folder (`ImageFolders.folder` normalizes what it builds, so a home
of `/` gives `/Library/Application Support/kajo-cli/Images`, and a home,
an `XDG_DATA_HOME` or a `KAJO_SUPPORT_DIR` ending in `/` is folded).
`ImageFolder.refusal(of:)` stays as strict as it was, after the
normalizing.

A default that still cannot be a folder is no folder:
`UnavailableSaveFolder` refuses every name with `the default save folder
could not be had: <why>`, and its folder is nil (`ImageSaver.folder` is
optional now; `Smalltalk saveDirectory` answers nil). The run goes on. An
explicit `--saves` that cannot be a folder still stops with exit 2. The
shells' `saves=` is now read from the current directory too (an app's is
`/`); an empty `saves=` is refused with its line.

Tests: `SavePathCommandLineTests.aHomeOfSlashOrEndingInSlashNeverStopsARun`
(`HOME=/` with a program that saves nothing prints its run line; a home
ending in `/` lands a name under it) and `savesIsReadAsTheSystemReadsAPath`
(`./dotsaves`, `a//b`, `../up`, `trail/`, an absolute path with `.`, `//`
and `..`), both failing on f5a187e with `kajo: --saves: a save folder's
path has an empty, . or .. component`; `SaveFolderTests.pathsAreReadAsTheSystemReadsThem`
(the table of seventeen spellings and the folded defaults; new API, so not
run on f5a187e) and `anUnavailableDefaultRefusesWithItsReason`.

### F2. A folder under a linked parent is made

`ImageFolder` makes each missing component with
`PlatformFiles.makeDirectory(at:)` (`mkdir`, which follows links in the
parents), added beside `makeDirectory(_:in:)`; the `--sources` file
primitives keep the latter, which opens the parent with `O_NOFOLLOW`. Only
the folder itself may not be a link: `save` refuses it before (`lstat`)
and the descriptor opened with `O_NOFOLLOW` refuses it after.
`PlatformRuleTests` lists `mkdir` as a platform-only name.

Tests: `ImageFolderTests.aFolderUnderALinkedParentIsMade` (one and two
missing levels under a parent that is a link), failing on f5a187e with
`could not be made`; the folder-is-link, link-at-the-name, swapped-folder
tests and both broken variants still pass, and so does module 8e's
`LiveClassTests.theFilePrimitivesStayInTheirDirectory`.

### F3. The name rule refuses control characters

`ImageSaveName.refusal` refuses a byte below 0x20 or 0x7F with `the name
holds a control character (a byte below 0x20, or 0x7F)` (NUL keeps its
own reason, which comes first). The refusal table has four rows more (a
newline, a tab, 0x1F, 0x7F), each saved on f5a187e; and
`SavePathTests.namesTheRuleAcceptsLand` saves a space inside,
`Kääntö-ñ.img`, exactly 255 bytes, `a.b.img` and `a..b`, each landing under
its own name. The kernel's method comment, `kajo`'s usage text,
`docs/modules/image-processes.md` and the table above say it.

### Gates of the follow-up

The core tier on ef7cc7d (a doc commit after the final code commit
59cda60; nothing but this doc changed between them): `failed=0` in
10 647 s (`~/kajo-scratch/image-save-path/check-2/gates.log`; 10 591 s on
317978d). `swift-test-load` took 856 s against 678 and every shard of it
was slower alike (the random shard 810 s against 637, the compiler shard
646 against 480), so the load and not the follow-up's seven tests;
`tsan-load` 3415 s against 3516. The VM shard 665 tests (661), the
compiler shard 239 (237). The margins table has one THIN row,
`longBytes.runLongWork.false` at 97.8 of 120 s in `swift-test-load`, the
wait step 0a left on its deadline (above). The A/B at 1 worker reads 0.992
to 1.009 (`fib` 1.009, 0.001 past the start's own spread of 0.993 to
1.008, at instructions 1.000; the head's loop at 0 mod 64, the start's at
32). By hand on 59cda60: the Linux gate's build and VM tests (`linux: ok`,
675 tests), the changed suites under the sanitizer beside twelve loops (20
and 12 tests passed, no report, 12 of 12 loops alive at the end),
`just arc-check` OK (`names: 162 of 162 found`), the disassembly diff
against f5a187e `functions compared=411 same=411 differ=0 unpaired=0`
(`interpret` the same), `just ios-check` and
`scripts/canonical-tonel.sh --check` clean.

## The main session's check

Main session, 2026-12-13, under a rule written when the build agent was
started (`~/kajo-scratch/image-save-path/verify/rule.txt`, its times in
`rule-time.txt`), with a release `kajo` of f5a187e and of ec33069 built by
the main session (`verify/build.sh`) and a watched directory tree of its
own.

### What the check found, said first

Three faults on f5a187e, none of them a write outside the host's folder.
All three went back to the build agent and are the follow-up above.

- A run that saves nothing was stopped by its save folder. With `HOME=/`
  or a `HOME` ending in `/`, every `kajo run` stopped with `kajo: --saves:
  a save folder's path has an empty, . or .. component`, though nobody
  gave `--saves`; the start ran (`verify/home-rows.txt`). `--saves ./x`,
  `a//b` and `../up` were refused with the same line
  (`verify/saves-rows.txt`).
- A folder that had to be made directly under a directory that is a link
  was refused, `could not be made` (`verify/r3.txt` row d3,
  `verify/r3b.txt`); on the Mac `/tmp` and `/var` are links, so `--saves
  /tmp/x` failed at its first save.
- A name with a newline was saved under that name (`verify/r3.txt` part
  e): the brief's rule refused only `/` and NUL of the bytes a file name
  should not hold. The brief was the main session's.

### R1 to R8 on f5a187e

- R1. The hand-back names every item of the brief, each test and each
  host; the three apps' folders are read by tests of the functions and no
  app was launched to save, as the hand-back says first.
- R2. `gates.log` names 317978d, whose only later commit is the doc
  (`git diff --stat 317978d f5a187e`: one file); `failed=0`, 23 gates,
  every `leftover=0`. No THIN and no PAST row. The moved waits in the
  loaded sanitizer gate: the offloaded generational test 337 of 3600 s
  with a longest quiet stretch of 12.9 of 600 s (it ran out its 600 s in
  the tier before), the others at most 258 s. The A/B at 1 worker reads
  0.983 to 1.006 in time and cycles at instructions 1.000, the head's loop
  at 0 mod 64 and the start's at 32. The disassembly diff is of 23:08,
  after the final code commit of 22:47: 411 of 411 the same.
- R3, by the main session's runs (`verify/r3.sh`, `r3.txt`):
  - the start wrote the absolute path, the relative path, `.hidden.img`
    and the good name into the working directory and failed the primitive
    for the rest; the head refused all eight rows as values
    (`savesRefused=1`, `snapshots=0`, `primitiveFailures=0`) and the
    watched tree held nothing new;
  - a good name with no `--saves` and `HOME` set to a directory of the
    check landed under that home's `Library/Application
    Support/kajo-cli/Images` and nowhere else, and the folder did not
    exist before the save;
  - with `--saves` the one file is there, mode 600, and `kajo run` loads
    it (`resumed=1 answered=1`); a relative `--saves` is the current
    directory's; a second save of the name leaves one file and no
    temporary one;
  - a link at the name pointing outside was replaced by the image and the
    outside file kept its 8 bytes; a `--saves` whose last component is a
    link was refused (`the host's save folder ... is a link`), after the
    save was made (`snapshots=1`);
  - a serving `kajo`: `Smalltalk saveDirectory` answered the folder, a
    name landed in it, an absolute path and `../up.img` were error replies
    with the rule's reason and wrote nothing, and the target ended with
    status 0. The token is in no kept line (counted by the script).
  - After the tier's own launches of the Mac shell and `kajo`, the real
    `~/Library/Application Support/Kajo` holds only its checkout of
    November, and neither `Application Support/kajo-cli` nor
    `~/.local/share/kajo` exists.
- R4, by reading the diff: one name rule (`ImageSaveName.refusal`) and
  three callers; the image's bytes reach a path only as the name passed to
  `openat` and `renameat` on the folder's descriptor; the primitive's
  check comes before the save's hold and stop, which are unchanged;
  `takeSavedImages` and `saveDirectory` are in the closed-call table; the
  system calls are in the platform module on both systems; `VMConfig` and
  `VMState` gained no field; every new test writes under a temporary
  directory it made.
- R5. 0a's margins and forced runs are the agent's files and read as it
  says; 0c's two rows differ between the start's and the head's table in
  the summary line only.
- R6. The Linux gate's VM pieces passed plain and loaded with 671 tests
  and `loops_alive=12/12`; the new suites have no row in `linuxRows`.
- R7. Nothing of the agent's was running; `git status` was clean; the
  doc's one hunk begins after the brief's last section.
- R8, not verified by the main session: an app saving (none was
  launched); the iOS folder on a device; the forced runs of 0a; the
  broken variants of the confined write beyond their being in the suite.

### R9: the follow-up, on 7f24730

The rule's addendum (`verify/rule.txt`, written when the three faults
went back) says which rows are run again. The main session built the
follow-up's head in release (`verify/build2.sh`; the f5a187e binary, image
and outputs are kept in `verify/f5a187e/`) and ran the same scripts and
one more for the folders' spellings (`verify/r9.sh`, `r9.txt`).

- A program that saves nothing runs with `HOME=/`, a `HOME` ending in
  `/`, a relative one, an empty one and one of 1100 bytes: rc 0 and its
  run line, five of five, and the watched tree holds nothing new.
- A good name with a `HOME` ending in `/` lands under that home's
  `Library/Application Support/kajo-cli/Images` and nowhere else.
- `--saves ./dotsaves`, `a//b`, `../up`, `trail/` and `./a/./b/../c//`
  are each taken and the image lands where the system reads the path
  (`../up` beside the current directory, the last under `a/c`). An empty
  `--saves` and one of 1100 bytes stop with exit 2 and a line.
- With a default that cannot be had (the 1100-byte home) a name is
  refused as a value and nothing is written; the save was made first
  (`snapshots=1 savesWritten=0 savesRefused=1`), as the follow-up says.
- `r3.sh` whole: d3, a folder under a linked parent, saves now; d1, d2,
  d4 and d5 read as before; the newline name is an error reply (`the name
  holds a control character (a byte below 0x20, or 0x7F)`) and the
  served folder holds the one good image. `r3b.sh`: the folder that is
  itself a link is still refused, and one and two missing levels under a
  linked parent are made. The token is in no kept line.
- By reading the diff: `ImageFolders.normalized` is the one normalizing
  function and has three callers (the command line's `--saves`, the
  shells' `saves=`, every default); `makeDirectory(_:in:)`, which the
  `--sources` file primitives use, is unchanged, and module 8e's link
  test passed in the tier; the core files changed are the name rule, one
  line of `savePrimitive` and one platform function on each system.
- The follow-up's tier: `gates.log` names ef7cc7d, whose difference from
  the final code commit 59cda60 is this doc; `failed=0` in 10 647 s, 23
  gates, every `leftover=0`. One THIN row, `longBytes.runLongWork.false`
  at 97.8 of 120 s in `swift-test-load`, the wait step 0a left on its
  deadline. The A/B at 1 worker reads 0.992 to 1.009 at instructions
  1.000 with the head's loop at 0 mod 64 and the start's at 32. The
  disassembly diff is of 02:40, after the code commit of 02:23: 411 of
  411 the same.
- After it: nothing of the agent's running, no container, `git status`
  clean, no `kajo-cli` folder under `/Library` or the real home, and the
  real `Application Support/Kajo` as it was.
- A fourth fault was looked for in the new code and not found. Seen and
  kept: a shell's relative `saves=` is read from the current directory,
  which for an app opened from the Finder is `/`.
- Not run by the main session: a named save with `HOME=/` (it would try
  to make a folder under `/Library`); a folder under the real `/tmp` (a
  linked parent in the scratch directory stands in for it); the Linux
  command line (the Linux gate runs the three VM suites, and the default
  folder there is read by a test of the function only).
