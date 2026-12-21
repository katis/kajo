# 129. Three thin tests of 2026-12-21, and where the week's test time went

2026-12-21. Brief and record: `docs/modules/thin-tests-1221.md` ("As
built", "The main session's check"). Built by a build agent on c0ccea5d
(7 commits to e5082952; the last change to test code is aa9bb56a, the
commits after it are the doc), verified by the main session while the
owner was away. Test code only: nothing under `Sources/`, `scripts/`,
`kernel/`, `tools/` or `lower/` changed. The verification rule was
written before the agent started
(`~/kajo-scratch/thin-tests-1221/verify/rule.txt`).

What it is for: the weekly run of 2026-12-21 failed three gates and the
tier of decision 128 one, each on a test that asserts something happened
without making it happen. Three of those tests now make their order or
say what they saw, and a table says where the weekly run's two extra
hours of tests went.

## What is not met, first

- The tier read `failed=1`: the Swift tier in 8131 s on 99f9cc86 (the
  doc commit after the final code commit aa9bb56a), and it was not run
  again. `swift-test` failed two tests the module did not change:
  - `ForeignAwayFollowupTests.aCallThatGoesAwayWhileTheWatcherDecidesToSleepIsSeen(broken:
    false)`, `heldInHook=false`: the long call was not made inside the
    watcher's window. Counted by the agent under a clause written first
    (`check/clause.txt`), its suite 10 times a commit beside twelve
    loops: 3 of 10 failed on c0ccea5d and 2 of 10 on the head (the main
    session counted the same from the kept files). Not the module's. It
    is a thin test no record had named: its hook holds the scheduler
    lock for up to 10 s while it waits for a call that needs the lock's
    holder to go on.
  - `TargetWaitTests.workAfterIdlingGetsItsTurns`, "no turn ran the
    work": 0 of 10 on each commit. Read by the agent: it takes its
    baseline after a turn that may already have run the work.
- The held-call test's cause is still not known. Nothing in the three
  kept failures or in the code named one; what is built is the line that
  will say, the next time, whether the call was made and what ended it.
- Why the watcher started a second spare in the weekly run's failing
  Delay case is not shown. It is read from one line (`sparesStarted=2`
  where the seven passing broken lines of that run read 1), and the
  forcing run makes an idle spare another way.
- The weekly run's layout (test threads above the load loops) cannot be
  made from a session, so the relocation tests' fix is shown under a
  slowed marker, not in that layout. The weekly run of 2026-12-28 is the
  first real reading.
- The two sanitizer gates of a weekly run are not shorter: the table
  says where the time went and nothing was cut.

## What was built

1. The relocation kernel tests
   (`oldheap...` and `fragment...UnderAggressiveRelocationMatchesStopTheWorld`)
   run the kernel in whole rounds on one relocating runtime until the
   collector has selected blocks in two cycles. Each round's checksum is
   compared with the oracle's, each round's cycle is let finish, a round
   that begins no marking cycle fails, eight rounds is the ceiling, and
   the rounds are a margin (`relocation.<name>.rounds`). The three-run
   repeat on new runtimes is gone. No assertion changed. By hand:
   `KAJO_RELOC_MARKER_SLOWDOWN=<n>`.
2. The tests' C file counts its holds since a case's start (entered,
   left by a release, left by the 600 s bound, releases asked, inside
   now), and `holdCall` and the held direct buffer test reset them and
   the `kt_hold_fill` globals where a case starts. A wait for a hold
   that runs out prints them as they stand and as they stood before the
   reset. By hand: `KAJO_HOLD_RELEASE_EARLY=1`.
3. `aDelayFiresWhileEveryRunnerIsInC` puts every runner (the background
   workers and every spare started) into C before the Delay falls due:
   an idle runner gets a reader of its own, a starting spare is waited
   for. The Delay's Process counts in C before it writes. A round whose
   Delay fired first, or that could not settle, is void and is made
   again with the Delay twice as long, at most four rounds. By hand:
   `KAJO_FOLLOWUP_IDLE_SPARE=1`.
4. The table `~/kajo-scratch/thin-tests-1221/part4/table.md` (made by
   `scripts/item4.py` from the two weekly runs' kept files).

## What the forcing runs showed

| item | on c0ccea5d with the seam alone | on the head |
|---|---|---|
| 1, marker slowed 64 times | both tests failed 2 of 2, one selecting cycle in each of three runs | both passed 2 of 2, in 2 rounds |
| 2, every hold released early | "terminated, answer Optional(7)" and no more | `entered=1 leftByRelease=1 leftByBound=0 releasesAsked=60838 inside=0` |
| 3, a spare made idle | both broken cases failed 2 of 2 ("the Delay's Process ran") | passed 3 of 3, one extra reader a case |

The slowdown was chosen by a rule written first (the smallest of the
ladder at which the start fails 2 of 2): at 16 the start read three
selecting cycles, at 32 exactly two.

## Where the week's test time went

| gate | 12-14 | 12-21 |
|---|--:|--:|
| `swift-test` | 590 s | 874 s |
| `swift-test-load` | 675 s | 939 s |
| `tsan` | 3892 s | 5808 s |
| `tsan-load` | 4047 s | 6787 s |
| `test-release` | 221 s | 369 s |

By shard, the five largest growths are the compiler shard under the
sanitizer (3356 to 5216 s plain, 3386 to 6116 s loaded), the random
shard there (1991 to 2941 s, 2349 to 3387 s) and the VM shard loaded
(2768 to 3556 s). The compiler shard is as long as `ForeignCSuites`, the
serialized parent of every suite that shares the tests' C globals: 5100
s in `tsan` and 5279 s in `tsan-load`, of which `ForeignAwayEndTests`
alone is 2683 and 2937 s. The random shard gained seven parameterized
suites, five from the JIT's parts and two from calling C. A test's own
reported time says little in the shards that run tests side by side
(fifteen of the random shard's seventeen read 810 s each).

## The main session's check

By the rule's eight clauses; files under
`~/kajo-scratch/thin-tests-1221/verify/`.

- V1: the diff touches six files under `Tests/` and the module doc.
- V2: `cyclesSelected >= 2` with the verifier runs, the oracle's
  checksum (now at every round), `verifierFailures == 0`, the Delay
  test's `!met` and `met` and `kt_holding() == 1` are still asserted.
  In the Delay test `met` now says the Delay's Process ran; that the
  readers were then woken is still asserted by the wait for the end.
- V3, the main session's own run (`v3.sh`, `v3/`): the start with the agent's seam alone and
  the marker slowed 64 times failed both tests by their own assertion, 1
  run each (one selecting cycle in each of the three runs); the head
  under the same switch passed both, 3 runs of 3, each in 2 rounds with
  every round's checksum the oracle's; with no switch, each test alone 5
  times on each commit, 0 of 10 failed on each, every head run took one
  round (10 to 29 selecting cycles) and an invocation took 10 to 12 s on
  both commits.
- V4 and V5: read in the agent's files (`part2/`, `part3/`), as in the
  table above. In the tier's and the by-hand gates' own lines every
  Delay round was the first, none void, no extra reader.
- V6: three rows of the table counted again from the weekly bundles'
  `Test run` lines (the loaded sanitizer gate's compiler shard, the
  plain one's random shard, `swift-test`'s VM shard): the table's
  numbers. `ForeignCSuites`' and `ForeignAwayEndTests`' times read in
  the same files.
- V7: `gates.log` as the agent quoted it; `tsan-load` 6345 s with no
  sanitizer report, its shards 767, 17, 2, 358 and 43 tests; the margins
  table has no THIN and no PAST row, and the new margins read 1 round of
  8 and 1 round of 4. In the tier's gates the relocation tests took one
  round each (4 to 11 selecting cycles in the debug gates, 7 and 34 in
  the release build).
- V8: the agent's counts before the tier (plain and under the sanitizer,
  alone and beside twelve loops), its `swift-test-load`, `test-release`
  and Linux VM tests by hand were read, not repeated.

## Decided by the main session (the owner may reverse each)

- Recorded and pushed with the tier as it read.
- The two tests the tier failed get their order in a follow-up of this
  module, built by the same agent, with the Swift tier run again: the
  watcher's window opens only once the call is in C (or the hook waits
  without the scheduler lock), and the target-wait test reads its
  baseline before the work can have run. Forcing first, as for the
  three.
- The brief's two open questions as built: the three-run repeat is gone;
  `test-release` runs the driven test at full size.
- Nothing is cut from the sanitizer gates now. Whether a tier's
  sanitizer gate runs the seven new random suites and
  `ExitTerminationTests` at a smaller size is asked of the owner
  (below); `ForeignAwayEndTests`' 45 minutes under the sanitizer is read
  first, in the follow-up, for what its time is made of.
- The relocation tests and the Delay test are no longer named thin; the
  held-call test stays thin until its line names a cause.

## For the owner (not blocking)

1. Should a tier's sanitizer gate run the seven new random suites and
   `ExitTerminationTests` at a smaller size, whole in the weekly run?
   That goes against the word of 2026-11-13 once more, as check time did
   for five tests. Recommended: not yet; first each of those tests
   prints its own body time, so the choice is made on numbers.

## Not verified

- The relocation tests in the weekly run's layout.
- The agent's runs under the sanitizer and on Linux by hand (read).
- Why `ForeignAwayEndTests` takes 45 minutes under the sanitizer.
- What the main thread does in the two failures the tier found.
