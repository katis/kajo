# Process 2: a short AGENTS.md, work by kind of change, a fast gate and a nightly run

## Status

Asked and approved by the owner on 2026-12-23. The owner asked "Why is the
AGENTS.md so big?", shared a chat of their own about project structure for
a VM and wrote: "I would like to make the process better, and the feature
development faster. I do like the idea of fast tests during dev and
nightly runs for slower checks." To four proposed changes: "Yes to all
four." And, told that the app's 306.8K tokens of "Memory files" are
AGENTS.md itself: "Cool, proceed when the agent is done". The owner's
words as noted: `~/kajo-scratch/process-2/owner-note.md`.

Steps A to E are built (below).

## What it is

Four changes to how work is done, none to the product:

1. AGENTS.md holds rules and pointers only. History and detail live in
   files that are read when wanted.
2. What a change owes depends on its kind.
3. A fast gate before a push; the slow gates every night; the devices and
   full sizes weekly.
4. A change to an expected result is flagged to the owner by name.

## What was measured first

AGENTS.md was 808 973 bytes (124 461 words) on 2026-12-23, and it is
loaded whole into every session and every build agent: about 307 000
tokens before any work. Lessons 254 KB (736 bullets), the "awaiting" text
with the records list 264 KB, the structure notes 211 KB, the gate
history 78 KB (one line of 75 KB). Everything else was 2 KB.

A change waited 2.4 hours (the Swift tier, 2 of them `tsan-load`) or 4.3
hours (the core tier) for its gates, and several modules ran them two to
four times. The build, the plain tests, the kernel's tests and
`jit-default` take about 20 minutes together.

## Steps

### A. The split of AGENTS.md (built 2026-12-23, the main session)

 - `~/kajo-scratch/process-2/split.py` moved text and proved that every
   line of the old file is in exactly one new file (six plain lines of the
   lessons section dropped by name: its heading, blanks, two labels). The
   old file is kept as `~/kajo-scratch/process-2/AGENTS-before-split.md`
   and is commit a5451501's.
 - `docs/lessons/<area>.md`: the 736 lessons as they were, sorted into 15
   files by keyword rules on each lesson's first sentence (the rules are
   in the script). `general.md` holds the 31 no rule placed. Sorting is
   rough; nothing is lost.
 - `docs/history/`: the old Verification, Decisions-and-awaiting and
   Project structure sections, as they were.
 - `docs/decisions/INDEX.md`: the list of records.
 - Written fresh, the present only: `docs/GATES.md` (from
   `scripts/check-tier.sh --dry-run` and `scripts/weekly.sh --gates`),
   `docs/STRUCTURE.md`, `docs/OPEN.md`.
 - The new `AGENTS.md`: 7 KB. The owner's own sections as they were, the
   rules that bind every change, and a table of what to read before
   touching an area.
 - `scripts/check-tier-test.sh` fails when AGENTS.md passes 12 KB or holds
   an import (285 checks; a 20 KB stand-in and one with an import each
   fail, by `KAJO_AGENTS_MD`).

Not done in A: the lessons are not merged or corrected (many say one
thing several times, and the keyword sort misplaces some); comments in
scripts and tests that cite "AGENTS.md" for a lesson now mean
`docs/lessons/`; `docs/OPEN.md` was written from the main session's
reading of the old text, and what it left out is in the history file.

### B. `docs/PROCESS.md` (built 2026-12-23, the main session)

 - A table of kinds of change and what each owes (a test or script fix, a
   bug fix, a feature outside the core, the core's protocols, a default
   or a speed claim).
 - The morning rule for a failed night.
 - What an expected result is, and that a change to one is said.
 - Recording: a short record, a line in `INDEX.md`, lines in `OPEN.md`;
   a lesson only when it changes what the next person does; the current-
   state files are replaced, never appended to.

### C. The fast gate and the nightly run (built 2026-12-24, a build agent)

 - `just check` runs the fast gate by default: `clean-build`, the plain
   test gate, `kernel-test`, `jit-default`, `check-tier-test`, and by
   diff: `arc-check` (the core), `model-check` (`models/`), `lower-test`
   (`lower/`), `apps` or `new-check` (the apps, the generator), the Linux
   `build golden kernel-test stop` pieces (shared code), the Smalltalk
   tier's gates for Smalltalk. Target: 20 to 30 minutes. `just check
   --tier full` is today's tier, for the protocol kind and by hand.
 - `scripts/nightly.sh` with a LaunchAgent at 02:00 every day but Monday
   (Monday is the weekly run's), on master's head when it moved since the
   last finished night: `tsan-load`, `test-release`, `soak`, `seeded`,
   `fuzz`, the native gates, the Linux VM pieces, the aligned A/B against
   the last green night's commit, `matrix-mac`. Target: 3 hours. It
   writes `~/kajo-nightly/<date>/summary.md`, whose first line is green
   or the failed gates, and refuses to start, with a line, when a process
   of Kajo runs.
 - The weekly run keeps the devices, the full sizes, plain `tsan`, the
   broken variants and the margins against last week.
 - `docs/GATES.md` and `scripts/check-tier-test.sh` change with it.

#### C as built

`docs/GATES.md` has the lists as they stand. Here: what is not met, what
was mapped differently from the brief, and why.

Not met, said first:

 - The first night is red: `test-release` ended with signal 11 after 94 s
   in a fault of the product, older than this change and not fixed here
   (no file under `Sources/` is touched). `ShellVM.jitWindow()` copies the
   compile thread's own record in a host stop (`nativeInlineReport`,
   `Sources/KajoVM/Native/NativeHot.swift:651`, sorts the dictionary
   `inlineNot`), and a host stop does not stop the compile thread, which
   writes that dictionary while it lowers (`NativeCompile.swift:888`). Read
   from the crash report and the code, not forced; the test was
   `ForeignSliceTests.twoLoopersGiveWayToTheHelper`. The first such
   crash in the kept `test-release` outputs since 2026-12-01.
 - `apps`, `new-check`, `ios-check`, `arc-check` and `swift-test-load` are
   in no night. A change that breaks one of them and that the fast gate
   does not give to it (a core change that breaks the generated app's
   optimizing build, say) is found on Monday.
 - A docs-only diff runs nothing, so `AGENTS.md`'s size is checked by the
   next push that is not docs only.
 - The LaunchAgent is not loaded. That is the main session's, after its
   check.

The mapping, decided from what each gate reads (`fast_owes`), where it
differs from the brief's list:

| Brief | Built | Why |
|---|---|---|
| `arc-check` and `golden` for every core directory | Not for `Sources/KajoAOT/` and `lower/` | `arc-check` reads `KajoVM`'s objects and `golden` runs interpreted; neither runs the lowering. `Package.swift` and `.swift-version` owe both |
| `ios-check` for `Sources/KajoVM/` | The same | |
| `apps` for `apps/`, `KajoApp*`, `KajoShellCore` | Also `KajoDev`, `KajoAOT`, `KajoCompiler` and the host surface (`Sources/KajoVM/` outside the core directories) | The shells compile them with Xcode's compiler, and `ios-check` covers `KajoVM` alone |
| `new-check` for the generator and `dist*` | Also `KajoApp`, `KajoAppDevelopment`, `KajoAppJit`, `kajo.entitlements` | A generated app links them, and only `new-check` builds one |
| `linux` for five source directories | Also `KajoGenerator`, `KajoForeign`, `CFFI`, `lower/`, the VM's tests and `golden.sh` | The container builds or reads them |
| `compiler-tests` for Smalltalk | Not run | It is `swift-test`'s compiler and tools shards again; `swift-test` always runs |
| `golden` not named for Smalltalk | Run for `kernel/` | Its three Smalltalk kernels are built from `kernel/`; the Smalltalk tier had it |
| A gate's script owes what `script_owes` says | Also `apps-check.sh`, `new-check.sh`, `dist*`, `linux*.sh`; `mac-shell.sh` owes `mac-shell-tests` | `script_owes` says `none` for the first ones because every tier has their gate; the fast gate has it only by the diff |

A gate's own script, and the times of the last kept run
(`~/kajo-scratch/swift-644/check/gates.log`, 2026-12-23):

| Gate | Seconds | Its script changed |
|---|--:|---|
| `arc-check` | 144 | run |
| `golden` | 30 | run |
| `seeded` | 291 | run |
| `native-golden`, `native-kernel-test`, `native-cc` | 180, 111, 147 | run |
| `native-late`, `native-memory`, `native-jit` | 167, 105, 142 | run |
| `lower-test` | 1 | run |
| `ab` | 357 | run |
| `apps`, `new-check` | 195, 406 | run |
| `linux`, the four short pieces | 113 | run |
| `mac-shell-tests` | 64 | run |
| `fuzz` | 691 | left to the night |
| `matrix-mac` | 872 | left to the night (`mac-shell.sh`, `shell-matrix.sh`, `shell-report.py`) |
| `matrix-iphone` | 939 | left to the weekly run (`device.sh`, `device-rows.sh`) |

What left the time before a push, and what each used to catch:

| Gate | It caught | Now found |
|---|---|---|
| `tsan-load` | Data races and tests at their edge under load | the next morning |
| `seeded`, `soak`, `model-check` | A protocol fault under a schedule, a random program, a model that no longer holds | the next morning; before the push for the protocol kind and for their own files |
| `test-release` | Faults only optimized code or every verifier shows; the full-size kernels | the next morning |
| `fuzz` | A reader that crashes on a changed syntax, image, request or kasm | the next morning |
| `native-golden`, `native-kernel-test`, `native-cc`, `native-jit` | The lowering's code: checksums, send counts, stores, size | the next morning (`jit-default` still runs before the push) |
| `linux`'s VM tests | Glibc's threads, locks and timers | the next morning |
| `ab` | A slower interpreter | the next morning |
| `matrix-mac` | Missed frames, fallbacks | the next morning |
| `swift-test-load` | Tests thin under load without the sanitizer | Monday |
| `matrix-iphone` | The device's build and rows | Monday |

Beyond the brief, small: `--only "<gate> ..."` runs named gates, because
the protocol kind owes four gates that no tier but the core's 4.3 hours
had; a night over a dirty tree or off master is not counted; a weekly
start with no done that is older than 18 hours stops no night; a second
night of a day gets a directory of its own; `check-tier.sh` writes
`env.txt`, which `docs/GATES.md` already said it did.

Measured on e52e385b, 2026-12-24, the machine quiet (work files in
`~/kajo-scratch/process-2/cd/`):

 - The fast gate over this change's own diff (scripts and docs): 1128 s,
   `failed=0`: `check-tier-test` 41, `clean-build` 21, `swift-test` 782,
   `kernel-test` 140, `jit-default` 143 (`check/gates.log`). The gates a
   Swift diff outside the core adds, run after it (`extra/gates.log`):
   `linux` 172, `apps` 173, `new-check` 400. So 24.6 minutes for
   `Sources/KajoDev/` and 28.4 for `Sources/KajoApp/` and the generator, by
   those sums: inside 30. By the last kept times a core file is 25 minutes,
   `kernel/` 23, `Package.swift` 34.
 - A Smalltalk diff waited about 17 minutes before and waits about 23 now:
   it runs the clean build and the Swift suite, which its tier did not.
 - The first night: 11 872 s (3.3 hours), started by hand and detached, not
   by launchd (`night/2026-12-24/summary.md`): `tsan-load` 7179,
   `test-release` 94 (failed), `soak` 312, `seeded` 57, `model-check` 63,
   `fuzz` 607, `native-golden` 237, `native-kernel-test` 112, `native-cc`
   146, `native-jit` 142, `linux` 1759, `ab` 354, `matrix-mac` 810. One
   THIN margin: `stall.idle.rings` 548 of 600 s under the loaded sanitizer,
   where the kept tables since 2026-12-15 read at most 440.
 - After that night the script changed in two small things (the summary's
   heading, the A/B's builds removed) and ran once more with
   `KAJO_NIGHTLY_ONLY=ab` on 414b3603.
 - Each of the 40 broken variants of the new checks failed as wanted
   (`variants.txt`, `variants-first.txt`, `variants/`). Two found a check
   that was too weak, tightened in 6c257f37.
 - The tiers' lists under `--full` and `--tier` are the ones before the
   change, for 18 kinds of diff and the three tiers (`lists/before/`,
   `lists/after-full/`): the only differing lines are the new `mode:` and
   expected-results ones.

Shared with the weekly run through `scripts/gates-lib.sh`: the list of
Kajo's processes (`gl_busy`), the last finished run (`gl_last_run`), the
gates' table (`gl_gates_table`). `weekly.sh` keeps its gates, sizes and
summary.

### D. The expected-results flag (built 2026-12-24, the same agent)

 - `scripts/expected-results.txt`: the paths and patterns of the files a
   gate compares with. `check-tier.sh` prints `EXPECTED RESULTS CHANGED:
   <file>` for each file of the diff that matches, first and in
   `gates.log`; the exit status does not change.

#### D as built

`scripts/expected-results.txt` has a comment above each group that names
the gate. An entry is a path or a glob. Numbers that live inside a script
or a large test file (the checksums in `golden.sh` and `native-check.sh`,
the size ceilings, the retain sites in `check-hot-path-arc.sh`, how a
broken variant must end, `variantGateSeeds`, the exemption tables) have an
entry `<file> :: <regular expression>`: the file is named only when the
diff adds or removes a line that matches. A stale entry fails
`check-tier-test`. The night's summary names them per commit.

Not expressed as a path: counts asserted inside a test's body (the types
package's 36 tests), the counts a gate's check compares in
`gates-lib.sh` ("2 of 2"), a test's own bound, and a list of paths
(`--paths`) for an entry with lines, which is said and not judged. Left
out on purpose: tables that only list what exists (`coreWordTable`,
`switchTable`, `tallyRows`, `script_owes`), where a new row is not a new
expectation, and inputs (the kernels, the fuzz seeds, the corpus both
compilers read).

### E. Invariants and status (built 2026-12-24, a build agent)

 - `docs/INVARIANTS.md`: numbered by area, one sentence each, with the
   verifier, test, model claim or broken variant that holds it; "none" is
   a visible gap. A table test fails on a row whose named check does not
   exist.
 - `docs/STATUS.md`: feature by platform (macOS, iOS, Linux): solid,
   works, experimental or not built, with what each lacks.

#### E as built

 - `docs/INVARIANTS.md`: 202 rows in 14 areas, 45 KB. Eleven rows say `none`:
   those are the known gaps. Each switch of `SwitchTableTests`' table that
   is a broken variant is in a row; the 27 that are not (hooks, comparisons,
   limits) are a table in the test, each with what it is.
 - `docs/STATUS.md`: 24 features by three platforms. A fifth word was
   needed, `unknown`: the feature is there and no file says that it ran.
   By the definitions a feature with one unexplained number is `works`, the
   interpreter among them.
 - `Tests/KajoVMTests/InvariantsTests.swift` reads both, in `swift-test`
   and in Linux's VM tests. A check in a row is a kind and a name, so
   nothing in that column is prose. Planted faults are tested in the suite,
   and by hand through `KAJO_INVARIANTS_MD` and `KAJO_STATUS_MD`.

What the test cannot see: whether a sentence is true, whether the named
check would fail without the rule, whether an id was used before by a row
that is gone, and whether a status word still fits. A docs-only diff runs no
gate, so an edit of the two files alone is read by the next push that is not
docs only, or by hand.

## What this reverses

 - The gate tiers of 2026-11-07 and check time of 2026-11-27: every
   Swift change ran the loaded sanitizer before its push. Now the
   protocol kind does, and the night does for the rest.
 - "A module's hand-back runs the tier on its final code commit": the
   fast gate, and the night after.
 - How AGENTS.md is edited: nothing is appended to it.

## Risks, said first

 - A race reaches master and is found a day late, with the next change
   already on top. The morning rule and the protocol kind's gates are the
   answer. To be counted after two weeks: nights failed, and how long
   each took to place.
 - The nightly run needs the mini quiet for about three hours; an
   overnight build agent must be idle then, or the night is skipped and
   says so.
 - A short AGENTS.md leaves rules unread unless the table sends the
   reader to them; a build agent's prompt names the lessons files of its
   area.
