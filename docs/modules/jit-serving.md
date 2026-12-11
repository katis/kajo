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
