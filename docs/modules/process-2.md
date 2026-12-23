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

Steps A and B are built (below). Steps C, D and E are not.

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

### C. The fast gate and the nightly run (a build agent; not built)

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

### D. The expected-results flag (the same agent; not built)

 - `scripts/expected-results.txt`: the paths and patterns of the files a
   gate compares with. `check-tier.sh` prints `EXPECTED RESULTS CHANGED:
   <file>` for each file of the diff that matches, first and in
   `gates.log`; the exit status does not change.

### E. Invariants and status (not built)

 - `docs/INVARIANTS.md`: numbered by area, one sentence each, with the
   verifier, test, model claim or broken variant that holds it; "none" is
   a visible gap. A table test fails on a row whose named check does not
   exist.
 - `docs/STATUS.md`: feature by platform (macOS, iOS, Linux): solid,
   works, experimental or not built, with what each lacks.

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
