# 156. What a worker keeps across a stop: the crash fixed, and what the review and the sweep found

2026-12-27. One build agent, four commits (52a0342f to acf587ff; the last
change to product code is 99da1944) and one of the main session's to two
tests (8c835472). The brief, what was measured and what was built:
`docs/modules/kept-across-stops.md` ("As measured", "As built", "The
sweep", "The heavy checks"). Second build under step 4a of
`docs/PROCESS.md`: a review agent read the fix before any gate ran.
Checked by the main session under a rule written before the review's
findings were fixed and before any gate, cost number or reading
(`~/kajo-scratch/kept-across-stops/verify-rule-part3.txt`, the readings
at its end, the main session's own runs in `verify/`).

The fault (155, part 1 of this module): an object that only a local of
the VM names was no root of a stop its worker parked for. A program with
no stress flag died of signal 11 in 0.15 s: six Processes sending a
three-argument message nothing understands beside a full collection.

## What is not met, first

 - **`tsan-load` was red once, on one test, and is green on the final
   commit.** On 99da1944 (9685 s, no sanitizer report)
   `DevProtocolTests.noSessionWithoutTheToken` got no reply to
   `protocol.describe` within 60 s, its Process running with no frames:
   the entry of `docs/OPEN.md` word for word, seen twice before this
   fix on another test. The request had a plain 60 s where an evaluate
   has 300 under the sanitizer, and printed no time. The main session
   gave it the 300 and a margin line (8c835472, two test files) and ran
   the gate whole once more under a rule written first: rc=0, 9548 s,
   no report. The three requests took 37.3, 40.3 and 15.2 s there
   against 0.17 s in a debug build with no load. So the request is
   slow under the loaded sanitizer, two thirds of its old bound in a
   run that passes, and why is not known. That the red run's request
   was slow and not stuck is inferred from that: nothing printed its
   time. For about three minutes at the first run's start the build
   agent ran a script beside a gate that wants the machine alone.
 - **`tsan-load` is at 0.88 of its bound**: 9685 and 9548 s of 10800 in
   the daytime, 7794 the night before. The compiler shard is 8620 s.
   Nothing was moved; the weekly run of 2026-12-28 reads it next.
 - **Four leads found beside the fix are not fixed**, each read, none
   shown by a run (`docs/OPEN.md`): `redefine` walks earlier versions of
   methods while it allocates their stubs, and a collection in one of
   those allocations frees the ones not yet reached; a finalization's
   signal has no root of its own; the uses of an `ExternalBytes`' memory
   are keyed by the oop of a cell another Process can make garbage
   during the call; `growBucket` compares a bucket by oop after an
   allocation that can wait (the review's). SAFE-18 as worded does not
   hold at `growBucket` until that one is settled.
 - **The model has one word and the code two.** The doc argues that a
   second word adds no interleaving (the same stops, rounds and forwards
   read and rewrite both in the same steps); that is an argument, not a
   checked model.
 - **The kernel image's broken variant is not a kept test**: a `ShellVM`
   has no option for the switch. It was made by hand (the switch's
   default changed in the working tree): 4 to 9 wrong sends in each of
   five Processes, 3 runs of 3. This settles part 1's inference: the
   kernel image had the fault.
 - **The bar's programs at the bar's sizes are by hand** (the agent's
   probes in scratch, 600 and 1200 million sends); the committed loops
   are the same programs at 6 x 20000 and 6 x 40000 sends, bounded by
   stops that met a kept object.
 - **The run that ended at its bound, by inference only**: on
   2026-12-26 six Processes beside one that calls `allInstances`
   (256 KB nursery, release) died twice and once ended at 150 s with
   five of six not done. Run again after this record's push, on
   3ba3f01f, under a rule written first: six of six end in 2.3 and
   6.8 s with nothing wrong
   (`~/kajo-scratch/kept-across-stops/after-fix/`). That the stall was
   this fault is inferred from its not coming again.
 - **Not run**: `test-release` whole (the new suites five times in
   release by the main session, twenty by the agent), `fuzz`, `ab`, the
   matrices, any device. Linux: the fast gate's `linux` only.
 - **Expected results changed**: none that a gate compares.
   `SwitchTableTests.swift` gained one struct of six rows. In two tests
   `protocol.describe` waits 300 s under the thread sanitizer where it
   waited 60 (8c835472).

## What was built

 - `Worker.kept` (was `youngHeld`): the one object a slow allocation
   keeps (`keeping:`). Set by `allocateYoungSlow`, `allocateOld` and
   `collectOwnNursery`, cleared by who set it.
 - `Worker.held`, new: an object one function holds across allocations
   it makes itself. `doesNotUnderstand` holds the selector;
   `createProcess` holds the method and reads it back.
 - Both are roots of every stop (`gatherRoots`) and of the worker's own
   round acknowledgements (`scanOwnStack`); a forwarding stop rewrites
   both. The stop verifier checks that both are 0 at every `park` and at
   `leaveVM`. Row SAFE-18; six broken variants (`KeptTestSwitches`).
 - The allocation's fast path is unchanged: `interpret`, `pushNewArray`,
   `pushClosure` and `primBasicNew` are the same instruction for
   instruction; `park` and `leaveVM` gained nine instructions each,
   `doesNotUnderstand` four stores.

## What the review and the sweep found

The brief's part 1 read the callers of `keeping:` and concluded that one
word is enough. The review agent (four minutes, its own probe) found an
object no caller ever passed: the selector of a `perform:` that nothing
understands. `perform:` shifts the arguments over the selector's stack
slot; a Symbol made at run time is in no method and the symbol table is
weak; a full collection in either allocation of `doesNotUnderstand`
freed it, in another worker's stop and in the worker's own. Older than
this module. It also found that a nested keeping wrote a stale local over
a word a forward had rewritten (not reachable in the product today).

The main session asked for a sweep of every site that allocates or can
wait, with what holds each oop used after it (the table is in the
module's doc). It found one more of the same kind, fixed with the same
word: the method a new Process will run, which another worker can
replace or forward while the Process is allocated. And the three leads
above. Five rows of the table were read against the code by the main
session, chosen before the table was read; all five agree.

## Measured

 - The bar, each three runs, 0 wrong and no signal: the kasm loop under
   the host's full collection with a 256 KB nursery (3754 stops, 272 to
   330 of them met a kept object) and 4 MB (621, 31 to 54); the kernel
   image under `Smalltalk garbageCollect` at both sizes; the structures
   build's probe, 0 of 2400. One of each run again by the main session:
   3738 stops and 271, 0 wrong; 335 collections, 0 wrong; 0 of 2400.
 - Cost, a rule written in the brief, aligned release builds, seven
   rounds, medians, bound 1.02: Arrays made and dropped 0.987 with one
   worker and 0.987 with eight; a message nothing understands 0.999 and
   0.997; the control (start against start) 0.993 to 1.003.
 - With each broken variant the made order fails as its test says; the
   main session read one print for each of the six switches.

## Gates

On 99da1944: the fast gate `failed=0` (1460 s); `seeded`, `model-check`
and `soak` rc=0; `just arc-check` green with no count changed.
`tsan-load`: on 99da1944 rc=1 as said above; on 8c835472 rc=0 in 9548 s,
five bundles (810, 452, 44, 17 and 2 tests), no sanitizer report
(`verify/check-tsan-load-2/`). The two tests fixed in 809daad3 made
their stress in it: the relocation case `young=91 cycles=3`, the opener
`young=1`. The docs check (`check-tier-test`) on the commit of this
record.

## Not verified

The agent's twenty release runs and its disassembly diff were read from
its files, not made again. The cost table was read, not measured again.
The four leads were read in the code and no run shows any of them.
