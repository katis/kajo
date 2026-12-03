# The seeded scheduler's walk keeps the token nine times in ten

## Status

Brief, 2026-12-03. Decision 70 (the seeded points) asked: "Is a strategy
that does not weaken with the number of points measured for the seeded
scheduler?", as a small module in the seeded build, measured first. The
owner answered on 2026-12-03 in the words "Yes, as recommended". The main
session measured the same day (decision 73) and the rule written before
the measurement proposed this change. This brief is the change.

## What it is

At a scheduling point the seeded scheduler's random walk lets the running
thread keep the token with a probability `keep`, and else draws a runnable
thread (`SeededStrategy.randomWalk`, `Seeded.defaultStrategy` in
`Sources/KajoVM/Platform/Seeded.swift`). `keep` is 0.5. It was chosen on
three toy programs of 10 to 30 steps (decision 62).

A fault that needs one thread to run through many points without a switch
is met by that walk with a chance that halves at each point. When ten VM
words became points (decision 70), `countReleasedAsParked` went from 80
failing seeds in 2000 to 1.

This module makes the default `keep` 0.9, after a check on seeds the
measurement did not use, and finds the gate's seeds again. It changes the
seeded build only; the default build's code is equal byte for byte.

## What is known

Check these before building on them.

- Decision 73's measurement (`~/kajo-scratch/seeded-strategy/`: `rule.txt`
  with its time, `out/arm-A.txt` to `arm-I.txt`, `out/read.txt`). Failing
  seeds of 2000 for the seven findable variants, the VM words' points on
  (off in brackets):

  | Variant | keep 0.5 | keep 0.9 | keep 0.98 |
  |---|--:|--:|--:|
  | `stopReleasedAsParked` | 1 (80) | 366 (502) | 186 (167) |
  | `publishBeforeClearing` | 2000 (2000) | 2000 (2000) | 1953 (1960) |
  | `internNoSecondLookup` | 2000 (2000) | 1911 (1912) | 1501 (1531) |
  | `youngDeletionBarrier` | 457 (431) | 387 (384) | 186 (159) |
  | `hazardRule` | 23 (8) | 24 (35) | 10 (18) |
  | `secondHandshake` | 452 (421) | 369 (366) | 182 (152) |
  | `handshakeStackScan` | 1041 (935) | 982 (947) | 985 (977) |

  `enterZero` had 0 in every arm. No unbroken seed of 200 failed in any
  random-walk arm. Under 0.9 the first failing seeds were 4, 1, 1, 1, 57,
  1 and 1 in the table's order.
- The scheduler's `pct` did not pass: as it is, runs go past the step
  bound (a thread that spins on a yield at the highest priority never
  gives way), and with a yield rule added in a scratch copy it found
  `hazardRule` 0 times in 2000.
- The measurement chose among nine arms on seeds 1 to 2000. Nothing was
  run on other seeds.
- The scratch tree's two changes (`tree/`, the probe suite at the end of
  `Tests/KajoVMTests/Seeded/SeededVariantTests.swift` and one option in
  `Seeded.swift`) are not in the repository.
- The gate: `scripts/seeded.sh` (`just seeded`), `variantGateSeeds` and
  `variantBudget` in `SeededVariantTests.swift`, the toys'
  `theStrategyCandidates`, `SeededWordTests`, `randomProgramsAgreeUnderSeeds`.
  Last run: `~/kajo-scratch/seeded-points/check-2/seeded.txt` (62 s).
- The last core tier is `~/kajo-scratch/seeded-points/check-2/` (66ef0e4),
  unless a later module's is named in the prompt.

## Starting positions

To be measured in part 1. Say where one was wrong.

1. On seeds 2001 to 4000, with the points on, `keep` 0.9 finds each of
   the seven variants in 10 seeds or more of 2000, and its smallest count
   is at least four times that of 0.5.
2. No unbroken run fails under 0.9: the variants at their rule values,
   the toys' right forms, the smallest VM and the random programs under
   seeds.
3. The three toy faults are still found within the toys' budget of 1000
   (decision 62 read first failing seeds 5, 50 and 5 for 0.9).
4. The gate takes no longer: a run's steps do not grow with `keep`.
5. The default build does not change: its code sections are equal byte
   for byte before and after.

## Parts

1. **Check on fresh seeds; build nothing before the rule.** Write the rule
   to a file with its time: position 1 as the clause that must hold, read
   from hits of seeds 2001 to 4000 for `keep` 0.5 and 0.9, the points on
   and off. The counting needs the probe of the scratch tree; rebuild it
   from the commit in a scratch copy (the main session's patch is in
   `~/kajo-scratch/seeded-strategy/tree/`), with the seed range from the
   environment. If position 1 fails, stop: the default stays, and the doc
   says so with the table.
2. **The default.** `Seeded.defaultStrategy` becomes `randomWalk(keep:
   0.9)`, with the comment naming both measurements.
3. **The gate's seeds.** `variantGateSeeds`: for each found variant the
   first failing seed under the new default and the two before it (seeds 1
   to 3 where it is the first), from a search of seeds 1 to 200.
   `stopReleasedAsParked` comes back inside the budget; its comment and
   the wide search's note change. A hit-count line for each variant (hits
   of 200) is printed by the search so the next reader sees a rate, not
   only a seed.
4. **The toys.** `theStrategyCandidates` still prints the three
   candidates; whatever asserts the default's first seeds is read and set
   from a run.
5. **The doc**: "As built" at the end of this file. The seeded
   scheduler's doc (`docs/modules/seeded-scheduler.md`, "The strategy")
   gets a dated note that points here; its text stays.

## Tests

- The gate `just seeded` passes with the new seeds, and each found
  variant's ten replays are equal (steps and hash).
- The variants at their rule values: 200 seeds, 0 failing, each.
- Broken variant of this module, by hand: the default set back to 0.5
  with the new gate seeds fails the gate on at least one variant (it
  shows that the seeds test the strategy and not only the switch).
- `SeededRuleTests`, `CoreWordRuleTests`, `PlatformRuleTests` pass
  unchanged.

## The bar

1. The rule's file has a time before part 1's counts, and position 1
   holds on seeds 2001 to 4000.
2. All seven found variants are found inside the 200-seed budget under
   the default, `stopReleasedAsParked` among them; `enterZero` is not
   found.
3. 0 unbroken failures in every seeded suite.
4. The default `kajo`'s code sections are equal byte for byte before and
   after, and it holds no symbol of the scheduler (the gate's own check).
5. The gate `seeded` takes no more than 1.2 times its last time.
6. The core tier passes on the final code commit in one log.

## Rules of the house that bind here

From `AGENTS.md`; read each in full there.

- More points make a random walk weaker; after a change every found
  variant is searched again in the same budget, and "found" is said with
  its budget.
- A scheduler's reach is its list of points; choose the variants and the
  budget before the first search.
- A broken variant tests the checker as well as the product.
- The cheapest proof that a product build did not change is the two
  binaries' code sections compared byte for byte.
- A source line number is an operand: an edit keeps its file's line count
  or the diff is expected and said.
- A changed gate script is run once on its own before the gate run.
- A test that reads source has a planted case for each form it must find.

## Not in this module

- Any new point, any new variant, a store buffer.
- `pct`: it stays in the scheduler as it is. A yield rule for it is not
  built.
- A finer search for `keep`. One value was measured to pass; the module
  checks it and takes it.
- The default build, the models, any protocol.

## Deliverables

- The code and tests above, committed as the work goes; part 1's rule
  committed or copied with its time before the counts.
- This file's "As built": the rule and its time, part 1's table, the new
  gate seeds with their hits of 200, the bar item by item with the ones
  not met first, each starting position right or wrong, deviations, not
  done, found and not this module's, the open questions with what was
  built.
- `~/kajo-scratch/seeded-walk/`: the scratch tree and its runs, the
  searches, the tier's `check/`.

## Open questions

Build the recommended option; bring the decisions back.

1. `hazardRule` fails about 1 seed in 85 under either walk. In a budget of
   200 seeds a fault of that rate is missed about one time in eleven. Does
   the variants' budget stay 200? Recommended: yes for the gate (it holds
   known seeds); a search for a new variant says its hits of 2000.
2. Does the probe that counts hits become part of the test file (behind
   an environment variable, as the search is)? Recommended: yes; the next
   strategy question is then one command.
