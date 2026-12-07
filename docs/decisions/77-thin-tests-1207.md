# The weekly run's two thin tests: the symbol test makes its own order, the fragmentation test prints its counts

Decision 76 read the weekly run's two failures of 2026-12-07 for their
cause and proposed two test fixes. The owner asked what the fixes gain;
the main session answered that the symbol test's fix removes a cause that
is shown, that a print on a pass is the instrument the fragmentation test
lacks, and that a new size for that test gains nothing: its claim is
tested at 400 000 iterations in every gate but the sanitizer's. The owner
(2026-12-07): "Ok, do the fixes you think are necessary". Built by the
main session the same day (a751728) under a rule written before any change
(`~/kajo-scratch/thin-tests-1207/rule.txt`, 09:44:49, with an addendum at
09:54:39 before the tier). Two test files changed. No product file
changed.

## Not met and not verified, said first

- **The fragmentation test can still fail under the sanitizer.** Its size
  is not changed, which is the main session's choice and the owner may
  reverse it. The tier's loaded sanitizer run, the first that prints the
  counts on a pass, read exactly one fallback at 150 000 iterations
  (`fallbacks=1 stalls=2 cycles=4`). So decision 76's reading from release
  builds holds under the sanitizer too: there the assertion "at least one
  fallback" rests on one event. It failed once in the kept loaded
  sanitizer runs.
- **One full-suite release run, not a rate.** The symbol test failed in
  `test-release` once in 22 kept runs. After the fix that gate was run
  once by hand and passed. The evidence of the fix is the forcing
  condition (below), not that one run.
- **The symbol test's counts are not in the margins table.** They are
  lines of their own (`intern-lookup`, `broken variant`). The table reads
  a value against an upper bound; these are counts that must be above 0.
- **The whole half's count is small in a debug build.** With the correct
  insert the six readers made 65 to 119 lookups across the insert in five
  debug runs alone (1009 on Linux, 1561 under the loaded sanitizer, 2336
  to 22 464 in the release build). The assertion is "above 0". The order
  is the test's now, so a reader begins before the insert; that every
  reader makes a lookup before the insert ends is still the machine's.
- **Under the sanitizer the broken half is still skipped**, as before:
  the variant is a data race by construction.
- **`tsan-load` took 3008 s** against 2646 to 2874 s in the four tier runs
  before it. Its length is the compiler shard's (2329 s against 1968 to
  2151), which holds no changed file; the VM shard read 2113 s against
  1736 to 2057. One run; cause not established.
- Not run: the core tier (not owed) and a weekly run. The next weekly run
  (2026-12-14) is the first that meets both tests in every gate.

## The symbol test

`aLookupNeverReadsASymbolBeforeItIsWhole`
(`Tests/KajoVMTests/ObjectModel/SymbolInterningTests.swift`). The helper
`lookupsDuringAnInsert` no longer sleeps and no longer counts to 300 000.
Each of six readers marks its slot of an arrivals Array and then looks up
until a slot says the insert is over. The inserter waits until all six
slots are marked, inserts, and sets that slot. So every reader's loop
begins before the insert and ends after it, in any build at any speed.

A ceiling on a reader's lookups ends a hang as a failed check. It is
1 000 000 in a checked or sanitizer build and 400 000 000 in a release
build, each far under the helper's 600 s wait at that build's speed. When
the wait runs out or a reader answers no SmallInteger the helper records
the failure and returns before it reads any result.

The rule's clause HOLDS (`read.txt`). The forcing condition is decision
76's: a delay before the inserter is spawned, now a switch by hand
(`KAJO_INTERN_LOOKUP_DELAY_US`). The broken variant in a release build,
alone, ten rounds at each delay:

| Delay before the inserter | Before: rounds that saw the fault | After | After, found: least | After, lookups: median |
|--:|--:|--:|--:|--:|
| 0 ms | 10 of 10 | 10 of 10 | 1 997 889 | 2 474 095 |
| 5 ms (the old test's) | 10 of 10 | 10 of 10 | 1 981 304 | 2 967 920 |
| 20 ms | 0 of 10 | 10 of 10 | 1 972 413 | 4 981 408 |
| 200 ms | 0 of 10 | 10 of 10 | 1 849 975 | 23 321 632 |

No reader ended at its ceiling. The whole test passed 20 runs of 20 alone
in the release build and 5 of 5 alone in a debug build. With the ceiling
set to 1000 by hand the test fails with the ceiling's message ("6 of 6
readers made 1000 lookups and the insert was not over"); it does not hang
and does not pass.

All of this was run on the final helper. A first pass ran before the
ceiling was sized per build; it is kept apart (`first-pass/`) and is not
the evidence.

The test now prints, on every run, how many lookups ran across the correct
insert and how many of the broken one's read an unfilled Symbol:

| Run | Whole half: lookups across the insert | Broken half: found of lookups |
|---|--:|--:|
| `test-release`, the full suite, by hand | 185 892 | 1 820 794 of 1 992 299 |
| `swift-test` (debug), the tier | 10 328 | 2616 of 11 616 |
| `tsan-load`, the tier | 1561 | skipped |
| Linux `vm-tests`, by hand | 1009 | 2643 of 3517 |

The weekly run's failing line read 0 found.

## The fragmentation test

`fragmentationIsToldFromAFullHeap`
(`Tests/KajoVMTests/Marking/AllocationStallTests.swift`). One line on
every run, from the values the assertions read: `stall-diag fragmentation
iters= off: fallbacks= stalls= cycles= unjustified= on: ...`. No assertion
and no size changed.

| Run | Iterations | Relocation off: fallbacks | stalls | cycles | Relocation on: fallbacks |
|---|--:|--:|--:|--:|--:|
| `tsan-load`, the tier | 150 000 | 1 | 2 | 4 | 0 |
| `swift-test` (debug), the tier | 400 000 | 5 | 10 | 15 | 0 |
| `test-release`, by hand | 400 000 | 5 | 14 | 11 | 0 |
| Linux `vm-tests`, by hand | 400 000 | 5 | 10 | 11 | 0 |

## Gates

The Swift tier on a751728: `failed=0` in 3988 s, every gate `rc=0
leftover=0` (`check/gates.log`). `swift-test` 313 s, `tsan-load` 3008 s
with 0 sanitizer reports in five shards, no THIN and no PAST row in the
margins table.

The Swift tier has no `test-release` gate, and that is the gate in which
the symbol test failed. So, under the rule's addendum, by hand after the
tier and never beside it: `just test-release` once (rc=0, 514 tests) and
the Linux gate's piece `vm-tests` once (rc=0, 518 tests, `failed_tests=0`,
`findings_skipped=2`).

The VM bundle has 514 tests (513 before): the by-hand test
`theBrokenInsertIsSeenWhateverTheDelayByHand` is counted and skipped.

## Decided

1. The symbol test is fixed as decision 76 proposed (its question 1).
2. The fragmentation test gets the print and keeps its size (decision 76's
   question 2, answered in part: the instrument yes, the size no). The
   main session's choice under the owner's word; the owner may reverse it.
   The first weekly runs with the print say how often a loaded sanitizer
   run has one fallback and how often more.

## Found, and not this record's

- The margins table has no kind for a count that must be above a floor.
  Three tests now print such a count beside an assertion (the symbol
  test's two, the fragmentation test's fallbacks).
- A tier chosen by the files changed can lack the gate a fix is for. Here
  it was run by hand; the tier tool has no way to say "and this gate".

## Open questions

None. The size of the fragmentation test under the sanitizer comes back
if a loaded sanitizer run fails on it again; the print then says what the
run had.
