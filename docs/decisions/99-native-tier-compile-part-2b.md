# 99. The native tier, compiling in the process, part 2b: a request holds its method weakly, and the native verifier runs after events

2026-12-10. Part 2b of `docs/modules/native-tier-compile.md` ("The
machinery after part 2a"), built by a build agent from 5bdbdae and
verified by the main session while the owner was away, from the files
and with runs of its own under a rule written first. Commits ca4c2a2
(step 0a), 2dc491d (0c), aa88bde (0b), 87652cd (the model), 4832ef2
(step 2), 6cdb524 (step 3), d52ebca (the final code commit, 17:11:15)
and 5a0b413 (the brief's section "Part 2b as built"). The core tier ran
on d52ebca: `check-tier done core failed=0 9127s`
(`~/kajo-scratch/native-tier-compile/part2b/check/gates.log`; part 2a's
was 9411 s).

What the part is: a request for native code no longer keeps its method
alive. It names the method through a slot of a weak list; a method that
dies before its turn is never bound, and a forwarded method's request
follows the forward. And the native verifier runs at a stop only when
something it checks happened since its last run. Three small things
went first: the two late-binding random tests no longer share their
tallies, the lowering's unit tests are a gate, and a panic anywhere in
the lowering's memory entry is a cause and not the process's end.

## Not met, said first

- **One assertion was narrowed.** `randomProgramsAgreeWithTheirModelBoundLate`
  no longer asserts that a return crossed units under the configuration
  `perturbed`. Run alone that configuration reads `cross=0` in 2 of 3
  runs on 5bdbdae and in 3 of 4 on 87652cd and on the head (`thin/`, the
  clause written first, 16:29:12). The shared tallies of step 0a's fault
  had been filling it with the other test's crossings, so the assertion
  had never been this test's. The other seven configurations and
  `LateBindingTests` still assert crossings. `perturbed` is not driven
  until a return crosses units.
- **The kernel's forcing test runs one kernel test, not the kernel's
  tests.** `NativeRequestKernelTests` runs
  `KnownFaultsTest>>testARetiredSourceGoesWithItsMethod` alone, bound
  late with the run-time requests held, three rounds. Its failing run was
  on aa88bde with the seam alone (3 of 3, "Expected 1 but was 2"), whose
  VM code is 5bdbdae's, not on a clone of 5bdbdae. The kernel's whole
  suite was not run with the requests held.
- **The verifier's before and after is not of equal work.** The start's
  launches published 3599 groups and unbound 45 dead methods; the
  head's published 3104 to 3126 and unbound none, because the head's
  run ends a second sooner, before its queue does, and because requests
  whose method died while queued are no longer bound first (found by
  the main session in the agent's rows, `runs/step3/verify-place.txt`).
  The start's verifier time was not measured (the counter is new). What
  the rows do say: 7587 verifier runs against 1090 to 1105, the head's
  verifier 202 to 206 ms in all, the wall clock 6.13 to 6.35 s against
  5.14 to 5.42 s. Measured on 6cdb524; d52ebca moves five test switches
  and nothing they do. The main session could not repeat it: the
  script's image and module were removed in the agent's cleanup.
- **What the verifier after events no longer sees at once.** A native
  marker set between two events is checked at the next event's stop. A
  death that leaves a request's slot (the broken variant) is no event,
  so only the publisher's own check sees it.
- **Dead requests still queued at the VM's end are counted nowhere.**
  `nativeRequestsDead` counts the dead requests the publisher takes.
- **One A/B row is just past the control's spread.** `st-closures` at 1
  worker reads 1.010 (cycles 1.009, instructions 1.000) where the start
  against itself read 1.001 and its 1-worker rows spread 0.990 to 1.005.
  Near; `interpret` is identical and no hot-path function differs but
  the two below. Cause not established.
- **Two checked functions differ from 5bdbdae**: `Interpreter.bind(native:)`
  and `Interpreter.destroy()`, the standalone interpreter's, which copy
  `NativeBinding` by value and see its new last field.
- **The model found another claim than the brief expected** for the
  forward that leaves a request: claim 4 (the publisher reads a freed
  entry), not claim 3. The model wins.
- The agent's by-hand `check-tier-test` (17:27 to 17:29) failed the two
  checks that need `sample`, minutes before the owner closed the dialog;
  the tier's own run at 17:51 passed all 237.

## What was built

- **Step 0a.** The replacing random test has tallies of its own, and
  `TallyRuleTests` reads the test sources: every tally global is named by
  one function or the pair is a row of a table with its reason
  (`tally-rule files=118 tallies=11 rows=12 problems=0`). Forced first:
  with a hold alone on 5bdbdae the bound-late test read `published=0` in
  3 runs of 3; with the fix 3 of 3 pass.
- **Step 0b.** `scripts/lower-build.sh test` is the gate `lower-test`: it
  prints `lower-test: passed=17 defined=17` and fails when fewer pass
  than the crate defines. By the rule written before its time was
  measured (`rule/rule-0b.txt`, 16:09:47) a cold test build is 39 s
  against `native-cc`'s 138 s, over the quarter, so the gate is the
  weekly run's and is owed by a change under `lower/` or to
  `scripts/lower-build.sh`.
- **Step 0c.** `kajo_lower_memory`'s whole body is inside one
  `catch_unwind`. The forcing test found a real panic on the start: a
  facts line that does not parse, cut for its message inside a UTF-8
  character, aborted the test binary. The cut is at a character's
  boundary now, for `kajo aot`'s path too.
- **Step 1, the model** (`models/Sources/NativeTierModel/`, its own
  commit before step 2's code): a request is a weak entry
  (`weakRequest`), with the rules `deathClearsRequest`,
  `forwardRewritesRequest` and `readRequestInside`; each off finds claim
  4. No epoch and no second comparison are needed. The forwarded
  method's own freed entry is modelled now.
- **Step 2, the weak request.** `NativeRequestList` in the queue under
  `requestLock`: the bind and an install take a slot, the publisher
  reads it only inside its participation and frees it with the request,
  the death pass clears a dead method's slot and the forwarding stop
  rewrites a forwarded method's, both with the world stopped. Both
  collectors' death passes clear slots (the final mark's and the full
  collection's). The counter `nativeRequestsDead`. The bind's own
  requests are weak too, and a forwarded method's request follows the
  forward; the comparison at publication then publishes or drops it.
- **Step 3, the verifier's place.** `NativeBinding.verifyEvents` is
  bumped at a publication, an unbind, a retirement's release or reuse, a
  death, and a request slot cleared or rewritten. `verifyNativeAtStop`
  keeps its call site and returns early when the count has not moved.
  The test switch `nativeVerifyEveryStop` restores every stop; no option
  of the product does. `nativeVerifyMs` on the run line.
- The part's five test switches live in `NativeCompileTestSwitches`
  (growing `NativeTierTestSwitches` changed 36 checked functions by an
  offset, which is why d52ebca exists).

## Numbers

| | Weak request | Old form (a root) |
|---|--:|--:|
| Model states, publishOnly | 17 597 | 17 597 |
| publishAndForward | 998 635 | 998 635 |
| publishAndDie | 323 182 | 109 012 |

- `just model-check`: 74 tests, rc 0.
- Broken variants, each failing with "...names entry 6768, which holds
  no method": `nativeDeathLeavesRequest`, `nativeRequestReadOutside`,
  `nativeForwardLeavesRequest`. Under seeds (budget 200): 185 hits from
  seed 1, 19 from seed 10, 196 from seed 1; the gate holds them at seeds
  1 to 3, 8 to 10 and 1 to 3.
- The random programs that replace methods read 78 to 778 dead requests
  over the eight configurations.
- Tests: the VM shard 599 (591), the compiler shard 184 (183), the Linux
  VM pieces 605 (597), the lowering 17 (15).
- Gate times against part 2a's: `tsan-load` 2983 s (2807), `linux`
  1057 s (1020), every other within 10 s but the two that were warm or
  no longer wait on `sample`. No THIN margin;
  `relocation.runKernel.true.stw` reads 571 of 900 s (770 in part 2a).
- The matrices, the agent's reading: no launch failed, no checksum
  wrong, no fallback; the Mac's oracle ring rows missed 8 and 5 frames,
  the iPhone's ring rows 5, 5 and 4 and its `mainload` rows 1, 2 and 1.

## The main session's check

Under a rule written first
(`~/kajo-scratch/native-tier-compile/verify-2b/rule.txt`, 20:27:42, with
an addendum before its third run).

- `just model-check` on the head: 74 tests, rc 0 (`r1-model-check.txt`).
- The part's four new suites in a debug build: all pass, with the lines
  the hand-back quotes (`r2-suites.txt`). The three broken variants'
  tests assert the named message.
- `native-late` once on the head: rc 0, the twelve kernels and both images' tests right bound late (the kernel's: 3607 groups published of 3554 requests at the bind and 53 at run time, 38 unbound by death); the gate runs with the verifiers off, so it shows the weak requests at work and says nothing of the verifier's place (`r3-native-late.txt`).
- Read in the code: every reader and writer of the request list against
  the doc's table; the publisher reads the slot after `enterVM` and
  checks that it names a method before it reads further; both death
  passes reach the slots; a made method is pinned for good, so no
  request names a young object. `requestLock` is taken inside stops and
  is held by no thread across a wait.
- Read in the files: the model's commit is before step 2's; every
  by-hand check ran after the final code commit (17:11:21 to 17:44:42
  against 17:11:15); the disassembly diff's files are of 17:11;
  `names: 162 of 162 found`; the A/B beside its control.

## Decided by the main session (the owner may reverse each)

1. Recorded as built. The narrowed assertion stays narrowed: the claim
   it made under `perturbed` was another test's count.
2. `perturbed` is not driven to cross units now (the agent's question
   1). It is a row for the part that makes units at run time, where a
   return across units is the common case.
3. `kajo_lower_object` gets the whole-entry catch (question 2) with the
   error handling that opens part 2c, where the lowering answers a
   result all the way.
4. No counter for slots cleared at the death itself (question 3).
5. The brief's three questions stay as built: a forwarded method's
   request follows the forward; the bind's requests are weak; the
   verifier has a test switch back to every stop and no option.

## The owner's answers to decision 98, recorded here

2026-12-10, in the session (noted as they came in
`~/kajo-scratch/native-tier-compile/answers-note.md`):

- The dialog on the mini's screen: "It's closed". Checked at 17:32:
  the authorization process is gone and `sample` of a process of the
  session's own answers in 1 s (`verify-2a/sample-after-close.txt`).
  Part 2b's tier then passed `check-tier-test` whole. What the dialog
  was is not known.
- "Yeah, add allow-jit." The distributed `kajo` gets the
  `com.apple.security.cs.allow-jit` entitlement. A small follow-up,
  next: an entitlement file, both signed copies in `scripts/dist.sh`, a
  check that reads the signature and one that a hardened copy compiles.
  The Developer ID signature and notarization stay the owner's.
- "Fix the test issues." This part's step 0.
- "Leave the memory to the later part." Handing code memory back to the
  system stays with part 2d.

## Not verified

- The verifier's before and after on equal work, and on the final
  commit.
- Why `st-closures` at 1 worker reads 1 percent slower at equal
  instructions.
- The kernel's whole suite with run-time requests held.
- The matrices' rows were not read by the main session.
- What ThreadSanitizer sees of the lowering: the Swift side only, as
  before.

## Found, not this part's

- `kajo_lower_object` has the same partial catch `kajo_lower_memory`
  had; the slice that panicked reached it too and is fixed.
- The shared lowering unwraps Cranelift's results (34 places), so the
  memory provider cannot answer an error: a full region hands out
  ordinary memory for the rest of the compile and the result is thrown
  away, and one method that fails sinks its batch (the main session's
  reading after the owner asked about the error handling; part 2c's
  first step).
