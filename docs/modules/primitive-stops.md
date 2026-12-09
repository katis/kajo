# What a stop inside a primitive does not see, and two thin tests

## Status

Built 2026-12-09 by a build agent and verified by the main session
(decision 90, "As built" below): the four items are fixed, each with its
forcing test first; the core tier `failed=0` on 9dbd6f3, one test-only
commit before the final code commit. What follows is the brief as it was
written.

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

## As built

Built 2026-12-09 by a build agent from the main session's prompt
(`~/kajo-scratch/primitive-stops/prompt.md`). Starting commit 4499e31.
Raw files are under `~/kajo-scratch/primitive-stops/` and are named
relative to it. The rule (`rule.txt`) was written at 13:03:30, after the
start was measured against itself (`ab-control/table.md`) and before any
number of part 2; addendum 1 (the decoy's answer, before any of the
forcing test's numbers) has its own time line in `rule-time.txt`.
Toolchain: swift.org 6.4.2 first on PATH.

### Part 1: allocations and collections inside a stop

Every call under `Sources/KajoVM` that allocates through a fallback
(`allocate`, `allocateBytes`), collects or compacts (`collect`, `compact`,
`collectOldSpace`, `compactOldSpace`), forwards (`becomeForward`) or runs
the promote-all hook (`prepareOldSpaceOperation`), with the stop it runs
in and the roots it gives. "Holds the stop's" means the roots include
`gatherRoots`' (every live Process's stack, the running workers'
`receiver` and `method` registers, the result registers, the ready
queues, the pending roots). A collection's roots also reach the
promote-all scavenge it begins with: `collect(extraRoots:)` hands them to
`prepareOldSpaceOperation`, whose hook scavenges from exactly those roots
when it is given an array and from `gatherRoots` only when it is given
nil.

| site | stop | roots given | the stop's? |
|---|---|---|---|
| `installInDictionary` (`ObjectModel/ObjectModelPrimitives.swift` 321), primitives 97 and 98 | the install's own (`stopWorld ... { _ in work() }`) | `[cls, sel, method]` and the fill | **no** (item 1); the no-VM path the same three |
| `replaceMethodInStop` (the same file, `VM.replaceMethods`, tests only) | a host stop | none: `tryAllocateAny`, no fallback | no collection |
| `Machine.allocate` slow path (`Interpreter/InterpreterState.swift` 321, 322) | the allocating worker's | `stop.roots()` with `keep` | yes |
| `Machine.collect`, `compact` (the same file, 367, 378; primitives 11 and 12; `VM.collect`) | the caller's | `$0.roots()` | yes |
| `Poll.swift` 103 (a full collection due at a poll) | the poller's | `$0.roots()` | yes |
| `fullCollection` (`Nursery/YoungAllocation.swift` 224, 227; scavenge, large-object, Symbol-table and entry stops) | the caller's | `stop.roots()` | yes |
| `promoteAllForOldSpace` (the same file, 421 to 463) | the operation's | `extra ?? gatherRoots(vm, [])`, then `roots + kept` | yes when given nil; the caller's array otherwise |
| `primMakeMethod`, `makeMethod` (`ObjectModel/LiveMethods.swift` 165, 362, 372; primitive 143) | the make's | `stop.roots() + [code, class]` | yes |
| `inStop` users (`ObjectModel/LiveClasses.swift` 265, 475, 593, 607, 627, 718, 729, 795, 796, 807; primitives 145 to 147, 163) | the class operation's | `roots()` and the operation's own objects (`keep`) | yes |
| `inInstanceStop` (`ObjectModel/InstancePrimitives.swift` 142 to 224; primitives 167 to 170) | the walk's | `stop.roots()` (and the first Array) | yes |
| `saveProcesses` (`Processes/SavedProcesses.swift` 181; primitive 142) | the save's | `stop.roots()` | yes |
| `become` (`ObjectMemory/Become.swift` 20), `reshape` (`Reshape.swift` 70), `snapshot` (`Snapshot.swift` 188) | the caller's | the hook with nil | yes |
| `VM.forwardMethods` (`Workers/VM.swift` 723, tests only) | a host stop | `becomeForward(extraRoots: &none)`: the hook gets `[]` | **no**: the promote-all scavenge runs with no roots (the seam is not this module's; said, not shown) |
| `Image.allocate`, `allocateBytes` (`Loader/Image.swift` 213, 231), `FuzzEntry`, `saveImage` (`Loader/ImageFile.swift` 104), `Interpreter.collect` | no stop: the image build, a fuzz input, an image saved after its VM ended, the standalone interpreter | the build's or the interpreter's | not in a stop |

Starting position 1 holds for every primitive: no other allocation inside
a stop gives fewer roots than the stop's. The table names one more site,
the host seam `VM.forwardMethods`, whose empty array (not nil) gives its
promote-all no roots at all; it is a test seam that the brief keeps out
of this module ("the seam `VM.forwardMethods` and the rule it lacks"), so
it is said and not shown.

### Part 1: raw oops held across a call that can stop or park

| function | value | call that can stop or park | what holds it meanwhile | used after |
|---|---|---|---|---|
| `send` (inline) | the method from the cache or `lookupMiss` | none between the lookup and `invoke` (the poll is before) | - | `invoke` |
| `invoke` | the method | none before `primitiveSend` or `activate` | - | - |
| `primitiveSend` | `method` (raw word) | `primitive(prim, m, call)`: any primitive that allocates, stops, polls or stalls (below) | **nothing**: `save` records the caller's registers, no frame of the callee exists, `frameHolding` sees no frame | the out-of-memory error's selector; with no bytecodes the error's selector; else `om.count(of: bytecodes)` and `activate` (item 2) |
| `primitiveSend` | the receiver and arguments | the same | the stack (`regs.sp` covers them) | the result's store |
| `activationPrimitive` | `method` | none: closure activation, `spreadArray`, `isSelectorOf` and `runsOnce` do not stop; `perform` hands over to `send` and does not come back | - | `primitiveFailure` (refuted by reading) |
| `specialSend` | no method (decision 89) | - | - | - |
| `superSend` | the method from the cache or `lookupMiss` | none between the lookup and `invoke` (the poll is before) | - | `invoke` |
| `doesNotUnderstand` | `handler`, the class's `doesNotUnderstand:` method | two `m.allocate` (the Array, the Message): each can stall, park for another worker's stop or stop the world | **its class's method dictionary only** | `invoke(..., handler, ...)` (the same shape as item 2; found, not this module's: the brief keeps item 2's fix to `primitiveSend` and `activationPrimitive`) |
| `stackOverflow` | `method` | `grown`: `growStack` mallocs under the scheduler lock, no stop | - | `activate` (decision 89: VT_OVERFLOW refuted) |
| VT_INVOKE (`nativeInvoke`) | `method` | `invoke` → `primitiveSend` | nothing (as `primitiveSend`) | `primitiveSend`'s three paths; the test's hook after |
| VT_SEND (`nativeSendSlow`) | `m` from `lookupMiss` | none before `invoke` | - | `invoke` → `primitiveSend` |
| VT_DNU (`nativeDNU`) | the selector and receiver (stack, literal frame) | `doesNotUnderstand` (above) | - | - |
| VT_OVERFLOW, VT_SPECIAL | decision 89: refuted by a test and by reading | | | |

The primitives that can stop, park, poll or stall before they answer
(so before `primitiveSend` reads its method again):

- every primitive that allocates through `Machine.allocate` or
  `allocateBytes`, whose slow path can stall for the collector
  (`stallForCollector`), park for another worker's stop or stop the world
  and collect: 3 and 4 (`new:`, `basicNew`), the copies, the String,
  Symbol, LargeInteger, Float and Array answers of module 8's primitives,
  `doesNotUnderstand`'s Message, 166 (`plainBytecodes`);
- those that stop the world themselves: 8 (`become:`), 11 and 12, 97 and
  98, 142 (save), 143 (make), 145 to 147 and 163 (classes), 167 to 170
  (the instance walks); interning a Symbol at a full bucket
  (`bucketAtLargest`: a stall, then a stop with a full collection);
- those that poll between chunks (`byteWorkPoll`: the long byte objects'
  copies, fills, compares and searches in `ObjectModel/LongBytes.swift`,
  38 through `Relocation/Hazard.swift`, the slot copy in
  `ObjectModelPrimitives.swift`), each of which fails when a stop it
  parked in changed a length;
- 39 (`slowPeek`, tests only), which waits in a blocking region;
- the Process primitives (20 to 34) that suspend: they leave with
  `exit == .suspended` and `primitiveSend` never reads the method then.

### Part 1: the forcing tests on the start

Commit a83385c adds the tests, one seam, one hold and the prints to the
start; nothing else of the product changed.

- **Item 1, shown.** `anObjectHeldOnlyByAStackSurvivesAnInstallWhoseAllocationCollects`
  for 97 and 98 (`KAJO_INSTALL_ROOTS_BY_HAND=1` there), on a83385c's
  product, which is the start's for these primitives
  (`runs/part1/install-roots-start.txt`): both read `held=true
  installed=true collections=2 answer=@1 error=Optional(primitiveFailed
  #at: (receiver MethodDictionary) primitive 1 in UndefinedObject>>holder
  at pc 43) verifierFailures=0`. The Array held only by the holder's
  stack was freed by the dictionary allocation's collection and its entry
  given to the new MethodDictionary.
- **Item 2, shown, at a hook after the primitive.** No primitive both
  stops and then fails on demand, so the seam is a test's hook in
  `primitiveSend` between the failed primitive and the method's use
  (hook kind 3, `primitiveFailedHookKind`, on the worker's existing
  `nativeTier.wrapperHook`; `runs/part1/item2-seam.diff`, one load and a
  branch on the failure path). The forcing test
  (`Tests/KajoVMTests/Interpreter/PrimitiveMethodTests.swift`) holds
  worker 1 there for `failing` (`prim=3` with no argument fails), replaces
  the method in its class (`VM.replaceMethods`) and collects (`VM.collect`),
  each a host stop the worker parks in from the hook. Then, if the method
  was freed, it copies a decoy method (it answers 66) until a copy takes
  the freed entry. Interpreter, 3 of 3
  (`runs/part1/primitive-method-start-interpreter-{1,2,3}.txt`):
  `primitive-method before release: engine=interpreter freed=true
  landed=false tries=300`, then `KajoVM/ObjectMemory.swift:206: Assertion
  failed` (the load of the freed entry) and the test process ended on
  signal 5. No decoy landed in 300 copies. A reading, not shown: `refillEntries`
  takes the sweep's runs last first, and an image method's low index sits
  in one of the last runs to go.
  VT_INVOKE, 3 of 3 (`runs/part1/primitive-method-start-VTInvoke-*.txt`):
  `engine=native fired=true freed=false landed=false tries=0 parks=3
  invokeAfter=true answer=7`. The path is reached (the VT_INVOKE wrapper's
  own hook saw the method after `invoke`), and the method is not freed
  because a module bound at start keeps its methods as roots (decision
  88's answer 3). A method with no native code, or one bound late, would
  have no such root; that was not built.
- **Item 3, shown.** `KAJO_SERVE_HOLD_MS` (a sleep in `serveTarget` after
  the flush, before the signals were set; `runs/part1/item3-hold.diff`)
  and `aSignalWhileTheTargetIsHeldAfterItsTokenLineEndsInOrder` (hold 10 s,
  60 s under the sanitizer; the signal sent after one evaluate, 14 ms
  after the token line), 3 of 3 for each signal
  (`runs/part1/serve-hold-start-{1,2,3}.txt`): `serve-signal SIGTERM
  hold_ms=10000 in_hold=true status=15 reason=signal ms=0 socket_left=true`
  and `serve-signal SIGINT hold_ms=10000 in_hold=true status=2
  reason=signal ms=0 socket_left=true`. Starting position 5 holds.
- **Item 4, read.** Each seed of the two configurations now prints
  `random-exhausted config= native= seed= tasks= exhausted= kept=
  scavenges= ycLocal= ycOffloaded= promoted= fullRun= reclaims=
  youngAllocs= blocks= heap=` (`exhausted` is `exhaustedScavenges`: the
  scavenges whose promotion found no block and kept objects in place).
  Five runs a mode of the interpreter's test alone under the sanitizer
  beside twelve busy loops (`runs/item4/part1-*.txt`, `part1-read.txt`,
  loops alive 12 of 12): `exhaustedReserve` failed 1 of 5 and
  `exhaustedReserveOffload` 2 of 5. Over the ten runs no seed reached the
  edge more than twice in five: seeds 2, 4, 5, 7 and 10 each counted
  exhausted scavenges in one or two runs and none in the others, and the
  same seed's old space ended at 6 to 17 of its blocks from run to run
  (seed 2 under `young=offload`: 17, 12 and less). `ycLocal` and
  `ycOffloaded` read 0 in every seed of both modes: with no promotion
  reserve every young collection is the stop-the-world scavenge, so the
  two modes reach the edge the same way. The reading: a seed counts one
  only when its promotions, however its tasks fall on the four workers'
  24 KiB nurseries and whenever its scavenges come, need a block at a
  moment its heap of `3 + 2 * tasks + 2` blocks has none; about one seed
  in ten does so in a given run (10 seeds of 100 seed runs counted one), so ten seeds
  read 0 in about a third of the runs. Starting position 6 holds: the
  edge depends on the schedule, not on the seed.

  The native twin (`randomProgramsAgreeWithTheirModelNatively`) adds the
  same configurations' exhausted scavenges to a tally of its own and
  never asserts it: its only tally assertion is `slowedMarker`'s. The
  brief's "has the same assertion" was wrong. Its five runs a mode under
  the same load (`runs/item4/part1-native-*.txt`, `part1-native-read.txt`,
  loops 12 of 12) read the same edge: 14 seeds of 100 seed runs counted
  one, and one run (`exhaustedReserveOffload`, run 5) read 0, which the
  assertion, had it been there, would have failed.

### Part 2: the fixes

- **Item 1** (e0ce53b). `primInstallMethod` passes `stop.roots()` to
  `installInDictionary`, whose dictionary allocation gives them to its
  fallback (outside a VM, `rootsForPause()` and the class, selector and
  method, as `inStop` does). The test for 97 and 98 runs in every test
  gate; on the head both read `answer=42 error=nil verifierFailures=0`
  (`runs/part2/items12-head.txt`). The table named no other site to fix.
- **Item 3** (213c6bb). `serveTarget` sets SIGINT and SIGTERM to be
  ignored and makes their sources before the address and token lines.
  The hold `KAJO_SERVE_HOLD_MS` (one environment read at serve start,
  nothing per request; off unless set) now sits after the token line,
  inside `withExtendedLifetime(sources)`, so a signal during it finds the
  sources alive. The forcing test (hold 3 s, 30 s under the sanitizer, in
  every test gate) on the head, 3 of 3 for each signal
  (`runs/part2/serve-hold-head-{1,2,3}.txt`, hold 10 s there): `status=0
  reason=exit ms=10002 to 10007 socket_left=false`.
- **Item 4** (799aa34). See below for the runs.
- **Item 2.** The worker's word `Worker.primitiveMethod` (last in the
  worker, so no offset the interpreter or a native module reads moves)
  holds the method for the primitive's length: `primitiveSend` stores it
  before `primitive(prim, m, call)`, reads it back after (the test's hook
  now runs between the two), and clears it (also on the suspended path).
  `gatherRoots` adds each worker's word to every stop's roots, and
  `forwardPendingRoots`, which both forwarding stops call after
  `becomeForward`, rewrites it. `activationPrimitive` is unchanged
  (refuted by reading, table above). The broken variant is
  `NativeTierTestSwitches.primitiveMethodNotARoot` (the word left out of
  `gatherRoots`; behind `NativeTierConfig`'s one reference, so no offset
  of `VMConfig` moves), run by hand because the worker's read of the
  freed entry traps: `KAJO_PRIMITIVE_METHOD_BROKEN=1`
  `theBrokenVariantFreesTheMethodByHand` read `freed=true landed=false
  tries=300` and then `KajoVM/ObjectMemory.swift:206: Assertion failed`
  (`runs/part2/broken-variant.txt`). On the head the forcing test reads,
  interpreter: `engine=interpreter fired=true freed=false parks=3
  answer=7`; VT_INVOKE: `engine=native fired=true freed=false parks=3
  invokeAfter=true answer=7`. The A/B under the rule follows.

**The cost of item 2, by the rule** (`rule.txt` items 1b and 1c). The
start against itself (`ab-control/table.md`, 12:58 to 13:03; beside it
`runs/ab-control-beside-*.txt`) gives each row's spread. Form A (store
before the primitive, read back and clear after) against the start, the
aligned A/B by hand on 9dbd6f3 (`ab-formA/table.md`, read in
`runs/ab-formA-read.txt`): no row costs. Every instructions ratio is at
most 1.003, under the rule's 1.005. Past the spread on the median, and so
"near": `arith` at 1 worker 1.018 (fastest 1.020), `ivars` 1.011
(1.006), `st-ivars` 1.009 (1.011), and at 8 workers `arith` 1.066,
`ivars` 1.098, `st-closures` 1.095 and `storeheavy` 1.051. None of these
kernels fails a primitive in its loop, and `interpret` is the start's
instruction for instruction (below), so they are the spread decision 72
describes; the machine was not quiet (Spotlight's indexer at 150 percent
of a core when the run began, `runs/ab-formA-beside-start.txt`). `alloc`
at 8 workers read 0.988. Form A is kept; form B was not needed (open
question 1 as recommended: the word is cleared).

**The hot path.** The disassembly diff of `git clone --local` trees of
4499e31 and 9dbd6f3 (`runs/disasm-1/list.txt`, `reasons.txt`, made after
the last code commit): `functions compared=402 same=391 differ=11
unpaired=4`, `interpret(_:_:)` among the same. The eleven: `primitiveSend`
(the word), `gatherRoots` (the word and the switch), seven specializations
of `stopWorld` (`gatherRoots` inlined into the stops' closures; the install
primitive's closure now uses its stop), `verifySchedule` (the same
instructions under one more block label: source lines above it moved) and
`Interpreter.init(image:)` (the worker's new last word zeroed). Unpaired:
`primitiveFailedHookAt` (new) and three new `stopWorld` specializations.
`just arc-check`: `names: 162 of 162 found (157 symbols of 147 functions,
15 of 15 atomics probes)`, `primitiveSend` 394 instructions, ARC 0.

**Item 4's runs** (799aa34). Under the sanitizer beside twelve busy
loops, 10 runs a configuration of the interpreter's test and 10 of the
native twin's, each alone (`runs/final/random-*.txt`, `native-*.txt`,
`summary.txt`, loops 12 of 12): 40 runs, 0 failures, 0 sanitizer
reports. Each run prints `random-exhausted edge config= native= seeds=
count= bound= tally=` and the margin `random.exhaustedEdge.<config>.<engine>`.
The interpreter's `exhaustedReserve` took 11, 15 and 16 seeds in three
runs and 10 in seven; `exhaustedReserveOffload` 24 in one and 10 in
nine; the native twin 12, 13 and 15 in three runs and 10 in seventeen.
The most any run took is 24 of the bound of 100. In plain builds the
count is already 100 and nothing changes. The native twin now asserts
the tally above 0 for these two configurations where its seeds are not
given.

**Item 3's runs.** `ServeSignalTests` alone (debug) beside twelve busy
loops, 10 runs on 9dbd6f3 (`runs/final/serve-*.txt`): 40 of 40 cases
`status=0 reason=exit socket_left=false`, the hold's cases with
`in_hold=true` (the signal 39 to 40 ms after the token line). Under the
sanitizer and the same load the suite passed once (`suites-serve.txt`;
the hold's cases 31.7 s each, the signal 0.45 to 0.48 s into a 30 s hold).
The Linux gate's piece `stop`: `cases=4/4 ... unix-TERM:0 unix-INT:0
tcp-TERM:0 tcp-INT:0` (`gates/linux.txt`).

**New and changed suites under the sanitizer beside twelve busy loops**
(`runs/final/suites-*.txt`): the install-roots test, `PrimitiveMethodTests`
and `SwitchTableTests` (6 tests) and `ServeSignalTests` (2 tests, 4 cases)
passed, 0 reports; the random programs as above.

**By hand after the last code commit** (`gates/summary.txt`, from 13:30 on
9dbd6f3): `arc-check`, `native-golden`, `native-kernel-test`, `native-cc`,
`native-late` (st-replace retired 6 and reused 6 at 1 and 8 workers),
`seeded`, `model-check`, `ios-check`, `apps` and the Linux gate's `build
golden kernel-test stop vm-tests` (569 tests, `findings_skipped=1`), all
rc 0.

**Switches, seams and variables added.** `KAJO_SERVE_HOLD_MS` (the hold;
quoted above); `primitiveFailedHookKind` (the hook kind 3 on the worker's
`nativeTier.wrapperHook`, a test's seam); `Worker.primitiveMethod`;
`NativeTierTestSwitches.primitiveMethodNotARoot` with
`KAJO_PRIMITIVE_METHOD_BROKEN=1` (by hand; quoted above);
`KAJO_EXHAUSTED_SEED_BOUND` (the edge's bound; 100 by default; with
`KAJO_SEEDS=3 KAJO_EXHAUSTED_SEED_BOUND=40` in a debug build:
`random-exhausted edge config=exhaustedReserveOffload native=false
seeds=3 count=3 bound=40 tally=3`, `runs/final/seed-bound-quote.txt`);
`ScavengeTally.peek`.
The by-hand gates of part 1 (`KAJO_INSTALL_ROOTS_BY_HAND`,
`KAJO_PRIMITIVE_METHOD_BY_HAND`, `KAJO_SERVE_HOLD_BY_HAND`) went with the
fixes.

**Not done, and found.** `doesNotUnderstand` holds its handler method's
raw oop across two allocations that can stop (the second table): the
same shape as item 2, outside the functions the brief lets this module
change; not shown. The host seam `VM.forwardMethods` gives the promote-all
hook an empty array, so its scavenge has no roots (the first table); not
this module's. The standalone interpreter's `rootsForPause` does not
include `primitiveMethod`: outside a VM nothing but the primitive itself
can replace a method while it runs. VT_INVOKE's forcing line on the start
read `freed=false`: a module bound at start roots its methods, and no
late-bound form of the test was built.

### The tier

`KAJO_CHECK_OUT=~/kajo-scratch/primitive-stops/check just check` on
9dbd6f3 (`check/gates.log`): `check-tier done core failed=0 8958s` (decision
89's tier 8865 s), 21 gates rc 0, `leftover=0`. Gate times against that
tier's: `swift-test-load` 538 s (558), `tsan-load` 2959 s (2839),
`test-release` 222 s (201), `soak` 272 s (281), `linux` 967 s of 3600
(997). Test counts: the VM shard 563 (560: the three new cases), the
compiler shard 183 (182: the hold's test), tools 39; 0 sanitizer reports
in every shard; the four fuzzers `build=ok`. The tier's A/B
(`check/ab/table.md`) by rule 1b: no row costs (instructions at most
1.002); near at 1 worker, as in the A/B by hand, `arith` 1.012, `ivars`
1.013 and `st-ivars` 1.007, each with instructions 1.000; `alloc` at 8
workers 0.994. The matrices (`matrix-mac` 868 s, `matrix-iphone` 930 s;
`check/matrix-*.txt`): the oracle ring rows (`young=stw`) missed 5, 4 and
6 frames of 1200 on the Mac and 3, 4 and 1 on the iPhone (2, 8, 5 and 2,
6, 2 in decision 89's), 0 fallbacks; the hog rows miss by design.

The margins table (`check/margins.md`) read PAST for the native twin's
`random.exhaustedEdge.*.native`: 100 of 100 seeds in the plain gates,
where the bound is the count and nothing can run past it. 49da671 prints
that margin only where the bound is above the count (test code only), and
`swift-test-load` and `soak` were run again alone on it through
`gates-lib.sh` (`check-2/gates.log`: rc 0 in 544 and 312 s; no
`exhaustedEdge` margin; the native twin's tallies 27 and 42 over 100
seeds). The other gates were not run again: 49da671 changes one test
print, and every by-hand check above ran on 9dbd6f3, whose product code
is 49da671's.
