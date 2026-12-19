# Calling C, part 4a: a call's price

## Status

Briefed 2026-12-19 by the main session, after part 3
(`docs/modules/ffi-leave-vm.md`, decision 123), while the owner was away.
Built by a build agent; nothing is built yet. It may end at its bound
(step 2) with nothing built, and that is a result.

## What it is

Since part 3 a C call leaves the VM and comes back through the safepoint
mutex, twice. A call of `labs` costs 111.4 ns where it cost 83.8 before
part 3; the bar was 86.3. This part gives the common call a way out and
back that takes no mutex: when no stop is requested and no round is owed,
a call stores a word, looks at a word, and goes. Everything part 3
promises stays: a stop does not wait for a call, a young round is
acknowledged for a worker in C with its stack scanned, the worker comes
back through a door, and the watcher gives a long call a runner.

It changes how a stop and a round find out that a worker is away. That is
a protocol, so the model comes first.

## What is known

Each is a reading of the code at c25ecba or a number from decision 123.
Check a fact before leaning on it.

- The call site: `Sources/KajoVM/Foreign/ForeignCall.swift`, `awayBegin`
  before the C function and `awayEnd` after it (lines 998 and 1002).
- `awayBegin` (`Workers/Safepoint.swift:84`), under the safepoint mutex:
  the rounds the worker owes are done by itself (`youngAwayLocked`,
  `YoungCollection/Rounds.swift:369`), its epoch word is made quiescent
  (`epochQuiesce`, a release store), `active` falls by one, `away[i]`,
  `awayCount`, `awaySeq` and the call's record `awayCalls[i]` (entry,
  number, since when, the Process's record) are written, the run slots'
  `away` rises (seq_cst), the condition is broadcast only when a stop is
  requested or wanted. After the unlock it reads `readyAny`, the outside
  signals' head and `watcherAwake` (seq_cst) and wakes the watcher when
  work waits and it sleeps.
- `awayEnd` (`Workers/Safepoint.swift:129`), under the mutex: it waits
  while a stop is requested, counts in `active` again, clears `away[i]`
  and the record, lowers the run slots' `away`. After the unlock: the
  epoch word as `enterVM` stores it (`epochEnter`: 0 seq_cst, the epoch
  loaded seq_cst, E released), `noteEpoch` (the lookup caches and the
  go-on token when a stop ran), and `countdown = 1` when the worker's
  attention word is not 0.
- Who reads what the mutex guards there: `stopWorld` (it waits for
  `active`), the stop verifier ("a worker came back from C while the
  stop's work ran", from `awayCount`), a round's opener and its proxy
  (`away[i]`, then the worker's stack), `awayCallsNow` (the watcher,
  primitive 179, `VM.shutdown`, the close), the save's hold (`inside`,
  which stays set during a call).
- The numbers (decision 123): 111.4 ns against 83.8, 1809 instructions a
  call against 1450; a build that makes the call with neither function,
  76 ns; the start's blocking region cost about 11 ns. The main session's
  program reads 63 to 76 ns on the start of part 3 and 90 to 97 on the
  head (`~/kajo-scratch/ffi/leave-vm/verify/out/price-second.txt`).
- The model of part 3: `models/Sources/YoungCollectionModel/`, the
  configurations `away` and `awayAcrossStops`, where leaving is one mutex
  step (`models/Tests/YoungCollectionModelTests/AwayCallTests.swift`).
- The seeded scheduler runs one thread at a time: it cannot show a fault
  that needs a store buffer (decision 70). The model can.

## Starting positions (say where one was wrong)

1. **A word of the worker says where it is**: inside, away, or coming
   back. A `VMWord`, so that the seeded build has points on it.
2. **Leaving, the fast way.** Only when the worker's attention word is 0.
   The epoch word quiescent; the call's record written into the worker's
   own fields; the word stored "away" (seq_cst); the attention word and
   the stop's request loaded (seq_cst). Both still 0: go, with no mutex.
   Else the slow way, which is today's `awayBegin` under the mutex.
3. **A stopper and a round's opener** already store what makes a worker
   look (the request, the attention word) before they count. After that
   store they read the worker's word (seq_cst). Away: the worker is not
   counted, and a round acknowledges for it with its stack scanned.
   Coming back: wait until it is inside or stands at the door.
4. **Coming back, the fast way.** The word stored "coming back"
   (seq_cst); the attention word and the stop's request loaded (seq_cst).
   Both 0: epoch 0, E, E as today, the word stored "inside", go. Else the
   door under the mutex as today, where the worker counts as stopped
   until the stop is released and no proxy scans its stack.
5. **`active` may no longer be the whole count.** Either the stopper
   counts the away workers by their words, or `active` stays and the fast
   way never touches it while the stopper subtracts the away ones it
   read. The model decides.
6. **The call's record is read without the mutex** by the watcher,
   primitive 179, `VM.shutdown` and the close: the reader reads the word,
   the record, and the word again (the number of the call in the word
   tells one call from the next).
7. **The run slots' `away` count and the watcher's wake stay** as part 3's
   follow-up left them.
8. **`noteEpoch` at the door stays**, and so does the stop verifier's
   check, read from the words.

## Parts, in order

0. **Step 0, one leftover.** `HelperTally.key`
   (`Tests/KajoVMTests/Workers/RandomPrograms.swift`) names apart every
   suite that calls the helper. Decision 123: the Linux gate read a tally
   of 0 for the bound-late suite with dependencies, read by the agent as
   the replacing suite taking its count under one key. Check that reading
   first; then the key, and `TallyRuleTests`' row for it made true by a
   test that fails on the shared key. Nothing else.
1. **The price split.** One table: what each piece of `awayBegin` and
   `awayEnd` costs (each mutex pair, each seq_cst store, the record, the
   round check), by cheating builds that leave one piece out. Seven
   interleaved rounds, the start against itself first.
2. **The bound.** A cheating build that does only the fast way's stores
   and loads (positions 2 and 4) and no slow way. The rule
   (`~/kajo-scratch/ffi/price/rule.txt`, written before the agent
   started) reads it. If the rule says stop, the part ends here: the
   table, the bound, "As built", the hand-back. Nothing of the protocol
   is committed.
3. **The model.** The young-collection model's away configurations get
   the fast way: the three states of the word, the two store-then-load
   pairs, the stopper's and the opener's read, the door. Every claim of
   part 3 holds under the store-buffer model and under sequential
   consistency. Each new rule off finds its claim, by its shortest trace:
   the load after the store left out on the worker's side, and on the
   stopper's side; "coming back" read as "away"; a relaxed store in
   either pair; the record read with no second look at the word. The
   relocation model's door is run again. Committed with its results in
   `docs/models/young-collection.md` before step 4.
4. **The code**, by the model. The slow way is today's code and stays
   reachable by a switch for the tests and the A/B.
5. **The seeded scenarios**: the word is a point; a broken variant for
   each store-then-load pair that a schedule of one thread at a time can
   show, searched over 2000 seeds, and said plainly where it cannot be
   shown that way.
6. **The measurement** under the rule, and the tier.

## Tests (before the code where possible)

- Each part 3 test and each follow-up test passes unchanged in both ways
  (the fast way on, and the switch back to the mutex).
- A stop requested while a worker is between its store and its load, on
  the way out and on the way back: held there by a seam, on each side of
  each pair; the stop neither waits for the call nor runs beside the
  worker.
- A round opened in the same four places: the stack is scanned once, by
  the proxy or by the worker, never by both at once and never by neither.
- A worker that comes back while a proxy scans its stack waits at the
  door.
- The record read by the watcher and by `terminate` while calls of 0 ns
  follow each other on that worker: every reading is of one call, whole.
- The broken variants of step 3, each as a switch with its row in
  `SwitchTableTests`, each failing a named check; one that traps runs by
  hand with its message kept.
- The random programs that call C, every configuration, both ways.
- The main session's programs, run by the agent before the hand-back:
  `~/kajo-scratch/ffi/leave-vm/verify/run.sh delay sleepers pipe holds-a0
  churn holds-acdb term`, with `TAG=-price` and the workers the notes
  there give. Its images and build logs are written without the tag; say
  so, and keep the first files apart before you run it.
- A release build of every new test, and the new suites five times beside
  twelve loops, broken cases included, before the tier.

## The bar

- The rule's verdict, whatever it is, with its table.
- No claim of part 3 lost: the model's, and the tests'.
- `interpret` identical instruction for instruction; the disassembly
  diff's list explained function by function.
- No field added to `VMConfig`, `VMState` or the safepoint state's hot
  part; a worker's new word is its last field or in `WorkerShared`.
- An idle VM and one with a single long call wake nothing, as now.
- The aligned A/B inside the start against itself.
- A call from compiled code is measured too (the hot JIT), and a call
  that holds a buffer where it lies.

## Rules of the house that bind here

A post-store check needs seq_cst on the store and on the load, each on its
own. A lock-free push is not a lock-free wakeup. A model with switches is
believed only when each switch off finds its violation. A stop is
measured from its request. A worker released from one stop is not counted
as parked for the next. Bound an optimization with a cheating build
before building it. A cheat's cost is not the lever's cost. A rule's
clause is no tighter than the measurement's own spread. A broken variant
is the old code whole. A new state of a worker is read against every wake
of the condition workers wait on.

## Not in this module

A view of a part of a buffer, errno, calls on the main thread (part 4b).
Apps calling C. Structures. Anything that makes a call cheaper by doing
less checking of its arguments.

## Deliverables

The code or the reasoned stop; the model and its doc; the table of the
split; the rule's table and verdict; "As built" at the end of this file,
what is not met first; ADR 0017's "Built"; the hand-back.

## Open questions (build the recommended option)

1. Is 28 ns a call worth a change to how a stop counts its workers? Asked
   of the owner in decision 123. Recommended, and built unless the owner
   says otherwise: try it, the model first, and stop at the bound or at
   the model if either says no.
2. Does the mutex way stay in the product as a switch? Recommended: yes,
   as a test switch only, no option of `kajo`.
3. Should a call that is known to be short (a binding marked so by its
   author) skip going away altogether, as the start's blocking region
   did? Recommended: not in this part; it brings back "a stop waits for
   a call" for whoever marks wrongly.

## As built

Built by a build agent from 2026-12-19, on fd924f7 (step 0's commit
ccf9d81 changes tests only, so every arm below is the start's code).
What is not met is said first in each step and gathered at the end.

### Step 0: the helper's tally

Decision 123's reading holds: `randomProgramsAgreeWithTheirModelWithDependencies`
sets `lateBinding`, `replacing` and `dependencies`, and `HelperTally.key`
read none of `dependencies`, so it and the replacing suite both took
`<config>-late-replacing`. The key now ends `-dependencies` for that suite.
`TallyRuleTests.everySuiteThatCallsTheHelperHasAKeyOfItsOwn` names the 13
suites that reach `nativeRandomPrograms` (12 call sites; `inlineRandom` is
two suites) with their flags and fails on a shared key: on the old key it
failed with "dependencies and replacing share oneWorker-late-replacing"
(`~/kajo-scratch/ffi/price/step0/old-key.txt`), on the new one 13 keys of
13 (`new-key.txt`). Both suites under `preemptEveryPoll` then read their
own counts (`suites.txt`: dependencies 2096 primitive calls, replacing
4469). `TallyRuleTests`' row for `randomHelper` says so.

### Step 1: the price split

Release `kajo`, interpreted, one worker, the loop alone taken away (a call
is `(call - base) / 1e7`), seven rounds with the arms' order rotated round
by round, every round printed (`~/kajo-scratch/ffi/price/patches/run.sh`,
`read.py`). Each arm is the start with one piece left out
(`patches/split.py`, the diffs `patches/<arm>.diff`, never committed); the
pieces are not additive, each is read against the start in the same run.

The start against itself first (`step1/control.txt`): 111.5 and 111.3 ns,
so S = 0.2 ns, used as 1.5 (the rule's floor).

The split (`step1/split.txt`, 06:21 to 06:23, load 2.3):

| arm | what is left out | ns a call (median of 7) | rounds | instructions a call |
|---|---|---|---|---|
| S | nothing (the start) | 111.0 | 110.8 112.6 115.9 112.2 109.7 111.0 110.6 | 1818.2 |
| N | `awayBegin` and `awayEnd` both | 75.2 | 75.2 74.8 74.9 75.9 75.6 74.8 75.6 | 1281.7 |
| M1 | `awayBegin`'s mutex pair | 104.5 | 108.7 106.0 103.5 103.8 103.4 107.2 104.5 | 1745.8 |
| M2 | `awayEnd`'s mutex pair | 110.3 | 111.8 112.3 105.5 117.1 106.8 110.3 107.2 | 1742.1 |
| R | the round check (`youngAwayLocked`) | 100.8 | 101.3 100.1 104.8 99.9 102.2 100.8 100.1 | 1653.2 |
| C | the call's record (`ticks()`, `AwayCall`, `awaySeq`, its clear) | 107.1 | 108.0 108.5 105.3 107.1 105.2 106.7 117.9 | 1780.1 |
| W | the run slots' count and the watcher's loads | 110.6 | 111.3 110.0 108.4 111.5 111.7 107.2 110.6 | 1779.3 |
| E | the epoch word (quiescent; 0, E, E) | 109.6 | 112.6 107.5 117.5 109.6 112.3 108.9 107.7 | 1772.2 |
| F | `noteEpoch` and the attention load at the door | 111.1 | 117.3 111.1 111.7 110.4 110.1 111.7 110.2 | 1801.3 |

Going away and coming back cost 35.8 ns and 536 instructions (S against
N). The largest single piece is the round check, 10.2 ns and 165
instructions: `youngAwayLocked` makes and frees two raw arrays and walks the
handshakes even when no round is open. Then `awayBegin`'s mutex pair (6.5
ns), the record (3.9 ns). `awayEnd`'s mutex pair reads 0.7 ns by median with
rounds from 105.5 to 117.1, and W, E and F are each inside or near S. The
decision 123 sentence "mostly two takes of the safepoint mutex" is wrong
for this machine and this commit: the mutexes are about 7 ns of the 36 and
the round check is the largest piece.

### Step 2: the bound

The cheating build B (`patches/bound.py`, `patches/B.diff`, never
committed) does only the fast way: `awayBegin` stores the epoch word
quiescent (release), the call's record into four new words of the worker's
shared line (release), the worker's word "away" with a call number
(seq_cst), loads the flag word (seq_cst), and keeps part 3's run slots'
count and the watcher's loads; `awayEnd` stores "coming back" (seq_cst),
loads the flag word (seq_cst), lowers the run slots' count, stores 0, E, E,
runs `noteEpoch` from the stop epoch read with no mutex, stores "inside"
(release) and reads the attention word. No mutex, no round check, no door:
it is only right while no stop and no round comes, which is the row.

The run (`step2/bound.txt`, 06:23 to 06:24, load 2.1 to 2.3):

| arm | ns a call | rounds | instructions a call |
|---|---|---|---|
| S | 111.2 | 110.0 110.4 111.2 112.4 112.8 111.9 109.8 | 1818.0 |
| S2 (the same binary) | 111.8 | 118.0 114.8 111.4 111.8 112.9 109.2 109.2 | 1817.9 |
| B | 84.5 | 84.8 83.7 85.0 84.6 83.6 84.5 84.3 | 1446.7 |
| N | 75.4 | 75.4 74.7 76.2 75.7 75.7 75.4 74.6 | 1281.9 |

R2 reads go on: B's 84.5 is at most the start's 111.2 less 15 (96.2); the
bound gives back 26.7 of the 35.8 ns. What is left over N, 9.1 ns and 165
instructions, is the two store-then-load pairs, the epoch word's three
stores and one load, the record's four stores and `ticks()`, and the run
slots' two read-modify-writes.

### Step 3: the model

The young-collection model has the fast way (`docs/models/young-collection.md`,
"2026-12-19: calling C, part 4a: the fast way"; `FastAwayTests.swift`).
R3 reads yes: every claim of part 3 holds in the five configurations (part
3's three with the fast way, `awayBesideStops`, `awayRecord`) under store
buffers and under sequential consistency, and each of the ten new rules off
breaks a claim (claim 9, claim 1, claim 10 or a deadlock) in at least one
configuration, by its shortest trace. Two hold in some configurations and
are said with their reasons there: the worker's load after "away" off holds
in the stop configurations, because the model's stopper re-evaluates at
every step and so has no lost wake-up (the code's argument is the broadcast
of the slow way); the opener's two rules and "back" read as away hold where
the call returns at any time. `just model-check`: 124 tests
(`~/kajo-scratch/ffi/price/step3/model-check.txt`). The relocation model's
door (`theAwayCallsReturnNeedsTheZero`) is run again in it and holds; the
fast door keeps 0, E, E.

Where the model says a starting position was wrong:
- Position 3 has the order right and the code had it wrong for the opener:
  part 3's `runRound` read `away[]` and added its count to the flag after
  (a release add). It now adds the count first (seq_cst) and takes it back
  when no participant is counted. The stopper's bit was a relaxed or; it is
  a seq_cst read-modify-write.
- Position 5: `active` stays, the fast way never touches it, and the
  stopper subtracts the workers it read away. A worker at the door while a
  stop is requested stores "away" again under the mutex, so that a stopper
  that read it "back" counts it (the brief's "stands at the door" is that
  store).
- A worker the stopper counts away need not have drained its stores; the
  model's first stopper asked it of every worker and hid the relaxed-W
  variant in the stop configurations.

### Step 4: the code

`Workers/Safepoint.swift`. A worker's word is `WorkerShared.away` (a
`VMWord`, a point of the seeded build): its call's number times four, plus
0 inside, 1 away, 2 back. The record is two more words of the shared line,
`callEntry` and `callRecord`; `stopEpoch` is the safepoint epoch a stop's
release stores for every worker before it clears the bit.

Leaving (`awayBegin`, inlined into the call):
1. the flag (relaxed): not 0, or the test switch `awayMutexWay`: part 3's
   code whole, under the mutex (`awayBeginLocked`), and the word stays
   inside;
2. the epoch word quiescent (release);
3. `callEntry`, `callRecord` (release each);
4. the word := away (seq_cst);
5. the flag (seq_cst): not 0, `awayAfterFlag` (the mutex: the rounds the
   worker owes, with its stack scanned; a broadcast when a stop is
   requested or wanted), the word stays away;
6. the run slots' count (seq_cst read-modify-write) and the watcher's
   loads, as part 3's follow-up left them (`awayRunner`).

Coming back (`awayEnd`, inlined):
1. the word (relaxed): inside means the call went the mutex way: part 3's
   door (`awayEndLocked`);
2. the word := back (seq_cst);
3. the flag (seq_cst): 0, `stopEpoch` (relaxed); not 0, the door
   (`awayDoor`, the mutex: while a stop is requested the word := away
   (seq_cst), a broadcast, the wait; then the word := inside (seq_cst), the
   stop epoch read under the mutex);
4. the run slots' count less one (seq_cst);
5. 0, E, E (`epochEnter`); `noteEpoch` with the epoch of 3;
6. the fast door only: the word := inside (release);
7. the attention word, the countdown, the door's counters.

The stopper (`stopWorld`): the bit (seq_cst read-modify-write), then in its
wait loop each worker's word (seq_cst, `awayFastLocked`); away is not
waited for (`parked + 1 + away >= active`), back is. At the release the
epoch is bumped first, stored into every worker's `stopEpoch`, and then the
bit cleared (a releasing read-modify-write). The stop verifier keeps the
workers it counted away (`AwayFast`: a mask and the sum of their calls'
numbers) and fails a stop at whose release one of them is inside or on
another call.

The opener (`runRound`): the count (seq_cst), then each worker's word: away
is acknowledged by proxy with its stack scanned, back and inside are
counted; none counted, the count is taken back.

The readers of a call (`awayCallsNow`: the watcher, primitive 179,
`VM.shutdown`, the close): part 3's list under the mutex, then for each
worker the word (seq_cst), the record (relaxed), an acquire fence, the word
again; taken when both name the same call and it is not inside (four
tries). A fast call's number is `AwayWord.identity` (the high bit, the
call's number, the worker), so the watcher's set of calls seen keeps one
per call.

Not written in the fast way: the call's "since" (`ticks()`): nothing in the
tree reads it (the mutex way still writes it), and the clock read was a
call of its own (step 4's first form read 95.7 ns, the form without it 88.3;
`step4/quick.txt`, `quick2.txt`).

Two counters on the run line: `foreignAwaySlow` (a fast call whose store
met the flag set) and `foreignDoorSlow` (a fast return that met it).

### Step 5: the seeded scenarios

`SeededVariant` has four more cases in part 3's scenario (forty calls on
worker 1 while the host stops three times). Searched over 2000 seeds each
(`~/kajo-scratch/ffi/price/step5/search-*.txt`):

| variant | hits of 2000 | first seed | gate seeds |
|---|---|---|---|
| `fastNoLoadAfterBack` | 667 | 3 | 3, 4, 5 |
| `fastStopperLoadsFirst` | 168 | 15 | 15, 16, 17 |
| `fastBackReadAsAway` | 80 | 9 | 9, 10, 11 |
| `fastNoLoadAfterAway` | 0 | none | none |
| `awayNoDoor` (part 3's, with the fast way) | 760 | 4 | 4, 5, 6 (unchanged) |

Each found one replays 10 of 10 and passes 200 seeds unbroken.
`fastNoLoadAfterAway` cannot be shown this way in this scenario: its fault
is a stopper asleep that nobody wakes, and the call's return wakes it at
the door, so the stop is late, never wrong; its forcing test holds the
worker before its store. The relaxed-order variants (a relaxed store of the
worker's word, of the bit, of the count; a relaxed record) are not code
switches: their faults need a store buffer, which a schedule of one thread
at a time does not have (decision 70) and no held thread can make; the
model holds them.
