# 159. A primitive whose allocation parked starts over: the size read before an allocation, fixed

2026-12-29. One build agent, eighteen commits (280185ca to d9f740de),
two review agents, three rounds; the night's three tests by the main
session (8c265ac2). The brief, what was measured and what
was built: `docs/modules/size-read-before-allocation.md` ("As
measured" is part 1; "As built" and the sections after it are parts 2
to 5 and the two review rounds). The owner's answers it builds:
2026-12-27 ("Failing `become:` randomly seems awful for DX and
reliability"; the primitive starts over, nothing refused, `become:`
stays in release images). Fifth build under step 4a of
`docs/PROCESS.md`, the first with a second review. Checked by the main
session under rules written before the hand-back each reads was opened
(`~/kajo-scratch/size-read-before-allocation/verify2/rule-parts2to5.txt`,
`verify3/rule-review-round.txt`, `verify4/rule-third-round.txt`,
`night-1229/rule.txt`, the readings at their ends).

The fault (part 1, 2026-12-27, every order made in a release build
with no stress flag): a primitive read a size or a kind, its
allocation waited in the slow way, and a redefinition or a `become:`
in that wait made what it had read untrue. `basicNew`, `shallowCopy`
and the address answer of a C call made an instance with the old slot
count; `shallowCopy` read past its source and took a byte object's
bytes for slots; 123, 127, 130 and 131 copied past the receiver's end
or answered ill-formed UTF-8.

## What is not met, first

 - **The night of 2026-12-29 was red on `tsan-load`, on three tests,
   and the gate has not been green on the fix.** No sanitizer report
   (no data race). Every other gate of the night was green on d9f740de
   (`test-release`, `soak`, `seeded`, `model-check`, `fuzz`, the four
   native gates, `linux`, `apps`, `new-check`, `ab`, `matrix-mac`).
   The three, each read as the test's own and repaired in 8c265ac2
   (no file under `Sources/` changes in it):
   the module's own `anAnswerOfCBesideARedefinition` waited 240 s by
   the clock for 20,000 calls and their refusals, and under the
   night's load 1,688 had answered; `oldheapUnderConcurrentMarking…`
   asked two marking cycles of one run and the marker made one;
   `aDelayPendingWhenTheVMEndsInASourceForm` read a 2 s Delay as
   pending after its own thread had taken more than 2 s. The last two
   are not this module's: no changed line runs in the marker's cycle,
   a VM's end or a Delay's source, and in the debug gate the marking
   test's cycles and seconds read the same before and after the fix.
   The night's bundle was heavier than any before (811 tests against
   790; 8242 s against 5996 on the last green night). "Slow, not
   stuck" for the first is shown, not only read: the repaired test
   waits on the VM's progress, and under the sanitizer with twelve
   busy loops beside it that case ended after 204 s, never quiet for
   more than 0.2 s (18,421 refusals at 11 ms each, where a debug build
   alone takes 0.28 ms); the night ran it beside three more shards
   against 240 s. The whole loaded sanitizer on the repaired tests is
   the night of 2026-12-30
   (`~/kajo-scratch/size-read-before-allocation/night-1229/`).
 - **The plain test gate was red three times before it was green
   once.** Each red was a test that left its order to chance, none a
   wrong answer of the VM: a broken variant of the symbol table shown
   by a 20 ms pause (found 0 of 51,150 lookups once); decision 157's
   versions test, which measured a heap's room on one worker and
   filled it on another (it fails on the commit before the fix too);
   and the module's own C answers test, whose order was not made in
   20,000 calls. All three are repaired. The symbol test's red is
   explained by reading only: no run made the 0 again with the pause
   in place. In the green run the held insert lasted 4.4 ms and four
   of six readers made no lookup in it.
 - **The whole plain `tsan` gate has not run on the fix.** The weekly
   run's; next on 2027-01-04.
 - **The interpreted rows cost about 1%.** `basicNew` 1.0111 and
   `shallowCopy` 1.0096 of the start, bound 1.02, seven rounds, none
   void, control 0.9998 to 1.0013; with the JIT 1.0003 and 0.9995.
   `primitiveSend` has one instruction more when a primitive answers
   and three when it fails. Not followed up. The rule was read on
   5c4d12b4; what changed in the product after it is
   `startOverAfterPoll`'s slow way and a hook behind a test switch
   (6 of 18,959 functions differ in the disassembly, the hot ones the
   same).
 - **The rounds have no bound in two cases** (row SAFE-20 says so): the
   pending table full, and a call that makes several old objects with
   no nursery. Each round then makes progress only if the collection
   it waited for freed room. A bound needs a word of the worker that
   every stop treats as a root, which is a change to a concurrent
   protocol: model first. Not built.
 - **A1's whole order was not made.** The second review found that a
   check which meets a change left an earlier round's offered object
   in place (130, 131; two exchanges at exact places). The fix is
   tested on `startOverAfterPoll` itself, not through the two
   exchanges.
 - **An address class that lost a slot answers nil, silently.** Memory
   safe (no store past the object's end). In its test 15,918 of 20,000
   calls answered nil where C gave an address.
 - **The tests added after part 1 ran against their broken variants,
   not against the starting commit.**

## What was built

One mechanism, in one place (`Sources/KajoVM/Workers/StartOver.swift`):
a worker counts its parks; an allocation's slow way notes the count
before it waits, and when the worker parked in the wait it places
nothing and answers no object, with a word that says the primitive is
to start over. `primitiveSend` runs the primitive again while that
word is set, so every primitive that allocates is covered without a
line of its own, compiled code included (it reaches primitives through
the same function). Nothing is refused and `become:` is unchanged in
every image.

 - An old-space object made by a round that must start over is offered
   to the next round, which takes it when the class, the count and the
   kind still match; an offer is held across no other wait and is
   ended by a round that meets a change.
 - A primitive that has done something it cannot do twice says so
   before its allocation (`goingOn`) and the allocation then goes on
   with what it read, or reads again (`allocateInstanceNow`).
 - The polls of a long copy compare the object after a poll that
   parked: its count, its class, its bytes flag and, for a large one,
   its body. A copy whose source changed starts over where it used to
   fail (96, 123, 127, 130, 131). This is the main session's addition
   to the brief; the owner kept it on 2026-12-29.
 - A debug check that no primitive keeps a size across a park, which
   is how the second kind of fault would be found.
 - Rows SAFE-19 to SAFE-23 in `docs/INVARIANTS.md`, each with a broken
   variant behind a test switch (seven switches) that its test fails
   on.

## The reviews

The first review (before any heavy check) found four faults in the
build and the main session added a fifth: an address class that had
lost a slot was stored past its end; an offered object was held
across another wait; a copy whose source changed in a poll failed; a
concatenation did not compare its argument after its receiver's copy
had polled. All fixed, one commit each.

The second review read the product code written to answer the first.
It found one low fault of that code (A1 above), asked for the wording
of SAFE-20 and for its probe of 130 and 131 to be kept as a test, and
explained two of the red tests in ten minutes: it made the versions
failure on the commit before the fix. It found right: the restarts
write only into the new object, holds are released on every way out,
offers are compared by class, count and kind, and compiled code goes
through `primitiveSend`.

## As read

 - The orders of part 1 run again on the fix: no instance with an old
   count, no read past a source, no ill-formed UTF-8; each test fails
   on its broken variant.
 - The plain test gate once whole on d9f740de by the main session:
   rc=0, 802 s. The main session's own runs of the changed suites, 41
   tests. The docs check.
 - The nine short gates on 7d4dd8ea (`check-tier-test`, `clean-build`,
   `kernel-test`, `jit-default`, `ios-check`, `arc-check`, `golden`,
   `model-check`, `apps`).
 - The cost rule and the disassembly as above; `interpret`,
   `allocate`, `primBasicNew`, `pushNewArray` and `pushClosure` are
   identical to the start.
 - The night of 2026-12-29 on d9f740de as above.

## With the owner, answered

2026-12-29, "go with your recommendations": the polled copies keep
starting over, and 120, 121, 122, 126 and 134 (the string primitives
that make no object) get the same start-over; today a change in one
of their polls makes them fail, and 121's fallback then answers
`false` for two long equal strings. Its brief is next.

## Left

In `docs/OPEN.md`: the five primitives (next), the measured study of
an allocation that never parks inside a primitive (after it), and the
thin lines (the rounds' bound, `growBucket`'s compare by oop, the
refusals of the address test, the nil of a class that lost a slot,
`InstallInTheStopTests`' one image, a test for 97's verifier leaving
the stop, the symbol test's red).
