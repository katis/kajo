# The lookup step: `lookupSelector:` as a primitive, and the lookup cache measured

## Status

Brief, 2026-12-29, by the main session. Decided in decision 154
(`docs/decisions/154-what-a-call-needed-of-task-groups.md`, "Decided by
the main session"): the next step for the cost of a remote call is a
step in the VM of its own, with its own brief and its own rule. It is
item 1 of `docs/OPEN.md`, "Next, in order", so it starts without
asking. Not built.

## What it is

A remote call inside one image and its `value` cost 30 microseconds
with one worker and 42 with eight, interpreted, against bounds of 20
and 100 written before the first try (decisions 153, 154;
`docs/modules/remote-and-isolates.md`, "Tasks and remote messages").
No wire is built until the bound is held or the owner says the bound is
wrong. Two things of the VM's stand in that cost, both general:

 - **`Behavior>>lookupSelector:` is a scan in Smalltalk**
   (`kernel/Classes/Behavior.class.st`): a loop up the superclasses with
   a dictionary lookup in each. 0.7 microseconds when the method is in
   the receiver's own class, 4.7 when it is found in Object. A call
   asks it for the method it will run; so do `respondsTo:`, the tests'
   runner and the development protocol.
 - **The lookup cache misses often.** It is 1024 entries, direct
   mapped, in each interpreter's state
   (`Sources/KajoVM/Interpreter/InterpreterState.swift`). One call is
   617 sends and misses it 67.5 times; a spawn misses 4 times. Why a
   call misses so often is not known: a conflict of two pairs on one
   line, pairs seen for the first time, or entries emptied by something.

## The rule, written before the numbers

The build agent does not change it after a number is seen. A number it
needs that cannot be had is said as missing.

 1. **The cache is changed only if part 1 shows what the misses are
    and a change answers that.** A change of its size, its form (two
    entries a line) or its hash is built when, measured in a scratch
    tree first, it removes at least half of a call's misses AND does
    not raise the misses of the kernel's tests, AND the cost rule of
    point 3 holds for it. "A call's misses" are those of one call and
    its `value` in the call benchmark, counted after the first hundred
    calls. Of the candidates that pass, the one with the fewest such
    misses is built; a tie goes to the smaller memory. A candidate that
    removes less than half, or passes the counts and fails the cost
    rule, is not built. If most of a call's misses are pairs seen
    for the first time or entries emptied on purpose, no form of the
    cache helps: then the cache stays as it is, and what empties or
    never fills it is said, with what could be done, as a lead.
 2. **The primitive is built** if it answers, for every class of the
    kernel's image and every selector any of them understands and a
    set none does, the same object as the Smalltalk method it stands
    for (the method, or nil), and fails for a receiver that is no
    class and an argument that is no Symbol, so the Smalltalk scan
    stays as its fallback. It reads the classes the way a send does; it
    opens nothing a program could not already reach by `lookupSelector:`.
 3. **The cost rule**, on aligned release builds, the control the same
    binary in turn, seven rounds, a round void when its control moves
    by more than 1%: the rows decision 159's rule read (the loop
    alone, `basicNew`, `shallowCopy`, interpreted and hot JIT) and two
    send-heavy rows the agent names before it measures (a send to a
    method in the receiver's class, and one found five classes up),
    each at most **1.01** of the start. The disassembly of the send's
    fast way (the cache's probe) is read: the same instructions, or
    each new one named. A hot path has no ARC traffic (`just
    arc-check`).
 4. **Memory**: the cache of one interpreter state at most 128 KiB, and
    said for a VM with 4, 12 and 16 workers.
 5. **The call's bound is read last and is not moved**: 20 microseconds
    with one worker, 100 with eight, interpreted, the median of 30
    launches a cell, measured the way decision 154 measured it
    (`~/kajo-scratch/remote-messages/part2/`: `measure-c.sh`, the try's
    sources in `r1-try/` and `r1-src/`, `r1c.md`). The try's own
    `lookupSelector:` calls go through the primitive by themselves; no
    other change to the try's classes counts toward the bound. If the
    bound is not held, that is the result: the owner is asked whether
    an interpreted call inside one image needs 20 (decision 154).

## Starting positions

Written from reading, by the main session; part 1 makes or refutes each
before anything is built.

 1. The cache is one array of 1024 entries in each interpreter state,
    direct mapped by a hash of the class index and the selector, read
    and written by its own worker alone. No other worker reads it; a
    method install or a class change empties every worker's cache in
    its stop. So a change of its form touches no concurrent protocol
    and no model. If another worker does read or write it, say so and
    stop: the model comes first.
 2. Compiled code does not use this cache for its sends (it has inline
    caches of its own) and falls to the same `lookupMiss` when they
    miss.
 3. A miss walks the method dictionaries from the class up
    (`lookupMiss`, `Sources/KajoVM/Interpreter/Send.swift`); the
    primitive can use the same walk and may fill and read the cache.
 4. The try's calls ask `lookupSelector:` for a selector they then
    send (or `perform:`), so the primitive and the send's cache meet
    the same pairs.
 5. Class, Method and MethodDict are sealed from Smalltalk
    (`AGENTS.md`, trust boundaries): the primitive answers the method
    object the Smalltalk scan already answers, and nothing more.

## Parts

 1. **As measured, before any change under `Sources/`.** Counters in a
    scratch tree (a clone, as decision 161's study did; its
    `counters.patch` kept): for the call benchmark, a spawn, and the
    kernel's tests, the misses by kind (the line held another pair;
    the line was empty; the pair was never seen; emptied since it was
    last filled, and by what), the number of distinct pairs, the
    longest walk. Then, in the scratch tree, the candidates of rule 1
    (at least: 4096 entries direct mapped; 1024 lines of two; another
    hash) with the same counts. The five positions, each held or not.
    Written under "As measured" and committed before the build.
 2. **The primitive**, tests first: the comparison of rule 2 as a test
    over the whole kernel image; the failures; a class changed and a
    method installed between two asks (it must answer the new method:
    made, not hoped for). The kernel's `lookupSelector:` gets the
    primitive with its scan as the fallback. A new rule gets its row
    in `docs/INVARIANTS.md` and a broken variant behind a test switch.
 3. **The cache**, only as rule 1 allows, with the cost rule's
    readings kept for the end (after the review).
 4. **The call against its bound** (rule 5), after the review and the
    heavy checks, on the final commit.

## What is not asked

 - No wire, no change to the try's classes beyond what the primitive
   gives by itself, no `<-`.
 - No change to compiled code's inline caches.
 - Nothing shared between workers. If a shared cache looks better,
   say what it would give and stop: that is a model and a decision.

## Checks

Before the review (step 4a of `docs/PROCESS.md`): the new tests alone,
debug and release, each against its switch, and the new tests once
under the sanitizer's build with twelve busy loops beside them (the
lesson of decision 159). After the review's findings are fixed, on the
final commit: `just check` with what the diff owes (`arc-check` among
them), the cost rule's final readings, then rule 5's. `linux` and the
loaded sanitizer whole are the main session's and the night's.

## Open questions

None at the start. After rule 5: if the bound is not held, the owner's
question of decision 154.
