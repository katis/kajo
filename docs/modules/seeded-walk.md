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

## As built

Built 2026-12-03 by a build agent from 9c5fd5a. Toolchain: swift.org 6.4.2
through swiftly, first on PATH (`swift` and `clang` both
`~/.swiftly/bin`; `~/kajo-scratch/seeded-walk/part1/env.txt`,
`search/env.txt`). Work files: `~/kajo-scratch/seeded-walk/`.

### Not met, said first

- Nothing of the bar: the tier passed (the last section).
- Nothing else of the bar is unmet. Two things are not verified:
  `hazardRule` is still found in about 1 seed of 100 (2 of 200 in the gate's
  search, 30 of 2000 on the fresh seeds), so the gate holds it at known
  seeds, not at a rate; and the walk at 0.9 was checked on one more range of
  seeds (2001 to 4000), not on others.

### Part 1: the check on fresh seeds

The rule (`part1/rule.txt`, written 2026-12-03 21:21:11, sha256
97aa6e7b...; `rule-time.txt` and `rule-copy-with-time.txt`; the scratch
tree's build began at 21:21:37, the first count at 21:23:32): a copy of
9c5fd5a with decision 73's probe (`part1/tree.diff`: the probe suite and
its `run(seed:broken:options:)` helper, the seeds from
`KAJO_STRATEGY_FIRST`, arms A and B only, `Platform/Seeded.swift`
unchanged); arms A (keep 0.5) and B (keep 0.9), each with the VM words'
points on and off; broken seeds 2001 to 4000, unbroken 2001 to 2200. The
clause, from the points-on lines: B finds each of the seven findable
variants 10 times or more, and B's smallest count is at least four times
A's. A hit of `enterZero` or any unbroken failure under B stops the module.

Hits of 2000 broken seeds (2001 to 4000), points on and off in brackets
(`part1/out/arm-A.txt`, `arm-B.txt`, read by `part1/read.py` into
`part1/out/read.txt`; 32 lines):

| Arm | `stopReleasedAsParked` | `publishBeforeClearing` | `internNoSecondLookup` | `youngDeletionBarrier` | `hazardRule` | `secondHandshake` | `handshakeStackScan` | `enterZero` |
|---|--:|--:|--:|--:|--:|--:|--:|--:|
| A, walk 0.5 (the default) | 2 (67) | 2000 (2000) | 2000 (2000) | 425 (405) | 21 (4) | 418 (399) | 1032 (966) | 0 (0) |
| B, walk 0.9 | 373 (512) | 2000 (2000) | 1888 (1919) | 404 (403) | 30 (37) | 388 (390) | 970 (928) | 0 (0) |

B's smallest is 30 (`hazardRule`), A's is 2 (`stopReleasedAsParked`):
30 is at least 8, and every B count is 10 or more. The clause HOLDS.
`enterZero` 0 in all four; no broken run ended any other way; no unbroken
seed failed or ended otherwise in either arm. Read, not deciding: B does
not weaken (on at least half of off for every variant); steps per broken
seed, points on, are equal or lower under B but for `handshakeStackScan`
(686 against 596). The numbers stand beside decision 73's on seeds 1 to
2000 (A 1, B 366 for `stopReleasedAsParked`; B's smallest there 24, here
30).

### Part 2: the default

`Seeded.defaultStrategy` is `randomWalk(keep: 0.9)`
(`Sources/KajoVM/Platform/Seeded.swift`, under `#if KAJO_SEEDED`), the
comment naming decision 73 and this module's part 1; the file's line count
is kept. Commit 76aa44c.

The default build's code sections (bar item 4; `scripts/cmp.sh` in the
scratch directory: `git archive` of each commit into `cmp/a` and `cmp/b`,
paths of one length, the release `kajo` of each, sections extracted with
`segedit`). 9c5fd5a against 76aa44c (`cmp-76aa44c/compare.txt`) and against
cd0cea8, the final code commit (`cmp/compare.txt`): `__TEXT,__text`
(1 860 576 bytes), `__stubs`, `__const`, `__cstring`, `__swift5_typeref`,
`__unwind_info` and `__eh_frame` equal byte for byte, the segment sizes
equal and the UUID the same. The whole files differ in 615 bytes
(`cmp-76aa44c/binary-diff.txt`): 295 are the tree's directory name (`a`
against `b`) in the symbol table's paths, 320 lie in the code signature.

### Part 3: the gate's seeds

The search (`KAJO_SEEDED_SEARCH=all`, seeds 1 to 200, the VM words' points
on, the new default; `search/search-all.txt`) now runs every seed of its
budget and prints `seeded variant=<v> hits=<n> of=<budget> first=<seed>
strategy= vmWordPoints=`:

| Variant | hits of 200 | first | steps | hash | replays | unbroken 200 | gate seeds |
|---|--:|--:|--:|---|--:|--:|---|
| `stopReleasedAsParked` | 28 | 4 | 2274 | d73c0a4803f5c52a | 10/10 | 0 failing | 2, 3, 4 |
| `publishBeforeClearing` | 200 | 1 | 11374 | 33267b7846c34072 | 10/10 | 0 failing | 1, 2, 3 |
| `internNoSecondLookup` | 189 | 1 | 4654 | 9e4948722f0549ae | 10/10 | 0 failing | 1, 2, 3 |
| `youngDeletionBarrier` | 45 | 1 | 493 | acdf9eac86206d0d | 10/10 | 0 failing | 1, 2, 3 |
| `hazardRule` | 2 | 57 | 38341 | 8083a797527fd091 | 10/10 | 0 failing | 55, 56, 57 |
| `secondHandshake` | 45 | 1 | 475 | a72f80d741a7956c | 10/10 | 0 failing | 1, 2, 3 |
| `handshakeStackScan` | 106 | 1 | 707 | 9bf559f0c3a21283 | 10/10 | 0 failing | 1, 2, 3 |
| `enterZero` | 0 | not found | | | | 0 failing | no row |

All seven are found inside the 200-seed budget, `stopReleasedAsParked`
among them (it was at 1571 under the walk at 0.5). With the VM words'
points off (`search/search-all-wordsoff.txt`): 48 (first 7), 200, 192, 42,
2 (first 2), 42 and 97; `enterZero` 0. `variantGateSeeds` and its comment
carry the table's seeds and hits.

The hit count of decision 73's probe is now the suite `SeededHitCount` in
`Tests/KajoVMTests/Seeded/SeededVariantTests.swift` (open question 2):
`KAJO_SEEDED_HITS=<variant>|all` with `KAJO_SEEDED_KEEP` (the walk's keep;
the default strategy when unset), `KAJO_SEEDED_FIRST` (1) and
`KAJO_SEEDED_SEEDS` (2000), both points settings, a line `seeded hits
variant= words= strategy= k= firstSeed= seeds= hits= first= passed= others=
steps_per_seed= unbroken_failing= unbroken_others=` and an expectation that
no unbroken seed fails. Its step bound is computed with the run's own
strategy (decision 73's probe used the default's). Run on seeds 2001 to 4000
at 0.5 and 0.9 (`search/hits-0.5-2001.txt`, `hits-0.9-2001.txt`), it gives
part 1's 32 lines' hits, first seeds, passed, others and unbroken counts
exactly (`search/hits-vs-part1.txt`); ten step bounds differ under 0.9, as
expected, and none was reached. One command, for the next strategy
question:

    KAJO_SEEDED_HITS=all KAJO_SEEDED_KEEP=0.9 KAJO_SEEDED_FIRST=2001 \
      swift test -c release -Xswiftc -enable-testing -Xswiftc -DKAJO_SEEDED \
      --scratch-path .build/seeded --filter SeededHitCount

The gate (`scripts/seeded.sh` unchanged, run on the working tree that
became cd0cea8 with scratch paths of its own; `gate-1/seeded.txt`): every
found variant fails at its gate seed and replays as the same run, every
variant's unbroken seeds 1 to 20 pass, `seeded: tests 31s rc=0`, `17 tests
in 5 suites passed after 30.230 seconds` (the new suite is counted and
skipped, as the search and the smoke are), `seeded: default kajo 47544
symbols, 0 of the seeded scheduler`, `seeded: ok in 144s` (a 57 s build and
a 56 s default build in that run).

The broken variant, by hand (`broken/broken.diff`: the default back to
0.5 in a `git archive` of cd0cea8, the new gate seeds kept;
`broken/seeded-broken.txt`): the gate fails, `seeded: FAIL: the seeded
suites (rc=1, passed lines 0)`, on three variants: "Issue recorded" for
`stopReleasedAsParked`, `youngDeletionBarrier` and `secondHandshake` (no
failing seed in their gate seeds). The seeds test the strategy, not only
the switches. Not committed.

### Part 4: the toys

`theStrategyCandidates` prints the three candidates unchanged (A 1, 5, 1;
B 5, 50, 5; C 91, 181, 104; no right form failing). No test asserts the
default's first seeds; under the new default the toys' faults are found at
seeds 5 (lost update), 50 (lost wakeup) and 5 (deadlock), each replayed
10/10, inside the budget of 1000. The deadlock report's test passes on its
first failing seed under the new default. Every right form and fault-free
toy passes seeds 1 to 1000.

### Starting positions, answered

1. Right: on seeds 2001 to 4000 the walk at 0.9 finds every findable
   variant 30 times or more of 2000, and its smallest (30) is 15 times the
   walk at 0.5's (2).
2. Right: no unbroken run failed under 0.9: the variants' unbroken seeds
   2001 to 2200 in part 1 and 1 to 200 in the search, the toys' right forms
   (1 to 1000), the smallest VM (20 seeds and one seed 20 times) and the
   random programs (23 configurations, 20 programs, 10 schedules).
3. Right: the toys' faults are found at 5, 50 and 5, as decision 62 read.
4. Right: steps do not grow. The random programs' steps under 0.9 are equal
   or lower in every configuration (`stopEveryPoll` 12 396 720 against
   15 219 707 at 0.5 in the last gate); the variants' steps per broken seed
   are equal or lower but for `handshakeStackScan` (686 against 596).
5. Right: the default `kajo`'s code sections are equal byte for byte.

### The bar

1. Met: the rule's time (21:21:11) is before the first count (21:23:32);
   position 1 holds on seeds 2001 to 4000.
2. Met: all seven found variants are found inside the 200-seed budget under
   the default, `stopReleasedAsParked` at seed 4 (28 of 200); `enterZero`
   0 of 200.
3. Met: 0 unbroken failures in every seeded suite (the gate run, the search,
   part 1, the hit count).
4. Met: code sections equal (above); the gate's own check printed 0
   symbols of the scheduler in the default `kajo`.
5. Met: the gate's tests took 31 s (`seeded: tests 31s`,
   `gate-1/seeded.txt`) against 61 s in the last core tier
   (`~/kajo-scratch/strict-delay-timer/check/seeded.txt`, `seeded: tests
   61s`); the bar's 1.2 times is 73 s. Compared: the tests' own lines; the
   builds are not compared (that tier's 230 s was mostly builds). The
   broken variant's run of the same tests at 0.5 took 63 s, so the
   difference is the walk (fewer hand-overs at 0.9), not the machine.
6. Met: the core tier passed on e2e0037 in one log (below).

### Deviations

- Part 1's tree was cut from 9c5fd5a, not from decision 73's 9fb71cf
  (the core changed between them in the strict Delay timer; the seeded
  build refuses a Delay either way).
- The search's change (count every seed, not stop at the first failure)
  makes it run all 200 broken seeds; it took 15 s for all eight variants.
- `SeededHitCount` computes its step bound with the run's own strategy; the
  probe computed it with the default's. No run reached either bound.

### Not done

- No other value of `keep`, no other range of seeds, no `pct` change (as
  the brief says).

### Found, and not this module's

- `youngDeletionBarrier` and `secondHandshake` give the same hits (45 of
  200) and the same first seed in the search, as their scenarios are one
  but for the switch; decision 73 had them at 387 and 369 of 2000. Not
  read.
- The seeded tests run more steps a second under 0.9 (1.6 times on the
  gate's `stopEveryPoll` 413 271 against 259 524 steps a second in the last core tier); a
  hand-over is a real condition signal and a wait, and 0.9 makes fewer.
  Not measured beyond the gate's lines.

### Open questions, with what was built

1. The variants' budget stays 200 for the gate (built as recommended: the
   gate holds known seeds); a search for a new variant says its hits of
   2000, now one command (`SeededHitCount`).
2. The probe that counts hits is part of the test file behind
   `KAJO_SEEDED_HITS` (built as recommended).

### The tier

`scripts/check-tier.sh --dry-run origin/master` named the core tier, chosen
by `Sources/KajoVM/Platform/Seeded.swift`, 21 gates
(`~/kajo-scratch/seeded-walk/dry-run.txt`). `KAJO_CHECK_OUT=~/kajo-scratch/seeded-walk/check
just check origin/master` ran on e2e0037 (the As built commit; its code is
cd0cea8's, the commit between them changes this file only):
`check-tier done core failed=0 8116s` (`check/gates.log`), against 8055 s
for the last core tier (`~/kajo-scratch/strict-delay-timer/check/`, which
also ran `check-tier-test`). Every gate `rc=0 leftover=0`. Against that
tier: `swift-test-load` 433 s (368), `tsan-load` 2796 s (2646), `seeded`
178 s (231; tests 29 s against 61, the build 110 s, the default `kajo`
38 s), the rest within a few seconds or the same. The test gates passed
180, 513, 39 and the target-talking tests in each bundle, 0 sanitizer
reports in the three `tsan-load` bundles; the four fuzzers' builds ok
(2 046 259, 3 308 867, 771 684 and 1 695 329 runs); the A/B (identical
default code, so its 8-worker spread is the machine's: 0.949 to 1.072)
says `same` on every row; the bar's columns over both matrices (159 rows
each): no launch failed, no checksum wrong, 0 fallbacks, 0 unjustified;
the frames missed are the hog rows' (budget off, as designed) and 16 and 9
in the scenario rows. The gate `seeded` found every variant at its new
seed (`stopReleasedAsParked` 4, `hazardRule` 57, the rest 1).
