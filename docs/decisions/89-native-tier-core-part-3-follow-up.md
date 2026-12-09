# The native tier's core, part 3's follow-up: the stale reading fixed, four hazards shown or refuted

The follow-up decision 88 named, built 2026-12-09 by a build agent from
the main session's prompt
(`~/kajo-scratch/native-tier-core/prompt-part-3-followup.md`), verified by
the main session from its files the same day while the owner was away
("Keep working on this, independently"). Starting commit 0110a25; code
commits a7a5026 (item 1), 4d3ee83 (item 5), 9c098f8 (item 4), defc455
(item 2) and 2348ce6 (item 3, the final code commit, 08:39:04); 12ef538,
19a6e7e, addcc4e and 0d6de74 are the doc's "Part 3's follow-up as built"
(`docs/modules/native-tier-core.md`) and a section of
`docs/models/native-tier.md`. Only a7a5026 and 4d3ee83 change files under
`Sources/`. Raw files are under
`~/kajo-scratch/native-tier-core/part3-followup/` and are named relative
to it below. The rule (`rule.txt`) was written at 08:19:23, before any
number it reads; its addendum for the tier's failures at 12:34:18, after
the tier's `gates.log` and before any count.

## Not met, said first

- **The core tier read `failed=2`.** `check/gates.log`, on addcc4e, whose
  code is 2348ce6's: `check-tier done core failed=2 8865s` (part 3's took
  9158 s). Nineteen gates rc 0 and `leftover=0`; `swift-test-load` and
  `tsan-load` failed, each on one test that the follow-up did not write
  or change. The tier was not run again (`docs/PROCESS.md`: a gate that
  fails on something else is investigated and handed back). The two
  tests, counted under the addendum on the head and on 0110a25, the two
  commits interleaved:
  - `ServeSignalTests.aServingTargetEndsInOrderOnASignal(SIGTERM)`: the
    serving `kajo` died of the signal (status 15) and left its socket.
    Beside twelve loops 0 of 10 on the head and 0 of 10 on the start. The
    reading: `serveTarget` (`Sources/kajo/main.swift`) prints its address
    and token and flushes, and only then sets SIGINT and SIGTERM to be
    ignored and makes their sources; the server already answers, so a
    client can open, evaluate and send the signal before the main thread
    reaches those two lines. A fault of the product (decision 69's code),
    seen once, not reproduced.
  - `randomProgramsAgreeWithTheirModel(exhaustedReserveOffload)`, "taken
    > 0" read 0: in none of the configuration's ten seeds did a scavenge
    run out of its promotion reserve. Under the sanitizer beside twelve
    loops 0 of 2 on the head and 2 of 2 on the start, so head 1 of 3 with
    the tier's own run. The same assertion as the known thin
    `exhaustedReserve` (decision 82). The tally is the counter
    `exhaustedScavenges`, which only a stop-the-world scavenge bumps, when
    promotion found no block and objects were kept in place
    (`Nursery/Scavenge.swift`); under `young=offload` such a scavenge is
    the rarer path. Why ten small seeds reach it in some runs and not in
    others is not established. (Corrected by the main session the same
    day, before the next brief: this record, the hand-back and the module
    doc first said "no seed scavenged", which is not what the line
    counts.)
- **One of the three wrappers is neither shown nor refuted.** VT_INVOKE
  calls `primitiveSend`, which uses its method's raw oop after the
  primitive returned failed (`Interpreter/Send.swift`: the bytecodes'
  count, `activate`, the error's selector), and a primitive can stop or
  park in between. Nothing holds the method in that time: no frame
  exists yet and the saved registers name the caller's method. The
  interpreter's own send has exactly this exposure and is older than the
  native tier; part 3 removed one root a method bound late had. No test shows it: the
  order needs a seam inside `primitiveSend`, which the prompt reserved.
- **Item 2 has one test, not one per wrapper.** VT_OVERFLOW is refuted
  with a test; VT_SPECIAL is refuted by reading alone.
- **The broken variant of the stale reading is not found under seeds**:
  0 hits in seeds 1 to 200, and 0 again in the main session's run on the
  head. A forcing test holds it.
- **The cause of the Linux failure is a reading.** The test read 56 of
  56 in all ten counted runs (bf06a67 0 of 3, 0110a25 0 of 3, the head 0
  of 4), so the 55 of 56 that part 3 saw once was not reproduced and no
  forcing condition was built.
- **The install primitive's fault is shown with a stress flag**, not
  with a heap a program filled.
- **The model's code is unchanged**: it holds one method, so two
  retirements in one pass are outside its grain. Its doc says so.

## What was built

**The stale reading (item 1).** `serviceRetired` read the workers' code
epoch words once for its whole pass. A unit that a stop retired after
that reading was judged by words from before its retirement. The forcing
test (`aUnitRetiredDuringThePublishersPassIsJudgedByWordsReadAfterIt`)
needs a point between two units, so the publisher's hook gained
`NativePublishPoint.serviced`. On 0110a25 with only that hook added
(`runs/item1-seam-only.diff`) the test failed with the verifier silent:
`reusedWhileInside=2 unit2WhileInside=3 ... nativeVerifierFailures=0`,
"unit 2's range was given out while worker 1 was inside its code". On the
head: `reusedWhileInside=1 unit2WhileInside=2 reusedAfter=2 ...
epochWaits=1`.

The fix reads the words for each retired unit, after the acquiring load
of that unit's state. That is late enough: a worker that entered native
code before the retiring stop stored its word before it parked, and the
park and the stop's releasing store of `retired` order that store before
the publisher's load; a worker that enters after the stop reads an epoch
past the retirement's. The verifier has a second check: the words are
read again at the reuse itself, inside the publisher's participation, and
a word at or below the retirement's epoch there fails the next stop. The
broken variant `nativeReuseOneReading` restores the one reading and fails
that new check (`nativeVerifierFailures=1 ... with worker 1 inside its
code: its code epoch word read 2 at the reuse`); the old check alone
stays silent on it, as decision 88 said it must.

The module doc has a table of every value the publisher reads and uses
across a point where a stop can fall (`serviceRetired`, `publishNext`,
`resolve`, `publisherLoop`), with why each use is right. Only the words'
reading changed.

**Found on the way: the verifier's marker check was a false alarm under
retirement.** The new seeded scenario failed 6 seeds of 200 with the
switch off. Part 2's check required a frame's native marker to name a
registered unit's range; a marker is a flag (`returnSlow` takes any
marker to the driver, which reads the caller's line again), and a frame
marked before its caller's unit retired keeps its marker. The check now
asks that the index lie in some unit's range. After it: 0 of 200.

**The wrappers (item 2).** VT_OVERFLOW is refuted: `stackOverflow` has no
point where a stop can fall (`growStack` mallocs under the scheduler
lock), and after it the callee is in the new frame, a root. The test
`aCalleeReplacedWhileAWorkerIsInsideVTOverflowIsHeldByItsFrame` replaces
the callee while a worker stands inside the wrapper and collects:
`survived=true landed=false tries=200 answer=4501500`. VT_SPECIAL is
refuted by reading: `specialSend` takes no method, and a closure's
activation reads the block's method again from the closure on the stack.
VT_INVOKE is above.

**The Linux test (item 3).** `groupsArePublishedWhileAProcessRunsThem`
asserted that every publication found a worker inside the VM, and
started the VM and the publisher's thread before its Process existed.
The Process is now spawned before the VM starts. The assertion is
unchanged.

**The install and make primitives (item 4).** Primitive 97 is shown:
its dictionary allocation inside the install's stop falls back to
`collect(extraRoots:)` with the class, the selector and the method as the
only extra roots, and no Process's stack. With the stress flag
`collectAtEveryAllocation`, which makes that same call
(`ObjectMemory/Collector.swift`, read by the main session), an Array held
only by a spinning Process's temp was freed and its entry given to the
new MethodDictionary: `answer=@1 error=primitiveFailed #at: (receiver
MethodDictionary) ... verifierFailures=0`. The main session ran the test
again on the head: the same line. The test
(`Tests/KajoVMTests/ObjectModel/InstallRootsTests.swift`) fails and runs
only with `KAJO_INSTALL_ROOTS_BY_HAND=1` until the fault is fixed. A
fault of the VM core older than this module (the install primitive's);
in a product it needs an allocation to find no room inside an install.
Primitive 143 is refuted: it passes the stop's roots to every allocation.

**The native-loop test (item 5).** Its assertion is an order: when the
publisher found the unit released, the worker's code epoch word was past
the retirement's (`wordAtRelease > retiredAt`), with `leaves > 0` and
`preemptions == 0`. The wait ends on the release or on a quiet stretch
of 60 s (600 s under the sanitizer) in which the worker's word did not
change. The line now splits its time (`stopS`, `epochWaitMaxMs`); part
3's 0.235 s carried no split and could only be read as a thread that did
not run. The broken form, the switch `nativeNoEpochLeave`, ends on a
quiet bound of 2 s with no release (`reused=false quietS=2.0003 leaves=0
... reusedAtEnd=1`).

**The final mark with a whole image bound (item 6), measured only.**
3560 bound methods in every final mark read, six launches a side,
interleaved (`runs/final/read.txt`): the weak step's median 19.7 µs on
the head against 10.5 µs on bf06a67, so the walk of the bound list is
9.3 µs (bound 100 µs; part 1 had estimated 3.4); the work to the sweep's
setup 107.6 µs against 97.4 µs (bound 100 µs and bf06a67's spread of
19.6). Both within part 3's rule. A never-committed patch
(`patches/wait-published.py`) keeps a cycle from starting before
publication is done.

## The bar

- The disassembly diff against 0110a25, made at 08:46:47, after the
  final code commit: `functions compared=404 same=404 differ=0
  unpaired=0` (`runs/disasm-1/list.txt`). `just arc-check`: `names: 162
  of 162 found`.
- The aligned A/B (`check/ab/table.md`) against part 3's control: no row
  costs by part 3's rule; with the hot path's code identical, the
  8-worker rows (`sends` 1.068, `st-ivars` 1.074, instructions at most
  1.002) are the spread decision 72 describes.
- The three native gates rc 0 in the tier; `scripts/native-sends.txt`
  unchanged; the product module's text 3 448 660 bytes under the ceiling
  of 3 529 637.
- By hand after the final code commit, from 09:18 (`gates/summary.txt`):
  `arc-check`, `native-golden`, `native-kernel-test`, `native-cc`,
  `native-late` (st-replace retired 6 and reused 6 at 1 and at 8 workers,
  as in part 3), `seeded`, `model-check` (12 tests), `ios-check`, `apps`
  and the Linux gate's `build golden vm-tests` (566 tests, 0 failed), all
  rc 0; the new and changed suites under the sanitizer beside twelve
  loops, 29 tests, 0 reports.
- By the main session on the head (`verify/`): item 4's test by hand,
  and the seeded search of the new variant, which the agent had run
  before one of its two source commits (0 of 200 broken, 0 of 200
  unbroken).
- The tier's test counts: the VM shard 560 tests (555 before), the
  compiler shard 182, the tools 39; 0 sanitizer reports in every shard;
  the four fuzzers `build=ok`. The margins: one THIN,
  `relocation.runKernel.true.stw` at 724 of 900 s under the loaded
  sanitizer (614 in part 3's), not the follow-up's. Gate times against
  part 3's: `swift-test-load` 558 s (601), `tsan-load` 2839 s (2806),
  `test-release` 201 s (222), `soak` 281 s (274), `linux` 997 s (1066).
- The matrices (`shell-report.py --bar`): no launch failed, no checksum
  wrong, no fallback on the Mac or the iPhone. The oracle ring rows
  missed 2, 8 and 5 frames of 1200 on the Mac and 2, 6 and 2 on the
  iPhone; one Mac storm row under `young=stw` missed 1.

## Decided by the main session while the owner was away

Each can be reversed.

1. The agent's first question, as recommended: a small module holds a
   primitive's method for the primitive's length (the interpreter's
   `primitiveSend` and VT_INVOKE alike) and gives the install primitive
   the stop's roots, with the forcing test of each first. The install
   primitive's fault is shown, so its fix starts without asking
   (`docs/PROCESS.md`); what holding the method costs the send path is
   measured under a rule before it is kept.
2. The agent's second question, as recommended: `kajo serve` ignores
   SIGTERM and SIGINT before it prints its address, with a forcing test.
3. Both, and the random programs' thin "taken > 0" assertion, go
   to one follow-up module, briefed next, before the iPhone's speed on
   `walk`: two of the three failed a tier's gates here.

## Not verified

- Why the tier's two failures came in this run: neither was reproduced
  in its own counts on the head.
- The broken native-loop test (`withNoLeaveAtANativePoll...`) rests on a
  worker that is not preempted for its 60 s slice while the test waits
  2 s; its three kept lines under load read 2.0 to 2.2 s in all. A setup
  that took most of a minute would fail it.
- One of the Linux gate's two VM pieces read `findings_skipped=0` (the
  loaded one this time), the open item of decisions 82 and 85 again.
- `relocation.runKernel.true.stw` at 0.80 of its bound: one run.

## Found, not the follow-up's, not briefed

- The seam `VM.forwardMethods` forwards a method whose frame is live,
  which the redefine primitive refuses (`frameHolding`); a test through
  it trips an assertion in the object memory. The seam does not say so.
