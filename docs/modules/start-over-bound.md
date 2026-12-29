# A primitive that starts over ends: the rounds get a bound

## Status

Brief, 2026-12-29, by the main session. Asked by the owner on 2026-12-29
(a question dialog after decision 161: the rounds with no bound are
fixed "after the lookup work"). Item 2 of `docs/OPEN.md`, "Next, in
order". Parts 1 to 3 are built ("As measured", "As built")
and were reviewed twice ("After the review", "After the second review"); the
gates are green ("The heavy checks") and **the cost rule is not met**: two rows.
Recorded: decision 163.

## What it is

A primitive whose allocation parked for another worker's stop answers no
object and is run again from its top (decision 159, row SAFE-19;
`Sources/KajoVM/Workers/StartOver.swift`). That it ends is row SAFE-20:
the next round needs no wait for the same object. A young one finds the
room; an old one is offered to the next round (`startOver(offering:)`,
`takeOffer`), held as a pending root marked as being built.

SAFE-20 says where that does not hold, and the code's head comment says
why:

 - **The pending table is full.** `registerPending` answers -1, nothing
   is offered, the old object of the round is garbage. In a heap with
   room for one such object each round waits for the collector to free
   the last round's, and parks in its stops.
 - **One call makes several old objects** (a structure's call in a VM
   with no nursery, `foreignMakeAhead`). There is one offer; the slow
   allocation of the next object ends it (`beginAllocationRound` calls
   `withdrawOffer`).

In both a correct program on a nearly full heap can stay in its rounds
for good. Neither was seen in a run (decision 161: no workload filled
the old space or the pending table). Between its rounds the Process is
neither preempted nor terminated.

## The rule, written before the numbers

The build agent does not change it after a number is seen.

 1. **Each case is made before it is fixed.** A test makes the case on
    the starting commit and shows the rounds going on: the count of
    rounds (`Worker.startOver.rounds`, the counter
    `primitivesStartedOver`) passes a number far above anything the
    fixed product needs, counted in rounds and never by a clock. A case
    that cannot be made in a test is said, with what was tried, and the
    agent stops and hands back: nothing is built for it on a guess.
 2. **The bound is a number of the call, said before it is tested.**
    After the module, a call that starts over because its allocations
    parked runs at most as many rounds as part 1's reading of the code
    gives for it (expected: one round more than the allocations it
    makes; the agent says the number it can hold and why). The test of
    rule 1 then ends within that number, with the table full and with
    several old objects, and prints the rounds.
 3. **The model first.** What holds an offered object is a root: the
    collectors mark and move through it, a relocation rewrites it, a
    save and the walks of 167 to 170 do not answer it. The change
    starts in the model that has a worker's roots and the pending table
    (part 1 says which; if none has them, the smallest addition to the
    young collection's or the relocation's model), with broken variants
    there: the root not scanned, the root not rewritten, an offer
    answered by a walk. `docs/models/` changes in the same commit.
 4. **Nothing is refused and nothing fails that did not before.** No
    primitive gains a failure, `become:` is unchanged, and a primitive
    that has had an effect is still not run twice (SAFE-21).
 5. **The cost.** `interpret` and the fast way of an allocation have no
    instruction more (the disassembly, `just arc-check`). Decision
    159's three programs (the loop, `basicNew`, `shallowCopy`),
    interpreted and `--jit hot`, read at most 1.01 of the starting
    commit; a young collection row and a full collection with four
    workers at most 1.02 (a root more to scan for each worker). Aligned
    builds, the start again as control, a round void when its control
    leaves 0.99 to 1.01, seven valid rounds, the rule file older than
    its table. A row over its bound: stop and hand back. No bound is
    written after a number.
 6. **Memory**: at most 64 bytes more a worker. More: say why and stop.

**A row added on 2026-12-29 by the main session after the review, before any
reading of it.** None of rule 5's programs calls C. `R4i` of decision 155's
cost programs: a structure of four Int64 as the result, one field read
(`costR4i:with:`, in
`~/kajo-scratch/ffi/structures-build/cost/st2/UndefinedObject.extension.st`),
interpreted, at most 1.02 of 935a2433, with the control and the rounds of
rule 5.

## Starting positions

Written from reading, by the main session. Briefs written so have had
positions wrong five times; part 1 makes or refutes each before
anything is built.

 1. The offer is one index into the VM's pending table
    (`StartOverWords.offered`, `registerPending(building: true)`); the
    table is shared, under `pendingLock`, of `config.pendingCapacity`
    entries, and serves external semaphores and requests too.
 2. Every word of `StartOverWords` is written and read by its worker's
    own thread alone. A root of the worker's own (a few words in the
    worker, scanned where the worker's other roots are) would need no
    lock and no table, and could never be full.
 3. The collectors, the relocation, the forwarding of `become:`, the
    image's save and the instance walks each read the pending table in
    one place, and a worker's own roots in one place each.
 4. A call makes more than one old object only in the structures' calls
    and only in a VM with no nursery or for objects too large for an
    eden. How many at most is a number of the code.
 5. A young allocation that parked needs no offer: the round after it
    finds room on the fast way.
 6. A round that starts over because a poll found a change (SAFE-23)
    needs another Process's exchange each time. That is not this
    module's; it is said in the row as it is.

## Parts

 1. **As measured, before any change under `Sources/`.** The six
    positions, each held or not, with its line. The two cases made as
    tests on the starting commit (rule 1), with a small pending
    capacity and a small heap; what the rounds read. The number of
    rule 2 for each primitive that makes more than one object. Whether
    a termination or a preemption could be taken between two rounds
    with what exists (the send made again at its bytecode): said, with
    what it would need; not built here. Written under "As measured"
    and committed, the brief's file alone.
 2. **The model** (rule 3), its broken variants failing, committed
    before the product.
 3. **The product**, tests first: the tests of part 1 now end within
    their number; a broken variant behind a test switch for each new
    rule; SAFE-20 rewritten to what holds, in the same commit.
 4. After the review: the heavy checks and the cost rule's readings.

## What is not asked

 - No reserve in an eden and no change of objects that waits for
   bytecode boundaries (decision 161).
 - No bound for the rounds of SAFE-23, no exact compare of 134's small
   needle.
 - No preemption or termination between rounds: part 1 says what it
   would take, and that is a decision.
 - No change to what a pending root is for its other users.

## Checks

Before the review (step 4a of `docs/PROCESS.md`): the model's tests; the
new tests alone, debug and release, each against its switch, and once
under the sanitizer's build with twelve busy loops beside them; the
suites of decisions 159 and 160 once, debug. After the review's
findings are fixed, on the final commit: `just check` with what the
diff owes (`arc-check` among them) and the gates a protocol owes
(`docs/GATES.md`: `seeded`, `model-check`, `soak`; `tsan-load` too if
it can end before 23:30, else it is the night's), then the cost rule's
readings. `linux` is the main session's.

## Open questions

None at the start.

## As measured

2026-12-29, by the build agent, on 935a2433 (its product code is 77aca410's)
with the test alone: `Tests/KajoCompilerTests/StartOverBoundTests.swift`, kept
as `part1/start-test.patch`. Files are under
`~/kajo-scratch/start-over-bound/`. No hook was added: the one before an
allocation's wait (`beforeAllocationWait`) is enough.

### The cases

**How a nearly full heap is made.** At every wait of an allocation the
worker is held until a stop of the test is asked for. That stop collects and
sets the soft limit so that old space has a fixed number of free blocks and no
room in a block in use, as when other Processes had filled the rest. So the
allocation that waited gets its object and nothing is left for another. **A
call goes on when it has started over 1000 times**, a number named before the
first run; there the limit is lifted, and the call ends.

Rounds after the first, debug (`part1/start-debug-8.txt`); release read the
same (`part1/start-release-1.txt`, but for the last row, whose text was then
50 bytes shorter and whose Symbol did not wait):

| The call | An entry left in the table | The table full |
|---|--:|--:|
| `Array new: 10000` (three blocks), no nursery | 1 | **goes on** |
| the same, nursery of 64 KiB | 1 | **goes on** |
| the same with no stop of the test, beside the collector alone | 1 | **goes on** |
| a structure's call that makes 3841 objects, no nursery | **goes on** | |
| the same, nursery of 64 KiB, both young modes | **goes on** | |
| an event with a text of 80 000 bytes (154), no nursery | **goes on** | **goes on** |
| the same, nursery of 64 KiB | 1 | **goes on** |
| `asSymbol` that makes a bucket and a Symbol, no nursery | 2 | **goes on** |

Both cases of SAFE-20 stand. Three things are worse than the brief has them:

- **The full table needs no other Process.** A background worker that finds
  no room waits for the collector and parks in the collector's own stops. One
  Process that makes one large Array after another, in a heap with room for
  one, went on by itself.
- **The structure's call goes on with a nursery too**, when its objects are
  more than an eden: a young object that parked is not placed, and the round
  after it makes all of them again.
- **There is a third case**: a text and then an Array (154, and by reading
  160), in a VM with no nursery.

### The positions

| | | |
|---|---|---|
| 1 | holds | `registerPending` (`Processes/External.swift`) takes one of `pendingCapacity` entries under `pendingLock`; `StartOverWords.offered` is its index |
| 2 | holds | every word is the worker's own; the one read from outside is `mostRounds`, by tests, in a stop. The entry it names in the table is what the collectors read. A word of the worker's that a stop reads is what `kept` and `held` are (`Workers/KeptWord.swift`) |
| 3 | holds, but **a relocation rewrites no root**: an oop names an entry and a relocation moves bodies. What rewrites roots is a forwarding stop, and the product forwards methods only | the table: `gatherRoots`, `globalRoots` (`YoungCollection/Collect.swift`), `forwardPendingRoots`, `pendingBuildingObjects`. A worker's own words: `appendKept` (in `gatherRoots`), `scanOwnStack` (`YoungCollection/Rounds.swift`), `forwardKept`. The marker's roots are a stop's. A save has no reader of its own and meets no offer: it runs when every other Process is between bytecodes |
| 4 | **does not hold** | also 154 and 160 (a text, an Array) and 129 (a bucket, a Symbol). The structures' calls are not limited to a VM with no nursery (above) |
| 5 | **holds for one object, not for several** that are more than an eden | `allocateYoungSlow` asks for the room again just before it starts over, and nothing else uses the eden before the next round |
| 6 | holds | `startOverAfterPoll` |

The design stands on 2 and 3, and they hold.

### The number

From the code. A call that starts over because its allocations parked runs
at most this many rounds, the first one counted:

| | On 935a2433, table not full | The number to hold |
|---|---|--:|
| every primitive that makes one object | 2 | 2 |
| 154, 160: a text, an Array of 2 or 4 | no number | 2 |
| a structure's call: an Array and at most 4095 objects (`Header.maxSlots`; `foreignStructureLayouts` refuses more) | no number | 2 |
| 129: a bucket (or the wait of a full one), a Symbol | 3 | 3 |

One more for each time another Process changed what the call reads between
two rounds: the class or the object exchanged or reshaped, a bucket filled by
others' Symbols, a Process more for 162. Those are not bounded, as SAFE-23's
are not.

**How each is held.**

- The offer is a word of the worker's own, a root as `kept` is. It takes the
  place of the index: no byte more for a worker. It cannot be full.
- 154 and 160: the Array has a fixed count, read from nothing a stop changes,
  so its allocation goes on (`goingOn`), as one after an effect does.
- A structure's call goes on through all of its allocations, and only then,
  when one of them parked, starts over **once** with the Array of all of them
  offered. The next round takes that Array, looks at each object in it, and
  makes only what no longer fits a class. It cannot simply go on without a
  second round: what the primitive read before (176's Array of arguments,
  the binding) may be another after the park.
- 129 needs nothing new: a bucket that was made is in the table, so the next
  round needs only the Symbol.

### A termination or a preemption between rounds

What exists nearly does it. Primitives 27 and 150 make their send again at
its bytecode: `requeueCurrent` with the pc less `sendLength`, the registers as
the send left them, and it ends a Process with a terminate request instead. A
primitive between two rounds has had no effect, so `primitiveAgain` could do
the same. Not built. By reading, it would need:

- for **a termination**: a look at the terminate request between rounds
  (`terminatePendingLocked`, under the scheduler lock, when the worker's
  attention word is set), the offer withdrawn, and `primitiveSend`'s way out
  for a suspended Process, which is there;
- for **a preemption**, the bound besides: the offer belongs to the worker and
  the Process may go on on another, so it would be lost, and a Process
  preempted in each second round would make its object again for good. It
  would have to move to the Process's record (one more root), or a preemption
  come only after a round that lost nothing;
- a rule for a primitive reached by `perform:`, whose arguments have been
  moved over the selector: the bytecode cannot be sent again as it is. 27 and
  150 have the same question; it was not followed;
- a change to what a program sees: a send that is made again looks its method
  up again.

With the number above a call is 2 or 3 rounds, so what stays without a bound
is SAFE-23's rounds and the changes of others.

## As built

2026-12-29, by the build agent. The model first (`docs/models/
young-collection.md`, "what a worker offers"), then the code. Files are in
`~/kajo-scratch/start-over-bound/build/`.

**The offer is a word of the worker's own** (`StartOverWords.offered`), the
object itself in place of an index into the pending table: no byte more for a
worker. It is read where the kept and the held word are:

| the model | the code | broken variant |
|---|---|---|
| `offer`'s first step, its last | `startOver(offering:)`, `takeOffer` (`Workers/StartOver.swift`) | `oldNotOffered` |
| `stopReadsOffered` | `appendKept` in `gatherRoots` | `stopIgnoresOffered` |
| `roundReadsOffered` | `scanOwnStack` | `roundIgnoresOffered` |
| `forwardRewritesOffered` | `forwardKept` in `forwardPendingRoots` | `forwardLeavesOffered` |
| `walkSkipsOffered` | `pendingBuildingObjects` | `walkSeesOffered` |

An offer still ends where a slow allocation begins. What a pending root is for
its other users did not change.

**A call that makes several objects** does not start over for each
(`eachStartsOver` is the old way):

- A structure's call (`foreignMakeAhead`) goes on after a park, and reads an
  address class's slot count again when it changed. When all are made and one
  had parked it starts over once, the Array offered. The next round takes it,
  and makes again each object that is not what the call asks for
  (`foreignFitsAhead`; `aheadNotChecked` takes them unseen, and a field too
  large for a SmallInteger comes back nil).
- 154 and 160: the Array's allocation goes on (`arrayHolding`).

**A number made ahead is written with checked stores now** (`foreignFill`). By
reading, not shown by a run: the store it used is for an object nobody else
can have moved, and these are held across the call of C, as before, and now
across the waits of the allocations after them too. A small old one can be
relocating.

**The rounds**, each case as in "As measured" (`debug-5.txt`): 1 after the
first in all of them, with the table full too, and 2 for 129. Nothing that
answered before fails now. The rows are SAFE-20, rewritten, and SAFE-24.

**The disassembly** against 935a2433, release `kajo` (`disassembly.txt`):
`interpret`, `primitiveSend`, `primBasicNew`, `allocateYoungSlow` and
`doesNotUnderstand` are the same, instruction for instruction. 44 of 5877
functions differ. A stop's roots and a round's stack scan read one word more
for each worker.

**Seen beside it, not this module's.** `anAnswerOfCBesideARedefinition`
(`SizeReadForeignTests`), its case `smallAddresses`, fails in a debug build
**on 935a2433 too, 8 of 8 there and 8 of 8 here** (`small/start.sum`,
`small/now.sum`): "the order was not made". Each time round its loop allocates
the same sizes, so the same object meets every full eden, and it is never the
address. With garbage of scattered sizes in the loop, as the case beside it
has, it passes 3 of 3 on both (`small/start-scatter.sum`,
`small/now-scatter.sum`; the line is `small/scatter.patch`), committed since.

### After the review

2026-12-29. The review read 935a2433 to 8258620f. The offered word was right.
Two faults were in `foreignMakeAhead`, both from going on after a park.

**An instance that did not fit its class.** The Array parked, the structure's
class got a variable in that stop, and the instance was made next with the
plan's count: `classChanged` compares with the format at its own start, and
that was the new one. The class's next change was refused. Now, when the worker
parked since the last look, the layouts are compared (`foreignStructuresCurrent`)
before each instance, with no wait between, and the call starts over when they
differ. That is one comparison for all the counts of the plan, and it covers a
removed class. The numbers and the Array have a size nothing changes.
A structure's call makes its instances by `allocateCounted`, and a debug build
reports there a count not looked at since the last one, which the check
of SAFE-22 did not see. Switch `plannedNotLooked`; test
`aClassThatChangesInAParkOfTheMaking`, a class that got a variable and one that
was removed.

**Another Process could find the Array.** Until this module a park threw it
away; now it is used after. The walks leave out the worker's own slot for it,
and the pending root when there is no slot, from the making to the call's end,
so also while C runs. The cells its tail held were read back and trusted; they
are kept in the call's own memory now. That has no broken variant: nothing
reads them back, and between their check and their use the worker does not park.
Switch `walkSeesAhead`; test `noWalkAnswersTheArrayBeingMade`, for both ways.

**The number stored raw after C** is a fault older than the module, by reading
until now. It is shown: a number old by a collection while C held the call,
its body copied and its entry not switched, lost C's value
(`aNumberMadeAheadMovesWhileCHolds`, switch `aheadStoredRaw`). One checked store
of the word in place of eight.

**The smaller points.** 160 asks for the registration again after the Array's
wait (without it the replaced Semaphore's Process got the request:
`build/r2-160-before.txt`; there is no switch for it). The stop verifier reports an offer left when a
worker leaves the VM. A case of the suite that does not end tells its Process
to end and finishes its VM (`aLoopThatDoesNotEndIsTerminated`), and the case beside
the collector fails when nothing parked. The red test above is repaired
(569b2c0b).

### After the second review

2026-12-29. It read 8258620f to 3913ed04 and found both faults closed.

- **The debug check went blind after an address was made ahead**:
  `allocateInstanceNow` said for the whole primitive that sizes were read. It
  reads its own count as it allocates and says nothing now; the check is
  `foreignMakeAhead`'s alone. Case `nested` of
  `aClassThatChangesInAParkOfTheMaking`: an address, then a nested structure.
- **A class removed by the primitive alone** (`primRemoveClass:as:`) kept its
  layout and its variable count, so the look passed. The look compares the
  VM's own format of the class as well: not sealed, and the count. One
  table read a class, at each look. Case `removeRaw`.
- The cases of a removed class count its instances, 0, and 1 with the look left
  out, in a release build too.
- `ForeignFieldCells` holds a pointer and is `@safe` as `ForeignArena` is. The
  gate had not said so: it counted warnings by a pattern that the toolchain's
  colour codes break. It reads past them now (`scripts/plain-log.sh`), and a
  clean build of 3913ed04 counts that one warning and no other.

### The heavy checks

2026-12-29, on 7bd43126, the last commit with a product or script file (the
third reading found no fault in the product lines). Files are in
`~/kajo-scratch/start-over-bound/gates/`.

**The cost rule is not met** (`cost/rule.txt`, written before the builds;
`cost/raw.txt`, `cost/table.txt`, `cost/by-round.txt`). Aligned release,
935a2433 against 7bd43126, medians of the first seven valid rounds of 14:

| Row | Start, ms | Control / start | Final / start | Bound | |
|---|--:|--:|--:|--:|---|
| the loop, interpreted | 7728.9 | 1.0019 | 1.0001 | 1.01 | met |
| the loop, hot JIT | 986.8 | 0.9998 | 1.0005 | 1.01 | met |
| `basicNew`, interpreted | 6938.2 | 0.9998 | 0.9992 | 1.01 | met |
| `basicNew`, hot JIT | 2914.9 | 0.9993 | 0.9995 | 1.01 | met |
| `shallowCopy`, interpreted | 4514.6 | 1.0007 | 0.9941 | 1.01 | met |
| `shallowCopy`, hot JIT | 3961.2 | 1.0007 | 0.9993 | 1.01 | met |
| young collections (`survivors30`, a nursery of 256 KiB) | 1939.0 | 0.9975 | 0.9999 | 1.02 | met |
| 5000 full collections, four workers | 3239.3 | 0.9975 | **1.0303** | 1.02 | **not met** |
| a structure of four Int64 as the result (`R4i`) | 2057.2 | 0.9971 | **1.0507** | 1.02 | **not read**: 5 valid rounds of 14 |

`R4i` lacks its seven rounds, but the final commit was slower in every one of
the 14, and it runs 4.0 percent more instructions, 156 a call. The full
collections run 0.2 percent more instructions. No cause was followed for
either, nothing was run again and nothing was changed for them.

**The gates**, each rc=0: `check-tier-test` 41 s, `clean-build` 20 (its last
line: `gate check: warnings=0 errors=0`), `swift-test` 766, `kernel-test` 153,
`jit-default` 157, `ios-check` 23, `arc-check` 141, `golden` 29, `model-check`
63, `seeded` 309, `soak` 584, `tsan-load` 10584 with no report. No expected
result moved.

**`tsan-load` used 0.98 of its bound of 10800 s**; the night before it took
8242. Its longest shard is the calling-C suites, one at a time, 9637 s; this
module's `StructureMakingTests` is 301 of them. `StartOverBoundTests` runs beside
them. A wait of decision 159's suite, `sizeRead.inside`, read 113 of 120 s.

**The disassembly** (`disassembly.txt`, the same two builds): `interpret`,
`primitiveSend`, `primBasicNew`, `Machine.allocate`, `allocateBytes`,
`allocateYoungSlow` and a call of C with no structure (`foreignCall`,
`foreignCallLookingUp`, `foreignAcross`) are the same, instruction for
instruction. `leaveVM` runs two more, a load and a branch, when nothing is
offered. `foreignStructuresCurrent` is 119 instructions where it was 104.

Not run: `linux`, `apps`, `new-check`, any device, the dmg.
