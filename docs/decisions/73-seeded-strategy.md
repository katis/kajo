# The seeded scheduler's strategy, measured: a walk that keeps the token 0.9 does not weaken with the points

The owner's answer to decision 70's question 2 (2026-12-03: "Yes, as
recommended": a strategy that does not weaken with the number of points
is measured before any module adds points). Measured by the main session
the same afternoon in a scratch copy of the tree; no file of the
repository changed for it. Work files: `~/kajo-scratch/seeded-strategy/`.
The change it proposes is briefed as `docs/modules/seeded-walk.md` and is
not built.

## Not verified, said first

- **One range of seeds.** The best of nine arms was chosen on seeds 1 to
  2000. Nothing was run on other seeds; the brief's part 1 does that
  before the default changes.
- **`hazardRule` is found in about 1 seed of 85 by either walk** (23 and
  24 of 2000). In a 200-seed budget a fault of that rate is missed about
  one time in eleven. No arm improved it.
- **Why the priority strategy with a yield rule never found `hazardRule`
  and found `internNoSecondLookup` 0 to 40 times was not read.**
- The priority strategy's step count for a variant was taken from the
  random walk's runs, as the rule said. Its own runs have other lengths.
- The scratch copy's two changes were never committed: a probe suite in
  the variants' test file, and one option in `Platform/Seeded.swift`
  (under the priority strategy a thread at a yield point is lowered below
  every other), used by three arms only.
- Before the arms, a smoke run of 20 seeds of the present strategy was
  read (`out/smoke-A.txt`), after the rule was written.

## The rule

`rule.txt` (2026-12-03 16:38:56, before the scratch tree was built). Nine
arms, each with the VM words' points on and off: the random walk keeping
the token with probability 0.5 (the default), 0.9 and 0.98; the
scheduler's priority strategy (`pct`) at depths 2, 3 and 5 as it is; and
the same three with the yield rule. For each of the eight variants: hits
(of broken seeds 1 to 2000, how many fail the variant's own check),
others (runs that end any other way), and 200 unbroken seeds. An arm is
eligible with no unbroken failure and no variant with others above 20;
it does not weaken when, for each of the seven findable variants, hits
with the points on are at least half of hits with them off; its score is
its smallest hits with the points on. The default is proposed for change
only when the best eligible arm is not the default, does not weaken,
scores 10 or more, and scores four times the default or more.

## Numbers

All 144 lines were read (`out/read.txt`, made by `read.py` from
`out/arm-A.txt` to `arm-I.txt`). Hits of 2000 broken seeds, the VM words'
points on, and off in brackets:

| Arm | stopReleasedAsParked | publishBeforeClearing | internNoSecondLookup | youngDeletionBarrier | hazardRule | secondHandshake | handshakeStackScan |
|---|--:|--:|--:|--:|--:|--:|--:|
| A, walk 0.5 (the default) | 1 (80) | 2000 (2000) | 2000 (2000) | 457 (431) | 23 (8) | 452 (421) | 1041 (935) |
| B, walk 0.9 | 366 (502) | 2000 (2000) | 1911 (1912) | 387 (384) | 24 (35) | 369 (366) | 982 (947) |
| C, walk 0.98 | 186 (167) | 1953 (1960) | 1501 (1531) | 186 (159) | 10 (18) | 182 (152) | 985 (977) |
| G, pct 2, yield rule | 3 (6) | 49 (53) | 0 (0) | 103 (48) | 0 (0) | 103 (48) | 1960 (1958) |
| H, pct 3, yield rule | 7 (15) | 96 (124) | 10 (8) | 182 (81) | 0 (0) | 182 (81) | 1923 (1933) |
| I, pct 5, yield rule | 12 (33) | 259 (300) | 40 (46) | 288 (146) | 0 (0) | 288 (145) | 1860 (1879) |

Arms D, E and F (the priority strategy as it is) are not eligible: on
`handshakeStackScan` 51 of the first 112 to 175 seeds ran past the step
bound, and unbroken seeds did too (2, 2 and 4). They found `hazardRule` 0
times.

`enterZero` had 0 hits in every arm and both settings, as decision 70
says it must.

| Arm | Eligible | Does not weaken | Score |
|---|---|---|--:|
| A, walk 0.5 | yes | no (`stopReleasedAsParked` 1 against 80) | 1 |
| B, walk 0.9 | yes | yes | 24 |
| C, walk 0.98 | yes | yes | 10 |
| D, E, F | no | | 0 |
| G | yes | yes | 0 |
| H, I | yes | no | 0 |

Arm A's first failing seeds are decision 70's own (10, 10, 1, 55, 1, 1571
and 1 with the points on; 4, 4, 2, 70 and 47 with them off), so the probe
counts what the search counts. Under arm B the first failing seeds with
the points on are 4 (`stopReleasedAsParked`), 1, 1, 1, 57 (`hazardRule`),
1 and 1: all seven inside the 200-seed budget.

## Read

- By the rule, arm B is proposed as the default: it is eligible, it does
  not weaken, its score is 24, and the default's is 1.
- The default weakens as decision 70 said, and by a number: the VM
  words' points took `stopReleasedAsParked` from 80 failing seeds of 2000
  to 1. Decision 70 read that as one seed that moved from 47 to 1571.
- The walk at 0.5 was chosen on toy programs of 10 to 30 steps, where it
  won (decision 62). On the VM's variants it is the weakest of the three
  walks on the one fault that needs a long run of one thread, and level
  with 0.9 elsewhere.
- The priority strategy is not a candidate as the scheduler has it. A
  thread that spins at the highest priority never gives way, and with a
  yield rule it misses two variants.

## Decided

- The change is a module of its own, briefed:
  `docs/modules/seeded-walk.md` (the default `keep` 0.9 after a check on
  seeds 2001 to 4000, the gate's seeds found again, the core tier). It is
  built under the owner's answer above, which approved the module
  "measured first"; the owner may reverse it.
- No arm and no number was added after a count was read.

## Open questions

None of this record's. The brief carries two (the variants' budget; the
hit-counting probe kept in the test file), each with a recommendation.

## Since, 2026-12-04

The change is built: `75-seeded-walk.md`. Its part 1 checked the walk at
0.9 on seeds 2001 to 4000 under a rule written first (373 failing seeds of
2000 for `stopReleasedAsParked` against 2 under the walk at 0.5; the
smallest count 30, `hazardRule`), and the main session read seeds 4001 to
6000 with the committed hit count (388 against 4; the smallest 33). The
seeded build's default walk keeps the token 0.9 (76aa44c) and the gate's
seeds were found again (cd0cea8): all seven variants are inside the
200-seed budget, `stopReleasedAsParked` at seed 4.
