# 128. Calling C, part 4c's follow-up: buffer calls from several workers, and the hot JIT's 2 ns

2026-12-21. Brief and record: `docs/modules/ffi-views-errno.md` ("The
follow-up: buffer calls from several workers, and the hot JIT's 2 ns",
"The follow-up as built", "The main session's check of the follow-up").
Built by a build agent on 2ec275e on 2026-12-20 (14 commits to c09d95f;
the last change under `Sources/` is cf01729, the commits after it are a
test and docs), verified by the main session while the owner was away.
The rule for what it may cost and the verification rule were written
before the agent started (`~/kajo-scratch/ffi/part4c/followup/rule.txt`,
`verify/rule.txt`, their hashes as they were). The tier could not start
before the weekly run of Monday 02:00, so a detached script started it
when the weekly run's last line came (08:24).

What a program gets: calls that pass a buffer or a `ByteSpan` to C now
run side by side on several workers. Eight workers' calls with a buffer
take what one worker's take (25 ms where they took 242) and with a span
30 ms where they took 1011; one call with a span costs a fifth less.

## What is not met, first

- The tier read `failed=1`: the core tier in 14 204 s on c09d95f (code
  cf01729), 26 gates of 27 passed, and it was not run again. The failure
  is `swift-test-load`, the compiler shard,
  `ForeignAwayTests.aStopDuringAHeldCallReturnsAtOnce(.full, startsRule:
  true)`: the test never saw its C call held in 120 s, and the Process
  had ended with its answer. The same wait ran out in part 2's tier
  (`aHeldDirectBufferStaysWholeWhileCollectionsRunAndAStopWaits`) and in
  part 3's (`.install, startsRule: true`): three times in three modules,
  each in the loaded plain gate, each under the rule "a stop waits for a
  call". The follow-up changes none of that code. The cause is not
  known: the line's answer is a C global the case before also set, so it
  does not say whether this case's call was made. Not counted alone (0 of
  16 and 0 of 6 counted runs in the two earlier modules).
- The weekly run of 2026-12-21, on the same commit, read `failed=3
  (swift-test-load tsan tsan-load)` in 6 h 21 min:
  - The two relocation kernel tests
    (`oldheapUnderAggressiveRelocationMatchesStopTheWorld` in
    `swift-test-load`, it and `fragment...` in `tsan-load`) each ended
    with one selecting cycle where two are asserted, after their three
    runs; no verifier failed. The tier on the same commit passed them
    with 4 to 9 cycles. The edge is old: each of the seven kept weekly
    runs read the minimum of 2 cycles in two to six of these tests'
    eight lines, six of the seven printed a "runs to see two" line, and
    the first (2026-11-08) failed `fragment...` in `tsan-load` in the
    same way. The weekly's LaunchAgent is
    `ProcessType Interactive`, so its test threads run at priority 37,
    above the load loops (31), where a session's run at 31, and the kernel ends in 5 s where a session's
    loaded run takes 20. Counted under a rule written first
    (`thin/rule.txt`): alone with no load, 0 of 10 failed on the start
    (2ec275e) and 0 of 10 on the head, 11 to 24 cycles on both, the head
    lower in 6 and 5 of the 10 pairs; beside twelve loops at `nice 5`, 0
    of 10 and 0 of 10, 10 to 22 cycles. Neither count reached the
    weekly's layout (no run under 10 cycles), so by the rule the
    follow-up is not shown to have caused it and is not excluded. What
    changed between the two weekly runs is six parts of calling C; the
    loaded gates beside these tests are also half again as long.
  - `ForeignAwayFollowupTests.aDelayFiresWhileEveryRunnerIsInC(workers:
    1, broken: true)` in the plain `tsan`: the broken variant did not
    show its fault. Decision 127 gave this test an order after `(2,
    broken)` was thin; it is still thin in another case. Not counted.
- The weekly run's test gates are much longer than a week before:
  `swift-test` 874 s (590), `swift-test-load` 939 s (675), `tsan` 5808 s
  (3892), `tsan-load` 6787 s (4047), `test-release` 369 s (221). That is
  what the tests of six parts cost; it is not split by part.
- The rule reads no on two clauses. B4 (a stop's time to safepoint beside
  eight span callers at most 1.03 of the start's): 6095 µs for 80 stops
  against the start's 5057 by the main session's rows. The clause had no
  third arm: beside eight plain loops that call nothing the same 80
  stops take 6989 to 7038 µs, so the head's span callers cost a stop
  less than plain loops do, and the start's were cheap because they
  stood in a queue at a lock. The fault is the main session's rule;
  decision 125 had the same fault and its lesson was not carried over.
  B3 (one lock-free call of `labs` no dearer): no by 0.02 ns on cf01729
  by the stricter reading, yes on 9270199, the same code on that row's
  path.
- The hot JIT's 2 ns are not all back. One plain call under the hot JIT
  reads 47.0 ns on 308b694 (before part 4c), 48.5 on 2ec275e and 47.6 on
  the head by the main session's pooled rows: 0.9 of the 1.5 ns came
  back with the argument's record packed into 72 bytes again, and 0.6 ns
  (1.3 percent) is still there, inside the rule's 3 percent floor, so
  "found" is said of a difference the rows cannot hold.
- The brief's test of a forwarding stop during a span's call is not
  built (no seam forwards a byte object while C holds a call); the path
  is read, not tested.
- `foreignRefused` is still one shared word, and no row of refused calls
  was measured.
- The Linux gate's plain VM piece failed
  `DelayQueueTests.theBrokenVariantsDelayWaitsForTheGlobalQueue` once by
  hand (0 of 5 alone on the Mac on each commit); it passed in the tier.
- The main session's new program under a stop at every poll did not
  finish on either commit in its bound and is not counted.
- Two sentences of the agent's doc are stale: it says
  `pendingRootCount` and `isQuiescent` read the slots seq_cst (relaxed
  since cf01729), and its table says `spanNotRooted` was not run again
  where its hand-back says it was.

## What was built

- The counters of buffers passed where they lie, buffers copied, spans
  and errno calls are on each worker's own line (`WorkerShared`), bumped
  by the worker and summed by `VM.counters`, as the call count was since
  part 4b. A call's buffers are counted out of line
  (`foreignCountBuffers`).
- A span's object is held for its call with no lock: each worker owns
  four pending-root slots (`foreignSpanSlots`, `Worker.foreignSpanBase`),
  reserved for every worker slot when the VM is made, on a 128-byte line
  of their own. `foreignSpanRoots` stores the object seq_cst before the
  worker goes away; `foreignSpanRootsRelease` clears the slot after the
  door back and the copies back, before the answer. A fifth span in one
  call takes an ordinary pending root under the lock. A stop's roots, a
  forward, a young collection and `pendingRootCount` read the slots as
  they read every pending root; the stop verifier fails a slot that
  holds an object outside a call.
- `ForeignArgument` is 72 bytes again, with a test of its size.
- Test switches: `countersOneWorker`, `spanSlotsUnused` (the start's way,
  a control) and `spanSlotKept` (by hand: the stop verifier traps).
- Part 1's measurements by leaving suspects out, all out and each put
  back (`part1/`).

## The numbers (the main session's rows)

`spanpar`, the lock-free way, a round's time in ms:

| | start, 1 caller | start, 8 | head, 1 | head, 8 |
|---|--:|--:|--:|--:|
| a buffer | 22.5 | 242.3 | 22.7 | 25.1 |
| a span | 32.1 | 1010.9 | 25.3 | 29.9 |

The mutex way on the head at 8 callers: 725.0 and 802.4. One plain call
of `labs` (`price10`, pooled): interpreted 37.2 ns on 308b694, 36.3 on
the start, 35.7 on the head; under the hot JIT 47.0, 48.5 and 47.6. A
stop's time to safepoint, 80 stops, µs: beside eight `labs` callers 6259
on the start and 6073 on the head; beside eight span callers 5057 and
6095; beside eight plain loops 7038 and 6989.

## The tier

`~/kajo-scratch/ffi/part4c/followup/check/`: the core tier, `failed=1`,
14 204 s, c09d95f, Xcode 27.3. `swift-test-load` rc 1 in 1233 s (the one
test above); `tsan-load` rc 0 in 6200 s with no sanitizer report;
`arc-check` 162 of 162 names, check 6 with `foreignArgument` 6 of 6;
`seeded`, the native gates, `test-release`, `model-check`, `soak`, the
four fuzzers, `apps`, `kernel-test`, `jit-default`, `linux` (785 tests a
VM piece, `findings_skipped=1`), `new-check`, the A/B, the Mac's matrix
and the iPhone's all rc 0, every gate `leftover=0`. The A/B's 1-worker
rows read 0.995 to 1.005 with instruction ratios of 1.000 and the loop
at 0 mod 64 on both sides; its 8-worker rows 0.966 to 1.049 at
instruction ratios within 0.3 percent. The margins table has one PAST
row, the failed wait, and no THIN row. The compiler shard has 358 tests
in 76 suites, the VM shard 767 in 44.

## The main session's check

Files under `~/kajo-scratch/ffi/part4c/followup/verify/` (`notes.md`).

- The diff 2ec275e..c09d95f read whole, with the order of a call's steps
  (root, hold, away, C, back, errno and counts, copies back, release,
  answer) and each reader of the slots: no fault found.
- A program of its own, `slot8` (eight workers, spans in one to five
  buffers a call, collections and saves beside): 40 launches under ten
  sets of options (both ways out of the VM, both engines, every
  verifier), rc 0, no wrong byte, `foreignSpans=53000` exactly each
  time. Part 4c's four programs: 44 launches rc 0. The older programs:
  56 launches rc 0.
- The rows above, and the pause control with its third arm.
- The disassembly diff of the hot path's objects: 509 functions
  compared, 478 the same, `interpret`, `gatherRoots`, `awayBegin` and
  `awayEnd` among them; 30 forms of `stopWorld` differ by the stop
  verifier's new check and `Interpreter.init` by one store.
- The tier's files read: `gates.log`, the margins table, the sanitizer
  outputs for reports (none), the test counts, `arc-check`'s names, the
  A/B's table.
- The weekly run's failed tests read in its kept outputs and in five
  earlier modules' tiers, then counted (`thin/`: `rule.txt` with its
  addendum and times, `a1/`, `a1b/`, and two counts stopped because
  their loops came up at the wrong `nice`).

## Decided by the main session (the owner may reverse each)

- Recorded and pushed with the tier as it read. The failed test is
  older than the follow-up and the follow-up's own gates, suites and
  programs passed.
- The relocation kernel tests are fixed as tests, as step 0 of the next
  module that owes a Swift tier: the kernel runs until two selecting
  cycles were counted (a flag the test sets, a ceiling on the wait), so
  the assertion no longer rests on how the cores are shared. Until then
  a weekly run can fail on them and such a failure is thin.
- `holdCall`'s failure line gets a count of the hold's entries and of
  the releases made in the process, in the same step 0, so the fourth
  failure says whether the call was made and who let it go.
- The brief's three choices stay as built (four slots a worker; the root
  in pending slots; the hunt for the hot JIT's 2 ns ended).
- Nothing more is done about the 0.6 ns under the hot JIT.
- The growth of the weekly run's test gates is read by part in the next
  module's step 0 before anything is cut.

## The owner's answer on native memory across a restart (2026-12-21)

Asked how a restarted image can handle native memory, and given two
ways on (a resume list that classes can join; saved contents of an
`ExternalBytes` for those who ask), the owner: "Approach 1. sounds good,
no 2." Read as: a class can register to be told after a restart, so
that it reopens or allocates again what it needs; nothing of C memory
is saved; a stale address stays a `ForeignError`. Nothing is built or
briefed for it yet. Found while answering: `Smalltalk
class>>resumeAfterSnapshot` is a fixed list of four classes with no way
to join.

## For the owner, not blocking

- Nothing new. The earlier open questions stand (the names `ByteSpan`,
  `<errno>` and `Foreign errno`; the task-group proposal's three).

## Not verified

- The agent's sanitizer, seeded, release and Linux runs by hand (read,
  not repeated); the new Swift tests line by line; the leave-out arms.
- A forward during a span's call, by a test.
- Why the relocation tests read one cycle in the weekly run; why the
  held call was not held; a device or an app with spans.
