# 139. The invariants list and the status page

2026-12-24. Module: `docs/modules/process-2.md`, step E and "E as built".
Built by a build agent from 2b0ba28b (f281b76c, e066dd6e), verified by the
main session under a rule written first
(`~/kajo-scratch/process-2/verify-e/rule.txt`). The last of the owner's
four changes of 2026-12-23 ("Yes to all four").

## What is not met, first

 - Eleven of 202 rules have no check, and say `none`: SAFE-16 (workers
   are OS threads), SAFE-17 (no global mutable state), INT-18 (no class
   or existential on a hot path), IMG-13 (a release image changes no
   class), HOST-1 and HOST-2 (no oop across the host surface; no heap
   read outside the VM), DEV-6 (no token in a log), PLAT-4 (`unsafe`
   outside the core), TEST-3, TEST-10 and TEST-13 (how work is done).
 - IMG-13 looked checked and is not: its Smalltalk test returns at once
   in a development image, and no gate runs it in a release image. It
   passed once by hand. A small test fix, not done.
 - The checks were matched to the rules by reading (the switches'
   comments, the tests' names and comments, the module docs), not by
   running each variant. The test knows that a named check exists, not
   that it would fail without the rule, nor that a sentence is true.
 - Three status cells are `unknown`. No device ran anything for this:
   the iOS column is read from records and the weekly run of 2026-12-21.
 - A docs-only diff runs no gate: an edit of the two files alone is read
   by the next push that is not docs only.

## What was decided

 - `docs/INVARIANTS.md`: one row a rule, with an id that is never reused
   (14 areas), where it is stated and the check that holds it, as a kind
   and a name (`test`, `variant`, `by-hand`, `verifier`, `model`, `claim`,
   `kernel`, `gate`, `script`) or `none`. A rule's row comes in the commit
   that adds the rule.
 - `docs/STATUS.md`: 24 features by macOS, iOS and Linux, each cell
   **solid**, **works**, **experimental**, **not built** or **unknown**,
   by what files show: solid needs a nightly or weekly gate on that
   platform and no line in `docs/OPEN.md`. A change that moves a cell
   changes it in the same commit.
 - `Tests/KajoVMTests/InvariantsTests.swift` reads both, in `swift-test`
   and on Linux: it fails on a repeated id, an empty cell, a named check
   that does not exist, a broken variant no row names, a count of `none`
   that is not the number at the top, a cell with none of the words, and
   a solid or works cell with no gate of the night or the week.
 - Two sentences of AGENTS.md said more than holds and were corrected by
   the main session: a kept token does lie in a file (of mode 0600, ADR
   0011), and `unsafe` is used through the whole core (8813 times in
   `Sources/KajoVM/`, 240 outside it), not in three of its areas.
 - Left out of the list as not true as written: "nothing outside the
   object memory computes a body address" (generated code does, ADR
   0015); `become:` for every pair or none (stated for reshape only).

## What was measured

 - On e066dd6e (the agent): the fast gate `failed=0` in 1319 s; Linux's
   VM tests 790, 0 failed; thirteen planted faults each fail with their
   own line.
 - The main session: the diff touches docs and one test file; a sample
   fixed before reading (every 20th row, ten rows) had no row whose check
   is about something else; the suite alone, rc 0; two planted faults of
   its own, each named; three status cells checked against the gates
   that exist. After its own edits of PLAT-4 and AGENTS.md: the suite
   alone again, rc 0.

By the status page as it stands: solid 14, works 28, experimental 7, not
built 20, unknown 3.

No expected result changed.
