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
is designed. Measured on 2026-12-29 ("As measured"): by the rule, stay
with A. Recorded: `docs/decisions/161-no-park-in-primitive-study.md`.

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

## As measured

2026-12-29, 09:20 to about 09:45, by the build agent, on 52ffe817 (its
product code is 126fc0d5's). Files named here are under
`~/kajo-scratch/no-park-study/`. The counters are `counters.patch`, in the
scratch clone `tree/`; nothing of them is on master. Release build, Swift
6.4.4, the Mac mini (`tools.txt`, `binary.txt`).

**By the rule: stay with A.** B fails 1a as it is written, and 1c however
1a is read. C fails 2: the wait has no bound the VM controls, and 19.2 ms
was measured where the rule allows 10.

### The positions

| | Result | From the code |
|---|---|---|
| 1 | **holds in part** | The waits are more, and the last one is not what the position says. In the product's young mode a full eden always goes to `collectOwnNursery` (`Nursery/YoungAllocation.swift:122`), which has five waits inside: the previous collection of a nursery in halves (`YoungCollection/Owner.swift:40`), the opening, while a stop is asked for or wanted (`Collect.swift:40`), a stall for promotion of its own (`Owner.swift:101`), the reserve's scavenge (`:120`), the initial mark after it (`:243`). The promotion stall of `allocateYoungSlow` (`:155`) and its own stop for a full eden (`:174`) are the stop-the-world mode's. In the product `:174` is met only with the entry table empty or a stress flag, so **B serves the first wait only**, and a reserve must hold entries as well as bytes. An object over `largeLimit` (8192 bytes) goes old: holds |
| 2 | **holds, and there are more** | The position leaves out: a primitive's own stop, which parks for another's first (`Workers/Safepoint.swift:528`): 8, 11, 12, 35, 97, 98, 142, 143, 145 to 147, 163, 167 to 170; the old space's waits (`Interpreter/InterpreterState.swift:271`); a Symbol's bucket at its largest (`ObjectModel/Strings.swift:286`); the cycle a large allocation starts (`ObjectMemory/LargeObjects.swift:235` on). A call of C does not park: stops run while it is away, and it waits at the door |
| 3 | **holds** | Closures, temp vectors, Contexts and the Message of a send nothing understands allocate at a bytecode (`ObjectModel/Closures.swift:32`, `:55`, `Frames.swift:93`, `Send.swift:473`, `:484`). Compiled code's `alloc_young` (`lower/src/lib.rs:2119`) has no wait: a full eden goes to `slow`, which is `k_prim` for 3 and 4 (`:2239`) and so `primitiveSend` |
| 4 | **holds** | Part 2: 0 of about 1900 slow ways inside a primitive in each of 18 runs of the kernel's tests, 3 to 18 of about 8350 in `alloc` |
| 5 | **holds for one case only** | An object the reserve serves has at most 8192 bytes, so what fills it is short, and a long copy follows only a large object, which B does not serve. The exception: a call of C with a structure makes its objects before C is called (`Foreign/ForeignStructures.swift:757`, C at `:812`), so the collection would wait for C. Measured: at most 3.0 µs (part 2) |
| 6 | **holds, with two conditions it does not name** | A worker away can count as between bytecodes only because the code after the door reads the objects again (`foreignBuffersBack`, `allocateInstanceNow`); that rule stays under C. A worker in a blocking region (the host called: 29, 150, 164; a save's write: 142; a library opened: 174) is not away: every stop waits for it today (`Safepoint.swift:566` does not subtract it) and C's would. The bound is the longest primitive, which a program chooses: holds |

Three things C needs that the brief does not have, from the code. The worker
that asks for a second kind of stop is itself inside a primitive (8, 97, 143,
146): two that ask at once wait for each other unless one that asks counts as
between bytecodes. Collections must go on while such a stop is waited for: a
primitive that waits for one never ends otherwise, and today a background
worker opens none while a stop is wanted (`Collect.swift:40`). And a
primitive stalled for the collector is waited for as long as a marking cycle
takes.

Where a worker can park, or other stops can run, while a primitive runs:

| Place | What A does | B | C |
|---|---|---|---|
| Young slow way, eden full (`YoungAllocation.swift:122`) | places nothing, starts over | **served from the reserve, no wait** | parks for a collection only; goes on |
| Young slow way, table empty (`:133`, `:174`) | the same | as A, unless the reserve holds an entry | the same |
| `allocateOld`, `allocateLarge` (`InterpreterState.swift:271`, `:249`): the stall, the own stop, the zeroing's polls, the cycle's start | the object is offered, starts over | as A | goes on; the change waits for a stall too |
| 129: the Symbol, the bucket, a bucket at its largest (`Strings.swift:203`, `:247`, `:286`) | starts over | as A | goes on |
| Polls: 96, 120 to 123, 126, 127, 130, 131, 134 (`byteWorkPoll`, `LongBytes.swift:91`) | compares, starts over | as A | no change can come; the polls stay for collections |
| Polls of 38 (`Relocation/Hazard.swift:129`, `LongBytes.swift`) | compares, fails | as A | as the row above |
| Allocations after an effect (`goingOn`, 18 sites) | goes on, or reads the count again | as A for a large answer; a small one no longer parks | goes on; nothing to say |
| The primitive's own stop (`Safepoint.swift:514`, `retry: true`) | checks in the stop (IMG-15) | as A | as A, and the asker must count as between bytecodes |
| Away in C (`Safepoint.swift:107` to `:281`) | reads again after the door | as A | as A |
| Blocking region (`Rounds.swift:366`) | no stop runs in it | as A | the change waits for the host |

### The counts

Three rounds, the workloads in turn (`run.sh`; `runs/<name>-<round>.txt`,
each table made by `table.py` into `table.txt`). `off` is the interpreter,
`hot` the hot JIT, `wN` N background workers. The kernel's tests are run
as the gate names them (`--no-verify --jit off`) but in release, where the
gate's build is debug; with the JIT as well. `tools` is the development
image's 491 tests, added because the Sample's one headless test
(`SampleAppTest`, from a project `kajo new` wrote earlier) makes 2 slow ways
and no full eden: it says nothing. The clock is `mach_absolute_time`, 41.7 ns
a tick.

The slow ways that begin inside a primitive, a run (smallest to largest of
the three rounds; both engines together for the kernel):

| | All | Entries refilled, no wait | Too large for eden | Eden full | Parked | Outside a primitive |
|---|--:|--:|--:|--:|--:|--:|
| kernel, w1 | 1883 to 1887 | 159 to 162 | 1678 | 46 to 47 | 0 | 486 to 490 |
| kernel, w4 | 1904 to 1912 | 180 to 188 | 1679 | 45 | 0 | 514 to 524 |
| kernel, w8 | 1901 to 1914 | 177 to 190 | 1678 to 1679 | 45 to 46 | 0 | 539 to 546 |
| tools, w1 | 2112 | 212 | 1829 | 71 | 0 | 581 |
| `alloc`, w8, off | 8342 to 8346 | 8022 to 8026 | 0 | 320 | 3 to 6 | 1 |
| `alloc`, w8, hot | 8342 to 8378 | 8021 to 8058 | 0 | 320 | 9 to 18 | 1 |
| `oldheap`, w8 | 750 to 752 | 567 to 568 | 0 | 183 to 184 | 0 | 1 |

- **Which wait**: every full eden met the worker's own collection and no
  other. The entry table was empty once (`runs/alloc-hot-w8-3.txt`), a
  stall that parked. Of the large ones five a run polled in their zeroing
  and none waited in another way. Never met: the promotion stall, the old
  space's stall, the reserve's scavenge, a Symbol's bucket at its largest,
  the worker's own stop in a slow way: 0 of 95 161 slow ways inside a
  primitive, 35 705 of them for large objects, in 36 runs.
- **1a.** Read as 1b writes it, a large object is not served: **109 to 123
  of 1000 in the kernel's tests, 134 in tools; 999.9 to 1000 in `alloc`,
  1000 in `oldheap`**. Counting a large object that met no wait and no poll
  as served: 997.3 to 997.6 in the kernel's tests and tools. Counting the
  five polled ones too, none of which parked: 1000. Of the full edens alone
  every one is served.
- **The reserve.** 4058 primitive calls met a full eden (or an empty table)
  in all the runs. From there to its return each made **one** object: at
  most 2056 bytes, the 99.9th 2056, 1 entry. By primitive, the largest: 3,
  2056 bytes; 123, 304; 4, 112; 166, 80; 127, 24. No call in these runs made two; the
  code has some that do (part 3).
- **The delay of B's collection**, from the full eden to the primitive's
  return less the wait itself (read in `allocateYoungSlow` before the wait
  and at the object's placing, and in `primitiveSend` after the primitive):
  largest 3.0 µs, the 99.9th 1.8 µs. With the wait, as A has it: largest
  6.4 ms (`alloc`), 1.25 ms in the kernel's tests. B would move that
  collection, not remove it.
- **The time inside one primitive** that reached a place that may park, less
  the time away in C (`primitiveSend`, before the primitive and after it):

| | Largest, ms | Less its own stops and its parks, ms | Away in C, ms |
|---|---|---|---|
| kernel, all | 163: 221.6 to 224.2 | **122: 19.2 to 19.3; 130: 15.7 to 16.5**; 123: 2.0; 127: 1.3 | 173: 11.6 to 13.0 |
| tools | 163: 274.7 to 275.7; 147: 15.1 once | 122: 19.2 to 19.5; 130: 16.0 to 16.3 | 173: 11.5 to 12.1 |
| `alloc` | 4: 3.9 to 6.4 | 4: 3.7 to 6.3 | none |
| `oldheap` | 3 or 4: 1.8 to 3.3 | the same | none |

  163 frees the obsolete classes and is a stop itself: any stop waits for
  it today. 122 (`hash`) and 130 are polled reads of a long object: no stop
  of today waits for them, C's would. Longest blocking region: 0.3 to 0.5
  ms (174). Longest call that never reached a place to park: 0.9 ms (140).
  The program chooses the length: a byte object may have 2^31 - 1 bytes, and
  `LargeObjectTest`'s have a little over 2^24. If those are the ones read
  here, which was not checked, the largest would take some 2.5 s, by
  arithmetic, not run.
- **How often C's wait would come**: of the 8124 stops of one run of the
  kernel's tests 97, 98, 145, 146, 147, 163 and 8 made 3231, and 143 (a
  method made) 4828 more (`runs/kernel-off-w8-1.txt`).
- **Way A at work**: `primitivesStartedOver` 3 to 18 a run in `alloc`, once
  for each slow way that parked, and never more than one round. 0 in the
  others, where no slow way parked. Primitives parked elsewhere 1 to 9
  times a run in the kernel's tests with 4 and 8 workers, all of them 97
  and 143 before their own stop. No poll parked in any run.

**What the counters cost** (`runs/overhead.txt`, the same program without
them in turn): nothing to see on the kernel's tests and tools (within 2
percent); `alloc` 16 to 19 percent interpreted and 1 to 2 with the JIT;
`oldheap` 36 to 50 percent. They read the clock twice in every call of a
primitive that goes through `primitiveSend`. So the kernels' times above are
of slower mutators; the counts of slow ways do not depend on it.

### The memory

- **How many nurseries**: one for each worker slot, `backgroundWorkers +
  spareWorkers + 2` (`Foreign/ForeignEngine.swift:422`), at most 16. The
  spares are 8 where the VM may call C, fewer past 16. A generated app has 2
  background workers: 4 nurseries, 12 when it calls C. `kajo test` with one
  worker 11, with eight 16 (`workerSlots` in the runs). A shell has 5
  background workers and is handed no C: 7.
- **The eden is the same on the Mac and on the phone**: a nursery of 4 MiB,
  an eden of 3 145 728 bytes (`NurseryConfig`); no host sets another
  (`KajoApp/Application.swift:147` says nothing, the shells' `nursery=`
  defaults to 4096 KB). The main worker's is two halves of 1 572 864.
- **What a reserve must hold**: measured, 2056 bytes and 1 entry. From the
  code, one object of at most 8192 bytes, and for 154, 160 and an address
  answered by C a second small one: 8232 bytes and 2 entries serve every
  primitive but a call of C with structures, whose objects are as many as its
  binding names.
- **Against the eden**: 8232 bytes are 0.26 percent of a worker's eden and
  0.52 of a main worker's half. For 4, 12 and 16 nurseries 33, 99 and 132 KB,
  taken from the edens: no new memory. The rule's limit, one eighth, would
  be 393 216 bytes a nursery: 1.5 MiB for 4 and 6 MiB for 16.
- **How often a worker collects**: more often by the share taken, by
  arithmetic: 0.26 percent (0.53 for the main worker) at 8232 bytes, 14
  percent at one eighth.

So memory is no reason against B.

### What each way deletes, keeps and adds

| | B alone | C alone | Both |
|---|---|---|---|
| `Workers/StartOver.swift` | **stays whole**: the old space's ways and the polls use every part of it | goes, 345 lines, with `primitiveAgain` and the test in `primitiveSend` | goes |
| `allocateYoungSlow`'s `beginAllocationRound`, `mustStartOver`, `classChanged` | stay: the reserve can run out and the table can be empty | go | go |
| `goingOn` (18 sites), `allocateInstanceNow` | stay: an answer over 8192 bytes goes old | go | go |
| `BodySeen`, 134's hash, `readChangedInPoll` | stay | go | go |
| `Worker.kept`, `Worker.held` (SAFE-18) | stay: `allocateOld`, and allocations at a bytecode | stay: collections still come inside | stay |
| SAFE-19 to SAFE-23 | all stay | **all five go** | go |
| SAFE-7, SAFE-8, IMG-15 | stay | stay | stay |
| Rules added | **two**: the reserve is whole when a primitive begins; a collection that is owed runs before the reserve is used again | **four**: a change waits for every worker to be between bytecodes; one that asks counts as so; collections open and run while a change waits; what counts as so away in C is read again after the door | six |
| Models | young-collection | young-collection, and the stop's protocol | both |
| A later primitive's author | knows all A asks, and how many young bytes the primitive makes | knows only how long the primitive runs | both |

What A leaves open, against each:

| | B | C |
|---|---|---|
| Rounds with no bound (pending table full; several old objects) | no: both are old objects | closes |
| A call that keeps starting over | no: it is the polls' | closes the rounds; a long primitive is still neither preempted nor ended |
| 38 fails; 134's needle of the same hash | no: polls | closes both |
| `goingOn` is by reading | no | closes |
| The debug check is not in a release build | no | closes: nothing to check |
| About 1% on two interpreted rows | no: `primitiveSend`'s test stays | by reading it would go; not measured |
| What the next author must know | adds to it | closes most of it |

### The recommendation

**Stay with A** (clause 3).

- **1a: not met** as the brief writes it (109 to 134 of 1000 in the
  kernel's and the tools' tests). Read most kindly it is met. The verdict
  does not hang on the reading, because of 1c.
- **1b: met.** Not served: an object over 8192 bytes and the old space's ways,
  129's Symbols and buckets among them; the entry table empty; a call with
  structures whose objects pass the reserve; a VM with no nursery; the stress
  flags. For each, what happens instead is way A, unchanged.
- **1c: not met.** B deletes no row and no function and closes nothing on
  the list; it adds two rows, a change to a model and one more thing for an
  author to know. What it removes is the start-over after a full eden, met 0
  times in the kernel's tests and at most 18 times in 8378 slow ways.
- **1d: met, by argument.** The reserve can lie past the `end` the fast way
  reads already, in the interpreter (`placeYoungIfRoom`) and in compiled code
  (`alloc_young`, `na_end`), and be handed out by the slow way.
- **2: not met.** The wait is bounded by the longest primitive or the host's
  call, both a program's, and passes 10 ms in seven of the eleven workloads
  that say something (19.2 to 19.5 ms). 1c would hold for C: five rows go for
  four, and nearly all that A leaves open closes.

Of the things A leaves open, by what was read here, one deserves a module of
its own: **the rounds that have no bound** (SAFE-20: the pending table full;
several old objects made by one call), since a correct program could then
never end. Neither B nor a longer look at the counts helps it; it needs a
root for the offer, so the model first. A call that keeps starting over
beside another Process's exchanges was not seen (no poll parked), needs the
other Process to go on, and can wait. The rest are as decisions 159 and 160
have them.

### Missing, or not measured

- **C's wait itself**: the numbers are the longest primitives, an upper
  bound of what one worker would add, not waits. The wait needs a prototype;
  the smallest is a stop that is asked for only when a word of every worker
  says "no primitive". The rule does not need it: the bound fails on its
  first half without a number.
- **The main worker's halves**: none of the 4058 full edens was in a nursery
  in halves; no workload here runs the main worker.
- The phone, a generated app with its views, the shells' scenarios: not run
  (a device, signing). No workload filled the old space or the pending table,
  so the stalls of the old space have no time here, and under C they would
  be waited for.
- The kernel's tests in a debug build, as the gate has them.
