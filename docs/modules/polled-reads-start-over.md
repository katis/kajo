# The polled reads start over

## Status

Brief, 2026-12-29, by the main session. A follow-up of decision 159
(`docs/decisions/159-size-read-start-over.md`), asked by the owner on
2026-12-29 ("go with your recommendations"). It extends a rule already
built (row SAFE-23) to the five primitives the row leaves out; it
decides no new one. Not built.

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
