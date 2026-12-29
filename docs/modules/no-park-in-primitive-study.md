# An allocation that never parks inside a primitive: a measured study

## Status

Brief, 2026-12-29, by the main session. Asked by the owner on
2026-12-27 (`docs/modules/size-read-before-allocation.md`, "Open
questions", "Answered by the owner"): way A was built first (decisions
159 and 160: a primitive whose allocation parked, or whose poll found
an object changed, starts over), "then B as a measured study (memory
for each worker, the pauses) before any design, with C as the other
way if the reserve costs too much". **A study: it changes nothing
under `Sources/`, `lower/` or `Tests/` on master.** Its counters live
in a scratch tree; what it commits is "As measured" in this file. It
ends in a recommendation for the owner, who decides whether anything
is designed.

## What it is

The cause of decisions 156 and 159 is one fact: a worker can park for
another worker's stop while it is inside a primitive, in the slow way
of an allocation or in a poll between chunks of a long object. That
stop may move, exchange or reshape objects, and what the primitive
read before it is then untrue. Way A answers each consequence: what a
worker keeps is a root of every stop (156), a primitive that parked
starts over (159, 160).

Two ways would remove the cause instead:

 - **B, no park inside a primitive's allocation.** Each worker's eden
   keeps a reserve. An allocation that meets a full eden inside a
   primitive is served from the reserve and asks for a collection,
   which runs at the next bytecode boundary, where the interpreter
   holds nothing it read from the heap.
 - **C, two kinds of stop.** A collection may stop a worker anywhere
   it parks today. A stop that changes what objects are (`become:`, a
   class change, an install) waits until every worker is between
   bytecodes.

Neither is prototyped or measured. Neither is known to pay: A is
built, holds its rows (SAFE-18 to SAFE-23) and costs about 1% on two
interpreted rows. The study says with numbers what B and C would cost,
what each would let the VM delete or would close that A leaves open,
and whether either is worth a design.

## The rule, written before the numbers

The recommendation follows this rule; the build agent does not change
it after it has seen a number. A number the rule needs and the study
cannot get is said as missing, and then the recommendation is "not
decided", not a guess.

 1. **B is recommended for a design only if all four hold.**
    a. A reserve of at most one eighth of a worker's eden serves, with
       no wait, at least 999 of every 1000 slow ways that begin inside
       a primitive, in every workload of part 2.
    b. The slow ways it does not serve (an object too large for eden,
       the old space's ways, the entry table empty, a primitive that
       makes more young objects than the reserve holds) can be named
       as a closed list, and for each it is said what happens instead.
    c. It lets the VM delete or simplify something concrete that A
       needs (named by file and function), or it closes something A
       leaves open (the list under "What A leaves open"), and what it
       deletes or closes is more than what it adds, counted in rules
       of `docs/INVARIANTS.md` and in places a later primitive's
       author must think about.
    d. Nothing is added to the fast way of an allocation, in the
       interpreter or in compiled code (argued from the code; no
       timing is asked of a study).
 2. **C is recommended for a design only if** the longest time a stop
    of the second kind would wait for every worker to be between
    bytecodes is bounded by something the VM controls (not by a
    program's primitive or a call of C), and that bound is at most
    10 ms in every workload of part 2; and 1c holds for it.
 3. **Otherwise the recommendation is: stay with A**, and the study
    names which of the things A leaves open deserve a module of their
    own.

## What A leaves open

From decisions 159 and 160; the study checks each against B and C.

 - The rounds of a primitive that starts over have no bound in two
   cases (SAFE-20): the pending table full; several old objects made
   by one call.
 - A call that keeps starting over because another Process keeps
   exchanging its object is neither preempted nor ended (SAFE-20).
 - 38 fails after a change in a poll (it has written into its
   receiver); 134 takes a small needle of the same class, count and
   hash for the same one (SAFE-23).
 - A primitive that has had an effect goes on with what it read
   (`goingOn`, SAFE-21): by reading that every such primitive says so.
 - The debug check that no primitive keeps a size across a park
   (SAFE-22) does not run in a release build.
 - About 1% on the interpreted `basicNew` and `shallowCopy`.
 - The next primitive's author must know all of this.

## Starting positions

Written from reading, by the main session; briefs written that way have
had positions wrong three times (decisions 157, 159, 160). Part 1 makes
or refutes each, and says so under "As measured".

 1. The waits of the young slow way (`allocateYoungSlow`,
    `Sources/KajoVM/Nursery/YoungAllocation.swift`) are: the worker's
    own young collection (`collectOwnNursery`, local or handed to the
    collector thread), the two stalls for the collector (entries,
    promotion), and its own stop (`stopWorld`), before which it may
    park for another's. An object over the eden's large limit goes to
    `allocateOld`, which has waits of its own. B as described serves
    only the first and the last of these, and only for objects that
    fit the eden.
 2. A primitive parks in two other places B does not touch: the polls
    of a long byte or pointer object (`byteWorkPoll`), and whatever a
    primitive that calls C or the host does around its call. So with B
    alone the start-over of decision 160 stays, and so does every
    root of decision 156 that those parks need.
 3. The interpreter's own allocations (a closure, a temp vector, a
    Context, a message not understood) wait at a bytecode and are
    sound today (part 1 of decision 159, position 7). Compiled code's
    inline allocation has no wait; a full eden there goes through the
    VM.
 4. Parks inside the slow way are rare: the kernel's tests parked 0
    times in about 2400 slow ways, the `alloc` kernel with eight
    workers 18 times in 8350 (decision 159, position 9).
 5. "The next bytecode boundary" is, for a primitive, its return to
    the interpreter or to compiled code; how soon that is after a full
    eden is not bounded for a primitive that copies a long object or
    calls C.
 6. For C: a worker away in C touches no heap object and can count as
    between bytecodes; a worker in a long polled primitive cannot,
    until the primitive ends, so the wait of a stop of the second kind
    is bounded by the longest primitive, which a program chooses.

## Parts

 1. **The positions**, each made or refuted from the code, with the
    line. A table of every place a worker can park while a primitive
    runs (the slow ways, the polls, the calls), and for each: what B
    would do there, what C would do there, what A does today.
 2. **The counts**, in a scratch tree (a clone of master's head in
    `~/kajo-scratch/no-park-study/tree/`, release, the counters behind
    no switch; nothing of it is committed). Workloads: the kernel's
    tests as the gate runs them and with four and eight workers; the
    `alloc` and `oldheap` kernels with eight workers; the Sample app's
    headless run if one exists that allocates (say which); each three
    times. For each:
    - the slow ways that begin inside a primitive, by which wait they
      met, and how many parked for another worker's stop;
    - for a primitive call that met a full eden: the young bytes and
      the entries it allocated from that moment to its return (the
      largest, and the 99.9th of 100 where there are enough), by
      primitive number: this is the reserve B needs;
    - the time from a full eden inside a primitive to that primitive's
      return (the delay of B's collection), the largest and the same
      percentile;
    - the time a worker spends inside one primitive that can park (the
      wait of C's second kind of stop), the largest, by primitive
      number, with the workers away in C counted apart;
    - how often decision 159's and 160's start-over ran
      (`primitivesStartedOver`) and the most rounds.
    A count that is 0 is said with how many chances it had. Every
    number names its file.
 3. **The memory**: the reserve part 2 gives, times the nurseries a VM
    has (say how many a VM with N workers and C calls has, from the
    code), against the eden's size on the Mac and on the phone
    (`NurseryConfig`, and what the shells set); what a reserve does to
    how often a worker collects.
 4. **What each way would delete, keep and add**, by file and function
    and by row of `docs/INVARIANTS.md`: for B alone, for C alone, for
    both. No code: a table, each line with its reason.
 5. **The recommendation**, by the rule above, with what is missing
    said as missing.

## What is not asked

 - No design of B or C, no prototype of a reserve or of a second kind
   of stop, no change to a model. If a number can only be had from a
   prototype, say so and stop there.
 - No timing of the fast way; no cost rule.
 - Nothing about `become:` in release images (the owner: it stays),
   nor a heap for each worker.

## Checks

A study's hand-back is read by the main session against its files. No
review agent and no gate: nothing of the product changes. The docs
check (`just check --only check-tier-test`) is the main session's.

## Open questions

For the owner, after the numbers: whether to design what the rule
recommends. If the rule says "stay with A", which of the open things
above gets a module.
