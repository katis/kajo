# A blocking region lets the epoch pass: a host call that lasts kept every young collection waiting

## Status

Brief, 2026-12-31, by the main session. Item 1 of `docs/OPEN.md`, "Next,
in order": found by the review of decision 169 and not fixed there. A
change to a concurrent protocol (the epochs of the young collection and
of relocation, the blocking region): it starts in the model.

## What happened

A primitive that may block for long without touching the heap brackets
itself with `blockingBegin` and `blockingEnd`
(`YoungCollection/Rounds.swift`). Inside, the worker's rounds are
acknowledged by proxy and its flushed stack is scanned by the opener.
Its epoch word is kept, "it may hold a body pointer": and a collector's
wait for the epoch (`waitEpoch`, `YoungCollection/Collect.swift`) asks
nobody and has no proxy. So while one worker is inside a region, a young
collection on any other worker copies and then waits, for as long as the
region lasts; a stop waits for every open collection, and every later
opener waits behind a wanted stop.

The users in the product: the view call on the main worker (primitive
150) and the client's call (164) in `Shell/ShellPrimitives.swift`, the
shell call (29) in `Processes/ProcessPrimitives.swift`, the image
saver's write (`Processes/SavedProcesses.swift`), the opening of a C
library (`Foreign/ForeignCall.swift`). And the test primitive 39
(`primSlowPeek`, `YoungCollection/Mutator.swift`), which holds an
address across its region on purpose: it is the epoch rule's own test.

The review's run (a scratch test, one background worker that allocates,
the shell hook on the main worker lasting 2 s after E moved):
`epochsDuringCall=[2, 2, 2, 2] mainWord=1 collections=18
longestEpochWaitMs=2012.348458`
(`~/kajo-scratch/epoch-progress/review/probe-hostcall.txt`; the test is
at the end of that directory's copy of `EpochProgressTests.swift`).

The same was found for calls to C and cured there by going away
(`docs/modules/ffi-buffers.md`, "Found here, not this module's to
change"; `awayBegin`, `Workers/Safepoint.swift`; ADR 0017).

## What the main session read, to be checked

 - Decision 169 made a running worker's word move at every slow poll and
   every slice's start. A worker inside a region does neither.
 - 150 and 164 decode their arguments to Swift values before the region
   (`decodeViewCall`) and encode the answer after it; 29 passes an
   integer; the saver's bytes are a Swift array made before; the library
   and the function are Swift strings. By reading, none holds an address
   into a body across its region. Each is to be checked, with the frames
   above it: the primitive is called from the interpreter's loop or from
   native code, inside a slice, with a Process's frame live.
 - A slow poll moves the word with a frame live too, its registers
   saved. Whether a primitive's caller holds the same and no more (the
   interpreter's cached pointers, a native frame's registers, a hazard
   slot, `m.goingOn`'s state) is not known.
 - Going away (`awayBegin`) already makes a worker quiescent inside a
   primitive, with its own rules for the way back. Whether a region
   should become "away", or take only its epoch rule (quiescent at the
   begin; at the end 0, E, the word, as `enterVM` and `epochWake`), is
   the builder's to weigh: the first is one protocol less, the second a
   smaller change.

## What is not known

 - How long these calls last in the product. A view call is short; the
   client's call (164) may wait for another process; a save writes
   megabytes; a library opens from disk. Measure what can be measured
   on this machine, say the rest is not known.
 - Whether anything waits on a region besides the epoch wait and what
   stands behind it.
 - Whether relocation's frees share it (they wait for nothing, but
   nothing is freed by epoch while a region lasts).

## The rule, written before anything is built

 1. **A failing test first**, in the VM's tests, in the form decision
    169's tests took (`EpochProgressTests.swift`: nothing in a run is a
    fixed amount of work or time; the test reads E and the worker's
    word with no stop; what it waits for is made, not slept for). A
    region that the test holds open with a gate (as `primSlowPeek`'s
    `peekGate`, or a shell hook the test releases); beside it a Process
    that allocates; the test asserts that a written number of
    collections end while the region is held, and under the broken
    variant that a collection is waiting for its epoch with the region's
    worker's word below E. Red on the starting commit, kept. One test a
    user of the region where a test can reach it (the shell hook, the
    client's call, the saver, the library's opening), or said why not.
 2. **Each user is read, and said**: what the primitive and the frames
    above it hold across the region, from the code, for the interpreter
    and for native code. A user that may hold an address keeps its word
    (39 does, and stays the epoch rule's test) and is named in the
    texts as a region that still holds collections up.
 3. **The model first.** In the young collection's model a blocking
    region always has its next step, so fairness ends every region and
    a call that does not return shows as nothing
    (`docs/models/young-collection.md`, "What the check cannot see").
    Add a region that returns only after the collection, as the `call`
    instruction has: on the model as it stands the collector waits for
    the region's word and the region for the collector, which the
    explorer reports. Then the region that is quiescent: every claim
    holds, claim 4 above all, and the control (a quiescent region that
    holds a pointer and reads through it after) breaks claim 4. The
    earlier configurations keep their state counts or the change is
    explained. Relocation's model the same where it has the region. The
    model and the code change in one commit.
 4. **The fix**: a region whose user holds no body pointer lets the
    epoch pass. For every place the word newly moves or is newly
    quiescent, and for the way back: what the worker holds, said from
    the code; the order of the stores (the 0 before E on the way in,
    finding 1 of `docs/models/relocation.md`); what a stop, a round by
    proxy and a collection that opens during the way back see.
 5. **A broken variant behind a test switch** for each rule added (a
    region that keeps its word: the test of rule 1 fails; a way back
    that skips the 0 or reads before it stores, if the model shows one
    is needed), and rows in `docs/INVARIANTS.md` in the same commit.
 6. **The cost has its rule before its numbers.** The view call is on
    the path of every toolkit call: written before any number, the
    price of a region's begin and end before and after (instructions
    and time, a loop of shell calls with one worker and with two), no
    slower than 1.05 of the base on aligned builds with a control,
    three runs each way, a clause for a near row. `just arc-check` if a
    hot path is touched.
 7. Counts are written before they are made.

## Parts

 1. Read and measure (rules 1 and 2): the positions above checked, each
    user read, the red tests kept, how long the calls last. "As
    measured" is committed before any change under `Sources/`.
 2. The model (rule 3).
 3. The fix with the model's change, the switches, the rows (rules 4, 5).
 4. The cost (rule 6).
 5. Texts: `docs/modules/young-collection.md` ("Blocking regions",
    "Waits"), `workers.md`, `docs/models/young-collection.md`, the
    comment of `waitEpoch`, YOUNG-15's words on a blocking region,
    `docs/modules/epoch-progress.md`'s "Seen beside it" (a line that
    points here), this brief's "As built" with what is not met first.

Stop after part 5 for the review (step 4a).

## What is not asked

`byteWorkPoll`'s advance above its flag test and what a budget check
alone does (decision 169's leads) are not this module's. No change to
going away for calls to C, to the rounds' proxy, or to what a stop waits
for. No device, no Docker, no sanitizer, no seeded build (the main
session's and the night's; the held seeds may move again and are the
main session's to search).

## Checks

The builder's own runs: the tests of rule 1 red before and green after,
20 runs in debug and in release, alone and beside twelve busy loops;
the model's tests; the broken variants; the VM's suites for the young
collection, relocation, the workers, the shell and calling C in the
release test build; `just model-check`, `just arc-check`. Then the
review. The fast gate after the review, when the main session says go.
