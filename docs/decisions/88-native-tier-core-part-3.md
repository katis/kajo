# The native tier's core, part 3: unbinding, retirement and the code epoch

Part 3 of `docs/modules/native-tier-core.md`, built 2026-12-09 by a build
agent, verified by the main session from its files the same morning while
the owner was away ("Keep working on this, independently"). Starting
commit bf06a67; code commits cb56769, 526f55a, f217359, 61d0113, 123c640,
bfada65, baf59f3, 95ec531, 55d94f3 and 840cf55 (the final code commit);
cbbd00b and 502f7d7 are the doc's "Part 3 as built". The core tier ran on
cbbd00b, whose code is 840cf55's (`git diff 840cf55 cbbd00b` names two
docs): `check-tier done core failed=0 9158s`
(`~/kajo-scratch/native-tier-core/part3/check/gates.log`; part 2's took
9103 s). Raw files are under `~/kajo-scratch/native-tier-core/part3/`.

A method bound late is no longer a root. When it dies, or a redefinition
forwards it, its line is emptied in that stop. A unit whose last line is
emptied retires in the same stop, and its range of the one resume table
holds a trap until no worker can still have the unit's code on its C
stack; then the range goes to the unit's next generation. The test
vehicle frees nothing real: its libraries stay loaded. A Release app binds
at start, has no publisher, and none of this runs in it.

## Not met, said first

- **A retired range can be given out on a stale reading of the workers'
  words.** Found by the main session reading `serviceRetired`
  (`Sources/KajoVM/Native/NativeRetirement.swift`); no test shows it. The
  publisher reads every worker's code epoch word once, at the first
  retired unit of its loop, and decides every later unit of the same call
  by that reading. A unit that a stop retires after the reading (the
  publisher waits in `enterVM` for exactly such a stop while it hands the
  first range over) is judged by words read before its retirement: a
  worker that entered native code in between and is parked inside a
  wrapper with that unit's code on its stack reads as quiescent, and the
  range is given out under it. The verifier cannot see it: it checks the
  reading the publisher recorded, not the words. In the vehicle nothing
  breaks (the code is still mapped). With real code memory it is a use
  after free. The fix is one reading per unit, after the unit's state is
  loaded; it goes to a follow-up with its test written first.
- **The disassembly diff the doc quotes is of a commit four code commits
  before the final one.** `runs/disasm-2/list.txt` is from 03:52, on
  bfada65; the final code commit is 840cf55 at 04:42. The prompt said to
  run every by-hand check again after the last code commit. The main
  session ran the same script on bf06a67 against 840cf55
  (`verify/disasm-head/list.txt`): 401 functions compared, 391 the same,
  10 differ, 3 unpaired. The tenth is `outlined destroy of
  NativeBinding` (55d94f3 put the trap's address in the binding).
  `interpret`, `pollSlow`, `park`, `parkLocked`, `enterVM` and `leaveVM`
  are the start's instruction for instruction. The doc's "392 and 9" is
  the earlier commit's.
- **The final mark's stop was measured with at most 1593 bound methods,
  not 3554.** The rule's setup gives three final marks a launch, all
  while the publisher is still binding. By the rule the head does not
  cost: the weak step's median is 16.4 µs against the start's 11.5 µs
  (the walk 4.9 µs, the bound 100 µs), the stop's work 105.6 against
  100.8 µs with a spread of 9.6 µs. The walk over a whole kernel image's
  list is part 1's number (3.4 µs for 3560) and was not measured again.
- **The stop verifiers cost five to six times the stop's own work.** With
  the kernel image bound late a stop took 82 to 87 µs with verification
  off and 496 to 507 µs at `--verify-level stops`, idle; beside twelve
  loops 169 to 739 µs against 629 to 1817 µs (`runs/verifier-cost.txt`).
  `stops` turns on every stop verifier, so the native verifier's share is
  not separated. Not moved.
- **The kernel's and the tools' tests retire no unit.** In three units
  every unit keeps methods nobody replaces. They unbind 15 groups by a
  forward and 38 by death (the tools' tests 16 and 42) and make 53 and 58
  requests at run time; the code that would be freed is 0 bytes. The
  program st-replace in the late check is what retires units: 6 of 9
  units retired and 6 ranges reused at 1 and at 8 workers, the checksum
  the interpreter's.
- **A wrapper holds a method's raw oop across a stop (read by the agent,
  not shown).** `nativeOverflow` and `nativeSpecial` hold the callee's or
  the block's method across `stackOverflow` and `specialSend`. Until this
  part a bound method was a root; bound late it is weak, so a forward or
  a death there would free the method under the wrapper whatever the
  code epoch does. The tests of those two wrappers unbind with a seam
  that keeps the method. Late binding only.
- **The trap was never entered.** Nothing reaches a retired range once
  its lines are empty, and the verifier checks that every range no
  registered unit holds is the trap's. No test enters it.
- **One test of part 2 failed once on Linux**, in a run by hand:
  `groupsArePublishedWhileAProcessRunsThem` counted 55 of 56 publications
  with the Process running (1 of the 5 Linux runs of part 3's code; not
  counted on the start; it passed both VM pieces of the tier's Linux
  gate).
- **The native-loop test's bound is a clock.** A retirement while a
  worker runs a native loop completes in 1.7 ms alone (7.9 ms on Linux)
  against a bound of 1 s, and read 235 ms beside twelve loops in the
  tier (`retirement.nativeLoop`, 0.23 of its bound).

## What changed in the protocol, against the brief

1. **The code epoch word is stored in one place, the driver.** `drive`
   stores E just before a native entry and quiescent just after it
   returns. The brief listed four more points (a poll, a park, `leaveVM`,
   `enterVM` with 0 first); a worker's word is already quiescent at each
   of them, because a unit's code is on its C stack exactly between the
   two stores. The main session checked the premise: `drive` is the one
   caller of the trampoline and is called twice, each at the top of a
   slice, never from inside a wrapper. Module 6's "0 first" is not
   needed: a retirement happens in a stop, and an entry cannot straddle a
   stop (no poll between the line's load, the word's store and the call).
   `pollSlow`, `park`, `enterVM` and `leaveVM` did not change.
2. **A worker that never leaves native code is sent back to the driver
   at its next native poll** while a reuse waits (`nativeEpochWanted` in
   `nativePollJump` and `nativePollSend`).
3. **A publication reads its unit's state again inside participation**
   and defers its request when a stop retired the unit since it was
   chosen. This is below the model's grain.
4. **A range changes hands inside participation.** Outside it a stop on
   Linux read a range half given out.
5. **Bound at start, methods stay roots**; only methods bound late are
   weak. A forward unbinds in both.
6. **A line is emptied at an unbind**, not pointed at a trap; the trap is
   in the retired range's resume entries.

The model's code and tests are unchanged (12 tests); its doc has the steps
as built.

## What was built

- The bound list as a weak list (`nativeDeathPass`): in the final mark's
  stop after its commit point and its weak slots, by the snapshot's own
  test, and in the stop-the-world collector's mark after its weak slots.
  `becomeForward` unbinds through the same function.
- Each unit's life (`NativeUnitLife`: state, live groups, the code epoch
  and the stop of its retirement), the code epoch E, a word per worker,
  `retireUnit` in the stop that empties the last line, `serviceRetired`
  on the publisher.
- The vehicle: `kajo aot --generations G` lowers every unit but unit 0
  G - 1 more times over the same range, and `--unit-class` puts the named
  classes' methods alone in units 1 and up. The install primitive (97)
  makes a request for a method whose content a unit has. No fact was
  added, so `FACTS_VERSION` stays 1.
- The verifier at every stop also checks: no bound line of a retired
  unit, no bound entry with an empty line, each unit's count against the
  list, a publisher for every retired unit, the trap in every free range,
  every reuse since the last stop past its epoch; and after a death pass,
  no frame runs a method it unbound.
- Four broken variants in `NativeTierTestSwitches`, each failing the
  verifier with a quoted line (`runs/retire-tests-7.txt`), none failing
  nothing.
- Part 2's stale bound-list entry: the test was written first, read "names
  a group other than the one its publication wrote" with the forward's
  removal taken out by hand, and 0 failures with it. It cannot run on the
  starting commit, which has no request at run time.
- The late check has st-replace and the unbinds of the kernel's and the
  tools' tests, and is the gate `native-late` in the weekly run.

## The bar

- The model: 12 tests in 2 suites passed (`check/model-check.txt`).
- `interpret` identical on the final code commit (the main session's
  diff, above); `just arc-check`: `names: 162 of 162 found`.
- The aligned A/B against the start against itself, by the rule written
  at 03:16:14 before its numbers: no row costs. Near on the median alone:
  `alloc` 1.005, `st-ivars` 1.002, `st-sends` 1.003 at 1 worker, each
  with instructions 1.000. `alloc` at 8 workers read 1.010 against the
  control's own 1.012.
- A module bound at start: the three native gates rc 0,
  `scripts/native-sends.txt` and `lower/` unchanged, the product module's
  text 3 448 660 bytes under the ceiling of 3 529 637.
- The seeded scheduler, hits of 200 seeds: `nativeReuseWithoutCodeEpoch`
  80, `nativeReuseOnStopEpoch` 22, `nativeDeathKeepsLine` 200,
  `nativeDeathBeforeBound` 108, 0 failing unbroken. The new points moved
  `publishLineBeforeUnit`'s first failing seed from 10 to 6.
- No publication and no retirement took a stop of its own.
- The tier: 23 gates, each rc 0 and `leftover=0`. Test counts: the VM
  shard 555 (542), the random shard 5 (4), the compiler shard 182, the
  tools 39, Linux 561; 0 sanitizer reports; the four fuzzers `build=ok`;
  no margin THIN. `seeded` took 44 s and `arc-check` 7 s on builds the
  by-hand runs of the same code had made (218 s and 61 s there, rc 0).
  Against part 2: `swift-test-load` 601 s (616), `tsan-load` 2806 s
  (2789), `soak` 274 s (253), `test-release` 222 s (198), `linux` 1066 s
  of 3600 (1027), `native-late` 150 s (new).
- The matrices: no launch failed, no checksum wrong, no fallback. The
  Mac's oracle ring rows missed 6, 8 and 1 frames of 1200 (part 2's 5, 2
  and 5), the iPhone's 0, 6 and 7 (1, 5 and 8); one iPhone `mainload` row
  under `young=stw` missed 2, as rows of that kind did in earlier
  matrices.

## Decided by the main session (the owner may reverse each)

- The agent's three questions, as it recommended: the native verifier
  moves from every stop to the pauses that follow its work in the module
  that compiles in the process; a request made at run time waits for the
  range's next generation while the holder has live groups (the vehicle's
  policy); methods bound at start stay roots.
- A follow-up before the next module: the stale reading in
  `serviceRetired` (test first), the wrappers' raw method oop shown or
  refuted, the Linux test counted on both commits.

## Not verified

- That the stale reading can be reached by a test: it is a reading of
  twelve lines.
- The wrappers' hazard, and a second reading of the agent's: the install
  and the make primitives allocate inside their stop through
  `ObjectMemory.allocate`, whose fallback collection has only the call's
  extra roots. That one is older than this module.
- Why the Linux test read 55 of 56.
- The native verifier's own share of the stop verifiers' cost.
- Linux shows 38 warnings of the known kind in `KajoVM` (36 before).

## Open questions

None new for the owner beyond the three above, decided as recommended.
