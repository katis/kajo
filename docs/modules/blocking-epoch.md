# A blocking region lets the epoch pass: a host call that lasts kept every young collection waiting

## Status

Brief, 2026-12-31, by the main session. Item 1 of `docs/OPEN.md`, "Next,
in order": found by the review of decision 169 and not fixed there. A
change to a concurrent protocol (the epochs of the young collection and
of relocation, the blocking region): it starts in the model.
Built 2027-01-01, parts 1 to 5 ("As built", below), before its review.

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
| the library (`foreignResolve`) | `method`, an oop, used after to root and key the binding: primitive 174's first argument, on the sender's stack; `b`, `layouts`, `lib`, `given` (Swift values), `aci`, `sci` (integers). `names`, `addressClass`, `spanClass` are not read again | no: `method` is an entry, and its stack is scanned by proxy. **Wrong about `layouts`: it carries the oops of the structures' classes and layouts, which no root named (the correction below)** |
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

**Corrected 2027-01-01: that last sentence was wrong, and so was the library's
row.** The review's first reading found it. `foreignStructureLayouts` reads
each structure's class and its layout Array and keeps their oops in
`layouts.guards`, a Swift array; they were rooted only after the region. I
had listed `layouts` among the Swift values without opening its fields. The
oops were not rooted before this module either, so the old code could root a
free entry; with the word quiescent the collection also ends, the entry is
given out again inside the region, and the class's next layout can lie in it.
The two then compare equal and every later call packs by the old layout. Shown
by the reviewer's run (`review1/probe-quiescent5.txt`) and by
`ForeignResolveRootsTests`; fixed by rooting before the region ("As built",
"After the first reading").

The five, read again under both halves (no address, and no oop used after
that no root names), from the primitive's entry to its return:

| user | oops read before the region | used after it |
|---|---|---|
| 150, 164 | `c`'s receiver and arguments, the argument Array's elements; `ViewCall` and `ShellValue` have no field that is an oop | none. `encode` makes its answer new from a Swift value, or answers nil, true or false, which are pinned for good. `goingOn` keeps a way, no oop |
| 29 | `c.arg0`, for its integer | none: an integer is made |
| 142 | `c.arg0`, for the name's bytes; everything `saveImageWithProcesses` held in its stop, which has returned | none: `falseObject`, or a new String. `SavedImages` holds bytes |
| the library | `method`; the structures' classes and layouts; `names`, `addressClass`, `spanClass`, the Array of classes | `method` and the classes and layouts, **rooted before the region now**. `aci`, `sci` and a guard's `classIndex` are indices of the class table, which only a stop changes, and a stop waits for the region. `b` is Swift strings and kinds, `lib` a Swift string. Then true, or a new String |
| the frames above | `call.receiver`, `primitiveMethod`, the sender's stack | the receiver is on the stack (read again only for an error's record). The method is old and pinned for good: an old entry is freed only by a cycle whose pauses are stops, which wait for the region. Native code's `method` is read after it by a test's hook alone |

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

## As built

Parts 2 to 5, 2027-01-01. Work files in `~/kajo-scratch/blocking-epoch/`.

**What is not met, first.**

 - **A stop still waits for a region**, as the brief has it ("no change to
   what a stop waits for"). So a host call that lasts still holds up a full
   collection, the marker's two pauses, a save and every other stop, and
   once one of those is asked for, every other worker with it, at its next
   poll. What is cured is the epoch wait alone: young collections with no
   stop asked for, and the relocator's frees. The model says the same: a
   region that returns only after a stop is a deadlock (`aStopWaitsForARegion`).
   How often a long host call meets a stop in a program is not measured.
 - That no product user holds a body pointer, or an oop it uses afterwards
   that no root names, is by reading ("As measured"), not by a check, and my
   first reading missed one user of five under the second half (the
   correction there). `holdsBody:` has no default, so a new user has to say;
   it does not ask about oops.
 - An opening that the loader itself makes slow (the named pipe) is tested on
   the host's worker only, through the tests' caller of `foreignResolve`, and
   on the Mac only. From a Process on a background worker, through primitive
   174, the region is held by a test hook and not by the loader
   (`ForeignResolveRootsTests`, since the review's first reading).
 - **A host that comes back into the VM from inside its call, on the same
   worker**, is neither modelled nor tested. `ShellCallbacks.views` and
   `client` forbid it (`Shell/Shell.swift`); nothing checks it, neither
   `ShellVM.runTurn` nor `runMainTurn` (`Workers/Run.swift`). A toolkit's own
   modal loop that turned the main worker would do it. By reading, it was
   broken before this module and is in one point less so:
   - *Before*, the nested turn's `leaveVM` left the word quiescent
     (`epochQuiesce`) and `blockingEnd` did not touch it: the outer primitive
     went on in the heap with a quiescent word until its next slow poll or
     slice. Now `blockingEnd` stores 0, E, the word.
   - *As before*, during the nested turn `blocking[i]` stays true, so an
     opener acknowledges this worker by proxy and scans a stack that runs
     (`runRound`, `YoungCollection/Rounds.swift`).
   - *As before*, the nested `leaveVM` leaves `inside[i]` false
     (`youngLeaveLocked`) and nothing sets it again when the region ends, so
     `runRound` acknowledges this worker by proxy with no scan until its next
     `enterVM`: an object its stack alone names can be freed.
   - *As before*, a slice in the nested turn sets the worker's `current`,
     `stackBase` and saved registers (`runSlice`) and nothing puts the outer
     Process's back, so `primitiveSend` would store the outer call's answer
     by another Process's registers.
   - *As before*, and the worst of them (the review's fifth reading, shown
     by its run on b68f4f8d): the nested `enterVM` counts the worker in
     `active` a second time (`Workers/Safepoint.swift`), it can park once,
     and `stopWorld` waits for the parked and the away to reach `active`: a
     stop asked for during the nested turn never ends. A shell hook that
     turned the main worker for at most 2 s while another thread asked for a
     stop: the stop had not ended in 15 s, `active` 3 and `parked` 1; with
     the same hook and no nested turn it ended. By reading, a stop asked for
     before the nested turn enters holds that `enterVM`, while the stop waits
     for the region: the same standstill.
 - Not run, for after the review: `just check` and every other gate, every
   sanitizer, the seeded build, Linux. By reading no seeded scenario enters a
   region, so its held seeds should stand.
 - **`just arc-check` was red once on this module's change**: the table in
   `scripts/check-hot-path-arc.sh` names `blockingBegin` by its arguments, and
   they changed. The name is corrected; green after.

 - **Places that may block and have no region** (read by the review's first
   reading and by me after it, not run; older than this module, not
   changed). While one of these blocks, its worker polls nothing, is
   acknowledged for by nobody and keeps its word, so rounds and the epoch
   wait both stand behind it:
   the kernel's event primitive (140), which calls the host's sink on any
   worker (`ObjectModel/KernelPrimitives.swift`): in a generated app that
   writes to standard output (`appTranscriptSink`, `KajoApp/Application.swift`),
   which blocks when a pipe nobody reads is full. The command line's sinks are
   the same: `kajo run` writes the Transcript to standard error
   (`kajo/main.swift`) and `kajo test` every event to standard output under a
   lock (`EventCollector`, `kajo/Test.swift`), so there a second worker with an
   event waits at the lock too. `Headless.swift` only hands the line on
   (`eventHook`);
   primitive 161, a line of the development protocol to `callbacks.events`
   (`Shell/ShellPrimitives.swift`);
   primitive 148 and the file read beside it, whole files written and read
   (`filePrimitive`, `ObjectModel/LiveClasses.swift`).
   Primitive 152 calls the host's `release` with no region too; the app's
   callback only queues a block for the main thread (`KajoApp/ShellRuntime.swift`),
   so it does not block today, and another host's could. Of the same kind is
   `hooks.wakeMain`, which a worker calls inside the VM when a main-affine
   Process becomes ready (`wake`, `Processes/Scheduling.swift`) or a signal
   from outside finds no worker to drain it (`Processes/External.swift`):
   today's hosts queue a block for the main thread (`KajoApp/ShellRuntime.swift`)
   or signal a semaphore (`KajoDev/Target.swift`), and neither waits.

**The fix.** `blockingBegin` makes the worker's word quiescent, in the mutex
hold that marks it blocking and after the last owed round (a round's service
advances the word). `blockingEnd` clears the mark under the mutex and then
stores the word as `enterVM` does (`epochWake`: 0, E, the word). Both take
`holdsBody:`; with `true` the word is kept as before. Of the brief's two ways
this is the second, the epoch rule alone. Going away would also have taken
the worker out of a stop's count, and then a stop may forward or free what a
primitive's own frame names, as `foreignResolve`'s method: each user would
need what a call of C has for that (roots, a door, flushed caches). That is a
module of its own, and the one that would end the first point above.

The epoch part does not ask whether there is a young collection: with
`--young stw` a region had no effect at all, and the relocator runs there.

**Each place the word is newly quiescent or newly moves**, and what the
worker holds there:

| place | what it holds | the order |
|---|---|---|
| `blockingBegin`, five users | nothing the rule protects, in the primitive and in the frames above it ("As measured", the table and the list) | the word := quiescent (release): every access the worker made through a body is done before it. Under the mutex, after the owed rounds |
| `blockingEnd`, the same | the same: nothing of the heap is read between the host's answer and the end | the mark cleared (mutex); 0 (seq_cst); E (seq_cst); the word (release); only then does the caller read the heap |
| `primSlowPeek` (39) | an address: **keeps its word** | none. It takes the address after the begin now, as in the model, not before |

What others see during the way back:

 - *a round's opener*: before the mark is cleared it acknowledges by proxy;
   after it, it counts the worker, which answers at its next poll;
 - *a collection, or a block, that takes its epoch now*: it reads quiescent,
   and then the worker's later load of E sees the new one (both seq_cst); or
   it reads 0 or an older E and waits for the worker's next slow poll or
   slice, as for one that entered;
 - *a stop*: none runs. The worker was counted all along, and the stop
   waits until it parks.

**The models** (`docs/models/young-collection.md`, "2027-01-01";
`docs/models/relocation.md`): a region whose call returns only after a
collection. With the word kept it is a deadlock in every such form; quiescent,
every claim holds; quiescent under a pointer, claim 4 breaks. Without the 0
the young protocol holds, its rounds order the return, and the relocator's
breaks (`aRegionsReturnNeedsTheZero`). The 198 names of the earlier result
lines of these two models keep their states and transitions
(`model/before.txt`, `model/model-check.txt`).

**The tests** (`BlockingEpochTests.swift`; header for what ends a run):

 - `collectionsEndWhileTheRegionIsHeld`, each of the five users: three
   collections end with the region held throughout. It could pass with the
   fault only if three collections ended past a word below their epochs: one
   at most can. It could fail without the fault only by its 600 s ceiling,
   which says so.
 - `withTheWordKeptInARegionTheCollectionStands` (`regionKeepsEpoch`), the
   same five: a collection waits with the region's worker's word below E. It
   could pass without the fault only if a worker in a region had a word below
   E, which is the fault.
 - `evacuatedBlocksAreFreedWhileARegionIsHeld`, both young modes: 4 blocks
   evacuated, none left; with the variant all 4. No thread of the VM's runs, so
   no order is open.
 - `aRegionsEndStoresEpochZeroFirst` (`regionBackSkipsZero`), both modes: held
   between the load of E and the store, the worker's offset points into the
   block being evacuated. It stays; in the variant it is freed.
 - `itsOwnNurseryIsCollectedInsideTheRegion` (asked for by the review's third
   reading, whose probe it is made from): the main worker flips, enters a
   region, and the collector, held before H0 until then, runs its collection to
   the end while it stands there; before this module the epoch wait stood until
   the region ended. What its stack alone names was young, moved, and reads the
   same after 3000 more Arrays over the collected half.
   `withTheWordKeptItsOwnNurserysCollectionStands` is the variant.
 - `whatTheRegionsStackHoldsIsWholeAfterIt`: an object of the allocating
   worker's nursery that the region's stack alone names reads 42 after three
   collections. Since the third reading that nursery's first collection is held
   before H0 until the region is entered, and the test reads the object's young
   bit there and that it moved: until then the object could have been old by
   the time the region began, and the test have shown nothing.
 - Both are safety tests of the proxy's scan, not of the new rule. The variant
   that shows it drops that scan alone (one line of `runRound`, in a scratch
   copy: a region's stack is not scanned by proxy, a worker's own
   acknowledgements are as ever). The third reader's run of it on the test
   before its correction: red 10 of 10 in a release build
   (`review3/held-noproxyscan.txt`). Mine on both tests as they are: red 5 of 5
   in a debug build, the value lost (`runs/noproxyscan.txt`). What stood here
   before, `handshakeStackScan` off, is weaker evidence: it turns off every
   stack scan, the workers' own too.
 - A scratch copy in which 39 says `holdsBody: false` fails
   `edenIsReusedOnlyAfterEveryWorkersEpoch` (`runs/scratch-variants.txt`).

20 of 20 in a debug build and in a release build, alone and beside twelve busy
loops, both suites as they are after the review's fourth reading, the two
own-nursery tests and the held object's corrected test among them
(`runs/debug-alone-4.txt`, `debug-loaded-4.txt`, `release-alone-4.txt`,
`release-loaded-4.txt`; no loop was left after any set): in all 80 runs each
variant showed its fault and each fixed arm passed.

The sets before them, and which tests stood beside what. After the first
reading, alone and loaded in both builds (`runs/debug-alone.txt` and its three
sisters): without the own-nursery tests, and with the held object's test in its
old form. After the third (`debug-alone-3.txt`, `release-alone-3.txt`): with
them, alone only, and with an order in them that could stand for 600 s on
correct code. The owner took its region by a word the collector's thread sets;
had that thread woken later than the owner takes to fill its other half, about
377 short turns, each would have waited for the other. The fourth reading found
it with a 3 ms sleep after the collector's wake. The owner now goes by its own
flip. In a scratch copy with that sleep the corrected tests pass 3 of 3 and
those of 5407db20 wait their ceiling out 3 of 3 (`runs/late-collector-fixed.txt`,
`runs/late-collector-5407db20.txt`; the ceiling cut to 15 s there). Those
runs failed and named no test, the ceilings being said on the VM's threads;
they are said on the test's now, and name it
(`runs/late-collector-ceiling-named.txt`). The region
suite ran once under the native engine, before the third reading.

The sets older still, kept as `*-1.txt`, and what stood beside each. The script
`runs/twenty.sh`, asked for no loops, started two (`seq 1 0` counts down on the
Mac) and left them: its first release set "alone"
(`release-beside-two-loops.txt`) had those two beside it, and the release set
after it fourteen. `release-alone-1.txt` is the repeat after the script was
corrected. `debug-alone-1.txt` is older than the script and was made without
it; the two loops that were found had started with the release set, nine
minutes later. It was repeated all the same.

With 20 ms after an idle worker's wake, 15 ms at a collection's start, 10 ms
between E and its wait and 5 ms in `blockingBegin`, in a scratch copy, 5 of 5
(`runs/sleeps.txt`, before the reading).

**The cost** (rule 6; `cost/rule.txt`, written before the builds;
`cost/bench.txt`): a host whose call does nothing, aligned builds, the base
built twice, three runs an arm with the order rotated, the median, in ns a
call.

| row | base ns (fastest) | control / base | head / base | fastest head / base | instructions base, head |
|---|--:|--:|--:|--:|--:|
| 29, main worker | 37.24 (37.18) | 1.000 | 1.041 | 1.040 | 702, 743 |
| 150, main worker | 144.23 (144.14) | 1.015 | 1.003 | 0.995 | 2596, 2570 |
| 164, one worker | 134.52 (132.11) | 0.999 | 1.016 | 1.035 | 2508, 2482 |
| 164, two workers at once | 123.41 (123.37) | 1.028 | 0.917 | 0.913 | 2534, 2499 |
| 29 beside a worker that allocates (information) | 38.22 (38.17) | 1.002 | 1.043 | 1.043 | 1311, 1388 |

Met, every row under 1.05. On the barest call a region's begin and end cost
about 1.5 ns and 41 instructions more. On the rows of 150 and 164 the head runs
26 *fewer* instructions a call than the base, the same in every run, though
the region's own code is the same as in the first row: some 67 instructions
went elsewhere on that path. The cause is not known (the builds are removed;
both rows go through `shellPrimitive`, whose code the compiler made again), so
those rows say that a view call is not slower and not what a region costs it.
The barest row's base is 37 ns, so its 1.041 is near the bound by size and not by spread (its
runs agree within 0.3 percent). `interpret` starts at 32 mod 64 in the head
and at 0 in the base, the place that has read slower here before, so the
placement does not flatter the head. The rule's own check, that every call
reached the host by its printed count, is met for 29 and 150 and **not for the
two rows of 164**: the bench's callback for the client counted nothing, so
they print `hostCalls=0`; that each call entered its region is shown by
`regions=`, and that the callback ran by the code alone. A first set of
readings stood beside two busy loops that a script of mine had left running; it
is kept as void
(`cost/void-beside-two-loops.txt`: 1.041, 0.998, 1.023, 0.997).

**After the first reading of the review** (2027-01-01; the findings are in
`review1-findings.md`, the file names are of the scratch directory):

 - **What a binding is resolved from is rooted before the library is opened**
   (FFI-43). `foreignResolve` takes the roots of the method and of every
   structure's class and layout right after it has read them, for all its
   ways (a host's table too), and every refusal after that gives them back:
   no such library or function, no signature, a full table. There is no
   safepoint between the reading and the roots. So a round the worker
   acknowledges later finds them in the pending table, which a collection
   scans after its H1, and what it reads after an acknowledgement the
   deletion barrier keeps. The comparison of `foreignStructuresCurrent` is
   sound again: a layout that was let go of keeps its entry, and a new one has
   another oop.
 - That nothing between the reading and the roots may park is checked in a
   debug build since the second reading (`noStopBegins`, `noStopEnds`): a park,
   a chunk's poll and an allocation's slow way fail there as the stop verifier
   does. Shown once in a scratch copy that allocates between the two
   (`runs/nostop-scratch.txt`). It does not see an allocation that finds room
   at once, which is no safepoint, nor a service of rounds alone.
 - The order is made by a hook inside the region (`whileOpening`): red with
   the hook alone added to ddb6d7d9 (`red/resolve-roots-red.txt`: the entry
   free, taken by the second layout made, C read the old one's 9 bytes twice);
   after the fix the entry is not free, the first call says the class changed,
   the second reads 4. The broken variant is `resolveRootsLate`.
   `aRefusedBindingLeavesNoRoot` counts the pending roots before and after
   each refusal (since the second reading also a library that cannot be
   opened, and a sealed image's table).
 - Two waits of `BlockingEpochTests` for a region to be entered had no end;
   they have a ceiling of 600 s that says so now, and so have the joins of the
   test's own threads and the letting go of the pipe.
 - Run again after it: calling C's suites with the young collection's and
   relocation's in the release test build (272 tests, all passed; the watcher's
   test below left out), `just model-check`, `just arc-check`, the kernel's
   tests with two workers (501 of 501).
 - Nothing was added to a view call's or a client's call's path: the roots
   are `foreignResolve`'s, which runs once a binding, and the regions' code
   did not change. So no new cost run.

**What was run**: the VM's suites for the young collection, relocation, the
workers, Processes and the nursery, calling C's, the saves', the serving's and
the tools' in the release test build (409 tests, `runs/suites-release.txt`; the
random programs left out; three comments changed after it);
all passed but one (below). `just model-check`, `just arc-check`, the kernel's
tests with two and with eight workers (501 of 501 each). Warnings on a clean
build of the product: 1 before, 1 after. The tests' build has one more, in
`ForeignResolveRootsTests.swift` (`nonisolated(unsafe)` on a constant of a
sendable type, as two older lines of `ForeignStructureStaleTests.swift`
have; the review's fifth reading).

**Seen beside it, not changed**

 - `ForeignParallelTests.theWatcherCountsNoCallSeenTwiceInAStop` failed in
   that run, both arms: the watcher took no look in 3140 stops. It enters no
   region after its library is open. Run alone in the release build it fails
   on 58b7f830 too: one arm of two with nothing beside it, both beside twelve
   busy loops (`runs/watcher-base-release.txt`, `runs/watcher-loaded.txt`).
   In a debug build it passes, and in the nights' whole release bundle too,
   after 43 to 290 stops. Why it needs the whole bundle is not known.
