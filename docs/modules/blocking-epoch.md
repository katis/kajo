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

## As measured

Part 1, 2027-01-01, on 58b7f830, before any change under `Sources/`. Work
files in `~/kajo-scratch/blocking-epoch/`.

**What did not hold, first.**

 - "None holds an address into a body across its region": held for the five
   product users. What the positions left out is that a region is one of
   three things a worker's word holds up, and only one of them is this
   module's. **A stop waits for a region too** (the worker stays counted in
   `active`, `stopWorld`), with or without the word; a collection that is
   wanted by nobody's stop ends after this module, a stop asked for while a
   region lasts still waits for the region, and every opener behind that
   stop with it. "Every stop behind it" in the brief's "What happened" is
   cured only for a stop that waits for an open collection, not for one
   that waits for the region itself.
 - With `--young stw` a region does nothing at all: `blockingBegin` returns
   at its first line where there is no young collection. The relocator runs
   there too and looks at the same words, so the epoch part of a region
   belongs outside that guard.
 - Primitive 39 takes its address before `blockingBegin`, which services the
   rounds the worker owes, and the last of those moves its word
   (`serviceRounds`, `epochAdvance`): under the address. The model's region
   takes the pointer after it has begun. Only a test that has two
   collections open at once could meet it; none does.

**The fault is shown** by one test a user
(`Tests/KajoVMTests/YoungCollection/BlockingEpochTests.swift`; the file as
it was run and its output in `red/`). Each holds the region open with a gate
on the host's side, beside one Process that allocates:

| user | region's worker | its word | E | collections ended while held, of 3 wanted |
|---|---|--:|--:|--:|
| the shell call (29) | main | 1 | 2 | 0, nursery 1 waits |
| the view call (150) | main | 1 | 2 | 0, nursery 1 waits |
| the client's call (164) | background | 1 | 2 | 0, nursery 1 waits |
| the saver's write (142) | background | 1 | 2 | 0, nursery 1 waits |
| the library's opening (`foreignResolve`) | the host's | 1 | 2 | 0, nursery 1 waits |

The library's opening is held by a named pipe given as the library: the
Mac's loader waits in `open` until a writer comes, and then refuses the file
(`part1/fifo.txt`). Not tried with Linux's loader.

**Relocation shares it**: with the main worker in a region, 4 blocks
evacuated, 4 still held after the look, in `offload` and in `stw`. Nothing
waits for them.

**Each user, and what it and the frames above it hold across the region**,
read from the code:

| user | held in its own frame, and used after the region | an address? |
|---|---|---|
| 150, 164 (`shellPrimitive`) | `m` (the state's pointer and the object memory), `bridge`, `host`, `call` and `answer` (Swift values: `decodeViewCall` copies every String and Float). After: `encode` of the answer. `c`'s oops are not read again | no |
| 29 (`processPrimitive`) | `v`, `r` (integers), the hook | no |
| 142 (`savePrimitive`) | `bytes` (a Swift array), `name`, `saver`, `held` (Swift objects). The stop it made is over and the scheduler released. After: false, or a new String | no |
| the library (`foreignResolve`) | `method`, an oop, used after to root and key the binding: primitive 174's first argument, on the sender's stack; `b`, `layouts`, `lib`, `given` (Swift values), `aci`, `sci` (integers). `names`, `addressClass`, `spanClass` are not read again | no: `method` is an entry, and its stack is scanned by proxy |
| 39 (`primSlowPeek`, tests) | the address of a slot | **yes: keeps its word** |

`foreignResolve` has a second caller, the tests' seam
`resolveForeignForTest`, inside the host's turn in the VM: its method is in
a method dictionary.

The frames above, for all five:

 - **`primitiveSend`** is the one place both engines run a primitive in. Its
   registers are saved before the primitive (`save`), as at a poll. It
   goes on with `result`, the method read back from `Worker.primitiveMethod`
   (an oop, its body pinned for good), `call.receiver` (an oop still on the
   stack) and pointers into the stack; every base is derived again
   (`restore`).
 - **The interpreter** reaches it by `invoke`, whose one offset (`mb`, the
   method's, pinned) is not read after the call, and takes the registers it
   answers.
 - **Native code** reaches it by VT_PRIM (`nativePrimitiveSend`), VT_INVOKE
   and the slow send. `k_prim` (`lower/src/lib.rs`) has across the call the
   worker, two pointers into the stack, the header's, the argument count and a resume index; it then reads the
   answer from the stack and tail-calls the resume function. The wrappers
   keep stack indices and compare what `restore` derived. A unit's own code
   is kept by the code epoch, another word, which this does not touch.
 - **Hazard slots**: taken and released inside `copySlots`' primitive (38)
   and a call of C's copy back; no user of a region takes one.
 - **The go-on and start-over words** (`goingOn`, `primitiveBegins`) are
   counts and a way; the offered, kept and held words name entries, which
   rounds scan by proxy, and are empty here.
 - **The same callers already bear a word that moves inside a primitive**:
   any allocating primitive may collect, and there the word is moved by
   rounds and made quiescent by waits (`serviceRounds`, `waitServicing`),
   through the same `primitiveSend`. `blockingBegin` itself moves it when a
   round is owed. So the callers of a region hold nothing more than those of
   `basicNew`.

What the word kept beside bodies: a dead entry's number is given out again
only after its nursery's collection is done, so it held that up too. None of
the five uses an oop after its region that no root names.

**Whether anything else waits on a region** (from the code): a stop (above),
so a full collection, the marker's two pauses and everything a stalled
allocation waits for; a save, which waits until no other runner is inside
(`otherRunnersInside`); the VM's end, which joins the workers. None of these
looks at the epoch word, and none is changed here. Rounds do not wait.

**How long the calls last** (a scratch copy of this commit that times each
region; M2 Pro, nothing beside it but the run itself):

| user | runs | n | mean | longest |
|---|---|--:|--:|--:|
| 150 | the Mac shell, 10 s, 1000 events, idle and beside the storm (`part1/mac/`) | 12 390 each | 0.006 to 0.008 ms | 4.3 and 4.5 ms |
| 150 | the tools' tests, a toolkit that only counts, debug (`part1/tools.out`) | 1009 | 0.001 ms | 0.015 ms |
| 164 | the tools' tests against the real transport, debug | 155 | 0.008 ms | 0.074 ms |
| 142 | a named save of a 10.4 MB image (`part1/save.err`) | 10 | 2.3 ms | 2.4 ms |
| the library | the kernel's tests (`part1/ktest.err`) | 14 | 0.12 ms | 0.39 ms |
| the library | `dlopen` alone in a C program, a framework's first opening (`part1/dl.txt`) | 5 | | 3.5 ms (WebKit) |

Not known: a call of the toolkit that runs a modal loop or waits for another
process, a save onto a slow or a network disk, a library read cold from
disk or checked by the system first, and all of it on the devices. 29 has no user in the product but
a host that installs the hook; the tests' alone do.
