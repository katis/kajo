# Calling C, part 4b: calls from several workers at once

## Status

Briefed 2026-12-19 by the main session, after part 4a
(`docs/modules/ffi-call-price.md`, decision 124), while the owner was away.
Built by a build agent; nothing is built yet. It may end at its bound
(step 2) with nothing built, and that is a result.

## What it is

Part 4a found that C calls made from several workers at once do not scale.
One worker makes 500 000 calls of `labs` in 62 ms. Eight workers, 500 000
each, take 1.5 to 1.7 s: three times what one worker needs for all four
million. With the lock-free way out and back (part 4a's fast way, off by
default) they take 3.4 to 3.5 s. Every row of parts 1 to 4a was one worker.

This part finds what the callers contend on, removes it, and then decides
the fast way again: with the contention gone the fast way is either the way
parallel calls scale, and becomes the default, or it is taken out of the
tree.

## What is known (each with its file; measured, not explained)

- The rows (`~/kajo-scratch/ffi/price/verify/par8/`, `out/par8-*.txt`; the
  agent's `~/kajo-scratch/ffi/price/step6/run1/par8*.txt`): callers 1, 2,
  4, 8, each 500 000 calls of `labs` on the same binding. The default way:
  62, 226, 615 to 645, 1470 to 1670 ms. The fast way: 52, 121 to 148, 743
  to 758, 3360 to 3560 ms. The same loop with no call: about 50 ms at any
  count.
- A cheat that never goes away at all (part 4a's arm N) reads 3.41 to
  3.42 s at eight callers: the contention is on the call's path outside
  `awayBegin` and `awayEnd`, and the safepoint mutex of the default way
  queues the callers past it.
- The fast way without the run slots' count (`RunSlots.away`, a seq_cst
  read-modify-write of one shared word at each end of a call) reads 3.08
  to 3.14 s: about a tenth.
- The shared counter `vm.count(.foreignCalls)` is not it: a scratch build
  without it reads the same
  (`~/kajo-scratch/ffi/price/verify/out/par-nocount.diff`,
  `par8-off-*-nocount-*.txt`).
- What the call's path does at every call, read in the code and in the
  release object (`Sources/KajoVM/Foreign/ForeignCall.swift`; not timed):
  - `foreignPrimitive` reads `vm.pointee.life.foreign`, a class reference
    held by a class;
  - `foreignCall` reads `fs.config` and copies its engine, a struct of
    three closures (`outlined copy of ForeignEngine?` has three retains);
  - the worker's cache line gives the entry through
    `Unmanaged.takeUnretainedValue()`, a strong reference to an object
    every caller of that binding shares;
  - `e.types.arguments` and `e.types.lengths` are arrays inside that
    object;
  - `fs.switches`, `fs.awayRules`, `fs.afterAway` and `fs.beforeDoor` are
    read through the class;
  - counters: `foreignCalls`, and `foreignDirect` or `foreignCopied` for a
    buffer, each an atomic add on the VM's one counter array;
  - the compiled code has 11 retain and 18 release call sites in
    `foreignPrimitive`, 5 releases in `foreignCall`, and
    `pthread_mutex_lock` sites in `foreignCallMade`'s closures (`hold`,
    `beginUses`: taken only for a buffer or an `ExternalBytes`).
- An entry lives until the VM's end: the table and its retired list hold
  every entry made (`ForeignTable.retired`), so a caller needs no
  reference of its own to keep one alive.
- On the fast way beside frequent stops the watcher looks 6 to 19 times
  more often and counts its spares used up 30 times more often
  (`~/kajo-scratch/ffi/price/verify/out/zero8-*.txt`). Read, not shown: a
  worker that met a stop on its way out or back stands with its word
  "away" or "back" for the stop's length, and the watcher takes it for a
  long call.

## Starting positions (say where one was wrong)

1. The contention is reference counting of shared objects: the foreign
   state, the engine's closures, the entry and its arrays. Not shown.
2. A call's path can run with no retain and no release: the VM's state
   holds what a call needs behind plain pointers that live as long as the
   VM (the foreign state, the engine's three functions and their
   contexts), and the entry is used unretained because its table keeps it.
3. A counter a call bumps is the worker's own (a field of the worker,
   summed when the run line is written), not a word every worker writes.
4. The run slots' count of runners away is the next piece. It is one half
   of a store-then-load pair with the watcher (decision 123's F2), so it
   cannot simply go: on the fast way the worker's own word could be that
   store, and the watcher and `makeReadyLocked` would read the workers'
   words. That is a protocol change with a model step, and it is built
   only if step 2's bound says it is worth it.
5. The default way cannot scale whatever is fixed: every call takes the
   safepoint mutex twice. After the fix the fast way is how parallel
   callers scale, or nothing is.
6. A binding called from eight workers and eight bindings each called
   from one worker tell a shared entry from a shared VM: both rows are
   run.

## Parts, in order

0. **A row a gate can read.** `kajo run`'s line already has what a test
   needs; add a small test that eight callers of one binding all get
   right answers both ways (correctness only, no time bound).
1. **The split.** Rows at 1, 2, 4 and 8 callers (one binding; and eight
   bindings), both ways, seven rounds, the arms interleaved, the start
   against itself first. Then cheating builds, each the start with one
   thing left out or made unshared (the engine's copy; the foreign
   state's reference; the entry's strong reference; the signature's
   arrays; every shared counter; the run slots' count; on the default
   way, the mutex itself, which is part 4a's arm), and one with all of
   them. The table is committed before step 2.
2. **The bound.** The cheat with all of them, on the fast way. The rule
   says whether to go on.
3. **The fix.** No reference count and no shared write on the path of a
   call whose arguments are integers, floats or addresses. A test that
   reads the compiled code (or a gate script, as `just arc-check` does for
   the interpreter) counts the retain and release sites of the call's hot
   functions and fails above the number written in it. The lifetime
   argument for each pointer is written where the pointer is declared,
   and decision 121's forcing tests (a signature freed under a caller, a
   binding replaced under a caller) pass unchanged.
4. **The run slots' count**, only if the rule's clause for it reads yes:
   the model first.
5. **The watcher beside stops on the fast way**: find the cause with a
   counter (which state the watcher read, for how long), then fix or say.
6. **The fast way decided again**, by the rule. If it becomes the
   default: the mutex way stays as the test switch it is. If it does not:
   it is taken out (its code, switches, seeded variants and tests; the
   model's section stays, marked as not built into the product), and the
   default way's row returns to the start's.
7. **The measurement and the tier.**

## Tests (before the code where possible)

- Eight callers of one binding, and of eight bindings, both ways: every
  answer right.
- The hot path's retain and release count, as above; its broken variant
  is the start's code (the count is above the number).
- Decision 121's and 122's lifetime tests unchanged: a binding rebound
  while eight workers call it, a call made through an entry that was
  retired during the call.
- Per-worker counters: the run line's sums equal the calls made, with
  eight callers.
- If step 4 is built: the watcher's sleep and wake pairs each with a
  thread held between its store and its load, as the follow-up of part 3
  has them; its broken variants the old code whole.
- Every part 3, follow-up and part 4a test both ways.
- The main session's programs before the hand-back
  (`~/kajo-scratch/ffi/price/verify/run2.sh`, with a `TAG` of your own:
  `delay sleepers pipe holds-a0 holds-acdb term churn zero8 par8`, at the
  worker counts `~/kajo-scratch/ffi/price/verify/out/progs-1.txt` shows),
  and one program of your own that mixes parallel callers with a rebind,
  a save and a terminate.
- A release build of every new test, and the new suites five times beside
  twelve loops, broken cases included, before the tier.

## The bar

- The rule's verdict, with its tables: every count of callers, both ways.
- No claim of parts 3 and 4a lost.
- `interpret` identical instruction for instruction; the disassembly
  diff's list explained.
- No field added to `VMConfig`, `VMState` or the safepoint state's hot
  part; a worker's new words are its last fields.
- One caller's price is not worse than the start's by more than the
  spread, in either way.
- An idle VM and one with a single long call wake nothing.

## Rules of the house that bind here

A lock on a path queues whatever lies beside it. A price read on one
worker is one worker's. Bound an optimization with a cheating build before
building it. A cheat's cost is not the lever's cost. A hunch is tried in a
scratch build before it is named the cause. What is made before a lock is
made by every loser of it. A value replaced in a table may be in use by a
reader that let the table's lock go. Zero ARC traffic in a hot path is by
design, and is checked on the disassembly. A settings struct the hot path
reads through does not grow. A rule's clause is no tighter than the
measurement's own spread. A broken variant is the old code whole.

## Not in this module

A view of a part of a buffer, errno, calls on the main thread (the part
after this one). Apps calling C. Structures. Anything that makes a call
cheaper by checking its arguments less.

## Deliverables

The split's table; the code or the reasoned stop; the fast way on by
default or taken out, by the rule; "As built" at the end of this file,
what is not met first; ADR 0017's "Built"; the hand-back.

## Open questions (build the recommended option)

1. If the fast way does not win after the fix, is it taken out?
   Recommended: yes; a switch nobody turns on costs the default way 2 ns
   and every reader its attention.
2. Do buffers count? Recommended: the bar is for calls with no buffer; a
   call with a buffer is measured at eight callers and said (its `hold`
   and `beginUses` take locks by design).
3. Is a time bound on parallel calls put into a gate? Recommended: no (a
   wall-clock assertion under load); the compiled code's retain count is
   the gate, and the rows are run by hand.

## As built

Built by a build agent from 2026-12-19, on ad600f3. What is not met is
said first, here, when the part ends; each step says its own as it goes.
The toolchain is swiftly's swift.org 6.4.2, first on PATH.

### Step 0: a row a gate can read

`ForeignCSuites.ForeignParallelTests.eightCallersAtOnceGetEveryAnswerRight`
(`Tests/KajoCompilerTests/ForeignParallelTests.swift`, 54039b0): eight
Processes on eight workers, 5000 calls each, of one binding (`FT i64:`) or
of eight (`FT i8:` to `FT u64echo:`, one each), the mutex way and the fast
way: no wrong answer and the VM's `foreignCalls` rose by 40 000 in each of
the four cases (`~/kajo-scratch/ffi/parallel/step0/test-1.txt`). No time is
asserted. It passes on the start: it states what must stay true.

### Step 1: the split

The rows (`~/kajo-scratch/ffi/parallel/patches/rows.sh`, `rows.py`; the
programs are the main session's `par8` and `par8e`, its copy with eight
bindings of `labs`, one a caller: `~/kajo-scratch/ffi/parallel/progs/`):
release `kajo`, interpreted, n workers, n callers each making 500 000 calls
of `labs`; P is the program's "with calls" less its "loops alone" in the
same launch, in ms. Seven rounds, the arms' order rotated round by round,
both ways (m the mutex way, the default; f the fast way,
`KAJO_AWAY_MUTEX=0`) and every count of callers in each arm's turn; every
round is in the raw files. S and S2 are the start's binary twice. The
machine: 8 performance and 4 efficiency cores; the run line does not say
which core each worker ran on, so no row says it.

Each cheat is the start with one thing left out or made unshared
(`patches/cheat.py`, the diffs `patches/<arm>.diff`, on ad600f3; never
committed): E the engine's copy (the engine kept in a box read through a
pointer, `foreignUnavailable`'s reads of the config precomputed); F the
foreign state's reference (173 reaches it through an `Unmanaged`, used
guaranteed); N the entry's strong reference (a line hit uses the entry
guaranteed); A the signature's arrays (the count, the types and "has
lengths" as plain fields of the entry); K the shared counter
(`foreignCalls`, the one a call with no buffer bumps); W the run slots'
count of runners away; M going away and coming back altogether (part 4a's
arm N); ALL every one of E, F, N, A, K and W; ALLM ALL and M.

One binding (`step1/split-par8.txt`, `split-par8-read.txt`, 14:48 to
15:01, load 2.3 to 7.0), the medians of seven rounds, ms:

| arm | fast 1 | 2 | 4 | 8 | mutex 1 | 2 | 4 | 8 |
|---|---|---|---|---|---|---|---|---|
| S | 7 | 99 | 724 | 3319 | 20 | 182 | 580 | 1571 |
| S2 | 7 | 104 | 670 | 3315 | 20 | 185 | 585 | 1621 |
| E | 1 | 95 | 652 | 3395 | 18 | 175 | 534 | 1410 |
| F | 5 | 98 | 670 | 3344 | 18 | 182 | 602 | 1408 |
| N | 0 | 41 | 273 | 1671 | 13 | 159 | 549 | 1060 |
| A | 0 | 74 | 489 | 2117 | 10 | 165 | 569 | 1199 |
| K | 8 | 102 | 684 | 3418 | 20 | 181 | 530 | 1522 |
| W | 8 | 89 | 547 | 2815 | 20 | 139 | 446 | 1791 |
| M | 0 | 83 | 590 | 3424 | 0 | 85 | 586 | 3410 |
| ALL | -5 | 21 | 37 | 48 | 8 | 130 | 398 | 1239 |
| ALLM | -12 | -13 | -14 | -48 | -12 | -13 | -15 | -48 |

Alone, each cheat leaves the others' shared lines bouncing, so the row
moves little: N halves the fast way at eight callers, A takes a third
(without N an array read retains the shared entry and its array), W a
sixth; E, F, K and M move nothing there. All of them together take the
fast way at eight callers from 3319 to 48 ms: the callers no longer
contend. (A negative P is a call cheaper than the loop's `abs`.)

So the split was run the other way too: ALL with one piece put back
(`step1/leave-one-in-par8.txt`, `-read.txt`, 15:01 to 15:10; XE is ALL
less E, so with the engine's copy back, and so on):

| arm | fast 1 | 2 | 4 | 8 | mutex 1 | 2 | 4 | 8 |
|---|---|---|---|---|---|---|---|---|
| S | 6 | 105 | 711 | 3337 | 20 | 185 | 550 | 1589 |
| S2 | 7 | 112 | 696 | 3400 | 20 | 184 | 550 | 1603 |
| ALL | -6 | 20 | 39 | 47 | 8 | 127 | 409 | 1233 |
| XE (the engine's copy back) | -3 | 28 | 45 | 55 | 10 | 133 | 461 | 1274 |
| XF (the state's reference back) | -3 | 51 | 381 | 1423 | 10 | 129 | 433 | 1292 |
| XN (the entry's reference back) | -2 | 46 | 361 | 1503 | 10 | 132 | 422 | 1342 |
| XA (the arrays back) | -5 | 19 | 35 | 42 | 7 | 128 | 408 | 1216 |
| XK (the shared counter back) | -6 | 23 | 113 | 358 | 6 | 133 | 406 | 1270 |
| XW (the run slots' count back) | -8 | 24 | 143 | 473 | 5 | 133 | 514 | 826 |

What the callers contend on, at eight callers the fast way: the reference
count of the foreign state (1376 ms over ALL), of the entry (1456), the run
slots' count (426) and the shared counter (311). The engine's copy (8 ms:
`KajoForeign.engine`'s closures capture nothing, so their contexts are nil
and a retain of them writes nothing) and the arrays once the entry is used
guaranteed (-5) are not. The mutex way stays at 1216 to 1342 whatever is
left out: the mutex serializes the callers.

Eight bindings, one a caller (`step1/split-par8e.txt`, `-read.txt`, 15:10
to 15:18): at eight callers the fast way S 1984 and S2 1978, F alone 498
(the state is the one object every caller still shares), E 1567, N 1759,
A 1653, K 2199, W 1882, M 1492, ALL 44; the mutex way S 1255, ALL 1225.
Every count of callers is in the read file.

Starting positions read against it: 1 holds in part (reference counts of
the foreign state and the entry; the engine's closures are not, and the
arrays only through the entry); 3 holds (the shared counter costs 311 ms at
eight callers once the rest is gone; the main session's scratch build saw
nothing because the reference counts hid it); 4 (the run slots' count is
the next piece) holds; 5 holds (the mutex way is 1216 to 1342 ms in every
arm); 6: eight bindings tell the shared state (F) from the shared entry.

### Step 2: the bound

ALL, the fast way, eight callers: 48 ms (split) and 47 ms (leave one in)
against the start's 3319 and 3337. The rule's Q2 reads go on: 48 is at
most half of 3319.
