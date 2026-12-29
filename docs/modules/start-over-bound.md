# A primitive that starts over ends: the rounds get a bound

## Status

Brief, 2026-12-29, by the main session. Asked by the owner on 2026-12-29
(a question dialog after decision 161: the rounds with no bound are
fixed "after the lookup work"). Item 2 of `docs/OPEN.md`, "Next, in
order". Not built.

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
