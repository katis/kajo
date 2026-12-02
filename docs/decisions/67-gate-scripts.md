# A gate's own script owes that gate

The owner's answer to decision 65's question (2026-12-02: "Choose the best
possible options for the future"; the main session chose yes, and the
wider form). Built by the main session the same evening, two gate scripts,
commit 6f64f47. Work files: `~/kajo-scratch/gate-scripts/`.

## What was wrong

The tier tool chooses gates from the paths a diff touches. A script under
`scripts/` is in no core directory, so a change to one chose the Swift
tier, and the Swift tier does not run `arc-check`, `golden`, the three
native gates, `seeded`, the A/B or the matrices. Decision 65 changed the
speed-path check's script and its tier ran without the speed-path check.

## What was built

- `script_owes` in `scripts/check-tier.sh`: a row for every file under
  `scripts/`. A row names the gates the script's change owes beyond its
  tier's own, or `none` with the reason beside it.

  | Script | Owes |
  |---|---|
  | `check-hot-path-arc.sh` | `arc-check` |
  | `golden.sh` | `golden` |
  | `native-check.sh` | `native-golden`, `native-kernel-test`, `native-cc` |
  | `seeded.sh` | `seeded` (and `check-tier-test`, as before) |
  | `ab.sh`, `ab-table.py` | `ab` |
  | `mac-shell.sh`, `shell-matrix.sh`, `shell-report.py` | `matrix-mac` |
  | `device-rows.sh`, `device.sh` | `matrix-iphone` |
  | the others (26 files) | `none`: run by a gate every tier has, the tier tool's own, the weekly run's own, or run by hand |

- The owed gates run after the tier's own, in the core tier's order, each
  once. The core tier, which has them all, is unchanged.
- A file under `scripts/` with no row is printed as `UNKNOWN script` and
  owes `check-tier-test`, which fails until the row is written. A new
  script cannot be added without saying what it owes.
- The A/B's base commit and the device's identifier are set whenever the
  gate that needs them is in the list, not for the core tier only.

## Tests

`scripts/check-tier-test.sh`: 204 checks (148 before). The gates of each
owing script; three scripts together in the core tier's order; a core diff
with a script, unchanged; every tracked file under `scripts/` has a row; a
planted script with no row is said and owes the test; the Swift tier's `ab`
has a base and its device rows a device.

Two broken variants, each run in a scratch clone and not committed:

| Variant | File | Result |
|---|---|---|
| The speed-path check's row removed | `broken-v1.txt` | rc=1, 6 FAIL lines, the first five naming the script |
| The owed gates never appended | `broken-v2.txt` | rc=1, 16 FAIL lines |

## Gates

`scripts/check-tier.sh --dry-run origin/master` named the Swift tier with
`check-tier-test` first (two files, both gate scripts; neither owes a gate
of its own). `just check origin/master` on 6f64f47:
`~/kajo-scratch/gate-scripts/check/gates.log`, last line `check-tier done
swift failed=0 3655s`; every line names 6f64f47, every gate `rc=0
leftover=0`.

| Gate | Here | The last Swift tier (1e3301d) |
|---|---|---|
| check-tier-test | 31 s, 204 checks | not owed then (30 s and 148 checks by hand) |
| clean-build | 21 s | 20 s |
| swift-test | 313 s | 313 s |
| tsan-load | 2657 s | 2788 s |
| kernel-test | 130 s | 131 s |
| linux | 98 s | 97 s |
| apps | 130 s | 128 s |
| new-check | 275 s | 274 s |

Tests: 506 in 7 suites, 178 in 33, 39 in 6, 2 and 3, each in the plain gate
and in the loaded sanitizer gate, the counts of the last tier; 0
ThreadSanitizer reports. The Linux gate: build, golden (12 kernels), the
kernel tests 271 of 271. The margins table has no THIN and no PAST row. No
process and no container of Kajo was alive after the run.

## Not done and not verified

- No gate that this rule adds to a Swift tier has run inside a Swift tier
  yet: this change's own diff owes none of them. The first such run is the
  Delay row's (`matrix-mac`).
- A change to the `justfile` owes nothing of its own. A recipe a gate runs
  can change there without its gate; not looked at.
- `device.sh` and `device-rows.sh` now put the iPhone's rows into a Swift
  tier. With no phone attached that gate fails, and says so.

## Decided

- The wider form, not the one script: the same gap was open for ten
  more scripts.
- The matrices' scripts owe the Mac's matrix (about 13 minutes); the
  device's scripts owe the iPhone's rows (about 14). The lesson of the
  device rows that died in a tier's fourth hour is the reason.

## Open questions

None. The owner may reverse each choice above.
