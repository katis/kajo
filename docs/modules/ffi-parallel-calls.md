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
