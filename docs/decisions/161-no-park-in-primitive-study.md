# 161. An allocation that never parks inside a primitive, measured: stay with way A

2026-12-29. A study, one build agent, one commit (7fefa85e, "As
measured" in `docs/modules/no-park-in-primitive-study.md`); nothing
under `Sources/`, `lower/` or `Tests/` changed. Asked by the owner on
2026-12-27, after way A (decisions 159, 160). Checked by the main
session under a rule written before the hand-back
(`~/kajo-scratch/no-park-study/verify/rule.txt`); the recommendation
follows a rule the brief wrote before any number.

**The recommendation, for the owner: stay with A.** Neither B (a
reserve in each worker's eden, the collection at the next bytecode
boundary) nor C (a stop that changes what objects are waits until
every worker is between bytecodes) is recommended for a design.

## What is not met, first

 - **The brief's rule was loose in one clause.** 1a asked that a
   reserve serve 999 of 1000 slow ways inside a primitive and did not
   say how one counts that needs no wait and is not the reserve's (an
   object too large for eden: 1678 of 1883 in the kernel's tests).
   Read strictly it is not met (109 to 134 of 1000), read kindly it is
   (997 and more). The verdict does not hang on it: 1c fails either
   way.
 - **C's wait itself was not measured**, only the longest primitives
   it would wait for. A wait needs a prototype, which a study does not
   build. The rule fails on its first half without it: the bound is a
   program's, not the VM's.
 - **Not run:** the main worker (no full eden in a nursery of two
   halves, 0 of 4058), a device, a generated app with its views, the
   shells' scenarios, the kernel's tests in a debug build. No workload
   filled the old space or the pending table.
 - **The counters slow what they count** on the two allocation
   kernels (16 to 50% interpreted; within 2% on the tests): their
   times are of slower mutators, their counts are not touched.

## What was found

 - **Parks inside an allocation are rare and B would remove only
   those.** 0 of about 1900 slow ways inside a primitive parked in
   each of 18 runs of the kernel's tests, 3 to 18 of about 8350 in the
   `alloc` kernel with eight workers. Way A started a primitive over
   exactly that often, never more than one round.
 - **B's reserve would be tiny.** A primitive that met a full eden
   made one object from there to its return, 2056 bytes at most; from
   the code 8232 bytes and 2 entries serve every primitive but a call
   of C with structures: 0.26% of a worker's eden. The collection
   would come 3 microseconds later at most. Memory is no reason
   against B.
 - **B deletes nothing.** A primitive also parks in the old space's
   ways, in the polls of a long object, before its own stop and for a
   Symbol's bucket; each keeps all of way A. B would add two rules and
   a change to the young collection's model and close none of the
   things A leaves open.
 - **C would delete way A whole** (`Workers/StartOver.swift`, rows
   SAFE-19 to SAFE-23, the compare at the polls) for four new rules,
   and close nearly all that A leaves open. One thing stands against
   it: a `become:` or a class change would wait for every worker's
   primitive to end, and a program chooses how long that is. The
   kernel's own tests have a primitive of 19.2 to 19.5 ms (the hash of
   a long byte object) where the rule allowed 10; by arithmetic the
   largest byte object would take seconds. Method installs are most of
   a test run's stops (4828 of 8124 in one run), so that wait would
   come often.
 - **Three positions of the brief did not hold as written** (the waits
   of the young slow way are more and other; the delay of B's
   collection is short but for one case; C needs three more things
   than named). The brief was written from reading.
 - **One thing A leaves open deserves a module:** the rounds with no
   bound (SAFE-20: the pending table full; several old objects made by
   one call). A correct program could then never end. It needs a root
   for the offered object, so the model first.

## With the owner

Whether anything is designed. Recommended: no design of B or C; the
rounds with no bound get a module, model first, after the work now
planned. `docs/OPEN.md` has both lines.

**Answered by the owner, 2026-12-29** (a question dialog): keep what is
built, no design of B or C; the rounds with no bound are fixed as a
module of their own after the lookup step.
