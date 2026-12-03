# Points on the VM's own words in the seeded build: ten words are points, `enterZero` is out of any scheduler's reach, and more points found nothing more

The idea row that decision 62 (the seeded scheduler) left: `enterZero`,
the one broken variant of six that no seed found, "needs points on the
VM's own atomics". The main session named the module to the owner on
2026-12-02 as work for the night, to be stopped if it could not finish
with its gates; the owner's reply was "so you have time". Briefed by the
main session on 2026-12-03 (`docs/modules/seeded-points.md`, 2252ae3) and
built the same morning by a build agent while the owner was away: 77ed268
(part 1: the inventory and the rule), 59767bd (the seam), de6829c (the
tests and two more scenarios), a7a2cff (the gate's seeds), 881731b and
66ef0e4 (the doc). No protocol and no model changed. No decision of the
owner's is changed by it.

Every file named below is under `~/kajo-scratch/seeded-points/` unless it
is a repository path.

## Not met and not verified, said first

- **The module's first tier run failed one gate.** `check/gates.log`, on
  881731b (a7a2cff's code): "check-tier done core failed=1 8467s". The
  gate is `linux`; its plain VM piece failed one test,
  `YoungCollectionTests.anOffloadedCollectionFindsACrossNurseryHolder`,
  at `eventually(120) { rt.vm.youngCounters.verifierRuns >= 2 }`
  (`check/linux-logs/vm-tests.vm.log`). The test is not the module's and
  the default build's code is the start's (below). The agent counted it
  under a rule written first: 0 of 3 on 2252ae3, 0 of 3 on 881731b
  (`linux-count/`). The main session's
  second tier run, on 66ef0e4, passed every gate, this piece among them
  (below). In the gate's own layout the piece has now failed 1 of 12 kept
  runs: 0 of 7 on earlier commits and the start, 1 of 5 on this module's
  code. The count does not say the module caused it, and its product code
  is the start's; a reading of the test from the code is under "Found".
- **The brief's aim is not met and cannot be.** `enterZero` is not found
  in 200 seeds with every non-relaxed operation on the epoch words a
  scheduling point. Its fault is store buffering: a copy of the
  relocation model with sequentially consistent memory explores every
  interleaving without `enterVM`'s 0 and finds no violation (44 874
  states, `part1/model-relocation-sc.txt`). A scheduler that runs one
  thread at a time gives sequentially consistent memory, so no point, at
  any grain, shows the fault. The brief's first starting position and
  decision 62's reason for the miss ("its window holds no scheduling
  point") were both wrong. The same holds for `quiescentWakeZero` and
  `arrayCopyOrdering` (`part1/model-young-sc.txt`).
- **One of the five variants found before is lost in the budget.**
  `countReleasedAsParked` first failed at seed 47; with the new points on
  it is not found in the rule's 200 seeds. A wider search by hand, its
  purpose written first (`search/wide-rule.txt`), finds it at seed 1571
  (3103 steps, replayed ten of ten). The gate holds it at seeds 1569 to
  1571, which come from outside the rule's budget. Why the seed moved is
  a reading (more points on the path of a long run that the fault needs;
  under the random walk the chance of such a run halves with each point),
  not a measurement.
- **The new points found nothing the old points missed.** The two
  variants added to the gate (`secondHandshake`, `handshakeStackScan`)
  rest on taken words, and both are also found with the new points off
  (seeds 4 and 2).
- **`swift-test-load` took 576 s in the first tier run against 367 s**
  (6973f18, the last core tier), each of its four side-by-side shards
  about 1.5 times its time in the three core tiers before, the two shards
  without a test of this module among them; and one margin was THIN,
  `relocation.runKernel.true.stw`, 791 of 900 s in `tsan-load` (341, 455
  and 704 s in the three tiers before). In the second
  run the gate took 361 s and the margin read 548 of 900 s, not THIN:
  under the rule written first, the first run's 576 s was not the
  commit's. What made the first run slow is not established.
- **Not verified:** why `countReleasedAsParked`'s seed moved; why the
  Linux test failed (a reading from the code is under "Found"; no run
  shows it); why the first tier run's `swift-test-load` was slow; the
  seeded build for iOS and for Linux; the native engine under seeds; the
  iPad (not in a tier). The store-buffering claim is the model's, in the
  model's configurations; no run of the VM shows it.

## What was asked, and what part 1 answered

Decision 62's scheduler makes a scheduling point of every platform lock,
condition, thread and sleep operation, every perturbation hook and every
non-relaxed atomic on a heap word. The VM's own atomics (the epoch words,
the attention word, the young rounds' flags, the hazard slots) were not
points. The brief asked for a seam for a named list of those words, the
default build byte for byte the same, and expected `enterZero` to be found
within 200 seeds once the epoch words were points.

Part 1 built nothing. It made an inventory with the compiler: a copy of
the tree with a shadow `Atomic` inside `KajoVM` whose construction and
whose non-relaxed operations are deprecated, so the compiler names every
site with its ordering. 143 sites (38 constructions, 102 non-relaxed
operations, 3 relaxed compare-exchanges) in 22 files (`part1/inventory.md`,
`sites.tsv`); the brief's grep had said about 121 lines in 25 files. Then
it asked the models what each candidate needs, with the models' own
switch for sequentially consistent memory, in scratch copies (`models/`
is unchanged). Then it wrote the rule (`part1/rule.txt`, 05:07:19; the
first seam commit is 05:13, the first search 05:19), which already said
"`enterZero`: expected NOT found".

**The rule.** A word is taken when it has a non-relaxed operation and a
model has a step on it or a test switch's broken variant acts on it or on
a check that reads it; a counter never. Ten words are taken, holding 63 of
the 102 operations: the epoch E and each worker's epoch word, the two
hazard slots and `hazardsHeld`, the young `collecting` and `afterH1` flags
and the scan words, the flag line with the barrier word in it, the
remembered words, and the marker's root-scan states. Fifteen named words
and the counters are not taken, each with its reason in the inventory.
Budget and "found" are decision 62's: seeds 1 to 200, the random walk
unchanged, the scenario's existing check failing with nothing forcing the
schedule but the seed, the first failing seed replayed ten of ten, the
rule's value passing 200.

## What was built

- **The seam** (`Sources/KajoVM/Workers/VMWords.swift`, new). In the
  default build `VMWord<Value>` is a typealias of `Atomic<Value>`, nothing
  else. In the seeded build it is `SeededVMWord`, a struct of the same
  size holding one `Atomic`, whose every non-relaxed operation,
  compare-exchange and exchange is a scheduling point of a new kind,
  `word`, before the operation. Relaxed loads and stores are not points.
  The ten words' declarations, and the pointers and parameters that carry
  them, say `VMWord` where they said `Atomic`: 34 changed lines in 14 core
  files, each file's line count unchanged. One line changed shape: the
  young flags' teardown frees its four arrays through raw pointers, since
  in the seeded build they have two types.
- **The run option `vmWordPoints`** (on by default; `atomicPoints` off
  turns off both kinds), `Seeded.wordPoint`, and `SeededOutcome.kinds`,
  the steps by kind (`Platform/Seeded.swift`, seeded only).
- **The list in a test.** `CoreWordRuleTests` (in
  `Tests/KajoVMTests/SeededRuleTests.swift`, the default build) has a row
  for every stored property of the core declared `Atomic` or `VMWord`:
  58 declarations in 120 files, 16 of them `VMWord`. A declaration with
  no row, a taken word declared `Atomic`, a word not taken declared
  `VMWord` and a row with no declaration each fail. `PlatformRuleTests`
  refuses a `VMWord` bound with `assumingMemoryBound` and checks its
  layout.
- **Two more variants in the gate**, `secondHandshake` and
  `handshakeStackScan` (existing test switches of the young collection),
  each at three seeds; `SeededWordTests` (the options turn the word
  points off; a seed is the same run with them on and with them off);
  `KAJO_SEEDED_WORD_POINTS=off` and `KAJO_SEEDED_BUDGET` for searches by
  hand. `scripts/seeded.sh` runs the new suite and its symbol check names
  `SeededVMWord`.
- **The seeded scheduler's doc corrected** (`docs/modules/seeded-scheduler.md`):
  the list of points, the reason `enterZero` is not found, a note on the
  gate's seeds.

## Numbers

The searches, 200 seeds each (`search/search-all.txt` with the new points
on, `search/search-all-wordsoff.txt` with them off):

| variant | points on: first failing seed | steps | points off: first failing seed |
|---|--:|--:|--:|
| `enterZero` | not found | | not found |
| `countReleasedAsParked` | not found (1571 by hand) | 3103 | 47 |
| `publishBeforeClearing` | 1 | 12 575 | 1 |
| `internNoSecondLookup` | 1 | 4669 | 1 |
| `youngDeletionBarrier` | 10 | 520 | 4 |
| `hazardRule` | 55 | 38 341 | 70 |
| `secondHandshake` (new) | 10 | 502 | 4 |
| `handshakeStackScan` (new) | 1 | 597 | 2 |

Every found seed replays ten of ten as the same run. Every variant passes
200 seeds at its rule's value in both searches: no fault was found in
unbroken code. With the points off, decision 62's seeds, steps and hashes
come out exactly, so nothing but the new points changed a schedule.

The cost of the new points: the smallest VM 3547 steps a run before and
7752 with them (4004 of kind `word`; half are the workers' epoch words);
the random programs 10 to 29 percent more steps, at most 0.003 s a run
(`part4/cost-1.txt`). The gate `seeded`: 121 s in the first tier run with
its build warm, 62 s in the second; from an empty scratch path its parts add to
about 233 s (the build 114, the suites 63, the default `kajo`'s check 56)
against decision 62's 218 s and the rule's bound of 436 s.

The default build: the release `kajo`'s `__TEXT,__text` is equal byte for
byte on 2252ae3 and on a7a2cff, built from paths of equal length, with
PATH's toolchain (1 853 876 bytes) and with Xcode's (1 867 440 bytes)
(`part2/text-1.txt`, `part7/text-final-path.txt`, `text-final-xcode.txt`).
The debug `kajo` differs in `YoungShared.uninstall` and its array's
helpers only (5 of 19 731 symbols). The tier's two A/B binaries differ in
8 of 2 513 896 bytes, four immediates that are the two source paths'
lengths. `just arc-check`: "names: 162 of 162 found". The default `kajo`
holds 0 symbols of the scheduler of 47 153; the seeded one 1568, 274 of
them `SeededVMWord`.

## The broken variant of the rule

By hand (`broken/rule-atomic.diff`, `rule-atomic-run.txt`): with
`WorkerShared.epoch` declared `Atomic` again the seeded build compiles and
the smallest VM's word points fall from 4004 to 1999 with no other sign.
`CoreWordRuleTests` fails with "WorkerShared.epoch: taken but declared
Atomic". The test keeps the list; the compiler cannot.

The new tests cannot fail on the starting commit, which has no such
point.

## The bar

Eight items; three were not met in the first tier run, and two of the
three cannot be met under the rule. The third was met in the second run.

- 1, `enterZero` found by seed: **not met**, and no point can meet it
  (above).
- 2, the five found again: **not met for one**; four are found at new
  seeds, `countReleasedAsParked` only outside the budget.
- 7, the tier: **not met in the first run** (`failed=1`, the Linux
  gate, above) **and met in the second** (`failed=0`). Both are said; the
  module is recorded and pushed on the second, under the rule written
  before it.**
- 3, the default build identical: met. 4, the gate under twice 218 s:
  met. 5, no symbol of the scheduler in the default `kajo`, the rule
  tests with planted cases: met. 6, the A/B: met, the code being equal
  (one worker 0.992 to 1.010, eight workers 0.949 to 1.087, instructions
  0.998 to 1.002, checksums the same). 8, the random programs agree with
  their model under the new points in all 23 configurations: met.

## Starting positions

Of the brief's eight: right were 2 (one seam for a named list), 3
(counters are never points), 4 (the default build stays identical) and 7
(the gate stays under twice 218 s). Wrong were 1 and 5 (`enterZero` is
found once the epoch words are points) and 8 (more points find more).
Partly wrong was 6 (the five are found again).

## Gates

The first run: `check/gates.log`, 22 gates on 881731b, every one
`leftover=0`, last line "2026-12-03 07:57:28 881731b check-tier done core
failed=1 8467s" (6973f18: 8000 s). The loaded test gates ran 508, 180, 39,
3 and 2 tests, all passed, 0 ThreadSanitizer reports. The fuzz gate:
kasm 2 052 109 runs, snapshot 3 167 117, syntax 760 450, protocol
1 832 420, each `build=ok`. The Linux gate: `stop` 4 of 4 cases,
`kernel-test` 271 of 271 at `verify=all`, the loaded VM piece 512 tests
with `loops_alive=12/12`, the plain VM piece the one failure above.

The second run: `check-2/gates.log`, 22 gates on 66ef0e4 (the same code;
the two commits after a7a2cff are the doc), every one `rc=0` and
`leftover=0`, last line "2026-12-03 11:33:44 66ef0e4 check-tier done core
failed=0 7616s". Times, the second run beside the first: `swift-test-load`
361 s (576), `tsan-load` 2646 s (2874), `seeded` 62 s (121), `test-release`
87 s (204), `fuzz` 608 s (668), `linux` 727 s (775), `matrix-mac` 823 s (866), `matrix-iphone`
875 s (932); the others within 12 s of the first. The loaded test gates
ran 508, 180, 39, 3 and 2 tests again, all passed, 0 ThreadSanitizer
reports; the margins table has no THIN and no PAST row. The fuzz gate:
kasm 2 055 937 runs, snapshot 3 136 773, syntax 779 974, protocol
1 722 746, each `build=ok`. The Linux gate: `stop` 4 of 4, `kernel-test`
271 of 271 at `verify=all`, the plain VM piece 512 tests in 295 s with
`failed_tests=0`, the loaded one 512 tests in 335 s with
`loops_alive=12/12`. The A/B: one worker 0.996 to 1.004, eight workers
0.955 to 1.074, instructions 0.999 to 1.006, checksums the same.

The matrices, `shell-report.py --bar`, the first run beside the Delay
row's (159 rows each):

| column | Mac | iPhone |
|---|---|---|
| launches failed, checksums not ok | 0, 0 (0, 0) | 0, 0 (0, 0) |
| rows missing frames | 6 (6) | 5 (6) |
| frames missed | 3596 (3594; 3579 the hog rows by design) | 3584 (3587) |
| fallbacks, unjustified | 0, 0 (0, 0) | 0, 0 (0, 0) |
| stalls (longest) | 675, 24.25 ms (689, 20.96 ms) | 0 (0) |
| main flips | 715 (714) | 366 (366) |
| Delays fired, late at 100 ms | 12 721, 0 (12 699, 0) | 12 701, 0 (12 709, 0) |
| longest stop | 12.10 ms (11.89) | 16.60 ms (18.22) |
| longest wait for a safepoint | 0.60 ms (0.39) | 9.32 ms (6.24) |

The iPhone's scenario rows ran at thermal "serious". The second
run's matrices (`verify/bar2-matrix-mac.txt`, `bar2-matrix-iphone.txt`,
159 rows each, no launch failed, no checksum wrong, no fallback): the Mac
6 rows missing frames and 3599 frames missed (3579 the hog rows), 686
stalls with the longest 19.61 ms, 714 main flips, 12 692 Delays fired and
none 100 ms late, longest stop 11.61 ms, longest wait for a safepoint
0.63 ms; the iPhone 6 rows and 3586 frames (3576 the hog rows), no stall,
366 main flips, 12 639 Delays fired and none 100 ms late, longest stop
16.37 ms, longest wait for a safepoint 10.90 ms (a scavenge, the marker
the last to park). The iPhone's scenario rows ran at "serious" again, and
some of its golden rows as well; its 10.90 ms wait is read with that.

## The main session's second tier run

The process says a gate that fails on something else is investigated and
handed back, not run again and again. The main session ran the tier once
more, on the last commit, under a rule written before it started
(`verify/rule.txt`, 09:26:41): it is the tier on the true last commit, the
repeat that a gate time and a margin far outside their history are owed,
and one more count of the Linux piece; `failed=0` means recorded and
pushed with both runs said; a second failure of the same Linux test, or
any other failure, means recorded locally and not pushed; no third run.

The run started at 09:26:48 on 66ef0e4 with nothing else of Kajo running
and ended at 11:33:44: "check-tier done core failed=0 7616s". Under the
rule the module is recorded with both runs said and pushed. The rule's
two readings: `swift-test-load` took 361 s (at most 450 s: the first
run's 576 s was not the commit's), and `relocation.runKernel.true.stw`
read 548 of 900 s in `tsan-load` (under 720 s: not THIN again). The Linux
gate's plain VM piece passed. No third run was made.

## Corrections to the hand-back

- "It also failed on Linux during the Linux module": in that module's two
  single-process runs. In the gate's shard layout the kept files show the
  plain VM piece passing 4 of 4 times before this run and the loaded one
  5 of 5 (`~/kajo-scratch/{linux,delay-queue}/check/linux.txt`,
  `~/kajo-scratch/linux-small-faults/part4/`, `~/kajo-weekly/2026-11-30/`).
  This is its first failure in the gate.
- "The machine was slower in that phase" for `swift-test-load` was a
  reading. The second run supports it (361 s on the same code) and
  does not say what was slow.
- The hand-back's bar puts item 7 first and reads "none can be met under
  the rule" of all three; items 1 and 2 cannot, item 7 could.

## Found, and not this module's

- `anOffloadedCollectionFindsACrossNurseryHolder` is thin on Linux in the
  gate's own layout as well: it failed 1 of 12 kept runs of the gate's plain VM
  piece (4 before this module, the two tier runs, the agent's 6). A reading from
  the code, not reproduced: the young collector thread runs every queued
  collection and then its verifier once (`drainQueueLocked`,
  `afterYoungCollection`), and the test opens two collections one after
  the other and waits 120 s for two verifier runs. When the second
  collection is queued before the collector thread takes its mutex again
  after the first, both run in one drain, the verifier runs once, and the
  wait can never hold. The tier's log fits: the one issue is that wait and
  the test's other checks passed. Why Linux would show that order and the
  Mac not is not established.
- Seven words carry lock-free protocols with no model step and no test
  switch, so the rule did not take them: `externalHead`'s push and drain,
  the parallel scavenge's `inCopy`, `idle` and `poolCount`, `roundSerial`,
  `done`, `attention`. No broken variant argues from their order.
- The random walk gets weaker with every point added: a fault that needs
  one thread to run through k points without a switch is met with a
  chance that halves per point. A strategy whose chance does not depend
  on the number of points (a few priority changes at random steps) is not
  built and not measured.
- `scripts/seeded.sh` run by hand with a socket on stdin fails as "no
  test ran" (`script` refuses the socket); the tier runs it with stdin
  from `/dev/null` and passes.

## The open questions, as built

1. A seam, or a point call at each site? Built: the seam; the default
   build is identical.
2. Which words? Built: the rule's ten.
3. Does `enterZero` join the gate's variants? Not built; it cannot be
   found by a point.

## Open questions

1. **Do the VM words' points stay on by default in the seeded build?**
   They found no variant that the heap words' points missed, cost 10 to
   29 percent more steps, and moved `countReleasedAsParked` out of the
   200-seed budget. Built: on, as the rule said before the searches. The
   main session recommends: on for now, since the default build pays
   nothing and every random program now runs through the orders the
   models argue from; and question 2 before more points are added.
2. **Is a strategy that does not weaken with the number of points
   measured for the seeded scheduler?** A small module in the seeded
   build only (the files are under `Platform/`, so the core tier): the
   eight variants searched under the random walk and under the new
   strategy with the same budget, a rule written first. Recommended: yes,
   measured first, before any module adds points. Not started.
3. **Does the seeded scheduler model a store buffer** for the three
   faults it cannot reach (`enterZero`, `quiescentWakeZero`,
   `arrayCopyOrdering`)? Recommended: no. The relocation and the
   young-collection models find all three; the scheduler's doc now says
   which faults are the models'.
4. **Is the thin Linux test given its order?** The reading above says
   the test, not the collector, is at fault: it waits for two verifier
   runs after two collections that may share one. Recommended: yes, a
   test's change (the second collection after the first one's verifier
   run), and only after a probe shows the old order failing and the new
   one clean. The main session wrote the probe and its rule before the
   second tier run ended (`~/kajo-scratch/offload-test/rule.txt`,
   09:35:12) and runs it next if the clock allows; what it shows is a
   record of its own or a "Since" here. Nothing of it is in this
   commit.

## Since, 2026-12-03

Question 4 is built: `71-offload-test-order.md`. The probe showed the
reading (the old order ended 85 of 2000 rounds on Linux and 1 of 2000 on
the Mac with two collections and one verifier run; the new order none),
the unchanged test failed 3 of 100 runs on Linux with the tier's own
issue and the changed one 0 of 100, and the test now opens its second
collection after the first one's verifier run (98b4a27).

## The owner's answer, 2026-12-03

The main session listed six questions of the night in its report of
2026-12-03 and asked whether it takes the recommended option on each. The
owner: "Yes, as recommended".

1. The VM words' points stay on by default in the seeded build.
2. A strategy that does not weaken with the number of points is measured
   for the seeded scheduler before any module adds points: the eight
   variants under the random walk and under the new strategy with one
   budget, a rule written first. A brief follows.
3. The scheduler models no store buffer. The models find the three faults
   it cannot reach.
4. Built before the answer, as decision 71.

Question 2 was measured the same day: `73-seeded-strategy.md`. Counted
over 2000 seeds, the VM words' points took `countReleasedAsParked` from 80
failing seeds to 1 under the default walk; a walk that keeps the token 0.9
finds it 366 times and every other variant as often as before. The change
is briefed as `docs/modules/seeded-walk.md`.
