# Calling C, part 4b: calls from several workers at once

## Status

Briefed 2026-12-19 by the main session, after part 4a
(`docs/modules/ffi-call-price.md`, decision 124), while the owner was away.
Built by a build agent ("As built", "The main session's check" and
`docs/decisions/125-calling-c-part-4b.md`): the fix is in the tree, and
part 4a's lock-free way was taken out by the rule; the follow-up ("The
follow-up as built", "The main session's check of the follow-up",
`docs/decisions/126-calling-c-part-4b-follow-up.md`) brought it back as
the default.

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

### Not met, said first

- **The fast way is not the default; by the rule it is taken out of the
  tree** (step 6). Q5's clause d read no: with the contention gone the fast
  way made eight callers as fast as one, but a stop's time to safepoint
  beside eight callers of 0 ns read 6.22 ms over 80 stops against the mutex
  way's 3.26, 1.91 times where 1.5 is the most. Every call goes away and
  comes back through the safepoint mutex, so **parallel callers still do
  not scale**: eight callers of `labs`, 500 000 calls each, take 758 ms
  where the start took 1614 and one caller's half million take less time
  than the loop's `abs` (P(1) -4 ms). In every arm of step 1's split the
  mutex way stayed at 1060 to 1791 ms at eight callers: the mutex
  serializes them.
- **Q3 cannot be read as written**: P is negative at one caller (a call of
  `labs` is cheaper than the loop's `abs`), so by its letter the fast way
  "scales" (P(8) at most twice P(1)) is not met (-14 against -20); read on
  the program's own "with calls" time, 37 ms at one caller and 39 at
  eight, it scaled. Said, not a gate.
- **Two of Q7's rows read worse than the start by more than S**: zero8
  with the verifiers off takes 1242 ms for its 150 rounds against 1181 and
  1150 (its eight callers make twice the calls in that time), and beside
  stops with every verifier on the watcher looks 903 times against 191 and
  184 (step 5's fix: it no longer gives runners in a stop, so it stays
  awake through the stops, looking every 5 ms; it starts no spare there
  where the start started 6 and used them up).
- **`st-closures` at one worker reads 1.024 in the A/B** at equal
  instructions with `interpret` identical, and 1.025 with the head's loop
  moved to the start's place; the start moved to the head's place reads
  1.003. It follows the head's code, cause not established.
- **Step 4 was built and taken out**: the run slots' count by the runners'
  own words (Q4 read yes, the model first) needed the fast way's word and
  went with it.
- The first loaded sanitizer run of the new suites reported 45 data races,
  every one in the tests' own C functions (`kt_echo_*` write one global);
  the tests now call functions that keep no state. The stop test under the
  sanitizer takes 211 to 218 s a case (the watcher looks in a stop about
  once in 1000 stops there) and a tier's sanitizer gate leaves it to the
  weekly run.
- No broken variant makes the rebind test fail (it holds on the start
  too), and the per-worker count's test (step 0's) passes on the start as
  well: both state what must stay true.
- Not done: no device row, no app row (no app calls C).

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

### Step 3: the fix

ece1fa9. What a binding's call (primitive 173) now does, with no reference
count and no shared write on its path when its arguments are integers,
floats or addresses:

- **The foreign state, unretained.** `Worker.foreign` (the worker's last
  field) holds the VM's `ForeignState` as an opaque `Unmanaged` pointer,
  written once in `VM.init` before any worker runs; `foreignPrimitive`
  reaches it with `_withUnsafeGuaranteedRef`. Its lifetime, written where
  it is declared: the state is a `let` of the VM's `VMLife`, which the VM
  holds until `destroy` and which outlives it in any `VMRef`; every
  worker's thread is joined (or, a call left in C, the VM is kept for the
  process's life) before anything is freed, and nothing reads the pointer
  outside a worker's turn.
- **The entry, guaranteed.** A line hit uses the entry its worker's line
  names with `_withUnsafeGuaranteedRef`, not a strong local: the table and
  its retired list keep every entry they published until the VM's end
  (part 2, part 7's rule, unchanged), so the line never names a freed one.
- **The signature as plain fields.** `ForeignEntry.argc`, `kinds` (the
  argument types in the entry's own memory, made in its init and freed by
  its deinit), `hasLengths` and `result`: a call reads no array of the
  entry.
- **The engine's call as a `let`** of the state (`ForeignState.engineCall`,
  with `mayCall` for `foreignUnavailable`'s config reads): no copy of the
  engine's three closures.
- **The count, the worker's own.** `WorkerShared.foreignCalls`, bumped
  relaxed by the worker's own thread on its own line; `VM.counters` adds
  every worker's to `foreignCalls` (`CoreWordRuleTests` has its row).
- **The rare paths out of line**, so that the call's own functions hold
  none of their counting: the primitives 174 to 180
  (`foreignPrimitiveRare`), the table's look-up when the line misses
  (`foreignCallLookingUp`), the declared lengths' check
  (`foreignLengthsRefused`), the uses of an `ExternalBytes`
  (`foreignBeginUses`, `foreignEndUses`) and the held bodies
  (`foreignHold`), each taken only by a call that has the thing.

The retain and release sites, counted by `just arc-check`'s new check 6
(`scripts/check-hot-path-arc.sh`; per family of functions in
`ForeignCall.o`, each with its specializations and closures, failing above
the number written there) in the start and in the head:

| family | the start (ad600f3) | the head | at most |
|---|---|---|---|
| `foreignPrimitive` | 36 | 0 | 0 |
| `foreignCall` | 9 | 0 | 0 |
| `foreignCallMade` | 14 | 0 | 0 |
| `foreignCallLookingUp` (new; the line's fill) | - | 2 | 2 |
| `foreignArgument` (its refusals' messages) | 7 | 7 | 7 |
| `foreignAnswer` (a C string's result) | 3 | 3 | 3 |

The broken variant is the start's code: the check run on it fails on the
three families of the call (`~/kajo-scratch/ffi/parallel/step3/
arc-check-start.txt`; it also names `foreignCallLookingUp` not found, the
start having no such function). The head's runs: `step3/arc-check-2.txt`,
and after step 6 `step6/arc-check-removal-2.txt`, where the look-up's count
became 2 (it was 1 with the fast way in the tree) and its number was
written so.

Tests: `ForeignParallelTests.aBindingCompiledAgainWhileEightWorkersCallItAnswersRight`
(the binding compiled again, a new method each time, while eight workers
call it: 5 to 8 rebinds, 160 000 calls of 160 000 counted, no wrong
answer); step 0's test is the per-worker counters' test (the sums equal
the calls made with eight callers). Decision 121's and 122's lifetime
tests (`aSignatureInUseIsNotFreedByASecondResolution`, the cache tests,
the away tests' held install and redefinition) pass unchanged in
`ForeignCSuites` (`step3/suites-M1-1.txt`, `suites-M0-1.txt`: 75 tests in
20 suites and 11 in 4, both ways while the fast way was in the tree). Not
done: no broken variant makes the rebind test fail; it states what must
stay true, and the start passes it too.

The fix alone (`step4/q4.txt`, `q4-read.txt`, 15:33 to 15:37, the
build H at ece1fa9, medians of seven rounds, ms):

| arm | fast 1 | 2 | 4 | 8 | mutex 1 | 2 | 4 | 8 |
|---|---|---|---|---|---|---|---|---|
| S | 7 | 107 | 693 | 3414 | 20 | 187 | 557 | 1616 |
| S2 | 7 | 105 | 690 | 3408 | 20 | 185 | 583 | 1583 |
| H (the fix) | -10 | 21 | 136 | 486 | -2 | 111 | 463 | 748 |
| HW (the fix, the run slots' count left out) | -12 | 12 | 24 | 26 | 0 | 114 | 412 | 1092 |

### Step 4: the run slots' count

The rule's Q4 read yes: HW at eight callers the fast way, 26 ms, is
faster than H's 486 by 460, more than a quarter of 486. So it was built,
the model first (37d67a4): `models/Sources/RunSlotsModel/`,
`docs/models/run-slots.md`, F2's pairs with the runner's own word as the
store of its pair and readers that add the runners' words to the count.
The claim (no lost wake) holds in four configurations under store buffers
and under sequential consistency (552 to 1711 states); each of five rules
off finds it (readers that read the count alone, under both memory
models; the word stored with release; no load after the word; no second
evaluation of the watcher; "asleep" stored relaxed;
`~/kajo-scratch/ffi/parallel/step4/model-2.txt`). The code (1b539f0): a
fast call stored no count, `runnersAway` added the runners' words, and a
test with its broken variant `awayCountOnly` (work made ready beside a held
fast call ran on a spare in 5 ms; with the readers reading the count alone
it did not run in 3 s). At eight callers the fast way then read -14 ms
(step 6's rows).

**Taken out in step 6 with the fast way** (6aa3361): the store of the pair
was the fast way's word. The mutex way keeps the count under the safepoint
mutex as part 3's follow-up left it. The model stays, its word
configurations marked as not built into the product.

### Step 5: the watcher beside stops

The counters (on the run line: `watcherTwice`, `watcherTwiceInStop`,
`watcherActs`, `watcherLooksInStop`; a fifth, `watcherTwiceBack`, went with
the fast way's word) on zero8 at eight workers
(`~/kajo-scratch/ffi/parallel/step5/zero8-1.txt`, `zero8-2.txt`): with
every verifier on, the fast way's watcher found a call it had seen at its
look before 1223 and 1197 times, every one of them while a stop was
requested (`watcherTwiceInStop` equal to `watcherTwice`), and each time it
gave a runner (`watcherActs` 1223 and 1197); its spares were used up 150
and 149 times; 2489 and 2456 of its 3744 and 3699 looks were taken in a
stop. With the verifiers off, 40 to 51 of its 44 to 60 such looks were in
a stop. The mutex way showed the same, smaller: 16 to 23 of 16 to 23. No
such call read "back": a worker whose call comes back while a stop is
requested waits at its door, with its word "away" (the fast way) or still
listed as away (the mutex way), for the stop's length, and the watcher
takes it for a call in C seen at two looks.

The fix (1b539f0, f0433ca; kept after step 6): a look taken while a stop
is requested counts no call twice and forgets what it saw, and while a
stop is requested the next look comes after 5 ms in place of half a
millisecond (each look takes the safepoint mutex); a call still in C after
the stop is seen at the two looks after it. Test:
`ForeignParallelTests.theWatcherCountsNoCallSeenTwiceInAStop` (three
Processes calling back to back on two workers, the host's stops of 30 ms):
looks in a stop 12 to 51 and none counted twice; its broken variant
`watcherActsInStop` (the code before) counts 8 to 23 and starts 8 spares
(`step5/test-1.txt`, `test-2.txt`, `step6/suites-removal-1.txt`).

### Step 6: the fast way decided again

The rule's Q5, read on f0433ca, the last code with both ways (arms S and
S2 the start twice; F the head, `F:m` its mutex way, the default, `F:f` its
fast way; `~/kajo-scratch/ffi/parallel/step6/run1/`, 15:59 to 16:08, every
round in the raw files):

- **a, yes.** One caller, part 4a's row (`price.txt`, ns a call of `labs`,
  medians of seven): S 115.0, S2 113.0, F:m 72.3, F:f 54.8; 54.8 is at most
  72.3 less 12 (60.3).
- **b, yes.** P at 2, 4 and 8 callers (`rows-read.txt`): F:f -11, -12, -14
  against F:m 113, 440, 725; S against S2 differ by 15 and 39 ms at 2 and 4
  callers, 4 at 8 (3 percent is the floor).
- **c, yes.** zero8, verifiers off (`zero8.txt`): F:f 1146 ms against F:m
  1222 for 150 rounds (S:m 1153, S:f 1383).
- **d, no.** A stop's time to safepoint beside eight callers of 0 ns
  (`ttsp-calls.txt`, 80 stops a launch): F:f 6.22 ms against F:m 3.26 (S:m
  4.01); the bound is 1.5 times 3.26, 4.89. It fails by 1.33 ms, far more
  than S, so Q8 does not apply. (F:f's eight callers made 7.46 million calls
  in the program's length against F:m's 1.74 million; part 4a read the same
  ratio: 75 to 83 µs a stop against 46 to 54.)
- e, f and g were not read for the fast way: d decided Q5. The bar's own
  items (the A/B, the tests, the tier) are read on the final code below.

**The verdict: no; by Q6 the fast way is taken out** (6aa3361). Its code
in `Workers/Safepoint.swift`, `YoungCollection/Rounds.swift`,
`Workers/VMState.swift`, `Workers/VM.swift` and `Foreign/ForeignEngine.swift`
is part 3's again (as at fd924f7, part 4a's start), with part 4b's own
changes (steps 3 and 5) on top. Gone: `awayBegin` and `awayEnd`'s fast
paths, `awayDoor`, `awayAfterFlag`, `awayCallFast`, the worker's word
(`WorkerShared.away`, `callEntry`, `callRecord`, `stopEpoch`, `AwayWord`),
the stopper's and the opener's reads of it (`FastStopRules`), the switches
`awayMutexWay` (and `KAJO_AWAY_MUTEX`), `fastNoLoadAfterAway`,
`fastNoLoadAfterBack`, `fastStopperLoadsFirst`, `fastBackReadAsAway`,
`recordNoSecondLook` and the seam `awaySeam`, the counters
`foreignAwaySlow` and `foreignDoorSlow`, the seeded variants
`fastNoLoadAfterBack`, `fastStopperLoadsFirst` and `fastBackReadAsAway`
(and `publishLineBeforeUnit`'s gate seeds back to 4 to 6, as before part
4a), `ForeignFastWayTests.swift`, and with them step 4 (`runnersAway`,
`awayCountOnly` and its test). The young-collection model's fast way and
the run slots' model's word configurations stay, marked as not built into
the product; `docs/modules/ffi-call-price.md` ends with a dated line that
says so.

### Step 7: the final code's rows

The final code (6aa3361: the mutex way only, with steps 3 and 5) against
the start's binary twice, one way (the start's default, the mutex way;
`~/kajo-scratch/ffi/parallel/step7/run1/`, 16:20 to 16:26, seven rounds,
every round in the raw files; R is the final code):

| row | S | S2 | R |
|---|---|---|---|
| P(1), one binding, ms | 18 | 20 | -4 |
| P(2) | 185 | 182 | 109 |
| P(4) | 565 | 574 | 430 |
| P(8) | 1614 | 1596 | 758 |
| P(8), eight bindings | 1255 | 1229 | 743 |
| a call of `labs`, one caller, interpreted, ns | 114.0 | 112.6 | 70.4 |
| the same under the hot JIT, ns | 108.4 | 109.1 | 69.4 |
| 1 KiB of `crc32` (280 898 calls, copied), ms | 60.5 | 63.0 | 51.0 |
| 1 MiB of `crc32` (381 calls, held where it lies), ms | 40.7 | 42.2 | 40.5 |
| eight callers of 1 KiB of `crc32`, P(8), ms | 921 | 904 | 606 |
| eight callers of 1 MiB of `crc32`, P(8), ms | 35 | 35 | 34 |
| zero8, verifiers off, 150 rounds, ms | 1181 | 1150 | 1242 |
| zero8, every verifier, 150 rounds, ms (three rounds) | 4935 | 4936 | 5001 |
| a stop's time to safepoint beside eight callers, 80 stops, ms | 4.17 | 3.97 | 2.99 |
| a stop's time to safepoint with a call held, 80 stops, µs | 17.0 | 17.5 | 6.2 |
| the watcher's looks beside stops, every verifier (three rounds) | 191 | 184 | 903 |
| its spares used up there | 1 | 1 | 0 |
| its spares started there | 6 | 6 | 0 |

Q6: the default way's one-caller row, 70.4 ns, is at most the start's
114.0 plus S (S and S2 differ by 1.4 ns, so S is 3 percent, 3.4 ns), and
reads 40.9 ns under part 4a's start (111.3 ns). Instructions a call: 1435.8
against 1843.0.

Q3 (the fix, read and said), on f0433ca's fast way (step 6's rows): P(1)
-10 ms and P(8) -14 ms. P is negative (a call of `labs` is cheaper than
the loop's `abs`), and the clause cannot be read as written: by its letter
-14 is not at most twice -10 (-20) nor eight times (-80), so it reads "not
met", said first. Read on the program's own "with calls" time, 37 ms at one
caller and 39 at eight, the fast way scaled. The mutex way, the one the
product keeps, reads P(1) -4 and P(8) 758: neither.

Q7 (said): eight bindings, the hot JIT, 1 KiB and 1 MiB of `crc32` at one
and eight callers and the time to safepoint read better than the start or
inside S. Two rows read worse by more than S, said first: zero8 with the
verifiers off takes 1242 ms for its 150 rounds against 1181 and 1150 (its
eight callers made 3.07 to 3.89 million calls in that time against 1.38 to
1.63 million, so the round Process shares its workers with more C work);
and the watcher looks 903 times beside stops with every verifier on
against 191 and 184 (601 of them in a stop: it no longer gives runners
there, so its spares are not started, 0 against 6, and it stays awake
looking every 5 ms through the stops; the spares the start started there
were used up once or twice a run).

### The A/B and the disassembly

The aligned A/B of the final code (6aa3361) against the start (ad600f3),
with the start against itself first and the two placement controls of the
rule's clause e (`~/kajo-scratch/ffi/parallel/ab-control/`: `control.txt`,
`head.txt`, `head-pad.txt`, `start-pad.txt`; the pads are part 4a's
`pad.py`, 4 lines at the end of `Headless.swift`, `patches/head-pad.diff`
and `start-pad.diff`, never committed):

| | loop (mod 64) | one worker | eight workers | instructions |
|---|---|---|---|---|
| the start against itself | 32, 32 | 0.984 to 1.007 | 0.935 to 1.089 | 0.999 to 1.002 |
| the head | 32, 0 | 0.992 to 1.006, `st-closures` 1.024 | 0.953 to 1.064 | 0.998 to 1.002 |
| the head with its loop at the start's place | 32, 32 | 0.996 to 1.002, `st-closures` 1.025 | (one worker only) | 1.000 |
| the start with its loop at the head's place | 32, 0 | 0.985 to 1.006, `st-closures` 1.003 | (one worker only) | 1.000 |

`st-closures` at one worker reads 1.024 and 1.025 (cycles 1.024, 1.026) at
equal instructions with `interpret` identical, outside the start against
itself in the head and in the padded head; the start moved to the head's
offset reads 1.003. So it follows the head's code and not the loop's offset
in a line; which code, not established (no function the disassembly diff
names is on a closure's path, and the fast way's removal shortened
`Safepoint`'s object, which moves everything linked after it). By the
letter of the rule's clause e this would read no; Q5 had been decided by d.
The eight-worker rows lie inside the control's 0.935 to 1.089.

The disassembly diff of the hot path's objects (`~/kajo-scratch/native-
tier-core/part3/scripts/disasm-diff.sh`, the start against the final code;
`~/kajo-scratch/ffi/parallel/disasm/final/list.txt`, 16:33): 454 functions
compared, 417 the same, 37 differ, 62 unpaired. `interpret` is the same.
Those that differ: `stopWorld` and its 29 specializations, `awayBegin`,
`awayEnd`, `awayCallsNow`, `AwayRules.init` and its two enum tag functions
(part 4a's fast way taken out: the code as at fd924f7), and
`Interpreter.init(image:)` (the worker's new last field). The 62 unpaired
are the fast way's functions and accessors the start has and the head no
longer does (`awayBeginLocked`, `awayEndLocked`, `awayDoor`,
`awayAfterFlag`, `awayCallFast`, `awayFastLocked`, `awayFastCameBack`,
`awayRunner`, `AwayFast`'s and `AwayRules`' new fields' accessors).

### The checks by hand

On the final code commit 6aa3361 (the commits after it change tests and
docs only; files in `~/kajo-scratch/ffi/parallel/`, each with its time):

- `just seeded` (`gates/seeded-1.txt`, 16:31): rc 0, 17 tests in 5 suites,
  the default `kajo` names none of the scheduler. Every variant searched
  again over 200 seeds (`gates/search-all-200.txt`, 16:32): each found
  variant's first seed inside its gate seeds (`publishLineBeforeUnit` 6,
  its seeds back to 4 to 6 with the fast way gone; `hazardRule` 57;
  `nativeRequestReadOutside` 16; `awayNoDoor` 4; the rest 1 or 2); the five
  with no gate row not found, as before.
- `just model-check` (`gates/model-check.txt`, 17:00): rc 0, 130 tests (124
  and the run slots' model's 6).
- `just ios-check` (16:59), `just apps` (17:02) and `just new-check` (17:10)
  (`gates/xcode-checks.log`, `ios-check.txt`, `apps.txt`, `new-check.txt`):
  rc 0 each, 0 warnings on both platforms, `ffi=0 KajoForeign=0` in every
  app.
- The kernel's 285 tests at `--verify-level all` (`gates/ktest-*.txt`,
  17:01): interpreted, under `--jit all` and under `--foreign check`, 285
  passed in each, `foreignFindings=0`.
- `just arc-check` (`step6/arc-check-removal-2.txt`): rc 0, 162 of 162
  names found, check 6 as in step 3's table.
- The main session's programs (`runs/main-programs/progs.txt`,
  `progs-hot.txt`; its `run2.sh` copied as `run3.sh` writing into this
  directory, one way now), interpreted and hot: the Delay of 30 ms took 32
  to 40 ms with every worker asleep in C; sleepers as part 3 read them;
  pipe 3000 of 3000 rounds right at 1 and 8 workers; holds-a0 ends;
  holds-acdb as part 3 read it (the held buffer's `become:` refused); term
  answers false after 2.0 to 2.4 s naming `usleep` and ends at 5.9 s with
  its ensure run; churn at four workers with every verifier 150 rounds,
  wrong 0; zero8 with every verifier 150 rounds, wrong 0; par8 at 1, 2, 4
  and 8 workers wrong 0; idle and one long call at two workers: 0 watcher
  wake-ups and 0 looks. Every verifier failure count 0 (37 lines).
- The agent's own program (`progs/mixpar/`, `runs/mixpar/runs.txt`): eight
  Processes calling `labs` 200 000 times each while a ninth compiles the
  binding again every 5 ms (208 to 243 rebinds a run), collections, a
  Process in `usleep` terminated and a save, at 1, 4 and 8 workers,
  interpreted and hot, verifiers off and all: every sum right, the save
  made and resumed (the resumed image ran to its end right, `save true`),
  1 600 001 calls counted in each, no verifier failure.
- The new suites (`ForeignParallelTests`, `SwitchTableTests`,
  `CoreWordRuleTests`) under ThreadSanitizer beside twelve loops, five
  times (`runs/tsan/summary.txt`, 17:43 to 18:28, the stop test's loop as
  committed in 98debe4, before its sanitizer trait): rc 0 each in 520 to
  550 s, 0 reports, twelve loops of twelve alive; the stop test's wait read
  210 to 218 s of its 600. The first five-run attempt (`runs/tsan-first-
  stopped/`) reported 45 races in the tests' C functions and was stopped;
  the second (`runs/tsan-second-stopped/`, three runs clean) was stopped to
  run the stop test's final loop.
- The new suites in a release build (`gates/new-suites-release.txt`): rc 0;
  and in a debug build with `TestSizeTests` (`gates/new-suites-debug.txt`):
  rc 0.
- The Linux pieces `build kernel-test vm-tests vm-tests-load`
  (`gates/linux.txt`, 18:33 to 19:04): rc 0; 285 of 285 kernel tests at
  `verify=all`, 785 VM tests in each VM piece, 0 sanitizer reports, twelve
  loops of twelve alive in the loaded piece, `kajovm_warnings=39` (39 in
  part 4a too).

### The tier

`just check ad600f3` on ba556bf (the final code commit 6aa3361; the
commits after it change tests and docs only), detached
(`~/kajo-scratch/ffi/parallel/check/gates.log`): `check-tier done core
failed=0 14549s`, every gate rc 0 with no leftover. Against part 4a's
tier (`~/kajo-scratch/ffi/price/check/gates.log`, 14 371 s):

| gate | this part | part 4a |
|---|---|---|
| `swift-test-load` | 969 s | 904 s |
| `tsan-load` | 6303 s | 6184 s |
| `test-release` | 434 s | 358 s |
| `seeded` | 103 s | 56 s |
| `arc-check` | 66 s | 134 s |
| `soak` | 333 s | 357 s |
| `linux` | 1902 s | 1925 s |
| `ab` | 359 s | 358 s |
| `matrix-mac` | 870 s | 871 s |
| `matrix-iphone` | 940 s | 944 s |

`test-release`'s compiler bundle took 173.7 s against 106.0: the stop test
(`theWatcherCountsNoCallSeenTwiceInAStop`) takes 75.6 s there, and about as
much in `swift-test-load`; that is the part's cost in the plain gates (the
sanitizer gate leaves it to the weekly run). `seeded`'s tests took 41 s,
its build 60. Test counts: the VM shard 767 in 44 suites (767), the random
shard 17, the resume shard 2, the compiler shard 323 in 71 suites (328 in
71: `ForeignFastWayTests`' 8 gone, this part's 3 added), the tools phase
43, the Linux gate's VM pieces 785; no sanitizer report; no THIN or PAST
row in the margins table (`foreign.parallel.stops.until` 0.32 of its bound
at most). The four fuzzers built with libFuzzer and ran 2 052 317, 1 617 281,
3 242 210 and 714 748 inputs. The tier's own A/B read `st-closures` 1.021
at one worker again (and 1.067 at eight), the loop at 0 mod 64 against the
start's 32.

## The main session's check

2026-12-19, on bdee452, under `~/kajo-scratch/ffi/parallel/verify/rule.txt`
(written before the agent started; its hash and the rule's as they were).
Files in `~/kajo-scratch/ffi/parallel/verify/`. The record is
`docs/decisions/125-calling-c-part-4b.md`.

What is not met comes first, and the first item is the main session's own:
**the rule's clause d compared with the wrong arm.** It asked that a stop's
time to safepoint beside eight callers, the lock-free way, be at most 1.5
times the mutex way's, and the lock-free way was removed on 1.91. A control
run after (`ttsp.sh`, `out/ttsp.txt`; 80 stops a launch, five interleaved
rounds, ms for the 80):

| arm | time to safepoint |
|---|---|
| f0433ca, eight callers, the mutex way | 2.90 to 3.73 |
| f0433ca, eight callers, the lock-free way | 5.82 to 6.54 |
| f0433ca, eight plain loops, no call | 6.76 to 7.14 |
| the head, eight callers | 2.74 to 3.21 |
| the head, eight plain loops, no call | 6.94 to 7.14 |

Stopping eight busy workers costs about 87 µs a stop whatever they do; the
lock-free way cost 77; the mutex way costs 40 because its callers stand in
a queue at the mutex, where a stop finds them at once. The 1.5 was picked,
and the arm it was measured against was low for the reason the part set
out to remove. Clause Q3 could not be read either (P is negative at one
caller).

What the removed code did, by the main session's own rows (`rows.sh`,
`out/rows.txt`; three interleaved rounds; the time with calls, ms):

| arm | 1 caller | 2 | 4 | 8 |
|---|---|---|---|---|
| part 3's code (fd924f7) | 62 | 221 to 227 | 565 to 604 | 1551 to 1610 |
| the head | 42 to 45 | 154 to 157 | 448 to 475 | 814 to 821 |
| f0433ca, the mutex way | 43 to 47 | 158 to 162 | 463 to 523 | 771 to 835 |
| f0433ca, the lock-free way | 37 | 37 | 36 to 37 | 37 to 39 |

One call, by the main session's program (`out/price-mine.txt`, five
interleaved rounds): part 3's code 90 to 102 ns, the head 49 to 53,
f0433ca the mutex way 51 to 57, the lock-free way 34 to 36.

The rest of the check:

- The code read pointer by pointer: `Worker.foreign` is written for every
  worker slot (`config.workerSlots`, the spares among them) and
  `VM.counters` sums the same slots; the state is a `let` of `VMLife`; an
  entry leaves the table only into the retired list, which `deinit` alone
  empties; `foreignCall`'s guard is `foreignUnavailable` restated, and
  `foreignCallByMethod` keeps the old guard, so the engine's optional call
  is never skipped. `Workers/Safepoint.swift` and
  `YoungCollection/Rounds.swift` have no diff against fd924f7. No fault
  found. Stale: `ForeignTable.retired`'s comment still says a call holds
  its entry as a strong local.
- The disassembly of the hot path's objects, fd924f7 against the head
  (`disasm/list.txt`): 461 functions compared, 460 the same,
  `Interpreter.init(image:)` differs, none unpaired.
- The programs on the head, interpreted and hot (`out/progs-1.txt`): all
  as part 3 and part 4a read them, every verifier failure count 0, idle
  and one long call 0 watcher looks. The new program `rebind8` (the
  binding compiled again, `labs` and `llabs` in turn, and its class
  reshaped, 150 times each, while eight workers call it; every verifier):
  wrong 0 in 710 604 and 691 174 calls, the VM's count the callers' sum
  and the main Process's 300 exactly.
- The lock-free way on f0433ca with every verifier (`out/progs-both.txt`):
  zero8 wrong 0 in 53.3 million calls, rebind8 wrong 0 in 11.2 million;
  rebind8's 150 rounds took 7268 ms against 4494 the mutex way.
- The tier from its files: every gate rc 0, no leftover, no THIN or PAST
  row, the A/B's `st-closures` 1.021 at one worker as the agent says. The
  doc's hunks are appended only; the agent touched neither `AGENTS.md` nor
  `docs/PLAN.md`; no process left; no token in a kept file.
- Read and not measured: with step 5 a spare for a call still in C when a
  stop ends can come up to 5 ms later than before.

Not verified: the agent's sanitizer, release, seeded and Linux runs by
hand; the new tests line by line; the run slots' model; the lock-free way
under the hot JIT (the clone finds no lowering library).

Decided: the lock-free way comes back as the default in a follow-up, said
as a reversal of the rule's verdict (decision 125).

## The follow-up: the lock-free way back, as the default

Briefed 2026-12-19 by the main session, after its check of part 4b
(decision 125), while the owner was away. Built by a build agent; nothing
of it is built yet.

### What it is

Part 4a built a way for a C call to leave the VM and come back with no
mutex; part 4b removed what parallel callers fought over, after which
that way made eight callers as fast as one, and then took it out of the
tree by its rule. The clause that decided compared a stop's time to
safepoint with the mutex way's, which is low because the mutex way's
callers stand in a queue; beside eight plain loops that call nothing a
stop takes longer than it did beside eight lock-free callers ("The main
session's check" above). This follow-up puts the lock-free way back, with
step 4 (the run slots' count kept by each runner's own word), as the
default, and lets a corrected rule decide. The rule
(`~/kajo-scratch/ffi/parallel/followup/rule.txt`) was written before the
agent started and after part 4b's numbers were read; it says so. This is
a reversal of the first rule's verdict by the main session, which the
owner may reverse.

### What is known (each with its file)

- The last code with both ways is f0433ca. There: one call 34 to 36 ns
  the lock-free way against 51 to 57 the mutex way; eight callers' four
  million calls in 37 to 39 ms against 771 to 835; zero8 and rebind8 with
  every verifier wrong 0 in 53.3 and 11.2 million calls
  (`~/kajo-scratch/ffi/parallel/verify/out/`).
- 6aa3361 took it out; 3e2c06e and 98debe4 changed tests after it.
- Beside stops with every verifier the lock-free way's watcher looked
  6269 and 7755 times a run on f0433ca against 857 and 697 on the head
  (zero8, rebind8); idle and one long call 0 looks.
- rebind8's 150 rounds take 1228 to 1294 ms the lock-free way against
  1137 to 1145 with the verifiers off (its callers make thirteen times
  the calls meanwhile), and 7268 against 4494 with every verifier.
- Part 4b's step 5 makes the watcher wait 5 ms between looks while a stop
  is requested; whether a spare for a call still in C when the stop ends
  then comes later is read, not measured.
- `st-closures` at one worker reads 1.021 to 1.025 against ad600f3 on the
  follow-up's start, following the start's code. The follow-up's A/B is
  against its own start.

### Parts, in order

0. **The restore.** The lock-free way and step 4 as at f0433ca, on the
   head: the code, the switches, the seam, the counters, the seeded
   variants (every variant searched again over 200 seeds and its gate
   seeds set from the search), `ForeignFastWayTests`, step 4's test and
   its broken variant, the rows of the table tests. The tests that
   3e2c06e and 98debe4 changed keep their later form, and
   `ForeignParallelTests` run both ways again where they did. The models'
   docs lose their "not built into the product" marks. The default is
   the lock-free way; the mutex way stays a test switch, and
   `KAJO_AWAY_MUTEX=1` in the environment, read once at a VM's start,
   chooses it for a row.
1. **The stale comment** at `ForeignTable.retired` (a call no longer
   holds its entry as a strong local), and part 4a's doc line and ADR
   0017's "Built" brought up to date.
2. **The watcher beside stops, the lock-free way.** Why it looks seven
   to ten times as often there as the mutex way (the counters first);
   fixed if it is a fault, said if it is the price of callers that run.
   And one row for step 5's 5 ms: a Delay that falls due just after a
   stop while every runner is in C, both ways and on the start.
3. **The rule's rows** on the final code, and its verdict. If it reads
   no, nothing of the restore is kept: the tree goes back to the
   follow-up's start but for step 1's comment and step 2's findings, and
   that is the result. There is no third decision.
4. **The measurement and the tier.**

### Tests

Every test of part 3, its follow-up, part 4a (restored) and part 4b
passes in both ways. Each restored broken variant fails its check again
(the run kept). The seeded variants are found inside their gate seeds or
said. The main session's programs in both ways, interpreted and hot,
every verifier where it names it: delay, sleepers, pipe, holds-a0,
holds-acdb, term, churn, idle, onecall, zero8, par8 and rebind8
(`~/kajo-scratch/ffi/parallel/verify/rebind8/`). One program of the
agent's own that it has not written before.

### The bar

The rule's clauses. `interpret` identical instruction for instruction to
the follow-up's start. `just arc-check`'s check 6 with its numbers
unchanged, or a changed number said with its reason. No new field in
`VMConfig`, `VMState` or the hot part of the safepoint state beyond what
f0433ca had.

### Not in this follow-up

A new protocol. A change to how a stop counts its workers beyond
f0433ca's. A view of a part of a buffer, errno, calls on the main thread
(part 4c). A time bound in a gate.

### Deliverables

The commits; "## The follow-up as built" at this file's end, what is not
met first; ADR 0017's "Built"; the hand-back.

### Open questions (build the recommended option)

1. Does `KAJO_AWAY_MUTEX` stay in product code? Recommended: yes, read
   once at a VM's start, as a measurement knob that the doc names.
2. If the rule reads no on one clause by a small margin, is the
   lock-free way kept off by default in the tree, as part 4a left it?
   Recommended: no; the rule says the tree goes back.

## The follow-up as built

Built by a build agent from 2026-12-19, on d3144c5, under the rule
`~/kajo-scratch/ffi/parallel/followup/rule.txt` (written by the main session
before the agent started; never edited). Files in
`~/kajo-scratch/ffi/parallel/followup/`. The toolchain is swiftly's
swift.org 6.4.2, first on PATH (`part0/env.txt`).

### Not met, said first

- **The tier read `failed=2`** (`check/gates.log`): one test in
  `tsan-load` and one in `test-release`, neither this follow-up's test.
  Neither was reproduced in 10 to 30 runs on either commit; each one's
  shape was forced on the start as on the head by an order the test does
  not make, so by the rule's g neither is the follow-up's ("The tier"
  below). The tier was not run again.
- **The mutex way does not scale** (G5, said, not decided): T(8) 800 ms
  against T(1) 44 ms, more than eight times. The lock-free way, the default
  now, scales: T(8) 37 ms against T(1) 37.
- **Two rows of G6 read worse than the mutex way of the same build by more
  than S** (said first, not decided): `rebind8` with the verifiers off,
  1261 ms for its 150 rounds against 1137 (the start 1137 and 1137, S 3
  percent, 34 ms), its eight callers making 11.2 million calls in that time
  against 0.83 million; and with every verifier, 7320 ms against 4562
  (10.9 million calls against 0.76 million). The round Process shares the
  workers with callers that really run; decision 125 read the same.
- **A stop's time to safepoint with one call held** (`ttsp-held`, 2 workers,
  80 stops) reads 15.6 µs the lock-free way and 15.8 µs the mutex way
  against the start's 5.2 µs: about 0.13 µs a stop more, in both ways of the
  head. The stopper reads every worker's word (seq_cst) whichever way the
  calls go; part 4b's step 7 read the reverse (17.0 on its start with the
  lock-free way in the tree, 6.2 without). Said, not decided.
- **The watcher beside stops with every verifier** looks 1203 to 1299
  times in `rebind8` the lock-free way against 684 to 693 the mutex way and
  677 to 719 on the start; in `zero8` 965 to 1003 against 537 to 958 and
  454 to 991. Part 2 below: the price of callers that are in C at every
  look, not a fault; the seven to ten times of the brief was f0433ca's half
  millisecond in a stop, which this tree does not have.
- **Clause e is read with G1's spread.** The A/B's one-worker
  `st-closures` row reads 0.978 in the head and 0.979 in the padded head
  (faster), outside the start against itself without a floor (0.998) and
  inside G1's 3 percent; `sends` reads 1.010 in the head and 1.000 in the
  padded head. Read as written (G1: "a row's spread ... never less than 3
  percent"), e reads yes; read without the floor, only a faster row lies
  outside both.
- `just arc-check`'s check 6 keeps the start's number for
  `foreignCallLookingUp` (2): the restore reads 2 where f0433ca's script
  said 1, so the script is the start's, unchanged.
- Not done: no device row, no app row (no app calls C).

### Part 0: the restore

62c5342. The lock-free way out of the VM for a C call and back (part 4a's
fast way) and step 4 (the run slots' count kept by each runner's own word)
are as they were at f0433ca: the diff of `Sources` from HEAD to f0433ca
applied whole (`patches/restore-sources.diff`), and the tests' and the
table tests' files as they were there (`patches/restore-tests.diff`):
`ForeignFastWayTests`, step 4's test `workMadeReadyBesideAHeldFastCallGetsARunner`
and its broken variant `awayCountOnly`, the seeded variants
`fastNoLoadAfterBack`, `fastStopperLoadsFirst`, `fastBackReadAsAway` and
`fastNoLoadAfterAway`, and the rows of `SwitchTableTests` and
`CoreWordRuleTests`. `models/` has no diff against f0433ca: the models were
never changed by the removal.

What differs from f0433ca in `Sources` and `models` after the restore
(`git diff f0433ca HEAD -- Sources models`, `part0/diff-vs-f0433ca.txt`),
every hunk:

| file | hunk | why |
|---|---|---|
| `Foreign/ForeignEngine.swift` | `fastWayByDefault` is true, and its comment | the brief: the lock-free way is the default; `KAJO_AWAY_MUTEX=1` chooses the mutex way, read when a VM's switches are made |
| `Workers/Spares.swift` | the watcher waits 5 ms between looks while a stop is requested (`stopped ? 5_000_000 : 500_000`), and step 5's comment in its later form | part 4b's step 5 as kept: 6aa3361 added the 5 ms together with the removal, so a restore of f0433ca alone would have lost it |
| `Foreign/ForeignCall.swift` | `ForeignTable.retired`'s comment | part 1 below |

`models/`: none. In `Tests`, `ForeignParallelTests` keeps 3e2c06e's C
functions with no state and 98debe4's stop loop and sanitizer row, and its
eight-callers and rebind tests run both ways again (`mutexWay: [true,
false]`), as at f0433ca; the stop test and step 4's test set the lock-free
way explicitly. `scripts/check-hot-path-arc.sh` is the start's (above).

Each restored test, both ways (`KAJO_AWAY_MUTEX=0` and `=1`, every switches
made): `ForeignCSuites` with the table tests, 67 tests in 15 suites, rc 0
each way (`part0/suites-M0-2.txt`, `suites-M1-2.txt`). The broken variants'
cases are arguments of their tests and pass only when their check fails:
`awayMutexWay` (`theMutexWayIsPart3sCode`), `fastNoLoadAfterAway`,
`fastNoLoadAfterBack`, `fastStopperLoadsFirst`, `fastBackReadAsAway`,
`recordNoSecondLook`, `awaySeam`, `awayCountOnly` (`beside-held
broken=true met=false`) and `watcherActsInStop`; their lines are in the
same files.

The seeded variants, every one searched again over 200 seeds
(`part0/search-all-200.txt`): each found variant's first seed is inside its
gate row, so no row moved (`publishLineBeforeUnit` 14, 5 hits; the restored
`fastNoLoadAfterBack` 3, 75 hits; `fastStopperLoadsFirst` 15, 18 hits;
`fastBackReadAsAway` 9, 9 hits; `awayNoDoor` 4, 87 hits; `hazardRule` 57;
`nativeRequestReadOutside` 16; `stopReleasedAsParked` 2; the rest 1 or 2).
`fastNoLoadAfterAway`, `awayNotScanned`, `enterZero`,
`publishOutsideParticipation` and `jitPublishIntoRetired` are not found, as
before, and have no row.

### Part 1: the stale comment

60bf5a5: `ForeignTable.retired` now says that a call holds no reference
of its own (since part 4b's step 3 the worker's line names the entry
unretained) and that the list keeps the entry. Part 4a's doc line and ADR
0017's "Built" are brought up to date with the verdict below.

### Part 2: the watcher beside stops, the lock-free way

The counters, `zero8` and `rebind8` with every verifier, eight workers,
three launches an arm (`part2/zero8-verify-1-read.txt`,
`rebind8-verify-1-read.txt`; then seven and three in the rule's block):

| row | the start | the head, mutex way | the head, lock-free way |
|---|---|---|---|
| `zero8`, looks | 506 to 965 | 509 to 934 | 946 to 1128 |
| of them in a stop | 204 to 602 | 198 to 600 | 579 to 599 |
| `rebind8`, looks | 678 to 699 | 685 to 694 | 1168 to 1226 |
| of them in a stop | 589 to 590 | 582 to 587 | 601 to 678 |
| calls seen twice, spares started | 0 to 1 | 0 to 3 | 0 to 2 |

The cause, by the counters: the seven to ten times of the brief compared
f0433ca's lock-free watcher (6269 and 7755 looks, 5234 and 6665 of them in a
stop, `verify/out/progs-both.txt`), which looked every half millisecond in a
stop, with the head, which looks every 5 ms there (part 4b's step 5, kept
here). With the 5 ms the looks in a stop are those of the start. What
remains is outside stops: `rebind8` 483 to 612 looks against 98 to 108. The
watcher looks while a runner is away, a slot is free and work waits; with
eight callers on seven runners one caller always waits, and the lock-free
callers are in C at almost every look (they make thirteen times the calls),
where the mutex way's callers mostly stand in the mutex's queue, inside.
No look finds a call twice (`watcherTwice` 0 in every lock-free launch of
`rebind8`), so it gives no runner: the price of callers that run, not a
fault. Not fixed: a watcher that slept while runners were away would make
every such call take the scheduler lock to wake it.

The Delay row (`progs/dstop`, `patches/dstop.sh`, `part3/run1/dstop.txt`,
seven launches an arm, one event a launch): a waiter waits a Delay of 30
ms, as many callers as runners sleep 300 ms in C (every runner away, no
spare started), and the main Process asks for a full collection 22 ms in,
lasting 12 ms, so the Delay falls due inside the stop. The waiter wakes in
one of two ways in every arm: at the stop's end (0.01 to 0.02 ms after it,
no spare started) or on a spare the watcher starts, 2.4 to 7.0 ms after the
stop's end. The start: 0.01 once and 3.7 to 7.0 six times; the head the
lock-free way: 0.01 to 0.02 four times and 2.5 to 6.9 three times; the
mutex way 0.01 three times and 2.4 to 6.7 four times. Most of the late case
is the Delay's own timer (about 4 ms late, decision 68) and the two looks
after the stop; the 5 ms in a stop does not show apart from the start's.

### Part 3: the rule's rows and its verdict

On the final code (60bf5a5; the release `kajo` H, `a2021fc6a656`, against
the start's binary twice, S and S2, `854936815e6b`; `part3/run1/`,
2026-12-20 00:00 to 00:09, load 2.4 to 6.8, seven rounds, the arms rotated
round by round, every round in the raw files; `patches/step3.sh`). The
start's binary has the mutex way only, whatever `KAJO_AWAY_MUTEX` says.

- **a, yes.** One caller, a call of `labs` from a loop, ns (`price.txt`,
  `price-read.txt`; medians of seven): S 71.1, S2 69.8, H the mutex way
  72.8, H the lock-free way 55.4; 55.4 is at most 72.8 less 12 (60.8).
  Instructions a call: 1088.6 against 1517.1.
- **b, yes.** T, the time with calls, ms (`rows.txt`, `rows-read.txt`):

  | callers | S | S2 | H, mutex way | H, lock-free way |
  |---|---|---|---|---|
  | 1 | 43 | 44 | 44 | 37 |
  | 2 | 159 | 156 | 159 | 37 |
  | 4 | 484 | 497 | 477 | 36 |
  | 8 | 785 | 771 | 800 | 37 |

  (S and S2 in their mutex runs; their runs with `KAJO_AWAY_MUTEX=0` read
  43, 153, 471, 786 and 43, 154, 478, 764.) The lock-free way is far below
  the mutex way plus S at 2, 4 and 8.
- **c, yes.** `zero8`, verifiers off, 150 rounds (`zero8.txt`,
  `zero8-read.txt`): S 1215 ms, S2 1237 (S is 3 percent, 36 ms), H the
  mutex way 1203, the lock-free way 1146 (53.5 million calls in that time
  against 3.0 million).
- **d, yes.** A stop's time to safepoint, 80 stops a launch, ms, the sum
  over the launch's stops (`ttsp.txt`, `ttsp-read.txt`): H beside eight
  lock-free callers of 0 ns 6.14 (5.83 to 6.37); H beside eight plain loops
  7.07 and 6.96 (the loop arm twice: 6.83 to 7.20 and 6.66 to 7.33; its
  spread 0.11, so 3 percent, 0.21). The bound read the strictest way, the
  lower loop arm plus the spread, is 7.17. For reading only: H beside
  eight mutex-way callers 3.18, S beside eight callers 3.23, S beside eight
  loops 7.01.
- **e, yes** (read with G1's spread; above). `interpret` is identical
  instruction for instruction to the start's (the disassembly diff below).
  The aligned A/B against the start, seven rounds, five arms rotated
  (`ab-control/ab.txt`, `ab-read.txt`): every one-worker instruction ratio
  is 0.9997 to 1.0005; the one-worker time rows:

  | kernel | start against itself | head | head, its loop at the start's place | start, its loop at the head's place |
  |---|---|---|---|---|
  | alloc | 1.001 | 1.002 | 1.004 | 1.006 |
  | arith | 0.999 | 1.000 | 0.999 | 0.999 |
  | fib | 1.002 | 1.001 | 1.000 | 1.000 |
  | ivars | 1.000 | 0.999 | 1.001 | 1.000 |
  | sends | 1.001 | 1.010 | 1.000 | 1.009 |
  | storeheavy | 0.998 | 1.000 | 0.999 | 0.998 |
  | st-closures | 0.998 | 0.978 | 0.979 | 1.000 |
  | st-ivars | 1.000 | 1.000 | 1.001 | 1.001 |
  | st-sends | 0.995 | 0.998 | 0.997 | 0.996 |

  Both sides' loops lie at 0 mod 64 (the start at 2816 mod 4096, the head
  at 1664); the pads (`patches/head-pad.diff`, 48 lines, and
  `start-pad.diff`, 123 lines, of `pad.py` at the end of `Headless.swift`;
  never committed) put the head's loop at 2816 and the start's at 1664.
  `sends` follows the place (1.010 in the head, 1.000 in the padded head,
  1.009 in the padded start); `st-closures` follows the head's code (0.978
  and 0.979 with the loop at either place, 1.000 for the start moved): the
  2 percent part 4b's removal cost it (1.021 to 1.025) comes back. At eight
  workers the start against itself spans 0.979 to 1.027 and the head 0.988
  to 1.040 (`sends` 1.040, 1.025 padded, 1.035 for the start padded).
- **f, yes.** The models: `just model-check` (below). Every test of part
  3, its follow-up, part 4a and part 4b passes in both ways (part 0). Idle
  and one long call read 0 watcher looks and 0 wakes in both ways,
  interpreted and hot (`runs/progs/progs-1.txt`).
- **g, yes** (the tier read `failed=2`; both failures counted on both
  commits under clauses written first, and each one's shape forced on the
  start as on the head: below).

G5 (said): the lock-free way scales (T(8) 37 ms, T(1) 37); the mutex way
does not (800 against 44). G4 did not apply: no clause failed. G6 (said):

| row | S | S2 | H, mutex way | H, lock-free way |
|---|---|---|---|---|
| a call of `labs` under the hot JIT, ns | 70.3 | 70.6 | 72.4 | 52.0 |
| 1 KiB of `crc32`, 280 898 calls, ms | 52.9 | 51.2 | 52.1 | 46.4 |
| 1 MiB of `crc32`, 381 calls, ms | 42.0 | 40.5 | 41.3 | 40.9 |
| eight bindings, one a caller, T(1), ms | 43 | 43 | 45 | 37 |
| the same, T(8), ms | 822 | 792 | 805 | 37 |
| eight callers of 1 KiB of `crc32`, T(8), ms | 621 | 639 | 660 | 106 |
| eight callers of 1 MiB of `crc32`, T(8), ms | 37 | 37 | 37 | 37 |
| `rebind8`, verifiers off, 150 rounds, ms | 1137 | 1137 | 1137 | 1261 |
| `rebind8`, every verifier (three), ms | 4586 | 4589 | 4562 | 7320 |
| `zero8`, every verifier (three), ms | 5011 | 4950 | 4908 | 4856 |
| time to safepoint with one call held, 80 stops, µs | 5.2 | - | 15.8 | 15.6 |
| the watcher's looks, `zero8` every verifier | 946 | 785 | 888 | 971 |
| the same, `rebind8` every verifier | 685 | 681 | 692 | 1267 |

(`price-hot-read.txt`, `crc-read.txt`, `rows-par8e-read.txt`,
`rows-crc-read.txt`, `rebind8-off-read.txt`, `rebind8-all-read.txt`,
`zero8-all-read.txt`, `ttsp-held-read.txt`; the S columns of the T rows
are the start's mutex runs.) Every row's wrong answers 0. The Delay row is
in part 2.

**The verdict: yes, by a to g.** The lock-free way stays, as the default.

### The disassembly

`~/kajo-scratch/native-tier-core/part3/scripts/disasm-diff.sh`, the start
(d3144c5) against the head (60bf5a5), `disasm/restore/list.txt`: 454
functions compared, 415 the same, 39 differ, 62 unpaired. `interpret` is
the same. Those that differ: `stopWorld` and its 29 specializations,
`awayBegin`, `awayEnd`, `awayCallsNow`, `AwayRules.init` and its two enum
tag functions (the lock-free way, as part 4b's removal listed them the other
way round), and `pollSlow`, `backgroundLoop` and `runMainTurn` (step 4's
`runnersAway`: the budget check's `overCap` and a dequeue's slot read the
runners' words beside the count). The 62 unpaired are the lock-free way's
functions and accessors, which the start lacks. No new field in `VMConfig`
or `VMState`; the safepoint state's `fastRules` and the worker's
`away`, `callEntry`, `callRecord` and `stopEpoch` are f0433ca's, last in
their structs as they were there.

### The checks by hand

On the final code (60bf5a5, its `Sources` the same as 62c5342's but one
comment; files in `~/kajo-scratch/ffi/parallel/followup/`):

- Both ways, `ForeignCSuites` and the table tests (`part0/suites-M0-2.txt`,
  `suites-M1-2.txt`, 23:36 to 23:45): 67 tests in 15 suites, rc 0 each.
- `just seeded` (`gates/seeded-1.txt`, 00:38): rc 0, 17 tests in 5 suites,
  the default `kajo` names none of the scheduler. The search over 200 seeds
  is part 0's.
- `just model-check` (`gates/model-check.txt`, 00:37): rc 0, 130 tests.
- `just arc-check` (`part0/arc-check-2.txt`, 23:57): rc 0, 162 of 162
  names found, check 6 the start's numbers.
- `just ios-check`, `just apps`, `just new-check` (`gates/xcode-checks.log`,
  Xcode 27.3 27C47, 00:44 to 00:54): rc 0 each, 0 warnings and 0 errors on
  both platforms, `ffi=0 KajoForeign=0` in every app.
- The kernel's 285 tests at `--verify-level all` (`gates/ktest-*-M0.txt`
  and `-M1.txt`, 00:40 to 00:44): interpreted, under `--jit all` and under
  `--foreign check`, each the lock-free way and the mutex way: 285 passed
  in all six, `verifies=2162`, `foreignFindings=0`. (`--foreign check`
  with no engine named fell back to the interpreter: the release `kajo` of
  the scratch directory finds no lowering beside it.)
- The Linux pieces `build kernel-test vm-tests vm-tests-load`
  (`gates/linux.txt`, 00:56 to 01:27): rc 0; 285 of 285 kernel tests at
  `verify=all`, 785 VM tests in each VM piece, 0 sanitizer reports, twelve
  loops of twelve alive in the loaded piece, `kajovm_warnings=39`.
- The restored and new suites (`ForeignFastWayTests`,
  `ForeignParallelTests`, `SwitchTableTests`, `CoreWordRuleTests`,
  `SeededRuleTests`) under ThreadSanitizer beside twelve loops, five times
  (`runs/tsan/summary.txt`, 01:29 to 01:46): rc 0 in 197 to 198 s each, 0
  reports, twelve loops of twelve alive; the largest margin 0.003 of its
  bound. The stop test runs under the sanitizer in the weekly run only
  (part 4b's row of `sizedTests`); its broken cases ran in the plain runs.
- The same suites in a release build (`gates/new-suites-release.txt`): rc
  0, the stop test included (72 s).
- The main session's programs, both ways, interpreted and hot
  (`runs/progs/progs-1.txt`; its `run.sh` copied as `patches/run.sh`,
  writing into this directory): the Delay of 30 ms took 32 to 38 ms with
  every worker asleep in C; sleepers as part 3 read them; pipe 3000 of
  3000 at 1 and 8 workers; holds-a0 ends; holds-acdb's `become:` of a held
  buffer refused; term answers false after 2.05 to 2.07 s naming `usleep`;
  churn at four workers with every verifier wrong 0; zero8 and rebind8 with
  every verifier wrong 0 (53.6 million calls the lock-free way in zero8,
  interpreted); par8 at 1, 2, 4 and 8 workers wrong 0; idle and one long
  call 0 watcher wakes and 0 looks. Every verifier failure count 0 (94
  lines).
- The agent's own program, written for this follow-up (`progs/killstorm`,
  `runs/progs/killstorm-1.txt`): eight callers of `labs` (and `usleep: 0`
  every sixteenth call) on every worker; a killer terminates one caller
  every millisecond and forks its replacement; the main Process asks for a
  full collection every 3 ms and compiles the binding again at every
  sixteenth;
  each caller writes only its own slots and counts its end in an `ensure:`
  block. At 1, 4 and 8 workers, both ways, interpreted and hot, verifiers
  off and all (24 launches): every ensure block ran once per caller made
  (26 to 637 callers a launch), wrong 0, no verifier failure. It showed no
  fault; its terminates never met a caller in C (`usleep: 0` is short), so
  it does not reach a termination of a Process in C.

### The tier

`just check d3144c5` on 19b7b04 (the final code commit 60bf5a5; the
commits after it change docs only), started detached
(`~/kajo-scratch/ffi/parallel/followup/check/gates.log`, 01:52 to 05:53):
`check-tier done core failed=2 14458s`, Xcode 27.3 (27C47) at the start
and the end, every gate's leftover 0. The two failed gates, `tsan-load` and
`test-release`, failed on one test each, neither this follow-up's test;
each was counted on both commits under a clause written first
(`thin/clause.txt`, 02:59; `thin/clause-2.txt`, with its addendum of 06:24)
and the tier was not run again.

- **`tsan-load`**: `ForeignAwayFollowupTests.aDelayFiresWhileEveryRunnerIsInC
  (workers: 2, broken: true)`: the broken variant `signalsNotWatched` let
  the Delay's Process run (`met=true sparesStarted=2`, where its other runs
  read `met=false sparesStarted=1`). Counted beside twelve loops under the
  sanitizer (`thin/count.txt`): 0 of 10 on the start, 0 of 10 on the head,
  0 of 10 on the head the mutex way. Forced (`thin/forcing-order.diff`, a
  scratch copy that forks the Delay's Process after the readers, never
  committed; `thin/force.txt`): every broken case reads `met=true
  sparesStarted=2`, 3 of 3 on the start, on the head and on the head the
  mutex way. The shape is a schedule the test does not make: the Delay's
  Process was still ready when the readers took every runner, a spare was
  started for it, and that idle spare took the timer's signal. Not the
  follow-up's.
- **`test-release`**: `SafepointTests.operationsWhileOtherWorkersRun`: ops
  1 where at least 3 are asserted (`stops=1`, `young=7`). Alone in the
  release build (`thin/count2.txt`): 0 of 20 on each commit idle, 0 of 10
  beside twelve loops; the release bundle whole, 0 of 3 on each
  (`thin/bundle.txt`; the start's copy fails 17 tests of the compiler
  bundle for want of its lowering library there, none of them this one);
  the VM bundle alone, the gate's load, 0 of 20 on each
  (`thin/vmbundle.txt`), where the test's own stop count reaches 6 on the
  head and 8 on the start. Forced (`thin/probe-host-delay.diff`, the host's
  first operation 3 s late, never committed; `thin/probe.txt`): ops 0 and
  `young=7` on both commits, 3 of 3. The test races seven Processes of a
  fixed amount of work against the host's operations; when the host's
  thread is late, its Processes end first. Not the follow-up's.

The gate times against part 4b's tier
(`~/kajo-scratch/ffi/parallel/check/gates.log`): `swift-test-load` 866 s
(969), `tsan-load` 6320 (6303), `test-release` 445 (434), `seeded` 57
(103), `soak` 339 (333), `linux` 1919 (1902), `ab` 359 (359), `matrix-mac`
871 (870), `matrix-iphone` 938 (940); the rest within a second or two of
part 4b's. Test counts: the VM shard 767 in 44 suites, the random shard 17,
the resume shard 2, the compiler shard 332 in 72 suites (323: the restored
`ForeignFastWayTests`' 8 and step 4's test), the tools phase 43, the Linux
gate's VM pieces 785. No sanitizer report. No THIN or PAST row in the
margins table (`check/margins.md`; the largest, 0.67, a protocol frames
wait under the sanitizer). The four fuzzers built with libFuzzer and ran
2 060 296 (kasm), 3 201 014 (snapshot), 739 866 (syntax) and
1 925 153 (protocol) inputs. The tier's own A/B
against the start reads `st-closures` 0.978 at one worker and `sends`
1.012 and `alloc` 1.013 there, every instruction ratio 0.998 to 1.002, the
loops at 0 mod 64 on both sides; the matrices' bars show no fallback.

## The main session's check of the follow-up

2026-12-20, on 47d906c, under
`~/kajo-scratch/ffi/parallel/followup/verify/rule.txt` (written before
the agent started; its hash and the rule's as they were). Files in
`~/kajo-scratch/ffi/parallel/followup/verify/`. The record is
`docs/decisions/126-calling-c-part-4b-follow-up.md`.

- **Y1, the hand-back against the brief and the rule.** Every clause a to
  g is read in the agent's files as the hand-back says
  (`part3/run1/*-read.txt`). The tier read `failed=2`; clause g holds by
  its second half. The clause files' times were moved by later edits.
- **Y2, the restore as a diff against f0433ca** (`git diff f0433ca
  47d906c -- Sources scripts`): three hunks in `Sources`
  (`fastWayByDefault` true; the watcher's 5 ms in a stop; the comment at
  `ForeignTable.retired`), the gate script's `foreignCallLookingUp` 2 and
  a row of `sizedTests`. `Workers/Safepoint.swift`, `Rounds.swift`,
  `VMState.swift`, `VM.swift` and `Scheduling.swift` have no diff. Against
  part 4a's code (a4aae04) the protocol files gained step 4 alone: the
  fast way's runner no longer adds to the run slots' count, and every
  reader of the count (`runSlotTake`, `runSlotFree`, `overCap`,
  `watcherState`, `makeReadyLocked`) reads every runner's word too
  (`runnersAway`, seq_cst where the reading is half of a store-then-load
  pair); the mutex way still counts under the mutex. No fault found.
- **Y3, the models.** `just model-check`: 130 tests, rc 0
  (`out/y3-model-check.txt`). The run slots' model in a scratch copy with
  three configurations of the main session's choice (`models-mine/`,
  `out/y3-mine.txt`): `mixed` with readers of the count alone finds the
  lost wake; `fastOneReturns` with the word stored by release finds it;
  `fastCountTwo` with readers of the count alone finds none (the
  control).
- **Y4, the rows** (`rows.sh`, three rounds, four arms rotated; the time
  with calls, ms):

  | callers | the start | the head, mutex way | the head, lock-free way | the head, variable unset |
  |---|---|---|---|---|
  | 1 | 42 | 43 to 44 | 34 to 37 | 35 to 37 |
  | 2 | 154 to 157 | 156 to 165 | 36 to 37 | 37 |
  | 4 | 493 to 511 | 505 to 542 | 37 | 37 |
  | 8 | 797 to 820 | 776 to 794 | 37 to 39 | 37 to 43 |

  Wrong 0 and `foreignCalls` exact in every launch. The price of one call
  (`price.sh`, five rounds): the start 50 to 57 ns, the head the mutex way
  52 to 57, the lock-free way 33 to 36. A stop's time to safepoint
  (`ttsp.sh`, 80 stops, five rounds, ms): the head beside eight lock-free
  callers 6.08 to 6.37, beside eight plain loops 6.49 to 7.30, beside
  eight mutex-way callers 2.86 to 3.81; the start 3.10 to 3.42 beside
  callers and 6.79 to 7.25 beside loops. A helper process of the owner's
  Docker ran at 0.4 of a core beside these.
- **Y5, the programs** (`run.sh`, `out/progs-1.txt`; both ways,
  interpreted and hot, 48 launches): the Delay of 30 ms took 32 to 40 ms;
  sleepers, holds-a0, holds-acdb (`become:` refused while held), term
  (false after 2.02 to 2.07 s naming `usleep`), pipe 3000 of 3000 at 1 and
  8 workers, churn with every verifier wrong 0, idle and onecall 0 watcher
  wakes and 0 looks, zero8 with every verifier wrong 0 (52.2 and 46.5
  million calls the lock-free way, 3.1 and 2.4 the mutex way), rebind8
  with every verifier wrong 0 (its 150 rounds 6667 ms interpreted and 9219
  hot the lock-free way against 4483 and 4119). The new program,
  `cstorm` (`out/cstorm-1.txt`, twelve launches): 74 to 461 kills a launch
  met a Process inside C, every Process ended, each `ensure:` block ran
  once, none went on past its next call, wrong 0, no verifier failure. Its
  first form (`out/cstorm-first/`) counted a `terminate` that answers
  false and read 0.
- **Y6** did not apply (the rule read yes).
- **Y7, the disassembly** (`disasm-diff.sh`): f0433ca against the head,
  509 functions compared, 509 the same (`out/disasm-f0433ca.txt`); the
  start against the head, 454 compared, 415 the same, 39 differ, 62
  unpaired, `interpret` the same (`out/disasm-start.txt`,
  `disasm/start/list.txt`).
- **Y8.** The tier's other gates rc 0, every leftover 0, no THIN or PAST
  row; 19b7b04 to 47d906c changes one doc; the doc's hunk is appended
  only; no process left, no container, git clean, no token in a kept
  file.

Not verified: the agent's sanitizer, release, seeded and Linux runs by
hand; the later form of `ForeignParallelTests` line by line; the padded
A/B; the Delay-after-a-stop row; a device or an app.
