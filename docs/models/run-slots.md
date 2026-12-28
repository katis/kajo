# Model: the run slots' count of runners away and the watcher's wakes

Calling C, part 4b (`docs/modules/ffi-parallel-calls.md`), 2026-12-19.
`models/Sources/RunSlotsModel/RunSlots.swift`, its tests in
`models/Tests/RunSlotsModelTests/`; run in `just model-check`.

**The word configurations are built into the product again**
(2026-12-20, part 4b's follow-up, `docs/modules/ffi-parallel-calls.md`,
"The follow-up as built"): part 4b's rule had taken the fast way out of the
tree, and with it the runner's word that step 4 used as the store of the
pair; the follow-up restored both as they were at f0433ca, the lock-free
way as the default. A call made the mutex way still adds to the count
(`mutexCount`). The model and its tests are as they were.

## What it is

Part 3's follow-up (F2) made the watcher's wakes store-then-load pairs,
seq_cst on both sides: a runner that goes away in C adds to the run slots'
count (`RunSlots.away`) and then loads the ready hint (`readyAny`) and the
watcher's `watcherAwake`; a producer of work (`makeReadyLocked`) stores the
hint and then loads the count; the watcher, before it sleeps, stores
"asleep" and then evaluates again. Part 4b found the count to be one line
that every caller on the fast way writes twice a call (step 1: 426 ms of the
fast way's 473 at eight callers once the rest was gone). It takes the
count's read-modify-write off the fast way: there the runner's own word
(`WorkerShared.away`, which part 4a's fast way already stores "away"
seq_cst before its flag load) is the store of the pair, and every reader of
the count reads the count (the mutex way still keeps it, under the
safepoint mutex) plus the runners' words.

The model has two runners (each makes one call that goes away and, in some
configurations, comes back), a producer that makes one Process ready under
the scheduler lock, and the watcher, which starts awake (F2's lost wake
starts there: a runner that reads it awake does not wake it). The
scheduler lock is a mutex, a full fence; the words are ModelKit's memory
model (store buffers; seq_cst loads do not pass seq_cst stores).

## Claim

1. **No lost wake.** When nothing can move, if a runner is away in C and
   work is ready, the watcher has seen it (it has looked).
2. **Waited work gets a runner.** At a look that finds work ready and every
   runner away, and is at least the slice's worth of such looks since the
   queue was last empty or the watcher last acted, the watcher acts.
   (Since 2026-12-28; read with part 4e's rule W on.)
3. **No runner early.** When the watcher acts for waited work, a slice's
   worth of looks found this work, the queue not empty between them. **Not
   held by the code, before or after 2026-12-28, by choice**: see the last
   section.

## Configurations and results

`fastTwo` (two runners on part 4b's fast way), `mixed` (one fast, one the
mutex way that comes back), `fastCountTwo` (the start's fast way: the word
and the count), `fastOneReturns` (two fast, one comes back). The claim holds
in all four, under store buffers and under sequential consistency (552 to
1711 states each; `~/kajo-scratch/ffi/parallel/step4/model-2.txt`).

(Since 2026-12-28 a runner's unlock after it wakes the watcher is a step of
its own, and the counts are 574 to 1652: the last section.)

Each rule off, by its shortest trace:

| rule off | finds |
|---|---|
| `readersReadWords` (the readers read the count alone: part 4a's readers beside part 4b's runner) | claim 1, under store buffers and under sequential consistency (not an ordering: nobody counts the call) |
| `wordSeqCst` (the word stored with release) | claim 1 under store buffers (the runner's load of the hint passes its store, the producer reads the word before it); nothing under sequential consistency |
| `runnerLoads` (no load after the word) | claim 1 |
| `watcherRechecks` (F2: the watcher sleeps on its first evaluation) | claim 1 |
| `asleepSeqCst` (the store of "asleep" relaxed) | claim 1 |

## Not modelled

That an act may give no runner: in the model an act takes the work under
the lock; in the code it signals an idle runner or starts a spare and ends
the count, and that runner finds no slot when the looper is back in Kajo
code by then, so the work waits for another slice's worth of counted looks.
Claim 2, and FFI-22 with it, say that the watcher acts, no more. The cap
(`holders - away < cap` decides who may dequeue: throughput, not a
wake); the outside signals' head (`pushExternal`: the same pair as the
hint); the watcher's second look at a call and the spares it starts; the
stop's and the round opener's side of the worker's word (the
young-collection model's fast way). A runner's word "back" counts as away
in the code, as the count did until after the door; the model's return is
the word's store of "inside".

## Calling C, part 4e: calls back to back and the watcher's rule for waited work

`docs/modules/ffi-call-slices.md`, 2026-12-22. A runner that loops over
short C calls is in C at nearly every look of the watcher, but no one call
lasts two looks, and the start's watcher gives a runner only to a call it
saw at two looks. Part 4e's rule (W): the watcher counts the looks, since
work began to wait, at which every runner holding a slot was away
(`runnersAway` against `holders`); a look with no work waiting sets the
count back, a look that finds a runner inside does not count; after a
slice's worth of such looks, at a look that finds every runner away, it
acts as for a call seen twice. (The rule as first built counted looks in a
row; under the sanitizer and load a loop's own Kajo code broke the row too
often, `docs/modules/ffi-call-slices.md`, "As built".) W adds no word, no ordering, no state to
sleep in and no wake: it changes what a look decides. The model gains:

- `calls`: a runner makes this many calls back to back (each comes back,
  then the next goes away), and with `lastStands` the last one stays in C,
  so claim 1 is read beside a call that stands at the end;
- `looks`: the watcher keeps looking after its first look (it took the
  lock for each, as the code does);
- `waitedLooks`: W's rule (0 is the start's watcher): at that many looks
  that found work ready and every runner away (a look with no work ready
  sets the count back), at such a look, a spare takes the work (the hint is
  cleared under the lock);
- the probe `witnessWaitedAct` (not a rule): its witnesses are the states in
  which the watcher acted for waited work while a runner still had a call
  to make.

The configuration `loopingCalls`: one fast runner, three calls back to back,
the last one stands, the producer makes work ready, four looks after the
first, the rule at two looks.

Results until 2026-12-28, with a watcher that took its later looks one after
another and never evaluated or slept between them (the last section has
today's; `~/kajo-scratch/ffi/part4e/build/part2/model-3.txt`, the rule as
built; `model-2.txt` is the first form's, looks in a row: 2476, 1245 and
2366 states, the same witnesses):

| run | states | claim 1 | witnesses |
|---|---|---|---|
| `loopingCalls`, store buffers | 2536 | holds | 637 |
| `loopingCalls`, sequential consistency | 1285 | holds | 268 |
| `loopingCalls` with W's rule off | 2474 | holds | 0 |

So W is not a safety rule: claim 1 holds without it (the watcher is awake
and has looked). What it adds is the act: with the rule off no state of
the model has the watcher give waited work a runner while calls go on
back to back; with it on such states are reached under both memory
models. A model of interleavings cannot show that the act comes soon (a
schedule can put every look between two calls); that a slice's worth of
looks finds a loop of 0.3 ms calls in C at each of them is the rows' to
show, not the model's.

The new configuration with each of part 4b's rules off once: each finds
claim 1 there (`readersReadWords`, `wordSeqCst`, `runnerLoads`,
`watcherRechecks`, `asleepSeqCst`), so `loopingCalls` reaches every older
rule (`model-3.txt`). The first run (`model-1.txt`) found no witness: the
watcher's first look ends holding the scheduler lock (the start's model
stops there), and the later look waited for the lock to be free; it now
takes its later looks from that state too.

## The watcher's count across its sleep (2026-12-28)

`docs/modules/watcher-count-across-sleep.md`, part 1. Runs:
`~/kajo-scratch/watcher-count/model/` (`check.txt`, `just model-check`).

**What was missing.** The code's watcher goes to the top of its loop after
each look: it evaluates, and when no runner is away at that moment it
sleeps, whatever waits. The model went from one look to the next. It now
takes the code's steps: the timed wait, the lock, the evaluation, the sleep
or the lock let go to read the calls, the lock, the look. When W's count
ends is a rule, `countEnds`:

| `countEnds` | the count ends at an act, and |
|---|---|
| `atEverySleep` | at every sleep, and at a look that finds no work: the code from 3784c358 until this module, the broken variant `watcherCountEndsAtSleep` |
| `whenNoWorkIsSeen` (the model's default) | at a sleep with no work waiting, and at a look that finds none: **the code** |
| `atALookOnly` | at a look that finds none |
| `timeSinceSeen` | no count: the time since the watcher first saw the work, read at a look, forgotten where `whenNoWorkIsSeen` ends the count |
| `whenTheQueueWasEmptied` | as `whenNoWorkIsSeen`, and when a dequeue emptied the queue since the last look: a word that every such dequeue writes, which the code does not have |

`workTakenAndMadeAgain` is `loopingCalls` with the work taken once by the
runner between two calls (the queue is empty) and a second work made.

**A step of the old model was wrong**, found by the new configuration: a
runner woke the watcher (a store) and unlocked in one step, so the store
could land after a later holder of the lock had stored "asleep". No mutex
allows that. It read as a lost wake in `workTakenAndMadeAgain` under store
buffers, whatever the rule (`try-2.txt`). The unlock is now a step that
waits for the store. No older answer changed; the counts did.

**Counts of states**, before and after (store buffers / sequential
consistency):

| configuration | before | after |
|---|---|---|
| `fastTwo` | 1049 / 552 | 1031 / 574 |
| `mixed` | 1274 / 793 | 1246 / 819 |
| `fastCountTwo` | 1466 / 817 | 1446 / 843 |
| `fastOneReturns` | 1711 / 793 | 1652 / 819 |
| `loopingCalls` | 2536 / 1285 | 4529 / 2517 |
| `loopingCalls`, W off | 2474 | 5578 |
| `loopingCalls`, `atEverySleep` | none | 5017 / 2807 |
| `workTakenAndMadeAgain` | none | 30411 / 17284 |

**The code until this module breaks claim 2**, under both memory models, so it is
not an ordering. The shortest trace (the rule at two looks): a look finds
the work and the runner away and counts 1; the call comes back; the watcher
evaluates, finds nobody away and sleeps with the work waiting, its count
set to 0; the next call wakes it; the second such look counts 1 again.

**The claims by rule** (`workTakenAndMadeAgain`, the rule at two and at
three looks, both memory models; the same answer in all four):

| `countEnds` | claim 2 | claim 3 |
|---|---|---|
| `atEverySleep` | fails | fails |
| `whenNoWorkIsSeen` | holds | fails |
| `atALookOnly` | holds | fails |
| `timeSinceSeen` | holds | fails |
| `whenTheQueueWasEmptied` | holds | holds |

Claim 1 holds in every row. Claim 3 fails for one reason in the first four:
work is taken and other work made while the watcher does not look, and
under the lock the watcher sees only that work waits. The second work can
then get its runner at its first look. With the count ended at every sleep
the window for that is the half millisecond between two looks; with it kept
it is as long as the sleep, which has no bound. In looks the two are as early
as each other (one look of two, one of three).

**Chosen: `whenNoWorkIsSeen`** (the brief's "Open questions"). Claim 3 stays
in the model as not held, by choice. What bounds the early runner:

- it is early by at most a slice's worth of looks less one: new work gets it
  at its first look that finds every runner away in place of its tenth, at
  the default slice. That is looks, not time: nine more such looks take at
  least 4.5 ms, and longer when the runners are often in Kajo code;
- it never comes for no work: the act asks for work waiting at its own look,
  and a look that finds none ends the count;
- an act ends the count, so each act for waited work costs a slice's worth of looks
  that found work waiting and every runner away; only whose work they found
  differs.

A model of interleavings has no length of time: that the sleeps make the
wait 0.1 to 1.1 s is `docs/modules/slice-helper-plain-sanitizer.md`'s to
show.
