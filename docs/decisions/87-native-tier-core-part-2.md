# The native tier's core, part 2: units and publication

Part 2 of `docs/modules/native-tier-core.md`, built 2026-12-08 and 09 by a
build agent, verified by the main session from its files on 2026-12-09
while the owner was away ("Keep working on this, independently").
Starting commit 5efe47d; code commits e2d8835, 0f1ace4, db74df0, ea08156
and a8da029 (the final code commit); 90bff96 is the doc's "Part 2 as
built". The core tier on a8da029: `check-tier done core failed=0 9103s`
(`~/kajo-scratch/native-tier-core/part2/check/gates.log`; part 5's took
8745 s). Raw files are under `~/kajo-scratch/native-tier-core/part2/`.

Native code can now be published while workers run: a group of a unit
is made findable without a stop and without a lock, by a thread that
joins the VM as a participant for the two line stores. Nothing is
unbound by death and nothing is freed yet; that is part 3.

## Not met, said first

- **One broken variant is not found under seeds.**
  `publishOutsideParticipation` had 0 hits in 2000 seeds. Its fault
  needs a whole forwarding stop between one publication's hash and its
  line store, and the walk that keeps the token nine times in ten does
  not give another thread that long a run at that one point. A test
  forces the order with a hook and fails every run. The other two
  variants are found (200 of 200 and 13 of 200) and are in the gate
  `seeded`.
- **The late-bound oracle on the twelve golden kernels is in no gate.**
  By the rule written first (22:15:22, before its numbers): it joins
  `native-golden` when it adds at most 25 percent of the gate's time,
  and it added 83 percent (150 s against 180 s) when the rule read it.
  It runs by hand (`NATIVE_CONFIGS=lowered scripts/native-check.sh
  late`); the ring bound late and the random programs bound late run in
  every test gate.
- **The agent ran that check before its last code commit.** The last run
  of `native-check.sh late` was on ea08156; a8da029 then moved the
  publisher's cursor. The main session ran it on the final commit: rc 0
  in 95 s, twelve kernels at 1 and 8 workers with the checksum and the
  sends of the run bound at start, 3554 of 3554 and 4490 of 4490
  requests published in the kernel's and the tools' tests, no
  publication took a stop (`part2/verify/native-late-head.txt`). At 95 s
  the check adds 53 percent, still past the rule's bound.
- **No method-replacing step in the random programs.** The vehicle's
  requests are fixed at the bind; a method made at run time has no
  group in any unit. The step waits for part 3 (a replaced method's
  group leaves) and for the module after (a compiler in the process).
- **The stop verifier's cost under load was not measured.** It walks
  every bound method and every Process's stack at every stop, in checked
  builds. The VM shard of `swift-test-load` took 318 s against 325 in
  part 5's tier, so no cost shows there.
- **One row of the A/B is near**, not "costs": `alloc` at 8 workers,
  median 1.013 against a spread of 0.002, fastest launch 1.033,
  instructions 1.005 (the rule asks for past 1.005). The agent called it
  placement; `stopWorld` did change (two lines), so placement is not
  shown and the cause is not established. Every 1-worker row is within
  its spread but `ivars` (1.002 against 0.001).

## What the brief left to the code

The protocol is the model's, step for step; the model's code and tests
did not change, and its doc has the steps as built. Three things the
brief did not say:

1. **A forwarding stop must rewrite the pending roots.** `becomeForward`
   rewrote the root registry, the class table and the heap, and never
   the pending roots. A request's root would have named a freed entry
   after a class redefinition. `forwardPendingRoots`
   (`Processes/External.swift`) runs after the redefine primitive's
   `becomeForward`.
2. **The verifier needs the group each publication wrote.** Without the
   hash comparison two requests can publish into one line, and the
   second leaves a line whose hash is right. The bound list keeps each
   publication's group and the verifier fails a line that names
   another.
3. **`VMConfig` may not grow.** New fields moved every later field of
   `VMConfig` and `VMState`, and 82 functions of the hot path differed
   by an offset. The tier's settings sit behind one reference
   (`NativeTierConfig`) in the slot the old field had.

## What was built

- **One resume table**, reserved once for 2^22 entries and never moved.
  Its address is one load from the worker's state (`W_RESUME`) for all
  four readers: the generated return, a primitive method's activation,
  `k_block_fallback` and `nativeResume`. The interface version is 2 (a
  module's descriptor ends with its resume base and its unit, a group
  record is 64 bytes with its unit) and the layout hash moved
  (`W_RESUME`, `W_NCROSS`), so every older module is refused at bind:
  `nativeRefused=interface_version_1,_this_VM's_is_2 nativeBound=0`.
- **Units.** `kajo aot --units N` splits the methods by their hash into
  N objects, each lowered with its resume base and its unit number.
  Unit 0 holds the one trampoline, `kajo_enter`, and is registered at
  the bind.
- **Publication** (`publishNext`, `Sources/KajoVM/Native/NativeUnits.swift`):
  the request a pending root, the unit's entries written whole, the
  publisher enters the VM as participant `workerCount + 2`, the hash
  compared again, `line.group` then `line.activate` as releasing
  stores, the bound list, `leaveVM`. No method epoch. The publisher has
  no epoch word: it reads only a method, its bytecodes and its literal
  frame, each pinned for good (the main session read both halves:
  `makeMethodObjects` and the loader pin them, and relocation runs only
  when the image pins).
- **The test vehicle**: `kajo run|test --native <unit>` once per unit
  with `--bind-late` (and `--bind-late-us <n>` between publications);
  `--count-unit-returns` makes every generated return count a return
  into a caller of another unit (`nativeCrossUnitReturns`; the test
  vehicle only). Over the twelve kernels 691 million returns crossed
  units; `arith` and `floats` have none.
- **A verifier at every stop** (`verifyNativeAtStop`, with the stop
  verifiers): every bound line names the group its publication wrote,
  of a registered unit, on a method whose hash is the group's; every
  native marker in a Process's stack is an index of a registered unit.
- **Counters** on the run line: `nativeUnits`, `nativeBindLate`,
  `nativeRequests`, `nativeUnitsRegistered`, `nativeGroupsPublished`,
  `nativeRequestsDropped`, `nativeHashCompared`,
  `nativePublishedWhileRunning`, `nativePublicationStops` (0
  everywhere), `nativeCrossUnitReturns`, `nativeVerifies`,
  `nativeVerifierFailures`.
- **Three broken variants** as test switches, each with its row in
  `SwitchTableTests`: `publishWithoutRecheck` (`recheck=false dropped=0
  nativeVerifierFailures=1` against `recheck=true dropped=1 ...=0`),
  `publishOutsideParticipation` (`outside=true ...
  nativeVerifierFailures=1`), `publishLineBeforeUnit` (`broken=true
  stopsAtLined=2 nativeVerifierFailures=1`). "`activate` before
  `group`" is not built: it fails no named check (the model: only a
  claim that is not a safety claim breaks; the frame takes the slow
  return and goes on interpreted).

## The bar

- The model: `just model-check` rc 0, unchanged.
- The hot path with nothing bound late: `interpret` identical
  instruction for instruction (1543 instructions), and so are
  `pollSlow`, `pollAndSend`, `pollAtJump`, `specialSend`, `returnSlow`,
  `doReturn`, `invoke`, `activate`, `enterVM`, `leaveVM`. The diff
  compared 399 functions of seven objects: 363 the same, 36 different
  by design (`stopWorld` and its 27 specializations, `markCaller`,
  `nativeResume`, `nativeContinue`, `interpreterLeavesForNative`,
  `drive`, three of `Interpreter`), 2 it could not pair, both compiler
  helpers. `just arc-check` rc 0.
- The aligned A/B against the start measured against itself the same
  night: no row costs, two near (above).
- A module bound at start: the three native gates rc 0,
  `scripts/native-sends.txt` unchanged, the product module's text
  3 448 660 bytes under the ceiling of 3 529 637 (smaller than part
  5's: a resume is one load now).
- Late binding: the oracle, the kernel's 271 and the tools' 332 tests
  bound late (the main session's run, above).
- The tier's tests: 542 in the VM shard (532 before), 4 in the random
  shard (3 before), 0 ThreadSanitizer reports, twelve of twelve loops
  alive; the four fuzzers `build=ok`.
- The matrices: no launch failed, no checksum wrong, no fallback. The
  oracle ring rows missed 5, 2 and 5 frames of 1200 on the Mac (7, 7
  and 10 in part 5's) and 1, 5 and 8 on the iPhone (1, 5 and 36); the
  hog rows miss by design.
- Gate times against part 5's: `swift-test-load` 616 s against 473 and
  `soak` 253 s against 187 (the random programs bound late), `linux`
  1027 s against 886 (a full build there, 50 s, and the new tests),
  `tsan-load` 2789 s against 2844, the rest within a few seconds.

## Decided by the main session, and the owner may reverse each

- The late check on the twelve kernels gets a gate: it joins the weekly
  run in part 3, which changes the script again and adds retirement to
  it. Not `native-golden` (the rule). A script no gate runs is wrong by
  the next module.
- No scenario is built now to let seeds find
  `publishOutsideParticipation`; the hook test forces that order on
  every run.

## Not verified

- **A false alarm of the new verifier, read and not shown.** A
  late-bound method that a redefinition forwards keeps its entry in the
  bound list. If its table entry is later reused by a recompiled method
  that is published as another group, the verifier reads "names a group
  other than the one its publication wrote". It needs two redefinitions
  in a narrow order. Part 3 removes an unbound method from the list;
  its prompt asks for the test.
- The kernel's and the tools' tests bound late run in a release build
  with the verifiers off, and every request is published before a test
  replaces a method, so no request is dropped there. The comparison's
  drop is reached only by the Swift tests' hook.
- `FACTS_VERSION` is still 1 though the facts gained four constants. The
  library and `kajo` are built together in every gate; a stale library
  beside a new `kajo` was not tried.
- One wait of the new tests prints no margin of its own.
- Generated code is invisible to the sanitizer, as before.
- Why `alloc` at 8 workers read near (above).

## Found and not this part's

- ThreadSanitizer's symbolizer deadlocks against a concurrent `dlopen`
  while it writes a report (`part2/gates/tsan-hang-sample.txt`). One
  race report from tests that load libraries side by side can hang a
  sanitizer gate where it should fail it. The race it was reporting was
  the part's own (the publisher's cursor beside the thread handle in
  one struct) and is fixed in a8da029.
- `just seeded` run by hand from an agent's shell failed at once:
  `script` read a socket as its standard input. With standard input
  from `/dev/null` it passes; the tier's own run passed.

## Open questions

1. Does the late check join the weekly run (built in part 3)?
   Recommended: yes.
2. Is a scenario with a long forwarding stop added so that seeds can
   find `publishOutsideParticipation`? Recommended: not now.
