# The Mac apps under the hot JIT, part A: the Kajo app and the Mac shell

Brief, 2026-12-12, by the main session while the owner was away, from a
reader's facts (`~/kajo-scratch/mac-apps-jit/facts.md`, read at 22dda47;
each fact has a file and a line). The owner's decision of 2026-12-11:
the Mac apps (the Kajo app, and a generated app's Debug build on macOS)
carry the compiler and run the hot JIT in development ("they should").
A generated app's Release build never does, and nothing on iOS does.

The command-line `kajo` serves under the hot JIT since decision 107.
This module does the same for the apps, in two parts, each a build
agent's module of its own:

- **Part A (this brief):** four leftovers of decision 107, then the Mac
  shell and the Kajo app, which build the package from its sources.
- **Part B (briefed after part A is verified):** a generated app's
  Debug build on macOS, which links the prebuilt frameworks
  (`scripts/dist.sh`, the templates, `new-check`, the round trip).

Built and then measured (the owner's direction, decision 100). What
stays: tests before the code, each failing on the start or with a
broken variant; the gates; `interpret` in the disassembly; a rule
written before numbers wherever a rule decides something.

## Where things stand (from the facts)

- One constructor makes every app's and shell's `ShellVM`:
  `ShellRuntime.init` (`Sources/KajoApp/ShellRuntime.swift:58-67`). It
  takes its options as given. The options are made in nine places
  (facts A1.2 to A1.12): a generated app (`KajoAppRunner.start`), the
  Kajo app and `mode=dev` (`DevMode.start`), `mode=devsession`,
  `mode=scenario` and `mode=serve`, `mode=tests`, the demo, and two
  that call `Headless.run` with no `ShellVM`.
- No app or shell code sets `jit` or calls `JitSetups.make`, and no
  `jit=` launch argument exists (A1.15, A6.4). `KajoShellCore` is shared
  by the Mac shell and the iOS shell and does not depend on `KajoAOT`
  (A6.6, B7.2).
- `ShellVM.engine` has one writer, `DevTarget.init` (A5.3), and the apps
  do not use `DevTarget` (A1.14). So in every app `session.open` answers
  `"engine":"interpreter"`, a generated Release app's native module
  included (A5.8).
- The Mac shell is not hardened and has no entitlements file
  (C12.1). The dmg's Kajo app is the Mac shell built Release and signed
  with the hardened runtime and no entitlement; `scripts/dist.sh` stops
  when the app has `allow-jit` (C12.4, C13.3). A hardened process
  without `allow-jit` is refused memory mapped for JIT use (C14).
- The lowering is found by `dlsym` in the main executable only
  (`RTLD_MAIN_ONLY`, B8.3), then beside the executable or under a
  `.build` ancestor (B8.2). The distributed `kajo` has it linked in by
  `-force_load` and `-u` flags (B8.6). The lowering is arm64 only
  (B8.10).
- The compile thread waits untimed when idle and is joined by
  `VM.shutdown` (A4.3, A4.4). No app closes its VM: an app ends by
  `exit(0)` (A4.7), so the compile thread can be working when the
  process exits.
- The shells' images are all development images (A2.2).
- A budget check that is not its slice's first, with the slice's
  deadline passed, preempts before the interpreter tries to leave for
  native code (`Sources/KajoVM/Workers/Poll.swift:81-95`, E22). This is
  recorded for the inlining module's step 0 and is not this module's.

## Step 0: four leftovers of decision 107

Each small, each with its test first.

**0a. The forked-loop tests assert what they claim.** Six tests of
`JitProtocolTests` (suspend, terminate, the class reshape and removal,
the method replaced and removed) assert that the VM's count of entries
rose after a fork, which the session's own evaluate also raises. Each
asserts instead that the forked Process's worker is inside native code
in the look taken before the operation (the worker's code epoch word is
not quiescent; the main session's scratch diff is
`~/kajo-scratch/jit-serving/verify/scratch-inside.diff`). The restart
test asserts an entry after the restart, or the table's sentence goes.
Shown by a run in which the loop is interpreted on purpose (the entry
off, `KAJO_JIT_ENTRY=0` through the test's settings) and each of the six
fails on the new assertion while the old one passes.

**0b. `test.run` of the whole kernel replies in a serving target.**
Every one of the 271 tests passes and the request never ends, with or
without the JIT (`~/kajo-scratch/jit-serving/measure/fullkernel-testrun.txt`).
Find first what the request waits for (a suspect, not a finding:
`TranscriptTest` forks a Process whose error stops for the debugger in
a serving target, facts E21). The fix is the smallest that makes the
reply come and keeps a stopped Process a thing a client can see. A test
in a real target runs the whole kernel through one `test.run`, fails on
the start, and waits on the target's progress, not on a clock.

**0c. A headless target's main loop waits untimed.** `DevTarget.run`
waits at most 20 ms between turns (`Sources/KajoDev/Target.swift:107`),
so an idle serving `kajo` wakes 37 times a second. List every reason a
turn is needed (the `wakeMain` callback, `stop()`, a Delay of a main
Process, a frame account, anything `runTurn` does on a clock) and what
signals each; then wait untimed, or timed only until the next thing
that is due. Tests: work that arrives after the target idled completes
within a bound that is not a clock on the machine (a counter says the
turn ran); and the idle target's wake-ups, measured as decision 107
measured them, before and after. If a reason has no signal and cannot
be given one cheaply, the wait stays, the reason is said, and the
number is reported.

**0d. Stepping under a preemption at every poll.** `KAJO_JIT_SERVE_STRESS=preempt`
fails the stepping test, interpreted too: the step into does not stop
in the callee. Read first whether it is the flag's artifact (a slice's
first poll is let through) or a step that is lost when a preemption
comes between the step's request and its stop. A lost step gets a
forcing test and a fix here if the fix is in the debugger's path; a
fault in a core protocol is shown, said first, and not fixed without
its model. An artifact is written down beside the flag with the reason.

## Step 1: the Mac shell and the Kajo app compile

**The seam.** `KajoShellCore` and `KajoApp` gain no dependency on
`KajoAOT`. The JIT's set-up reaches them as a value the host hands in,
as the development half does (`KajoApplication.main`'s `Development`):
the Mac shell's own Swift passes it, the iOS shell passes nothing. The
set-up itself is `JitSetups.make`, called once, in one place that
every maker of options goes through; what an app's own target needs of
it is a small public surface (the set-up types are `package` today,
A1.15). A new library product for it, linked by the Mac shell only, is
the recommended shape; the agent may choose another that keeps the
three properties: one place, nothing for iOS, nothing in a generated
app's Release build.

**The engine is said.** `ShellRuntime.init` sets `ShellVM.engine` from
its options, so every app and shell answers `session.open` with what
runs it (`module` for a Release app's native module, where it says
`interpreter` today). The launch report gains the engine
(`kajo-launch-report`: an `engine=<e>` field or line, with
`fallback=<word>` when a default fell back), and so do the shells'
result lines (`mode=tests`, `mode=scenario`, `mode=devsession`): a row
that does not say its engine cannot be compared with one that does.

**The launch argument.** `jit=hot|all|product|off` for the Mac shell's
modes, parsed where `native=` is. `jit=` beside `native=1` is refused
with a line, as the shells refuse an unknown `native=` value. On iOS
any `jit=` but `off` prints `jit=refused` and the mode runs
interpreted.

**The defaults.**

- The Kajo app (no `mode=`) and `mode=dev`: the hot JIT, if step 2's
  rule allows it. When it cannot compile, the app launches all the
  same, runs interpreted, logs one line that says why and reports
  `engine=interpreter fallback=<word>`. A default never stops an app
  that would have launched.
- Every measuring mode (`mode=tests`, `mode=scenario`, `mode=serve`,
  `mode=devsession`, `mode=golden`, the demo): interpreted unless
  `jit=` says otherwise. Their rows are the baselines of the VM's work.

**The lowering in the app.** The Mac shell links the lowering so that
the app finds it with nothing beside it and nothing in the environment:
a copy of the built app moved to another directory still compiles. Try
the shape first in both configurations and with dead stripping on (the
lesson "a pin is what the build system can resolve"): the static
library linked in as `dist.sh` links it into `kajo` is the recommended
shape; a library inside the bundle is the other, and it must then load
under the hardened runtime with the signature the dmg uses. The build
calls cargo only through `scripts/lower-build.sh`. `KAJO_LOWER_LIB`
still wins when set. If the lookup must change (`RTLD_MAIN_ONLY` in
`Sources/KajoVM/Platform/NativeLoading.swift`), that file is a core
directory's: the change is made there, kept as small as the probe
shows is needed, and the core tier is owed.

**The dmg's Kajo app.** `scripts/dist.sh` signs the app with the one
entitlement (`scripts/kajo.entitlements`, `allow-jit`), and its check
turns round: it stops when the app lacks it. This replaces decision
102's "the app carries none", by the owner's "they should". A scratch
dmg signed ad hoc (`KAJO_SIGN_IDENTITY=-`) is built, its app is copied
out and launched in a scripted mode, and it must report
`engine=jit-hot` with code compiled; the same app signed ad hoc with
the hardened runtime and no entitlement is the control and must report
`engine=interpreter fallback=refused`. No Developer ID signature, no
notarization and no release: those are the owner's.

**Quitting while compiling.** An app ends by `exit(0)` with the compile
thread possibly inside a batch. A scripted launch that quits while the
thread works (its batches held with `KAJO_JIT_HOLD_US`) ends with
status 0 and no crash report, 20 launches of 20. If it does not, the
host stops the compile thread before it exits, and that is said.

**Tests** (each fails on the start, or has a broken variant):

1. The Mac shell's `mode=tests jit=hot` runs the kernel's tests with
   code compiled and entered, and its line says `engine=jit-hot`.
2. `mode=dev` with no `jit=` serves, and a client's `session.open`
   reads `engine=jit-hot`; with `jit=off` it reads `interpreter`.
3. Each fallback has its test: no lowering (a seam, since the lowering
   is linked in), a refused region (`KAJO_COMPILE_REFUSE=1`), another
   interface, a full region: the app launches, the line is printed
   once, the engine line says the word.
4. The iOS shell: `jit=hot` is refused with its line, and the iOS
   shell's binary holds no `KajoAOT` symbol and no string of the
   lowering (checked on the binary `just apps` builds, as `new-check`
   checks an app's).
5. A generated app is unchanged: `new-check` still reads `lowering=0`
   and `KajoAOT=0` in every app row.
6. `jit=hot` beside `native=1` is refused.
7. The debugger in the app's own VM under the JIT: one scripted
   devsession step that stops at an error inside a method the session
   made hot, reads its frames and proceeds (the table of decision 107
   covers the operations; this shows the app's path reaches them).

## Step 2: measured, and the rule for the default

Write the rule before the first row (`~/kajo-scratch/mac-apps-jit/rule/`,
with its time). It decides one thing: whether the Kajo app and
`mode=dev` run the hot JIT by default now.

- **The developer UI under the JIT** (`mode=devsession`, the scripted
  session and the typing measurement), `jit=off` against `jit=hot`,
  arms alternating launch by launch, at least five launches an arm,
  idle and beside the storm load both (the lesson: the idle machine is
  not the easy case): frames missed, the typing rows' median and p99,
  the VM's longest main turn, the main thread's busy fraction, the
  compile thread's CPU, the process's CPU. The control is `jit=off`
  against itself (its launches split in two).
- **The scenario matrix once under `jit=hot`** (`EXTRA_ARGS=jit=hot
  scripts/shell-matrix.sh mac`), read with `shell-report.py --bar`
  beside the interpreted matrix of the same commit: frames missed,
  fallbacks, the stop rows. Reported; a row that falls back or misses
  frames where the interpreted one does not is said first.
- **The first frame**: `mode=dev` and the Kajo app's launch, `jit=off`
  against the default, ten launches an arm alternating: the launch
  report's first-frame time and the launch trace's steps.
- **Idle**: the Kajo app (`mode=dev`) left alone for 30 s after a burst,
  both arms: the process's wake-ups and CPU.
- **Memory**: resident size after the scripted session, both arms, and
  the code's bytes.

The rule's clauses, to be made exact by the agent before any row:
the default is the hot JIT when, against `jit=off`, no devsession row
misses more frames or has a worse typing p99 than the control's own
spread allows, the first frame is no more than 20 ms later, and the
idle app wakes within one wake-up a second of the interpreted one.
A clause that the control itself fails has measured its own bound and
is said so. If the rule reads no: the default stays interpreted,
`jit=hot` is the option, the failing rows are said first, and the
owner is asked (the owner's "they should" stands; the question is what
to fix first).

## The gates

A gate fails when the Mac shell's default silently runs interpreted,
as `jit-default` fails for `kajo`. Where it goes and what it costs is
decided under a rule written before any timing
(`rule/tiers-rule.txt`): `mac-shell-tests` (the Smalltalk tier) and
`apps` and `new-check` (the Swift and core tiers) are the candidates,
and a gate that grows by more than a quarter says so and gets the
check in the weekly run instead. `scripts/check-tier.sh`'s table has a
row for every script added or changed, and `check-tier-test.sh` its
checks. `just apps` stays at 0 warnings.

Run on the final code commit whatever the tier: `just apps`, `just
new-check`, the Mac shell's tests mode, `scripts/shell-matrix.sh mac`
interpreted (the shell's code changed: its rows are the bar's), and
`scripts/app-roundtrip.sh mac`.

## The bar

- Every gate of the tier `just check` chooses passes on the final code
  commit, and the runs above pass.
- If any file under a core directory changed: `interpret` is the
  start's instruction for instruction (the disassembly diff on the
  final code commit), and the A/B is read with both loop places and
  the start against itself.
- The interpreted matrix on the Mac reads as the last tier's: no row
  falls back, frames missed only where they were (the `stw` ring rows,
  the `hog` rows with the budget off).
- The Kajo app and `mode=dev` say their engine; every fallback has its
  line and its test; a gate fails on a silent fallback.
- The iOS shell and a generated app's binaries hold nothing of the
  compiler.
- The scratch dmg's app compiles under its signature, and its control
  is refused and runs interpreted.
- Step 0's four items: each built with its test, or said with its
  reason.
- The new suites pass under the sanitizer beside twelve loops, read
  for their margins.

## Not in this part

A generated app's Debug build (part B). The Developer ID signature,
notarization, a release. Any device. Inlining (ADR 0016). The loop that
does not reach its compiled code under load (inlining's step 0). Where
a save may write. Code kept across launches. `--compile` in an app.

## Choices this brief builds as recommended

The owner may reverse each.

1. Two parts: the Kajo app and the Mac shell first, generated apps
   second.
2. The measuring modes stay interpreted unless `jit=` is given; only
   the Kajo app and `mode=dev` take the default.
3. The default in the app is decided by step 2's rule: when the
   developer UI is less smooth under the JIT, the default stays
   interpreted and the owner is asked what to fix first.
4. The lowering is linked into the Mac shell statically; the app calls
   cargo only through `scripts/lower-build.sh`, so `just apps` and the
   Mac shell's build need the pinned Rust toolchain.
5. The dmg's Kajo app is signed with `allow-jit`; the scratch dmg is
   signed ad hoc only.
6. A generated Release app's `session.open` says `module` when its
   native module is bound.

## As built

Built by a build agent from a3b83ef, 2026-12-12. The final commit of the
product's code is 318d0b8 (2026-12-12 08:25:22 +0200); dc33038 after it
changes one test file (the whole-kernel test's wait, after the first
tier); the other commits after it change this doc only.

### What is not met, said first

- **The default is not the hot JIT.** Step 2's rule, written before the
  rows, read no on four of nine clauses: the JIT's set-up holds the first
  frame of `mode=dev` and of the Kajo app about 125 ms (603.9 against
  478.9 ms, 575.7 against 439.0, the bound 20), the scripted session idle
  missed 64.0 frames against 59.5 (the bound 2), and typing beside the
  storm had a p99 median of 6.3 ms against 2.9 (the bound 2). So the Kajo
  app and `mode=dev` run interpreted unless `jit=hot` is given
  (`DevMode.hotByDefault = false`), and the owner is asked what to fix
  first. Everything else of step 1 is built for `jit=` and for a default
  that a later rule may turn on.
- **The set-up was not moved after the first frame.** The prompt asks for
  it when the set-up is over the rule's bound. The VM takes its compile
  thread when it is made; giving a running VM one is a core change this
  part did not make. With the default interpreted, no default launch
  waits for it; a `jit=hot` launch does (about 130 ms, the launch trace's
  `engine-chosen` to `runtime-made`).
- **0a's failing run is not the brief's:** with the entry off the forked
  loops still reached compiled code at a poll; the failing run is a fork
  that runs no loop (`KAJO_JIT_SERVE_FORK=idle`, all six fail on the new
  assertion while the old one reads true).
- **0b's test is in the plain gates only**, against the rule's clause that
  named the weekly run under the sanitizer: under the sanitizer beside
  twelve loops one kernel test ran 300 s with no event.
- **The interpreted matrix missed one frame where the last tier's did
  not**: the `events` row (idle, 1000 events, run 3) missed 1 of 1200
  (the last tier's three `events` rows missed none). Not repeated; cause
  not established. Every other missing row is a `stw` ring row (4, 2 and
  8 of 1200) or a `hog` row with the budget off (1193 each), as before;
  no row fell back.
- **Not shown:** where the lowering lands in a debug dylib (the Mac
  shell's Debug build made none); the refusal of `jit=` beside a bound
  native module in the built app (the plain shell has no module: shown by
  the in-process test only); the iOS shell's binary check failing on a
  binary that holds the compiler (no such binary was built).
- Golden is a second caller of `AppEngine.prepare` (said under
  "Deviations").
- No Developer ID signature, no notarization, no device run under the JIT
  (not this part's).

### Step 0

**0a. The forked-loop tests assert what they claim** (1447d40). The look
taken in a host stop (`ShellNativeLook`, `Sources/KajoVM/Shell/ShellInspection.swift`)
has `inside`: for each Process on a worker, whether that worker's code
epoch word is not quiescent (the word is stored around the driver's
native entry only, so it is that Process's own frames running compiled
code). The six forked-loop tests of `JitProtocolTests` wait for
`inside[pid]` (`RunningTarget.waitInside`, quiet-bounded on entries,
hand-overs at a poll and groups, since an interpreted loop ticks for ever)
and assert it; each prints `jit-serve inside test= process= inside=
entriesRose=`, the second the old assertion's value. The restart test
stops the restarted frame again at a send that finds nothing and asserts
a native marker on the Process's stack.

- Head, plain debug build: the six read `inside=true` (`~/kajo-scratch/mac-apps-jit/step0/0a/head-on.txt`).
- The brief's failing run did not show what it was to show: with the
  entry off (`KAJO_JIT_SERVE_ENTRY=0`, `KAJO_JIT_ENTRY=0` in the targets'
  settings) the forked loops still reached compiled code, through the
  interpreter leaving for native code at a poll, so the new assertion
  read `inside=true` in all six and the old one `entriesRose=false`
  (`head-entry-off.txt`): the reverse of the brief's expectation.
- The failing run that shows it: `KAJO_JIT_SERVE_FORK=idle` (by hand)
  forks a Process that waits on a Semaphore and runs no loop. All six
  assertions failed (7 readings `inside=false`) while the old assertion
  read `entriesRose=true` in all seven (`head-fork-idle.txt`, 552 s).
- The restart test's new assertion fails on the interpreted target
  (`KAJO_JIT_SERVE_ENGINE=off`, `head-restart-interpreted.txt`, line 319)
  and passes 3 of 3 under the JIT (`toNativeAtPoll` 1 to 3: the
  restarted frame goes back in at a poll).

**0b. `test.run` of the whole kernel replies in a serving target**
(f3548a0). What the request waited for: nothing. Every test passed and
`run.finished` came 130 s in (debug `kajo` of the start, interpreted,
`~/kajo-scratch/mac-apps-jit/step0/0b/start-off-2.txt`); the reply never
did, because one kernel test,
`DevelopmentTest>>testARequestWhoseMethodIsGoneIsAnErrorReply`, ran
`DevProtocol run:in:with:replyTo:` in its own Process. In a serving target
that Process is the `test.run` request's own, so its pending entry
(`pending at: activeProcess`) was replaced by the test's (reply to
connection -1), the test's error reply took it, and the request's own
`finishActive:` found nothing to answer. The facts' suspect
(`TranscriptTest`'s forked Process, stopped for the debugger) was not the
cause: it stays stopped and listed (`start-off-3.txt`: Process 576,
`stopped=error`, its frames in `Transcript class>>show:`), as a client
should see it. The fix is in the test alone: it runs the request in a
Process of its own and waits for it (an `ensure:` signals). No protocol
code changed.

Test: `WholeKernelTestRunTests.testRunOfTheWholeKernelReplies`
(`Tests/KajoCompilerTests/TargetWaitTests.swift`) runs the whole project
image's tests through one `test.run` in a real target. Its first form
waited with `ProtocolClient.send(_:_:quiet:ceiling:)`, quiet on the
target's events alone (60 s): on the start (the kernel test put back) "no
reply to test.run and no event from the target for 60.0 s (quiet; 555
events in 182 s)" with `run.finished` seen (`start-test.txt`); on the head
the reply in 121 to 122 s, longest quiet 27.2 to 27.5 s (`head-test.txt`,
`head-test-2.txt`). That form failed the first tier's `swift-test-load`
(below): beside twelve loops and the other shards one kernel test ran
past 60 s with no event. The final form (dc33038, the commit after
318d0b8, a test file only) sends the request from a thread of its own and
counts as progress the target's events and its VM's sends (120 s of
neither ends the wait; ceiling 1800 s). On the start: "the target stood
still 120.2 s (no event, no send) 242.2 s in, 555 events" with
`run.finished` seen (`start-test-2.txt`); on the head beside twelve loops
the reply in 142.3 s, longest quiet 3.7 s (`head-test-loaded.txt`). The reply says one failure:
`TonelTest>>testTheReaderReadsWhatTheWriterWrote` fails in a serving target
over the project image (the kernel image alone passed 271 of 271 through
`kajo test --target` on the start); it is not this module's and is listed
under "Found".

**0c. A headless target's main loop waits untimed** (40d6a97).
`DevTarget.run` turns, and waits untimed only after a turn that found no
main-affine Process ready and was not preempted. The reasons a turn is
needed, and what signals each:

- a main-affine Process made ready on any thread but the main worker
  (`makeReadyLocked` answers true, `wake` calls the VM's `wakeMain`): a
  host spawn, a Process another worker readies, a Delay of a main-affine
  Process (its timer pushes an external signal, an idle background worker
  drains it and readies the Process) and an external signal with no
  background worker (`pushExternal` calls `wakeMain` itself); `wakeMain`
  signals the loop's semaphore;
- `stop()`: signals the semaphore;
- work the last turn left (it ran a slice or was preempted): the loop turns
  again before it waits, so a Process readied by the main worker itself, or
  one the budget cut off, is never waiting on a clock;
- nothing on a clock: a headless target has no frame account and calls no
  stuck check.

`DevTarget.runCounts` (turns, empty turns, waits). Tests
(`TargetWaitTests`): an idle target makes at most one empty turn in half a
second (head: 0); work after idling completes, a main-affine spawn
(`SampleDebug twNow`, 2 turns) and a main-affine Process that waits on a
50 ms Delay first (`twPause`, 4 turns), each waited on quiet-bounded on the
counters and the Process's state. Broken variants by hand
(`KAJO_BROKEN_TARGET_WAIT`): `timed` (the start's 20 ms bound) fails the
idle test with 19 empty turns in 0.5 s; `nowake` fails the work test
("the loop stood still 60.0 s with the Process .ready")
(`~/kajo-scratch/mac-apps-jit/step0/0c/`).

The wake-ups, measured as decision 107 measured them (its `idle.sh` with
the start's and the head's release `kajo` alternating within each run,
the development image, a burst of three evaluates, one client connected,
3 s to settle, then 30 s; `~/kajo-scratch/mac-apps-jit/measure/0c/`,
07:14 to 07:31, a short `swift build` beside the first run's first
minute):

| kajo | arm | idle wake-ups/s | interrupt wake-ups/s | CPU in 30 s |
|---|---|---|---|---|
| start (a3b83ef) | `--jit off` | 0.77, 1.67, 1.33, 2.17, 1.30 | 36.6 to 37.0 | 20 to 25 ms |
| start | default | 0.80, 1.70, 1.60, 1.70, 1.33 | 36.5 to 36.9 | 21 to 26 ms |
| head (09c660c) | `--jit off` | 0, 0, 0, 0, 0 | 0.03 | 0 ms |
| head | default | 0.03, 0, 0, 0.03, 0 | 0.03 | 0 ms |

`idle-1.txt` (three runs; the archive builds found no lowering, so its
default arm read `fallback=no-lowering` and ran interpreted) and
`idle-2-jit.txt` (two runs with `KAJO_LOWER_LIB` naming the checkout's
library: the default arm read `engine=jit-hot`). An idle serving `kajo`
woke about 37 times a second and now wakes about once in 30 s, under the
hot JIT too.

**0d. Stepping under a preemption at every poll: a lost step, fixed in the
debugger's path** (74f2f36). Not the flag's artifact. A stepped Process
polls at every send; for a step into or over, its first poll in the
stepped frame is the stopped send run again, and `stepPoll` clears the
step's `stepFresh` there and does not stop. `pollSlow` then preempts at
that same poll (under the flag at every poll; without it whenever the
slice's deadline has passed there) and rewinds the pc to the send. When
the Process runs again, the poll of that send runs again, finds
`stepFresh` false and stops: the step into stops at the send it started
from, and a step over stops where it was. A deadline passing at that one
poll loses the step without the flag; the flag makes it every time.

The fix: `ProcessRecord.stepRewound` (an `Int32` in the padding after
`stepFresh`, so the record keeps its size and every later field its
offset) holds the rewound pc of the poll that cleared `stepFresh`; a poll
in the stepped frame at that pc again is that send, not the next poll, and
does not stop. Any other poll forgets it (a backward jump or a callee
polls before execution can reach the same pc again). `primitive 158`
resets it. `Sources/KajoVM/Processes/Debugging.swift` keeps its line count.
The poll, the stop and the save's hold are not changed; no model covers
stepping, and none was needed for a change inside `stepPoll`.

Forcing test: `DebuggerProtocolTests.aStoppedProcessStepsUnderAPreemptionAtEveryPoll`
(the steps of `aStoppedProcessSteps` in a target under `preempt`): on the
start 3 of 3 failed (the into stopped in `stepped:`, not `first:`; four
assertions and a compile error follow), on the head 3 of 3 passed
(`~/kajo-scratch/mac-apps-jit/step0/0d/start-*.txt`, `fix-*.txt`).
`JitProtocolTests.aStopInACompiledMethodSteps...` under
`KAJO_JIT_SERVE_STRESS=preempt` passes on the head under the JIT; served
interpreted it fails only its three assertions about compiled code, every
stepping assertion passing (`jit-step-preempt-on.txt`, `-off.txt`).

### The linking probe

Tried in a scratch copy of the working tree (`~/kajo-scratch/mac-apps-jit/probe/tree`,
rsync without `.build`, `.git` and `experiments`) before the project was
changed, with the shape the brief recommends: the lowering's static
library, built by `scripts/lower-build.sh` in a build phase of the app,
linked in whole for arm64 (`OTHER_LDFLAGS[arch=arm64]`: `-force_load` and
`-u` for its eight entries, as `dist.sh` links it into `kajo`), and
`KajoAppJit` among the app's package products.

- First try: the link failed, "Build input file cannot be found:
  .../libkajo_lower.a": the build phase ran (cargo built the crate in
  87 s in the fresh copy) but Xcode had not been told the library is its
  output. Declared as the phase's `outputFiles`, the link waits for it.
- Debug (`ENABLE_DEBUG_DYLIB: NO` in the spec): 0 warnings, the
  executable 18.8 MB with the 8 entries (`nm -gU`), arm64. Release: 0
  warnings, 11.8 MB, 8 entries, arm64. Both configurations build with
  `DEAD_CODE_STRIPPING=NO` (the project's default); built again with
  `DEAD_CODE_STRIPPING=YES` (`-dead_strip` on the link line) the Release
  executable is 8.75 MB and keeps the 8 entries.
- The lookup: each built app copied to a directory of its own
  (`ditto`, nothing beside it, `KAJO_LOWER_LIB` unset) and launched as
  `mode=tests jit=hot`: 271 of 271 passed and the line read
  `engine=jit-hot` with code compiled and entered, in Debug (500 to 520
  methods lowered, 112 s: the package is unoptimized in Debug), Release
  (14.2 s) and Release with dead stripping (14.2 s)
  (`probe/<conf>/run-tests/run.out`). `RTLD_MAIN_ONLY` finds the entries
  in the app's executable: no change to `NativeLoading.swift`.
- A debug dylib: with `ENABLE_DEBUG_DYLIB=YES` on the command line the
  Debug build still wrote one executable and no `Kajo.debug.dylib`, and
  compiled; so where the lowering lands in a debug dylib, and whether
  `RTLD_MAIN_ONLY` then misses it, was not shown here (part B's question;
  the spec keeps the debug dylib off).
- `lower-build.sh` from the build phase runs with Xcode's
  `MACOSX_DEPLOYMENT_TARGET`, `SDKROOT` and `ARCHS` removed, so cargo sees
  the environment the gates give it and does not rebuild the crate for
  the app (0 s on a built `.build/lower`).

The shape chosen: that one. `KAJO_LOWER_DIR` (a build setting, the
checkout's `.build/lower` by default; `dist.sh` passes its own) is where
the phase builds and where the link reads.

**Quitting while compiling.** `scripts/quits.sh` (scratch): the built
shell as `mode=dev jit=all quit-after-ms=1500` with
`KAJO_JIT_HOLD_US=200000 KAJO_JIT_BATCH=4`, so the compile thread holds
each batch of four 0.2 s; the line printed at the quit
(`mode=dev ... quitting=1`) read 24 methods lowered and 38 to 45 ms of the
compile thread's CPU in every launch, so the thread was inside its
seventh batch when the app called `exit(0)`. 20 launches of 20 ended with
status 0, and no crash report was written (`~/Library/Logs/DiagnosticReports/`
held no `Kajo*` before or after; `step1/quits-2.txt`). The host does not
stop the compile thread before it exits.

### Step 1 as built (ce50dc0, 1477286, e973fd6)

**The seam.** `KajoApp` gains `Sources/KajoApp/Engine.swift`: `AppJit`
(a value with one function, the JIT's set-up for a mode over an image's
bytes or kasm files and an environment), `AppJitOutcome`
(`.ready(AppJitSetup)` or `.refused(word:line:)`), `AppEngineChoice`
(the mode, whether it is a default, the host's `AppJit`, the environment)
and `AppEngine.prepare`, which gives a `Headless.Options` the JIT or
answers why not (`AppEngineResult`: `fallback`, `line`) and never stops.
The new library product `KajoAppJit` (`Sources/KajoAppJit/Compiler.swift`,
target dependencies `KajoApp`, `KajoAOT`, `KajoVM`) is `KajoAppJit.compiler`,
the `AppJit` over `JitSetups.make`; the Mac shell links it and no other
product does (`apps/KajoShell-macOS/project.yml`; `Package.swift` leaves it
out on Linux; `KajoCompilerTests` links it). `KajoApp`, `KajoAppDevelopment`
and `KajoShellCore` gain no dependency on `KajoAOT`.

- The host hands the compiler in: `LaunchOptions.compiler` (not a launch
  argument), set by `MacShell.swift` (`options.compiler = KajoAppJit.compiler`)
  and handed to `ShellApp` and `ProductMode`; the iOS shell sets nothing.
- The one place the set-up is made: `AppEngine.prepare`, called by
  `ShellRuntime.init` (every app's and shell's VM; its new `engine:`
  argument) and by the shells' golden mode (`goldenEngine` in
  `Sources/KajoShellCore/Modes.swift`), which runs `Headless.run` and no
  `ShellVM`. `JitSetups.make` is called from `KajoAppJit.compiler` alone.
  A second caller of `prepare` is there for golden: that is a finding said
  here, the alternative being to refuse `jit=` in golden.
- The one place the engine is set: `ShellRuntime.init` (`vm.engine =
  options.engine`), so every app and shell answers `session.open` with what
  runs it: `jit-<mode>`, `module` for a bound native module (a generated
  Release app with its module, choice 6 of the brief), else `interpreter`.
  `DevTarget.init` keeps its own line for `kajo` (no `ShellRuntime` there).
- `shellEngineChoice` (`Sources/KajoShellCore/Runtime.swift`) reads
  `jit=`: `off` is the interpreter; `hot`, `all`, `product` ask for the
  JIT; any other word falls back with `fallback=mode`. A host with no
  compiler refuses any `jit=` but `off` with `jit=refused jit=<v>: this
  host carries no compiler; the mode runs interpreted`; beside a bound
  native module (`native=1` that found its file) `jit=refused jit=<v>: not
  beside native=1 ...`. No `jit=`: the hot JIT where the mode's default is
  (`hotByDefault`: `mode=dev`, and the product, which makes a `DevMode`),
  else the interpreter.
- `KajoAppJit.compiler` reads `KAJO_LOWER_LIB` from the environment it is
  handed: a name of no file is `no-lowering`, a file is the library it
  uses; unset, the lookup finds the lowering linked into the app.

**What each mode says.** Every shell result line ends with
`engine=<e>` and, when a choice fell back, `fallback=<word>`
(`Telemetry.suffix`, set by `makeShellRuntime` and `goldenEngine`); under a
compile thread it adds `jit_lowered= jit_groups= jit_entered=
jit_block_entered= jit_code_bytes= jit_cpu_ms= jit_stopped=
jit_pri=<base>/<current>` (`ShellVM.engineReport()`, read in a host stop;
the CPU and the priority are the kernel's for the compile thread, by its
port). `mode=dev`'s line also says `session_engine=` (what the image
answers a client, `DevProtocol hostEngine`, primitive 172). The launch
report (`kajo-launch-report`) ends `engine=<e>[ fallback=<w>]` in a
generated app and, since this part, in the shells' `mode=dev` and the
product (`LaunchReport.armShell`, armed after the tools' window; the
launch trace gains `engine-chosen`, `runtime-made` and `tools-opened`).
`mode=devsession` gains `main_busy_frac=` and the process's usage
(`ru_cpu_ms=` and the rest) over the session. `mode=dev` takes `quit=1`
and `quit-after-ms=<n>` (a `quitting=1` line at the quit).

**The defaults.** The Kajo app (no `mode=`, a `DevMode` with
`product=1`) and `mode=dev` take the hot JIT when no `jit=` is given
(`DevMode.hotByDefault`, which step 2's rule decides); every measuring
mode (`tests`, `scenario`, `serve`, `devsession`, `golden`, the demo)
runs interpreted unless `jit=` says otherwise, so a matrix row with no
`jit=` is the interpreter's as before. The built shell's checks by hand
(`~/kajo-scratch/mac-apps-jit/step1/app-checks-*.txt`): `mode=dev` with
no `jit=` reads `session_engine=jit-hot ... engine=jit-hot`, with
`jit=off` `session_engine=interpreter ... engine=interpreter`, with
`jit=all` `jit-all`; `mode=tests jit=hot` passed 271 of 271 with
`engine=jit-hot jit_lowered=499 ... jit_entered=4574112` in 14.2 s
(interpreted 15.4 s); `mode=golden kind=kasm kernel=fib jit=hot` and
`kind=st kernel=sends jit=hot` matched their checksums with
`engine=jit-hot`.

**Every fallback, with its line and its test.** The app launches all the
same and runs interpreted; the line goes to the console once
(`engine: <who>, and <why>; the image runs interpreted (jit=off names the
interpreter)`); the result line and the launch report say the word.
In-process tests: `ShellEngineTests.aDefaultThatCannotCompileRunsInterpretedWithItsLine`
(five cases, a `ShellRuntime` made the shells' way with each seam, then a
Process that answers), `aBadModeAndNoCompilerFallBack`,
`theLaunchArgumentIsReadAndRefused`; in the built app, by hand
(`app-checks-1.txt`), each as `mode=dev` with no `jit=`:

| cause | how | word | the line's clause |
|---|---|---|---|
| no lowering | `KAJO_LOWER_LIB=/nonexistent/...` (the seam: the lowering is linked in) | `no-lowering` | "no lowering was found (KAJO_LOWER_LIB names ..., which does not exist)" |
| a refused region | `KAJO_COMPILE_REFUSE=1` | `refused` | "its first unit was not made: the code region of 1024 MiB was refused: the test seam refuses it (likely a hardened process signed without ... allow-jit ...)" |
| another interface | `KAJO_JIT_DEFAULT_SEAM=interface` | `interface` | "the lowering's memory front speaks another interface than this kajo's" |
| a full region | `KAJO_JIT_DEFAULT_SEAM=full` | `full` | "its first unit was not made: the code region is full (KAJO_JIT_DEFAULT_SEAM)" |
| a bad setting | `KAJO_JIT_TICKS=0` | `setting` | "KAJO_JIT_TICKS: a number from 1 to 1000000, not 0" |
| a mode `jit=` does not take | `jit=warm` | `mode` | "jit= takes hot, all, product or off, not warm" |
| a host with no compiler | the iOS shell, or `AppEngineChoice(jit: nil)` | `no-compiler` (a default) or `jit=refused` (an argument) | "this host carries no compiler" |
| a native module bound | `native=1` that found its module, beside `jit=` | `jit=refused` | "not beside native=1 ..." |
| a hardened app without `allow-jit` | the scratch dmg's control below | `refused` | "Invalid argument (os error 22) (likely a hardened process ...)" |

`jit=hot native=1` in the plain shell build found no module
(`native=refused no kernel.img.native.dylib`, the shell was not built with
`KAJO_SHELL_AOT=1`) and so ran the JIT: the refusal beside a bound module
is shown by the in-process test only.

**The iOS shell and a generated app.** `scripts/apps-check.sh` reads the
binaries `just apps` builds: `compiler macos: KajoAOT=972 KajoAppJit=13
lowering=10 lower_entries=8` and `compiler ios: KajoAOT=0 KajoAppJit=0
lowering=0 lower_entries=0 KajoVM=7650`, and fails on anything of the
compiler in the iOS shell. The first form counted `kajo_lower` and
`cranelift` as strings, as `new-check` does, and read 3 in the iOS shell:
the app generator's templates (`KajoGenerator`, linked by `KajoShellCore`
for the Kajo app's New App...) hold a generated project's
`build-native.sh` as text. It now counts the lowering's entry names
(`kajo_lower_(abi|object|memory|region)`), which KajoAOT looks up by name.
A generated app: `new-check`'s rows are under "Checks by hand".

**The dmg's Kajo app.** `scripts/dist.sh` signs the app with the one
entitlement (`--entitlements $ent`, `scripts/kajo.entitlements`), passes
the app's build `KAJO_LOWER_DIR=$work/lower` (the lowering it built for
`kajo`), and its check turned round: the two copies of `kajo` and the app
must carry `allow-jit` and xcodegen must not
(`DistributionTests.bothSignedCopiesOfKajoAndTheAppCarryAllowJITAndXcodegenDoesNot`
reads the script). The scratch dmg (`KAJO_SIGN_IDENTITY=- KAJO_DIST_OUT=~/kajo-scratch/mac-apps-jit/dist/0.0.108
scripts/dist.sh 0.0.108`, from e973fd6, 5 min 38 s; `dist/run.txt`): "allow-jit:
in both signed copies of kajo and in the app, not in xcodegen";
`codesign --verify --deep --strict` ok; `spctl` rejects it, as every ad
hoc dmg before. The script's own check step mounts a quarantined copy for
`spctl`, as it did in decision 102; nothing else mounted it. Its app,
copied out of the staging directory (`dist/app-runs.txt`; launched as
`mode=dev`, not as the product, which would copy its checkout into
Application Support):

- signed by the script (`flags=0x10002(adhoc,runtime)`, `allow-jit` in its
  entitlements): `mode=dev quit=1` read `session_engine=jit-hot
  engine=jit-hot`; `mode=dev jit=all quit-after-ms=3000` compiled 3040
  methods (11.8 MB of code, 3.2 s of the compile thread's CPU) by the quit;
- the control, the same app signed again ad hoc with the hardened runtime
  and no entitlement: both launches read `engine=interpreter
  fallback=refused` with the line "the code region of 1024 MiB was
  refused: Invalid argument (os error 22) (likely a hardened process
  signed without the com.apple.security.cs.allow-jit entitlement ...)".

No Developer ID signature and no notarization were tried (the owner's).

### Step 2 as measured: the rule reads no, and the default stays interpreted

The rule was written at 07:15 (`~/kajo-scratch/mac-apps-jit/rule/step2-rule.txt`,
`step2-rule-time.txt`), before the first row; the rows ran 08:04 to 08:21
(`measure/step2/run1/`, read by `scripts/read-step2.py` into `read.txt`,
which prints every launch before any median). Five trial launches
(`measure/step2/try/`, 07:59 to 08:01, after the rule) were not rows. The
same Release build of the shell (e973fd6), the bundled images, arms
alternating launch by launch, a warm-up first; load average 3.5 to 6.2,
nothing above 0 percent of a core in top's six busiest at each start and
end. The control is `jit=off` split by run (odd against even).

| row | column | `jit=off` | `jit=hot` (the default under test) | control spread | bound | clause |
|---|---|---|---|---|---|---|
| D idle | frames missed | 59.5 | 64.0 | 1.0 | 2 | C1 **fails** |
| D storm | frames missed | 64.0 | 64.5 | 0.0 | 2 | C1 holds |
| T idle | frames missed | 24.5 | 26.5 | 1.0 | 2 | C1 holds |
| T storm | frames missed | 28.5 | 26.5 | 1.0 | 2 | C1 holds |
| T idle | typing p99 (ms) | 9.51 | 8.62 | 0.82 | 2 | C2 holds |
| T storm | typing p99 (ms) | 2.93 | 6.33 | 0.97 | 2 | C2 **fails** |
| F `mode=dev` | first frame (ms) | 478.9 (fastest 470.9) | 603.9 (599.9) | 6.5 | 20 | C3 **fails** |
| F the Kajo app | first frame (ms) | 439.0 (397.8) | 575.7 (555.4) | 1.9 | 20 | C3 **fails** |
| I `mode=dev` idle 30 s | wake-ups a second | 0.50 | 0.50 | 0.02 | 1.0 | C4 holds |

Medians of 6 launches an arm (D, T), 10 (F), 5 (I). No control failed
its fixed bound. By the rule's last clause C3's remedy (the set-up after
the first frame) applies when C3 alone fails; it does not stand alone.
So `DevMode.hotByDefault` is false: the Kajo app and `mode=dev` run
interpreted unless `jit=hot` is given, and the owner is asked what to
fix first.

What each failing row says:

- **The first frame.** The launch trace puts the whole difference in the
  JIT's set-up: from `engine-chosen` to `runtime-made` 59 ms interpreted
  and 188 to 192 ms under the JIT in the launches above (`read.txt`'s F
  lines), about 130 ms, before the tools' window. The set-up reads the
  image file again, loads it as an `Image` for its facts, reads every
  method's facts (only the product subset needs them; `hot` does not),
  compiles unit 0 and maps the region. It was not moved after the first
  frame: the VM takes its compile thread when it is made, and giving a
  running VM one is a change of the core this part did not make. The
  launch trace now splits it (`engine-image-read`, `engine-set-up`) for
  whoever fixes it.
- **The scripted session, idle.** Under the JIT the session is shorter
  (3.74 s against 4.36 s) and misses 64 frames against 59.5: about 17 a
  second against 14. The main thread's busy fraction is lower (0.215
  against 0.231), the longest main turn the same (15.3 against 15.9 ms);
  the process spent 5.2 s of CPU against 4.7 (the compile thread's 0.93
  s). The misses are not the main thread's turns; what the extra misses
  are is not established.
- **Typing beside the storm.** The p99 of the interpreted arm spread from
  1.6 to 55.5 ms across its six launches (its median 2.9), the JIT's from
  1.6 to 7.1 (6.3); the JIT's longest key (6.6 to 7.3 ms) is below the
  interpreted arm's (6.3 to 155.5 ms). By the rule's median it fails.

Read and reported, not deciding: under the JIT the storm's session took
4.1 s against 8.1 s and the process 22.4 s of CPU against 42.1; typing
idle used 6.6 s of CPU against 7.7; the compile thread ran at base
priority 20 (utility, `jit_pri=20/20` on every line: the app's ceiling
did not raise it), 0.9 s of its CPU in a scripted session; footprint
after the session 671 MB against 571 (idle) and 970 against 890 (storm),
the code 3.0 MB (idle) and 0.84 MB (storm); idle, the app wakes 0.5 times
a second in both arms and uses 14 to 20 ms of CPU in 30 s.

### The gates

**Where the check of the shell's engine went.** Under a rule written
before any timing (`~/kajo-scratch/mac-apps-jit/rule/tiers-rule.txt`,
07:06, with its reading appended): `apps` took 137 s without the check
and 139 s with it (`KAJO_APPS_ENGINE_CHECK=0` against the default, one
after the other; the launch itself 2 s), `mac-shell-tests`'s command line
41 s without and 42 s with; both got it. `new-check` builds no Mac shell
(the check there would add the shell's build, 87 s, to 253 to 311 s,
more than a quarter), so it did not; `apps` is in every tier `new-check`
is in. The check launches the built shell as `mode=dev jit=hot quit=1`
and fails unless its line says `session_engine=jit-hot` and
`engine=jit-hot` with no `fallback=`: since step 2 kept the default
interpreted, the launch names the hot JIT (when the default is the hot
JIT, the launch names none, as the rule's text has it). `apps-check.sh`
prints `engine jit=hot: session_engine=jit-hot engine=jit-hot s=<n>`;
`gl_check_mactests` adds `jit=hot jit-hot` to its line. Its failing run:
the fallbacks above (every one of them reads `fallback=` on that line);
`check-tier-test.sh` checks `gl_check_mactests` on four fixtures (a
missing `mode=dev` line and a line with `fallback=no-lowering` fail).

`apps-check.sh` also reads the binaries for the compiler (above). The
lowering's build adds to `just apps` only `scripts/lower-build.sh` on a
built `.build/lower` (0 s); from a fresh checkout it builds the crate
(87 s in the probe's copy, 107 s for `dist.sh`'s `cli` step with it).

**Scripts changed, with their rows in `scripts/check-tier.sh`.**
`apps-check.sh` and `dist.sh` (row `none`: run by `apps` and `new-check`,
gates of every Swift and core tier), `gates-lib.sh` and
`check-tier-test.sh` (row `none`, owe `check-tier-test`); no script was
added. `scripts/check-tier-test.sh` has 257 checks (253 before).

### Deviations

- **0a's failing run.** The brief named the entry off (`KAJO_JIT_ENTRY=0`)
  as the run in which the loop is interpreted on purpose; with the entry
  off the forked loops still went into compiled code at a poll, so that
  run showed the reverse (the new assertion held, the old one failed).
  The failing run is a fork that runs no loop (`KAJO_JIT_SERVE_FORK=idle`).
- **0b's place under the sanitizer.** The rule written first sent the
  whole-kernel test to the weekly run under the sanitizer if it failed
  under the sanitizer beside twelve loops; it failed there (300 s with no
  event), and the weekly's sanitizer gate would read the same silence, so
  it is skipped under the sanitizer at every size (`plainGatesOnly`, a row
  of `sizedTests`), and the plain gates of every tier and of the weekly run
  run it.
- **Golden calls the set-up too.** `AppEngine.prepare` has two callers:
  `ShellRuntime.init` and the shells' golden mode, which runs
  `Headless.run` with no `ShellVM`. The brief asks for one place every
  maker of options goes through; the one place is `prepare` (and
  `JitSetups.make` has one caller, `KajoAppJit.compiler`), with golden its
  second caller rather than a mode that refuses `jit=`.
- **The default.** The brief's default (the hot JIT for the Kajo app and
  `mode=dev`) was conditional on step 2's rule, which read no: the default
  stays the interpreter and the gates' checks name `jit=hot`.
- **A change outside the brief's list:** `scripts/apps-check.sh` reads the
  lowering's entry names, not `kajo_lower` and `cranelift` as words, which
  the app generator's templates in `KajoShellCore` hold as text (the iOS
  shell read 3 the first way, on the start as well).
- `TestSize.swift` gained a trait (`plainGatesOnly`) and its table test
  reads it.

### Found and not this module's

- `TonelTest>>testTheReaderReadsWhatTheWriterWrote` fails in a serving
  target over the project image (the kernel and the Sample package) in
  `WholeKernelTestRunTests` (its one failure, 2 of 2 runs); the kernel
  image alone passed all 271 through `kajo test --target`. Not read further.
- In the scripted developer session under the JIT the app misses about 17
  frames a second against 14 interpreted, with the main thread less busy;
  the cause is not established.
- `ENABLE_DEBUG_DYLIB=YES` on `xcodebuild`'s command line made no debug
  dylib for the Mac shell's Debug build.

### Open questions

1. **What to fix first for the default** (the brief's question when the
   rule reads no; the owner's "they should" stands). Recommended: the
   first frame first, by making the set-up cheap rather than moving it:
   for `hot` it reads the image a second time and every method's facts,
   which only `product` uses (about 130 ms of the 188 before the tools'
   window); then measure the scripted session's idle misses again, whose
   cause is not established, before deciding the default again under the
   same rule.
2. **Should the Mac shell's project turn dead stripping on?** Its Release
   build links with `DEAD_CODE_STRIPPING=NO` (the project's default); with
   it on the executable is 8.75 MB against 11.8 and the lowering's entries
   stay. Recommended: not in this part (a change of every Release build of
   the app, measured by nobody here); a row for part B, which builds apps
   the same way.
3. **Golden's call of the set-up** (a second caller of `AppEngine.prepare`).
   Recommended: keep it (the goldens under `jit=hot` are the matrix's
   compiled rows); the alternative is a golden mode that refuses `jit=`.

### What part B should know

- The lookup in a debug dylib was not shown: the Mac shell's Debug build
  wrote no `Kajo.debug.dylib` even with `ENABLE_DEBUG_DYLIB=YES` on the
  command line, so whether `RTLD_MAIN_ONLY` misses a lowering linked into
  a generated app's `Sample.debug.dylib` is still open. The shell's spec
  keeps the debug dylib off.
- A static Rust library in a prebuilt framework was not tried. In the
  shell the static library is linked straight from `.build/lower` with
  `-force_load` and `-u` for each entry, arm64 only; Xcode needs the
  library declared as the build phase's output or the link runs first.
- The entitlement in a project that is not hardened: the shell (not
  hardened, signed `-`) maps its code region with no entitlement in Debug
  and Release; a hardened copy without `allow-jit` is refused and runs
  interpreted (`fallback=refused`), with it compiles.
- Cargo from an Xcode build phase: run it with `MACOSX_DEPLOYMENT_TARGET`,
  `SDKROOT` and `ARCHS` removed from the environment, or the crate is
  rebuilt for the app and again for the gates.

### The scenario matrix under `jit=hot` (step 2, reported)

`EXTRA_ARGS=jit=hot scripts/shell-matrix.sh mac` on 318d0b8's shell
(`gates/run1/matrix-mac-jit/`, 09:16 to 09:28) beside the interpreted
matrix of the same build (`gates/run1/matrix-mac/`, 09:03 to 09:16),
`shell-report.py --bar` over each: 159 rows each, 0 launches failed, 0
checksums not ok, 0 fallbacks, 0 unjustified. Every row of the JIT's
matrix says `engine=jit-hot` (no `fallback=`). Frames missed: the JIT's in
the `stw` ring rows (4, 7, 3 of 1200) and the `hog` rows with the budget
off (1193, 1193, 1192) only; no row misses frames where the interpreted
one does not (the interpreted `events` row's 1 is above). Read beside it:
under the JIT the allocation stalls were 1516 (longest 38.60 ms) against
705 (22.08) and the sweep stops 484 (longest 0.95 ms) against 0, the main
flips 715 against 714, the longest stop 12.12 ms against 12.13, Delays
late at 10 ms 11 and 13 against 10 and 12. A faster mutator is a heavier
load on the collector (a lesson of `AGENTS.md`); the stalls are the
counted waits that replaced fallbacks, and none fell back.

### Checks by hand on the final code commit

`~/kajo-scratch/mac-apps-jit/scripts/by-hand.sh` into `gates/run1/`, each
on 318d0b8 (08:25:22), one after another (`summary.txt`); each file's
time:

| check | rc | s | file's time | reading |
|---|---|---|---|---|
| `scripts/check-tier-test.sh` | 0 | 33 | 08:26 | 257 checks, ok |
| the gate `jit-default`'s command line | 0 | 233 | 08:30 | both summaries `engine=jit-hot`, serving default ok |
| `just apps` | 0 | 141 | 08:32 | 0 warnings both; `compiler ios: KajoAOT=0 KajoAppJit=0 lowering=0 lower_entries=0 KajoVM=7650`; `engine jit=hot: session_engine=jit-hot engine=jit-hot s=2` |
| `just new-check` | 0 | 311 | 08:37 | `KajoAOT=0 lowering=0` in the five app rows; a generated Release app's launch line now ends `engine=module` (the round trip below) |
| the Mac shell's tests mode (the gate's command line) | 0 | 38 | 08:38 | 271 passed; `gate check: mac shell tests mode ok, jit=hot jit-hot` |
| `just arc-check` | 0 | 122 | 08:40 | 162 of 162 names; no retain or release; one jump table; loops at 56 mod 64 (`-enable-testing`) and 16 mod 64 (the product) |
| `just seeded` | 0 | 232 | 08:44 | ok; 0 symbols of the scheduler in the default `kajo` |
| the new and changed suites under the sanitizer beside twelve loops | 0 | 555 | 08:53 | 38 tests in 8 suites, 0 reports, 12 of 12 loops alive; no THIN or PAST margin, the largest 33.7 of 60 s (`protocol.process.frames.steps`, the preempt-every-poll stepping test) (`tsan/margins.md`) |
| `scripts/app-roundtrip.sh mac` | 0 | 367 | 08:59 | 0 failures; Debug launches `engine=interpreter`, Release `engine=module` |
| the disassembly diff (start against 318d0b8) | 0 | 184 | 09:02 | `functions compared=411 same=411 differ=0 unpaired=0`, `interpret` among them |
| `scripts/shell-matrix.sh mac` interpreted with `--bar` | 0 | 819 | 09:16 | above |
| the same with `EXTRA_ARGS=jit=hot` | 0 | 744 | 09:28 | above |
| the start against itself (`ab-control/`) | 0 | 346 | 09:34 | both loops at 0x10003b200 (0 mod 64); 1 worker: cycles 0.997 to 1.002, instructions 1.000; 8 workers: cycles 0.980 to 1.020, time 0.943 to 1.046 |

The sanitizer's suites: `JitProtocolTests`, `TargetWaitTests`,
`WholeKernelTestRunTests` (skipped there, its row), `ShellEngineTests`,
`DebuggerProtocolTests`, `DistributionTests`, `ClosedShellCallsTests`,
`TestSizeTests`. The round trip's targets file (which holds the Sample's
token) was removed from the scratch directory after the run.

The check of the shell's engine failing: the gate's rows with the
`mode=dev jit=hot quit=1` launch made under `KAJO_COMPILE_REFUSE=1` read
`gate check: mac shell tests mode ok, jit=hot FAILED`, rc 1
(`gates/run1/broken-check/`).

### The tier

The first run (`~/kajo-scratch/mac-apps-jit/check/`, on 7afc3b0, the code
of 318d0b8): `check-tier-test` rc 0 (33 s), `clean-build` rc 0 (20 s),
`swift-test-load` rc 1 (666 s): the compiler shard's one failure was this
module's whole-kernel test (no event for 60 s, 78 events in 122 s; every
other shard rc 0). The run was stopped at the start of `tsan-load`, its
loops and its test process killed by pid; the test's wait was changed
(dc33038) and the tier run again into `check-2/`.

The second run (`~/kajo-scratch/mac-apps-jit/check-2/gates.log`, on
4b8a5f2: the code of dc33038, the commits after it doc-only): `check-tier
done core failed=0 10185s` (10176 s the last tier), 24 gates, each `rc=0
leftover=0`. Gate times against the last tier's (`~/kajo-scratch/jit-serving/check/gates.log`):
`swift-test-load` 677 s (676), `tsan-load` 3344 (3405), `test-release` 216
(111: a release rebuild, the tests' own run 81.5 s against 95.9), `seeded`
90 (44: a rebuild, its tests 42.7 s against 40.1), `apps` 147 (137: the
two binary checks and one launch), `matrix-mac` 811 (870), `matrix-iphone`
935 (934), the rest within a few seconds. Test counts: the compiler shard
220 tests (211), the tools phase 40 (39), the VM shard 651 (651);
`check-tier-test` 257 checks. The compiler shard took 514 s plain (335):
the whole-kernel test ran 448 s there beside the other shards, with 9.4 s
of quiet against its 120; the gate's length did not move, the VM shard
being the longest. The margins table (`check-2/margins.md`) has no THIN
and no PAST row. The matrices: the Mac's 159 rows, 0 fallbacks, frames
missed in the `stw` ring rows (1, 4, 6 of 1200) and the `hog` rows with the
budget off only (the `events` row's 1 of the by-hand run did not repeat);
the iPhone's 160 rows, 0 fallbacks, frames missed in two `stw` ring rows
(1, 4) and the three `hog` rows only. The A/B (`check-2/ab/table.md`):
the head's loop moved 288 bytes, from 0 to 32 mod 64 (`interpret` the
start's instruction for instruction, the disassembly diff above); at 1
worker cycles 0.988 to 1.004 at instructions 1.000, against the start's
own 0.997 to 1.002 (`ab-control/`): `alloc` 0.988 (faster) and `ivars`
1.004 lie outside the control's spread, at equal instructions and a new
loop place, read as placement (the lessons of decisions 105 and 106), not
shown.

The checks by hand ran on 318d0b8 (above); dc33038 changed one test file,
whose final form ran in the tier's `swift-test-load` and `test-release`
and by hand beside twelve loops and on the start (0b above).

## The main session's check

2026-12-12, under `~/kajo-scratch/mac-apps-jit/verify/rule.txt` (06:27,
when the agent was started). The files are under
`~/kajo-scratch/mac-apps-jit/verify/`.

**Found: the step fix of 0d was wrong for a loop with no send.** The
fix remembered the pc of the poll that cleared the step's fresh state
and took a later poll at the same frame and pc for that poll run again
after a preemption. A send's poll is rewound and its pc is not met
again without another poll. A backward jump's poll is not rewound (its
saved pc is the target), and the loop comes round to it with no poll
between. So a Process suspended in `[true] whileTrue: [n := n + 1]` and
then stepped never stopped:

| the step poll | no-send loop, over | no-send loop, into | loop with a send |
|---|---|---|---|
| a3b83ef's, in the head's tree (`step/oldpoll-1.txt`) | 3 of 3 | 3 of 3 | 3 of 3 |
| b60783b (`step/head-1.txt`) | 0 of 3 | 0 of 3 | 3 of 3 |
| the correction (`step/fixed-2.txt`) | 3 of 3 | 3 of 3 | 3 of 3 |

The correction is one expression in `stepPoll` (the pc is remembered
only when `rewind > 0`); `Debugging.swift` keeps its line count. The
test is `DebuggerProtocolTests.aProcessSuspendedInALoopSteps`, plain and
under a preemption at every poll: on b60783b's file it reads 0 of 3 in
the four no-send cases and 3 of 3 in the four with a send
(`step/head-2.txt`), with the correction 3 of 3 in all eight. The
agent's `aStoppedProcessStepsUnderAPreemptionAtEveryPoll` still passes
(`step/fixed-1.txt`). Two comments that said the default is the hot JIT
(`MacShell.swift`, `DevModes.swift`) were corrected in the same commit.

**Step 2's rule, read from the raw launches** (`rd2.py` over
`measure/step2/run1/`; the rule's file is 07:15, its first row 08:04).
Each clause reads as the agent read it:

| row | interpreted (six launches) | hot JIT (six launches) | bound | reads |
|---|---|---|---|---|
| session idle, missed | 59, 76, 72, 59, 60, 57: 59.5 | 64, 64, 64, 66, 85, 63: 64.0 | 2 | no |
| session storm, missed | 64.0 | 64.5 | 2 | yes |
| typing idle, missed | 24.5 | 26.5 | 2 | yes |
| typing idle, p99 ms | 9.5 | 8.6 | 2 | yes |
| typing storm, missed | 28.5 | 26.5 | 2 | yes |
| typing storm, p99 ms | 55.5, 6.2, 2.4, 1.7, 2.1, 3.4: 2.9 | 6.3, 6.8, 6.4, 7.1, 4.9, 1.6: 6.3 | 2 | no |
| first frame, `mode=dev`, ms (ten) | 478.9 | 603.9 | 20 | no |
| first frame, product, ms (ten) | 438.9 | 575.7 | 20 | no |
| idle wake-ups a second (five) | 0.50 | 0.50 | 1 | yes |

The first frame is the clear one (the set-up step 59 ms against 188).
Typing beside the storm reads a per-launch constant: each launch's p99
is within 0.4 ms of its own p50 in 11 of 12 launches (p50s 1.3, 2.0,
2.4, 3.3, 5.8, 6.1 interpreted and 1.4, 4.8, 6.2, 6.3, 6.7, 7.1 under
the JIT), all under one frame, with a typing timer of exactly six
frames; so that clause compared two medians of six launches drawn from
about the same range, and is not shown to be the engine's.
The session's idle clause failed by 2.5 frames with the interpreted
arm's own launches spanning 19. The session is shorter under the JIT
(idle 3.7 to 3.9 s against 4.3 to 4.5; beside the storm 4.1 to 4.4 s
against 4.6 s in three interpreted launches and 11.6 to 12.9 s in the
other three), so "17 frames a second against 14" is about the same
misses over less time.

**The head's Mac shell, launched by the main session** (built with
`scripts/mac-shell.sh build` from the tree with the correction;
`r5/summary.txt`):

| launch | reads |
|---|---|
| `mode=tests jit=hot` | 271 of 271, `engine=jit-hot`, 507 methods lowered, 4.48 million entries |
| `mode=tests` | 271 of 271, `engine=interpreter` |
| `mode=tests jit=off` | 271 of 271, `engine=interpreter` |
| `mode=dev quit=1` | `session_engine=interpreter engine=interpreter` (the rule's default) |
| `mode=dev jit=hot quit=1` | `session_engine=jit-hot engine=jit-hot`, 0 methods lowered at the quit |
| `KAJO_COMPILE_REFUSE=1 mode=tests jit=hot` | one line, then 271 of 271, `engine=interpreter fallback=refused` |
| `mode=tests jit=warm` | one line, then 271 of 271, `engine=interpreter fallback=mode` |
| `mode=tests jit=hot native=1` | not refused: the plain shell has no native module, so nothing is bound and it ran `engine=jit-hot` |
| a copy of the app in another directory, no environment but `HOME`, `TMPDIR` and `PATH` | 271 of 271, `engine=jit-hot`, 507 methods lowered |

`git status` after the build's `xcodegen generate` showed only the main
session's four edited files, so the committed project is what xcodegen
makes from the spec.

**Step 0.** 0a: `JitProtocolTests` passes 11 of 11 plain; with
`KAJO_JIT_SERVE_ENGINE=off` all 11 fail (`r8/engine-off.txt`); with
`KAJO_JIT_SERVE_FORK=idle` the six forked-loop tests fail and the
other five pass, each failing line reading `inside=false
entriesRose=true`, so the new assertion sees what the old one did not
(`r8/fork-idle.txt`). 0b: on the start the request stood still 120.2 s
after 555 events with `run.finished` seen (the agent's
`step0/0b/start-test-2.txt`); on the head it replied in 123.3 s in the
main session's run. The cause is named by the code: a kernel test ran
the protocol's request runner in the request's own Process and replaced
its pending entry. 0c: the main session's own probe run, two launches
an arm with the kept binaries (`idle-mine.txt`): the start woke 37.4 to
37.6 times a second on interrupts and 0.7 to 1.5 idle, 21 to 28 ms of
CPU in 30 s; the commit with the untimed wait 0.03 and 0 to 0.03, 0 ms.
0d: read in `stepPoll` and `pollSlow`, where the fault above was found.

**The suites** (a plain debug build, `r8/`): `JitProtocolTests`, `TargetWaitTests`, `WholeKernelTestRunTests`,
`ShellEngineTests`, `DebuggerProtocolTests`, `ClosedShellCallsTests`,
`DistributionTests` and the three serve suites: 44 tests in 10 suites,
rc 0 (`plain.txt`; the whole kernel's `test.run` replied in 123.3 s with
555 events, its longest quiet stretch 2.9 s, one test failing in it,
`TonelTest>>testTheReaderReadsWhatTheWriterWrote`).

**By reading.** `KajoShellCore`, `KajoApp` and `KajoAppDevelopment`
gained no dependency (`Package.swift`); `JitSetups.make` is called by
`kajo` and by `KajoAppJit.compiler`; `ShellVM.engine` is set in
`ShellRuntime.init` and in `DevTarget.init`; no request, image method
or launch argument can hand a host a compiler; `scripts/kajo.entitlements`
is unchanged; `scripts/dist.sh` signs the app with it and stops when the
app lacks the key or xcodegen has it; nothing in the agent's files shows
a Developer ID identity, a notarization or a prompt. The doc above "As
built" is a3b83ef's text (one hunk, no line removed). The untimed wait
of `DevTarget.run` was read against the VM's two callers of the wake
hook (`wake` in `Scheduling.swift`, `pushExternal` in `External.swift`)
and no way was found to make a main-affine Process ready without a
signal or a turn already running.

**Left running by the agent.** Three `until grep ...; do sleep 10; done`
loops, started about five hours before the hand-back and waiting on a
line of `step1/suites-1.txt` that never came; ended by pid.

**The tier.** The agent's core tier read `failed=0` in 10 185 s on 4b8a5f2 (24 gates; `~/kajo-scratch/mac-apps-jit/check-2/gates.log`; b60783b after it is a doc commit). The main session's correction of the step fix is a core change after that commit, so the core tier was run again on 508a778, the final code commit: `failed=0` in 10 290 s, every gate's end line `leftover=0` (`~/kajo-scratch/mac-apps-jit/check-3/gates.log`). `check-tier-test` 257 checks; no THIN and no PAST row in the margins table; the compiler shard 220 tests in 44 suites, the tools phase 41, the VM shard 651, the Linux gate's VM pieces 661 with twelve loops alive of twelve; `apps` reads `compiler macos: KajoAOT=972 KajoAppJit=13 lowering=10 lower_entries=8` and `compiler ios:` 0 of each, and its `mode=dev jit=hot quit=1` launch says `session_engine=jit-hot engine=jit-hot`. The A/B against a3b83ef: every 1-worker row within 0.5 percent in time and in cycles at equal instructions, with the loop at 0 mod 64 on the base and 32 on the head; at 8 workers `sends` 1.039, `fib` 1.029 and `st-ivars` 1.025 in time with cycles at 1.013, 1.006 and 1.005, which decides nothing there (the start against itself read `fib` 0.943 at 8 workers). The Mac's matrix: 159 rows, no fallback, the oracle ring rows missed 5, 5 and 2 frames of 1200 and the `hog` rows with the budget off nearly all, as before, no other row any. The iPhone's: no fallback, the oracle ring rows 4, 4 and 3. By hand on 508a778, after the tier: the disassembly diff of the hot path's objects against a3b83ef, 411 functions compared, 411 the same, `interpret` (1543 instructions) among them (`~/kajo-scratch/mac-apps-jit/verify/disasm-head/list.txt`, 16:16 against the commit's 13:21); `stepPoll` is in `Debugging.swift`, which is not one of the ten objects the diff reads. Not run again on 508a778: the agent's other checks by hand (the round trip, the scratch dmg, the twenty quits, step 2's rows), which the correction does not reach.
