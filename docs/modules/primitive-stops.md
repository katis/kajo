# What a stop inside a primitive does not see, and two thin tests

## Status

Brief, 2026-12-09, by the main session while the owner was away ("Keep
working on this, independently"). A small follow-up for what decision 89
(the native tier's core, part 3's follow-up) showed, read and found:
one fault it showed and did not fix, one hazard it read and could not
show, and the two tests that failed its core tier. `docs/PROCESS.md`
lets a small follow-up for bugs a module found start without asking. The
owner may reverse the decision to build it, and each choice below.

## What it is

Four items. The first two are one question: what does a stop see of a
primitive that is in progress?

1. **The install primitive loses an object that only a stack holds.**
   Shown in decision 89, not fixed. Primitives 97 and 98 allocate the new
   method dictionary inside their stop, and the allocation's fallback
   collection has the class, the selector and the method as its only
   extra roots.
2. **A primitive's method is used after the primitive with nothing
   holding it.** Read in decision 89, neither shown nor refuted.
   `primitiveSend` uses its method's raw oop after a failed primitive
   returned, and a primitive can stop or park in between. The
   interpreter's send and the native wrapper VT_INVOKE both go through
   it.
3. **A serving `kajo` can die of SIGTERM.** `serveTarget` prints its
   address and token before it sets its signals. Seen once, in a tier's
   loaded gate.
4. **The random programs' assertion that a reserve ran out is thin under
   the sanitizer** (`exhaustedReserve` and `exhaustedReserveOffload`,
   "taken > 0"). It failed a tier's gate here and one loaded sanitizer run
   of three in decision 82.

## What is known

Check these before building on them. Commit 4998524 unless a line says
another.

- **Item 1.** `installInDictionary`
  (`Sources/KajoVM/ObjectModel/ObjectModelPrimitives.swift`, near line
  307) calls `om.allocate(..., extraRoots: [cls, sel] + method)`. Its
  caller runs it as `stopWorld(vm, worker, retry: true, keeping: [...])
  { _ in work() }`: the stop's argument, which has `roots()`
  (`Workers/Safepoint.swift`, `gatherRoots`), is not used.
  `ObjectMemory.allocate` (`ObjectMemory/Collector.swift`, near line 35)
  falls back to `collect(extraRoots:)` and then `compact(extraRoots:)`
  when it finds no room, and the stress flag `collectAtEveryAllocation`
  makes the same `collect` call before every allocation. The make
  primitive (143) passes `stop.roots()` to every allocation
  (`ObjectModel/LiveMethods.swift`); the class primitives build `keep`
  from `roots()` (`ObjectModel/LiveClasses.swift`); the instance
  primitives pass `roots()`.
- The test that shows it:
  `anObjectHeldOnlyByAStackSurvivesAnInstallWhoseAllocationCollects`
  (`Tests/KajoVMTests/ObjectModel/InstallRootsTests.swift`), by hand with
  `KAJO_INSTALL_ROOTS_BY_HAND=1`. On 0d6de74: `install-roots: held=true
  installed=true collections=2 answer=@1 error=primitiveFailed #at:
  (receiver MethodDictionary) ... verifierFailures=0`
  (`~/kajo-scratch/native-tier-core/part3-followup/verify/item4.txt`). It
  was shown with the stress flag, not with a heap a program filled.
- **Item 2.** `primitiveSend` (`Sources/KajoVM/Interpreter/Send.swift`,
  near line 327) takes `method` as a raw word. After `primitive(prim, m,
  call)` it reads the method on three paths: the out-of-memory path (the
  error's selector), the failed primitive with no bytecodes (the error's
  selector), and the failed primitive with bytecodes (`om.count(of:
  om.load(method, bytecodes))`, then `activate(..., method, ...)`). `save`
  before the primitive records the caller's registers; no frame of the
  callee exists; `frameHolding` does not see a method with no frame.
  `activationPrimitive` (`Interpreter/Special.swift`, near line 133)
  takes the same raw word. `nativeInvoke`
  (`Native/NativeInterface.swift`) calls `invoke` for native code, which
  reaches the same function.
- A forwarded method's old entry and a dead method's entry are freed, so
  a raw oop kept across either names a free or a reused entry.
- Part 3's follow-up has the pieces a forcing test needs: a worker held
  inside a wrapper by a hook that parks for a requested stop
  (`InsideWrapper`, `parkIfStopRequested(worker:)`,
  `Tests/KajoVMTests/Native/RetirementTests.swift`), `VM.replaceMethods`
  to make a method unreferenced, and `VM.collect()`.
- **Item 3.** `serveTarget` (`Sources/kajo/main.swift`, near line 425):
  the `DevTarget` is made (its server starts in its `init`), the address
  and the token are printed and flushed, then `signal(SIGINT, SIG_IGN)`,
  `signal(SIGTERM, SIG_IGN)`, the two signal sources, then `target.run()`
  inside `withExtendedLifetime(sources)`. `DevTarget.stop()`
  (`Sources/KajoDev/Target.swift`) sets a flag under a lock and signals;
  `run()` reads the flag before each turn, so a `stop()` before `run()`
  ends `run()` at once.
- The failure: `check/bundles/swift-test-load.compiler.txt` under
  `~/kajo-scratch/native-tier-core/part3-followup/`: `serve-signal
  SIGTERM status=15 reason=signal ms=45 socket_left=true`, after the
  test's `evaluate` had answered 7. By hand beside twelve loops 0 of 10
  on 0d6de74's code and 0 of 10 on 0110a25 (`runs/thin/serve-*.txt`
  there). The test is
  `ServeSignalTests.aServingTargetEndsInOrderOnASignal`
  (`Tests/KajoCompilerTests/ServeSignalTests.swift`); the Linux gate's
  piece `stop` (`scripts/linux-inside.sh`) is the same check there.
- **Item 4.** `randomProgramsAgreeWithTheirModel`
  (`Tests/KajoVMTests/Workers/RandomPrograms.swift`, near line 859) adds,
  for these two configurations, `rt.vm.nurseryCounters.exhaustedScavenges`
  of each seed to a tally and asserts the tally above 0. Only a
  stop-the-world scavenge bumps that counter, when promotion found no
  block and objects were kept in place (`Nursery/Scavenge.swift`, near
  line 210). The configurations set a 24 KiB nursery, 2 KiB survivors, a
  promotion reserve of 0 blocks, promote-all, marking off, and
  `young.mode` `stw` or `offload`. Under the sanitizer a configuration
  runs 10 seeds (`randomSeedCount`), 100 otherwise.
- The counts: under the sanitizer beside twelve loops, the test alone,
  `exhaustedReserveOffload` failed 2 of 2 on 0110a25 and 0 of 2 on
  0d6de74's code (`runs/thin/random-*.txt`), and 1 of 1 in the tier's
  gate. `exhaustedReserve` failed 1 of 3 loaded sanitizer runs in
  decision 82. The native twin (`randomProgramsAgreeWithTheirModelNatively`)
  has the same assertion over a tally of its own.

## Starting positions

To be measured or read first. Say where one was wrong.

1. Item 1's fix is the stop's roots given to the allocation, as the make
   primitive does. Nothing else in a stop allocates with fewer roots than
   the stop's; part 1's table says so or names the others.
2. Item 2 can be shown. A worker is held between a failed primitive's
   return and the method's use (or, better, inside a primitive that
   stops and then fails), the method is replaced in its class and a
   collection runs; the worker then activates a freed entry.
3. Item 2's fix is one word of the worker's interpreter state that holds
   the method for the primitive's length: stored where `save` stores the
   registers, scanned by `gatherRoots`, rewritten by a forwarding stop,
   read back on the three paths that use the method, and cleared when
   the primitive is over. The store and the clear cost nothing that the
   aligned A/B can see. If they do, the clear goes first (a stale word
   keeps one method a worker alive until its next primitive), and that
   form is said with what it keeps alive.
4. `interpret` does not change: `primitiveSend` is out of line.
5. Item 3's window is between the flush and the first `signal` call, and
   a hold there (an environment variable read by `kajo`, test only) makes
   the test fail every time on the start. The fix is the signals and
   their sources set before the address line.
6. Item 4's tally reads 0 when no stop-the-world scavenge of ten small
   seeds found old space without a block; which seeds reach it depends
   on how the tasks fall on the workers' nurseries. The configuration
   can be driven to its edge (seeds run until one exhausted scavenge is
   counted, within a bound said) without making the assertion weaker.

## Parts

**Part 1: measure and read; build nothing but tests and prints.**

- A table of every allocation and every collection made inside a stop
  (`om.allocate`, `om.allocateBytes`, `om.collect`, `om.compact`,
  `collectOldSpace`, `compactOldSpace`, `becomeForward` with extra roots)
  under `Sources/KajoVM`: the site, the stop it runs in, the roots it
  gives, and whether they hold the stop's roots. The install primitive's
  row is the known one.
- A table of every raw oop that `send`, `invoke`, `primitiveSend`,
  `activationPrimitive`, `specialSend` and the native wrappers hold
  across a call that can stop or park: the value, the call, what holds
  it meanwhile, where it is used after. Decision 89's table of the three
  wrappers is its start. With it, the list of primitives that can stop,
  park or poll.
- Item 2's forcing test, on the starting commit. If it needs a seam, the
  seam alone is added to the start and the diff is kept (decision 89's
  lesson); say whether the stop falls inside a primitive or at a hook
  after it.
- Item 3's forcing test on the starting commit, with the hold.
- Item 4: each seed's `exhaustedScavenges`, scavenges and offloaded
  collections printed, the configuration alone under the sanitizer
  beside twelve loops, five runs a mode, then the reading of why a run
  reads 0.
- The rule (`rule.txt`, with its time) before any number of part 2:
  part 3's rule item 1b for the A/B, copied unchanged from
  `~/kajo-scratch/native-tier-core/part3/rule.txt`, with the start
  measured against itself first; what "shown" means for item 2 (the
  test's failing line on the start); the counts for items 3 and 4
  (below); a clause for a gate that fails on a test this module did not
  write.

**Part 2: the fixes, each its own commit, test first.**

- Item 1: the fix; the by-hand test loses its environment variable and
  runs in every test gate; the same test for primitive 98 (a removal).
  If the table names another site, it is fixed the same way with a test
  of its own, or it is said and left with its reason.
- Item 2, only if shown: the fix by starting position 3, measured under
  the rule; the forcing test passes; a broken variant (the word not
  scanned as a root) fails it. If it cannot be shown, the reading is
  written down with the reason and nothing is built.
- Item 3: the fix; the forcing test passes with the hold; the Linux
  piece `stop` passes.
- Item 4: the configuration driven to its edge, both modes and the
  native twin.

## Tests

- Item 1: `InstallRootsTests` for 97 and for 98, in the suite, failing
  on the start by their quoted lines.
- Item 2: the forcing test (failing on the start by its line, or the
  reading that it cannot be made); the broken variant with its row in
  `SwitchTableTests`; the interpreter's path and VT_INVOKE each reached
  (a counter or the engine named in the line).
- Item 3: the forcing test, 3 of 3 failing on the start with the hold
  and 0 of 3 on the head; then `ServeSignalTests` alone beside twelve
  loops, 10 runs on the head.
- Item 4: after the change, the random programs' test alone under the
  sanitizer beside twelve loops, 10 runs: 0 failures of the two
  configurations, each run's tally printed.
- The new and changed suites once under the sanitizer beside twelve
  loops before the tier. Every wait prints its margin.

## The bar

- `interpret` identical instruction for instruction to the starting
  commit's, by the disassembly diff run after the last code commit
  (`~/kajo-scratch/native-tier-core/part3/scripts/disasm-diff.sh <start
  tree> <head tree> <out>`, trees made with `git clone --local`); every
  function that differs is named with its reason. `just arc-check`
  passes.
- The aligned A/B (the tier's) by the rule: no row costs.
- The three native gates pass, `scripts/native-sends.txt` unchanged, the
  size ceiling held. The late check (`env NATIVE_CONFIGS=lowered
  scripts/native-check.sh late`) by hand after the last code commit: rc
  0.
- Each broken variant fails its check.
- `just check`, the core tier, on the final code commit: `failed=0`, or
  each failure counted on both commits under the rule's clause.

## Rules of the house that bind here

- A fix is shown by its test failing on the starting commit; a test that
  passes there is said to pass there.
- A hand-back quotes one run of every switch, option and environment
  variable the module adds.
- A by-hand output is made after the last code commit, and the hand-back
  names its file's time beside that commit's.
- A read of a counter says what the line of code counts
  (`exhaustedScavenges` is not "scavenges").
- A hold read from the environment by a product is one line, off by
  default, named in the doc, and its cost on the path it sits in is said.
- No token is printed into a kept file (`docs/PROCESS.md`).
- A struct the hot path reads through does not grow where a later field
  moves: the new word goes where the disassembly diff shows no offset
  moved in a checked function, or the diff is expected and named.

## Not in this module

- The margin `relocation.runKernel.true.stw` at 0.80 of its bound.
- The seam `VM.forwardMethods` and the rule it lacks.
- The model of the native tier.
- The iPhone's speed on `walk`.

## Deliverables

- The commits, the doc's "As built" in this file, the two tables, the
  rule and every raw file under `~/kajo-scratch/primitive-stops/`.
- A hand-back map read against Parts, Tests and The bar, item by item,
  what is not met first.

## Open questions

Build the recommended option; decisions only.

1. Is the method's word cleared when the primitive is over? Recommended:
   yes, unless the A/B shows the clear and not the store costs a row.
2. Does `kajo` read a hold from the environment for item 3's test?
   Recommended: yes, one line; the other way to force the order is a
   debugger.
3. Under the sanitizer, do the two configurations run seeds until a
   reserve ran out, or more seeds always? Recommended: until it ran out,
   bounded, with the count printed; it tests the same claim and costs
   time only when the edge is late.
