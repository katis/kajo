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

## Configurations and results

`fastTwo` (two runners on part 4b's fast way), `mixed` (one fast, one the
mutex way that comes back), `fastCountTwo` (the start's fast way: the word
and the count), `fastOneReturns` (two fast, one comes back). The claim holds
in all four, under store buffers and under sequential consistency (552 to
1711 states each; `~/kajo-scratch/ffi/parallel/step4/model-2.txt`).

Each rule off, by its shortest trace:

| rule off | finds |
|---|---|
| `readersReadWords` (the readers read the count alone: part 4a's readers beside part 4b's runner) | claim 1, under store buffers and under sequential consistency (not an ordering: nobody counts the call) |
| `wordSeqCst` (the word stored with release) | claim 1 under store buffers (the runner's load of the hint passes its store, the producer reads the word before it); nothing under sequential consistency |
| `runnerLoads` (no load after the word) | claim 1 |
| `watcherRechecks` (F2: the watcher sleeps on its first evaluation) | claim 1 |
| `asleepSeqCst` (the store of "asleep" relaxed) | claim 1 |

## Not modelled

The cap (`holders - away < cap` decides who may dequeue: throughput, not a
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

Results (`~/kajo-scratch/ffi/part4e/build/part2/model-3.txt`, the rule as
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
