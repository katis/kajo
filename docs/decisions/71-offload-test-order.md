# The Linux gate's thin test given its order: two collections can share one verifier run

Found by decision 70 (the seeded points): the module's first tier run
failed the `linux` gate on one test that was not the module's,
`YoungCollectionTests.anOffloadedCollectionFindsACrossNurseryHolder`, at
its wait for two runs of the young verifier. Decision 70 recorded a
reading of the cause from the code and left a probe written. Built by the
main session on 2026-12-03 while the owner was away, as work outside the
list it named to the owner on 2026-12-02; it is one test's change
(98b4a27), no product code. No decision of the owner's is changed by
it, and the owner may reverse it.

Every file named below is under `~/kajo-scratch/offload-test/` unless it
is a repository path.

## Not met and not verified, said first

- **That the tier's failure had this cause is an inference.** The tier's
  log has the same single issue at the same wait as the three failures
  counted below, and the mechanism was seen with its counters in the
  probe; the tier's own run was not seen with its counters.
- **Why Linux shows the order 85 times as often as the Mac is not
  established** (85 of 2000 rounds against 1 of 2000, both beside twelve
  busy loops).
- **Not verified:** the changed test under the sanitizer on Linux (no
  sanitizer run of the VM tests ends there, decision 63); the weekly
  run's gates with it (first on 2026-12-07); whether the failure that
  made the test's wait 120 s (the sweep-stop module's gate run on
  ff6e573, "the default 10 s ran out once") had this cause. With this
  cause no length of wait holds.
- **Not run on the change:** the core tier. A test's change owes the
  Swift tier, so the Linux gate's loaded VM piece and the plain sanitizer
  gate have not run with the changed test. The changed test alone ran 100
  times on Linux beside twelve busy loops (below), and the plain VM piece
  three times by hand.

## The fault

The young collector thread runs every queued collection and then, once,
what follows a collection (`drainQueueLocked` and `afterYoungCollection`
in `Sources/KajoVM/YoungCollection/Owner.swift`). The young verifier is
due there when the collections counted pass the verifier's runs. So the
verifier runs once after each drain of the queue, not once per
collection.

The test opened two collections of nursery 0, one straight after the
other, and then waited 120 s for `verifierRuns >= 2`. The collector
thread lets the safepoint mutex go when a collection ends and takes it
again to look at its queue. When the test's thread queues the second
collection inside that gap, both collections run in one drain, the
verifier runs once, the collector thread waits untimed, and the test's
wait can never hold. Every other check of the test passes.

The product is right: one verifier run after two collections verifies
both. The test asserted an order it did not make.

## What was measured

The rule was written before anything was built or run (`rule.txt`,
09:35:12, during decision 70's second tier run), and an addendum before
the test itself was run or changed (`rule-2.txt`, 11:39:41).

**The probe** (`probe/Probe.swift`, never committed; appended to the test
file in a copy of the tree): the test's own steps in a loop, each round a
fresh VM; after the second collection the VM is shut down, which joins
the collector thread after its queue is empty and its last verifier call
is made, and the counters are read. No sleep decides anything. Two
orders: the test's old one, and the second collection only after
`verifierRuns >= 1`. 2000 rounds of each on each system, beside twelve
busy loops, all twelve alive at the end:

| system | old order: rounds with 2 collections and 1 verifier run | new order |
|---|--:|--:|
| Linux (the gate's image, `out/n2000.txt`) | 85 of 2000 | 0 of 2000 |
| the Mac (`out/n2000-mac.txt`) | 1 of 2000 | 0 of 2000 |

Every round had 2 collections, none inline, and no wait of the new order
ran out. The Mac has the fault too, more rarely.

**The test itself** on Linux, one process a run, beside twelve busy
loops, all twelve alive at the end:

| | runs | failed |
|---|--:|--:|
| unchanged (`out/before.txt`) | 100 | 3 |
| changed (`out/after.txt`) | 100 | 0 |

Each of the three failures has one issue, the wait for two verifier runs
at `YoungCollectionTests.swift:267`, after 120 s: the tier's failure line
(`out/before-fail-34.log`, `-50`, `-97`).

In the gate's own layout the plain VM piece had failed 1 of 12 kept runs
(decision 70).

## What was built

One wait in the test, between its two collections:
`#expect(eventually(120) { rt.vm.youngCounters.verifierRuns >= 1 })`,
with a comment that says why. The second collection is opened only after
the first one's verifier run, so each has a drain of its own. The
assertion the test ends with (two verifier runs, two offloaded
collections, none inline, the value still there) is unchanged, and no
wait is longer.

No broken variant is added: the old order is the broken variant, and the
probe and the count above are its runs.

## Gates

The Swift tier on 98b4a27 (`check/gates.log`): last line
"2026-12-03 12:51:57 98b4a27 check-tier done swift failed=0 3669s"
(3680 s on cefea4f, the last Swift tier). Every gate ended `rc=0
leftover=0`. Times in seconds, cefea4f's in brackets: clean-build 21
(20), swift-test 321 (315), tsan-load 2688 (2681), kernel-test 132 (131),
linux 103 (97), apps 130 (131), new-check 274 (274). In both test gates
the shards passed 508, 180, 39, 3 and 2 tests with 0 sanitizer reports.
The margins table (`check/margins.md`) has no THIN and no PAST; its
largest fraction is 0.56. The Linux gate's pieces: build, golden (12
kernels), kernel-test (271 of 271, `verify=all verifies=2152`), stop (4
of 4 cases, 2 ms at most).

The Swift tier's Linux gate does not run the VM tests, so the plain VM
piece was run three times by hand after the tier
(`tier-then-linux.txt`, `vm-1.txt` to `vm-3.txt`): each `rc=0 tests=512
failed_tests=0 findings_skipped=2`, in 329, 323 and 320 s.

After the runs no process of Kajo and no `kajo-linux` container was
alive.

## Found, and not this module's

- `GenerationalTests`' shared-objects test asserts `yc.verifierRuns >= 2`
  after ten or more collections with a verifier every fourth, read once
  with no wait. By this cause it fails only if every collection shares
  one drain; not counted, not changed.

## Open questions

None. The owner may reverse the change; it is one test's order.
