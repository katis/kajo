# What a stop inside a primitive does not see, and two thin tests: four items fixed

The follow-up decision 89 named
(`docs/modules/primitive-stops.md`), built 2026-12-09 by a build agent
from the main session's prompt
(`~/kajo-scratch/primitive-stops/prompt.md`), verified by the main
session from its files the same day while the owner was away ("Keep
working on this, independently"). Starting commit 4499e31. Commits:
a83385c (part 1: the forcing tests, one seam, one hold, the prints),
4ecd45d (part 1 in the doc), e0ce53b (item 1), 213c6bb (item 3), 799aa34
(item 4), 9dbd6f3 (item 2, 13:21:26, the last commit that changes product
code), 49da671 (one test print, 16:57:50, the final code commit) and
df9f68c (the doc's "As built"). Raw files are under
`~/kajo-scratch/primitive-stops/` and are named relative to it below. The
rule (`rule.txt`) was written at 13:03:30, after the start was measured
against itself (`ab-control/table.md`, 13:03:17) and before any number of
part 2; its addendum 1 at 13:04:35, before any number of the forcing
test.

## Not met, or weaker than asked, said first

- **The tier ran on 9dbd6f3, not on the final code commit 49da671.**
  `check/gates.log`: `check-tier done core failed=0 8958s` on 9dbd6f3.
  49da671 changes six lines of one test file (a margin printed only where
  its bound is above its count); `swift-test-load` and `soak` were run
  again alone on it (`check-2/gates.log`: rc 0 in 544 and 312 s). The
  other nineteen gates were not. The main session read `git diff 9dbd6f3
  HEAD`: it touches `Tests/KajoVMTests/Workers/RandomPrograms.swift` and
  the doc, nothing under `Sources/`, `lower/` or `scripts/`.
- **Item 2 was shown at a hook, not inside a primitive.** No primitive
  both stops and then fails on demand, so the forcing test holds the
  worker at a test's hook in `primitiveSend`, after the failed primitive
  and before the method is used (`runs/part1/item2-seam.diff`).
- **On the start the test ends in a trap, not in a wrong answer.** 3 of 3:
  `primitive-method before release: engine=interpreter freed=true
  landed=false tries=300`, then `KajoVM/ObjectMemory.swift:206: Assertion
  failed`. No copy of the decoy took the freed entry in 300 tries, so
  "the worker ran another method" was never seen; the method freed under
  the worker was.
- **VT_INVOKE was reached and never failed.** Its line on the start reads
  `freed=false`, 3 of 3: a module bound at start keeps its methods as
  roots. No late-bound form of the test was built. The fix is in
  `primitiveSend`, which both engines call.
- **The broken variant traps, so it is by hand**
  (`KAJO_PRIMITIVE_METHOD_BROKEN=1`, a `.byHand` row in
  `SwitchTableTests`). The main session ran it on the head
  (`verify/broken-variant.txt`): the same two lines as the start's.
- **Three 1-worker rows read slower in both A/Bs.** `arith` 1.018 and
  1.012, `ivars` 1.011 and 1.013, `st-ivars` 1.009 and 1.007 (the A/B by
  hand, then the tier's), each at an instructions ratio of 1.000 and past
  its row's spread (0.001 to 0.003). By the rule this is "near": a row
  costs only with instructions past 1.005. The agent reads it as spread.
  The main session's reading: the same three rows twice are a pattern,
  not spread; those kernels fail no primitive in their loop, `interpret`
  is the start's instruction for instruction and 391 of 402 functions are
  the same, so what moved is where code or the worker lies, not what
  runs. Not established. Neither A/B ran on a quiet machine (Spotlight's
  indexer at 150 percent of a core, `runs/ab-formA-beside-start.txt`).
- **Item 4 changes nothing in a plain build.** There the count is already
  100 seeds, which is the bound. Under the sanitizer the two
  configurations run past ten seeds while no scavenge ran out of its
  reserve; the most any of 40 runs took was 24.
- **The brief was wrong in one sentence.** It said the native twin "has
  the same assertion"; it added to a tally that nothing asserted for
  these two configurations. It asserts it now.

## What was built

**Part 1, the two tables** (the doc's "Part 1"). Every allocation,
collection, compaction and forward inside a stop with the roots it
gives: the install and remove primitives were the only primitive site
that gave fewer than the stop's. One more site is a test seam:
`VM.forwardMethods` gives the promote-all hook an empty array, so its
scavenge has no roots. Every raw oop held across a call that can stop or
park in `send`, `invoke`, `primitiveSend`, `activationPrimitive`,
`specialSend`, `superSend`, `doesNotUnderstand`, `stackOverflow` and the
native wrappers: `primitiveSend`'s method is held by nothing, and so is
`doesNotUnderstand`'s handler across its two allocations.

**Item 1, the install and remove primitives (97, 98), e0ce53b.**
`primInstallMethod` gives `installInDictionary` the stop's roots
(`stop.roots()`; outside a VM `rootsForPause()` with the class, selector
and method), where the stop's closure ignored its stop (`{ _ in work()
}`). On the start both primitives read `answer=@1
error=Optional(primitiveFailed #at: (receiver MethodDictionary) ...)
verifierFailures=0` (`runs/part1/install-roots-start.txt`): the Array a
Process held only on its stack was freed and its entry given to the new
MethodDictionary. On the head both read `answer=42 error=nil`
(`runs/part2/items12-head.txt`; the main session's run on df9f68c,
`verify/items12-head.txt`). The test runs in every test gate.

**Item 2, a primitive's method, 9dbd6f3.** `Worker.primitiveMethod`, the
worker's last field, holds the method from before `primitive(prim, m,
call)` until `primitiveSend` has read it back, and is then cleared (on
the suspended path too). `gatherRoots` adds each worker's word to every
stop's roots, beside the result register, and `forwardPendingRoots`
rewrites it after a forward. `primitiveSend` is not entered from inside
a primitive (the closure `value`s and the `perform:` family hand over to
`activationPrimitive` before the save), so one word is enough. On the head: `engine=interpreter fired=true freed=false
parks=3 answer=7` and `engine=native ... invokeAfter=true answer=7`.
Form A of the rule (stored and cleared) is kept; no row costs.

**Item 3, a serving `kajo`, 213c6bb.** `serveTarget` sets SIGINT and
SIGTERM to be ignored and makes their sources before it prints its
address and token. With a hold after the token line
(`KAJO_SERVE_HOLD_MS`, one environment read at serve start) and the
signal sent inside the hold, the start read `status=15` and `status=2`,
`reason=signal`, `socket_left=true`, 3 of 3 each
(`runs/part1/serve-hold-start-*.txt`); the head `status=0 reason=exit
socket_left=false`, 3 of 3 each. `ServeSignalTests` alone beside twelve
loops, 10 runs: 40 of 40 cases passed. The Linux piece `stop`:
`cases=4/4`. This is the fault decision 89's tier met once.

**Item 4, the exhausted-reserve configurations, 799aa34.** Part 1's five
runs a mode under the sanitizer beside twelve loops: `exhaustedReserve`
failed 1 of 5 and `exhaustedReserveOffload` 2 of 5; 10 of 100 seed runs
counted a scavenge that ran out of its reserve, no seed more than twice
in five runs, the same seed's old space ending at 6 to 17 blocks from
run to run. The edge depends on the schedule, not on the seed. The two
configurations now run seeds past their count while the tally is 0, up
to 100 (`KAJO_EXHAUSTED_SEED_BOUND`), in the interpreter's test and in
the native twin's; the assertion is unchanged. 40 runs under the
sanitizer beside twelve loops: 0 failures, 0 reports
(`runs/final/summary.txt`, loops 12 of 12).

## The bar

- The core tier: `failed=0` in 8958 s on 9dbd6f3 (decision 89's: 8865 s),
  21 gates rc 0, `leftover=0`. `swift-test-load` 538 s (558), `tsan-load`
  2959 s (2839), `test-release` 222 s (201), `soak` 272 s (281), `linux`
  967 s of 3600 (997). The VM shard 563 tests (560), the compiler shard
  183 (182), tools 39; 0 sanitizer reports; the four fuzzers `build=ok`.
- `interpret` identical instruction for instruction: `functions
  compared=402 same=391 differ=11 unpaired=4` (`runs/disasm-1/list.txt`,
  13:30:30, after the last product-code commit), each difference with its
  reason in `reasons.txt`: `primitiveSend`, `gatherRoots`, seven
  `stopWorld` specializations that inline it, `verifySchedule` (one block
  label), `Interpreter.init` (the new word zeroed); unpaired, the hook
  and three new `stopWorld` specializations. `just arc-check`: `names: 162
  of 162 found`.
- The A/B by rule 1b: no row costs, by hand and in the tier
  (instructions at most 1.003 and 1.002). `alloc` at 8 workers 0.988 and
  0.994.
- The native gates rc 0, `scripts/native-sends.txt` unchanged, the
  product module's text 3 448 660 bytes under its ceiling; `native-late`
  by hand rc 0 after the last product-code commit (`gates/summary.txt`,
  13:30 to 13:58, with arc-check, seeded, model-check, ios-check, apps
  and the Linux pieces `build golden kernel-test stop vm-tests`, all rc
  0).
- The margins table read PAST for the native twin's new margin, 100 of
  100 in the plain gates, where the bound is the count; 49da671 prints it
  only where the bound is above the count.
- The matrices: no fallbacks; the oracle ring rows missed 5, 4 and 6
  frames of 1200 on the Mac and 3, 4 and 1 on the iPhone (2, 8, 5 and 2,
  6, 2 in decision 89's).
- The main session's runs on df9f68c (`verify/`): the six tests of items
  1 and 2 and the switch table passed; the broken variant trapped as
  recorded.

## Decided by the main session while the owner was away

Each may be reversed.

1. The brief's three questions stand as built: the word is cleared after
   the primitive; the hold is an environment variable in `kajo`; the two
   configurations run seeds until a reserve ran out, bounded at 100.
2. The agent's question 1, `doesNotUnderstand`'s handler: yes, it gets
   the same hold with a forcing test first, as step 0 of the next core
   module and not as a module of its own.
3. The agent's question 2, `VM.forwardMethods` gives nil where it gives
   an empty array, with the refusal the seam lacks (decision 89's
   finding): yes, in the same step 0.
4. The three near rows are recorded and not measured again now. They are
   read again in the next module's A/B, whose control is this head.

## Not verified

- Why three 1-worker rows read 0.7 to 1.8 percent slower at equal
  instructions.
- Whether a method with no native code, or one bound late, is freed
  under VT_INVOKE on the start. The reading says yes: the path is
  `primitiveSend`'s.
- The tier's other gates on 49da671.
- Why no decoy took the freed entry (the agent's reading: the sweep's
  runs are refilled last first).

## Found, not this module's, not briefed

- `doesNotUnderstand` holds its handler's raw oop across two allocations
  that can stop; only its class's method dictionary holds the method
  meanwhile. Not shown.
- The standalone interpreter's `rootsForPause` does not include
  `primitiveMethod`. Outside a VM only the primitive itself can replace a
  method while it runs.
