# Model check: handshakes, epochs and entry ownership of young collection without stopping the world

Status: built (2026-11-02). `docs/VERIFICATION.md` layer 6: done before
module 7 (young collection without stopping the world) is written, kept
beside the module and updated when the protocol changes. Any change to the
rounds, the barriers, the remembered-set protocol, the epoch rule or the
deferred entry frees updates `models/` in the same commit, with the table in
"Steps and names" below. Builds on the relocation model
(`docs/models/relocation.md`): same package, same memory model and explorer
(now the shared `ModelKit` target), same conventions.

Run it:

```
cd models && swift test
```

About 10 s to build from clean. The whole package's tests (both models,
43 tests) take 21 to 31 s wall on the M2 Max depending on what else runs,
2.9 GB resident at peak (the relocation model's three-mutator
configuration); the 28 young-collection tests take 5 s in parallel and 20 s
one after another (`swift test --filter YoungCollectionModelTests
--no-parallel`), half of it the two `chain` configurations. Every configuration prints its state count, longest trace
and time; every violation prints its interleaving as a numbered list of
steps.

Module 7 is built (2026-11-03): docs/modules/young-collection.md, "The
model and the code", maps every step below to its production function. No
step changed order, so the model is unchanged; what the production code adds
beyond it (the collector thread as a round and epoch participant, deferred
frees released at stop-the-world pauses, batched acknowledgements) is argued
there under Deviations.

## What the model found

In order of how much module 7 should care. Items marked "reasoning" are
arguments the model cannot show at its abstraction; the rest have a trace
or an exhaustive result.

1. **`primArrayCopy`'s store loses a remembered holder (trace).** The
   primitive stores under a hazard slot with a relaxed store and no
   post-store check, then runs the insertion barrier, whose `remember`
   loads the remembered word with seq_cst. A seq_cst load does not wait for
   an earlier relaxed store (C++, and ARMv8: `str` then `ldar` may
   reorder). So the storer reads the membership bit as set before the
   collector's `fetch_and` clears it, the collector then reads the holder's
   slot before the store is visible, and neither re-arms the holder. This
   collection survives on the storer's stack root; the next collection of
   the nursery frees what only that holder names. SPEC point 2's argument
   ("the storer's `stlr` store, then its seq_cst load") holds only for the
   interpreter's store, which is seq_cst. Test
   `Probes.theArrayCopyStoreLosesARememberedHolder`, 95 steps. Module 7 (or
   module 4, wherever the copy primitive lands) must make those stores
   seq_cst, or put a seq_cst fence between the copy loop's stores and the
   barrier loads, with a test that fails without it.
2. **The snoop (amendment 7b) is not needed by any modelled interleaving
   once the new-half scan (7a) is on (exhaustive in two configurations, and
   reasoning).** With the scan alone both `new half` configurations hold;
   with the snoop alone a barriered store holds but the allocation's own
   initialising store (no barrier, amendment 13) loses the object
   (`Probes.theSnoopAloneMissesAnInitialisingStore`, 47 steps). The
   argument: the scan covers every new-half object allocated before the
   owner's H1 acknowledgement; anything the owner stores after that it
   obtained after its own stack scan, from a heap slot, which SATB covers
   (the slot still holds it at T1, or its overwrite was recorded). The
   experiment's own test shows either rule alone saving its case. Module 7
   should either drop the snoop with a test showing the scan suffices, or
   keep it as a documented second line; it is barrier slow-path work on
   every store while the owner's collection runs.
3. **The wake from a quiescent wait has `enterVM`'s problem without
   `enterVM`'s fix (reasoning).** `waitServicing` quiesces, waits, and on
   wake runs `advanceEpoch` (acquire load of E, release store of the word)
   under the mutex, then unlocks and returns to code that may take a body
   pointer. The model, by the shared convention, treats the unlock as a
   full fence, so it shows no window. An unlock is only a release: a later
   relaxed offset load can be satisfied before the epoch store is visible,
   while the collector's epoch scan still reads quiescent; that is the
   store-buffering shape `enterVM` closes by storing 0 (seq_cst) and
   loading E (seq_cst) first (relocation model, finding 1). Module 7's wake
   path should do what `enterVM` does.
4. **The remembered-word load's order is masked by the post-store check
   (exhaustive, and reasoning).** With `remember`'s load weakened to
   relaxed, the model still holds: the interpreter store's post-store check
   reloads the offset word with seq_cst between the store and the barrier,
   and in this model (as on ARMv8, where `ldar` orders later loads) the
   relaxed load cannot pass it. C++ does not promise that: a relaxed load
   after a seq_cst load of another location is not in the total order. The
   brief's negative fails only with the reload taken out
   (`claim6WithARelaxedRememberedWordLoadAHolderIsLost`); with the reload
   out and both orders seq_cst it holds (`Probes.
   theSeqCstStoreAndLoadAloneKeepTheHolder`), which is SPEC point 2's
   argument on its own. Keep the seq_cst load; do not lean on the reload.
5. **SPEC says `blockingEnd` services rounds opened meanwhile; the code does
   not (reasoning).** Harmless: rounds opened during the region were
   acknowledged by proxy with the stack scanned. The model follows the code.
6. **Stopping after one drain round is unsound, and the model can show it**
   (`chain`, 63 steps): a record a worker makes after acknowledging the
   first drain round is published only in the second. "First round that
   copied nothing" holds. The brief's other alternative, "first round that
   found nothing new", cannot be told apart from "copied nothing" here: a
   record is new to the collection exactly when visiting it copies an
   object, since marking is the copy.
7. Nothing questionable found in H0 (including its clearing of deletion
   records made before it), H1, T1's order, termination, the epoch rule,
   blocking regions keeping their epoch (since 2027-01-01 only one that
   holds a body pointer does), quiescent waiters (amendment 14), or
   amendment 17's ownership rule: with every switch on, every configuration
   holds with no deadlock.

## What is modelled

ADR 0008's protocol as specified in `experiments/concurrent-young/SPEC.md`
("Handshakes", "Part 1: local collection", "Ordering and soundness", "Part
2: offloaded collection", amendments 7, 9, 10, 14, 16 and 17), with the step
order of the experiment's code (`swift/Sources/VMR/Young.swift`,
`Memory.swift`, `VM.swift`, `Interp.swift`). A collection is a concurrent
mark of Y_k whose action on a marked object is the copy: the model has marks
and edges, not bodies, except for the body pointers of claim 4.

The claims, and how the model checks each:

1. **No lost object.** At the entry sweep, an unmarked Y_k object that any
   worker can reach (from registers and global roots, through slot words in
   memory and stores still in a buffer) is a violation. Any use of a free
   entry by a worker is one too.
2. **The barrier-on round is necessary.** With H0 off (the flag is raised at
   the open and H1 is the only round) the explorer must find SPEC point 4's
   interleaving with store buffers disabled. It does, step for step (below).
3. **Termination is sound.** When the collector decides to stop marking,
   every Y_k object a worker can reach must be marked. Checked at the
   decision; a violation ends its path, so negatives for claims 2, 6 and 7
   switch this check off (`terminationCheck`) to run on to the free itself.
4. **No premature reuse.** In configurations with body pointers, a load
   takes a pointer from the object's offset word (old body or copy) in one
   step and reads through it in a later one. When the collector reuses the
   old eden (after the epoch rule), no worker may hold a pointer into an old
   body, and no read may go through one afterwards.
5. **Exactly one owner per entry state.** A deferred entry is
   `deferred(k)`: used, dead, in no young log. The nursery's deferred free
   of an entry that is no longer `deferred(k)` is a violation (the
   old-space collector freed it, and maybe a worker reused it), and so is
   the old-space sweep freeing a snapshot entry that is already free or
   that a worker reused since the snapshot.
6. **Remembered-set re-arm.** Shown end to end: a holder lost from the
   remembered set in one collection makes the next collection of the
   nursery free what only it names (claim 1).
7. **The owner's new eden half.** Shown as claim 1: with neither the
   new-half scan nor the snoop, the collector frees an object only a
   new-half object holds.

Plus **no deadlock**: a state where no thread can move and the run is not
finished is a violation. Livelock is checked by a second search, on the
configurations whose workers loop ("2026-12-31" below); the others have no
cycle.

## The model

| file | contents |
|---|---|
| `Sources/ModelKit/MemoryModel.swift` | the shared memory model (moved from `RelocationModel`), with the extension below |
| `Sources/ModelKit/Explorer.swift` | the shared breadth-first explorer, generic over `ExplorableModel` |
| `Sources/YoungCollectionModel/Configuration.swift` | instructions, the switches, the eleven configurations (nine until the main worker always offloaded) |
| `Sources/YoungCollectionModel/YoungCollection.swift` | claims, memory layout, state, every thread's steps |
| `Tests/YoungCollectionModelTests/YoungCollectionModelTests.swift` | the claims hold; each rule is needed (traces in comments); probes; the memory-model extension |

**Threads.** Two or three workers (participants: they acknowledge rounds,
hold registers, have epoch words); in `local` each worker owns the nursery
of its index and collects it inside its `collect` instruction; in `offload`
worker 0 owns nursery 0 and flips, and a collector thread C (not a
participant) collects. An old-space collector O takes the initial-mark
snapshot and sweeps, or runs a full collection; it is also the stopper.
Every step is one atomic action of one thread or one store-buffer drain.

**Shared memory** (the memory model's words): per object its slot words,
its remembered word (bit n: member of nursery n's set; bit 8 + n: pending,
amendment 9), its header's slot count (1, or 0 once a dead holder's free is
deferred, amendment 10) and its offset word (old body or copy); the
barrier word; `collecting[n]` per nursery; an epoch word per worker; the
global epoch E. Under the mutex, outside the memory model: each nursery's
round number, kind, `need`, acknowledgements, handed roots and buffers,
recorded new-half range, carried, next-carried and deferred lists; each
object's entry state (free, old, young in n, deferred in n), whether it is
in Y and marked; `ycActive` and `stwWanted`.

The model's barrier word is module 7's count (bits 1 and up of the VM's
word, one per open collection here). Module 5's marking bit (bit 0) is not
modelled: marking sets and clears it only in stops, every stop waits until
no collection is open (`waitForCollectionsLocked`) and no collection opens
while a stop is wanted or requested, so a marking write never lands while
a collection is open. Since the collectors review (finding 4) marking
writes bit 0 alone with an atomic or and and, so even a stop that did
overlap could not erase the count; before, it stored the whole word, and
the stress flag `barrierAlwaysOn`'s count was lost at the first cycle. The
stop verifier checks the word at every stop.

**Worker instructions** (a program per worker; a worker holds no body
pointer between instructions; a worker still in the VM at its end leaves):

- `load r := x.s`: one relaxed load of the slot; with body pointers, first
  the offset word (relaxed) and then the slot through the pointer.
- `store x.s := r` (the interpreter, `storeWithBarriers`): barrier word
  (relaxed); if nonzero, the young deletion barrier (old value relaxed,
  `collecting[n]` acquire, push on `del[n]`) and the snoop's condition; the
  snoop's `remember` (before the store, as in `preStoreSlow`); the store
  (seq_cst); the post-store check's reload of the offset word (seq_cst);
  the insertion barrier: if the value is young in another nursery than the
  holder, `remember` = load of the remembered word (seq_cst), and if the
  bit is clear `fetch_or` and push on `rem[n]` if this call set it.
- `arrayCopy x.s := r` (`primArrayCopy`'s per-slot body): the same with a
  relaxed store and no reload.
- `drop r`; `poll`: service every owed round (each one mutex step: H0 clears
  `del[k]`; H1 scans the registers for Y_k, publishes `rem[k]` and
  `del[k]`, and the offload owner records its new-half range; a drain
  round publishes), then advance the epoch word (E acquire, word release).
- `alloc r := o`: into a free entry, young in the worker's nursery (in
  offload, in the new half: not in Y), slot 0 initialised with a plain
  relaxed store and no barrier (amendment 13).
- `flip` (the offloaded owner, worker 0) and `collect` (any other owner):
  wait while `stwWanted` or the
  nursery's collection is active (servicing rounds, quiescent); worker 0,
  the main worker (in `offload` only, where it flips: the main worker
  always offloads, below), waits while `stwWanted` only after it has opened one
  collection since O set it (`mainOpensWhileWanted`, the final mark on the
  devices; cleared at O's stop); under the
  mutex set `collecting[k]`, raise the barrier word, `ycActive += 1`, Y_k :=
  every object young in k. `flip` queues k for C; `collect` runs it.
- `waitDone` (offload): the wait at the start of the owner's next flip.
- `slowPeek r := x.s`: `blockingBegin` (service owed rounds, then
  `blocking` under the mutex; the epoch word is kept), take the body
  pointer, read through it, `blockingEnd`.
- `leaveVM`: one mutex hold: owed rounds, epoch word quiescent, outside,
  registers dropped. `enterVM`: mutex, epoch 0 (seq_cst), E (seq_cst),
  epoch E (release).

Every wait inside the VM services owed rounds, then quiesces its epoch word
under the mutex and blocks (amendment 14); on wake it stores the current E
under the mutex. Servicing a round from a wait also advances the epoch, as
`serviceHandshakes` does.

**Collector** (`ycCollect`, run by the owner in `local`, by C in
`offload`): open H0 and wait; open H1 and wait (runRound: workers outside
the VM or in a blocking region are acknowledged by proxy, a blocking one
with its registers scanned); T1: the new-half range's slots as roots
(offload), the carried holders, then everything handed (roots, remembered
holders, deletion records), then drain the gray stack; then drain rounds,
each followed by the handed work and a drain, until one copies nothing.
`scanHolder`: `fetch_and(~member k)` (seq_cst, a full fence), the header's
slot count, each slot (relaxed) classified, and `keepForNext` (`fetch_or`
pending) if it names Y_k. `classify` copies (marks) an unmarked Y_k object
behind a full fence (the offset CAS and fence of the copy), switching its
offset word (release) when the configuration has body pointers; a copied
object naming a young object of another nursery is remembered for it
(`rememberFor`). Finish under the mutex (`collecting[k]` and the barrier
word down), `foldCarried` per next-carried holder (`fetch_or` member,
`fetch_and ~pending`), the entry sweep (marked survive; an unmarked one
with a nonzero remembered word gets slot count 0 (release), word 0
(seq_cst) and a deferred free; the rest are freed), E `fetch_add`
(seq_cst) giving s, the epoch wait (every epoch word, acquire, until all
exceed s; a participant collector services rounds and advances its own
word meanwhile), reuse of the old eden, the deferred frees (`exchange(0)`:
nonzero keeps the entry for the next collection, zero frees it), done
under the mutex. A participant collector services other collections'
rounds in its round wait and its epoch wait.

**Old-space collector O** (claim 5): sets `stwWanted` (no collection
opens), then stops the world in one step once `ycActive == 0` and every
worker is at a safepoint with its buffer drained. The snapshot is every old
entry, and with amendment 17 off also every deferred entry; the snapshot
entries reachable at the pause are marked (the marker's result, not its
work). The lazy sweep frees each unmarked snapshot entry, one per step. A
full collection frees, in its pause, every unreachable old entry (and with
amendment 17 off, every deferred one).

### Steps and names

The model's steps against the SPEC sections, the experiment's functions and
the names module 7 should use (proposed: module 7 has no brief yet; these
follow the production names in `Sources/KajoVM`, `storeWithBarrier`,
`rememberSlow`, `pollSlow`, `enterVM`, `leaveVM`). Module 7's brief should
require that any change to a row updates the model in the same commit.

| model step (trace text) | SPEC.md | experiment (`VMR/`) | module 7 (proposed) |
|---|---|---|---|
| `W flip` / `W collect: opens nursery k's collection` | Part 1 step 1; Part 2 | `ycOpen`, `ycLocal`, `ycFlip` | `openYoungCollection` |
| `... opens H0 / H1 / drain (round r, need n); X by proxy` | Handshakes | `runRound`, `roundWork(scan: blocking)` | `openRound` |
| `... acknowledges H0 of nursery k: clears del` | Handshakes, H0; Changes 4 | `serviceHandshakes`, `roundWork` (`Round.h0`) | `serviceRounds` |
| `... acknowledges H1: stack scan finds ..., publishes ..., records new half` | H1; amendment 7a | `roundWork`, `scanOwnStack`, `publish` | `serviceRounds`, `scanStackForNursery` |
| `... waits: epoch := quiescent` / `wakes: epoch := E` | Handshakes (wait loops); amendment 14 | `waitServicing` (`quiesce`, `advanceEpoch`) | `waitServicing` |
| `poll: E (acquire), epoch := E (release)` | Part 1 step 6 | `pollSlow`, `advanceEpoch` | `pollSlow`, `advanceEpoch` |
| `store ...: barrierWord (relaxed)` | Barriers, flag word | `store_ivar` in `Interp.swift` | `storeWithBarrier` |
| `store ...: old ... collecting[k] (acquire): del[k] += v` | Barriers, young deletion barrier | `preStoreSlow` | `storeWithBarrier` slow path |
| `store ...: snoop: ... remember` | amendment 7b | `preStoreSlow` (offload snoop) | `storeWithBarrier` slow path |
| `store ...: x.s := v (seq_cst)`, `post-store check` | Ordering 5; ADR 0007 | `setSlotAndBarrier` | `storeWithBarrier` |
| `arrayCopy ...: x.s := v (relaxed)` | Hazard slots (ADR 0007) | `primArrayCopy` | copy primitive |
| `store ...: rem[x] (seq_cst)`, `fetch_or rem[x] ... rem[k] += x` | Barriers, insertion barrier; Ordering 2 | `barrier`, `remember` | `rememberSlow` |
| `alloc` | amendment 13 | allocation, `retireTlab` | allocation |
| `slowPeek: blockingBegin`, `blockingEnd` | Blocking regions | `blockingBegin`, `blockingEnd`, `primSlowPeek` | `blockingBegin`, `blockingEnd` |
| `leaveVM`, `enterVM` | Handshakes; epochs | `leaveVM`, `enterVM` | `leaveVM`, `enterVM` |
| `... H1 complete; T1, carried ...` | Part 1 step 3 | `ycCollect` (`afterH1`, `claimParked`, `globalRoots`) | `collectYoung` |
| `new half: N.s0 -> v` | amendment 7a | `scanNewHalf` | `scanNewHalf` |
| `scanHolder H: fetch_and rem`, `header`, `s0`, `keepForNext` | step 3; Changes 5; amendments 9, 10 | `scanHolder`, `keepForNext` | `scanHolder` |
| `takes handed`, `visits root / deletion record`, `copies X` | step 3 | `takeHanded`, `processHanded`, `visit`, `classify`, `evacuate` | `processHanded`, `evacuate` |
| `drain: X.s0 -> v, rememberFor j` | step 3 | `drain`, `rememberFor` | `drainGray` |
| `stops marking` / `another drain round` | step 4; Ordering 3 | `ycCollect` loop (`secondHandshake`) | `collectYoung` |
| `finish: collecting[k] := 0` | step 5 | `ycCollect` (finish) | `collectYoung` |
| `foldCarried` | amendment 9 | `foldCarried` | `foldCarried` |
| `sweep: ... free deferred` / `entry freed` | step 5; amendment 10 | `sweepCollection` | `sweepYoungLog` |
| `s = E, E := s + 1`, `epoch wait`, `old eden may be reused` | step 6; Ordering 7 | `ycCollect`, `epochWait` | `waitEpoch` |
| `deferred H: exchange rem 0` | step 6; amendments 10, 17 | `ycCollect` (deferred loop) | `freeDeferred` |
| `collection done` | step 5 | `ycCollect` (`done[k]`) | `collectYoung` |
| `O requests a stop`, `O initial mark`, `O full collection` | Stops and collections; amendment 17 | `stopWorld`, `initialMark`, `markSweep` | stop, `initialMark`, full collection |
| `O sweep` | amendment 17 | `sweepWork` | lazy sweep |
| `drain` | (memory model) | hardware | |

Not modelled: Process records, scan words, resumes and `claimParked`
(a worker's stack is its registers; leaving the VM drops them); global root
writes; promotion and the age (every marked object survives young);
survivor-space overflow; the copy protocol's RELOCATING state, hazard
revert and post-store slow path (the relocation model covers them); the
hazard-slot count of amendment 16; triggers; parallel or nested
collections on C (amendment 11); the stop-the-world scavenge (amendment
12).

## Memory model

The relocation model's, unchanged in its rules (`docs/models/relocation.md`
"Memory model", and its litmus tests), now in `ModelKit` and shared. One
extension, written down in both documents:

- **`sequentiallyConsistent`**: with it, every store is performed on shared
  memory at the instant of its step, with no buffer and nothing to drain.
  Every execution is then an interleaving of atomic steps. Claim 2's
  negative runs under it, so its failure is the protocol's and not the
  memory model's. Tested in `SequentiallyConsistentMemory`.
- A helper, `readModifyWrite`, for the existing rule that a seq_cst
  read-modify-write is a full fence (enabled only with the thread's buffer
  empty). Tested there too.

Mutex steps (round open and acknowledgement, collection open and finish,
waits and wakes, `blockingBegin`/`End`, `leaveVM`, `enterVM`'s first step,
O's pause) are full fences, as in the relocation model: enabled only with
the thread's buffer empty, writes performed at once. Finding 3 is the place
where that convention is generous.

### Limits

- Small: two or three workers, one to three objects of zero or one slot,
  one or two nurseries, one or two collections per nursery. A loss that
  needs a longer chain or more participants is not found.
- Not a full ARMv8 or C++ model (see the relocation document's limits):
  loads in program order, multicopy atomic, no speculation. Findings 3 and
  4 are where that matters.
- Marks, not bodies. Holder and copy bodies are not addressed; a collector
  reading a stale holder's slots through a reused body (amendment 10's
  bus error) is out of reach. Claim 4 covers workers' body pointers only.
- The old-space marker is abstract: its marks are "reachable at the
  pause", not the SATB marking of ADR 0006.
- Safety and deadlock only, but for the short slices' livelock check
  ("2026-12-31" below). A collector's epoch wait is a spin in the code;
  here it re-scans only after a word it read changed, so a wait that can
  never succeed is a deadlock the explorer reports, and a spin that would
  have repeated the same reads is not explored again.
- Hash compaction: 64-bit fingerprints (Swift's `Hasher`). Under 10^-7
  chance of any collision at the largest configuration (780,050 states).

## Results

Each configuration explored completely. "Longest trace" is the
breadth-first depth. Times with the model library compiled `-O` in a debug
build, one test at a time, with another agent's build running on the
machine; they are indicative.

| configuration | states | transitions | longest trace | finished states | time |
|---|--:|--:|--:|--:|--:|
| local: W collects nursery 0; A loads X from G; B cuts G's slot between polls | 94,718 | 325,311 | 82 | 8 | 0.57 s |
| local, sequentially consistent | 18,975 | 48,162 | 71 | 8 | 0.09 s |
| chain: G -> X -> Z, cut on both sides of the first drain round | 780,050 | 2,772,169 | 111 | 19 | 5.2 s |
| remembered: two collections; M stores X into the remembered G; A reads G | 82,261 | 278,040 | 121 | 4 | 0.49 s |
| new half (offload): W allocates N, stores X into N, publishes N in G; A reads and cuts | 34,093 | 98,409 | 97 | 7 | 0.18 s |
| new half, initialising store | 27,688 | 80,018 | 86 | 6 | 0.14 s |
| epochs (offload, body pointers): M reads Q through pointers, in a blocking region, leaves and re-enters; W waits for done | 9,120 | 24,863 | 71 | 2 | 0.04 s |
| ownership, snapshot and sweep: nurseries 0 and 1 local, H deferred and re-armed, O snapshot and sweep | 213,969 | 594,806 | 155 | 6 | 1.87 s |
| ownership, full collection | 170,836 | 449,005 | 154 | 6 | 1.47 s |

Since the main worker always offloads (2026-11-16, below) the two ownership
rows have no main worker: 171,691 and 128,527 states, what the final mark
measured with `mainOpensWhileWanted` off. Two configurations were added,
the ownership pair with nursery 0 the main worker's, offloaded:

| configuration | states | transitions | longest trace | finished states | time |
|---|--:|--:|--:|--:|--:|
| ownership offloaded, snapshot and sweep: W0 flips (C collects nursery 0) and waits for each collection, W1 collects nursery 1, O snapshot and sweep | 854,700 | 2,742,912 | 158 | 6 | 5.1 s |
| ownership offloaded, full collection | 679,696 | 2,076,497 | 157 | 6 | 3.7 s |

All claims hold in all eleven; no deadlock. Until 2026-11-16 the two ownership rows were the
final mark on the devices' (2026-11-07, docs/modules/final-mark.md):
worker 0 is the main worker and may open one collection while O wants its
stop (`mainOpensWhileWanted`, on by default); with module 7's rule, every
opener waiting while a stop is wanted, they had 171,691 and 128,527
states and hold as well (`withTheMainWorkersOpenWhileAStopIsWanted` runs
both). The change is liveness only, as expected: O stops only once
`ycActive` is 0 (`worldCanStop`), so a collection the main worker opens
while O waits is one more collection O waits for, never one a stop
interleaves. The same follow-up moved the young-root scan out of the
initial mark's stop and bounded the final mark's tracing; neither is
modelled here (O's marking is its result, "the snapshot entries reachable
at the pause are marked", not its work), and the module doc says why each
is sound and which tests show each rule. The ownership configurations
reach witness states (4 and 2): runs in which the deferred entry was kept
across a pause, freed by its nursery and reused by a worker, so the rule's
case happened and nothing broke.

### Negative tests

Each turns one rule off, finds the claim it protects broken, and has the
shortest violating trace in a comment above it in
`YoungCollectionModelTests.swift`.

| switch | configuration | claim broken | how (shortest trace) |
|---|---|---|---|
| `barrierOnRound` off, sequentially consistent | local | 1 (and 3) | SPEC point 4 exactly: B loads the barrier word (0); W opens and H1 is the only round; W and A acknowledge (A's stack is empty); A loads X from G; B stores nil into G without a record; B acknowledges; T1 reads nil from G; nothing copies X; the sweep frees it while A holds it. 40 steps. With store buffers too (`Probes`). |
| `termination = .afterT1` | local | 3 | B cuts G's slot after its H1 acknowledgement and before T1 reads it; the record waits in B's buffer for a drain round that never comes; A holds X. 35 steps. |
| `termination = .afterOneDrainRound` | chain | 3 | A takes X and then Z; B cuts G (recorded, drain round 1 copies X) and, after acknowledging that round, cuts X's slot before the collector scans X; the record of Z is published only in a second round. 63 steps. |
| `epochRule` off | epochs | 4 | M takes a pointer into Q's old body inside its blocking region; C copies Q, sweeps, bumps E and reuses the old eden while M still holds it. 50 steps. |
| `blockingRegionsKeepEpoch` off | epochs | 4 | M's blocking region publishes quiescent; the epoch wait passes with M holding a pointer into Q's old body. 54 steps. |
| `waitersAreQuiescent` off | epochs | deadlock | W waits for its collection with epoch 0; C's epoch wait needs W's word above 0. Amendment 14's deadlock. 66 steps. |
| `deferredEntriesBelongToTheirNursery` off | ownership, snapshot | 5 | Amendment 17's bug as diagnosed: W1 scans H from its carried list and keeps it (pending); W0's sweep defers H; W1's `foldCarried` re-arms it; W0 keeps it; O's snapshot includes H; W0's next collection frees it; W0 allocates into it; O's sweep frees the live object. 143 steps. Also found: the sweep frees H first and the nursery frees it again (140 steps). |
| same | ownership, full collection | 5 | The full collection frees the deferred H; W0's next collection frees it again. 139 steps. |
| same | ownership offloaded, snapshot and sweep | 5 | C (nursery 0's collector) frees the deferred H after the old-space collector already freed it. 142 steps. |
| same | ownership offloaded, full collection | 5 | The same shape after the full collection. 141 steps. |
| `rememberLoadOrder = .relaxed`, `postStoreReload` off | remembered | 1 | M's relaxed load of G's remembered word overtakes its buffered store of X into G and sees the bit; W's `fetch_and` clears it and reads G's slot as nil; G is not kept; X survives on M's stack; the second collection frees X while G names it. 95 steps. |
| `newHalfScan` and `snoop` off | new half | 1 | W stores X into N (same nursery, no insertion barrier) and drops X; W's H1 scan finds only N, not in Y; C frees X. 52 steps. |

**Probes** (beyond the brief's switches):

| probe | result |
|---|---|
| relaxed remembered-word load, reload on | holds (finding 4) |
| reload off, seq_cst load | holds: SPEC point 2's argument alone |
| `arrayCopy` store, everything on | claim 1, 95 steps (finding 1) |
| new-half scan only (both new-half configurations) | holds (finding 2) |
| snoop only, barriered store | holds |
| snoop only, initialising store | claim 1, 47 steps (finding 2) |
| single round with store buffers | claim 3 (and 1) |

## Choices

- **Breadth-first, shortest traces, hash compaction**: as the relocation
  model. The State is fingerprinted with Swift's `Hasher` over the
  synthesized `Hashable`; fast enough at these sizes (under a million
  states), so no hand-written fingerprint.
- **The explorer and the memory model moved to a `ModelKit` target**, shared
  by both models; the brief asked to reuse them, and copying would have let
  them drift. The relocation model is unchanged in behaviour (same state
  counts). `@inlinable` on the memory model and the transition types keeps
  the cross-module calls specialised; the relocation model's largest
  configuration went from 12.4 s to 13.5 s on a quieter machine.
- **One configuration per question**, not one configuration for all
  claims: each stays small enough to explore in seconds, and each negative
  runs on the configuration that shows its rule.
- **Claims 2, 6, 7 are checked through claim 1**: the brief states them as
  "show the loss". Their negatives switch the termination check off so the
  path reaches the free (`terminationCheck`); the doc and the trace comments
  name both.
- **Claim 6 needs two collections.** Within one collection the storer's
  stack root always keeps the value; the lost holder costs the next one.
- **Claim 3's alternatives**: "no drain rounds" and "one drain round" are
  modelled; "found nothing new" is the same as "copied nothing" here
  (finding 6).
- **Processes are not modelled.** A worker's stack is its registers, scanned
  at its H1 acknowledgement (or by proxy in a blocking region); `leaveVM`
  drops them, since outside the VM a worker holds no reference and the
  stack it ran belongs to a parked Process. A first version kept them and
  reported a false loss.
- **Globals are old objects only**; their writes would need
  `recordDeletedRoot`, not modelled.
- **No promotion**: every marked object survives young, so it stays in Y for
  the next collection (what claim 6 needs). Promoted-object rules (Ordering
  5, 6) are not modelled.
- **Granularity**: a round acknowledgement (mutex, work, mutex) is one step,
  since the worker runs no Smalltalk meanwhile; `advanceEpoch`'s load and
  store are one step (the store is buffered, so its delay is still
  explored); the deletion barrier's load of the old value and of
  `collecting[n]` are one step; the sweep's load of a dead entry's
  remembered word and its two deferring stores are one step; `foldCarried`'s
  two RMWs are one step. Everything a protocol argument names as separate
  (the store, the reload, the remembered load, the `fetch_or`, the
  collector's `fetch_and`, header load and each slot load) is its own step.
- **`leaveVM` is one mutex step** (owed rounds, quiesce, outside), as in the
  code; a first version split it and deadlocked a round.
- **A local collector services other rounds only in its waits** (round
  wait, epoch wait), not every 256 objects or per handed buffer as the code
  does; that removes interleavings of acknowledgement timing, not states
  the protocol can reach otherwise.
- **`waitDone`** stands for `ycFlip`'s wait for the previous collection,
  without opening a second one.
- **The epoch wait blocks** until a word it read changes (see Limits), so
  amendment 14's deadlock is reported as a deadlock and not as a spin.
- **Witness states** (`isWitness`, counted by the explorer) show that the
  ownership configurations reach the case the rule is for.
- **`violationsByMessage`**: the explorer keeps the shortest trace per
  distinct message as well as per claim, so claim 5's two shapes each have
  a trace.

## 2026-11-16: the main worker always offloads

The owner's answer to the final mark's third question ("Always offload."),
built in docs/modules/main-offload.md: no mode lets the main thread collect
a nursery, and the VM's mode `local` is gone. The protocol itself is
unchanged: an owner still collects its own nursery (a background worker,
the host), and worker 0's nursery is still offloaded to the collector
thread. What changed is which configurations exist, and the model was
made to say so in the same commit.

Every place the model asked "is this the main worker" or "is this mode
offload", before and after:

| where | before | after |
|---|---|---|
| `mainPasses` in `.flip, .collect` | `w == 0` in either mode: the local ownership pair's W0 was the main worker and collected its own nursery while O wanted a stop | `w == 0 && offloaded(0)`: the main worker exists only where it flips; in `local` every worker is a background worker |
| `.alloc`'s nursery | `mode == .offload ? 0 : w` | `owner(w)`, the new half when `offloaded(k)` |
| H1's new-half record, the snoop, T1's new-half scan | `config.mode == .offload` | `offloaded(k)`: nursery 0 in `offload` (the VM's `isOffloaded`), so a second nursery in `offload` is collected by its owner as in the VM |
| `Configuration.init` | nothing | a precondition: only worker 0 flips or waits for done, only in `offload`, and there it never `collect`s |

The starting position "the model loses configurations and gains none" was
wrong in one place: `mainOpensWhileWanted` was checked only on the local
ownership pair, whose worker 0 collected its own nursery, a configuration
that no longer exists. With it gone the switch changed nothing (the test
now asserts equal state counts there), so the pair was added in its
offloaded form, where the main worker flips while O wants its stop: 854,700
states against 686,035 with every opener waiting (snapshot and sweep), and
679,696 against 511,118 (full collection). Each switch off still finds its
violation; `deferredEntriesBelongToTheirNursery` off finds claim 5 in the
offloaded pair as well (142 and 141 steps). The configurations before: the
nine of the Results table with the ownership pair's worker 0 as the main
worker; after: the same nine with no main worker in `local`, and the two
offloaded ones.


## 2026-12-17: calling C, part 3: a call that goes away

Calling C, part 3 (`docs/modules/ffi-leave-vm.md`) makes a worker in a C
call count as stopped: away. The model was given the call before any code
(`models/Tests/YoungCollectionModelTests/AwayCallTests.swift`,
`~/kajo-scratch/ffi/leave-vm/part1/model-check.txt`).

**New steps.** `call(returnsAfter:)` is three to four steps of the worker:

- *goes away* (one mutex step, its buffer drained): owed rounds first, as
  `blockingBegin`; then away. An away worker is acknowledged by proxy with
  its stack scanned (`scan` is `blocking || away`), owes no round, is not
  counted by a stop (`worldCanStop` skips it) and its epoch word is
  quiescent. Its registers stay: they are its Process's stack, which the
  proxy scans and a stop's roots read. It holds no body pointer.
- *C returns; the door* (one mutex step): enabled when C returns
  (`returnsAfter`: at any time, once a stop has begun, or once a nursery's
  collection is done) and no stop runs; it is counted again and its cache
  line is flushed when the stop epoch moved (`noteEpoch`).
- *epoch 0 (seq_cst)*, then *E (seq_cst), epoch E (release)*: `enterVM`'s.

Two instructions stand for the interpreter's lookup cache: `cacheFill`
puts an object in the worker's line (no root: a line is an oop no stop
scans) and `cacheUse` sends through it (claim 1 if it names a free entry).

**Stops in steps.** A configuration with `steppedStops` stops the world in
four steps (request, stop once `worldCanStop`, the work, the release) so
that a worker can come back while a stop runs; every worker but an away
one's return is still while it runs (they are parked, outside or away). The
release bumps a stop epoch and flushes the parked workers' lines, as
`parkLocked`'s `noteEpoch` does. Two stop works were added beside the
snapshot and the full collection: a promote-all (every young entry old)
and a one-way forward (every slot and every register naming `from` names
`to`, `from` freed; the registers stand for what a stop owns of a worker:
its Process's stack and its held words, `primitiveMethod` among them). The
configurations before this part keep their one-step stops and their state
counts (`theEarlierConfigurationsKeepTheirStateCounts`: `epochs` 9,120,
`local` 94,718).

**Claim 9, new: nothing runs during a stop.** The door step taken while a
stop runs is the violation ("M comes back while O's stop runs and goes
on").

**Configurations.**

| configuration | what | states | transitions | longest trace |
|---|---|--:|--:|--:|
| away | offload, body pointers: M takes Q (young, in Y) from G, cuts G so only its stack holds Q, goes to C, comes back and reads Q through a body pointer; W flips and waits | 5,887 | 16,111 | 66 |
| away, returns after the collection | the same, C returns only once nursery 0's collection is done | 1,521 | 3,611 | 66 |
| away across stops | M fills its line with K and cuts G (K unreachable), holds X and Z in registers, goes to C, which returns only after a stop; O promotes all, forwards X to Y, runs a full collection, each a stepped stop; M sends through its line and reads through its register | 304 | 429 | 27 |
| away, sequentially consistent | | 1,744 | 3,799 | 60 |
| away across stops, sequentially consistent | | 248 | 330 | 24 |

Every claim holds in each, with no deadlock.

**Each rule off** (the traces are in `model-check.txt`):

| switch | configuration | claim broken | how |
|---|---|---|---|
| `awayScannedByProxy` off (acknowledged by proxy as if outside) | away | 1 | M goes away holding Q in its stack only; C opens H0, H1 and a drain round with M by proxy and no scan; nothing copies Q; C's sweep frees Q while M's register names it. 70 steps. |
| `awayIsQuiescent` off (the word kept, as a blocking region kept it until 2027-01-01) | away, returns after the collection | deadlock | C's epoch wait needs M's word past the collection's epoch; M, away, keeps an older one; C returns only after the collection. The present code's "a young collection waits for the calling worker's epoch word". |
| `awayNotCounted` off (still counted as active) | away across stops | deadlock | M goes away (step 8) and no step can follow: O's stop waits for M, and C returns only after a stop. The two Processes that meet in C. |
| `awayWaitsAtDoor` off | away across stops | 9 | O stops the world (step 9) and M comes back at once (step 10). |
| `awayFlushesCaches` off | away across stops | 1 | M's line still names K after the full collection freed it; M sends through it. |
| `awayZeroBeforeE` off | away | holds (probe) | see the finding below |

**What the model found that the brief had not.**

1. **The 0 before E is not the young protocol's rule; it is the
   relocator's.** With `awayZeroBeforeE` off the `away` configuration
   holds (5,289 states), with store buffers and without. M can take a
   pointer into Q's old body only before C's copy at T1; a drain round
   always follows T1, and M, back inside, is counted in it, so C waits for
   M's acknowledgement (at its leave, after its read) before it sweeps and
   reuses. Coming back after the last drain round opened, M reads the copy:
   C's switch is visible before that round opens (a mutex step). The
   relocator takes no round; its epoch frees are where the 0 is
   load-bearing, and the relocation model's `enterPublishesZeroFirst` off
   is exactly the door without it (the relocator frees a block under the
   returning worker's pointer, 42 steps; `theAwayCallsReturnNeedsTheZero`
   in `RelocationModelTests` names it). The code keeps the 0 for the
   relocator; the brief's "each rule off finds its violation" holds across
   the two models.
2. **The token rests on the flush.** The native go-on token (`goOn.stops`)
   is bumped by the same `noteEpoch` that flushes the line; the model has
   the line, and the token's broken variant (`goOnIgnoresStops`) is the
   code's own test (decision 92).
3. Not modelled: the scheduler's run slots and the spare workers (part 4
   of the module; a call does not change who may scan or free what), the
   save (the save-hold model has the call), and the relocator (its model
   has `leaveVM`/`enterVM`, which are the away call's epoch steps).

## 2026-12-19: calling C, part 4a: the fast way

**Built into the product again, as the default** (2026-12-20, calling C,
part 4b's follow-up, `docs/modules/ffi-parallel-calls.md`, "The follow-up
as built"): part 4b's rule had taken the fast way out of the tree on a
clause that compared with the wrong arm; the follow-up restored it as it
was at f0433ca and its rule kept it. The model's configurations, rules and
tests below are as they were.

`docs/modules/ffi-call-price.md`. A call leaves and comes back with no
mutex while no stop is requested and no round is open. The model gains two
memory words and one per worker (`Layout.flag`, `awayWord`, `record`), a
configuration switch `fastAway` (`Configuration.fast()` turns it on in a
configuration of part 3), ten rules each on by default, two configurations
(`awayBesideStops`: `awayAcrossStops` with a call that returns at any time,
so that M can come back before, during and after each stop; `awayRecord`:
M makes two calls while a reader R, in the old-space thread's slot, reads
M's call record once) and claim 10 (a reading of a call's record is of one
call, whole). Tests: `FastAwayTests.swift` (`ACallTheFastWay`, 13 tests).

**The steps.** W is the worker's word: its call's number times four, plus
0 inside, 1 away, 2 back. The flag word is the code's: bit 0 a stop is
requested, bits 1.. twice the rounds open.

| thread | steps, in order |
|---|---|
| a worker leaving | epoch word quiescent (release); the record (R's configuration only; release); W := away (seq_cst); the flag (seq_cst): 0, it is in C; else the slow way under the mutex: the rounds it owes, serviced with its stack scanned, then in C |
| a worker coming back | W := back (seq_cst); the flag (seq_cst): 0, the fast door: its cache line flushed when a stop ran, epoch 0 (seq_cst), E (seq_cst), epoch E and W := inside (release); else the door under the mutex: while the flag's bit is set, W := away and wait; then W := inside, the flush, 0, E, E |
| the stopper O | the mutex and the bit (seq_cst read-modify-write); then each W (seq_cst): away is not counted, back is waited for; at the release the bit cleared (read-modify-write) and the stop epoch bumped in one mutex step |
| a round's opener C | the mutex and the count (seq_cst read-modify-write); then each W (seq_cst): away is acknowledged by proxy with its stack scanned, back and inside are counted; none counted, the count is taken back; the last acknowledgement takes it back |
| the reader R | W (seq_cst); away or back: the record (relaxed); W again (relaxed, after an acquire fence): the same call and not inside, the reading is taken |

**Results** (`~/kajo-scratch/ffi/price/step3/model-final.txt`; `just
model-check`, 124 tests, every one passing, `model-check.txt`):

| configuration | states, store buffers | states, sequentially consistent |
|---|---|---|
| away, the fast way | 11,786 | 3,084 |
| away, returns after the collection, the fast way | 1,790 | 780 |
| away across stops, the fast way | 850 | 596 |
| away beside stops, the fast way | 919 | 641 |
| away record | 424 | 214 |

Every claim holds in each, with no deadlock. The earlier configurations
keep their state counts (`theEarlierConfigurationsKeepTheirStateCounts`).

**Each rule off** (the shortest trace of each is in `model-final.txt`):

| switch | configuration | claim broken | trace |
|---|---|---|---|
| `fastLeaveLoadsFlag` off (no load after "away") | away, returns after the collection | deadlock | 20 steps: C reads W inside and counts M; M goes away owing H0; C waits for M, M's call waits for the collection |
| `fastBackLoadsFlag` off (no load after "back") | away across stops | 9 | 17 steps: M comes back through the fast door while O's stop runs |
| `fastStopperLoadsAfterStore` off (O reads W, then stores its bit) | away beside stops | 9 | 19 steps: O reads M away; M stores back and reads the flag 0; O stores its bit and stops on the old reading |
| `fastOpenerLoadsAfterStore` off (C reads W, then stores its count) | away, returns after the collection | deadlock | 21 steps |
| `fastBackIsNotAway` off ("back" read as away) | away across stops | 9 (and 1) | 23 steps |
| `fastWorkerStoreOrder` relaxed | away across stops; away beside stops; away, returns after the collection | 9 (16 and 21 steps), 1, deadlock (20 steps) | the store of "back" sits in M's buffer while its flag load passes it, and O reads away |
| `fastStopperStoreOrder` relaxed | away beside stops | 9 | 18 steps |
| `fastOpenerStoreOrder` relaxed | away, returns after the collection | deadlock | 21 steps |
| `recordSecondLook` off | away record | 10 | 22 steps: R reads W away#1, M comes back and leaves again, R reads record 2 and takes it |
| `recordStoreOrder` relaxed | away record | 10 | 20 steps: record 2 drains before M's "back" and "inside" of call 1 |
| part 3's `awayWaitsAtDoor` off, with the fast way | away across stops | 9 | 18 steps |
| part 3's `awayFlushesCaches` off, with the fast way | away across stops | 1 | 34 steps |
| part 3's `awayScannedByProxy` off, with the fast way | away | 1 | 48 steps |

Said to hold, with their reasons:
- `fastLeaveLoadsFlag` off holds in the stop configurations: the model's
  stopper evaluates its condition at every step, so the lost wake-up the
  code would have (a stopper asleep on the safepoint condition that read M
  inside, and M going away with no broadcast) is not in it. In the code the
  slow way broadcasts when it saw the bit, and the pair says it sees it when
  the stopper's reading missed the store. This is a limit of the model,
  said in the code beside the broadcast.
- `fastOpenerLoadsAfterStore` off, `fastOpenerStoreOrder` relaxed and
  `fastBackIsNotAway` off hold in `away` (returns at any time): a round C
  missed or proxied wrongly is acknowledged by M itself after its call,
  and M's stack does not change between its call and that acknowledgement.
  Each breaks the configuration whose call waits for the collection.

**What the model found that the brief had not.**

1. **The stopper's bit and the opener's count must be stored before the
   evaluation, not with it.** The code's opener read `away[]` before it
   added its count to the flag (part 3's order); with the fast way it adds
   the count first, under the mutex, then reads each W, and takes the count
   back when no worker is counted. The stopper's bit was a relaxed store;
   it is a seq_cst read-modify-write now.
2. **A worker counted away need not have drained its buffer.** The first
   form of the model's stopper required every worker's buffer empty, as
   part 3's does for a worker at a safepoint, and the relaxed-W variant
   held in the stop configurations for that reason alone. An away thread's
   stores may still be in its buffer; the stopper now asks it only of the
   workers it counts as parked.
3. **"Coming back" read as "away" is a lost object too** (claim 1, 34
   steps in away across stops), not only claim 9: M passes its fast door
   (no stop has run since its line was filled), O reads M back, counts it
   away and runs the forward and the full collection while M is between
   its door and "inside"; neither stop flushes M's line (M is not parked),
   and M sends through a line that names the freed K.
4. Not modelled: the run slots and the watcher (part 3's follow-up's
   orderings, unchanged); the opener reads every W in one step (the
   workers' words are independent, and each worker's pair is with the
   flag word alone); the condition variable's wakes (above); the code's
   `requested` field beside the flag's bit (the door waits on
   `requested` under the mutex, which is set and cleared with the bit).

## 2026-12-22: calling C, part 4d: the main worker in C

(`docs/modules/ffi-main-thread.md`, step 1.) Until this part no
configuration had the flipping worker make the call: in `away` worker 0
flips and worker 1 goes to C. `Configuration.mainAway(flipFirst:returnsAfter:)`
gives the call to M, worker 0 in `offload`, the only worker that flips. M
takes Q, young in its own nursery 0, from the global G, cuts G's slot so
that only its own stack holds Q, and goes to C; B, a background worker,
allocates into its own nursery meanwhile. Three forms:

- after its flip: C collects M's own nursery while M is away (M's stack
  scanned by proxy), and M waits for done after it came back;
- before its flip: the call first, then the flip and the wait;
- after its flip, the call returning only once C collected nursery 0.

`MainAwayTests.swift` (`TheMainWorkerInC`) runs every claim in each form,
under the store-buffer model and under sequential consistency, the mutex
way and the fast way: no violation (2900, 694 and 498 states for the three
forms; 5601, 751 and 603 the fast way). The proxy's scan turned off
(`awayScannedByProxy = false`) loses Q in the first form (claim 1), as it
does for a background worker in `away`: the control that the
configuration reaches the scan. The raw run is
`~/kajo-scratch/ffi/part4d/build/part1/model/run1.txt`.

What the model does not have: the main worker's turn and its deadline,
the thread that turns it, the hop of part 4d's `<mainThread>` call (a
scheduler operation, not a heap protocol: the Process is requeued at a
poll-free primitive with nothing of the call begun).

## 2026-12-26: what a worker keeps

(`docs/modules/kept-across-stops.md`, part 2, written before the fix.) An
allocation that finds no room may be given one object to keep, which only a
local of the VM's own code names. "Stops in steps" above says that a stop
owns a worker's held words. The model had no such word apart from the
registers, so it could not refuse the code, whose stop reads neither the
local nor `youngHeld`.

**New state and steps.** Each worker has a kept word and a local (both none
outside a slow allocation). `slowAllocate(keeping: r)`: the register is
dropped, the local and the kept word name its object; the worker waits while
a stop is wanted or a collection is open, as every wait inside the VM does
(it services the rounds it owes, then is quiescent, and a stop counts it as
parked); then it goes on with the object in the register again and the word
cleared. One stop work is new, `scavenge`: every young entry that neither the
stop's roots nor an old object leads to is freed. A stop's roots
(`reachable(stop: true)`) are now told apart from what a worker can reach,
which includes what its allocation keeps.

**Configurations** (`KeptWordTests.swift`, `WhatAWorkerKeeps`; the run is
`~/kajo-scratch/kept-across-stops/model.txt`). Every claim holds in each,
with no deadlock:

| configuration | O's stops | states | longest trace | sequentially consistent |
|---|---|--:|--:|--:|
| kept across stops, K young | scavenge | 30 | 8 | 30 |
| kept across stops, K young | promote-all, full collection | 57 | 12 | 57 |
| kept across stops, K old | initial mark, then the sweep | 42 | 10 | 42 |
| kept across stops, K old | forward K to Y, full collection | 62 | 12 | 62 |
| kept across rounds: M flips, then waits for its own nursery's collection | none | 159 | 46 | 83 |
| the same | scavenge | 647 | 50 | 342 |

**Each rule off** (claim 1 in every row):

| switch | what is lost |
|---|---|
| `stopReadsKept` off: the code at 70faa291 | K, in the first three configurations: freed by the scavenge, by the full collection, or by the sweep after an initial mark that did not mark it |
| `roundReadsKept` off | K: M's H1 acknowledgement finds nothing and C's sweep frees it, 31 steps |
| `forwardRewritesKept` off | the word names a freed entry: the next stop takes it as a root, or M goes on with it |
| `keptReadBack` off | M goes on with its local, which names the entry the forward freed |

**What it says to the code.**

1. The third configuration needs no collection inside the stop. An old K
   (a String past `largeLimit`) is lost to an initial mark, whose snapshot
   holds K's entry and whose roots do not.
2. A word that stops read and rounds do not is not enough, and the reverse.
   The worker must set it before its first wait of either kind.
3. The word is a place that names an entry, so a forwarding stop rewrites
   it. With no forward the local is as good as the word
   (`withNoForwardTheLocalIsEnough`): a kept entry is not reused.

**The code** (2026-12-27, `Sources/KajoVM/Workers/KeptWord.swift`; the model
is unchanged by it):

| model | code | broken variant |
|---|---|---|
| `slowAllocate`'s first step, its last | `beginAllocationKeeping`, `endKeeping` in `allocateYoungSlow` and `allocateOld`; `beginKeeping` in `collectOwnNursery` | `allocationSetsNoKept`, `keptLeftSet` |
| `stopReadsKept` | `appendKept` in `gatherRoots` | `stopIgnoresKept` |
| `roundReadsKept` | `scanOwnStack` | the word not set: `allocationSetsNoKept` |
| `forwardRewritesKept` | `forwardKept` in `forwardPendingRoots` | `forwardLeavesKept` |
| `keptReadBack` | `createProcess`, which holds a method (`Worker.held`); an allocation's caller does not read back, because the product forwards methods only and no allocation keeps one | `heldNotReadBack` |

The worker has two such words since the review: `kept`, one allocation's, and
`held`, a function's across allocations it makes itself (the selector in
`doesNotUnderstand`, the method in `createProcess`; broken variant
`stopIgnoresHeld`). The model needs no second word. The same stops, rounds
and forwards read and rewrite both in the same steps, and `held` is set before
the first wait and cleared after the last as `kept` is, so a second word adds
no interleaving that one does not have.

Not modelled: the table of pending roots, an allocation whose own stop
collects (its `keeping` list), and more than one kept object. The earlier
configurations keep their state counts
(`theEarlierConfigurationsKeepTheirStateCounts`).

## 2026-12-29: what a worker offers

(`docs/modules/start-over-bound.md`, part 2, written before the code.) A
primitive whose allocation parked is run again from its top, and the object
that was made is offered to the next round. Until now it was a pending root,
in a table that can be full. It becomes a word of the worker's own, which
stops, rounds, forwards and the instance walks have to know.

**New state and steps.** Each worker has an offered word (none outside a
primitive that starts over). `offer(offering: r)`: the register is dropped,
the word names its object and nothing else does; the worker waits as
`slowAllocate` does (an offer may be held across the polls in which 130 and
131 check a long object); then the next round takes the object into the
register and clears the word. There is no local to go on with: the word is
read when the object is taken. One stop work is new, `walk`: it answers every
old object but those an offered word names. Claim 11: no walk answers an
object that is offered.

**Configurations** (`OfferedWordTests.swift`, `WhatAWorkerOffers`; the run is
`~/kajo-scratch/start-over-bound/model/run-1.txt`). K is the Array of a
structure's call, and X an object made ahead that only K names; M takes K and
reads through both. Every claim holds in each, with no deadlock:

| configuration | O's stops | states | longest trace | sequentially consistent |
|---|---|--:|--:|--:|
| offered across stops, K young | scavenge | 38 | 9 | 38 |
| offered across stops, K young | promote-all, full collection | 69 | 13 | 69 |
| offered across stops, K old | initial mark, then the sweep | 57 | 11 | 57 |
| offered across stops, K old | forward K to Y, full collection | 71 | 13 | 71 |
| offered across stops, K old | walk, full collection | 69 | 13 | 69 |
| offered across stops, K young | promote-all, walk | 64 | 13 | 64 |
| offered across rounds: M flips, then waits for its own nursery's collection | none | 174 | 50 | 90 |
| the same | scavenge | 713 | 54 | 374 |

**Each rule off**:

| switch | what fails |
|---|---|
| `stopReadsOffered` off | claim 1 in the first three: freed by the scavenge, by the full collection, or by the sweep after an initial mark that did not mark it |
| `roundReadsOffered` off | claim 1: M's H1 acknowledgement finds nothing and C's sweep frees it |
| `forwardRewritesOffered` off | claim 1: the next stop takes a freed entry as a root, or M takes it |
| `walkSkipsOffered` off | claim 11, for an old K and for a K that the walk's own promote-all made old |

**What it says to the code.** The offered word is read and rewritten in the
places the kept and the held word are, and one more reads it: the walks. A
relocation is not among them: it moves a body and rewrites no root.

Not modelled: what bounds the rounds (it is a count of one thread's own
allocations, no interleaving), and that a small old object offered across a
wait may be relocated under who fills it, which is why a slow allocation
begins by ending an offer. A walk may answer X: what K holds is not marked,
as the objects made ahead of a call of C never were. The earlier
configurations keep their state counts.

Two things of `foreignMakeAhead` are held by tests and not by this model: a
class changed in a park between two allocations of one call, which the call
goes on after (`aClassThatChangesInAParkOfTheMaking`: the model has no class
and no slot count), and the Array of what is made ahead, hidden from the walks
while it is made and while C runs (`noWalkAnswersTheArrayBeingMade`: the
model's walk leaves out the offered word alone).

## 2026-12-31: a worker's word moves while it runs

(`docs/modules/epoch-progress.md`, written before the fix.) The model had no
step for a slice that ends and a next one that begins with no slow poll and
no wait, and no worker that loops: every program ended, and at its end the
worker left the VM, which made its word quiescent. So it could not show a
worker whose word stands.

**New step.** `slice(then:whileCollecting:)`: a round the worker owes is
serviced first (one of the slice's polls found the attention word not 0);
else the slice's start moves the epoch word, E (acquire), the word (release);
then the program goes on from instruction `then` while the nursery's
collection is not done, and past the step once it is. With `sliceMovesEpoch`
off the word stays. A word that has E already is not stored again: the code
stores the same value, which no reader can tell, and here the store buffer
would grow for ever.

**New check: no livelock** (`ModelKit/FairCycles.swift`, `fairCycles`). A
looping worker always has a step, so a collector that waits for it is no
deadlock, and no claim breaks. The check asks for a run that never finishes
although it is fair: each thread that has a step from some moment on takes
one (a store buffer's drain is a thread too). In a finite graph such a run
stays in one strongly connected component, and a component holds one exactly
when each thread takes a step inside it or has none in one of its states. A
search for the cycle was chosen over a rule on the worker's steps ("every
cycle of its own moves its word") because it names no cause: it would also
report a wait that the second way of the brief, a waiter that asks, left
standing.

**Configurations** (`Configuration.shortSlices`, `ShortSlicesTests.swift`):
one or two workers loop, each slice reading Q (young, in Y) through a body
pointer in one instruction and again in a blocking region; W collects its own
nursery (`local`) or flips and waits while C collects it (`offload`).

| configuration | states | sequentially consistent | the word stays: states | sequentially consistent |
|---|--:|--:|--:|--:|
| local, 1 looping | 1,595 | 772 | 1,315 | 668 |
| local, 2 looping | 56,175 | 15,151 | 35,087 | 11,213 |
| offload, 1 looping | 4,697 | 1,520 | 3,937 | 1,282 |
| offload, 2 looping | 162,723 | 31,903 | 102,851 | 21,177 |

With the move every claim holds, the run finishes, and no fair run stays in a
cycle. Without it (the code at 27fd6159) every claim holds too, no state is a
deadlock, no run finishes, and in each of the eight forms one component keeps
a fair run for ever: the collector has read the looping worker's word at its
epoch, and the worker's slices go round (46 steps to it in the shortest).

**Where the word may move** has its control: `epochMovesUnderAPointer` moves
it where the blocking region has taken its pointer and not yet read through
it, and claim 4 breaks in all eight. The pointer is inside a blocking region
because without one the epoch rule is not what keeps a body in this model: a
drain round always follows the last copy, and the worker acknowledges it
between two instructions (the finding on the 0 before E, above).

**What the check cannot see.** Whatever the model leaves out: Processes and
the scheduler (that a worker always has a next Process is the loop itself), a
slice's length (a slice in which the countdown runs out is the `poll`
instruction, not in these programs), preemption, the main worker's turn, and
native code. A blocking region always has its next step here
(`blockingLoad`), so fairness ends every region: a host call that does not
return, which in the code keeps the epoch wait waiting, shows as neither a
livelock nor a deadlock (`call` has a form that returns only after the
collection, `blockingLoad` has none; since 2027-01-01 `region` has one,
below). And the model's worker holds nothing at
`slice` by construction: what a real slice leaves in the worker is argued
from the code (the brief's "As built"), not checked. A wait that ends, but late (a stream of short Processes), is no
cycle. It keeps every state with its steps in memory, so it is for some
hundred thousand states; it ran on the eight forms and on `epochs`, `away`
and `mainAway`, which have no cycle because no program loops. The earlier
configurations keep their state counts.

| model | code | broken variant |
|---|---|---|
| `slice`, `sliceMovesEpoch` | `epochAdvance` at the top of `runSlice` | `YoungTestSwitches.sliceKeepsEpoch` |
| `epochMovesUnderAPointer` | none: never the code | |

## 2027-01-01: a host call's region lets the epoch pass

(`docs/modules/blocking-epoch.md`, written before the fix.) A worker in a
blocking region kept its epoch word, and the model's one region
(`blockingLoad`) always has its next step, so a host call that lasts showed
as nothing.

**New step.** `region(returnsAfter:through:)`, the bracket round a host's
call:

- *begins* (one mutex step, its buffer drained): owed rounds first; then
  blocking, which means acknowledged by proxy with its stack scanned, and
  its epoch word quiescent (`regionsLetTheEpochPass`);
- with `through`, the region takes a pointer into the object's body once it
  has begun, as primitive 39 does, and keeps its word;
- *the call returns* as `call`'s does (at any time, after a stop, or only
  once a nursery's collection is done); a region with a pointer reads
  through it then;
- *ends* (one mutex step), then epoch 0 (seq_cst), then E (seq_cst) and the
  word (release): `enterVM`'s steps.

Unlike a worker away in C, one in this region is counted by a stop, as in
the code. `blockingLoad` is as it was, its stop rule too (the model counted a
blocking worker as stopped, which the code never did), so the earlier
configurations keep their state counts.

**Configurations** (`RegionTests.swift`; the run is
`~/kajo-scratch/blocking-epoch/model/model-check.txt`). M takes Q (young, in
Y) from G, cuts G's slot so that only its own stack holds Q, stands in the
region and reads Q through a body pointer after it. W collects its own
nursery (`local`) or flips and waits while C collects it (`offload`); in
`main region` M is the worker that flips, with a second collection, B's,
beside it. Every claim holds in each, with no deadlock and no cycle:

| configuration | states | sequentially consistent |
|---|--:|--:|
| region, local | 2,046 | 909 |
| region, local, returns after the collection | 523 | 264 |
| region, offload | 5,887 | 1,744 |
| region, offload, returns after the collection | 1,521 | 504 |
| main region | 272,407 | 69,017 |
| main region, returns after nursery 0's collection | 51,382 | 15,368 |
| main region, returns after nursery 1's collection | 54,314 | 16,940 |
| region, local, holding a pointer (the word kept) | 1,235 | 726 |
| region, offload, holding a pointer (the word kept) | 3,679 | 1,410 |
| region beside a stop (snapshot and sweep) | 8,423 | 3,834 |

(The offload pair's counts are `away`'s: with no stop beside them the two
have the same steps.)

**Each rule off:**

| switch | configuration | what fails |
|---|---|---|
| `regionsLetTheEpochPass` off: the code at 58b7f830 | each form whose call returns after a collection | deadlock: the collector's epoch wait needs M's word, M's call waits for the collection |
| `regionsPassUnderAPointer` on, never the code: quiescent while it holds a pointer | each form that holds one | claim 4: the eden is reused, M reads Q through its old body |
| `regionScannedByProxy` off | every form | claim 3: marking stops with Q, on M's stack alone, unmarked. With `terminationCheck` off as well, which lets the run go on, claim 1: Q is freed (`withoutTheProxysScanTheRegionsStackIsLost` sets both) |
| `regionZeroBeforeE` off | every form | holds (probe): the rounds order the return, as for a call of C. The rule is the relocator's: `aRegionsReturnNeedsTheZero` in `RelocationModelTests`, where a region is M1 between `leaveVM` and `enterVM` in a run with no pause |
| none: a region that holds a pointer and returns after the collection | local | deadlock: such a region still holds collections up |
| none: a region that returns after a stop | beside a stop | deadlock: a stop waits for a region. The code's too, and not changed |

**What the check cannot see.** That a user holds no pointer is an input
here (`through` is nil), not a result; it is read from the code
(`blocking-epoch.md`). Nor can it see an oop that a user holds where no scan
reaches, in a Swift array for instance: the model's Q is always named by M's
stack, which the proxy scans. `foreignResolve` held such oops, and the
review's first reading found it, not the model. And what a quiescent region
that holds nothing may not do afterwards is not shown by claim 4 in these
forms: with `epochRule` off they hold as well, since after the region the
rounds order M's loads
(`~/kajo-scratch/blocking-epoch/model/each-rule-off.txt`, every form with
each rule off; the forms that hold nothing see the proxy's scan, the region's
own word and, in all the offload ones but "main region, returns after nursery
0's collection", `waitersAreQuiescent`, and are blind to the barrier, termination and new-half rules, which the older configurations
hold). Not modelled: what the host does in the call (one that comes back
into the VM on the same worker), and `--young stw`, where a region has no
mutex step and no rounds and only the relocator reads the word.

| model | code | broken variant |
|---|---|---|
| `region`, `regionsLetTheEpochPass` | `blockingBegin`, `blockingEnd` with `holdsBody: false` | `YoungTestSwitches.regionKeepsEpoch` |
| `region` with `through` | the same with `holdsBody: true` (primitive 39) | `YoungTestSwitches.epochRule` |
| `regionZeroBeforeE` | `epochWake` in `blockingEnd` | `YoungTestSwitches.regionBackSkipsZero` |
