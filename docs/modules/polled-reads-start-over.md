# The polled reads start over

## Status

Brief, 2026-12-29, by the main session. A follow-up of decision 159
(`docs/decisions/159-size-read-start-over.md`), asked by the owner on
2026-12-29 ("go with your recommendations"). It extends a rule already
built (row SAFE-23) to the five primitives the row leaves out; it
decides no new one. Built 2026-12-29, reviewed twice, and an older
fault of 134 beside it fixed (a needle that is not large, exchanged
for one of the same length). Recorded:
`docs/decisions/160-polled-reads-start-over.md`.

## What it is

Five string primitives read a long byte object in chunks and poll
between the chunks (`Sources/KajoVM/ObjectModel/LongBytes.swift`):
120 (`compare:`), 121 (`sameBytesAs:`, which `=` uses), 122 (`hash`),
126 (the count of scalars) and 134 (`indexOfSubstring:startingAt:`).
A poll can park for another worker's stop, and that stop can change
the object: a `become:`, which no image refuses. Since decision 159
each helper compares the object after a poll that parked (`BodySeen`:
its count, its class, its bytes flag and, for a large one, its body)
and answers nil when it is no longer the same, and the primitive then
fails.

A failure is the wrong answer for a correct program. The kernel's
fallbacks were written for a wrong argument:

| Primitive | Fallback | What a program sees after a change in a poll |
|---|---|---|
| 121 | `^ false` | two long equal strings are not equal, silently |
| 120 | `self error: 'compare: takes a String'` | an error that names the wrong cause |
| 134 | `self boundaryError: offset` | an error that names the wrong cause |
| 122, 126 | `self primitiveFailed` | an error |

The primitives that copy (96, 123, 127, 130, 131) start over in this
case since decision 159 (`Machine.startOverAfterPoll`,
`Sources/KajoVM/Workers/StartOver.swift`): the primitive is run again
from its top in `primitiveSend` and answers for the objects as they
now are, which is what a program would have seen had the exchange
landed just before the send. These five write nothing, so running
them again is safe by construction. They were left out only because
they make no object and the module was about allocations.

## Parts

 1. **The orders, made, on the starting commit.** For each of the
    five, a test in which an exchange lands in a parked poll of the
    primitive (the suites of decision 159 make this order for 123, 127,
    130 and 131: `Tests/KajoCompilerTests/SizeReadBeforeAllocationTests.swift`
    and the tests named in row SAFE-23; use their way, do not invent a
    second one). Each prints what the primitive answered and what it
    is compared with. On the starting commit each shows the table
    above: write the lines down under "As measured" before any change
    to `Sources/`. A test waits on progress, never on a clock, and
    makes the order it asserts (the lessons of `docs/lessons/tests.md`,
    the last eight especially: every red of decision 159 was a test
    that left its order to chance).
 2. **The fix.** Each of the five starts over where its helper found
    the object changed: one out-of-line call on a way that is already
    slow (a poll that parked and found a change). `stringPrimitive`
    keeps no retain or release (`just arc-check`), and its ways for
    short objects and for long objects that did not change are the
    same instructions as before: show it from the disassembly, as
    decision 159 did. No speed claim is made and no cost rule is run
    unless the disassembly differs on those ways.
 3. **What `startOverAfterPoll` does when it may not start over.** It
    returns without asking for another round when no primitive method
    is noted, when the worker holds an object, or when the allocation
    way is not the starting-over one, and the primitive then fails as
    today. Say under "As built" which callers of these five can meet
    each of the three (by reading, with the line), and make one of
    them in a test if any exists for them.
 4. **The rule and its switch.** Row SAFE-23 of `docs/INVARIANTS.md`
    says today that the five fail; it says after this that they start
    over, and names the tests. The existing broken variant
    (`StartOverTestSwitches.changedPollFails`) must make each of the
    five tests fail; if it does not reach them, extend it, do not add
    a second switch. `LongBytes.swift`'s head comment and "As built"
    of `docs/modules/size-read-before-allocation.md` name the five as
    failing: correct both.
 5. **Does it end.** A round starts over only when a poll of it parked
    and found a change, so each further round needs a further exchange
    by another Process. Say this where SAFE-20 says where the rounds
    may not end, in one sentence, and do not build a bound (a bound is
    the model-first work decision 159 lists).

## What is not asked

 - 38 (`replaceFrom:to:with:startingAt:`) keeps failing after a
   change: it has written into its receiver.
 - No change to a fallback in the kernel: they stay right for a wrong
   argument.
 - No change to `primitiveSend`, to the allocation ways or to the
   model. If the fix seems to need one, stop and say so.

## Checks

Before the review (step 4a of `docs/PROCESS.md`): the new tests alone,
debug and release, and each against the switch. After the review's
findings are fixed, on the final commit: `just check` (the fast gate
with what the diff owes; `arc-check` is among them), and the new
tests alone under the sanitizer's build with the gate's load beside
them (twelve busy loops), once. The loaded sanitizer whole, the
seeded scheduler, the soak and Linux are the night's.

## Open questions

None at the start. Anything that would change what a program sees
beyond the table above is a question for the owner, with a
recommendation.

## As measured

2026-12-29, by the build agent, on cea47ca0 with the test alone (no file
under `Sources/` changed). Files are under
`~/kajo-scratch/polled-reads-start-over/`.

**How the order is made.** The polls of these five have no hook: the one
`beside` uses is in the polls of a new object (`buildingPause`), and a call
in `overChunks` would be on the way of a long object that did not change.
So the test takes the way of `aLongStringPrimitiveStartsOverInItsCheck`, an
exchange by the host, with its chance taken out. The Process sends the
primitive again and again; the host stops the world until it finds the worker
inside that primitive, which parks nowhere but at its poll, and exchanges the
objects in that very stop. In the same stop it tells the Process to send no
more, so the answer read is the parked send's.

Each object has 300 000 bytes, so one poll. Debug (`part1/start-debug-2.txt`)
and release (`part1/start-release.txt`) answered the same; one parked poll
each, found in the first or second stop.

| Primitive | Exchanged | Right before | Right after | Answered |
|---|---|---|---|---|
| 120 | receiver | 0 | 1 | failed |
| 120 | argument | 0 | -1 | failed |
| 121 | receiver, equal before and after | true | true | **false** (the kernel's fallback) |
| 121 | argument | false | true | false (the kernel's fallback) |
| 122 | receiver | 1341845990108612773 | 4500701439684989287 | failed |
| 126 | receiver | 300000 | 150000 | failed |
| 134 | receiver | 0 | 299995 | failed |
| 134 | argument, another length | 0 | 299995 | failed |

With two objects exchanged that the primitive does not read (122, 134) it
goes on and answers right.

**The table of "What it is" holds for a String and a Symbol, not for a
ByteArray.** `ByteArray>>sameBytesAs:` falls back to a comparison element by
element and `ByteArray>>hash` to `hashOfBytes`: after a failure both answer
right, slowly.

**Seen beside it, not in the brief: 134 with a short needle.** `BodySeen`
compares the body of a large object only. A needle too short to be large,
exchanged in a poll with another String of the same length, is not seen: the
search goes on with the new needle from where it was, and answers for neither.
In a receiver that begins with `needle` and ends with `absent`, `absent`
exchanged with `needle` answered 0, where 299995 was right before and 1 after
(`part1/probe-short-needle.txt`, the patch beside it; a probe, in no commit).
120 to 122 and 126 cannot meet it: what they poll over is always large.

## As built

2026-12-29, by the build agent, from cea47ca0.

**The fix** (part 2). Where a helper finds an object changed after a poll
that parked it calls `readChangedInPoll` (`Workers/StartOver.swift`), which is
`startOverAfterPoll` with nothing to offer. The primitive answers none, and
`primitiveSend` runs it again. There are two places: `overChunks` (120, 121,
122, 126) and `indexOfLong` (134). Nothing else changed: no fallback,
`primitiveSend`, allocation way or model.

**The disassembly** (`kajo`, release; `fix/disassembly.txt`, and with the
registers' names left out `fix/ways.txt`):

- Short objects: `stringPrimitive` is the same, instruction for instruction,
  and so are `sameBytesLong`, `compareBytesLong`, `byteWorkPoll`, `fillFresh`,
  `primitiveSend` and `interpret`.
- 134's loop: the call placed in it gave the loop other instructions
  (`fix/ways-134-in-pollIfDue.txt`). So the search is a function of its own,
  `searchLong`, the same 325 instructions as `indexOfLong` had
  (`fix/disassembly-134.txt`). A long search has one call more, for the whole of it.
- 120, 121, 122 and 126, from the start to the poll and round again: the
  same instructions with other registers. 126 has one `mov` fewer on its short
  way, which `stringPrimitive` does not take. After a poll that parked, the comparison
  has a few `mov` fewer and one load pair for two loads.
- No function of the change calls `swift_retain` or `swift_release`.
  `just arc-check` has not run (after the review).

By the brief's rule no cost rule was run: the ways of an object that did not
change differ in register names, and in 134's one call.

**When it may not start over** (part 3), by reading. None of the three can
be met by these five, so there is no test of one:

| `startOverAfterPoll` returns when | |
|---|---|
| no primitive method is noted | `primitiveSend` stores the method before it runs a primitive (`Interpreter/Send.swift`, `w.pointee.primitiveMethod = method`) and `primitiveAgain` runs inside that. The one other caller of `primitive` is the by-hand broken variant `nativePrimitiveNoSave` (`Native/NativeInterface.swift`): there the primitive fails as before. An interpreter with no VM does not poll |
| the worker holds an object (`held`) | set in `doesNotUnderstand` (`Send.swift`) and `createProcess` (`Processes/Scheduling.swift`) round their own allocations and 0 again after; no primitive of these five runs between, and the stop verifier (`verifyNothingKept`) reports a park at a poll with the word set |
| the way is not `startsOver` | `goingOn` alone sets it, round one allocation, and puts it back; none of these five allocates |

**The rule** (part 4). Row SAFE-23 says that the five start over.
`changedPollFails` reaches them as it was, since they go through
`startOverAfterPoll`: no second switch. The test is
`aPolledReadStartsOverBesideABecome`: eight orders (the receiver, and the
argument of the three that have one) and two in which other objects are
exchanged, each with the switch off and on. With it on the eight answer what
"As measured" has.

**It ends** (part 5) as SAFE-20 now says: each further round needs another
Process's exchange in a poll, and no number bounds those.

134's short needle ("As measured", its last paragraph) was left open here and
is fixed since the review, below.

### At the review's stop

- The new test, twenty cases: debug (`fix/debug-3.txt`), release 20 of 20
  (`bar/release-20/`, `bar/release-20.sum`). In release the order was made in
  the first, second or third stop of the 400 cases; the test allows 10 000.
- The suites nearest the change once in debug, 70 tests
  (`bar/neighbours-debug.txt`): the start-over suites of decision 159, the
  Strings, the long bytes, the Symbols, the zeroing, the two tables of
  switches and invariants. The new test's ceiling on its stops came after
  that run.
- Not run: `just check`, every gate, every sanitizer, `just arc-check`.

### After the review

2026-12-29. The review read cea47ca0 to e8541164: no fault in it, five
findings. Runs are in `fix2/`.

**134's needle that is not large** (finding 1). `BodySeen` told such a needle by
its class and count alone. The reviewer's order is worse than the one of "As
measured": in the poll inside a comparison, after `a` of `ac`, the needle
becomes `cb`, and the search answered 262144, where the haystack has `ab`:
neither needle is there (`review/probe-inside-a-match.txt`). Now `searchLong`
keeps the hash of such a needle's bytes in place of its body (`byteObjectHash`,
`BodySeen.init(needle:_:)`) and takes it again after a poll that parked. When it
differs, 134 starts over as for any other change. A large needle is told by its
body, with no hash. Large is over 32 760 bytes (`Header.isLarge`: the bytes,
rounded up to words, and one word more pass a block of 32 768).

- **What a hash leaves**: another small needle of the same class, count and
  hash is taken for the same one. Exact would be a copy of the needle's bytes,
  32 760 at most, for the length of the search.
- **The cost, from the code, not measured**: one hash of at most 32 760 bytes
  for each search of a receiver over 256 KiB, and one more after each poll that
  parked or serviced a round (`byteWorkPoll` answers true for both). A poll that
  did neither has nothing new.
- **The search's loop has the same instructions in the same order**, with two
  registers exchanged (`fix2/ways-E-needle-own-compare.txt`,
  `fix2/disassembly.txt`). What differs in `searchLong` is the call before the
  loop and the comparison after a poll that parked. Two other forms moved a
  load inside the loop (`ways-A-*`, `ways-B-*`) and a third changed other
  functions (`ways-D-*`); none was kept. `stringPrimitive`, `primitiveSend`, `interpret`,
  `fillFresh` and `byteWorkPoll` are the same. 18 of 5870 functions differ: the
  search, the two new ones, and those that read or copy the switches' struct,
  one `Bool` longer.
- The switch is `needleHashNotCompared`. The test,
  `aNeedleOfTheSameCountStartsTheSearchOver`, makes the reviewer's order, the
  one of "As measured", and a large needle's. With the switch on the first two
  answer 262144 and 0, where 0 and 1 are right.

**Can another primitive read an object that is not large on both sides of a
poll?** No:

| Primitive | |
|---|---|
| 38, bytes | no: it polls only in a copy of more than 256 KiB, and receiver and source both hold that many bytes |
| 38, slots | no: only in a copy of more than 32 768 slots, which both hold |
| 96 | no: only a receiver of more than 256 KiB, or 32 768 slots, is polled over |
| 127 | no: only a part of more than 256 KiB, and the receiver holds the part |
| 130, 131 | no: the check polls for a long byte object only (16 MiB), the copy past 256 KiB |

120, 121, 122 and 126 poll over objects of more than 256 KiB. 123's short
argument is read whole after its receiver's copy.

**The poll inside a comparison** (finding 2) has its order in
`aPolledReadStartsOverBesideABecome` too (`inside`): there the needle becomes
one of another length.

**A refused exchange** (finding 4) fails the test with its error: shown with an
exchange that cannot be made, `notAnObject` (`fix2/refused-exchange.txt`).

**Runs.** The two tests, 28 cases, with the tables of switches and invariants:
debug (`fix2/debug-2.txt`), and the two tests in release 20 of 20
(`fix2/release-20/`, `.sum`). The order was made in five stops at most; the test
allows 1000 now. No gate, no sanitizer and no `just arc-check` has run.

**A call that keeps starting over is not preempted and not ended** (finding 5),
by reading. `byteWorkPoll` parks for a stop and services rounds, no more, and
`primitiveAgain` has no poll. The end of a time slice, a terminate and an
interrupt are looked at in the interpreter's poll (`pollSlow`), which the worker
reaches when the primitive has answered. A terminate of the Process
meanwhile (`terminateProcess`) sets `terminateRequested`, returns at once, and
the Process ends at the first budget check after the primitive. A save
(`saveImageWithProcesses`) waits until then, and on the main worker so does the
end of the turn. Stops go on: the worker parks at each poll. It lasts for as
long as each round meets an exchange of its own objects, and holds for decision
159's copies as well. One round alone is not preempted either, as before.
SAFE-20 has the clause; no code.

### After the second review

2026-12-29. It read e8541164 to 0febbca8: a fault of the product, one of the
test, two points of text. Runs are in `fix3/`.

**A needle exchanged for a small pointer object trapped a debug build.** The new
object was hashed before its bytes flag was looked at, and `loadByte` asserts
that its object holds bytes. Only an object with bytes is hashed now; the flag
and the class tell the rest. The order `array` of
`aNeedleOfTheSameCountStartsTheSearchOver` (a small Array for the needle) ends at
the assertion on 0febbca8 (`fix3/array-on-0febbca8.txt`); now 134 starts over
once and fails, for an argument that is no text. A release build started over
before too, by reading.

The search's loop has the same instructions as on e8541164 still
(`fix3/ways-final.txt`, `fix3/disassembly.txt`): the differences are before
the loop and in the comparison after a poll that answered true.

**The test's ceiling of 1000 stops was a clock**, 0.17 s with no Process running
(`review2/review2CeilingTime.txt`). A stop counts now only when a chunk was read
since the last one that did, and a Process that does not start has the 120 s of
quiet. `aStopWithNothingReadDoesNotCount` makes a second of stops with no
Process: none counts. When the order cannot be made the Process is told to end
and waited for, and the rig is finished, before the test fails.

**Runs.** Debug (`fix3/debug.txt`); release 20 of 20 (`fix3/release-20/`,
`.sum`): every order made within four stops. A forced refusal ends the Process
and finishes the rig (`fix3/refused-gives-up.txt`).

### The heavy checks

2026-12-29. Files are in `gates/`. The last commit that changes a product file is
126fc0d5; b8bdf1bc after it changes two test files.

- **On 126fc0d5** (`gates/check/gates.log`): `check-tier-test` 41 s,
  `clean-build` 20, `kernel-test` 154, `jit-default` 158, `ios-check` 23,
  `arc-check` 140, `golden` 29, each rc=0. **`swift-test` was red**, 802 s.
- **The red**: `basicNewSizeBesideARedefinition` (`addC:`, the product's young
  mode), a test of decision 159. Its hook holds a worker until a stop is asked
  for; no stop is asked for while a young collection is open; and an open one
  ends only when every worker has answered its round and its epoch word has
  gone on. The held worker did neither. So a collection opened by the second
  worker waited for the first, and the first for the stop, until the 120 s
  ran out. The fault is the hold's: a worker in the product's own wait answers
  both. **Shown by making the order**: a second Process that fills its eden
  first ran out at 120 s, with the same two lines as the gate
  (`fix3/forced-red-before.txt`). With the rounds answered alone it still did
  (`forced-red-after.txt`); with the epoch too it takes 0.03 s
  (`forced-red-after-2.txt`). That the gate's red was this order is read from
  its lines: nothing recorded a collection there. The holds of
  this suite and of `StartOverNativeTests` answer both now, and
  `aHeldAllocationAnswersTheRoundsOfACollection` makes the order.
  `SizeReadForeignTests` has no young collections beside its hold.
- **On b8bdf1bc**: the start-over suite, debug and release 20 of 20
  (`fix3/suites-20.sum`); `check-tier-test` 41 s and `swift-test` 768 s, rc=0
  (`gates/check-2/gates.log`).
- **Under the thread sanitizer** with twelve busy loops, once, on b8bdf1bc: the
  two polled tests and the new one, rc=0, 133 s, no report
  (`gates/tsan-run.txt`).
- **Not run**: `linux`, which `just check` names for this diff (no Docker
  here), and the night's: the loaded sanitizer whole, `seeded`, `soak`,
  `model-check`, `test-release`, `fuzz`, the native gates, the apps.
