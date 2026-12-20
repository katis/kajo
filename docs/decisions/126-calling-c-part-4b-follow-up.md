# 126. Calling C, part 4b's follow-up: the lock-free way back, as the default

2026-12-20. Brief and record: `docs/modules/ffi-parallel-calls.md` ("The
follow-up: the lock-free way back, as the default", "The follow-up as
built", "The main session's check of the follow-up"). Built by a build
agent on d3144c5 (eight commits to 47d906c; the final code commit
60bf5a5, the rest docs), verified by the main session while the owner was
away. The rule was written before the agent started and after part 4b's
numbers were read (`~/kajo-scratch/ffi/parallel/followup/rule.txt`, its
hash as it was): it reverses the first rule's verdict (decision 125) and
says so in its first lines.

## What is not met, first

- **The tier read `failed=2` and was not run again**
  (`~/kajo-scratch/ffi/parallel/followup/check/gates.log`: `check-tier
  done core failed=2 14458s` on 19b7b04, the commits after it docs only).
  One test failed in `tsan-load` and one in `test-release`, neither the
  follow-up's test:
  `ForeignAwayFollowupTests.aDelayFiresWhileEveryRunnerIsInC(2, broken)`
  (the broken variant let the Delay fire; 0 of 10 runs under the loaded
  sanitizer on the start, on the head and on the head the mutex way) and
  `SafepointTests.operationsWhileOtherWorkersRun` (ops 1 where 3 are
  asserted; 0 of 53 runs on each commit, alone, loaded, the release
  bundle whole and the VM bundle; no failure of it in any kept
  `test-release` file before). Each one's shape was forced on the start
  as on the head by an order the test does not make (the Delay's Process
  forked after the readers, 3 of 3 on each arm; the host's first
  operation 3 s late, 3 of 3 on each commit). The clause files' times
  were moved by later edits, and the second clause's first time was not
  read from a clock (the agent says so).
- **Beside frequent stops, a Process that shares the workers with busy
  callers runs slower the lock-free way.** `rebind8`'s 150 rounds take
  1261 ms against the mutex way's 1137 with the verifiers off and 7320
  against 4562 with every verifier (the main session's launches: 6667
  against 4483 interpreted, 9219 against 4119 under the hot JIT). Its
  eight callers make 10 to 16 million calls in that time against 0.4 to
  0.8 million: the callers really run now, and the round Process gets
  less of the workers. Said in the rule (G6), not decided by it.
- **A stop with one call held costs about 0.13 µs more**, in both ways of
  the head (15.6 and 15.8 µs for 80 stops against the start's 5.2): the
  stopper reads every worker's word.
- **The watcher looks more often outside stops** the lock-free way (483
  to 612 looks against 98 to 108 in `rebind8`): the callers are in C at
  almost every look. It gives no runner for it (`watcherTwice` 0). Not
  fixed.
- **The brief's "seven to ten times as often" was a wrong comparison**
  (the main session's): it set f0433ca's watcher, which looked every half
  millisecond in a stop, beside a head that looks every 5 ms there. With
  the 5 ms kept, the looks in a stop are the start's.
- Clause e was read with the rule's 3 percent floor. `st-closures` at one
  worker reads 0.978 of the start (faster) in the head and in the padded
  head, so it follows the head's code and not the loop's place: the 2
  percent that part 4b's removal cost it is back. What in the code does
  it is not established.
- The mutex way does not scale (T(8) 800 ms against T(1) 44); it stays
  as a switch only.
- The agent's own stress program met no Process in C at a kill. The main
  session's new one does (below).
- No device row and no app row (no app calls C). The lock-free way is a
  second protocol to keep proved; its model and tests are in the gates.

## What was built

- **The restore** (62c5342): part 4a's lock-free way out of the VM and
  back, and part 4b's step 4 (the run slots' count kept by each runner's
  own word), as they were at f0433ca, with the tests, the seeded variants
  and the table rows. `Sources` differs from f0433ca in three hunks:
  `fastWayByDefault` is true; the watcher's 5 ms between looks while a
  stop is requested (part 4b's step 5 had added it in the commit that
  removed the lock-free way, so f0433ca alone would have lost it); one
  comment. `models/` has no diff.
- **The default**: `ForeignTestSwitches.fastWayByDefault` true;
  `KAJO_AWAY_MUTEX=1` in the environment is the mutex way for a row, read
  when a VM's switches are made.
- The stale comment at `ForeignTable.retired` (60bf5a5).
- `scripts/check-hot-path-arc.sh` is the start's: `foreignCallLookingUp`
  keeps 2.

## The rule, clause by clause (the agent's block, seven rounds)

- a, yes: one call of `labs`, ns: the start 71.1 and 69.8, the head the
  mutex way 72.8, the lock-free way 55.4 (the bound 60.8).
- b, yes: T at 1, 2, 4, 8 callers, ms: the lock-free way 37, 37, 36, 37;
  the mutex way 44, 159, 477, 800; the start 43, 159, 484, 785.
- c, yes: `zero8`, verifiers off: 1146 ms against the mutex way's 1203.
- d, yes: time to safepoint over 80 stops: 6.14 ms beside eight lock-free
  callers; 7.07 and 6.96 beside eight plain loops; the bound 7.17.
- e, yes: `interpret` identical; every one-worker instruction ratio
  0.9997 to 1.0005; `sends` follows the loop's place, `st-closures` the
  head's code (faster).
- f, yes: `just model-check` 130 tests; the foreign suites both ways, 67
  tests each; idle and one long call 0 watcher looks both ways.
- g, yes by its second half: the two failures counted on both commits and
  forced on both.
- G5: the lock-free way scales (37 against 37). G4 did not apply.

## The main session's check

Under `~/kajo-scratch/ffi/parallel/followup/verify/rule.txt`, written
first, its hash as it was. Files in
`~/kajo-scratch/ffi/parallel/followup/verify/`.

- **The restore, read as a diff.** Against f0433ca: the three hunks
  above, the later forms of two test files and the gate script's number.
  Against part 4a's code the protocol files gained only step 4
  (`runnersAway`: every reader of the run slots' count also reads the
  runners' words; the mutex way alone still counts) and the worker's own
  call counter. No fault found.
- **The machine code.** f0433ca against the head: 509 hot-path functions
  compared, 509 the same. The start against the head: 454 compared, 415
  the same, 39 differ (`stopWorld` and its specializations,
  `awayCallsNow` and the away functions, `pollSlow`, `backgroundLoop`,
  `runMainTurn`), 62 unpaired; `interpret` the same, 1543 instructions.
- **The models.** `just model-check`: 130 tests, rc 0. In a scratch copy
  of the run slots' model, three configurations of the main session's
  choice: a fast and a mutex runner with readers that read the count
  alone lose a wake; two fast runners, one returning, with the word
  stored by release lose a wake; the start's counted fast way with
  count-only readers loses none (the control).
- **The rows, by the main session's program** (three rounds, arms
  rotated; ms at 1, 2, 4, 8 callers): the start 42, 154 to 157, 493 to
  511, 797 to 820; the head the mutex way 43 to 44, 156 to 165, 505 to
  542, 776 to 794; the lock-free way 34 to 37, 36 to 37, 37, 37 to 39;
  the head with the variable unset 35 to 37, 37, 37, 37 to 43, so the
  default is the lock-free way.
- **The price of one call**, five rounds: the start 50 to 57 ns, the head
  the mutex way 52 to 57, the lock-free way 33 to 36.
- **A stop's time to safepoint**, 80 stops, five rounds, ms: the head
  beside eight lock-free callers 6.08 to 6.37; beside eight plain loops
  6.49 to 7.30; beside eight mutex-way callers 2.86 to 3.81; the start
  3.10 to 3.42 beside callers and 6.79 to 7.25 beside loops.
- **The programs**, both ways, interpreted and hot, 48 launches: the 30
  ms Delay 32 to 40 ms; sleepers, the held buffer, the termination in C,
  the pipe (3000 of 3000), churn, zero8 (wrong 0 in 52.2 and 46.5 million
  calls the lock-free way) and rebind8 with every verifier; idle and one
  long call 0 watcher wakes and 0 looks. Every verifier failure count 0.
- **A new program, `cstorm`**: eight callers that are in C most of the
  time (a call of 1.5 ms), a killer that terminates one every
  millisecond, full collections every 3 ms, the binding compiled again.
  Twelve launches, both ways, interpreted and hot, 2 and 8 workers, the
  verifiers off and all: 74 to 461 kills a launch met a Process inside C;
  every Process ended, each `ensure:` block ran once, none went on past
  its next call, wrong 0. Its first form counted a `terminate` that
  answers false and read 0, because `terminate` waits for a short call.
- The tier's files (every other gate rc 0, no leftover, no THIN or PAST
  row), the doc's hunk (appended only), no process left, git clean, no
  token in a kept file. A helper process of the owner's Docker ran at 0.4
  of a core beside the rows.

## Decided by the main session (the owner may reverse each)

1. Recorded with the tier as it read.
2. **The lock-free way is the default**, by the rule. The mutex way stays
   as a test switch and as `KAJO_AWAY_MUTEX=1`.
3. The two failed tests get their order as step 0 of part 4c: the host's
   operations run until the Processes have seen them, and the Delay's
   Process waits before the readers go into C. Until then a failure of
   either line is thin.
4. The watcher's looks outside stops are left as they are.
5. Part 4c (a view of a part of a buffer, errno, calls on the main
   thread) is next. Its code keeps the store-then-load pairs on the
   worker's word.

## For the owner, not blocking

Should the lock-free way be the default (decided yes above)? Eight
workers' four million C calls take 37 ms where the mutex way takes 800,
and one call 55 ns where it takes 73. It costs a second protocol to keep
proved, and beside frequent stops a Process that shares the workers with
busy callers runs slower (the `rebind8` rows).

## Not verified

The agent's sanitizer, release, seeded and Linux runs by hand (read, not
repeated); `ForeignParallelTests`' later form line by line; the agent's
padded A/B; what code `st-closures` follows; the Delay-after-a-stop row;
a device or an app.

## The owner's answer (2026-12-20)

Asked by the owner: "Can we keep only the lock-free way? Do we even need
to hang on to the other one?" The main session answered that the locked
way cannot go, because the lock-free way falls back to it when a stop is
requested or a round is open as a call begins (`awayBegin`,
`Sources/KajoVM/Workers/Safepoint.swift`), and offered to take the
switch that forces it for every call, `KAJO_AWAY_MUTEX`, out of product
code. The owner: "Nah, keep it. I was just wondering if there's two
different solutions hanging around for no reason . but since they work
together the env can stay".

Read by the main session as: `KAJO_AWAY_MUTEX` stays in product code, and
the lock-free way stays the default (the question above, answered yes).
The owner may correct this reading. Nothing was built for it.
