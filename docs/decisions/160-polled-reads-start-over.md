# 160. The polled reads start over, and a search tells a small needle that was exchanged

2026-12-29. One build agent, eight commits (b28be048 to 261677e6), two
review agents, three rounds. The brief, what was measured and what was
built: `docs/modules/polled-reads-start-over.md` ("As measured", "As
built" and the sections after it). Asked by the owner on 2026-12-29 ("go
with your recommendations", decision 159). Sixth build under step 4a of
`docs/PROCESS.md`, the second with a second review. Checked by the main
session under a rule written before each hand-back it reads was opened
(`~/kajo-scratch/polled-reads-start-over/verify/rule.txt`, the readings
in it).

The fault: 120 (`compare:`), 121 (`sameBytesAs:`, which `=` uses), 122
(`hash`), 126 (the count of scalars) and 134
(`indexOfSubstring:startingAt:`) read a long byte object in chunks and
poll between them. An exchange (`become:`) in a parked poll made them
fail, and the kernel's fallbacks were written for a wrong argument: on
the starting commit `=` answered `false` for two long equal Strings and
the other four failed, each with one parked poll, debug and release
alike.

## What is not met, first

 - **No whole sanitizer gate and no night has run it.** What ran under
   the sanitizer is the module's own three tests alone with twelve busy
   loops beside them (rc=0, 133 s, no report). `tsan-load`, `seeded`,
   `soak` and the rest are the night of 2026-12-30; plain `tsan` is the
   weekly run's, 2027-01-04.
 - **The plain test gate was red once in the module's heavy checks**, on
   a test of decision 159 (`basicNewSizeBesideARedefinition`, `addC:`,
   offload): two waits ran out at 120 s, no wrong answer. Read as the
   test's own and repaired in b8bdf1bc (test files only): its hook held
   a worker at an allocation until a stop was asked for, no stop is
   asked for while a young collection is open, and the collection
   needed the held worker's round and its epoch word. The builder made
   the order (a second Process that fills its eden first): 120 s before
   the repair, 0.03 s after. That the gate's red was this order is
   inferred: nothing in that run recorded a collection. The gate was
   green once after (768 s). The test had been green in five gate runs
   and one night.
 - **A small needle exchanged for another of the same class, count and
   hash is still taken for the same one.** An exact compare would take a
   copy of the needle's bytes (32,760 at most) for each long search.
   SAFE-23 says it. Not built.
 - **A call that keeps starting over is neither preempted nor ended.**
   Each further round needs another Process's exchange in a parked poll;
   between the rounds the worker only parks for stops, and a terminate
   waits until the primitive answers. True of decision 159's copies
   too. SAFE-20 says it. No bound is built.
 - **The cost is said from the code, not measured.** The compiled ways
   of an object that did not change have no instruction more (the long
   helpers lose a `mov` or two; the search loop is the same 325
   instructions with two registers exchanged). A long search makes one
   call more and hashes a needle that is not large once, and again
   after each poll that parked or serviced a round. No cost rule was
   run.
 - **The fallbacks' table of the brief is true of String and Symbol
   only.** `ByteArray>>sameBytesAs:` and `ByteArray>>hash` fall back to
   slow ways that answer right.
 - **By reading only:** that none of the five can meet the three cases
   in which `startOverAfterPoll` may not start over (no primitive method
   noted, an object held, another allocation way); that 38, 96, 127, 130
   and 131 never read an object that is not large on both sides of a
   poll; that the gate's files of the disassembly are of the committed
   source (the reviews read the builder's files and did not rebuild).

## What was built

 - The four chunked helpers and the search call one out-of-line
   function when a poll that parked found an object changed
   (`readChangedInPoll`, which is decision 159's `startOverAfterPoll`
   with nothing to offer); `primitiveSend` runs the primitive again and
   it answers for the objects as they now are. The search became a
   function of its own so that its loop kept its instructions.
 - 134 tells a needle that is not large by the hash of its bytes, taken
   before the search and after a poll that parked or serviced a round;
   a large needle by its body's place, as before. Only an object that
   holds bytes is hashed.
 - SAFE-23 (the five start over; the needle; what is not held), SAFE-20
   (the clause above). One new broken variant,
   `needleHashNotCompared`; `changedPollFails` reaches the five.
 - Tests: twenty-two made orders in `aPolledReadStartsOverBesideABecome`
   and eight in `aNeedleOfTheSameCountStartsTheSearchOver`, each with
   its switch off and on; the test finds the worker parked inside the
   primitive and makes the exchange in that same stop.

## The reviews

The first review found no fault in the range and showed that the gap
the builder had reported beside it (134's small needle) was worse than
reported: with the poll inside a comparison the search answered 262144,
a position where neither needle is. Both agents called it the owner's
question; the main session had it fixed here as a bug in a rule already
decided (SAFE-23) and told the owner, who may overturn it. Four small
findings (a test of the inner poll, three doc lines, a hidden error, a
clause in SAFE-20).

The second review read the code written to answer the first and found
a fault in it, shown by a run: the compare hashed the object a needle
had been exchanged for before it looked whether that object holds
bytes, and a debug build died on an assertion when it was a small
Array. A release build read inside the body and started over. It also
found the test's new ceiling of 1000 stops to be a clock of 0.17 s (a
stop counted whether or not the Process had begun). Both fixed; the
needle case with an Array is a test, and a stop now counts only when a
chunk was read since the last.

## As read

 - Part 1 on the starting commit, the builder's files older than the
   fix.
 - The product diff, by the main session, each round.
 - The fast gate's eight gates on 126fc0d5, the last commit that changes
   product code: `check-tier-test`, `clean-build`, `kernel-test`,
   `jit-default`, `ios-check`, `arc-check`, `golden` green, `swift-test`
   red once as above and green on b8bdf1bc.
 - `linux` by the main session on the head, 261677e6: rc=0, 1939 s
   (the kernel's tests and the VM's tests, plain and under load).
 - The main session's own debug run of the changed tests, the switch
   table and the invariants' test: rc=0.
 - Twenty release runs of the tests after each round.

## Left

In `docs/OPEN.md`: the measured study of an allocation that never parks
inside a primitive is next; the thin lines of this module (the needle
of the same hash, the call that is not ended, the red read by
inference) are with decision 159's.
