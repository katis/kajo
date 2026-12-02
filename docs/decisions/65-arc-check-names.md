# `just arc-check` names each function it does not find

The second half of the owner's answer to decision 63's question 10
(2026-11-30: "Ok, do delay queue first, then the other one"). Built by the
main session on 2026-11-30, a gate script only, with no brief and no build
agent: `scripts/check-hot-path-arc.sh`, commit 1e3301d. Found by the seeded
scheduler's module (decision 62) and counted again by the Delay queue's
(decision 64).

## Not met and not verified, said first

- The tier the tool named for this diff, the Swift tier, has no `arc-check`
  gate. The changed gate was run by hand, twice (below), not by a tier.
  `docs/PLAN.md`'s row had named a core-tier run; one was not run, because
  no code changed and the core tier of the same code had passed three hours
  before (6973f18, decision 64).
- The five functions the gate did not find read clean now. Nothing says
  they were clean on every commit between the day each name went stale and
  today. When each went stale was read for two of the five only (the
  `attemptToModify…` pair, renamed in 720acc6).
- The gate reads the toolchain first on PATH (swift.org 6.4.2) for the Mac,
  as before. Xcode's toolchain and the iOS target were not read.

## What was wrong

`just arc-check` holds a table of the functions of the hot paths. For each
it reads the release disassembly and fails on a retain or a release. A name
of the table that matched no symbol was skipped without a line.

The gate did have a floor: it failed when it found fewer symbols than it
had names. But it compared a count of symbols with a count of names, and
six names match more than one symbol (a function and its specialization).
On 6973f18 it found 151 symbols for 147 names, so the floor held, while
five names matched nothing
(`~/kajo-scratch/delay-queue/check/arc-check.txt`):

| The table asked for | What the code has |
|---|---|
| `storeRefused` with 8 arguments | 9 arguments |
| `signalLocked` with 2 arguments | 3 arguments |
| `copySlots` with 9 arguments | 10 arguments |
| `attemptToModifyFromStore` | `modificationForbiddenFromStore` |
| `attemptToModifyFromPrimitive` | `modificationForbiddenFromPrimitive` |

Decision 62 had recorded four. `signalLocked` is the fifth.

## What was built

- The five names are corrected.
- The gate keeps the set of names it found, for the functions and for the
  fifteen atomics probes. After the checks it prints one line,
  `names: <found> of <wanted> found (...)`, then a line `NOT FOUND: <object>
  <name>` for each name with no symbol, and exits 2 with a `FAIL:` line that
  says what to correct.
- `KAJO_ARC_PLANT=<Object>:<name>` adds one wanted name for a run, so that
  the failure path can be run by hand without an edit of the table.

## Numbers

| Run | File | `names:` line | Exit |
|---|---|---|---|
| The gate alone on 1e3301d | `~/kajo-scratch/arc-names/run-1.txt` | 162 of 162 found (157 symbols of 147 functions, 15 of 15 atomics probes) | 0 |
| The same with `KAJO_ARC_PLANT='Scheduling:signalLocked(_:_:)'` | `run-planted.txt` | 162 of 163 found; `NOT FOUND: Scheduling signalLocked(_:_:)` | 2 |

The five functions, now checked, each with no retain and no release:
`storeRefused` (15 and 38 instructions, two symbols), `signalLocked` (170),
`copySlots` (277), `modificationForbiddenFromStore` (81) and
`modificationForbiddenFromPrimitive` (234).

## Gates

`scripts/check-tier.sh --dry-run origin/master` named the Swift tier (one
file, a script). `just check origin/master` on 1e3301d:
`~/kajo-scratch/arc-names/check/gates.log`, last line `check-tier done swift
failed=0 3751s`; every line names 1e3301d, every gate `rc=0 leftover=0`.

| Gate | Here | The last Swift tier (9dd2536, gate reliability) |
|---|---|---|
| clean-build | 20 s | 20 s |
| swift-test | 313 s | 305 s |
| tsan-load | 2788 s | 2612 s |
| kernel-test | 131 s | 127 s |
| linux | 97 s | not in the tier then |
| apps | 128 s | 128 s |
| new-check | 274 s | 272 s |

Tests: 506 in 7 suites (the VM's), 178 in 33, 39 in 6, 2 and 3, each in the
plain gate and in the loaded sanitizer gate; 0 ThreadSanitizer reports. The
Linux gate: build, golden (12 kernels) and the kernel tests (271 of 271,
`verify=all`). The margins table has no THIN and no PAST row. Run by hand
beside the tier: `scripts/check-tier-test.sh`, 148 checks, ok
(`~/kajo-scratch/arc-names/check-tier-test.txt`). No process and no
container of Kajo was alive after the run.

## Found, and not this module's

- A change to a gate's own script does not owe that gate. The tier tool
  reads paths: `scripts/check-hot-path-arc.sh` is not under a core
  directory, so its change named the Swift tier, which does not run
  `arc-check`. `check-tier-test` is owed by a list of scripts; this script
  is not on it either.

## Open questions

1. Does a change to `scripts/check-hot-path-arc.sh` owe the gate
   `arc-check` in `scripts/check-tier.sh`, as a change to the tier scripts
   owes `check-tier-test`? Recommended: yes. It is a few lines of the tier
   tool and its test, in the Swift tier; the other gate scripts
   (`golden.sh`, `native-check.sh`, `seeded.sh`) are read for the same gap
   at the same time. Whether they have it was not read here.

## The owner's answer, 2026-12-02

"Choose the best possible options for the future" (said of this question
and decision 64's four). The main session chose yes, and the wider form:
every gate's own script owes its gate, and every file under `scripts/` has
a row that says what it owes. Built the same evening:
`67-gate-scripts.md`. `golden.sh`, `native-check.sh` and `seeded.sh` had
the same gap; so had the A/B's and the matrices' scripts.
