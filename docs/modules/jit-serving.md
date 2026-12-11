# Serving under the JIT

Brief, 2026-12-12, by the main session while the owner was away. The
starting commit is the one this file is committed in. Facts:
`~/kajo-scratch/jit-serving/facts.md` (a reader's, at b657b47, a file
and a line for each).

The owner's direction (decision 100) and answers (decisions 105 and
106): the hot JIT is the default for development on the Mac. `kajo
test` has it since decision 106. This module gives it to the
command-line development target, `kajo run <image> --protocol <socket>`:
first serving under an explicit `--jit`, then as the default. The Mac
apps are the module after this one (the owner: "they should") and are
not touched here.

It is built and then measured (decision 100). The checks stay: tests
before the code with their broken variants, the gates, `interpret` in
the disassembly, a hand-back that says first what is not met.

## What the facts say

- Almost all of the JIT already reaches a serving target. `DevTarget`
  makes a `ShellVM`, which makes its VM through `Headless.configs`, so
  `options.jit`, `options.native` and `options.nativeCode` would reach
  it; `VM.start` would start the compile thread, the close joins it and
  the VM's end ends the code's owner (facts A, B).
- What stops it is one refusal in `Sources/kajo/Compile.swift` ("--jit
  does not serve yet"), and `jitBeforeStart` being called before the
  image file is read (facts A, F).
- A serving target reads none of the `jit*` counters, prints no run
  line and says nowhere which engine it runs; `session.open`'s answer
  has no such field and no request answers the target's configuration
  (facts B, G).
- The protocol's operations lean on rules the native engine already
  keeps (frames are the VM's frames, no pc names a native address, a
  stepped Process runs interpreted, a forward unbinds, a class is not
  reshaped or removed while a frame runs its method), but no test runs
  a real target under compiled code: the test target that holds
  `DevTarget`'s tests does not link `KajoAOT`, and the one that does has
  no `KajoDev`. No in-image test stops a Process in the debugger, steps
  or suspends (facts C, D).
- Not sure, from reading: whether the running-frame rule's
  `interp.regs.method` names the method of a frame that native code is
  running when a stop finds the worker there; how the compile thread
  stands in the save's hold and stop (facts C, E).
- `--snapshot-at` beside `--protocol` is parsed and silently ignored; a
  test helper `randomProgramsResumeAcrossEngines` has no caller the
  reader found (facts E).

## Step 0: what decision 106 left, and two things the facts found

Each is small, each has a forced or failing run before its fix.

a. `aLongChainOverTheProtocolIsAReply` waits on a clock of 1200 s under
   the sanitizer for a compile of 20 000 sends, and read 714, 870, 889,
   875 and 1016 s in five tiers. The target emits nothing while it
   compiles. Make the wait a quiet-bounded one on something the target
   does (the test's process holds the target's `ShellVM`: its
   allocation or collection counters move while the compiler runs), with
   a ceiling, the two margins printed, and a forced slow run that fails
   on the start's clock and passes after. First say what the 1016 s are
   made of (the compiler's own time against waiting for a worker).
b. `Smalltalk class>>methodListsOf:` appends a line per method to one
   growing String. Write it to a stream; its output is the same text
   (the two tests that compare it pass unchanged), and the round trip's
   longest quiet stretch under the loaded sanitizer is read before and
   after (117 of 300 s before).
c. `scripts/ab-table.py`'s mark says "the interpreted rows move with the
   place alone", which decision 106's own table contradicts. It says
   what is known: the places differ, and a row that differs at equal
   instructions is read against a control. `scripts/check-tier-test.sh`
   gets a check of the table's output on a small fixture.
d. `--snapshot-at` beside `--protocol` is refused with a line (exit 2):
   a serving target takes no such option today and says nothing.
e. `randomProgramsResumeAcrossEngines`: find whether any test calls it.
   If none does, either call it from a test that then passes, or remove
   it with a row that says what it asserted; a helper nobody runs is not
   a test.

## Step 1: a serving `kajo` under an explicit `--jit`

1. **One place makes a JIT's set-up.** What `jitBeforeStart` does after
   its option checks (the facts, the memory front's symbols and
   interface, the region, unit 0, the configuration) moves into a
   library function of `KajoAOT` that answers a value or a refusal with
   its word and its line, and never exits. `kajo run`, `kajo test`, the
   default and the tests call it; the apps will. `KajoCompilerTests`
   links `KajoAOT` (a test target; no app target does, and `new-check`
   still reads `lowering=0` and `KajoAOT=0` for every app binary).
2. **`kajo run <image> --protocol <socket> --jit hot|all|product`
   serves.** The image is read before the set-up. The refusal goes. An
   explicit `--jit` that cannot start still stops `kajo` with its line,
   as for `kajo run` without `--protocol`. `--compile` beside
   `--protocol` stays refused. `--native` beside `--protocol` works
   today and stays.
3. **A serving target says its engine.**
   - A line of its own at start, before the address line
     (`kajo: engine=<e>`), with every reader of a serving `kajo`'s
     output checked (`ServeSignalTests`, `scripts/linux-inside.sh`'s
     `stop` piece, `scripts/device.sh`, `scripts/remote-session.sh`,
     `scripts/link-probe.sh`, `scripts/new-check.sh`'s `refuses`, the
     client commands).
   - `session.open`'s answer gains `engine`. The engine is the host's
     fact: the host sets it on its `ShellVM` and the kernel reads it
     through a primitive, as it reads `stopsForDebugger`; a host that
     sets nothing answers `interpreter`. The image never decides it.
   - At the end, one line with the engine and, under a JIT, the compile
     thread's counters (methods compiled, groups published, entries at a
     send and at a block, the code's bytes, the thread's CPU), and
     `jitStoppedLine`'s text when compiling stopped. The counters are
     read after the close has joined the thread.
4. **Each protocol operation, against compiled code, in a real target.**
   A `RunningTarget` can be made under `--jit hot` with low thresholds,
   so that the method under test is compiled and entered before the
   operation, and each test asserts by a counter or the frame's marker
   that it was (a test that passes interpreted proves nothing here).
   Write the table first: operation, what must hold, the rule of the
   native engine it leans on (file and line), the test. At least:
   - an error inside a compiled method stops for the debugger; the
     frames, their source ranges and their variables are right;
   - step into, over and out from that stop, through bound methods and
     back; the stepped Process runs interpreted and goes back to
     compiled code after `proceed`;
   - `process.restart` and `process.retrySend` of a frame whose method
     is bound;
   - `process.suspend` of a Process inside a compiled loop stops it at a
     poll, and its frames are right;
   - `process.terminate` runs unwind blocks through compiled frames;
   - `method.compile` replacing a method that another Process is
     calling in a compiled loop: the next call runs the new method, the
     old code is unbound, and no call runs neither;
   - `method.remove` the same;
   - a class redefined or removed while a Process is inside a compiled
     method of it is refused with the refusal that names the Process (the
     reader's "not sure": read what the rule reads for a worker inside
     native code, and write the forcing test before trusting it);
   - `evaluate` and `process.evaluate` in a frame of a bound method;
   - `test.run` of the kernel's tests through the protocol;
   - `Smalltalk snapshot: '<path>'` through `evaluate` while the compile
     thread works: the save completes, the saved image loads and its
     Processes resume interpreted, and the argument for the compile
     thread in the save's hold and stop is written down (the model
     `docs/models/save-hold.md` changes in the same commit if the
     protocol does).
   Each new test fails on the start or has a broken variant that fails
   (the switches that exist: `jitEntryIgnoresStepping`,
   `jitNoFlushAfterPublication`, `nativeDeathKeepsLine` and the rest),
   and the debugger tests run once under a stress configuration
   (`perturbed` or a stop at every poll) as well.
5. **Found faults are fixed here** when the fix is small and in the
   serving path; a fault in a core protocol is shown by its forcing
   test, said first in the hand-back, and fixed only with the model
   where one covers it.

## Step 2: the default

`kajo run <image> --protocol <socket>` with none of `--jit`,
`--compile`, `--native` and `--bind-late` runs as `--jit hot` on macOS
when the lowering is found, through the same non-failing path as `kajo
test`'s default: when it cannot compile, the target serves interpreted
and one line says why; a default never stops a target that would have
served. `--jit off` names the interpreter. Linux's default stays the
interpreter. A release image is refused by the target as before, with
no line about engines.

A gate fails when the default silently falls back: the gate
`jit-default` also starts a serving `kajo` on the development image
with no engine named, has it run code through the protocol until
compiled code was entered, reads `engine=jit-hot` from the start line
and from `session.open`, ends it with SIGTERM and reads the end line's
counters. What that costs the gate is said; the tiers' lists change
only under a rule written before any timing.

## Measured after it is built

- **A scripted session, the default against `--jit off`**: the same
  requests against a serving `kajo` on the Mac (the remote session's
  script against a Unix socket or loopback TCP, or the protocol tests'
  heaviest requests in a loop), three launches an arm, alternating:
  each request kind's median and longest time, the target's CPU, the
  compile thread's CPU and the code's bytes. Reported, not a bar.
- **An idle serving target wakes nothing.** A serving `kajo` with one
  client connected and nothing asked for 30 s, under `--jit off` and
  under the default, after a burst that compiled code: the process's
  wake-ups and CPU over the window. The bar: the JIT adds no timed
  wait (within one wake-up a second of the interpreted target). A
  compile thread that polls is the VM's whole idle cost on a phone
  later; find it here.
- **Memory over a long session**: resident size and the code region's
  bytes after the kernel's tests ran three times through `test.run` in
  one target, against once. Reported.
- **Linux, by hand**: the Linux gate's ten kernels under `--jit hot`
  and its `stop` piece's serving `kajo` under `--jit hot`, in the
  container as `scripts/linux.sh` runs it. `--jit` has never run on
  Linux; what it shows is reported, and a fault found is said first. A
  piece joins the gate only under the tiers' rule.

## The bar

- Every gate of the core tier passes on the final code commit.
- `interpret` is the start's, instruction for instruction (the
  disassembly diff on the final code commit), and the tier's A/B is read
  with both sides' loop places and the start against itself.
- Every test of step 1's table passes and shows by a counter that the
  operation met compiled code; each has a failing run on the start or a
  broken variant.
- An idle serving target under the JIT wakes within one wake-up a
  second of an interpreted one.
- The default never stops a target that serves interpreted; each
  fallback has its line and its test; the gate fails on a silent
  fallback.
- No app or shell links the lowering; `new-check` reads `lowering=0`
  for every app binary.
- The new suites pass under the sanitizer beside twelve loops, read for
  their margins.

## Not in this module

The Mac apps and the shells (next). `--compile` while serving. Code
kept across launches. Inlining (ADR 0016). Any device. A default for
`kajo run` without `--protocol` (it stays interpreted). A request that
saves an image or answers counters (`session.open`'s `engine` is all
the protocol gains). Where a save may write: `Smalltalk snapshot:`
takes any path a String names, in a serving target too; that is a
question for the owner (a place the host writes is the host's to
decide) and is not changed here.

## Choices the module builds as recommended

The owner may reverse each.

1. The engine is said at start, in `session.open`'s answer and at the
   end; the protocol gains one field and no request.
2. The JIT's set-up is a library function of `KajoAOT`, and
   `KajoCompilerTests` links `KajoAOT`.
3. The default is for macOS; Linux serves interpreted unless `--jit` is
   named.
4. `--compile` beside `--protocol` stays refused; `--snapshot-at`
   beside `--protocol` becomes a refusal.
5. Linux under `--jit` is run by hand and reported; it joins a gate
   only under a rule.

## As built

By the build agent, from 770a6f6. Written as the module goes; what is not
met comes first once the module is done.

### Step 0

- **0c** (55876c0). `scripts/ab-table.py`'s mark now says what is known:
  "a row that differs at equal instructions is read against a control (the
  base built twice, or the base with its code moved)". `check-tier-test.sh`
  reads the table over a fixture (`Tests/KajoCompilerTests/Fixtures/ab-table/`,
  `expected.md` byte for byte; equal places print no mark; a checksum that
  differs is exit 1): 250 checks. The start's script over the fixture
  differs from `expected.md` (`cmp` rc 1, `~/kajo-scratch/jit-serving/step0/c-start-cmp.txt`).
- **0d** (a3ff77b, 150418c). `kajo run <image> --protocol <socket>
  --snapshot-at N` is refused (exit 2, "kajo: --snapshot-at does not
  serve: ..."). `ServeEngineTests.snapshotAtBesideProtocolIsRefused`: the
  start's `kajo` served for the test's 120 s and was killed (`step0/d-start.txt`,
  `d-start-2.txt`), the head's refused in 0.3 s (`step0/d-head.txt`). The
  first form of the test leaked the start's `kajo` (its reader threads held
  the process object, so the `deinit` that kills it never ran); 150418c
  fixed the test before anything else used it.
- **0e**. `randomProgramsResumeAcrossEngines` is a parameterized `@Test`
  itself, in the resume shard of every test gate: the last tier's
  `swift-test-load.resume.txt` has its twelve lines ("40 seeds, 40 saved,
  failing []" and the rest). The facts' "no caller" was a search for a
  `@Test` that calls it; nothing is changed.
- **0a** (ee0ed5c). What the 1016 s were: the test alone under the
  sanitizer beside twelve loops took 156.2 s with 149.5 s of the workers'
  CPU (`step0/a-tsan-load-before/`), and plain 4.4 s with 4.4 s: the
  compiler's own time is the whole reply when the test runs alone. The
  gates' 714 to 1016 s are the shards beside it (four test processes and
  twelve loops on twelve cores), not the target waiting for a worker of
  its own. The wait is now on the VM's `preemptions` counter (the
  compiling Process runs out its budget slice after slice; the probe saw
  it move at 582 of 603 quarter seconds under the loaded sanitizer, and
  nothing of the target emits while it compiles), quiet-bounded (60 s,
  300 under the sanitizer) with a ceiling (1200, 3600), the two margins
  `...aLongChainOverTheProtocolIsAReply.quiet` and `.total` printed and a
  line `long-chain sends= total= workerCpu= longestQuiet= progress=`.
  Forced: `KAJO_LONG_CHAIN_SENDS=60000 KAJO_LONG_CHAIN_BOUND=5` (11.7 s of
  compile against a bound of 5 s): the start's test with the seam alone
  (`step0/a-seam.diff`) failed 3 of 3 ("no reply to method.compile within
  5.0 s", `a-forced-start-seam.txt`); the head's quiet wait passed 3 of 3
  with a longest quiet stretch of 0.3 s (`a-forced-after.txt`).
- **0b** (782a3e3). `Smalltalk methodListsOf:` writes each class's lines
  to a stream. The two tests that compare its output pass unchanged (7
  tests in 2 suites, `step0/b-plain-after.txt`). Under the sanitizer
  beside twelve loops, the round trip alone: the listing's longest quiet
  stretch 2.6 s before and 2.6 s after, the sources' 6.1 and 5.9 s
  (`step0/b-tsan-load-before/`, `b-tsan-load-after/`). So the 117 s of the
  last tier's gate was its load, not the copying; the change is the
  brief's and changes nothing measurable alone. The gate's own number is
  read in the tier.

### Step 1: the table of operations

Written before the tests (`Tests/KajoCompilerTests/JitProtocolTests.swift`).
Every test makes a `RunningTarget` under `--jit hot` with
`KAJO_JIT_TICKS=2`, `KAJO_JIT_CALLS=2` and `KAJO_JIT_GATHER_US=0` (the
test's settings, through `JitSetups.make`'s environment; the product's
defaults are unchanged), defines its own class through `class.define` and
`method.compile`, runs the methods under test until the bound list names
them (a wait on the compile thread's groups and the workers' ticks, quiet
bound and ceiling), and reads the engine in a host stop
(`ShellVM.nativeLook`: the bound list's names, the workers' jit and native
counters, native markers on each Process's stack). Each asserts that the
operation met compiled code by one of those, read before and after it.

| operation | what must hold | the engine's rule it leans on | test |
|---|---|---|---|
| an error inside a compiled method stops for the debugger | the stop's frames are the VM's frames with the compiled method among them, its source range is the failing send's text, its variables read right through `process.evaluate` | AOT rules 1 and 2 (`docs/modules/aot.md:65-73`): native frames are VM frames and no pc names a native address; a native send that finds no method goes through `nativeDNU` (`Sources/KajoVM/Native/NativeInterface.swift:189`) into the VM's own `doesNotUnderstand`, and the interpreted frame above a native caller gets its marker (`markCaller`, `:122`) | `anErrorInACompiledMethodStopsWithItsFramesAndVariables`: the method bound, an entry at the doit's send, a native marker on the stopped Process's stack |
| step into, over and out from that stop, through bound methods | the step stops in the bound callee's frame and back in the caller after the send; the stepped Process runs interpreted; after `proceed` it enters compiled code again | rule 11 (`aot.md:128-129`): `nativeStepping` (`NativeInterface.swift:74`); the entry at a send declines while stepping (`Sources/KajoVM/Native/NativeHot.swift:510-514`); primitive 158 puts the step marker over a native marker (`Sources/KajoVM/Processes/Debugging.swift:101-134`) | `aStopInACompiledMethodStepsThroughBoundMethodsAndProceedsCompiled`: `jitDeclinedStepping` up while stepping, `jitEntered` up after `proceed`; broken variant `jitEntryIgnoresStepping` |
| `process.restart` and `process.retrySend` of a frame whose method is bound | the send runs again and answers what the defined method answers | rule 6 (`aot.md:93-100`): `terminateTo`'s move of the running frame (`Sources/KajoVM/ObjectModel/Frames.swift:507`); the frames are VM frames (rule 1) | `restartAndRetryInAFrameOfABoundMethod`: the frame's method bound and a native marker on the stack at the stop; an entry after the restart |
| `process.suspend` of a Process inside a compiled loop | it stops at a poll, reason `suspended`, its top frames are the loop's method with its variables | an interrupt is taken at `pollSlow` (`Sources/KajoVM/Workers/Poll.swift:60-72`), which the native polls call (`NativeInterface.swift:142-180`); the entry declines with the attention word set (`NativeHot.swift:520-523`) | `suspendStopsACompiledLoopAtAPoll`: the loop's method bound and the interpreter left for it at a poll (`toNativeAtPoll`) before the suspend |
| `process.terminate` | the unwind blocks run through compiled frames | rule 6 and rule 1: one frame kind for the unwind walks | `terminateUnwindsThroughACompiledLoop`: the loop bound and run natively before the terminate, `#ensured` after |
| `method.compile` replacing a method another Process calls in a compiled loop | the next call runs the new method, no call runs neither, the old method's code is unbound when it dies | the install primitive is a stop: every worker's caches are flushed at a pause (`Sources/KajoVM/Interpreter/InterpreterState.swift:423`); under `--jit hot` an install queues nothing (`Sources/KajoVM/Native/NativeRetirement.swift:375-397`); a dead method is unbound in the stop that finds it dead (`nativeDeathPass`, `:168`, from a full collection too, `Sources/KajoVM/ObjectMemory/Collector.swift:160`) | `aMethodReplacedUnderACompiledLoopIsCalledNextAndTheOldOneUnbound`: the caller and the callee bound before, calls counted by version, `nativeUnboundDeath` up after a collection; broken variant `jitNoFlushAfterPublication` |
| `method.remove` the same | the next call runs the inherited method, no call runs neither | as above, primitive 98 | `aMethodRemovedUnderACompiledLoopFallsToTheInheritedOne` |
| a class redefined or removed while a Process is inside a compiled method of it | refused, the refusal names the Process | the running-frame rule (`runningMethod`, `Sources/KajoVM/ObjectModel/LiveClasses.swift:320-349`) scans every Process's stack words up to its `sp` and a running one's registers; native code flushes its registers before every call into the VM (`flushForPoll` at its polls, ADR 0015) so a worker stopped inside native code has its `sp` and frame header on the stack; the facts' "not sure" is this test | `aClassIsNotReshapedOrRemovedUnderItsCompiledLoop`: the loop bound and entered at a poll; on a fault the redefine would answer ok |
| `evaluate` and `process.evaluate` in a frame of a bound method | a read and a write of the frame's variables | a Context made from a native frame carries its marker (`Machine.materialize`, `Frames.swift:87`) and evaluates as any Context | in the first test (`s`, `i`, `n`, and an assignment read back) and `evaluateSendsIntoABoundMethod` (a plain `evaluate` whose send enters compiled code) |
| `test.run` of the kernel's tests | they pass, with compiled code running them | rule 7 (`aot.md:101-107`): the same observable behaviour | `kernelTestsRunThroughTheProtocolUnderTheJit`: a subset of the kernel's TestCases by filter, groups published and entries made during it |
| `Smalltalk snapshot: '<path>'` through `evaluate` while the compile thread works | the save completes, the saved image loads and its Processes resume interpreted | the save's hold waits for the workers that run Processes only (`otherRunnersInside`, `Sources/KajoVM/Processes/SavedProcesses.swift:115-121`) and saves in a stop; native markers are stripped (`:244-262`); the compile thread is a participant (`workerCount + 2`) and reads the heap only inside its participation, so in the save's stop it is parked or outside the VM and publishes nothing until the stop ends | `aSaveWhileTheCompileThreadWorksLoadsAndResumesInterpreted`: the compile thread held in its batches (`KAJO_JIT_HOLD_US`) and lowering across the save, the saved image resumed in an interpreted target whose Process goes on |

The argument for the compile thread in the save's hold and stop, as read:
the hold (`saveImageWithProcesses`, `SavedProcesses.swift:64-110`) sets
`saveHold` and waits until no other Process-running worker is inside, then
stops the world. The compile thread holds no Process, so the hold does not
wait for it. The stop reaches it as it reaches every participant: inside
its participation (reading facts, publishing a group) it parks at its next
poll between methods; outside (lowering in Cranelift, touching no heap
object) it is not inside, and to publish it must enter its participation,
which waits for the stop to end. So nothing the save reads changes under
it, and nothing the compile thread publishes is in the saved image: the
saved stacks carry no native marker and the bound list, units and
resume table are the process's, not the image's. No protocol changes and
`docs/models/save-hold.md` is unchanged.
