# The seeded scheduler's walk keeps the token nine times in ten

The owner's answer to decision 70's question 2 (2026-12-03: "Yes, as
recommended": a strategy that does not weaken with the number of points,
measured first). Decision 73 measured it and proposed the change; this is
the change. Built by a build agent on 2026-12-03 from the brief
`docs/modules/seeded-walk.md` (76aa44c the default, cd0cea8 the gate's
seeds and the final code commit, e2e0037 and 9ac0598 the doc) and verified
by the main session from the files on 2026-12-04. The module's own account
is "As built" in the brief's file. Work files: `~/kajo-scratch/seeded-walk/`.

Only the seeded build changes. The default `kajo` is equal in its code
sections byte for byte before and after. The owner may reverse the change:
it is one line of `Sources/KajoVM/Platform/Seeded.swift` and one table of
seeds in the tests.

## Not met and not verified, said first

- **Nothing of the bar is unmet.** The six items hold (below).
- **`hazardRule` is still rare under any walk.** The walk at 0.9 finds it
  in 24, 30 and 33 seeds of 2000 on three ranges (the walk at 0.5 in 23,
  21 and 22), and in 2 seeds of the gate's 200. The gate holds it at
  three known seeds (55 to 57), not at a rate. By arithmetic from the
  rate (2.4 to 3.3 failing seeds expected in 200), a change that moves
  every schedule has a chance between 1 in 10 and 1 in 30 of leaving no
  failing seed in 1 to 200; the search then says so and the seeds are
  found again by hand.
- **The walk at 0.9 is a little weaker where it is not much stronger.** It
  finds `internNoSecondLookup` in 94 to 96 percent of seeds (the walk at
  0.5 in all), and `youngDeletionBarrier`, `secondHandshake` and
  `handshakeStackScan` 5 to 18 percent less often. All four stay far
  inside the gate's budget (first failing seed 1).
- **The tier ran on the doc commit, not the final code commit.** Its log
  names e2e0037. `git diff --stat cd0cea8 9ac0598` is one file,
  `docs/modules/seeded-walk.md`, so the code the tier ran is the final
  code commit's.
- **Not verified:** why the seeded tests run about twice as many steps a
  second under the new walk (read as fewer hand-overs; nothing measured
  beyond the gate's lines); the seeded build for iOS and Linux (as
  before); any value of `keep` between 0.5 and 0.98 but 0.9.

## What was built

- `Seeded.defaultStrategy` is `randomWalk(keep: 0.9)` (it was 0.5). The
  file's line count is kept.
- `variantGateSeeds` holds the seeds found again under the new default,
  the VM words' points on: `stopReleasedAsParked` (the test switch
  `countReleasedAsParked`) at 2, 3, 4; `hazardRule` at 55, 56, 57; the
  other five at 1, 2, 3. All seven are inside the 200-seed budget;
  `stopReleasedAsParked` was at 1569 to 1571, outside it.
- The search (`KAJO_SEEDED_SEARCH`) runs every seed of its budget and
  prints `seeded variant=<v> hits=<n> of=<budget> first=<seed>`; it used
  to stop at the first failure.
- The suite `SeededHitCount` in
  `Tests/KajoVMTests/Seeded/SeededVariantTests.swift`, by hand behind
  `KAJO_SEEDED_HITS=<variant>|all` with `KAJO_SEEDED_KEEP`,
  `KAJO_SEEDED_FIRST` and `KAJO_SEEDED_SEEDS`: decision 73's probe as a
  committed test. It counts, for each variant and both settings of the VM
  words' points, the failing seeds of a range and expects no unbroken seed
  to fail. The gate counts it and skips it (17 tests in 5 suites).
- A dated note in `docs/modules/seeded-scheduler.md` under the strategy
  table, which stands as measured on the toys.

## The rule and its verdict

The rule (`part1/rule.txt`, 2026-12-03 21:21:11; the scratch build began
at 21:21:37 and the first count at 21:23:32): decision 73's probe in a
copy of 9c5fd5a, the walks at 0.5 and 0.9, broken seeds 2001 to 4000,
unbroken 2001 to 2200, the VM words' points on and off. The clause, read
from the points-on lines: the walk at 0.9 finds each of the seven findable
variants in 10 seeds or more, and its smallest count is at least four
times the walk at 0.5's smallest. A hit of `enterZero` or an unbroken
failure under 0.9 stops the module.

The clause held: the walk at 0.9's smallest count is 30 (`hazardRule`),
the walk at 0.5's is 2 (`stopReleasedAsParked`). `enterZero` 0 in all four
runs; no broken run ended any other way; no unbroken seed failed.

## Numbers

Hits of 2000 broken seeds with the VM words' points on, and off in
brackets. The first range is decision 73's; the second is the module's
part 1 (`part1/out/arm-A.txt`, `arm-B.txt`); the third is the main
session's reading with the committed `SeededHitCount`, under a rule
written first (`verify/rule.txt`, 2026-12-04 00:00:14; `verify/read.txt`).

| Seeds | Walk | stopReleasedAsParked | publishBeforeClearing | internNoSecondLookup | youngDeletionBarrier | hazardRule | secondHandshake | handshakeStackScan |
|---|---|--:|--:|--:|--:|--:|--:|--:|
| 1 to 2000 | 0.5 | 1 (80) | 2000 (2000) | 2000 (2000) | 457 (431) | 23 (8) | 452 (421) | 1041 (935) |
| 1 to 2000 | 0.9 | 366 (502) | 2000 (2000) | 1911 (1912) | 387 (384) | 24 (35) | 369 (366) | 982 (947) |
| 2001 to 4000 | 0.5 | 2 (67) | 2000 (2000) | 2000 (2000) | 425 (405) | 21 (4) | 418 (399) | 1032 (966) |
| 2001 to 4000 | 0.9 | 373 (512) | 2000 (2000) | 1888 (1919) | 404 (403) | 30 (37) | 388 (390) | 970 (928) |
| 4001 to 6000 | 0.5 | 4 (67) | 2000 (2000) | 2000 (2000) | 451 (423) | 22 (6) | 445 (415) | 1036 (952) |
| 4001 to 6000 | 0.9 | 388 (522) | 2000 (2000) | 1915 (1939) | 405 (409) | 33 (25) | 381 (390) | 965 (927) |

`enterZero` has 0 hits in every one of the twelve runs. On the third
range the clause holds as well (33 against four times 4), no broken run
ended any other way and no unbroken seed failed under either walk. The
walk at 0.9 does not weaken with the points on any range (its count with
the points on is at least half its count with them off).

The search of seeds 1 to 200 under the new default
(`search/search-all.txt`), hits of 200 and first failing seed:
`stopReleasedAsParked` 28 and 4, `publishBeforeClearing` 200 and 1,
`internNoSecondLookup` 189 and 1, `youngDeletionBarrier` 45 and 1,
`hazardRule` 2 and 57, `secondHandshake` 45 and 1, `handshakeStackScan`
106 and 1, `enterZero` 0. Each first failure replays 10 times of 10 as the
same run, and the 200 unbroken seeds of every variant pass.

## The bar

1. Met. The rule's time is before the first count, and the clause holds.
2. Met. All seven variants are found inside the 200-seed budget under the
   default; `enterZero` has 0 hits of 200.
3. Met. No unbroken run failed in any seeded suite: the gate, the search,
   part 1, the hit counts, the main session's reading.
4. Met. The default release `kajo` of 9c5fd5a and of cd0cea8, built from
   `git archive` trees at paths of one length: `__text` (1 860 576
   bytes), `__stubs`, `__const`, `__cstring`, `__swift5_typeref`,
   `__unwind_info` and `__eh_frame` are equal byte for byte
   (`cmp/compare.txt`; the main session compared the extracted sections
   again). The gate printed `default kajo 47544 symbols, 0 of the seeded
   scheduler`.
5. Met. The gate's tests took 29 s in the tier against 61 s in the last
   one; the bar was 73 s.
6. Met. The core tier, `failed=0` in 8116 s.

## Tests and the broken variant

- The gate's seeded suites: every found variant fails at its gate seed and
  replays as the same run (the tier's steps and hashes are the search's);
  every variant's unbroken seeds 1 to 20 pass; the random programs under
  seeds, 23 configurations, 0 failing.
- The broken variant, by hand from a `git archive` of cd0cea8, never
  committed (`broken/`): the default set back to 0.5 with the new gate
  seeds kept. The gate fails (`seeded: FAIL: the seeded suites`), with an
  issue on `stopReleasedAsParked`, `youngDeletionBarrier` and
  `secondHandshake`. The gate's seeds test the strategy as well as the
  switches. The steps and hashes of the variants it still finds are the
  last tier's own, as they must be at 0.5.
- The switches, quoted: the search line `seeded variant=stopReleasedAsParked
  hits=28 of=200 first=4 strategy=randomWalk(keep: 0.9) vmWordPoints=true`;
  `SeededHitCount` at 0.5 and 0.9 on seeds 2001 to 4000 gives part 1's 32
  lines exactly in hits, first seeds, passed, others and unbroken counts
  (`search/hits-vs-part1.txt`; the agent's runs) and on seeds 4001 to 6000
  the table's third range (`verify/hits-0.5-4001.txt`,
  `hits-0.9-4001.txt`; the main session's runs, 91 s and 55 s of tests).
- The toys: their faults are found at seeds 5, 50 and 5 under the new
  default, inside their budget of 1000; every right form passes seeds 1
  to 1000.

## Gates

The core tier, 21 gates, 8116 s (8055 s on 8a0714f, the last one, which
also ran `check-tier-test`). Every gate `rc=0 leftover=0`. `seeded` 178 s
(231; its tests 29 s against 61). Longer with code that is equal byte for
byte in the default build: `swift-test-load` 433 s (368), each of its
shards a sixth to a fifth longer, and `tsan-load` 2796 s (2646); the sanitizer
gate has spread 230 s on one commit before, and the plain one's 65 s is
not explained. The rest are within a few seconds. Test bundles: 180, 513,
39, 3 and 2 tests, each bundle passed, 0 ThreadSanitizer reports. Fuzz:
four targets, "build=ok", 0.77 to 3.3 million runs in 601 s each. The
margins table has no THIN or PAST row. Linux: six pieces `rc=0`,
`loops_alive=12/12`, `findings_skipped=2`.

The A/B (identical default code): 0.998 to 1.004 at 1 worker; 0.949 to
1.072 at 8 workers with instructions within 0.7 percent, and the fastest
launches 0.951 to 1.026 (`sends` 225 and 214 ms, `alloc` 429 and 440).
Both matrices,
159 rows each: no launch failed, no checksum wrong, 0 fallbacks, 0
unjustified; frames missed in the hog rows (the budget off, as designed),
in the oracle mode's ring rows (16 on the Mac, 9 on the iPhone) and 1 in
an oracle-mode storm row of the iPhone's `mainload` part.

## Corrections to the hand-back

- "The core tier passed" on "its final code commit": the tier's log names
  the doc commit. The diff between the two is the doc alone (above).
- The frames missed on the iPhone were handed back as 9 in the scenario
  rows; there is 1 more in a `mainload` row under the oracle mode.
- "22 gates" in the prompt against 21 in the dry run: the count of 22 has
  `check-tier-test` in it, which a tier owes only when a gate script
  changed. The agent was right; the Verification text now says both.
- The steps a second of `stopEveryPoll` were handed back as 413 271 from
  the run before the tier; the tier's own line reads 447 291 (259 524 in
  the last tier). Over the 23 configurations the tier ran 48.9 million
  steps in 158 s of tests against 53.6 million in 363 s.

## Found, and not this module's

- `youngDeletionBarrier` and `secondHandshake` give the same count in
  each 200-seed search (45 and 45 with the points on, 42 and 42 with them
  off) and counts 1 to 6 percent apart over 2000 seeds. Their scenarios
  are one but for the switch. Whether one variant's failing seeds are the
  other's was not read.
- A hand-over between two threads of a seeded run is a real signal and a
  wait. A walk that hands over less often ran the gate's tests in half the
  time. A seeded test's time follows its hand-overs, not its steps.

## The open questions, as built

1. The gate's budget stays 200 seeds: built so. A search for a new
   variant can say its hits of 2000 with one command.
2. The hit count is kept in the test file behind `KAJO_SEEDED_HITS`:
   built so.

## Open questions

1. Does the walk at 0.9 stay the seeded build's default? Recommended:
   yes. Three ranges of 2000 seeds agree, the one variant that was outside
   the gate's budget is back at seed 4, and no unbroken run failed.
2. Is `hazardRule` given a scenario that reaches its fault more often? It
   is the one variant under 2 percent of seeds under either walk.
   Recommended: not now. It is held at known seeds and the search names
   the day they move; the question comes back when a module next adds
   points.

## The owner's answer, 2026-12-07

The main session reported the module on 2026-12-04 and asked whether it
takes the recommended options on the open questions of decisions 74 and
75. The owner, on 2026-12-07: "Yes, as recommended".

1. The walk at 0.9 stays the seeded build's default.
2. `hazardRule` gets no new scenario now. It is held at its known seeds;
   the question comes back when a module next adds points.
