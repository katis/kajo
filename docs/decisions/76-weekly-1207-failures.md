# The weekly run's two failures (2026-12-07), read for their cause

The weekly run of 2026-12-07 on df1a695 ended `failed=2`: `test-release`
and `tsan-load`, each on one test, each the test's first failure in the
kept runs. The owner, asked whether the main session reads both for their
cause (2026-12-07): "Yes, read both". Read by the main session the same
day under a rule written first (`~/kajo-scratch/weekly-1207/rule.txt`,
09:30:31, before any probe was built). Nothing of the repository changed
but this record: the fixes are proposed, not built.

Neither failure is a fault of the product. Each is a test that asserts
something was seen and leaves it to the machine whether it is.

## Not met and not verified, said first

- **The second cause is near, not shown.** The rule's clause for the
  fragmentation test read PARTLY: at the sanitizer's size the test rests
  on exactly one fallback in ten quiet runs of ten, and no quiet run
  read 0. That the weekly run's schedule skipped that one fallback is a
  reading of its failure line, not a reproduction.
- **A release build is not the sanitizer's schedule.** The fragmentation
  probe ran the default release `kajo`; the failure was under
  ThreadSanitizer beside twelve loops. No sanitizer run was made.
- **How many fallbacks a passing sanitizer run has is not known.** The
  test prints its run's summary only when it fails, so no kept loaded
  sanitizer run that passed says.
- **Nothing is fixed.** Both tests can fail again in any run until the
  owner decides the fixes below.

## The symbol test: the readers end before the Symbol is published

`aLookupNeverReadsASymbolBeforeItIsWhole`
(`Tests/KajoVMTests/ObjectModel/SymbolInterningTests.swift`). Its first
half, the product's rule, passed: with the correct insert no lookup read
an unfilled Symbol. Its second half runs the broken variant
`internPublishBeforeFill` and expects to see the fault (`found > 0`); it
read 0.

The helper spawns six readers that each make a fixed 300 000 lookups,
sleeps 5 ms, and spawns the inserter, whose broken insert leaves the
Symbol unfilled for 20 ms. The fault shows only if a reader is still
looking when the Symbol is published. Nothing in the test makes that
order.

The probe (the helper's sleep taken from an environment variable and one
line printed per round, in a copy of the tree, built as `just
test-release` builds, run alone; `probe-a.diff`, `a/`, `read.txt`), ten
rounds at each delay:

| Sleep before the inserter | Inserter spawned at (median) | Found: min | median | max | Rounds with 0 |
|--:|--:|--:|--:|--:|--:|
| 0 ms | 0.0 ms | 1 787 188 | 1 795 271 | 1 797 373 | 0 of 10 |
| 5 ms (the test's) | 6.3 ms | 795 476 | 846 924 | 1 007 748 | 0 of 10 |
| 20 ms | 25.0 ms | 0 | 0 | 0 | 10 of 10 |
| 40 ms | 45.0 ms | 0 | 0 | 0 | 10 of 10 |
| 80 ms | 85.1 ms | 0 | 0 | 0 | 10 of 10 |
| 200 ms | 205.1 ms | 0 | 0 | 0 | 10 of 10 |

With no inserter the six readers end 11.5 to 18.6 ms after their spawn
(ten rounds, a quiet process). The rule's clause is SHOWN: every round at
200 ms reads 0, every round at 0 and 5 ms reads more than 0, and the count
falls with the delay.

So in a release build the readers run for about 12 ms and the test sleeps
5 to 6 of them before it spawns the inserter. Its margin is about 6 ms of
the test thread's time, in a gate that runs 513 tests in one process.
The kept runs had said so: the 21 passing `test-release` runs read 89 255
to 1 149 372 of 1 800 000 lookups (5 to 64 percent), where a quiet round
reads 44 to 56 percent. The debug gates read 2039 to 10 400: there a
lookup is slow, the readers outlast any delay, and the test has room.

## The fragmentation test: one fallback at the sanitizer's size

`fragmentationIsToldFromAFullHeap`
(`Tests/KajoVMTests/Marking/AllocationStallTests.swift`). With relocation
off it expects the ring on a 16 MiB heap to fall back at least once. The
failure line: `fallbacks=0 ... stalls=1 stallMaxMs=16890.929 cycles=3`.
Its other checks passed (the checksum, no unjustified fallback, and the
run with relocation on).

Under the sanitizer the ring runs 150 000 iterations; in other builds
400 000 (`ringIters`). The probe (the default release `kajo`, the test's
own options: two workers, 16 MiB, a 512 KiB nursery, the offloaded young
mode, the marker 16 times slower, relocation off; ten runs at each size,
interleaved; `b/runs.txt`):

| Iterations | Fallbacks, ten runs | Stalls | Cycles | Unjustified |
|--:|---|---|--:|--:|
| 150 000 (the sanitizer's size) | 1 in every run | 2 in every run | 3 | 0 |
| 400 000 | 5 in every run | 10 or 11 | 11 | 0 |

The rule's clause is PARTLY: every run at 400 000 falls back five times,
every run at 150 000 exactly once, and none read 0. At the sanitizer's
size the assertion "at least one fallback" rests on one event: the second
of two stalls, whose cycle frees nothing. The weekly run's line has one
stall and the same three cycles. Read: its one stall, 16.9 s long beside
the slowed marker and the twelve loops, was answered by a cycle that
freed enough, and the run ended before a second stall. That reading is
not reproduced.

## Proposed, not built

1. **The symbol test.** The readers look up until the inserter has ended
   (a slot the inserter's Process sets, read by each reader in its loop,
   with a ceiling), in place of a fixed count; the test no longer sleeps.
   The order is then the test's. Evidence the fix would owe: the probe's
   delay kept as a switch by hand, 200 ms reading 10 of 10 failing before
   and 0 of 10 after; the counts printed as a margin.
2. **The fragmentation test.** First the instrument: the run's summary
   (fallbacks, stalls, cycles) printed when the test passes too, so the
   next loaded sanitizer runs say how many fallbacks they have. Then a
   size for the sanitizer build that sits as far past the edge as 400 000
   iterations do in the other builds (a smaller heap for 150 000
   iterations is the first candidate), counted under the sanitizer build
   under a rule written first.

Both are test changes under `Tests/KajoVMTests`, so they owe the Swift
tier. Neither touches a product file.

## Found, and not this record's

- The stall tests print what an assertion compares only when it fails.
  The margins table has their body times, not their counts.
- `lookupsDuringAnInsert` is the one helper of the interning tests that
  still orders two Processes by a sleep; the two race tests start their
  Processes at a gate since decision 39.

## Open questions

1. Is the symbol test fixed as proposed (its readers look up until the
   inserter has ended)? Recommended: yes. The cause is shown, the change
   is small and the forcing condition is in hand.
2. Is the fragmentation test given the instrument first (its summary on a
   pass) and its size second, measured under the sanitizer build?
   Recommended: yes, in the same small module as question 1, with the
   size decided by a rule written before the counts.

## The owner's answer, 2026-12-07

The owner asked what the proposed fixes gain. The main session answered,
and withdrew one part of its recommendation: a new sanitizer size for the
fragmentation test gains nothing, because the test's claim is tested at
400 000 iterations in every gate but the sanitizer's. The owner: "Ok, do
the fixes you think are necessary".

1. The symbol test is fixed as proposed.
2. The fragmentation test gets its summary on a pass. Its size is not
   changed (the main session's choice; the owner may reverse it).

Built the same day: `77-thin-tests-1207.md`. The tier's loaded sanitizer
run, the first with the summary on a pass, read one fallback at 150 000
iterations, as the release probe here had read.
