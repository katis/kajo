# 124. Calling C, part 4a: a call's price

2026-12-19. Brief and record: `docs/modules/ffi-call-price.md` ("As built",
"The main session's check"). Built by a build agent on fd924f7 (thirteen
commits to 3ab2906; the final code commit a4aae04, then two test-only
commits and one of docs), verified by the main session while the owner was
away. The rule was written first (`~/kajo-scratch/ffi/price/rule.txt`, its
hash as it was).

## What is not met, first

- **A call is no cheaper by default.** A way out of the VM and back with
  no mutex is built and costs 87.2 to 88.1 ns a call on one worker against
  the start's 109.8 to 111.3. It is off by default, and the default way,
  part 3's code reached through the new code, costs 113.3 ns: 2 ns more
  than before this part.
- **Why it is off, by the rule.** Clause R4d asked for the aligned A/B
  inside the start against itself and read no on two readings (`fib` 1.029
  and 1.015 at one worker against a control of 0.997 to 1.004; rows to
  1.111 at eight against 0.967 to 1.030), at equal instructions with
  `interpret` identical. The agent's placement controls say those rows
  follow where the code lies. The rule had no placement control, though a
  lesson of decision 104 asks for one: the main session's fault.
- **Why it is off, on its merits (found here).** Calls of 0 ns made from
  eight workers at once take twice as long with no mutex: 4 million calls
  in 3.4 to 3.5 s against 1.6 s the mutex way (the agent's rows; the main
  session's own program: 3.36 to 3.47 s against 1.53 to 1.65 s). The cheat
  that never goes away at all reads 3.4 s too, so what is contended is on
  the call's path outside going away, and the mutex had been queueing the
  callers.
- **Calls from several workers at once do not scale, in either way, and
  did not in part 3.** One worker makes 500 000 calls in 62 ms; eight
  workers, 500 000 each, take 1.5 to 1.7 s the default way: three times
  what one worker needs for all 4 million. Two workers: 226 ms; four: 615
  to 645 ms. The same loop with no call takes about 50 ms at any count (44 to 101).
  Every row of parts 1 to 4a was one worker. The cause is not shown. The
  main session's guess, the shared `foreignCalls` counter, is refuted by a
  scratch build without it (1.47 to 1.61 s and 3.39 to 3.56 s). The
  agent's suspect stands unshown: reference counts of objects every worker
  shares (the engine's closures, the binding's entry, the foreign state),
  which the compiled call path retains and releases.
- **Beside frequent stops the fast way is slower too.** The main session's
  new program (eight callers of 0 ns calls while a ninth Process asks for
  150 full collections, compiles and reshapes a class): 1129 ms the mutex
  way, 1379 ms the fast way; with every verifier on 4849 and 5265 ms. The
  watcher looked 1694 times against 286 (4680 against 247 with the
  verifiers) and counted its spares used up 151 times against 5. Read, not
  shown: a worker that met a stop on its way out or back stands with its
  word "away" or "back" for the stop's length, and the watcher takes it
  for a long call.
- A stop's time to safepoint beside eight such callers is 75 to 83 µs the
  fast way against 46 to 54 (the agent's rows, not repeated).
- The default way changed too: a stopper's bit is a seq_cst
  read-modify-write and a stopper reads every worker's word at each
  evaluation; a round's count is added before the workers are read.
- The product reads `KAJO_AWAY_MUTEX` from the environment (`0` is the fast
  way). A test knob in product code.
- Tests that stop short, each said by the agent: a round's stack "never
  scanned by both" is not observable; the proxy scan against a returning
  worker is argued from the mutex, held only at the opener's seam; the
  relaxed-ordering broken variants are the model's only; the readings test
  is weak (the held test shows the broken variant);
  `fastNoLoadAfterAway` is found by no seed of 2000 (its fault is a late
  stop, held by a forcing test); the model's stopper cannot lose a
  wake-up.
- `publishLineBeforeUnit`'s gate seeds moved from 4 to 6 to 14 to 16 (the
  stopper's new seq_cst operations are scheduling points).
- No device row and no app row.

## What was built

- The model first (`docs/models/young-collection.md`, "the fast way";
  `just model-check` 124 tests): a word a worker (inside, away, coming
  back) and the flag word, two store-then-load pairs seq_cst on both
  sides, twelve switches, each of which finds its claim when off or is
  said to hold with its reason.
- The code (`Workers/Safepoint.swift`): `WorkerShared.away`, the call's
  record in two words of the worker's line, `stopEpoch`; `awayBegin` and
  `awayEnd` inlined into the call with one out-of-line call for each slow
  part (`awayAfterFlag`, `awayDoor`), part 3's code whole behind them
  (`awayBeginLocked`, `awayEndLocked`); the stopper counts the workers it
  reads away (`awayFastLocked`) and the stop verifier fails a stop one of
  them came back in; a round's opener acknowledges such a worker by proxy;
  the readers of a call (the watcher, `terminate`, the shutdown, the
  close) read the record with no mutex and look at the word twice.
- Step 0: the random suite with dependencies has a tally key of its own,
  and a test fails on any two suites that share one.
- The price split, by cheating builds: going away and coming back cost
  35.8 ns of a call's 111; the largest piece is the round check (10.2 ns),
  then the way out's mutex pair (6.5 ns). Decision 123's "mostly two takes
  of the mutex" was wrong.
- Three broken variants under seeds in the gate; eight tests in a new
  serialized suite; seven switches with their rows.

## The rule, clause by clause

R1: the start against itself 0.1 to 0.6 ns, used as 1.5. R2 yes: the bound
84.5 ns against 111.2. R3 yes. R4a yes: 88.1 against at most 97.8, and
87.2 against at most 99.3. R4b, R4c yes. R4d no. R4e: the tier. R5, said
first by the agent: the stop rows and the default's own row above; the
hot JIT 85.6 to 85.7 ns against 109.0; 1 KiB of `crc32` 54.3 to 55.8 ms
against 61.0 to 62.7; a buffer held where it lies inside the start's own
spread.

## The tier

`check-tier done core failed=0 14371s` on c7f44fc (part 3's last:
14 070 s). No THIN or PAST margin, no sanitizer report, no leftover, no
fallback in either matrix. 3ab2906, after it, changes one doc.

## The main session's check

- The rule's hash as written; the hand-back against the brief and the
  rule, item by item.
- The code read store by store beside the model: the two pairs, the door,
  the release's order (the epoch, every worker's `stopEpoch`, then the
  bit), the record's two looks with the acquire fence between, every
  reader of the away state, the worker's line still inside its 128 bytes.
  One order differs from part 3 and is safe as read: on the fast way a
  worker's epoch word is quiescent before it may scan its own stack for a
  round it owes; that scan reads the stack through the worker's pinned
  base and the entries of live roots, which is what the proxy reads.
- The model in a scratch copy with eight runs of its own choice: the
  leave's load off under sequential consistency (a deadlock in one
  configuration, nothing in the stop ones: the model cannot show a late
  stop); a relaxed word under sequential consistency finds nothing, so
  that fault is the store buffer's; the word and the bit stored with
  release each break a claim; "back" read as away breaks claims 1 and 9 in
  the configuration the agent did not use; two rules off at once.
- Its programs both ways, interpreted and hot: the Delay of 30 ms 31 to
  40 ms; the hold test ends; sleepers, pipes (3000 of 3000 at 1 and 8
  workers), `become:` refused while C holds, terminate (false after 2 s
  naming `usleep`, ended at 5.9 s), churn with every verifier at 4
  workers: all as in part 3. Idle and one long call: 0 watcher looks.
- The new program above: wrong 0 both ways, 1350 verifier runs, 751 stops.
- Its own disassembly diff: 454 functions compared, 418 the same,
  `interpret` among them, 36 differ (the agent's list).
- The price by its own program, five rounds: the start 92 to 97 ns, the
  default 92 to 96, the fast way 67 to 72.

## Decided by the main session (the owner may reverse each)

1. Recorded as it read. The fast way stays in the tree, off.
2. The next part's step 0 finds what parallel callers contend on (one
   shared write left out at a time, timed from 1, 2, 4 and 8 workers) and
   fixes it. The fast way's default is decided again after that, under a
   rule with a placement control and with parallel rows; a fast way that
   still does not win is taken out, with its 2 ns.
3. The agent's two questions: yes to both.
4. `KAJO_AWAY_MUTEX` in product code stays until that decision.

## For the owner, not blocking

Decision 123's question is answered by measurement: the lock-free way
saves 24 ns a call on one worker and is not worth turning on today,
because it is slower when several workers call C at once. That several
workers calling C at once are slower than one is the finding to fix
first.

## Not verified

The agent's sanitizer, release, seeded and Linux runs by hand (read, not
repeated). The new tests line by line. The time-to-safepoint rows. What
parallel callers contend on. Why the watcher looks more on the fast way.
A device, an app.

## Corrected by decision 125

"The main session's guess, the shared `foreignCalls` counter, is refuted"
is wrong. Left out alone it changed nothing because the reference counts
of the calling-C state and of the entry serialized the callers anyway;
with those gone it costs 311 ms of eight callers' four million calls
(`docs/decisions/125-calling-c-part-4b.md`, step 1's table).
