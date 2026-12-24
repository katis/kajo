# 137. Process 2: a short AGENTS.md, work by kind of change, a fast gate and a nightly run

2026-12-24. Module: `docs/modules/process-2.md` (the owner's words, what
was measured first, steps A to D as built, what it reverses, the risks).
Steps A and B by the main session (f00bcab7, 15821f38); steps C and D by
a build agent from 15821f38 (4fc1919f the checks before the scripts,
c4718899 the scripts, 6c257f37, e52e385b, 414b3603, 76868174), verified by
the main session from the files and with runs of its own under a rule
written first (`~/kajo-scratch/process-2/verify-cd/rule.txt`). The owner,
2026-12-23, to four proposed changes: "Yes to all four."

## What is not met, first

 - The first night is RED: `test-release` ended with signal 11 after 94 s
   on e52e385b. It is a fault of the product, older than this change: a
   host reads the compile thread's own record while that thread writes it
   (`ShellVM.jitWindow()` and `engineReport()` copy `NativeCompileOwn`,
   whose dictionary, arrays and strings the thread changes while it
   lowers). The main session read the crash report's stack and the code;
   nobody forced it. It is the first job
   (`~/kajo-scratch/jit-report-race/brief.md`), and a developer's session
   under the hot JIT can crash the same way.
 - No green night exists yet, and no night started by launchd has been
   seen. The A/B against a last green night and the "nothing new" rule
   were shown on fixtures and stand-ins.
 - `apps`, `new-check`, `ios-check`, `arc-check` and `swift-test-load`
   are in no night. Decided, not done: `apps` and `new-check` join the
   night (about ten minutes).
 - A Smalltalk-only diff now waits about 23 minutes before a push, where
   its old tier took about 17: it runs the clean build and the Swift
   suite now. A diff of `Package.swift` sums to 34 minutes, over the
   30-minute target.
 - The weekly run has not run whole since its functions moved to
   `scripts/gates-lib.sh` (first on 2026-12-28).
 - One margin is THIN in the night's loaded sanitizer: `stall.idle.rings`
   548 of 600 s (at most 440 in the kept tables since 2026-12-15). Cause
   not known.
 - The saving in tokens reaches a running session only when its context
   is rebuilt: the agent of steps C and D started with the old AGENTS.md
   (350 000 tokens), the next one, after this session's context was
   summarized, with the new (46 000).
 - Step E (`docs/INVARIANTS.md`, `docs/STATUS.md`) is not built. The
   lessons are sorted by keyword, with duplicates not merged.

## What was decided

 - AGENTS.md holds what binds every change and where to read the rest:
   7 KB, capped at 12 KB and with no import by `scripts/check-tier-test.sh`.
   Nothing is appended to it. Records are short, with one line in
   `docs/decisions/INDEX.md`; what is open is `docs/OPEN.md`; a lesson
   goes to its area's file in `docs/lessons/`; `docs/GATES.md` and
   `docs/STRUCTURE.md` say what is, and are replaced, not extended.
 - What a change owes follows its kind (`docs/PROCESS.md`): a fix to a
   test or a gate script, a bug fix in product code, a feature outside
   the core, the core's protocols, a default or a speed claim.
 - `just check` is the fast gate: `check-tier-test`, `clean-build`,
   `swift-test`, `kernel-test`, `jit-default`, and the short gates the
   diff's files owe (the table in `docs/GATES.md`). A docs-only diff runs
   nothing. `--full` and `--tier` run the tiers as before; `--only` runs
   named gates (the protocol kind's four).
 - `scripts/nightly.sh` runs the slow gates at 02:00 on Tuesday to
   Sunday as a LaunchAgent, into `~/kajo-nightly/<date>/` with a
   `summary.md` whose first line is GREEN, RED or PARTIAL. It refuses
   beside a process of Kajo, a weekly run in progress, on a Monday before
   the weekly's done line, and when HEAD is the last counted night's
   commit. A failed night is the next morning's first job.
 - An expected result is listed in `scripts/expected-results.txt` (whole
   files, or lines of a file by a regular expression); `just check` and
   the night's summary print `EXPECTED RESULTS CHANGED: <file>`, and the
   commit, the hand-back and the report to the owner say it. Nothing
   fails by it.

## What was measured

 - The fast gate on e52e385b (the agent): `failed=0` in 1128 s
   (`check-tier-test` 41, `clean-build` 21, `swift-test` 782,
   `kernel-test` 140, `jit-default` 143). Timed after it: `linux` 172,
   `apps` 173, `new-check` 400.
 - The first night on e52e385b: 11 872 s; 12 of 13 gates rc 0, every
   `leftover=0`; `tsan-load` 7179 s; the A/B level (0.995 to 1.003,
   checksums the same) against f00bcab7.
 - 40 broken variants of the new checks each fail as wanted (the agent,
   in scratch clones; two checks were tightened by them).
 - The gate lists under `--full` and `--tier` equal the ones before for
   18 kinds of diff and the three tiers, but for the new `mode:` and
   expected-results lines.

## The main session's check (on 76868174)

 - `just check` for real: `failed=0` in 1127 s, five gates, every end line
   rc 0 and `leftover=0` (`~/kajo-scratch/process-2/verify-cd/check/gates.log`).
 - `scripts/check-tier-test.sh` alone: 442 checks, ok.
 - `just check --dry-run`: the five gates, `tsan-load` and `linux` left to
   the night, `apps` and `new-check` to the weekly run. `--full`: the
   Swift tier's gates; `--tier core` 24 with the scripts' own test,
   `--tier smalltalk` 8.
 - Planted in a scratch clone: one digit of a checksum in
   `scripts/golden.sh` is named as a changed expected result, a comment
   in the same file is not, a byte in a fixture is.
 - `scripts/nightly.sh` with a stand-in clock and logs refuses on a
   Monday with no weekly done line, beside a weekly run in progress, and
   says "nothing new" on the last counted night's commit.
 - The diff 15821f38..76868174 touches scripts, the justfile and docs
   only; no process was alive and nothing was loaded into launchd.
 - The crash report's stack and the three readers of the record, read.

## Not verified

 - A night started by launchd; a GREEN night; the weekly run after the
   move; a fast gate over a real product diff in one run.
 - The agent's 40 variants and its 18 lists were read, not repeated (three
   planted changes and four dry runs of the main session's own).
 - Each sanitizer run leaves one crash report of a test helper that
   aborts while the sanitizer starts (`tsan.module_ctor`), and the gate
   reads rc 0; eleven since 2026-12-17. Not looked at.
