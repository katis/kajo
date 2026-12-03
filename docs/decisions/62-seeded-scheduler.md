# A seeded scheduler for protocol tests

The third of the four modules that came from the Rust review
(`59-rust-review.md`; the report's item 1, the gap `docs/VERIFICATION.md`
names). Briefed and built 2026-11-29 (`docs/modules/seeded-scheduler.md`,
with "As built"). Core tier. Final code commit dfe7857; the doc's last
commit is d1ab19a.

## Not met, and not verified, said first

- One of the six chosen variants is not found: `enterZero` (relocation,
  the epoch at `enterVM`), 200 seeds searched. Its window holds no
  scheduling point: two atomics on the VM's epoch words, which are not
  heap words. The rule, written first, expected it. The bar asked for
  three variants from three protocols; five are found, from five.
- Not verified by anyone: the Delay refusal's trap was never run (its
  message is quoted from the source); the seeded build was never
  typechecked for iOS; the native engine and `Sources/KajoDev/` are not
  under the scheduler; no generated app's binary was inspected for the
  scheduler's symbols (the default `kajo` was).
- Two numbers of the hand-back did not match their files. The existing
  interning test without its forcing found its fault in 11 of 20 loaded
  runs, not 12 (`broken/intern-noforce/runs.txt`; the doc is corrected in
  the record's commit). The toys' three loaded determinism runs say "1
  loops alive", not twelve (`part2/toys-loaded-runs.txt`). The main
  session's own loaded run (below) covers the toys.

## What was built

**A build of its own.** `-DKAJO_SEEDED` on the command line (`just
seeded`); `Package.swift` is not changed, and no product is ever built
with the flag. `Platform/Seeded.swift` (the scheduler) and
`Platform/SeededPlatform.swift` (the seeded forms of the mutex, the
condition, the pool lock, thread creation and join, the sleeps and the
clock) are wholly under `#if KAJO_SEEDED`; the default definitions are
under `#if !KAJO_SEEDED`, each directive on a line that was blank, so no
line of the default build moved.

**How a run goes.** `Seeded.run(seed:options:_:)` runs its body as thread
0 of a new schedule and waits outside it as the watchdog. Exactly one
thread of the run holds the run token. It gives the token up only at a
scheduling point, and the seed decides which runnable thread gets it
(a random walk: the running thread keeps it with probability 0.5, else a
uniform draw). Time is a virtual clock: 10 µs a point, 1 ns a read, and a
jump to the earliest timed wait when nothing is runnable. A run ends with
a step count and a 64-bit trace hash over each step's number, thread and
kind; the same seed gives the same count and hash. No runnable thread and
no timed wait is a deadlock report that names every thread's wait and who
holds the mutex it waits for; no step in 120 s of real time is a watchdog
report; both print the seed, the steps, the hash and the last 64 steps
with their call sites.

**The scheduling points.** Every operation of `PlatformMutex`, `PoolLock`
and `PlatformCondition` (so of `LockedState` too), thread creation, join
and end, `Sleep.microseconds` and `Sleep.yield`, every perturbation hook
(`perturb` begins with a yield in the seeded build), and every
non-relaxed atomic and every compare-exchange on a heap word
(`atomicWord` and `atomicByte` answer `SeededHeapWord` and
`SeededHeapByte` there). Not points: relaxed heap-word operations, the
VM's own atomics (the attention, safepoint and epoch words, the young
rounds' words), Swift's `Mutex`es, clock reads.

**Two lines of the VM have a seeded form:** `perturb` in
`Workers/Poll.swift` and `startDelay` in `Processes/External.swift`, which
refuses a Delay on a scheduled thread. No wait loop needed a new point:
each one already yields every 64 spins or sleeps, and that is a point.

**The tests** (`Tests/KajoVMTests/Seeded/`, empty in the default build):
six toys with three planted faults; the smallest VM (two workers, the
marker, the young collector, three Processes, five collections); the 23
configurations of the random programs under schedule seeds; the six
variants; a replay by hand. `Tests/KajoVMTests/SeededRuleTests.swift`
(the default build) reads the sources: no line the default build compiles
names the scheduler.

**The gate.** `seeded` (`scripts/seeded.sh`, `just seeded`), in the core
tier after `arc-check` and in the weekly run: the seeded build, its
suites, then the default release `kajo` and its symbols, none of which
may be the scheduler's. A change to `scripts/seeded.sh` owes
`check-tier-test`.

## Numbers

All files are under `~/kajo-scratch/seeded-scheduler/`.

- The price of the other way, a branch chosen at a VM's start, under a
  rule copied at 02:31:14 before its build (`part1/rules/`): 43 of the
  functions `just arc-check` names change (`waitServicing` 525 to 1263
  instructions, `pollSlow` 407 to 533), `sends` at one worker 1.012, and
  instructions 1.006 on `alloc` and 1.009 on `sends`
  (`part1/ab-runtime/table.md`). Not free; not built.
- The strategy, under a rule copied before any toy ran: first failing
  seeds of the three toy faults sum to 7 for the random walk at 0.5, 60
  at 0.9, 376 for priorities with three change points. Not tuned later.
- The variants, under a rule copied at 02:35:19 before any seeded code
  existed: budget 200 seeds each, the strategy fixed
  (`part5/search-all.txt`).

| variant | protocol | what forces it today | seed | steps | replays | rule's value, 200 seeds |
|---|---|---|--:|--:|--:|---|
| `enterZero` | relocation, `enterVM` | a hook in the window | not found | | | pass |
| `countReleasedAsParked` | stops | up to 400 back-to-back stops | 47 | 1744 | 10/10 | pass |
| `publishBeforeClearing` | Process scheduler | `perturbWindow`, up to 20 000 stops | 1 | 12 462 | 10/10 | pass |
| `internNoSecondLookup` | Symbol interning | a start gate, up to 40 rounds | 1 | 4433 | 10/10 | pass |
| `youngDeletionBarrier` | young rounds | a collector hook | 4 | 424 | 10/10 | pass |
| `hazardRule` | relocation, hazards | a fixed order on one thread | 70 | 33 637 | 10/10 | pass |

- The random programs: 23 configurations, 100 programs, 10 schedules
  each, 23 000 runs, every one agreeing with its model and its verifiers
  (`part6/random-100x10.txt`). The gate runs 20 programs times 10.
- No fault in unbroken code was found, by 1200 variant runs at the
  rule's value or by the random programs.
- Cost: toys 52 000 to 102 000 steps a second; the smallest VM 0.013 s a
  seed; a random program 0.007 to 0.023 s; the heap atomics as points add
  21 to 72 percent of steps (`part4/cost-1.txt`). The gate: 220 s from an
  empty scratch path, 57 s in the tier.
- `unsafe`, clean builds: the default build 6379 expressions and 42
  declarations, as before; the seeded build 6490 and 44.

## Gates

`check/gates.log`, 48 lines, every line on dfe7857, every gate `rc=0
leftover=0`, last line `check-tier done core failed=0 7109s` (foundations
on 833fe3f: 6938 s). 21 gates with `check-tier-test` and the new `seeded`
(57 s). tsan-load 2694 s (2559), swift-test-load 392 (369), test-release
177 (203); the others within 9 s. The shards ran 494, 3, 2, 178 and 39
tests in both test gates (492 and the rule test's two), all passed, 0
sanitizer reports. The four fuzzers say "build=ok": kasm 2 039 002 runs,
snapshot 3 253 505, syntax 739 489, protocol 1 804 952. `margins.md`: no
wait THIN or PAST.

The aligned A/B (`check/ab/table.md`): one worker 0.997 to 1.005; eight
workers 0.965 to 1.087 (`storeheavy` 1.087, `ivars` 1.066); instructions
0.999 to 1.009; checksums the same. The two sides are the same code (see
below), so the eight-worker rows are the spread of the runs.

The bar's columns over every row (`check/bar.txt`), beside foundations':
Mac 153 rows, launches failed 0, checksums not ok 0, rows missing frames
6 (6), frames missed 3597 (3595; 3579 the hog rows), fallbacks 0,
unjustified 0, stalls 712 with the longest 22.50 ms (705, 24.60), main
flips 714 (714), longest stop 11.80 ms (12.14). iPhone 153 rows, launches
failed 0, checksums 0, rows missing frames 5 (5), frames missed 3584
(3584), fallbacks 0, stalls 0, main flips 366 (366), longest stop 15.31
ms (15.27), longest wait for a safepoint 5.77 ms (4.82). The iPad is not
in the tier.

## Verified by the main session

From files: the eight commits, each part in one of its own, and the clean
tree; no Kajo process alive; every line of `gates.log`; the test counts
per shard and 0 sanitizer reports; the A/B table; the rule files' times
against the first files they govern; the variants' search; the
determinism files; the `unsafe` counts; the positive control of the
symbol check (1256 in the seeded `kajo`). Read whole: both scheduler
files, the variants', rule and replay tests, the gate script, the changes
to the five gate files and to the ten existing core files, and "As
built".

Run again: `shell-report.py --bar` over both matrices, the same rows as
`bar.txt`.

Compared directly, the default build:
- every one of the 14 174 disassembled function files of the start and of
  the head, on both toolchains (`diff -rq`): no difference, the indexes
  equal;
- the code sections of the tier's own A/B binaries (base 54a702f, head
  dfe7857): the same size, and 8 bytes of 2 509 064 differ. They are four
  `mov w2` immediates in the protocol code (`ClientConnection.release`,
  `ProtocolServer.readLoop`, `Connection.finish`,
  `BonjourAdvertiser.stop`), each 38 less in the head (102 against 64,
  98 against 60, 101 against 63): the length of the source path each
  side was built from.

Run by the main session: `scripts/seeded.sh` once beside twelve busy
loops, all twelve alive at its end, load average 24.6
(`mainsession/seeded-loaded.txt`). It passed in 95 s, and its 80 `seeded`
lines, 28 of them with a hash, are equal to the tier's run line for line
once the timings are removed (`mainsession/tier.norm`, `loaded.norm`).

Not verified: the search, the 23 000 random runs and the runtime option's
A/B were not run again; the replay command was read, not run.

## Decided (the brief's open questions)

Built as recommended; the owner may reverse each.

1. A build of its own, not a branch chosen at a VM's start.
2. The non-relaxed atomics on heap words are points, and every
   compare-exchange.
3. A seeded VM refuses a Delay.
4. The random walk, keep 0.5.
5. `seeded` is a gate of the core tier and the weekly run, not of the
   Swift tier.
6. Does a change to a concurrent protocol now owe a seeded test? Open,
   the owner's. The main session's recommendation: yes for the five
   protocols it reaches. The change adds its broken variant to the gate
   when a seed in 200 finds it, and says so when none does.

## Deviations

- The run's body is thread 0 on a new thread; the test's own thread
  stays outside as the watchdog.
- `countReleasedAsParked` was chosen though its own test skips it under
  the sanitizer as a data race by construction: under one thread at a
  time the stop verifier sees the protocol's fault.
- The two VM edits landed in part 2's commit, not part 3's.
- Part 6 changed the seeded thread CPU clock (1 µs a read) after part 5's
  search; the variants' steps and hashes did not move.
- In the seeded build every heap-word atomic runs sequentially
  consistent.
- The variant scenarios use helper threads as workers, as the existing
  tests do; `hazardRule`'s scenario is two threads where the existing
  test is one thread in a fixed order.
- The existing files' comments were joined into long lines so that each
  file keeps its line count (`Poll.swift`, `External.swift`,
  `HeapAtomics.swift`).

## Limits

One thread at a time gives sequentially consistent interleavings at the
grain of the points. No reordering by the processor and no preemption
between two points can appear; the models stay the instrument for both.
A random walk explores and does not enumerate. No spurious wakeup is
injected. Swift's `Mutex`es stay real. The watchdog is real time. After a
report the run's threads stay parked and its memory is kept. Interpreter
only. Not a sanitizer run.

## Not done, and found

- `just arc-check` asks for four functions it never finds and prints
  nothing: `storeRefused` with 8 arguments (it has 9 now), `copySlots`,
  `attemptToModifyFromStore`, `attemptToModifyFromPrimitive`. The tier's
  `arc-check.txt` has no line for any of them. Decision 61's lesson, in
  the gate itself. A row of `docs/PLAN.md`, small.
- `enterZero` needs points on the VM's own atomics (the epoch words). A
  row of `docs/PLAN.md`, an idea.
- A seeded mutex that outlives its run names a freed scheduler
  (`unowned(unsafe)`); the trap's message reads it. Read, not seen.
- The seeded files call Darwin directly (`pthread`, QoS, the relative
  timed wait). The Linux module does not port them unless its brief says
  so.
- The tier's A/B read identical code at 0.965 to 1.087 at eight workers,
  wider than the start against itself measured alone (0.982 to 1.042).

## Since, 2026-12-03

The points on the VM's own atomics are built: `70-seeded-points.md`. Ten
VM words are scheduling points in the seeded build, and `enterZero` is
still not found in 200 seeds. The reason given above for the miss ("its
window holds no scheduling point") was wrong: the fault is store
buffering, which the relocation model shows under sequentially consistent
memory (no violation without the 0), and a scheduler that runs one thread
at a time gives sequentially consistent memory. With the new points on,
`countReleasedAsParked` is first found at seed 1571, not 47; with them
off this record's seeds, steps and hashes come out exactly. The gate's
found variants are seven.
